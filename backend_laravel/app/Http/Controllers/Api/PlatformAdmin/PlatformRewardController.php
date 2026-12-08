<?php

namespace App\Http\Controllers\Api\PlatformAdmin;

use App\Http\Controllers\Controller;
use App\Models\Gym;
use App\Models\GymSetting;
use App\Models\MemberRewardEvent;
use App\Models\RewardGoal;
use App\Services\Audit\AuditLogService;
use App\Services\Gym\GymSettingService;
use App\Services\Rewards\MemberRewardService;
use App\Services\Rewards\RewardGoalService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class PlatformRewardController extends Controller
{
    public function __construct(
        private readonly MemberRewardService $rewards,
        private readonly RewardGoalService $goalService,
        private readonly GymSettingService $settings,
        private readonly AuditLogService $audit,
    ) {}

    public function overview(Request $request)
    {
        $search = trim((string) $request->query('search', ''));
        $gyms = Gym::query()
            ->with('owner:id,name')
            ->when($search !== '', fn ($query) => $query->where('name', 'like', '%'.$search.'%'))
            ->orderBy('name')
            ->limit(50)
            ->get(['id', 'name', 'owner_user_id', 'is_active', 'status']);

        $ids = $gyms->pluck('id');
        $enabledIds = GymSetting::query()
            ->whereIn('gym_id', $ids)
            ->where('key', 'member_rewards_enabled')
            ->get()
            ->filter(fn (GymSetting $setting) => (bool) ($setting->value['value'] ?? false))
            ->pluck('gym_id')
            ->all();

        $points = DB::table('member_reward_events as events')
            ->whereIn('events.gym_id', $ids)
            ->where('events.gym_points', '>', 0)
            ->whereNotIn(
                'events.id',
                MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'),
            )
            ->selectRaw('events.gym_id, SUM(events.gym_points) as points, COUNT(*) as awards')
            ->groupBy('events.gym_id')
            ->get()
            ->keyBy('gym_id');

        $claims = DB::table('member_reward_perk_claims as claims')
            ->join('gym_reward_perks as perks', 'perks.id', '=', 'claims.perk_id')
            ->whereIn('perks.gym_id', $ids)
            ->where('claims.status', 'pending')
            ->selectRaw('perks.gym_id, COUNT(*) as pending_claims')
            ->groupBy('perks.gym_id')
            ->pluck('pending_claims', 'gym_id');

        $goalsCount = RewardGoal::query()
            ->where('scope', RewardGoal::SCOPE_GYM)
            ->whereIn('gym_id', $ids)
            ->selectRaw('gym_id, COUNT(*) as total')
            ->groupBy('gym_id')
            ->pluck('total', 'gym_id');

        $globalGoalsCount = RewardGoal::query()->global()->count();
        $activeGlobalGoalsCount = RewardGoal::query()->global()->active()->count();

        return $this->success([
            'enabled' => $this->rewards->enabled(),
            'configured_enabled' => (bool) config('rewards.enabled'),
            'launch_at' => config('rewards.launch_at'),
            'timezone' => config('rewards.timezone'),
            'totals' => [
                'gyms' => Gym::query()->count(),
                'enabled_gyms' => GymSetting::query()
                    ->where('key', 'member_rewards_enabled')
                    ->get()
                    ->filter(fn (GymSetting $setting) => (bool) ($setting->value['value'] ?? false))
                    ->count(),
                'global_goals' => $globalGoalsCount,
                'active_global_goals' => $activeGlobalGoalsCount,
                'awards' => MemberRewardEvent::query()
                    ->where('global_points', '>', 0)
                    ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                    ->count(),
                'pending_claims' => DB::table('member_reward_perk_claims')->where('status', 'pending')->count(),
            ],
            'gyms' => $gyms->map(fn (Gym $gym): array => [
                'id' => $gym->id,
                'name' => $gym->name,
                'owner_name' => $gym->owner?->name ?? 'Unassigned',
                'gym_enabled' => in_array($gym->id, $enabledIds, true),
                'gym_points' => (int) ($points[$gym->id]->points ?? 0),
                'pending_claims' => (int) ($claims[$gym->id] ?? 0),
                'goals_count' => (int) ($goalsCount[$gym->id] ?? 0),
            ])->values()->all(),
        ]);
    }

    public function updateGym(Request $request, Gym $gym)
    {
        $data = $request->validate(['gym_enabled' => ['required', 'boolean']]);
        $old = (bool) ($this->settings->all($gym)['member_rewards_enabled'] ?? false);
        $enabled = (bool) $data['gym_enabled'];
        $this->settings->update($gym, ['member_rewards_enabled' => $enabled]);
        $this->audit->log(
            'platform.rewards.gym_setting.updated',
            'update',
            $request,
            $gym,
            $gym,
            null,
            ['gym_enabled' => $old],
            ['gym_enabled' => $enabled],
        );

        return $this->success(['gym_enabled' => $enabled], 'Gym rewards setting saved.');
    }

    public function goals()
    {
        return $this->success([
            'goals' => $this->goalService->listGlobal(),
        ]);
    }

    public function storeGoal(Request $request)
    {
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GLOBAL);
        $goal = $this->goalService->create(RewardGoal::SCOPE_GLOBAL, null, $data, $request->user());
        $this->audit->log(
            'platform.rewards.goal.created',
            'create',
            $request,
            $goal,
            null,
            null,
            null,
            $goal->toArray(),
        );

        return $this->success(
            ['goal' => $this->goalService->presentAdminGoal($goal)],
            'Global reward goal created.',
            201,
        );
    }

    public function updateGoal(Request $request, RewardGoal $goal)
    {
        abort_unless($goal->scope === RewardGoal::SCOPE_GLOBAL && $goal->gym_id === null, 404);
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GLOBAL);
        $old = $goal->toArray();
        $updated = $this->goalService->update($goal, $data);
        $this->audit->log(
            'platform.rewards.goal.updated',
            'update',
            $request,
            $updated,
            null,
            null,
            $old,
            $updated->toArray(),
        );

        return $this->success(
            ['goal' => $this->goalService->presentAdminGoal($updated)],
            'Global reward goal updated.',
        );
    }

    public function toggleGoal(Request $request, RewardGoal $goal)
    {
        abort_unless($goal->scope === RewardGoal::SCOPE_GLOBAL && $goal->gym_id === null, 404);
        $old = ['is_active' => (bool) $goal->is_active];
        $updated = $this->goalService->toggle($goal);
        $this->audit->log(
            'platform.rewards.goal.toggled',
            'update',
            $request,
            $updated,
            null,
            null,
            $old,
            ['is_active' => (bool) $updated->is_active],
        );

        return $this->success(
            ['goal' => $this->goalService->presentAdminGoal($updated)],
            $updated->is_active ? 'Global goal resumed.' : 'Global goal paused.',
        );
    }

    public function destroyGoal(Request $request, RewardGoal $goal)
    {
        abort_unless($goal->scope === RewardGoal::SCOPE_GLOBAL && $goal->gym_id === null, 404);
        $old = $goal->toArray();
        $outcome = $this->goalService->deleteOrDisable($goal);
        $this->audit->log(
            'platform.rewards.goal.removed',
            $outcome === 'disabled' ? 'update' : 'delete',
            $request,
            $goal,
            null,
            null,
            $old,
            $outcome === 'disabled' ? ['is_active' => false] : null,
        );

        return $this->success(
            ['outcome' => $outcome],
            $outcome === 'disabled'
                ? 'Goal disabled. Existing awards remain in history.'
                : 'Global goal removed.',
        );
    }
}
