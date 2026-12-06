<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Gym\Admin\AssignTrainerMembersRequest;
use App\Http\Requests\Gym\Admin\StoreTrainerRequest;
use App\Http\Requests\Gym\Admin\UpdateTrainerRequest;
use App\Http\Resources\User\UserResource;
use App\Models\ActivityLog;
use App\Models\AttendanceLog;
use App\Models\Gym;
use App\Models\TrainerProfile;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Audit\AuditTimelineService;
use App\Services\Authorization\ScopeResolver;
use App\Services\Gym\TrainerManagementService;
use App\Services\Members\TrainerEmailInvitationService;
use App\Services\Users\ManagedUserService;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

class TrainerController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ManagedUserService $managedUserService,
        private readonly AuditLogService $auditLogService,
        private readonly AuditTimelineService $auditTimelineService,
        private readonly TrainerManagementService $trainerManagementService,
        private readonly TrainerEmailInvitationService $trainerEmailInvitationService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->resolveGym($request);
        $branchIds = $this->accessibleBranchIds($request, $gym);
        $includeGymLevelTrainers = in_array(
            $request->user()->active_role,
            [RoleName::PlatformAdmin->value, RoleName::GymOwner->value],
            true,
        );

        $query = User::query()
            ->with([
                'gyms',
                'branches',
                'roles',
                'permissions',
                'managedTrainerProfile.gym',
                'managedTrainerProfile.branch',
                'assignedMembers' => fn ($builder) => $builder->where('gym_id', $gym->id)->with('user'),
            ])
            ->withCount([
                'assignedMembers as assigned_members_count' => fn (Builder $builder) => $builder->where('gym_id', $gym->id),
            ])
            ->whereHas('managedTrainerProfile', function (Builder $builder) use ($gym, $branchIds, $includeGymLevelTrainers): void {
                $builder->where('gym_id', $gym->id)
                    ->where(function (Builder $branchQuery) use ($branchIds, $includeGymLevelTrainers): void {
                        $branchQuery->whereIn('branch_id', $branchIds);

                        if ($includeGymLevelTrainers) {
                            $branchQuery->orWhereNull('branch_id');
                        }
                    });
            })
            ->latest('id');

        if ($request->filled('search')) {
            $search = '%'.$request->string('search').'%';
            $hasPhoneColumn = $this->trainerManagementService->hasPhoneColumn();

            $query->where(function (Builder $builder) use ($search, $hasPhoneColumn): void {
                $builder->where('name', 'like', $search)
                    ->orWhere('email', 'like', $search);

                if ($hasPhoneColumn) {
                    $builder->orWhere('phone', 'like', $search);
                }
            });
        }

        if ($request->filled('branch_id')) {
            $query->whereHas('managedTrainerProfile', fn (Builder $builder) => $builder->where('branch_id', $request->integer('branch_id')));
        }

        if ($request->filled('status')) {
            $query->whereHas('managedTrainerProfile', fn (Builder $builder) => $builder->where('status', $request->string('status')->toString()));
        }

        if ($request->filled('specialization')) {
            $specialization = $request->string('specialization')->toString();
            $query->whereHas('managedTrainerProfile', function (Builder $builder) use ($specialization): void {
                $builder->where('specialization', 'like', '%'.$specialization.'%')
                    ->orWhereJsonContains('specializations', $specialization);
            });
        }

        $paginator = $query->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($paginator, UserResource::collection($paginator->getCollection()));
    }

    public function eligibleUsers(Request $request)
    {
        $gym = $this->resolveGym($request);
        $validated = $request->validate([
            'q' => ['required', 'string', 'min:2', 'max:100'],
        ]);
        $email = strtolower(trim($validated['q']));
        if (! filter_var($email, FILTER_VALIDATE_EMAIL)) {
            return $this->success([], 'Eligible trainer users fetched successfully.');
        }

        $users = $this->trainerManagementService->existingUsersQuery($gym)
            ->whereRaw('LOWER(email) = ?', [$email])
            ->limit(20)
            ->get()
            ->map(fn (User $user): array => $this->existingUserSearchItem($user))
            ->values();

        return $this->success($users, 'Eligible trainer users fetched successfully.');
    }

    public function store(StoreTrainerRequest $request)
    {
        $gym = $this->resolveGym($request);
        $payload = $this->normalizedPayload($request);
        $this->assertBranchWithinScope($request, $gym, $payload['branch_id'] ?? null);

        $invitation = $this->trainerEmailInvitationService->invite($request->user(), $gym, $payload);
        $approvalChannel = $invitation->invited_user_id ? 'in_app' : 'email';
        $message = $approvalChannel === 'in_app'
            ? 'Trainer approval request sent in the trainer app.'
            : 'Trainer approval email sent. The trainer will be created after approval.';

        return $this->success([
            'invitation_id' => $invitation->id,
            'approval_channel' => $approvalChannel,
        ], $message, 202);
    }

    public function show(Request $request, User $trainer)
    {
        $gym = $this->resolveGym($request);
        $profile = $this->assertTrainerAccessible($request, $gym, $trainer);

        $trainer->load([
            'gyms',
            'branches',
            'roles',
            'permissions',
            'managedTrainerProfile.gym',
            'managedTrainerProfile.branch',
            'assignedMembers' => fn ($builder) => $builder
                ->where('gym_id', $gym->id)
                ->when($profile->branch_id, fn (Builder $branchQuery) => $branchQuery->where('branch_id', $profile->branch_id))
                ->with('user'),
        ]);

        $assignedMemberIds = $trainer->assignedMembers
            ->pluck('user_id')
            ->filter()
            ->values();

        $assignedMembersPayload = $trainer->assignedMembers->map(fn ($mp): array => [
            'id' => $mp->user_id,
            'name' => $mp->user?->name,
            'email' => $mp->user?->email,
            'membership_status' => $mp->membership_status,
            'branch_id' => $mp->branch_id,
        ])->values()->all();

        $monthlyAttendanceCount = AttendanceLog::query()
            ->where('gym_id', $gym->id)
            ->whereIn('member_id', $assignedMemberIds)
            ->whereBetween('checked_in_at', [now()->startOfMonth(), now()->endOfMonth()])
            ->count();

        $membersWithAttendance = AttendanceLog::query()
            ->where('gym_id', $gym->id)
            ->whereIn('member_id', $assignedMemberIds)
            ->whereBetween('checked_in_at', [now()->startOfMonth(), now()->endOfMonth()])
            ->distinct('member_id')
            ->count('member_id');

        $activityLogsQuery = ActivityLog::query()
            ->with('actor')
            ->where('gym_id', $gym->id)
            ->where(function (Builder $builder) use ($trainer): void {
                $builder->where('actor_user_id', $trainer->id)
                    ->orWhere(function (Builder $nested) use ($trainer): void {
                        $nested->where('subject_type', $trainer->getMorphClass())
                            ->where('subject_id', $trainer->id);
                    });
            });

        $recentActivityCount = (clone $activityLogsQuery)
            ->where('occurred_at', '>=', now()->subDays(30))
            ->count();

        $activityTimeline = $this->auditTimelineService->forActivityLogs(
            (clone $activityLogsQuery)
                ->latest('occurred_at')
                ->take(12)
                ->get()
        );

        return $this->successWithMeta(
            UserResource::make($trainer),
            [
                'assigned_members_count' => count($assignedMembersPayload),
                'assigned_members' => $assignedMembersPayload,
                'performance_snapshot' => [
                    'monthly_attendance_count' => $monthlyAttendanceCount,
                    'members_with_attendance' => $membersWithAttendance,
                    'recent_activity_count' => $recentActivityCount,
                ],
                'activity_timeline' => $activityTimeline,
            ],
        );
    }

    public function update(UpdateTrainerRequest $request, User $trainer)
    {
        $gym = $this->resolveGym($request);
        $profile = $this->assertTrainerAccessible($request, $gym, $trainer);
        $payload = $this->normalizedPayload($request, $trainer, $profile);
        $this->assertBranchWithinScope($request, $gym, $payload['branch_id'] ?? $profile->branch_id);

        $oldValues = $trainer->load(['gyms', 'branches', 'roles', 'permissions', 'managedTrainerProfile'])->toArray();
        $user = $this->managedUserService->upsertTrainer($trainer, $gym, $payload);

        $this->auditLogService->log(
            event: 'gym.trainer.updated',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            branch: $user->managedTrainerProfile?->branch,
            oldValues: $oldValues,
            newValues: $user->fresh(['managedTrainerProfile', 'branches', 'roles'])->toArray(),
        );

        return $this->success(
            UserResource::make($user->load([
                'managedTrainerProfile.gym',
                'managedTrainerProfile.branch',
                'assignedMembers' => fn ($builder) => $builder->where('gym_id', $gym->id)->with('user'),
            ])),
            'Trainer updated successfully.'
        );
    }

    public function activate(Request $request, User $trainer)
    {
        $gym = $this->resolveGym($request);
        $profile = $this->assertTrainerAccessible($request, $gym, $trainer);
        $oldValues = ['is_active' => $profile->is_active, 'status' => $profile->status];
        $user = $this->managedUserService->setTrainerActive($trainer, $gym, true);

        $this->auditLogService->log(
            event: 'gym.trainer.status.updated',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            branch: $profile->branch,
            oldValues: $oldValues,
            newValues: $user->managedTrainerProfile?->only(['is_active', 'status']),
        );

        return $this->success(UserResource::make($user->load(['managedTrainerProfile.branch'])), 'Trainer activated successfully.');
    }

    public function deactivate(Request $request, User $trainer)
    {
        $gym = $this->resolveGym($request);
        $profile = $this->assertTrainerAccessible($request, $gym, $trainer);
        $oldValues = ['is_active' => $profile->is_active, 'status' => $profile->status];
        $user = $this->managedUserService->setTrainerActive($trainer, $gym, false);

        $this->auditLogService->log(
            event: 'gym.trainer.released',
            action: 'update',
            request: $request,
            subject: $user,
            gym: $gym,
            branch: $profile->branch,
            oldValues: $oldValues,
            newValues: $user->managedTrainerProfile?->only(['gym_id', 'branch_id', 'is_active', 'status', 'verification_status']),
        );

        return $this->success(
            UserResource::make($user->load(['managedTrainerProfile.branch'])),
            'Trainer released from this gym and moved to independent access.'
        );
    }

    public function assignMembers(AssignTrainerMembersRequest $request, User $trainer)
    {
        $gym = $this->resolveGym($request);
        $profile = $this->assertTrainerAccessible($request, $gym, $trainer);
        $memberIds = collect($request->validated('member_ids'))->map(fn (mixed $id): int => (int) $id)->unique()->values()->all();
        $profiles = $this->trainerManagementService->scopedMemberProfilesForAssignment(
            $gym,
            $profile,
            $memberIds,
            $this->accessibleBranchIds($request, $gym),
        );

        abort_unless($profiles->count() === count($memberIds), 422);

        DB::transaction(function () use ($profiles, $trainer, $request, $gym, $profile): void {
            foreach ($profiles as $memberProfile) {
                $oldValues = $memberProfile->toArray();
                $memberProfile->update([
                    'assigned_trainer_user_id' => $trainer->id,
                    'assigned_trainer_id' => $trainer->id,
                ]);

                $this->auditLogService->log(
                    event: 'gym.member.updated',
                    action: 'update',
                    request: $request,
                    subject: $memberProfile->user,
                    gym: $gym,
                    branch: $profile->branch,
                    oldValues: ['member_profile' => $oldValues],
                    newValues: ['member_profile' => $memberProfile->fresh()->toArray()],
                );
            }
        });

        $trainer->load([
            'managedTrainerProfile.branch',
            'assignedMembers' => fn ($builder) => $builder->where('gym_id', $gym->id)->with('user'),
        ]);

        return $this->success(
            UserResource::make($trainer),
            'Members assigned to trainer successfully.'
        );
    }

    public function destroy(Request $request, User $trainer)
    {
        $gym = $this->resolveGym($request);
        $this->assertTrainerAccessible($request, $gym, $trainer);

        $oldValues = $trainer->load(['gyms', 'branches', 'roles', 'permissions', 'managedTrainerProfile'])->toArray();
        $this->managedUserService->removeTrainer($trainer, $gym);

        $this->auditLogService->log(
            event: 'gym.trainer.deleted',
            action: 'delete',
            request: $request,
            subject: $trainer,
            gym: $gym,
            oldValues: $oldValues,
        );

        return $this->success(null, 'Trainer removed successfully.');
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

    private function assertBranchWithinScope(Request $request, Gym $gym, ?int $branchId): void
    {
        if ($branchId === null) {
            return;
        }

        abort_unless(in_array($branchId, $this->accessibleBranchIds($request, $gym), true), 422);
    }

    private function assertTrainerAccessible(Request $request, Gym $gym, User $trainer): TrainerProfile
    {
        $profile = TrainerProfile::query()
            ->where('user_id', $trainer->id)
            ->where('gym_id', $gym->id)
            ->firstOrFail();

        if ($profile->branch_id !== null) {
            abort_unless(in_array((int) $profile->branch_id, $this->accessibleBranchIds($request, $gym), true), 403);
        }

        return $profile;
    }

    /**
     * @return array<string, mixed>
     */
    private function normalizedPayload(Request $request, ?User $trainer = null, ?TrainerProfile $profile = null): array
    {
        $payload = $request->validated();
        $existingUser = $request->filled('existing_user_id')
            ? User::query()->find($request->validated('existing_user_id'))
            : null;

        if ($existingUser) {
            $payload['name'] = $existingUser->name;
            $payload['email'] = $existingUser->email;
            $payload['avatar'] = $existingUser->avatar;
            if ($this->trainerManagementService->hasPhoneColumn()) {
                $payload['phone'] = $existingUser->phone;
            }
            $payload['gender'] = $existingUser->gender;
            $payload['date_of_birth'] = $existingUser->date_of_birth?->toDateString();
        } else {
            $payload['name'] = $request->validated('name', $trainer?->name);
            $payload['email'] = $request->validated('email', $trainer?->email);
            if ($this->trainerManagementService->hasPhoneColumn() && $request->has('phone')) {
                $payload['phone'] = $request->validated('phone');
            }
        }

        if (! $existingUser && $request->hasFile('profile_photo')) {
            $storedPath = $request->file('profile_photo')->store('trainer-profile-photos', 'public');
            $photoUrl = $request->getSchemeAndHttpHost().Storage::url($storedPath);
            $payload['avatar'] = $photoUrl;
            $payload['profile_photo_url'] = $photoUrl;
        } elseif ($existingUser) {
            $payload['profile_photo_url'] = $existingUser->avatar;
        } else {
            $payload['profile_photo_url'] = $request->validated(
                'profile_photo_url',
                $profile?->profile_photo_url ?? $request->validated('avatar', $trainer?->avatar)
            );
        }
        unset($payload['profile_photo']);

        $specializations = $request->validated('specializations', $profile?->specializations ?? []);
        $payload['gender'] = $existingUser
            ? $existingUser->gender
            : $request->validated('gender', $trainer?->gender);
        $payload['date_of_birth'] = $existingUser
            ? $existingUser->date_of_birth?->toDateString()
            : $request->validated('date_of_birth', $trainer?->date_of_birth?->toDateString());
        $payload['specializations'] = $specializations;
        $payload['specialization'] = $specializations[0] ?? $request->validated('specialization', $profile?->specialization);
        $payload['branch_id'] = $request->validated('branch_id', $profile?->branch_id);
        $payload['bio'] = $request->validated('bio', $profile?->bio);
        $payload['experience_years'] = $request->validated('experience_years', $profile?->experience_years ?? 0);
        $payload['certifications'] = $request->validated('certifications', $profile?->certifications ?? []);
        $payload['languages'] = $request->validated('languages', $profile?->languages ?? []);
        $payload['availability_notes'] = $request->validated('availability_notes', $profile?->availability_notes);
        $payload['is_active'] = $request->validated('is_active', $profile?->is_active ?? true);

        return $payload;
    }

    /**
     * @return array<string, mixed>
     */
    private function existingUserSearchItem(User $user): array
    {
        $role = $user->hasRole(RoleName::Member->value) ? 'Existing member' : 'Trainer user';
        $description = $user->email;

        if ($this->trainerManagementService->hasPhoneColumn() && filled($user->phone)) {
            $description .= ' • '.$user->phone;
        }

        return [
            'id' => $user->id,
            'label' => $user->name,
            'description' => $description.' • '.$role,
            'avatar' => $user->avatar,
            'name' => $user->name,
            'email' => $user->email,
            'phone' => $this->trainerManagementService->hasPhoneColumn() ? $user->phone : null,
        ];
    }
}
