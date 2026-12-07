<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Enums\PaymentRecordStatus;
use App\Enums\PaymentStatus;
use App\Enums\PermissionName;
use App\Http\Controllers\Controller;
use App\Http\Resources\Gym\GymResource;
use App\Models\Announcement;
use App\Models\AttendanceCorrectionRequest;
use App\Models\AttendanceLog;
use App\Models\BiometricDevice;
use App\Models\Branch;
use App\Models\CommunicationCampaign;
use App\Models\DietPlan;
use App\Models\Event;
use App\Models\GymSelfEnrollmentLink;
use App\Models\GymStaff;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MemberRewardEvent;
use App\Models\MembershipPlan;
use App\Models\Payment;
use App\Models\PayrollStatement;
use App\Models\ScheduledReminder;
use App\Models\SmartAttendanceHub;
use App\Models\TrainerProfile;
use App\Models\TrialRequest;
use App\Models\WorkoutSession;
use App\Services\Attendance\AttendanceService;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Authorization\ScopeResolver;
use App\Services\Member\EngagementScoreService;
use App\Services\Onboarding\OnboardingProgressService;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\Request;

class DashboardController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
        private readonly OnboardingProgressService $onboardingProgressService,
        private readonly EngagementScoreService $engagementScoreService,
    ) {}

    public function __invoke(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $gym = $this->onboardingProgressService->syncGymProgress($gym);
        $accessibleBranchIds = $this->scopeResolver->branchesQuery($request->user())
            ->where('branches.gym_id', $gym->id)
            ->pluck('branches.id')
            ->map(fn ($id): int => (int) $id);
        $requestedBranchId = (int) ($request->input('branch_id') ?: $request->header('X-Branch-Id') ?: 0);
        abort_if(
            $requestedBranchId > 0 && ! $accessibleBranchIds->contains($requestedBranchId),
            403,
            'You do not have access to this branch in the selected gym.'
        );
        $branchIds = $requestedBranchId > 0
            ? collect([$requestedBranchId])
            : $accessibleBranchIds;
        $branchScopeId = $branchIds->count() === 1 ? (int) $branchIds->first() : null;
        $visibility = $this->buildVisibility($request, $gym->id, $branchScopeId);

        $memberQuery = MemberProfile::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds);
        $membershipQuery = MemberMembership::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds);
        $paymentsQuery = Payment::query()
            ->where('gym_id', $gym->id)
            ->whereIn('branch_id', $branchIds)
            ->where('status', PaymentRecordStatus::Recorded->value);
        $attendanceQuery = AttendanceLog::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds);
        app(AttendanceService::class)->autoCheckoutExpiredVisits(
            $gym->id,
            $branchIds->map(fn ($id): int => (int) $id)->all(),
        );
        $trialQuery = TrialRequest::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds);
        $trainerCount = TrainerProfile::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds)->count();
        $memberCount = (clone $memberQuery)->count();
        $membersWithoutTrainerQuery = (clone $memberQuery)->whereNull('assigned_trainer_user_id');
        $inactiveMemberQuery = (clone $memberQuery)
            ->where(function (Builder $query): void {
                $query
                    ->where('is_active', false)
                    ->orWhereDoesntHave('attendanceLogs', fn (Builder $attendance): Builder => $attendance
                        ->whereDate('checked_in_at', '>=', now()->subDays(14)->toDateString()));
            });
        $overloadedTrainers = TrainerProfile::query()
            ->with('user')
            ->withCount([
                'assignedMembers as assigned_members_count' => fn (Builder $query): Builder => $query
                    ->where('gym_id', $gym->id)
                    ->whereIn('branch_id', $branchIds),
            ])
            ->where('gym_id', $gym->id)
            ->whereIn('branch_id', $branchIds)
            ->whereHas(
                'assignedMembers',
                fn (Builder $query): Builder => $query
                    ->where('gym_id', $gym->id)
                    ->whereIn('branch_id', $branchIds),
                '>',
                25,
            )
            ->orderByDesc('assigned_members_count')
            ->take(5)
            ->get();
        $expiringMemberships = (clone $membershipQuery)
            ->with(['member', 'membershipPlan'])
            ->whereBetween('expiry_date', [now()->toDateString(), now()->addDays(7)->toDateString()])
            ->orderBy('expiry_date')
            ->take(5)
            ->get();
        $pendingDuesMemberships = (clone $membershipQuery)
            ->with(['member', 'membershipPlan'])
            ->where('due_amount', '>', 0)
            ->orderBy('due_date')
            ->take(5)
            ->get();
        $waitingTrials = (clone $trialQuery)
            ->where('status', 'pending')
            ->latest('preferred_date')
            ->take(5)
            ->get();
        $inactiveMembers = (clone $inactiveMemberQuery)
            ->with(['user', 'assignedTrainer'])
            ->latest('updated_at')
            ->take(5)
            ->get();
        $membersWithoutTrainer = (clone $membersWithoutTrainerQuery)
            ->with(['user'])
            ->latest('id')
            ->take(5)
            ->get();
        $pendingCustomFeeReviews = (clone $membershipQuery)
            ->with(['member', 'membershipPlan'])
            ->where('custom_fee_enabled', true)
            ->whereNull('approved_by_admin_id')
            ->latest('updated_at')
            ->take(5)
            ->get();
        $dashboardProfiles = (clone $memberQuery)->with(['user', 'assignedTrainer'])->get();
        $this->engagementScoreService->enrichMemberProfiles($dashboardProfiles);
        $engagementCounts = $this->engagementScoreService->categoryCounts($dashboardProfiles);
        $this->engagementScoreService->enrichMemberProfiles($inactiveMembers);
        $this->engagementScoreService->enrichMemberProfiles($membersWithoutTrainer);
        $pendingDuesAmount = (float) (clone $membershipQuery)->whereIn('payment_status', [
            PaymentStatus::Unpaid->value,
            PaymentStatus::Partial->value,
            PaymentStatus::Overdue->value,
        ])->sum('due_amount');
        $overdueDuesAmount = (float) (clone $membershipQuery)
            ->where(function (Builder $query): void {
                $query->where('payment_status', PaymentStatus::Overdue->value)
                    ->orWhere(function (Builder $nested): void {
                        $nested->whereNotNull('due_date')
                            ->whereDate('due_date', '<', now()->toDateString())
                            ->where('due_amount', '>', 0);
                    });
            })
            ->sum('due_amount');

        return $this->success([
            'gym' => GymResource::make($gym),
            'visibility' => $visibility,
            'total_members' => $memberCount,
            'active_members' => (clone $memberQuery)->where('is_active', true)->count(),
            'expired_members' => (clone $memberQuery)
                ->where(function (Builder $query): void {
                    $query->where('membership_status', 'expired')
                        ->orWhere(function (Builder $elapsed): void {
                            $elapsed->whereNotNull('membership_expires_on')
                                ->whereDate('membership_expires_on', '<', now()->toDateString());
                        });
                })
                ->whereDoesntHave('user.memberMemberships', function (Builder $query) use ($gym): void {
                    $query->where('gym_id', $gym->id)
                        ->where(function (Builder $operational): void {
                            $operational->where('status', 'frozen')
                                ->orWhere(function (Builder $active): void {
                                    $active->where('status', 'active')
                                        ->whereDate('expiry_date', '>=', now()->toDateString());
                                });
                        });
                })
                ->count(),
            'expiring_soon' => (clone $memberQuery)->whereBetween('membership_expires_on', [now()->toDateString(), now()->addDays(7)->toDateString()])->count(),
            'today_check_ins' => (clone $attendanceQuery)->whereDate('checked_in_at', now()->toDateString())->count(),
            'members_in_gym_count' => (clone $attendanceQuery)
                ->currentlyInGym()
                ->distinct('member_id')
                ->count('member_id'),
            'pending_corrections_count' => AttendanceCorrectionRequest::query()
                ->where('gym_id', $gym->id)
                ->whereIn('branch_id', $branchIds)
                ->where('status', 'pending')
                ->count(),
            'branch_snapshots' => Branch::query()
                ->where('gym_id', $gym->id)
                ->whereIn('id', $accessibleBranchIds)
                ->orderBy('name')
                ->get(['id', 'name', 'is_active'])
                ->map(fn (Branch $branch): array => [
                    'id' => $branch->id,
                    'name' => $branch->name,
                    'is_active' => (bool) $branch->is_active,
                    'members_count' => MemberProfile::query()->where('gym_id', $gym->id)->where('branch_id', $branch->id)->count(),
                    'today_check_ins' => AttendanceLog::query()->where('gym_id', $gym->id)->where('branch_id', $branch->id)->whereDate('checked_in_at', now()->toDateString())->count(),
                    'pending_dues' => (float) MemberMembership::query()->where('gym_id', $gym->id)->where('branch_id', $branch->id)->where('due_amount', '>', 0)->sum('due_amount'),
                ])->values(),
            'pending_dues' => $pendingDuesAmount,
            'overdue_dues' => $overdueDuesAmount,
            'monthly_collection' => (float) (clone $paymentsQuery)->whereBetween('paid_at', [now()->startOfMonth(), now()->endOfMonth()])->sum('amount'),
            'custom_fee_members_count' => (clone $membershipQuery)->where('custom_fee_enabled', true)->count(),
            'total_trainers' => $trainerCount,
            'expiring_memberships' => (clone $membershipQuery)->where('status', 'active')->whereBetween('expiry_date', [now()->toDateString(), now()->addDays(7)->toDateString()])->count(),
            'total_workout_logs' => WorkoutSession::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds)->count(),
            'trainer_member_ratio' => $trainerCount > 0 ? round($memberCount / $trainerCount, 2) : null,
            'pending_trial_requests' => (clone $trialQuery)->where('status', 'pending')->count(),
            'inactive_members_count' => (clone $inactiveMemberQuery)->count(),
            'members_without_trainer_count' => (clone $membersWithoutTrainerQuery)->count(),
            'excellent_engagement_count' => $engagementCounts['excellent'],
            'good_engagement_count' => $engagementCounts['good'],
            'needs_attention_engagement_count' => $engagementCounts['needs_attention'],
            'high_risk_engagement_count' => $engagementCounts['high_risk'],
            'overloaded_trainers_count' => $overloadedTrainers->count(),
            'pending_custom_fee_reviews' => (clone $membershipQuery)
                ->where('custom_fee_enabled', true)
                ->whereNull('approved_by_admin_id')
                ->count(),
            'nav_summary' => $this->buildNavSummary($gym, $branchIds, $membershipQuery),
            'expiring_memberships_list' => $expiringMemberships->map(fn (MemberMembership $membership): array => [
                'id' => $membership->id,
                'member_name' => $membership->member?->name,
                'plan_name' => $membership->membershipPlan?->name,
                'expiry_date' => $membership->expiry_date?->toDateString(),
                'due_amount' => (float) $membership->due_amount,
            ])->values(),
            'pending_dues_list' => $pendingDuesMemberships->map(fn (MemberMembership $membership): array => [
                'id' => $membership->id,
                'member_name' => $membership->member?->name,
                'plan_name' => $membership->membershipPlan?->name,
                'due_amount' => (float) $membership->due_amount,
                'due_date' => $membership->due_date?->toDateString(),
            ])->values(),
            'trial_requests_waiting_list' => $waitingTrials->map(fn (TrialRequest $trial): array => [
                'id' => $trial->id,
                'name' => $trial->name,
                'status' => $trial->status,
                'preferred_date' => $trial->preferred_date?->toDateString(),
                'preferred_time' => $trial->preferred_time ? substr((string) $trial->preferred_time, 0, 5) : null,
            ])->values(),
            'inactive_members_list' => $inactiveMembers->map(fn (MemberProfile $member): array => [
                'id' => $member->user_id,
                'name' => $member->user?->name,
                'membership_status' => $member->membership_status,
                'assigned_trainer' => $member->assignedTrainer?->name,
                'membership_expires_on' => $member->membership_expires_on?->toDateString(),
                'engagement_score' => $member->getAttribute('engagement_score'),
            ])->values(),
            'members_without_trainer_list' => $membersWithoutTrainer->map(fn (MemberProfile $member): array => [
                'id' => $member->user_id,
                'name' => $member->user?->name,
                'fitness_goal' => $member->fitness_goal,
                'engagement_score' => $member->getAttribute('engagement_score'),
            ])->values(),
            'overloaded_trainers_list' => $overloadedTrainers->map(fn (TrainerProfile $trainer): array => [
                'id' => $trainer->user_id,
                'name' => $trainer->user?->name,
                'assigned_members_count' => (int) ($trainer->assigned_members_count ?? 0),
            ])->values(),
            'pending_custom_fee_review_list' => $pendingCustomFeeReviews->map(fn (MemberMembership $membership): array => [
                'id' => $membership->id,
                'member_name' => $membership->member?->name,
                'plan_name' => $membership->membershipPlan?->name,
                'custom_fee_reason' => $membership->custom_fee_reason,
                'custom_fee_amount' => (float) $membership->custom_fee_amount,
            ])->values(),
            'onboarding' => $this->onboardingProgressService->gymChecklist($gym),
            'charts' => $this->buildCharts($paymentsQuery, $attendanceQuery),
        ]);
    }

    /**
     * Daily series for the last 30 days, oldest first, with zero-filled gaps.
     *
     * @return array{collections: list<array{date: string, value: float}>, attendance: list<array{date: string, value: int}>}
     */
    private function buildCharts(Builder $paymentsQuery, Builder $attendanceQuery): array
    {
        $start = now()->subDays(29)->startOfDay();
        $end = now()->endOfDay();

        $collections = (clone $paymentsQuery)
            ->whereBetween('paid_at', [$start, $end])
            ->get(['paid_at', 'amount'])
            ->groupBy(fn ($payment): string => $payment->paid_at->toDateString())
            ->map(fn ($group): float => (float) $group->sum('amount'));

        $attendance = (clone $attendanceQuery)
            ->whereBetween('checked_in_at', [$start, $end])
            ->get(['checked_in_at'])
            ->groupBy(fn ($log): string => $log->checked_in_at->toDateString())
            ->map(fn ($group): int => $group->count());

        $collectionSeries = [];
        $attendanceSeries = [];
        for ($day = $start->copy(); $day->lte($end); $day->addDay()) {
            $key = $day->toDateString();
            $collectionSeries[] = ['date' => $key, 'value' => round((float) ($collections[$key] ?? 0), 2)];
            $attendanceSeries[] = ['date' => $key, 'value' => (int) ($attendance[$key] ?? 0)];
        }

        return [
            'collections' => $collectionSeries,
            'attendance' => $attendanceSeries,
        ];
    }

    /**
     * Lightweight scoped counts & statuses rendered as summary chips in the Admin navigation drawer.
     *
     * @param  \Illuminate\Support\Collection<int, int>  $branchIds
     * @return array<string, int|bool|string>
     */
    private function buildNavSummary(\App\Models\Gym $gym, \Illuminate\Support\Collection $branchIds, Builder $membershipQuery): array
    {
        $scopeBranch = fn (Builder $query): Builder => $query
            ->where('gym_id', $gym->id)
            ->where(function (Builder $nested) use ($branchIds): void {
                $nested->whereNull('branch_id')
                    ->orWhereIn('branch_id', $branchIds);
            });

        $publicListingLive = (bool) ($gym->public_listing_enabled && $gym->public_listing_approval_status === 'approved');
        $publicListingStatus = (string) ($gym->public_listing_approval_status ?: ($gym->public_listing_enabled ? 'pending' : 'off'));

        return [
            'active_staff' => $scopeBranch(GymStaff::query())->where('status', 'active')->count(),
            'active_enrollment_links' => $scopeBranch(GymSelfEnrollmentLink::query())->where('is_active', true)->count(),
            'active_plans' => $scopeBranch(MembershipPlan::query())->where('status', 'active')->count(),
            'active_memberships' => (clone $membershipQuery)->where('status', 'active')->count(),
            'due_members_count' => (clone $membershipQuery)->where('due_amount', '>', 0)->count(),
            'open_payroll_statements' => $scopeBranch(PayrollStatement::query())->whereNotIn('status', ['paid', 'cancelled'])->count(),
            'upcoming_events' => $scopeBranch(Event::query())->where('starts_at', '>=', now())->whereNotIn('status', ['cancelled'])->count(),
            'active_diet_plans' => $scopeBranch(DietPlan::query())->where('status', 'active')->count(),
            'reward_events_30d' => $scopeBranch(MemberRewardEvent::query())->where('earned_at', '>=', now()->subDays(30))->count(),
            'biometric_devices' => BiometricDevice::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds)->where('is_active', true)->count(),
            'smart_hubs' => SmartAttendanceHub::query()->where('gym_id', $gym->id)->whereIn('branch_id', $branchIds)->where('is_active', true)->count(),
            'announcements' => $scopeBranch(Announcement::query())->count(),
            'campaigns' => $scopeBranch(CommunicationCampaign::query())->count(),
            'pending_reminders' => $scopeBranch(ScheduledReminder::query())->where('status', 'pending')->count(),
            'public_listing_live' => $publicListingLive,
            'public_listing_status' => $publicListingStatus,
        ];
    }

    private function buildVisibility(Request $request, int $gymId, ?int $branchId): array
    {
        $user = $request->user();

        return [
            'manage_members_action' => $this->scopedPermissionResolver->hasPermission($user, PermissionName::MembersManage->value, $gymId, $branchId),
            'members_view' => $this->scopedPermissionResolver->hasPermission($user, PermissionName::MembersView->value, $gymId, $branchId),
            'billing' => $this->scopedPermissionResolver->hasAnyPermission($user, [
                PermissionName::PaymentsView->value,
                PermissionName::PaymentsManage->value,
                PermissionName::MembershipsView->value,
                PermissionName::MembershipsManage->value,
            ], $gymId, $branchId),
            'collect_payment_action' => $this->scopedPermissionResolver->hasPermission($user, PermissionName::PaymentsManage->value, $gymId, $branchId),
            'attendance' => $this->scopedPermissionResolver->hasAnyPermission($user, [
                PermissionName::AttendanceView->value,
                PermissionName::AttendanceManage->value,
            ], $gymId, $branchId),
            'manage_attendance_action' => $this->scopedPermissionResolver->hasPermission($user, PermissionName::AttendanceManage->value, $gymId, $branchId),
            'announcements' => $this->scopedPermissionResolver->hasAnyPermission($user, [
                PermissionName::AnnouncementsView->value,
                PermissionName::AnnouncementsManage->value,
            ], $gymId, $branchId),
            'send_announcements_action' => $this->scopedPermissionResolver->hasPermission($user, PermissionName::AnnouncementsManage->value, $gymId, $branchId),
            'trainers' => $this->scopedPermissionResolver->hasAnyPermission($user, [
                PermissionName::TrainersView->value,
                PermissionName::TrainersManage->value,
            ], $gymId, $branchId),
            'manage_trainers_action' => $this->scopedPermissionResolver->hasPermission($user, PermissionName::TrainersManage->value, $gymId, $branchId),
            'plans' => $this->scopedPermissionResolver->hasAnyPermission($user, [
                PermissionName::MembershipPlansView->value,
                PermissionName::MembershipPlansManage->value,
            ], $gymId, $branchId),
            'manage_plans_action' => $this->scopedPermissionResolver->hasPermission($user, PermissionName::MembershipPlansManage->value, $gymId, $branchId),
            'trials' => $this->scopedPermissionResolver->hasAnyPermission($user, [
                PermissionName::TrialRequestsView->value,
                PermissionName::TrialRequestsManage->value,
            ], $gymId, $branchId),
        ];
    }
}
