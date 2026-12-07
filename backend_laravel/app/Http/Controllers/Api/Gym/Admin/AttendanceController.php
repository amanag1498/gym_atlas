<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Attendance\BiometricAttendanceRequest;
use App\Http\Requests\Attendance\ManualAttendanceRequest;
use App\Http\Resources\Attendance\AttendanceLogResource;
use App\Http\Resources\User\UserResource;
use App\Models\AttendanceCorrectionRequest;
use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\User;
use App\Services\Attendance\AttendanceCorrectionService;
use App\Services\Attendance\AttendanceService;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Authorization\ScopeResolver;
use App\Services\Members\GymMemberAccessService;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpKernel\Exception\HttpException;

class AttendanceController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
        private readonly AttendanceService $attendanceService,
        private readonly AttendanceCorrectionService $attendanceCorrectionService,
        private readonly AuditLogService $auditLogService,
        private readonly GymMemberAccessService $gymMemberAccessService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->resolveGym($request);
        $scopedBranch = $this->scopeResolver->resolveBranch($request, false);
        $this->assertAttendanceViewAccess($request, $gym, $scopedBranch?->id);
        $accessibleBranchIds = $this->accessibleBranchIds($request, $gym);
        $targetBranchId = $request->integer('branch_id') ?: $scopedBranch?->id;
        $this->attendanceService->autoCheckoutExpiredVisits(
            $gym->id,
            $targetBranchId ? [$targetBranchId] : $accessibleBranchIds,
        );
        $searchInput = trim($request->string('member_search')->toString() ?: $request->string('search')->toString());
        $query = AttendanceLog::query()
            ->with(['member', 'checkedInByUser', 'branch'])
            ->where('gym_id', $gym->id)
            ->whereIn('branch_id', $accessibleBranchIds)
            ->when($request->filled('branch_id') || $scopedBranch, fn ($builder) => $builder->where('branch_id', $targetBranchId))
            ->when($request->filled('member_id'), fn ($builder) => $builder->where('member_id', $request->integer('member_id')))
            ->when($request->filled('check_in_method'), fn ($builder) => $builder->where('check_in_method', $request->string('check_in_method')))
            ->when($searchInput !== '', function ($builder) use ($searchInput): void {
                $like = '%'.$searchInput.'%';
                $hasPhone = Schema::hasColumn('users', 'phone');
                $builder->whereHas('member', function ($memberQuery) use ($like, $hasPhone): void {
                    $memberQuery->where('name', 'like', $like)
                        ->orWhere('email', 'like', $like);
                    if ($hasPhone) {
                        $memberQuery->orWhere('phone', 'like', $like);
                    }
                });
            })
            ->latest('checked_in_at');

        $this->applyAttendanceDateFilters($query, $request, $gym);

        $paginator = $query->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($paginator, AttendanceLogResource::collection($paginator->getCollection()), 'Attendance history fetched successfully.');
    }

    public function today(Request $request)
    {
        $gym = $this->resolveGym($request);
        $branch = $this->scopeResolver->resolveBranch($request);
        $this->assertAttendanceViewAccess($request, $gym, $branch?->id);
        $scopedBranchIds = $branch ? [(int) $branch->id] : $this->accessibleBranchIds($request, $gym);
        $this->attendanceService->autoCheckoutExpiredVisits($gym->id, $scopedBranchIds);

        [$dayStart, $dayEnd] = $this->attendanceService->localDayBounds($gym, $branch);
        $query = AttendanceLog::query()
            ->with(['member', 'checkedInByUser', 'branch'])
            ->where('gym_id', $gym->id)
            ->whereBetween('checked_in_at', [$dayStart, $dayEnd])
            ->whereIn('branch_id', $scopedBranchIds);

        $todaySearch = trim($request->string('member_search')->toString() ?: $request->string('search')->toString());
        $query
            ->when($request->filled('member_id'), fn ($builder) => $builder->where('member_id', $request->integer('member_id')))
            ->when($request->filled('check_in_method'), fn ($builder) => $builder->where('check_in_method', $request->string('check_in_method')->toString()))
            ->when($todaySearch !== '', function ($builder) use ($todaySearch): void {
                $like = '%'.$todaySearch.'%';
                $hasPhone = Schema::hasColumn('users', 'phone');
                $builder->whereHas('member', function ($memberQuery) use ($like, $hasPhone): void {
                    $memberQuery->where('name', 'like', $like)
                        ->orWhere('email', 'like', $like);
                    if ($hasPhone) {
                        $memberQuery->orWhere('phone', 'like', $like);
                    }
                });
            });

        $paginator = $query
            ->latest('checked_in_at')
            ->latest('id')
            ->paginate($request->integer('per_page', 20));

        $currentPresence = $this->currentPresence($gym->id, $scopedBranchIds);
        $pendingCorrectionsCount = AttendanceCorrectionRequest::query()
            ->where('gym_id', $gym->id)
            ->whereIn('branch_id', $scopedBranchIds)
            ->where('status', 'pending')
            ->count();

        return $this->successWithMeta([
            'count' => $paginator->total(),
            'items' => AttendanceLogResource::collection($paginator->getCollection()),
        ], [
            'pagination' => [
                'current_page' => $paginator->currentPage(),
                'from' => $paginator->firstItem(),
                'last_page' => $paginator->lastPage(),
                'path' => $paginator->path(),
                'per_page' => $paginator->perPage(),
                'to' => $paginator->lastItem(),
                'total' => $paginator->total(),
            ],
            'current_presence' => AttendanceLogResource::collection($currentPresence),
            'pending_corrections_count' => $pendingCorrectionsCount,
        ], 'Today check-ins fetched successfully.');
    }

    public function checkout(Request $request, AttendanceLog $attendanceLog)
    {
        $gym = $this->resolveGym($request);
        $this->assertAttendanceManageAccess($request, $gym, $attendanceLog->branch_id);
        $branchIds = $this->accessibleBranchIds($request, $gym);
        abort_unless(
            (int) $attendanceLog->gym_id === (int) $gym->id
                && in_array((int) $attendanceLog->branch_id, $branchIds, true),
            404,
        );

        if ($attendanceLog->checked_out_at !== null) {
            return $this->success(
                AttendanceLogResource::make($attendanceLog->load(['member', 'checkedInByUser', 'branch'])),
                'This attendance visit is already checked out.',
            );
        }

        $before = $attendanceLog->toArray();
        $windowEnd = $attendanceLog->attendance_window_ends_at
            ?: $this->attendanceService->resolveWindowEndsAt($attendanceLog->checked_in_at);
        $now = now();

        if ($windowEnd->lte($now)) {
            $attendanceLog->forceFill([
                'attendance_window_ends_at' => $windowEnd,
                'checked_out_at' => $windowEnd,
                'checkout_source' => AttendanceService::CHECKOUT_SOURCE_SYSTEM_AUTO,
                'checked_out_by' => null,
            ])->save();
        } else {
            $checkoutAt = $now;
            if ($checkoutAt->lt($attendanceLog->checked_in_at)) {
                $checkoutAt = $attendanceLog->checked_in_at;
            }
            if ($checkoutAt->gt($windowEnd)) {
                $checkoutAt = $windowEnd;
            }

            $attendanceLog->forceFill([
                'attendance_window_ends_at' => $windowEnd,
                'checked_out_at' => $checkoutAt,
                'checkout_source' => AttendanceService::CHECKOUT_SOURCE_MANUAL,
                'checked_out_by' => $request->user()?->id,
                'last_presence_at' => $attendanceLog->check_in_method === 'smart_attendance'
                    ? $checkoutAt
                    : $attendanceLog->last_presence_at,
            ])->save();
        }

        $this->auditLogService->log(
            event: 'gym.attendance.checked_out',
            action: 'update',
            request: $request,
            subject: $attendanceLog,
            gym: $gym,
            branch: $attendanceLog->branch,
            oldValues: $before,
            newValues: $attendanceLog->fresh()->toArray(),
        );

        $attendanceLog->load(['member', 'checkedInByUser', 'branch']);

        return $this->success(
            AttendanceLogResource::make($attendanceLog),
            ($attendanceLog->member?->name ?? 'Member').' checked out successfully.',
        );
    }

    public function corrections(Request $request)
    {
        $gym = $this->resolveGym($request);
        $branch = $this->scopeResolver->resolveBranch($request);
        $this->assertAttendanceViewAccess($request, $gym, $branch?->id);
        $branchIds = $branch ? [(int) $branch->id] : $this->accessibleBranchIds($request, $gym);

        $query = AttendanceCorrectionRequest::query()
            ->with(['member', 'attendanceLog', 'requestedByUser', 'reviewedByUser', 'branch'])
            ->where('gym_id', $gym->id)
            ->whereIn('branch_id', $branchIds)
            ->when($request->filled('branch_id'), fn ($builder) => $builder->where('branch_id', $request->integer('branch_id')))
            ->when($request->filled('status'), fn ($builder) => $builder->where('status', $request->string('status')->toString()))
            ->latest('created_at')
            ->latest('id');

        $paginator = $query->paginate((int) $request->integer('per_page', 15));

        return $this->paginated(
            $paginator,
            $paginator->getCollection()->map(fn (AttendanceCorrectionRequest $correction): array => $this->correctionPayload($correction))->values(),
            'Attendance correction requests fetched successfully.',
        );
    }

    public function storeCorrection(Request $request)
    {
        $gym = $this->resolveGym($request);
        $validated = $request->validate([
            'gym_id' => ['nullable', 'integer', 'exists:gyms,id'],
            'branch_id' => ['nullable', 'integer', 'exists:branches,id'],
            'member_id' => ['required', 'integer', 'exists:users,id'],
            'attendance_log_id' => ['nullable', 'integer', 'exists:attendance_logs,id'],
            'requested_check_in_at' => ['required', 'date'],
            'reason' => ['required', 'string', 'max:2000'],
        ]);

        if (! empty($validated['gym_id'])) {
            abort_unless((int) $validated['gym_id'] === (int) $gym->id, 422, 'Selected gym does not match the active gym scope.');
        }

        $member = User::query()->findOrFail((int) $validated['member_id']);
        $log = ! empty($validated['attendance_log_id'])
            ? AttendanceLog::query()->findOrFail((int) $validated['attendance_log_id'])
            : null;

        $branch = $this->scopeResolver->resolveBranch($request, false);
        if (! $branch) {
            $fallbackBranchId = $log?->branch_id
                ?? MemberProfile::query()
                    ->where('gym_id', $gym->id)
                    ->where('user_id', $member->id)
                    ->value('branch_id');
            if ($fallbackBranchId) {
                $branch = Branch::query()->find($fallbackBranchId);
            }
        }
        if (! $branch) {
            throw ValidationException::withMessages([
                'branch_id' => ['A branch scope is required for this request.'],
            ]);
        }

        abort_unless((int) $branch->gym_id === (int) $gym->id, 422, 'Selected branch does not belong to the selected gym.');
        abort_unless(in_array((int) $branch->id, $this->accessibleBranchIds($request, $gym), true), 403);
        $this->assertAttendanceManageAccess($request, $gym, $branch->id);

        $memberInGym = MemberProfile::query()
            ->where('gym_id', $gym->id)
            ->where('user_id', $member->id)
            ->exists();
        if (! $memberInGym) {
            throw ValidationException::withMessages([
                'member_id' => ['Selected member does not belong to this gym.'],
            ]);
        }

        $correction = $this->attendanceCorrectionService->request(
            gym: $gym,
            branch: $branch,
            member: $member,
            requestedBy: $request->user(),
            requestedCheckInAt: Carbon::parse($validated['requested_check_in_at']),
            reason: $validated['reason'],
            attendanceLog: $log,
        );

        $this->auditLogService->log(
            event: 'gym.attendance.correction.requested',
            action: 'create',
            request: $request,
            subject: $correction,
            gym: $gym,
            branch: $branch,
            newValues: $correction->toArray(),
        );

        $correction->load(['member', 'attendanceLog', 'requestedByUser', 'reviewedByUser', 'branch']);

        return $this->success(
            $this->correctionPayload($correction),
            'Attendance correction request submitted.',
            201,
        );
    }

    public function approveCorrection(Request $request, AttendanceCorrectionRequest $correction)
    {
        $gym = $this->resolveGym($request);
        abort_unless((int) $correction->gym_id === (int) $gym->id, 404);
        abort_unless(in_array((int) $correction->branch_id, $this->accessibleBranchIds($request, $gym), true), 403);
        $this->assertAttendanceManageAccess($request, $gym, $correction->branch_id);

        $validated = $request->validate([
            'notes' => ['nullable', 'string', 'max:2000'],
        ]);

        $oldValues = $correction->toArray();
        $correction = $this->attendanceCorrectionService->approve(
            $correction,
            $request->user(),
            $validated['notes'] ?? null,
        );

        $this->auditLogService->log(
            event: 'gym.attendance.correction.approved',
            action: 'update',
            request: $request,
            subject: $correction,
            gym: $gym,
            branch: $correction->branch,
            oldValues: $oldValues,
            newValues: $correction->toArray(),
        );

        $correction->loadMissing(['member', 'attendanceLog', 'requestedByUser', 'reviewedByUser', 'branch']);

        return $this->success(
            $this->correctionPayload($correction),
            'Attendance correction approved.',
        );
    }

    public function rejectCorrection(Request $request, AttendanceCorrectionRequest $correction)
    {
        $gym = $this->resolveGym($request);
        abort_unless((int) $correction->gym_id === (int) $gym->id, 404);
        abort_unless(in_array((int) $correction->branch_id, $this->accessibleBranchIds($request, $gym), true), 403);
        $this->assertAttendanceManageAccess($request, $gym, $correction->branch_id);

        $validated = $request->validate([
            'notes' => ['nullable', 'string', 'max:2000'],
        ]);

        $oldValues = $correction->toArray();
        $correction = $this->attendanceCorrectionService->reject(
            $correction,
            $request->user(),
            $validated['notes'] ?? null,
        );

        $this->auditLogService->log(
            event: 'gym.attendance.correction.rejected',
            action: 'update',
            request: $request,
            subject: $correction,
            gym: $gym,
            branch: $correction->branch,
            oldValues: $oldValues,
            newValues: $correction->toArray(),
        );

        $correction->loadMissing(['member', 'attendanceLog', 'requestedByUser', 'reviewedByUser', 'branch']);

        return $this->success(
            $this->correctionPayload($correction),
            'Attendance correction rejected.',
        );
    }

    public function manual(ManualAttendanceRequest $request)
    {
        $gym = $this->resolveGym($request);
        $branch = $this->resolveBranchForGym($request, $gym);
        $this->assertAttendanceManageAccess($request, $gym, $branch->id);
        $member = User::query()->findOrFail($request->integer('member_id'));

        $log = $this->attendanceService->recordManualCheckIn(
            gym: $gym,
            branch: $branch,
            member: $member,
            checkedInBy: $request->user(),
            notes: $request->validated('notes'),
            sourceDevice: $request->validated('source_device'),
            checkedInAt: $request->validated('checked_in_at'),
        );

        $this->auditLogService->log(
            event: 'attendance.manual.created',
            action: 'create',
            request: $request,
            subject: $log,
            gym: $gym,
            branch: $branch,
            newValues: $log->toArray(),
        );

        return $this->success(AttendanceLogResource::make($log->load(['member', 'checkedInByUser'])), 'Manual attendance recorded successfully.', 201);
    }

    public function biometricScan(BiometricAttendanceRequest $request)
    {
        $gym = $this->resolveGym($request);
        $branch = $this->resolveBranchForGym($request, $gym);
        $this->assertAttendanceManageAccess($request, $gym, $branch->id);

        $log = $this->attendanceService->biometricCheckIn(
            gym: $gym,
            branch: $branch,
            biometricIdentifier: $request->validated('biometric_identifier'),
            checkedInBy: $request->user(),
            notes: $request->validated('notes'),
            sourceDevice: $request->validated('source_device'),
        );

        $this->auditLogService->log(
            event: 'attendance.biometric.created',
            action: 'create',
            request: $request,
            subject: $log,
            gym: $gym,
            branch: $branch,
            newValues: $log->toArray(),
        );

        return $this->success(
            AttendanceLogResource::make($log->load(['member', 'checkedInByUser'])),
            'Biometric attendance recorded successfully.',
            201,
        );
    }

    public function memberHistory(Request $request, User $member)
    {
        $gym = $this->resolveGym($request);
        $this->assertAttendanceViewAccess($request, $gym, $request->integer('branch_id') ?: null);
        $memberProfile = MemberProfile::query()
            ->where('user_id', $member->id)
            ->where('gym_id', $gym->id)
            ->firstOrFail();
        $this->gymMemberAccessService->assertAccessible($memberProfile);
        $accessibleBranchIds = $this->accessibleBranchIds($request, $gym);
        $profileIntersectsScope = $memberProfile->branch_id !== null
            ? in_array((int) $memberProfile->branch_id, $accessibleBranchIds, true)
            : MemberMembership::query()
                ->where('gym_id', $gym->id)
                ->where('member_id', $member->id)
                ->where('status', 'active')
                ->where(fn ($membership) => $membership
                    ->whereNull('branch_id')
                    ->orWhereIn('branch_id', $accessibleBranchIds))
                ->exists();
        abort_unless(
            $profileIntersectsScope,
            404,
            'Member not found in accessible scope.'
        );

        $this->attendanceService->autoCheckoutExpiredVisits($gym->id, $accessibleBranchIds, $member->id);

        $query = AttendanceLog::query()
            ->with(['checkedInByUser', 'branch'])
            ->where('gym_id', $gym->id)
            ->where('member_id', $member->id)
            ->latest('checked_in_at');

        $query->whereIn('branch_id', $accessibleBranchIds);
        $query->when($request->filled('branch_id'), fn ($builder) => $builder->where('branch_id', $request->integer('branch_id')));
        $query->when($request->filled('check_in_method'), fn ($builder) => $builder->where('check_in_method', $request->string('check_in_method')));
        $this->applyAttendanceDateFilters($query, $request, $gym);

        $paginator = $query->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($paginator, AttendanceLogResource::collection($paginator->getCollection()), 'Member attendance history fetched successfully.');
    }

    public function branchWise(Request $request)
    {
        $gym = $this->resolveGym($request);
        $this->assertAttendanceViewAccess($request, $gym, $request->integer('branch_id') ?: null);
        $date = $request->date('date', now()->toDateString());

        [$dayStart, $dayEnd] = $this->attendanceService->localDayBounds($gym, date: $date);
        $summary = AttendanceLog::query()
            ->selectRaw('branch_id, count(*) as total_check_ins')
            ->where('gym_id', $gym->id)
            ->whereIn('branch_id', $this->accessibleBranchIds($request, $gym))
            ->whereBetween('checked_in_at', [$dayStart, $dayEnd])
            ->groupBy('branch_id')
            ->get();

        return $this->success($summary, 'Branch attendance summary fetched successfully.');
    }

    private function resolveGym(Request $request): Gym
    {
        /** @var Gym $gym */
        $gym = $this->scopeResolver->resolveGym($request, true);

        return $gym;
    }

    private function resolveBranchForGym(Request $request, Gym $gym)
    {
        $branch = $this->scopeResolver->resolveBranch($request, true);
        abort_unless($branch->gym_id === $gym->id, 422, 'Selected branch does not belong to the selected gym.');

        return $branch;
    }

    private function applyAttendanceDateFilters($query, Request $request, Gym $gym): void
    {
        if ($request->boolean('today')) {
            [$dayStart, $dayEnd] = $this->attendanceService->localDayBounds($gym);
            $query->whereBetween('checked_in_at', [$dayStart, $dayEnd]);

            return;
        }

        if ($request->boolean('this_week')) {
            $query->whereBetween('checked_in_at', [now()->startOfWeek(), now()->endOfWeek()]);

            return;
        }

        if ($request->boolean('this_month')) {
            $query->whereBetween('checked_in_at', [now()->startOfMonth(), now()->endOfMonth()]);

            return;
        }

        if ($request->filled('start_date')) {
            $query->whereDate('checked_in_at', '>=', $request->date('start_date'));
        }

        if ($request->filled('end_date')) {
            $query->whereDate('checked_in_at', '<=', $request->date('end_date'));
        }
    }

    private function assertAttendanceViewAccess(Request $request, Gym $gym, ?int $branchId = null): void
    {
        $user = $request->user();
        $user->loadMissing(['gyms', 'branches']);
        $branchId ??= $this->scopeResolver->resolveBranch($request, false)?->id;

        if ($user->active_role === RoleName::GymStaff->value) {
            $hasAccess = $this->scopedPermissionResolver->hasCustomPermission($user, 'manage_attendance', $gym->id, $branchId)
                || $user->hasDirectPermission('attendance.view')
                || $user->hasDirectPermission('attendance.manage');

            if (! $hasAccess) {
                throw new HttpException(403, 'You do not have attendance access for this scope.');
            }

            return;
        }

        if (! $this->scopedPermissionResolver->hasAnyPermission($user, ['attendance.view', 'attendance.manage'], $gym->id, $branchId)
            && ! $this->scopedPermissionResolver->hasCustomPermission($user, 'manage_attendance', $gym->id, $branchId)) {
            throw new HttpException(403, 'You do not have attendance access for this scope.');
        }
    }

    private function assertAttendanceManageAccess(Request $request, Gym $gym, ?int $branchId = null): void
    {
        $user = $request->user()->loadMissing(['gyms', 'branches']);
        $branchId ??= $this->scopeResolver->resolveBranch($request, false)?->id;
        $canManage = $user->active_role === RoleName::GymStaff->value
            ? $user->hasDirectPermission('attendance.manage')
                || $this->scopedPermissionResolver->hasCustomPermission($user, 'manage_attendance', $gym->id, $branchId)
            : $this->scopedPermissionResolver->hasPermission($user, 'attendance.manage', $gym->id, $branchId);

        abort_unless($canManage, 403, 'You do not have permission to manage attendance for this scope.');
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

    /**
     * @param  list<int>  $branchIds
     * @return Collection<int, AttendanceLog>
     */
    private function currentPresence(int $gymId, array $branchIds): Collection
    {
        return AttendanceLog::query()
            ->with(['member', 'branch', 'checkedInByUser', 'smartAttendanceHub'])
            ->where('gym_id', $gymId)
            ->whereIn('branch_id', $branchIds)
            ->currentlyInGym()
            ->latest('checked_in_at')
            ->get()
            ->unique('member_id')
            ->values();
    }

    /**
     * @return array<string, mixed>
     */
    private function correctionPayload(AttendanceCorrectionRequest $correction): array
    {
        return [
            'id' => $correction->id,
            'attendance_log_id' => $correction->attendance_log_id,
            'gym_id' => $correction->gym_id,
            'branch_id' => $correction->branch_id,
            'member_id' => $correction->member_id,
            'requested_by' => $correction->requested_by,
            'reviewed_by' => $correction->reviewed_by,
            'status' => $correction->status,
            'reason' => $correction->reason,
            'requested_check_in_at' => $correction->requested_check_in_at?->toIso8601String(),
            'reviewed_at' => $correction->reviewed_at?->toIso8601String(),
            'created_at' => $correction->created_at?->toIso8601String(),
            'updated_at' => $correction->updated_at?->toIso8601String(),
            'branch' => $correction->branch ? [
                'id' => $correction->branch->id,
                'name' => $correction->branch->name,
            ] : null,
            'member' => $correction->member ? UserResource::make($correction->member) : null,
            'attendance_log' => $correction->attendanceLog ? AttendanceLogResource::make($correction->attendanceLog) : null,
            'requested_by_user' => $correction->requestedByUser ? [
                'id' => $correction->requestedByUser->id,
                'name' => $correction->requestedByUser->name,
                'email' => $correction->requestedByUser->email,
            ] : null,
            'reviewed_by_user' => $correction->reviewedByUser ? [
                'id' => $correction->reviewedByUser->id,
                'name' => $correction->reviewedByUser->name,
                'email' => $correction->reviewedByUser->email,
            ] : null,
        ];
    }
}
