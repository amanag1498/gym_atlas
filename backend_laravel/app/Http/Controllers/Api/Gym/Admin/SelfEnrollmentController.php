<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Enums\PermissionName;
use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Models\Gym;
use App\Models\GymSelfEnrollmentLink;
use App\Models\GymSelfEnrollmentSubmission;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Authorization\ScopeResolver;
use App\Services\Members\GymSelfEnrollmentService;
use App\Services\Qr\BrandedQrCodeService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

class SelfEnrollmentController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
        private readonly GymSelfEnrollmentService $service,
        private readonly AuditLogService $auditLogService,
        private readonly BrandedQrCodeService $qrCodes,
    ) {}

    public function index(Request $request): JsonResponse
    {
        $gym = $this->resolveGym($request);
        $selectedBranch = $this->scopeResolver->resolveBranch($request, false);
        $this->assertMemberManagePermission($request, $gym, $selectedBranch?->id);

        $accessibleBranchIds = $this->accessibleBranchIds($request, $gym);
        $canViewGymWide = in_array(
            $request->user()?->active_role,
            [RoleName::PlatformAdmin->value, RoleName::GymOwner->value],
            true,
        );

        $links = $this->service->ensureLinks($gym, $request->user())
            ->filter(function (GymSelfEnrollmentLink $link) use ($selectedBranch, $accessibleBranchIds, $canViewGymWide): bool {
                if ($selectedBranch) {
                    return $link->branch_id === null
                        ? $canViewGymWide
                        : (int) $link->branch_id === (int) $selectedBranch->id;
                }

                if ($link->branch_id === null) {
                    return $canViewGymWide;
                }

                return in_array((int) $link->branch_id, $accessibleBranchIds, true);
            })
            ->values();

        $submissionsQuery = GymSelfEnrollmentSubmission::query()
            ->with(['user:id,name,email,phone,avatar', 'branch:id,name', 'link:id,name,branch_id'])
            ->where('gym_id', $gym->id);

        if ($selectedBranch) {
            $submissionsQuery->where('branch_id', $selectedBranch->id);
        } elseif (! $canViewGymWide) {
            $submissionsQuery->whereIn('branch_id', $accessibleBranchIds);
        }

        $submissions = $submissionsQuery
            ->latest('id')
            ->take(30)
            ->get()
            ->map(fn (GymSelfEnrollmentSubmission $submission): array => $this->submissionPayload($submission))
            ->values();

        return $this->success([
            'links' => $links->map(fn (GymSelfEnrollmentLink $link): array => $this->linkPayload($link))->values(),
            'submissions' => $submissions,
        ], 'Self-enrollment links fetched successfully.');
    }

    public function toggle(Request $request, GymSelfEnrollmentLink $link): JsonResponse
    {
        $gym = $this->authorizeLink($request, $link);
        $old = (bool) $link->is_active;
        $link->update(['is_active' => ! $old]);
        $link->loadCount('submissions')->loadMissing('branch');

        $this->auditLogService->log(
            event: 'gym.self_enrollment.toggled',
            action: 'update',
            request: $request,
            subject: $link,
            gym: $gym,
            branch: $link->branch,
            oldValues: ['is_active' => $old],
            newValues: ['is_active' => $link->is_active],
        );

        return $this->success(
            $this->linkPayload($link),
            'Self-enrollment link '.($link->is_active ? 'enabled' : 'disabled').'.',
        );
    }

    public function rotate(Request $request, GymSelfEnrollmentLink $link): JsonResponse
    {
        $gym = $this->authorizeLink($request, $link);
        $link = $this->service->rotate($link, $request->user());
        $link->loadCount('submissions');

        $this->auditLogService->log(
            event: 'gym.self_enrollment.rotated',
            action: 'update',
            request: $request,
            subject: $link,
            gym: $gym,
            branch: $link->branch,
            context: ['link_id' => $link->id],
        );

        return $this->success(
            $this->linkPayload($link),
            'A new QR link was generated. The previous QR no longer works.',
        );
    }

    public function qr(Request $request, GymSelfEnrollmentLink $link): Response
    {
        $gym = $this->authorizeLink($request, $link);
        $url = route('public.self-enrollment.show', $link->token);
        $download = $request->boolean('download');
        $svg = $download
            ? $this->qrCodes->poster(
                $url,
                'MEMBER ENROLLMENT',
                $gym->name,
                $link->branch?->name ?? 'Join this gym with GymAtlas',
                'enrollment',
                'Secure member enrollment · Powered by GymAtlas',
            )
            : $this->qrCodes->code($url, 'enrollment');

        return response($svg, 200, [
            'Content-Type' => 'image/svg+xml',
            'Content-Disposition' => ($download ? 'attachment' : 'inline').'; filename="gym-atlas-enrollment-'.$link->id.($download ? '-poster' : '').'.svg"',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    private function authorizeLink(Request $request, GymSelfEnrollmentLink $link): Gym
    {
        $gym = $this->resolveGym($request);
        abort_unless((int) $link->gym_id === (int) $gym->id, 404);

        if ($link->branch_id !== null) {
            abort_unless(in_array((int) $link->branch_id, $this->accessibleBranchIds($request, $gym), true), 403);
        } else {
            abort_unless(in_array(
                $request->user()?->active_role,
                [RoleName::PlatformAdmin->value, RoleName::GymOwner->value],
                true,
            ), 403);
        }

        $this->assertMemberManagePermission($request, $gym, $link->branch_id);
        $link->loadMissing('branch');

        return $gym;
    }

    private function assertMemberManagePermission(Request $request, Gym $gym, ?int $branchId = null): void
    {
        $user = $request->user();
        abort_if(! $user, 403);
        $user->loadMissing(['gyms', 'branches']);

        abort_unless(
            $this->scopedPermissionResolver->hasPermission($user, PermissionName::MembersManage->value, $gym->id, $branchId),
            403,
            'You do not have permission to manage member self-enrollment links.',
        );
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

    /**
     * @return array<string, mixed>
     */
    private function linkPayload(GymSelfEnrollmentLink $link): array
    {
        return [
            'id' => $link->id,
            'gym_id' => $link->gym_id,
            'branch_id' => $link->branch_id,
            'branch_name' => $link->branch?->name,
            'branch' => $link->branch ? [
                'id' => $link->branch->id,
                'name' => $link->branch->name,
            ] : null,
            'name' => $link->name,
            'is_active' => (bool) $link->is_active,
            'token' => $link->token,
            'public_url' => route('public.self-enrollment.show', $link->token),
            'qr_svg_url' => url("/api/gym/self-enrollment/{$link->id}/qr.svg"),
            'poster_svg_url' => url("/api/gym/self-enrollment/{$link->id}/qr.svg?download=1"),
            'submissions_count' => (int) ($link->submissions_count ?? $link->submissions()->count()),
            'rotated_at' => $link->rotated_at?->toIso8601String(),
            'updated_at' => $link->updated_at?->toIso8601String(),
        ];
    }

    /**
     * @return array<string, mixed>
     */
    private function submissionPayload(GymSelfEnrollmentSubmission $submission): array
    {
        return [
            'id' => $submission->id,
            'gym_self_enrollment_link_id' => $submission->gym_self_enrollment_link_id,
            'gym_id' => $submission->gym_id,
            'branch_id' => $submission->branch_id,
            'branch_name' => $submission->branch?->name,
            'branch' => $submission->branch ? [
                'id' => $submission->branch->id,
                'name' => $submission->branch->name,
            ] : null,
            'link' => $submission->link ? [
                'id' => $submission->link->id,
                'name' => $submission->link->name,
                'branch_id' => $submission->link->branch_id,
            ] : null,
            'user_id' => $submission->user_id,
            'user' => $submission->user ? [
                'id' => $submission->user->id,
                'name' => $submission->user->name,
                'email' => $submission->user->email,
                'phone' => $submission->user->phone,
                'avatar' => $submission->user->avatar,
            ] : null,
            'submitted_name' => $submission->submitted_name,
            'submitted_email' => $submission->submitted_email,
            'submitted_phone' => $submission->submitted_phone,
            'outcome' => $submission->outcome,
            'source' => $submission->source,
            'consented_at' => $submission->consented_at?->toIso8601String(),
            'created_at' => $submission->created_at?->toIso8601String(),
        ];
    }
}
