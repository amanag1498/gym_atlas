<?php

namespace App\Http\Controllers\Api\Gym\Communication;

use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Communication\StoreAnnouncementRequest;
use App\Http\Resources\Communication\AnnouncementResource;
use App\Models\Announcement;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Communication\AnnouncementService;
use Illuminate\Http\Request;
use Symfony\Component\HttpKernel\Exception\HttpException;

class AnnouncementController extends Controller
{
    public function __construct(
        private readonly AnnouncementService $announcementService,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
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
        $branchId = (int) ($request->integer('branch_id') ?: $request->header('X-Branch-Id')) ?: null;

        $this->assertSendAnnouncementsAccess($request, $gymId, $branchId);
        $announcement = $this->announcementService->createAnnouncement($request->user(), $request->validated());

        return $this->success(AnnouncementResource::make($announcement), 'Announcement created successfully.', 201);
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
