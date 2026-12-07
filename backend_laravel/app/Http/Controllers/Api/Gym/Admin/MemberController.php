<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Gym\Admin\AssignMemberTrainerRequest;
use App\Http\Requests\Gym\Admin\StoreMemberRequest;
use App\Http\Requests\Gym\Admin\UpdateMemberRequest;
use App\Http\Resources\Audit\ActivityLogResource;
use App\Http\Resources\User\UserResource;
use App\Models\Gym;
use App\Models\MemberProfile;
use App\Models\MembershipPlan;
use App\Models\TrainerProfile;
use App\Models\User;
use App\Models\WorkoutSession;
use App\Services\Audit\AuditLogService;
use App\Services\Audit\MemberTimelineService;
use App\Services\Authorization\ScopeResolver;
use App\Services\Billing\BillingAccessService;
use App\Services\Billing\CompensationTeamService;
use App\Services\Billing\MembershipEnrollmentService;
use App\Services\Member\EngagementScoreService;
use App\Services\Member\MemberAppService;
use App\Services\Members\GymMemberAccessService;
use App\Services\Members\MemberEmailInvitationService;
use App\Services\Members\MemberGymInvitationService;
use App\Services\Privacy\ConsentService;
use App\Services\Users\AppPresenceService;
use App\Services\Users\ManagedUserService;
use App\Services\Web\CsvStreamService;
use App\Services\Web\GymMemberImportService;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\Request;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Storage;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpFoundation\StreamedResponse;

class MemberController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ManagedUserService $managedUserService,
        private readonly MembershipEnrollmentService $membershipEnrollmentService,
        private readonly BillingAccessService $billingAccessService,
        private readonly CompensationTeamService $compensationTeamService,
        private readonly AuditLogService $auditLogService,
        private readonly MemberTimelineService $memberTimelineService,
        private readonly EngagementScoreService $engagementScoreService,
        private readonly MemberAppService $memberAppService,
        private readonly MemberGymInvitationService $memberGymInvitationService,
        private readonly MemberEmailInvitationService $memberEmailInvitationService,
        private readonly GymMemberAccessService $gymMemberAccessService,
        private readonly GymMemberImportService $gymMemberImportService,
        private readonly CsvStreamService $csvStreamService,
        private readonly ConsentService $consentService,
        private readonly AppPresenceService $appPresenceService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->resolveGym($request);
        $query = $this->filteredMembersQuery($request, $gym);

        $paginator = $query->paginate((int) $request->integer('per_page', 15));
        $this->engagementScoreService->enrichUsers($paginator->getCollection(), $gym->id);
        $paginator->getCollection()->each(function (User $member): void {
            $currentMembership = $member->relationLoaded('memberMemberships')
                ? $member->memberMemberships->first()
                : null;
            $currentMembershipId = $currentMembership?->id;
            $member->setAttribute('current_membership_id', $currentMembershipId);
            if ($member->relationLoaded('memberProfile') && $member->memberProfile !== null) {
                $member->memberProfile->setAttribute('current_membership_id', $currentMembershipId);
                if ($currentMembership !== null && in_array($currentMembership->status, ['active', 'frozen'], true)) {
                    $member->memberProfile->setAttribute('membership_expires_on', $currentMembership->expiry_date);
                    $member->memberProfile->setAttribute('membership_status', $currentMembership->status);
                }
            }
        });

        return $this->paginated($paginator, UserResource::collection($paginator->getCollection()));
    }

    public function export(Request $request): StreamedResponse
    {
        $gym = $this->resolveGym($request);
        $query = $this->filteredMembersQuery($request, $gym, forExport: true);

        $rows = $query->get()->map(function (User $member): array {
            $profile = $member->memberProfile;
            $membership = $member->memberMemberships->first();

            return [
                $member->name,
                $member->email,
                $profile?->branch?->name ?? 'N/A',
                $profile?->fitness_goal ?? '',
                $profile?->assignedTrainer?->name ?? '',
                $profile?->membership_status ?? 'active',
                optional($profile?->membership_expires_on)->format('Y-m-d') ?? '',
                $membership?->membershipPlan?->name ?? '',
                number_format((float) ($membership?->amount_paid ?? 0), 2, '.', ''),
                number_format((float) ($membership?->due_amount ?? 0), 2, '.', ''),
            ];
        });

        return $this->csvStreamService->download(
            'gym-members-'.$gym->id.'-'.now()->format('Ymd-His').'.csv',
            ['Name', 'Email', 'Branch', 'Goal', 'Assigned Trainer', 'Membership Status', 'Membership Expiry', 'Current Plan', 'Amount Paid', 'Due Amount'],
            $rows,
        );
    }

    public function eligibleUsers(Request $request)
    {
        $gym = $this->resolveGym($request);
        $validated = $request->validate([
            'q' => ['required', 'string', 'min:2', 'max:100'],
        ]);
        $email = strtolower(trim($validated['q']));
        if (! filter_var($email, FILTER_VALIDATE_EMAIL)) {
            return $this->success([], 'Eligible member users fetched successfully.');
        }

        $users = $this->eligibleExistingUsersQuery($gym)
            ->whereRaw('LOWER(email) = ?', [$email])
            ->orderBy('name')
            ->limit(20)
            ->get()
            ->map(fn (User $user): array => $this->existingUserSearchItem($user))
            ->values();

        return $this->success($users, 'Eligible member users fetched successfully.');
    }

    public function previewImport(Request $request)
    {
        $gym = $this->resolveGym($request);
        $validated = $request->validate([
            'members_csv' => ['nullable', 'file', 'mimes:csv,txt', 'max:5120', 'required_without:csv_text'],
            'csv_text' => ['nullable', 'string', 'max:2097152', 'required_without:members_csv'],
        ]);

        $branches = $this->scopeResolver->branchesQuery($request->user())
            ->where('gym_id', $gym->id)
            ->orderBy('name')
            ->get()
            ->values();
        $branchIds = $branches->pluck('id')->map(fn ($id): int => (int) $id)->all();
        $trainers = User::query()
            ->with('managedTrainerProfile.branch')
            ->whereHas('managedTrainerProfile', fn (Builder $builder) => $builder
                ->where('gym_id', $gym->id)
                ->where(function (Builder $scope) use ($branchIds): void {
                    $scope->whereNull('branch_id');
                    if ($branchIds !== []) {
                        $scope->orWhereIn('branch_id', $branchIds);
                    }
                }))
            ->orderBy('name')
            ->get();
        $plans = MembershipPlan::query()
            ->with('branch')
            ->where('gym_id', $gym->id)
            ->where('status', 'active')
            ->where(function (Builder $query) use ($branchIds): void {
                $query->whereNull('branch_id');

                if ($branchIds !== []) {
                    $query->orWhereIn('branch_id', $branchIds);
                }
            })
            ->orderBy('name')
            ->get();

        $tempPath = null;
        try {
            if ($request->hasFile('members_csv')) {
                /** @var UploadedFile $uploadedFile */
                $uploadedFile = $request->file('members_csv');
            } else {
                $tempPath = tempnam(sys_get_temp_dir(), 'gym_member_import_');
                abort_if($tempPath === false, 500, 'Unable to prepare temporary CSV file.');
                file_put_contents($tempPath, (string) $validated['csv_text']);
                $uploadedFile = new UploadedFile($tempPath, 'members.csv', 'text/csv', null, true);
            }

            $preview = $this->gymMemberImportService->preview(
                $uploadedFile,
                $gym,
                $branches,
                $trainers,
                $plans,
            );
        } finally {
            if ($tempPath !== null && file_exists($tempPath)) {
                @unlink($tempPath);
            }
        }

        $actor = $request->user();
        Cache::put(
            $this->importCacheKey($gym->id, $actor->id, $preview['token']),
            $preview['ready_rows'],
            now()->addMinutes(30),
        );

        return $this->success([
            'token' => $preview['token'],
            'preview_token' => $preview['token'],
            'rows' => $preview['rows'],
            'summary' => $preview['summary'],
        ], 'Member import preview generated successfully.');
    }

    public function import(Request $request)
    {
        $gym = $this->resolveGym($request);
        $validated = $request->validate([
            'preview_token' => ['required', 'string', 'max:100'],
        ]);

        $actor = $request->user();
        $readyRows = Cache::pull($this->importCacheKey($gym->id, $actor->id, $validated['preview_token']));
        abort_unless(is_array($readyRows), 404, 'Import preview expired or was not found. Please preview the CSV again.');

        $importedCount = 0;
        $membershipCount = 0;
        $skippedCount = 0;

        foreach ($readyRows as $row) {
            $existing = User::query()
                ->where('email', $row['email'])
                ->whereHas('memberProfile', fn ($query) => $query->where('gym_id', $gym->id))
                ->exists();

            if ($existing) {
                $skippedCount++;

                continue;
            }

            DB::transaction(function () use ($request, $gym, $row, &$importedCount, &$membershipCount): void {
                $branchId = isset($row['branch_id']) && $row['branch_id'] !== null ? (int) $row['branch_id'] : null;
                $trainerId = isset($row['assigned_trainer_user_id']) && $row['assigned_trainer_user_id'] !== null
                    ? (int) $row['assigned_trainer_user_id']
                    : null;
                $this->assertBranchAndTrainerInScope($request, $gym, $branchId, $trainerId);

                $user = $this->managedUserService->upsertMember(null, $gym, $row);
                $importedCount++;

                $this->auditLogService->log(
                    event: 'gym.member.imported',
                    action: 'create',
                    request: $request,
                    subject: $user,
                    gym: $gym,
                    branch: $user->memberProfile?->branch,
                    newValues: $user->fresh(['memberProfile'])->toArray(),
                );

                if (! empty($row['membership_plan_id'])) {
                    $plan = MembershipPlan::query()->findOrFail($row['membership_plan_id']);
                    $this->billingAccessService->assertPlanBelongsToScope($plan, $gym->id, $branchId);

                    $this->membershipEnrollmentService->enroll($plan, $request->user(), [
                        'gym_id' => $gym->id,
                        'branch_id' => $branchId,
                        'member_id' => $user->id,
                        'membership_plan_id' => $plan->id,
                        'start_date' => $row['start_date'],
                        'amount_paid' => 0,
                        'due_date' => $row['expiry_date'] ?? null,
                    ]);

                    $membershipCount++;
                }
            });
        }

        return $this->success([
            'imported_count' => $importedCount,
            'membership_count' => $membershipCount,
            'skipped_count' => $skippedCount,
        ], "Member import complete. Imported {$importedCount} members, created {$membershipCount} memberships, skipped {$skippedCount} duplicates.");
    }

    public function store(StoreMemberRequest $request)
    {
        $gym = $this->resolveGym($request);
        $payload = $this->normalizedPayload($request);
        $branchId = isset($payload['branch_id']) && $payload['branch_id'] !== null ? (int) $payload['branch_id'] : null;
        $this->assertBranchAndTrainerInScope($request, $gym, $branchId, $payload['assigned_trainer_user_id'] ?? null);
        $this->assertCommissionRecipientsInScope($gym->id, $branchId, $payload['commissions'] ?? []);

        $existingUser = isset($payload['existing_user_id']) ? User::query()->find($payload['existing_user_id']) : null;
        if ($existingUser) {
            if (! $existingUser->hasRole(RoleName::Member->value)) {
                return response()->json(['message' => 'Only individual member users can be invited to join a gym.'], 422);
            }
            $invitation = $this->memberGymInvitationService->invite($request->user(), $existingUser, $gym, $payload);

            return $this->success(['invitation_id' => $invitation->id, 'approval_channel' => 'app'], 'Membership invitation sent. The member must approve it in the app.', 202);
        }
        $emailInvitation = $this->memberEmailInvitationService->invite($request->user(), $gym, $payload);

        return $this->success(['invitation_id' => $emailInvitation->id, 'approval_channel' => 'email'], 'Enrollment approval email sent. The member will be created after approval.', 202);
    }

    public function show(Request $request, User $member)
    {
        $gym = $this->resolveGym($request);
        $profile = MemberProfile::query()->where('user_id', $member->id)->where('gym_id', $gym->id)->firstOrFail();
        $this->assertMemberReadable($request, $gym, $profile);
        $branch = $this->scopeResolver->resolveBranch($request);
        $branchIds = $branch
            ? [$branch->id]
            : $this->accessibleBranchIds($request, $gym);
        $timeline = $this->memberTimelineService->build($member, $gym->id, $branchIds);
        $this->engagementScoreService->enrichUsers([$member], $gym->id);
        $member->load([
            'gyms',
            'branches',
            'roles',
            'permissions',
            'memberMemberships' => fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->with('membershipPlan')
                ->currentFirst(),
        ]);
        $currentMembership = $member->memberMemberships->first();
        $currentMembershipId = $currentMembership?->id;
        $member->setAttribute('current_membership_id', $currentMembershipId);
        $profile->loadMissing(['branch', 'assignedTrainer', 'fitnessGoals']);
        $profile->setAttribute('current_membership_id', $currentMembershipId);
        if ($currentMembership !== null && in_array($currentMembership->status, ['active', 'frozen'], true)) {
            $profile->setAttribute('membership_expires_on', $currentMembership->expiry_date);
            $profile->setAttribute('membership_status', $currentMembership->status);
        }
        $member->setRelation('memberProfile', $profile);

        return $this->success(
            [
                'member' => UserResource::make($member),
                'workout_summary' => [
                    'total_sessions' => WorkoutSession::query()
                        ->where('member_id', $member->id)
                        ->where('gym_id', $gym->id)
                        ->count(),
                ],
                'recent_workout_sessions' => WorkoutSession::query()
                    ->with('plan:id,name')
                    ->where('member_id', $member->id)
                    ->where('gym_id', $gym->id)
                    ->latest('session_date')
                    ->latest('id')
                    ->take(5)
                    ->get(),
                'activity_logs' => ActivityLogResource::collection($timeline['activity_logs']),
                'activity_timeline' => $timeline['activity_timeline'],
                'member_timeline' => $timeline['member_timeline'],
                'consent_state' => $this->consentService->state($member),
                'member_app_presence' => $this->appPresenceService->summary($member, 'member'),
            ],
        );
    }

    public function update(UpdateMemberRequest $request, User $member)
    {
        $gym = $this->resolveGym($request);
        $profile = MemberProfile::query()->where('user_id', $member->id)->where('gym_id', $gym->id)->firstOrFail();
        $this->assertMemberAccessible($request, $gym, $profile);

        $member->load(['gyms', 'branches', 'roles', 'permissions']);
        $member->setRelation('memberProfile', $profile);
        $payload = $this->normalizedPayload($request, $member, $profile);
        $this->assertBranchAndTrainerInScope($request, $gym, $payload['branch_id'] ?? null, $payload['assigned_trainer_user_id'] ?? null);
        $oldValues = $member->toArray();
        $user = $this->managedUserService->upsertMember($member, $gym, $payload);

        $this->auditLogService->log(
            event: 'gym.member.updated',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            branch: $user->memberProfile?->branch,
            oldValues: $oldValues,
            newValues: $user->toArray(),
        );

        return $this->success(UserResource::make($user));
    }

    public function activate(Request $request, User $member)
    {
        $gym = $this->resolveGym($request);
        $profile = MemberProfile::query()->where('user_id', $member->id)->where('gym_id', $gym->id)->firstOrFail();
        $this->assertMemberAccessible($request, $gym, $profile);

        $oldValues = ['is_active' => $member->is_active];
        $user = $this->managedUserService->setMemberActive($member, $gym, true);

        $this->auditLogService->log(
            event: 'gym.member.status.updated',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            branch: $profile->branch,
            oldValues: $oldValues,
            newValues: ['is_active' => $user->is_active],
        );

        return $this->success(UserResource::make($user), 'Member activated successfully.');
    }

    public function deactivate(Request $request, User $member)
    {
        $gym = $this->resolveGym($request);
        $profile = MemberProfile::query()->where('user_id', $member->id)->where('gym_id', $gym->id)->firstOrFail();
        $this->assertMemberAccessible($request, $gym, $profile);

        $oldValues = ['is_active' => $member->is_active];
        $user = $this->managedUserService->setMemberActive($member, $gym, false);

        $this->auditLogService->log(
            event: 'gym.member.status.updated',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            branch: $profile->branch,
            oldValues: $oldValues,
            newValues: ['is_active' => $user->is_active],
        );

        return $this->success(UserResource::make($user), 'Member deactivated successfully.');
    }

    public function assignTrainer(AssignMemberTrainerRequest $request, User $member)
    {
        $gym = $this->resolveGym($request);
        $profile = MemberProfile::query()->where('user_id', $member->id)->where('gym_id', $gym->id)->firstOrFail();
        $this->assertMemberAccessible($request, $gym, $profile);
        $trainerId = $request->validated('assigned_trainer_user_id');
        $this->assertBranchAndTrainerInScope($request, $gym, $profile->branch_id, $trainerId);

        $member->setRelation('memberProfile', $profile);
        $oldValues = $member->toArray();
        $user = $this->managedUserService->upsertMember($member, $gym, [
            'name' => $member->name,
            'email' => $member->email,
            'avatar' => $member->avatar,
            'branch_id' => $profile->branch_id,
            'assigned_trainer_user_id' => $trainerId,
            'fitness_goal' => $profile->fitness_goal,
            'gender' => $profile->gender,
            'height_cm' => $profile->height_cm,
            'weight_kg' => $profile->weight_kg,
            'experience_level' => $profile->experience_level,
            'medical_notes' => $profile->medical_notes,
            'injury_notes' => $profile->injury_notes,
            'emergency_contact_name' => $profile->emergency_contact_name,
            'emergency_contact_phone' => $profile->emergency_contact_phone,
            'biometric_identifier' => $profile->biometric_identifier,
            'biometric_enabled' => $profile->biometric_enabled,
            'membership_status' => $profile->membership_status,
            'membership_expires_on' => $profile->membership_expires_on?->toDateString(),
            'is_active' => $profile->is_active,
        ]);

        $this->auditLogService->log(
            event: 'gym.member.updated',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            branch: $profile->branch,
            oldValues: $oldValues,
            newValues: $user->toArray(),
        );

        return $this->success(UserResource::make($user), 'Trainer assignment updated successfully.');
    }

    public function destroy(Request $request, User $member)
    {
        $gym = $this->resolveGym($request);
        abort_unless(MemberProfile::query()->where('user_id', $member->id)->where('gym_id', $gym->id)->exists(), 404);
        $this->authorize('manage', $gym);

        $member->load(['gyms', 'branches', 'roles', 'permissions']);
        $member->setRelation('memberProfile', MemberProfile::query()
            ->where('user_id', $member->id)
            ->where('gym_id', $gym->id)
            ->first());
        $oldValues = $member->toArray();
        $result = $this->memberAppService->removeFromGym($member, $gym);

        $this->auditLogService->log(
            event: 'gym.member.removed_from_gym',
            action: 'update',
            request: $request,
            subject: $member,
            gym: $gym,
            oldValues: $oldValues,
            newValues: $result,
        );

        return $this->success($result, 'Member removed from this gym safely. History remains available for audit.');
    }

    private function filteredMembersQuery(Request $request, Gym $gym, bool $forExport = false): Builder
    {
        $branchIds = $this->accessibleBranchIds($request, $gym);
        $scopedBranch = $this->scopeResolver->resolveBranch($request, false);

        $with = $forExport
            ? [
                'memberProfile' => fn ($builder) => $builder
                    ->where('gym_id', $gym->id)
                    ->with(['branch', 'assignedTrainer']),
                'memberMemberships' => fn ($builder) => $builder
                    ->where('gym_id', $gym->id)
                    ->with('membershipPlan')
                    ->currentFirst()
                    ->limit(1),
            ]
            : [
                'gyms',
                'branches',
                'roles',
                'permissions',
                'memberProfile' => fn ($builder) => $builder->where('gym_id', $gym->id),
                'memberMemberships' => fn ($builder) => $builder
                    ->where('gym_id', $gym->id)
                    ->with('membershipPlan')
                    ->currentFirst(),
            ];

        $query = User::query()
            ->with($with)
            ->whereHas('memberProfile', fn ($builder) => $builder->where('gym_id', $gym->id))
            ->latest('id');

        if ($scopedBranch) {
            $query->whereHas('memberProfile', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->where('branch_id', $scopedBranch->id));
        } else {
            $query->whereHas('memberProfile', fn ($builder) => $builder->whereIn('branch_id', $branchIds));
        }

        if ($request->filled('search')) {
            $search = '%'.$request->string('search').'%';
            $hasPhoneColumn = Schema::hasColumn('users', 'phone');
            $query->where(function ($builder) use ($search, $hasPhoneColumn): void {
                $builder->where('name', 'like', $search)
                    ->orWhere('email', 'like', $search);

                if ($hasPhoneColumn) {
                    $builder->orWhere('phone', 'like', $search);
                }
            });
        }

        if ($request->filled('branch_id')) {
            $query->whereHas('memberProfile', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->where('branch_id', $request->integer('branch_id')));
        }

        if ($request->filled('trainer_id')) {
            $query->whereHas('memberProfile', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->where('assigned_trainer_user_id', $request->integer('trainer_id')));
        }

        if ($request->filled('plan_id')) {
            $query->whereHas('memberMemberships', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->where('membership_plan_id', $request->integer('plan_id')));
        }

        if ($request->filled('gender')) {
            $query->whereHas('memberProfile', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->where('gender', $request->string('gender')));
        }

        if ($request->filled('goal')) {
            $goal = '%'.$request->string('goal').'%';
            $query->whereHas('memberProfile', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->where('fitness_goal', 'like', $goal));
        }

        if ($request->boolean('no_trainer_assigned')) {
            $query->whereHas('memberProfile', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->whereNull('assigned_trainer_user_id'));
        }

        if ($request->boolean('inactive_7_days')) {
            $cutoff = now()->subDays(7);
            $query->whereDoesntHave('attendanceLogs', fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->where('checked_in_at', '>=', $cutoff));
        }

        if ($request->filled('status')) {
            $status = $request->string('status')->toString();

            match ($status) {
                'due_amount', 'due_payment' => $query->whereHas('memberMemberships', fn ($builder) => $builder->where('gym_id', $gym->id)->where('due_amount', '>', 0)),
                'overdue' => $query->whereHas('memberMemberships', fn ($builder) => $builder->where('gym_id', $gym->id)->where('payment_status', 'overdue')),
                'expiring_soon' => $query->whereHas('memberProfile', fn ($builder) => $builder->where('gym_id', $gym->id)->whereBetween('membership_expires_on', [now()->toDateString(), now()->addDays(7)->toDateString()])),
                default => $query->whereHas('memberProfile', fn ($builder) => $builder->where('gym_id', $gym->id)->where('membership_status', $status)),
            };
        }

        return $query;
    }

    private function resolveGym(Request $request): Gym
    {
        /** @var Gym $gym */
        $gym = $this->scopeResolver->resolveGym($request, true);

        return $gym;
    }

    /**
     * @return list<int>
     */
    private function accessibleBranchIds(Request $request, Gym $gym): array
    {
        return $this->scopeResolver->branchesQuery($request->user())
            ->where('gym_id', $gym->id)
            ->pluck('branches.id')
            ->map(fn (mixed $id): int => (int) $id)
            ->all();
    }

    private function importCacheKey(int $gymId, int $actorId, string $token): string
    {
        return 'gym_member_import:'.$gymId.':'.$actorId.':'.$token;
    }

    private function assertMemberAccessible(Request $request, Gym $gym, MemberProfile $profile): void
    {
        $this->gymMemberAccessService->assertAccessible($profile);
        $this->assertMemberReadable($request, $gym, $profile);
    }

    private function assertMemberReadable(Request $request, Gym $gym, MemberProfile $profile): void
    {
        abort_unless((int) $profile->gym_id === (int) $gym->id, 404);
        abort_unless(in_array((int) $profile->branch_id, $this->accessibleBranchIds($request, $gym), true), 403);
    }

    private function assertBranchAndTrainerInScope(Request $request, Gym $gym, ?int $branchId, ?int $trainerId): void
    {
        $branchIds = $this->accessibleBranchIds($request, $gym);

        if ($branchId !== null) {
            abort_unless(in_array($branchId, $branchIds, true), 422);
        }

        if ($trainerId !== null) {
            $trainerQuery = TrainerProfile::query()
                ->where('gym_id', $gym->id)
                ->where('user_id', $trainerId)
                ->where('is_active', true)
                ->where('status', 'active')
                ->whereHas('user', fn ($trainer) => $trainer->where('is_active', true));

            if ($branchId !== null) {
                $trainerQuery->where(function (Builder $query) use ($branchId): void {
                    $query->where('branch_id', $branchId)->orWhereNull('branch_id');
                });
            } else {
                $trainerQuery->where(function (Builder $query) use ($branchIds): void {
                    $query->whereIn('branch_id', $branchIds)->orWhereNull('branch_id');
                });
            }

            if (! $trainerQuery->exists()) {
                throw ValidationException::withMessages([
                    'assigned_trainer_user_id' => ['The selected trainer is not assigned to the selected branch.'],
                ]);
            }
        }
    }

    /**
     * @param  array<int, array<string, mixed>>  $rows
     */
    private function assertCommissionRecipientsInScope(int $gymId, ?int $branchId, array $rows): void
    {
        $requestedIds = collect($rows)
            ->filter(fn (array $row): bool => ! empty($row['recipient_user_id']) && (float) ($row['value'] ?? 0) > 0)
            ->pluck('recipient_user_id')
            ->map(fn ($id): int => (int) $id)
            ->unique();

        if ($requestedIds->isEmpty()) {
            return;
        }

        $eligibleIds = $this->compensationTeamService->eligibleRecipients($gymId, $branchId)->pluck('id');
        if ($requestedIds->diff($eligibleIds)->isNotEmpty()) {
            throw ValidationException::withMessages([
                'commissions' => ['Every commission recipient must be an active trainer or staff member in the selected gym and branch.'],
            ]);
        }
    }

    /**
     * @return array<string, mixed>
     */
    private function normalizedPayload(Request $request, ?User $member = null, ?MemberProfile $profile = null): array
    {
        $payload = $request->validated();
        $existingUser = $request->filled('existing_user_id')
            ? User::query()->find($request->validated('existing_user_id'))
            : null;
        $profileSource = $existingUser?->memberProfile ?: $profile;

        if ($existingUser) {
            $payload['name'] = $existingUser->name;
            $payload['email'] = $existingUser->email;
            if (Schema::hasColumn('users', 'phone')) {
                $payload['phone'] = $existingUser->phone;
            }
            $payload['gender'] = $existingUser->gender;
            $payload['date_of_birth'] = $existingUser->date_of_birth?->toDateString();
        } else {
            $payload['name'] = $request->validated('name', $member?->name);
            $payload['email'] = $request->validated('email', $member?->email);
            if ($request->filled('password')) {
                $payload['password'] = $request->validated('password');
            }
            if (Schema::hasColumn('users', 'phone') && $request->has('phone')) {
                $payload['phone'] = $request->validated('phone');
            }
        }

        if (! $existingUser && $request->hasFile('profile_photo')) {
            $storedPath = $request->file('profile_photo')->store('member-profile-photos', 'public');
            $payload['avatar'] = $request->getSchemeAndHttpHost().Storage::url($storedPath);
        } else {
            $payload['avatar'] = $existingUser?->avatar ?? $request->validated('avatar', $member?->avatar);
        }
        unset($payload['profile_photo']);

        $payload['date_of_birth'] = $existingUser
            ? $existingUser->date_of_birth?->toDateString()
            : $request->validated('date_of_birth', $member?->date_of_birth?->toDateString());
        $payload['branch_id'] = $request->validated('branch_id', $profile?->branch_id);
        $payload['assigned_trainer_user_id'] = $request->has('assigned_trainer_user_id')
            ? $request->validated('assigned_trainer_user_id')
            : $profile?->assigned_trainer_user_id;
        $payload['fitness_goal'] = $request->validated('fitness_goal', $profileSource?->fitness_goal);
        $payload['gender'] = $existingUser
            ? $existingUser->gender
            : $request->validated('gender', $member?->gender ?? $profileSource?->gender);
        $payload['height_cm'] = $request->validated('height_cm', $profileSource?->height_cm);
        $payload['weight_kg'] = $request->validated('weight_kg', $profileSource?->weight_kg);
        $payload['experience_level'] = $request->validated('experience_level', $profileSource?->experience_level);
        $payload['medical_notes'] = $request->validated('medical_notes', $profileSource?->medical_notes);
        $payload['injury_notes'] = $request->validated('injury_notes', $profileSource?->injury_notes);
        $payload['emergency_contact_name'] = $request->validated('emergency_contact_name', $profileSource?->emergency_contact_name);
        $payload['emergency_contact_phone'] = $request->validated('emergency_contact_phone', $profileSource?->emergency_contact_phone);
        $payload['biometric_identifier'] = $request->validated(
            'biometric_identifier',
            $existingUser ? null : $profileSource?->biometric_identifier
        );
        $payload['biometric_enabled'] = (bool) $request->validated(
            'biometric_enabled',
            $existingUser ? false : ($profileSource?->biometric_enabled ?? false)
        );
        $payload['membership_status'] = $request->validated('membership_status', $profile?->membership_status ?? 'active');
        $payload['membership_expires_on'] = $request->validated('membership_expires_on', $profile?->membership_expires_on?->toDateString());
        $payload['is_active'] = $request->validated('is_active', $profile?->is_active ?? true);

        return $payload;
    }

    private function eligibleExistingUsersQuery(Gym $gym): Builder
    {
        return User::query()
            ->with('memberProfile')
            ->role(RoleName::Member->value)
            ->where('is_active', true)
            ->whereDoesntHave('memberProfile', function ($builder) use ($gym): void {
                $builder->where('gym_id', $gym->id);
                $this->gymMemberAccessService->scopeAccessibleProfiles($builder);
            });
    }

    /**
     * @return array<string, mixed>
     */
    private function existingUserSearchItem(User $user): array
    {
        $profile = $user->memberProfile;
        $description = $user->email;

        if (Schema::hasColumn('users', 'phone') && filled($user->phone)) {
            $description .= ' • '.$user->phone;
        }

        return [
            'id' => $user->id,
            'label' => $user->name,
            'description' => $description,
            'avatar' => $user->avatar,
            'name' => $user->name,
            'email' => $user->email,
            'phone' => Schema::hasColumn('users', 'phone') ? $user->phone : null,
            'fitness_goal' => $profile?->fitness_goal,
            'experience_level' => $profile?->experience_level,
            'height_cm' => $profile?->height_cm,
            'weight_kg' => $profile?->weight_kg,
            'gender' => $profile?->gender,
            'medical_notes' => $profile?->medical_notes,
            'injury_notes' => $profile?->injury_notes,
            'emergency_contact_name' => $profile?->emergency_contact_name,
            'emergency_contact_phone' => $profile?->emergency_contact_phone,
            'biometric_identifier' => null,
            'biometric_enabled' => false,
        ];
    }
}
