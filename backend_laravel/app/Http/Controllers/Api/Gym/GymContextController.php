<?php

namespace App\Http\Controllers\Api\Gym;

use App\Http\Controllers\Controller;
use App\Http\Resources\Gym\GymResource;
use App\Http\Resources\User\UserResource;
use App\Services\Authorization\ScopeResolver;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Onboarding\OnboardingProgressService;
use Illuminate\Database\Eloquent\Collection;
use Illuminate\Http\Request;

class GymContextController extends Controller
{
    public function __construct(
        private readonly OnboardingProgressService $onboardingProgressService,
        private readonly ScopeResolver $scopeResolver,
        private readonly ScopedPermissionResolver $permissions,
    ) {}

    public function __invoke(Request $request)
    {
        $user = $request->user()->load([
            'roles',
            'permissions',
            'gyms',
            'branches',
            'staffAssignments.gym',
            'staffAssignments.branch',
        ]);

        $branches = $this->scopeResolver->branchesQuery($user)->get();
        $branchesByGym = $branches->groupBy('gym_id');
        $gyms = $this->scopeResolver->gymsQuery($user)
            ->get()
            ->map(function ($gym) use ($branchesByGym) {
                $gym = $this->onboardingProgressService->syncGymProgress($gym);

                return $gym->setRelation('branches', $branchesByGym->get($gym->id) ?? new Collection);
            });
        $scopePermissions = $gyms->mapWithKeys(fn ($gym) => [$gym->id => [
            'gym' => $this->permissions->customPermissionsFor($user, $gym->id),
            'branches' => $gym->branches->mapWithKeys(fn ($branch) => [
                $branch->id => $this->permissions->customPermissionsFor($user, $gym->id, $branch->id),
            ]),
        ]]);
        $contextUser = clone $user;
        $contextUser->setRelation('gyms', $gyms)->setRelation('branches', $branches);

        return $this->success([
            'user' => UserResource::make($contextUser),
            'gyms' => GymResource::collection($gyms),
            'scope_permissions' => $scopePermissions,
            'direct_permissions' => $user->permissions->pluck('name')->values()->all(),
        ]);
    }
}
