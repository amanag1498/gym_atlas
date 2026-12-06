<?php

namespace App\Http\Controllers\Api\Gym\Billing;

use App\Enums\PermissionName;
use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Resources\Billing\MemberMembershipResource;
use App\Models\Branch;
use App\Models\CommissionEarning;
use App\Models\CompensationProfile;
use App\Models\Gym;
use App\Models\MemberMembership;
use App\Models\PayrollStatement;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Authorization\ScopeResolver;
use App\Services\Billing\CommissionService;
use App\Services\Billing\CompensationTeamService;
use App\Services\Billing\PayrollService;
use Carbon\Carbon;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

class CompensationController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
        private readonly CommissionService $commissionService,
        private readonly CompensationTeamService $compensationTeamService,
        private readonly PayrollService $payrollService,
        private readonly AuditLogService $auditLogService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $branchId = $this->resolveOptionalBranchId($request, $gym);
        $this->assertPermissions($request, [
            PermissionName::PaymentsView->value,
            PermissionName::PaymentsManage->value,
        ], $gym, $branchId);

        $monthInput = trim($request->string('month')->toString());
        if ($monthInput !== '' && ! Carbon::canBeCreatedFromFormat($monthInput, 'Y-m')) {
            throw ValidationException::withMessages([
                'month' => ['Choose a valid statement month.'],
            ]);
        }

        $month = $monthInput !== ''
            ? Carbon::createFromFormat('Y-m', $monthInput)->startOfMonth()
            : now()->startOfMonth();
        $monthEnd = $month->copy()->endOfMonth();

        $accessibleBranchIds = $this->accessibleBranchIds($request->user(), $gym);
        $isOwnerOrPlatform = in_array($request->user()?->active_role, [
            RoleName::GymOwner->value,
            RoleName::PlatformAdmin->value,
        ], true);

        $scopeBranch = function (Builder $query) use ($branchId, $isOwnerOrPlatform, $accessibleBranchIds): void {
            if ($branchId !== null) {
                $query->where(fn (Builder $scoped) => $scoped
                    ->whereNull('branch_id')
                    ->orWhere('branch_id', $branchId));

                return;
            }

            if (! $isOwnerOrPlatform) {
                $query->where(fn (Builder $scoped) => $scoped
                    ->whereNull('branch_id')
                    ->orWhereIn('branch_id', $accessibleBranchIds));
            }
        };

        $profiles = CompensationProfile::query()
            ->with(['user:id,name,email,phone,avatar', 'branch:id,gym_id,name'])
            ->where('gym_id', $gym->id)
            ->tap($scopeBranch)
            ->orderBy('worker_type')
            ->get();

        $statements = PayrollStatement::query()
            ->with([
                'user:id,name,email,phone,avatar',
                'branch:id,gym_id,name',
                'payments' => fn ($query) => $query
                    ->with(['paidBy:id,name,email', 'ledgerEntry'])
                    ->latest('paid_at'),
            ])
            ->where('gym_id', $gym->id)
            ->tap($scopeBranch)
            ->whereDate('period_start', $month)
            ->orderByDesc('net_payable_amount')
            ->get();

        $earnings = CommissionEarning::query()
            ->with([
                'recipient:id,name,email,phone,avatar',
                'allocation.membership.member:id,name,email,phone',
                'allocation.membership.membershipPlan:id,name,duration_days,plan_price',
                'payment',
            ])
            ->where('gym_id', $gym->id)
            ->tap($scopeBranch)
            ->where('status', 'earned')
            ->whereBetween('earned_at', [$month, $monthEnd])
            ->latest('earned_at')
            ->limit(100)
            ->get();

        $activeProfiles = $profiles->filter(fn (CompensationProfile $profile): bool => $profile->is_active
            && (! $profile->effective_from || $profile->effective_from->lte($monthEnd))
            && (! $profile->effective_until || $profile->effective_until->gte($month)));

        $statementCommission = (float) $statements->sum('commission_amount');
        $earnedCommission = (float) CommissionEarning::query()
            ->where('gym_id', $gym->id)
            ->where('status', 'earned')
            ->tap($scopeBranch)
            ->whereBetween('earned_at', [$month, $monthEnd])
            ->sum('amount');

        $teamMembers = $this->compensationTeamService
            ->eligibleRecipients($gym->id, $branchId)
            ->map(fn (User $member): array => $this->serializeTeamMember($member))
            ->values()
            ->all();

        $canManage = $this->canPermissions($request, [PermissionName::PaymentsManage->value], $gym, $branchId);

        return $this->success([
            'month' => $month->format('Y-m'),
            'can_manage' => $canManage,
            'overview' => [
                'active_profiles' => $activeProfiles->count(),
                'salary_commitment' => round((float) $activeProfiles->sum('monthly_salary'), 2),
                'earned_commission' => round($earnedCommission, 2),
                'unprocessed_commission' => max(0.0, round($earnedCommission - $statementCommission, 2)),
                'net_payable' => round((float) $statements->sum('net_payable_amount'), 2),
                'paid' => round((float) $statements->sum('paid_amount'), 2),
                'remaining' => max(0.0, round((float) $statements->sum('net_payable_amount') - (float) $statements->sum('paid_amount'), 2)),
                'attention_count' => $statements->whereIn('status', ['draft', 'partially_paid'])->count(),
            ],
            'profiles' => $profiles->map(fn (CompensationProfile $profile): array => $this->serializeProfile($profile))->values()->all(),
            'statements' => $statements->map(fn (PayrollStatement $statement): array => $this->serializeStatement($statement))->values()->all(),
            'earnings' => $earnings->map(fn (CommissionEarning $earning): array => $this->serializeEarning($earning))->values()->all(),
            'team_members' => $teamMembers,
        ], 'Salary and commission workspace fetched successfully.');
    }

    public function recipients(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $branchId = $this->resolveOptionalBranchId($request, $gym);
        $this->assertPermissions($request, [
            PermissionName::PaymentsView->value,
            PermissionName::PaymentsManage->value,
            PermissionName::MembershipsView->value,
            PermissionName::MembershipsManage->value,
        ], $gym, $branchId);

        $recipients = $this->compensationTeamService
            ->eligibleRecipients($gym->id, $branchId)
            ->map(fn (User $member): array => $this->serializeTeamMember($member))
            ->values()
            ->all();

        return $this->success($recipients, 'Eligible commission recipients fetched successfully.');
    }

    public function storeProfile(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $requestedBranchId = $request->filled('branch_id') ? $request->integer('branch_id') : null;
        $this->assertPermissions($request, [PermissionName::PaymentsManage->value], $gym, $requestedBranchId);

        $data = $request->validate([
            'user_id' => ['required', 'integer', 'exists:users,id'],
            'branch_id' => ['nullable', 'integer', 'exists:branches,id'],
            'worker_type' => ['nullable', 'in:trainer,staff'],
            'monthly_salary' => ['required', 'numeric', 'min:0'],
            'payout_day' => ['required', 'integer', 'min:1', 'max:28'],
            'effective_from' => ['nullable', 'date'],
            'effective_until' => ['nullable', 'date', 'after_or_equal:effective_from'],
            'is_active' => ['nullable', 'boolean'],
        ]);

        if (! empty($data['branch_id'])) {
            $branch = Branch::query()->findOrFail((int) $data['branch_id']);
            if ((int) $branch->gym_id !== (int) $gym->id) {
                throw ValidationException::withMessages([
                    'branch_id' => ['The selected branch does not belong to the selected gym.'],
                ]);
            }
            abort_unless($this->scopeResolver->canAccessBranch($request->user(), $branch), 403, 'You do not have access to this branch.');
        }

        $selectedTeamMember = $this->compensationTeamService
            ->eligibleRecipients($gym->id, isset($data['branch_id']) ? (int) $data['branch_id'] : null)
            ->firstWhere('id', (int) $data['user_id']);

        if (! $selectedTeamMember) {
            throw ValidationException::withMessages([
                'user_id' => ['Select an active trainer or staff member from this gym and branch.'],
            ]);
        }

        $profile = CompensationProfile::query()->updateOrCreate(
            ['gym_id' => $gym->id, 'user_id' => (int) $data['user_id']],
            [
                ...$data,
                'gym_id' => $gym->id,
                'worker_type' => $selectedTeamMember->getAttribute('compensation_role'),
                'is_active' => $request->boolean('is_active', true),
            ],
        );

        $profile->load(['user:id,name,email,phone,avatar', 'branch:id,gym_id,name']);

        $this->auditLogService->log(
            'gym.compensation.profile.saved',
            'update',
            $request,
            $profile,
            $gym,
            $profile->branch,
            [],
            $profile->toArray(),
        );

        return $this->success($this->serializeProfile($profile), 'Compensation profile saved.');
    }

    public function generate(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $branchId = $this->resolveOptionalBranchId($request, $gym);
        $this->assertPermissions($request, [PermissionName::PaymentsManage->value], $gym, $branchId);

        $data = $request->validate([
            'month' => ['required', 'date_format:Y-m'],
        ]);

        $month = Carbon::createFromFormat('Y-m', $data['month'])->startOfMonth();
        $count = $this->payrollService->generate($gym, $month);

        $statements = PayrollStatement::query()
            ->with([
                'user:id,name,email,phone,avatar',
                'branch:id,gym_id,name',
                'payments' => fn ($query) => $query
                    ->with(['paidBy:id,name,email', 'ledgerEntry'])
                    ->latest('paid_at'),
            ])
            ->where('gym_id', $gym->id)
            ->when($branchId !== null, fn (Builder $query) => $query->where(fn (Builder $scoped) => $scoped
                ->whereNull('branch_id')
                ->orWhere('branch_id', $branchId)))
            ->whereDate('period_start', $month)
            ->orderByDesc('net_payable_amount')
            ->get();

        $this->auditLogService->log(
            'gym.payroll.statements.generated',
            'create',
            $request,
            $gym,
            $gym,
            null,
            [],
            ['month' => $month->format('Y-m'), 'generated_count' => $count],
        );

        return $this->success([
            'month' => $month->format('Y-m'),
            'generated_count' => $count,
            'statements' => $statements->map(fn (PayrollStatement $statement): array => $this->serializeStatement($statement))->values()->all(),
        ], "Generated or refreshed {$count} payout statements.");
    }

    public function showStatement(Request $request, PayrollStatement $statement)
    {
        $gym = $this->resolveGymForSubject($request, (int) $statement->gym_id);
        abort_unless((int) $statement->gym_id === (int) $gym->id, 404);
        $this->assertPermissions($request, [
            PermissionName::PaymentsView->value,
            PermissionName::PaymentsManage->value,
        ], $gym, $statement->branch_id);

        $statement->load([
            'user:id,name,email,phone,avatar',
            'branch:id,gym_id,name',
            'payments' => fn ($query) => $query
                ->with(['paidBy:id,name,email', 'ledgerEntry'])
                ->latest('paid_at'),
        ]);

        $earnings = CommissionEarning::query()
            ->with([
                'recipient:id,name,email,phone,avatar',
                'allocation.membership.member:id,name,email,phone',
                'allocation.membership.membershipPlan:id,name,duration_days,plan_price',
                'payment',
            ])
            ->where('gym_id', $gym->id)
            ->where('recipient_user_id', $statement->user_id)
            ->where('status', 'earned')
            ->whereBetween('earned_at', [
                $statement->period_start->copy()->startOfDay(),
                $statement->period_end->copy()->endOfDay(),
            ])
            ->latest('earned_at')
            ->get();

        return $this->success([
            'statement' => $this->serializeStatement($statement),
            'payments' => $statement->payments->map(fn ($payment): array => $payment->toArray())->values()->all(),
            'earnings' => $earnings->map(fn (CommissionEarning $earning): array => $this->serializeEarning($earning))->values()->all(),
            'can_manage' => $this->canPermissions($request, [PermissionName::PaymentsManage->value], $gym, $statement->branch_id),
        ], 'Payroll statement fetched successfully.');
    }

    public function pay(Request $request, PayrollStatement $statement)
    {
        $gym = $this->resolveGymForSubject($request, (int) $statement->gym_id);
        abort_unless((int) $statement->gym_id === (int) $gym->id, 404);
        $this->assertPermissions($request, [PermissionName::PaymentsManage->value], $gym, $statement->branch_id);

        $data = $request->validate([
            'amount' => ['required', 'numeric', 'min:0.01'],
            'payment_mode' => ['required', 'in:cash,upi,card,bank'],
            'reference' => ['nullable', 'string', 'max:160'],
            'paid_at' => ['required', 'date'],
            'notes' => ['nullable', 'string', 'max:2000'],
        ]);

        $payment = $this->payrollService->pay($statement, $request->user(), $data);
        $payment->load(['paidBy:id,name,email', 'ledgerEntry']);

        $statement = $statement->fresh([
            'user:id,name,email,phone,avatar',
            'branch:id,gym_id,name',
            'payments' => fn ($query) => $query
                ->with(['paidBy:id,name,email', 'ledgerEntry'])
                ->latest('paid_at'),
        ]);

        $this->auditLogService->log(
            'gym.payroll.paid',
            'create',
            $request,
            $payment,
            $gym,
            $statement->branch,
            [],
            $payment->toArray(),
        );

        return $this->success([
            'statement' => $this->serializeStatement($statement),
            'payment' => $payment->toArray(),
        ], 'Payout recorded and posted to the finance ledger.');
    }

    public function updateMembership(Request $request, MemberMembership $memberMembership)
    {
        $gym = $this->resolveGymForSubject($request, (int) $memberMembership->gym_id);
        abort_unless((int) $memberMembership->gym_id === (int) $gym->id, 404);
        $this->assertPermissions($request, [
            PermissionName::PaymentsManage->value,
            PermissionName::MembershipsManage->value,
        ], $gym, $memberMembership->branch_id);

        $data = $request->validate([
            'commissions' => ['nullable', 'array', 'max:10'],
            'commissions.*.recipient_user_id' => ['nullable', 'integer', 'exists:users,id'],
            'commissions.*.recipient_type' => ['nullable', 'in:trainer,staff'],
            'commissions.*.category' => ['nullable', 'in:pt,sales'],
            'commissions.*.calculation_type' => ['nullable', 'in:percentage,fixed'],
            'commissions.*.value' => ['nullable', 'numeric', 'min:0'],
            'commissions.*.recurrence' => ['nullable', 'in:one_time,recurring'],
        ]);

        $this->commissionService->configure($memberMembership, $data['commissions'] ?? []);

        $this->auditLogService->log(
            'gym.membership.commissions.updated',
            'update',
            $request,
            $memberMembership,
            $gym,
            $memberMembership->branch,
            [],
            ['commissions' => $data['commissions'] ?? []],
        );

        $memberMembership = $memberMembership->fresh([
            'member',
            'membershipPlan',
            'branch',
            'approver',
            'commissionAllocations' => fn ($query) => $query
                ->where('status', 'active')
                ->with('recipient:id,name,email,phone,avatar'),
        ]);

        return $this->success([
            'member_membership' => MemberMembershipResource::make($memberMembership),
            'commission_allocations' => $memberMembership->commissionAllocations->map(fn ($allocation): array => $allocation->toArray())->values()->all(),
        ], 'Membership commission split updated.');
    }

    private function resolveGymForSubject(Request $request, int $subjectGymId): Gym
    {
        $explicitGym = $this->scopeResolver->resolveGym($request, false);
        if ($explicitGym) {
            return $explicitGym;
        }

        $gym = Gym::query()->findOrFail($subjectGymId);
        abort_unless($this->scopeResolver->canAccessGym($request->user(), $gym), 403, 'You do not have access to this gym.');

        return $gym;
    }

    private function resolveOptionalBranchId(Request $request, Gym $gym): ?int
    {
        $rawBranchId = $request->integer('branch_id')
            ?: ($request->integer('branch') ?: (int) ($request->header('X-Branch-Id') ?? 0));

        if ($rawBranchId <= 0) {
            return null;
        }

        $branch = Branch::query()->findOrFail($rawBranchId);
        if ((int) $branch->gym_id !== (int) $gym->id) {
            throw ValidationException::withMessages([
                'branch_id' => ['The selected branch does not belong to the selected gym.'],
            ]);
        }

        abort_unless(
            $this->scopeResolver->canAccessBranch($request->user(), $branch),
            403,
            'You do not have access to this branch.',
        );

        return (int) $branch->id;
    }

    /**
     * @return list<int>
     */
    private function accessibleBranchIds(User $user, Gym $gym): array
    {
        return $this->scopeResolver
            ->branchesQuery($user)
            ->where('gym_id', $gym->id)
            ->pluck('branches.id')
            ->map(fn (mixed $id): int => (int) $id)
            ->all();
    }

    /**
     * @param  list<string>  $permissions
     */
    private function assertPermissions(Request $request, array $permissions, Gym $gym, ?int $branchId = null): void
    {
        abort_unless($this->canPermissions($request, $permissions, $gym, $branchId), 403, 'You do not have permission to perform this action.');
    }

    /**
     * @param  list<string>  $permissions
     */
    private function canPermissions(Request $request, array $permissions, Gym $gym, ?int $branchId = null): bool
    {
        /** @var User|null $user */
        $user = $request->user();
        if (! $user) {
            return false;
        }

        if ($user->hasRole(RoleName::PlatformAdmin->value)) {
            return true;
        }

        if (! $this->scopeResolver->canAccessGym($user, $gym)) {
            return false;
        }

        if ($branchId !== null && ! $this->scopeResolver->canAccessBranch($user, $branchId)) {
            return false;
        }

        if ($user->active_role === RoleName::GymOwner->value && (int) $gym->owner_user_id === (int) $user->id) {
            return true;
        }

        return $this->scopedPermissionResolver->hasAnyPermission($user, $permissions, $gym->id, $branchId);
    }

    /**
     * @return array<string, mixed>
     */
    private function serializeProfile(CompensationProfile $profile): array
    {
        $data = $profile->toArray();
        $data['monthly_salary'] = (float) $profile->monthly_salary;
        $data['effective_from'] = $profile->effective_from?->toDateString();
        $data['effective_until'] = $profile->effective_until?->toDateString();

        return $data;
    }

    /**
     * @return array<string, mixed>
     */
    private function serializeStatement(PayrollStatement $statement): array
    {
        $data = $statement->toArray();
        $data['period_start'] = $statement->period_start?->toDateString();
        $data['period_end'] = $statement->period_end?->toDateString();
        $data['salary_amount'] = (float) $statement->salary_amount;
        $data['commission_amount'] = (float) $statement->commission_amount;
        $data['adjustment_amount'] = (float) $statement->adjustment_amount;
        $data['deduction_amount'] = (float) $statement->deduction_amount;
        $data['net_payable_amount'] = (float) $statement->net_payable_amount;
        $data['paid_amount'] = (float) $statement->paid_amount;
        $data['remaining_amount'] = max(0.0, round((float) $statement->net_payable_amount - (float) $statement->paid_amount, 2));

        return $data;
    }

    /**
     * @return array<string, mixed>
     */
    private function serializeEarning(CommissionEarning $earning): array
    {
        $data = $earning->toArray();
        $data['commissionable_collected_amount'] = (float) $earning->commissionable_collected_amount;
        $data['amount'] = (float) $earning->amount;
        $membership = $earning->allocation?->membership;
        $data['membership'] = $membership ? [
            'id' => $membership->id,
            'gym_id' => $membership->gym_id,
            'branch_id' => $membership->branch_id,
            'member_id' => $membership->member_id,
            'membership_plan_id' => $membership->membership_plan_id,
            'pt_custom_fee' => (float) $membership->pt_custom_fee,
            'final_payable_amount' => (float) $membership->final_payable_amount,
            'member' => $membership->member?->only(['id', 'name', 'email', 'phone']),
            'membership_plan' => $membership->membershipPlan?->only(['id', 'name', 'duration_days', 'plan_price']),
            'membershipPlan' => $membership->membershipPlan?->only(['id', 'name', 'duration_days', 'plan_price']),
        ] : null;

        return $data;
    }

    /**
     * @return array<string, mixed>
     */
    private function serializeTeamMember(User $member): array
    {
        $role = (string) ($member->getAttribute('compensation_role') ?? 'staff');
        $branchIds = $member->getAttribute('compensation_branch_ids') ?? [];

        return [
            'id' => $member->id,
            'name' => $member->name,
            'email' => $member->email,
            'phone' => $member->phone,
            'avatar' => $member->avatar,
            'worker_type' => $role,
            'compensation_role' => $role,
            'branch_id' => $member->managedTrainerProfile?->branch_id ?? ($branchIds[0] ?? null),
            'compensation_branch_ids' => $branchIds,
            'branches' => $member->relationLoaded('branches')
                ? $member->branches->map(fn (Branch $branch): array => [
                    'id' => $branch->id,
                    'name' => $branch->name,
                ])->values()->all()
                : [],
        ];
    }
}
