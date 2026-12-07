<?php

namespace App\Http\Controllers\Api\Gym\Communication;

use App\Enums\AnnouncementAudienceType;
use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Communication\StoreAnnouncementRequest;
use App\Http\Resources\Communication\AnnouncementResource;
use App\Models\Announcement;
use App\Services\Authorization\ScopeResolver;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Communication\AnnouncementService;
use Illuminate\Http\Request;
use Symfony\Component\HttpKernel\Exception\HttpException;

class AnnouncementController extends Controller
{
    public function __construct(
        private readonly AnnouncementService $announcementService,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
        private readonly ScopeResolver $scope,
    ) {}

    public function index(Request $request)
    {
        $gymId = (int) ($request->integer('gym_id') ?: $request->header('X-Gym-Id')) ?: null;
        $branchId = (int) ($request->integer('branch_id') ?: $request->header('X-Branch-Id')) ?: null;

        $paginator = $this->announcementService->listAnnouncementsForActor(
            actor: $request->user(),
            gymId: $gymId,
            branchId: $branchId,
            filters: $request->only(['search', 'audience_type', 'per_page']),
        );

        return $this->paginated($paginator, AnnouncementResource::collection($paginator->getCollection()), 'Announcements fetched successfully.');
    }

    public function store(StoreAnnouncementRequest $request)
    {
        $gymId = (int) ($request->integer('gym_id') ?: $request->header('X-Gym-Id')) ?: null;
        $branchId = $request->validated('audience_type') === AnnouncementAudienceType::GymWide->value
            ? null
            : ((int) ($request->integer('branch_id') ?: $request->header('X-Branch-Id')) ?: null);

        $this->assertSendAnnouncementsAccess($request, $gymId, $branchId);
        $announcement = $this->announcementService->createAnnouncement($request->user(), [
            ...$request->validated(),
            'gym_id' => $gymId,
            'branch_id' => $branchId,
        ]);

        return $this->success(AnnouncementResource::make($announcement), 'Announcement created successfully.', 201);
    }

    public function memberOptions(Request $request)
    {
        $gym = $this->scope->resolveGym($request, true);
        $branch = $this->scope->resolveBranch($request, false);
        abort_unless(! $branch || (int) $branch->gym_id === (int) $gym->id, 404);
        $this->assertSendAnnouncementsAccess($request, $gym->id, $branch?->id);
        $members = $this->announcementService->recipientOptions($request->user(), $gym, $branch)
            ->paginate(max(1, min(100, $request->integer('per_page', 20))), ['id', 'name', 'email']);

        return $this->paginated($members, $members->items(), 'Eligible recipients fetched successfully.');
    }

    public function show(Request $request, Announcement $announcement)
    {
        return $this->success(
            AnnouncementResource::make(
                $this->announcementService->showAnnouncementForActor($request->user(), $announcement)
            ),
            'Announcement fetched successfully.'
        );
    }

    public function destroy(Request $request, Announcement $announcement)
    {
        $resolved = $this->announcementService->resolveAnnouncementForActor($request->user(), $announcement);
        $this->assertSendAnnouncementsAccess($request, $resolved->gym_id, $resolved->branch_id);
        $this->announcementService->deleteAnnouncement($request->user(), $announcement);

        return $this->success(null, 'Announcement deleted successfully.');
    }

    private function assertSendAnnouncementsAccess(Request $request, ?int $gymId = null, ?int $branchId = null): void
    {
        $user = $request->user();

        if ($user->active_role !== RoleName::GymStaff->value) {
            return;
        }

        if (! $this->scopedPermissionResolver->hasCustomPermission($user, 'send_announcements', $gymId, $branchId)) {
            throw new HttpException(403, 'You do not have permission to send announcements in this scope.');
        }
    }
}
