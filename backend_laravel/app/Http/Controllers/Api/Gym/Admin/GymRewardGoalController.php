<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Http\Controllers\Controller;
use App\Models\Gym;
use App\Models\RewardGoal;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopeResolver;
use App\Services\Rewards\RewardGoalService;
use Illuminate\Http\Request;

class GymRewardGoalController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly RewardGoalService $goalService,
        private readonly AuditLogService $auditLogService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->ownerGym($request);
        $globalGoals = $this->goalService->presentAdminList(
            RewardGoal::query()->global()->active()->orderBy('sort_order')->orderBy('id')->get(),
        );

        return $this->success([
            'goals' => $this->goalService->listForGym((int) $gym->id),
            'global_goals' => $globalGoals,
        ]);
    }

    public function store(Request $request)
    {
        $gym = $this->ownerGym($request);
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GYM);
        $goal = $this->goalService->create(RewardGoal::SCOPE_GYM, (int) $gym->id, $data, $request->user());
        $this->auditLogService->log(
            'gym.rewards.goal.created',
            'create',
            $request,
            $goal,
            $gym,
            null,
            null,
            $goal->toArray(),
        );

        return $this->success(
            ['goal' => $this->goalService->presentAdminGoal($goal)],
            'Gym goal created.',
            201,
        );
    }

    public function update(Request $request, RewardGoal $goal)
    {
        $gym = $this->ownerGym($request);
        abort_unless($goal->scope === RewardGoal::SCOPE_GYM && (int) $goal->gym_id === (int) $gym->id, 404);
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GYM);
        $old = $goal->toArray();
        $updated = $this->goalService->update($goal, $data);
        $this->auditLogService->log(
            'gym.rewards.goal.updated',
            'update',
            $request,
            $updated,
            $gym,
            null,
            $old,
            $updated->toArray(),
        );

        return $this->success(
            ['goal' => $this->goalService->presentAdminGoal($updated)],
            'Gym goal updated.',
        );
    }

    public function toggle(Request $request, RewardGoal $goal)
    {
        $gym = $this->ownerGym($request);
        abort_unless($goal->scope === RewardGoal::SCOPE_GYM && (int) $goal->gym_id === (int) $gym->id, 404);
        $old = ['is_active' => (bool) $goal->is_active];
        $updated = $this->goalService->toggle($goal);
        $this->auditLogService->log(
            'gym.rewards.goal.toggled',
            'update',
            $request,
            $updated,
            $gym,
            null,
            $old,
            ['is_active' => (bool) $updated->is_active],
        );

        return $this->success(
            ['goal' => $this->goalService->presentAdminGoal($updated)],
            $updated->is_active ? 'Gym goal resumed.' : 'Gym goal paused.',
        );
    }

    public function destroy(Request $request, RewardGoal $goal)
    {
        $gym = $this->ownerGym($request);
        abort_unless($goal->scope === RewardGoal::SCOPE_GYM && (int) $goal->gym_id === (int) $gym->id, 404);
        $old = $goal->toArray();
        $outcome = $this->goalService->deleteOrDisable($goal);
        $this->auditLogService->log(
            'gym.rewards.goal.removed',
            $outcome === 'disabled' ? 'update' : 'delete',
            $request,
            $goal,
            $gym,
            null,
            $old,
            $outcome === 'disabled' ? ['is_active' => false] : null,
        );

        return $this->success(
            ['outcome' => $outcome],
            $outcome === 'disabled'
                ? 'Gym goal disabled. Existing awards remain in history.'
                : 'Gym goal removed.',
        );
    }

    private function ownerGym(Request $request): Gym
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        abort_unless((int) $request->user()->id === (int) $gym->owner_user_id, 403, 'Only the gym owner can manage rewards.');

        return $gym;
    }
}
