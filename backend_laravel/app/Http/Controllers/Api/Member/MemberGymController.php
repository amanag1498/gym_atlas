<?php

namespace App\Http\Controllers\Api\Member;

use App\Http\Controllers\Controller;
use App\Http\Resources\Gym\FacilityResource;
use App\Models\Branch;
use App\Models\Gym;
use App\Services\Gym\GymOperatingStatusService;
use App\Services\Member\MemberAppService;
use App\Support\Profiles\TrainerProfilePresenter;
use Illuminate\Http\Request;

class MemberGymController extends Controller
{
    public function __construct(
        private readonly MemberAppService $memberAppService,
        private readonly GymOperatingStatusService $operatingStatusService,
    ) {}

    public function show(Request $request)
    {
        $user = $request->user();
        $this->memberAppService->assertRequestedGymContextAccessible($user);

        $profile = $this->memberAppService->memberProfileFor($user);
        $membership = $this->memberAppService->currentMembershipFor($user);

        $gymId = $profile?->gym_id ?? $membership?->gym_id ?? $this->memberAppService->selectedGymIdFor($user);
        if ($gymId === null) {
            return $this->error('You are not connected to an active gym yet.', 404);
        }

        $gym = Gym::query()
            ->with([
                'facilities',
                'gymPhotos',
                'branches' => fn ($query) => $query->where('is_active', true)->orderBy('name'),
                'branches.facilities',
                'branches.gymPhotos',
                'trainerProfiles' => fn ($query) => $query->where('is_active', true)->with('user:id,name,avatar'),
            ])
            ->where('id', $gymId)
            ->where('is_active', true)
            ->where('status', 'active')
            ->where('operational_access_enabled', true)
            ->first();

        if (! $gym) {
            return $this->error('Connected gym was not found or is currently inactive.', 404);
        }

        $activeBranchId = $profile?->branch_id ?? $membership?->branch_id;
        $activeBranch = $activeBranchId !== null
            ? ($gym->branches->firstWhere('id', $activeBranchId)
                ?? Branch::query()->with(['facilities', 'gymPhotos'])->find($activeBranchId))
            : $gym->branches->first();

        $statusBundle = $this->operatingStatusService->statusFor($gym, $activeBranch);
        $liveOccupancy = $this->operatingStatusService->liveOccupancyFor($gym, $activeBranch);

        $gymPhotoUrls = $this->photoUrls(
            $gym->photo_urls ?? [],
            $gym->gymPhotos->whereNull('branch_id'),
        );

        $effectiveFacilities = ($activeBranch && $activeBranch->facilities->isNotEmpty())
            ? $activeBranch->facilities
            : $gym->facilities;

        $branchesPayload = $gym->branches->map(function (Branch $branch) use ($gym, $activeBranch): array {
            $branchStatus = $this->operatingStatusService->statusFor($gym, $branch);
            $branchOccupancy = $this->operatingStatusService->liveOccupancyFor($gym, $branch);

            return [
                'id' => $branch->id,
                'name' => $branch->name,
                'slug' => $branch->slug,
                'address_line' => $branch->address_line ?: $branch->address,
                'city' => $branch->city,
                'state' => $branch->state,
                'country' => $branch->country,
                'pincode' => $branch->pincode,
                'latitude' => $branch->latitude,
                'longitude' => $branch->longitude,
                'timings' => $branch->timings ?? [],
                'weekly_off' => $branch->weekly_off ?? [],
                'is_selected' => $activeBranch !== null && (int) $branch->id === (int) $activeBranch->id,
                'operating_status' => $branchStatus['operating_status'],
                'live_occupancy' => $branchOccupancy,
                'facilities' => FacilityResource::collection($branch->facilities)->resolve(),
                'photo_urls' => $this->photoUrls($branch->photo_urls ?? [], $branch->gymPhotos),
            ];
        })->values();

        $trainersPayload = $gym->trainerProfiles
            ->filter(function ($trainer) use ($activeBranch): bool {
                if (! $trainer->user) {
                    return false;
                }
                if ($activeBranch === null || $trainer->branch_id === null) {
                    return true;
                }

                return (int) $trainer->branch_id === (int) $activeBranch->id;
            })
            ->unique('user_id')
            ->values()
            ->map(function ($trainer): array {
                $presented = TrainerProfilePresenter::present($trainer, $trainer->user, [
                    'include_client_count' => false,
                    'contact_enabled' => false,
                ]) ?? [];

                return [
                    'id' => $presented['id'] ?? $trainer->user_id,
                    'trainer_profile_id' => $presented['trainer_profile_id'] ?? $trainer->id,
                    'name' => $presented['name'] ?? $trainer->user?->name,
                    'photo_url' => $presented['profile_photo_url'] ?? $presented['photo'] ?? null,
                    'primary_specialization' => $presented['primary_specialization'] ?? null,
                    'specializations' => $presented['specializations'] ?? [],
                    'experience_label' => $presented['experience_label'] ?? null,
                    'bio' => $presented['bio'] ?? null,
                ];
            })
            ->values();

        return $this->success([
            'gym' => [
                'id' => $gym->id,
                'name' => $gym->name,
                'slug' => $gym->slug,
                'description' => $gym->description,
                'logo_url' => $gym->logo_url,
                'cover_image_url' => $gym->cover_image_url,
                'photo_urls' => $gymPhotoUrls,
                'contact_number' => $gym->contact_number,
                'instagram_profile' => $gym->instagram_profile,
                'address_line' => $gym->address_line ?: $gym->address,
                'city' => $gym->city,
                'state' => $gym->state,
                'country' => $gym->country,
                'pincode' => $gym->pincode,
                'latitude' => $gym->latitude,
                'longitude' => $gym->longitude,
                'is_verified' => (bool) $gym->is_verified,
                'women_friendly' => (bool) $gym->women_friendly,
                'women_only' => (bool) $gym->women_only,
                'timings' => $gym->timings ?? [],
                'weekly_off' => $gym->weekly_off ?? [],
                'facilities' => FacilityResource::collection($effectiveFacilities)->resolve(),
            ],
            'active_branch' => $activeBranch ? [
                'id' => $activeBranch->id,
                'name' => $activeBranch->name,
                'slug' => $activeBranch->slug,
                'address_line' => $activeBranch->address_line ?: $activeBranch->address,
                'city' => $activeBranch->city,
                'state' => $activeBranch->state,
                'country' => $activeBranch->country,
                'pincode' => $activeBranch->pincode,
                'latitude' => $activeBranch->latitude,
                'longitude' => $activeBranch->longitude,
                'timings' => $activeBranch->timings ?? [],
                'weekly_off' => $activeBranch->weekly_off ?? [],
                'facilities' => FacilityResource::collection($activeBranch->facilities)->resolve(),
                'photo_urls' => $this->photoUrls($activeBranch->photo_urls ?? [], $activeBranch->gymPhotos),
            ] : null,
            'operating_status' => $statusBundle['operating_status'],
            'live_occupancy' => $liveOccupancy,
            'weekly_schedule' => $statusBundle['weekly_schedule'],
            'upcoming_closures' => $statusBundle['upcoming_closures'],
            'schedule_source' => $statusBundle['schedule_source'],
            'branches' => $branchesPayload,
            'trainers' => $trainersPayload,
        ], 'Connected gym fetched successfully.');
    }

    /**
     * @return list<string>
     */
    private function photoUrls(iterable $legacyUrls, iterable $photos): array
    {
        return collect($legacyUrls)
            ->merge(
                collect($photos)
                    ->where('type', 'gallery')
                    ->sortBy('sort_order')
                    ->pluck('image_url')
            )
            ->filter()
            ->unique()
            ->values()
            ->all();
    }
}
