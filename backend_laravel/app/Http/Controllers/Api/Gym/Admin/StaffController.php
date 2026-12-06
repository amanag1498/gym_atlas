<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Enums\PermissionName;
use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Gym\Admin\StoreStaffRequest;
use App\Http\Requests\Gym\Admin\UpdateStaffRequest;
use App\Http\Resources\User\UserResource;
use App\Models\Gym;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Authorization\ScopeResolver;
use App\Services\Gym\StaffManagementService;
use App\Services\Users\ManagedUserService;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;

class StaffController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
        private readonly ManagedUserService $managedUserService,
        private readonly AuditLogService $auditLogService,
        private readonly StaffManagementService $staffManagementService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->resolveGym($request);
        $branch = $this->scopeResolver->resolveBranch($request);
        $query = User::query()
            ->with([
                'gyms',
                'branches',
                'roles',
                'permissions',
                'staffAssignments' => fn ($q) => $q->where('gym_id', $gym->id)->with(['gym', 'branch']),
            ])
            ->whereHas('gyms', fn (Builder $builder) => $builder->where('gyms.id', $gym->id))
            ->whereHas('roles', fn (Builder $builder) => $builder->whereIn('name', [
                RoleName::BranchManager->value,
                RoleName::GymStaff->value,
            ]));

        if ($branch) {
            $query->whereHas('branches', fn (Builder $builder) => $builder->where('branches.id', $branch->id));
        } elseif (! in_array($request->user()?->active_role, [RoleName::PlatformAdmin->value, RoleName::GymOwner->value], true)) {
            $query->whereHas('branches', fn (Builder $builder) => $builder->whereIn('branches.id', $this->accessibleBranchIds($request, $gym)));
        }

        if ($request->filled('search')) {
            $search = '%'.$request->string('search')->trim().'%';
            $hasPhoneColumn = $this->staffManagementService->hasPhoneColumn();
            $query->where(function (Builder $builder) use ($search, $hasPhoneColumn): void {
                $builder->where('name', 'like', $search)
                    ->orWhere('email', 'like', $search);

                if ($hasPhoneColumn) {
                    $builder->orWhere('phone', 'like', $search);
                }
            });
        }

        $paginator = $query->latest('id')->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($paginator, UserResource::collection($paginator->getCollection()));
    }

    public function eligibleUsers(Request $request)
    {
        $gym = $this->resolveGym($request);
        $this->assertStaffManageAllowed($request, $gym);

        $validated = $request->validate([
            'q' => ['required', 'string', 'min:2', 'max:100'],
        ]);
        $search = '%'.trim($validated['q']).'%';
        $hasPhoneColumn = $this->staffManagementService->hasPhoneColumn();

        $users = $this->eligibleExistingUsersQuery($gym)
            ->where(function (Builder $query) use ($search, $hasPhoneColumn): void {
                $query->where('name', 'like', $search)
                    ->orWhere('email', 'like', $search);

                if ($hasPhoneColumn) {
                    $query->orWhere('phone', 'like', $search);
                }
            })
            ->orderBy('name')
            ->limit(20)
            ->get()
            ->map(fn (User $user): array => $this->existingUserSearchItem($user))
            ->values();

        return $this->success($users, 'Eligible staff users fetched successfully.');
    }

    public function store(StoreStaffRequest $request)
    {
        $gym = $this->resolveGym($request);
        $this->assertStaffManageAllowed($request, $gym);
        $payload = $this->normalizedPayload($request, $gym);
        $this->assertBranchesInScope($request, $gym, $payload['branch_ids'] ?? []);
        $this->staffManagementService->assertRoleAssignmentAllowed($request, $payload['role']);
        $this->staffManagementService->assertRoleScopeValid($payload['role'], $payload['branch_ids'] ?? []);
        $this->staffManagementService->assertPermissionGrantAllowed($request, $gym, $payload['custom_permissions'] ?? []);
        $existingUser = isset($payload['existing_user_id']) ? User::query()->find($payload['existing_user_id']) : null;
        $user = $this->managedUserService->upsertStaff($existingUser, $gym, $payload);

        $this->auditLogService->log(
            event: 'gym.staff.created',
            action: 'create',
            request: $request,
            subject: $user,
            gym: $gym,
            newValues: $user->toArray(),
        );

        return $this->success(UserResource::make($this->loadStaffRelations($user, $gym)), 'Staff created successfully.', 201);
    }

    public function show(Request $request, User $staff)
    {
        $gym = $this->resolveGym($request);
        $this->assertStaffAccessible($request, $gym, $staff);

        return $this->success(UserResource::make($this->loadStaffRelations($staff, $gym, true)));
    }

    public function update(UpdateStaffRequest $request, User $staff)
    {
        $gym = $this->resolveGym($request);
        $this->assertStaffManageAllowed($request, $gym);
        $this->assertStaffAccessible($request, $gym, $staff);

        $oldValues = $staff->load(['gyms', 'branches', 'roles', 'permissions'])->toArray();
        $payload = $this->normalizedPayload($request, $gym, $staff);
        $this->assertBranchesInScope($request, $gym, $payload['branch_ids'] ?? []);
        $this->staffManagementService->assertRoleAssignmentAllowed($request, $payload['role']);
        $this->staffManagementService->assertRoleScopeValid($payload['role'], $payload['branch_ids'] ?? []);
        $this->staffManagementService->assertPermissionGrantAllowed($request, $gym, $payload['custom_permissions'] ?? []);
        $user = $this->managedUserService->upsertStaff($staff, $gym, $payload);

        $this->auditLogService->log(
            event: 'gym.staff.updated',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            oldValues: $oldValues,
            newValues: $user->toArray(),
        );

        return $this->success(UserResource::make($this->loadStaffRelations($user, $gym)));
    }

    public function activate(Request $request, User $staff)
    {
        $gym = $this->resolveGym($request);
        $this->assertStaffManageAllowed($request, $gym);
        $this->assertStaffAccessible($request, $gym, $staff);

        $oldValues = $staff->only(['is_active']);
        $user = $this->managedUserService->setStaffActive($staff, $gym, true);

        $this->auditLogService->log(
            event: 'gym.staff.status.updated',
            action: 'update',
            request: $request,
            subject: $staff,
            gym: $gym,
            oldValues: $oldValues,
            newValues: $user->only(['is_active']),
        );

        return $this->success(UserResource::make($this->loadStaffRelations($user, $gym)), 'Staff activated successfully.');
    }

    public function deactivate(Request $request, User $staff)
    {
        $gym = $this->resolveGym($request);
        $this->assertStaffManageAllowed($request, $gym);
        $this->assertStaffAccessible($request, $gym, $staff);

        $oldValues = $staff->only(['is_active']);
        $user = $this->managedUserService->setStaffActive($staff, $gym, false);

        $this->auditLogService->log(
            event: 'gym.staff.status.updated',
            action: 'update',
            request: $request,
            subject: $staff,
            gym: $gym,
            oldValues: $oldValues,
            newValues: $user->only(['is_active']),
        );

        return $this->success(UserResource::make($this->loadStaffRelations($user, $gym)), 'Staff deactivated successfully.');
    }

    public function destroy(Request $request, User $staff)
    {
        $gym = $this->resolveGym($request);
        $this->assertStaffManageAllowed($request, $gym);
        $this->assertStaffAccessible($request, $gym, $staff);

        $oldValues = $staff->load(['roles', 'branches', 'gyms'])->toArray();
        $user = $this->managedUserService->removeStaff($staff, $gym);

        $this->auditLogService->log(
            event: 'gym.staff.removed',
            action: 'delete',
            request: $request,
            subject: $staff,
            gym: $gym,
            oldValues: $oldValues,
            newValues: $user->fresh(['roles', 'branches', 'gyms'])->toArray(),
        );

        return $this->success(null, 'Staff member removed from this gym successfully.');
    }

    private function resolveGym(Request $request): Gym
    {
        /** @var Gym $gym */
        $gym = $this->scopeResolver->resolveGym($request, true);

        return $gym;
    }

    private function loadStaffRelations(User $user, Gym $gym, bool $withActivityLogs = false): User
    {
        $relations = [
            'gyms',
            'branches',
            'roles',
            'permissions',
            'staffAssignments' => fn ($q) => $q->where('gym_id', $gym->id)->with(['gym', 'branch']),
        ];

        if ($withActivityLogs) {
            $relations[] = 'activityLogs';
        }

        return $user->load($relations);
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

    private function assertStaffManageAllowed(Request $request, Gym $gym): void
    {
        $user = $request->user();
        abort_if(! $user, 403);
        $user->loadMissing(['gyms', 'branches']);

        abort_unless(
            $this->scopedPermissionResolver->hasPermission($user, PermissionName::StaffManage->value, $gym->id),
            403,
            'You do not have permission to manage staff.',
        );
    }

    /**
     * @param  array<int, mixed>  $branchIds
     */
    private function assertBranchesInScope(Request $request, Gym $gym, array $branchIds): void
    {
        $accessibleBranchIds = $this->accessibleBranchIds($request, $gym);

        foreach ($branchIds as $branchId) {
            abort_unless(in_array((int) $branchId, $accessibleBranchIds, true), 422);
        }
    }

    private function assertStaffAccessible(Request $request, Gym $gym, User $staff): void
    {
        abort_unless($staff->gyms()->where('gyms.id', $gym->id)->exists(), 404);

        if (in_array($request->user()?->active_role, [RoleName::PlatformAdmin->value, RoleName::GymOwner->value], true)) {
            return;
        }

        $accessibleBranchIds = $this->accessibleBranchIds($request, $gym);
        $staffBranchIds = $staff->branches()->where('branches.gym_id', $gym->id)->pluck('branches.id')->map(fn ($id): int => (int) $id)->all();

        abort_unless(array_intersect($accessibleBranchIds, $staffBranchIds) !== [], 403);
    }

    private function currentStaffRole(User $staff): string
    {
        foreach ([RoleName::BranchManager->value, RoleName::GymStaff->value] as $role) {
            if ($staff->hasRole($role)) {
                return $role;
            }
        }

        return RoleName::GymStaff->value;
    }

    /**
     * @return array<string, mixed>
     */
    private function normalizedPayload(Request $request, Gym $gym, ?User $staff = null): array
    {
        $payload = $request->validated();
        $existingUser = $request->filled('existing_user_id')
            ? User::query()->find($request->validated('existing_user_id'))
            : null;
        $gymPivot = $staff?->gyms()->where('gyms.id', $gym->id)->first()?->pivot;

        if ($existingUser) {
            $payload['name'] = $existingUser->name;
            $payload['email'] = $existingUser->email;
            $payload['avatar'] = $existingUser->avatar;
            if ($this->staffManagementService->hasPhoneColumn()) {
                $payload['phone'] = $existingUser->phone;
            }
        } else {
            $payload['name'] = $request->validated('name', $staff?->name);
            $payload['email'] = $request->validated('email', $staff?->email);
            $payload['avatar'] = $request->validated('avatar', $staff?->avatar);
            if ($this->staffManagementService->hasPhoneColumn()) {
                $payload['phone'] = $request->has('phone')
                    ? $request->validated('phone')
                    : $staff?->phone;
            }
            if ($request->filled('password')) {
                $payload['password'] = $request->validated('password');
            }
        }

        if (! $existingUser && $request->hasFile('profile_photo')) {
            $storedPath = $request->file('profile_photo')->store('staff-profile-photos', 'public');
            $payload['avatar'] = $request->getSchemeAndHttpHost().Storage::url($storedPath);
        }
        unset($payload['profile_photo']);

        $payload['role'] = $request->validated('role', $staff ? $this->currentStaffRole($staff) : RoleName::GymStaff->value);
        $payload['branch_ids'] = $request->has('branch_ids')
            ? $request->validated('branch_ids', [])
            : ($staff ? $staff->branches()->where('branches.gym_id', $gym->id)->pluck('branches.id')->all() : []);
        $payload['custom_permissions'] = $request->boolean('custom_permissions_present') || $request->has('custom_permissions')
            ? $request->validated('custom_permissions', [])
            : ($staff
                ? $this->staffManagementService->decodePermissions($gymPivot?->custom_permissions)
                : $this->staffManagementService->defaultCustomPermissions($gym));
        $payload['is_active'] = $request->filled('status')
            ? $request->validated('status') === 'active'
            : ($staff?->is_active ?? true);

        return $payload;
    }

    private function eligibleExistingUsersQuery(Gym $gym): Builder
    {
        return User::query()
            ->where('is_active', true)
            ->whereDoesntHave('gyms', fn (Builder $builder) => $builder->where('gyms.id', $gym->id));
    }

    /**
     * @return array<string, mixed>
     */
    private function existingUserSearchItem(User $user): array
    {
        $description = $user->email;

        if ($this->staffManagementService->hasPhoneColumn() && filled($user->phone)) {
            $description .= ' • '.$user->phone;
        }

        return [
            'id' => $user->id,
            'label' => $user->name,
            'description' => $description,
            'avatar' => $user->avatar,
            'name' => $user->name,
            'email' => $user->email,
            'phone' => $this->staffManagementService->hasPhoneColumn() ? $user->phone : null,
        ];
    }
}
