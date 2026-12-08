<?php

namespace App\Http\Controllers\Web\Admin;

use App\Http\Controllers\Controller;
use App\Models\Gym;
use App\Models\GymSetting;
use App\Models\MemberMembership;
use App\Models\MemberRewardEvent;
use App\Models\RewardGoal;
use App\Services\Audit\AuditLogService;
use App\Services\Gym\GymSettingService;
use App\Services\Rewards\MemberRewardService;
use App\Services\Rewards\RewardGoalService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\View\View;

class RewardController extends Controller
{
    public function __construct(
        private readonly GymSettingService $settings,
        private readonly MemberRewardService $rewards,
        private readonly RewardGoalService $goalService,
        private readonly AuditLogService $audit,
    ) {}

    public function index(Request $request): View
    {
        $search = trim((string) $request->query('search', ''));
        $gyms = Gym::query()->with('owner:id,name')->when($search !== '', fn ($query) => $query
            ->where('name', 'like', '%'.$search.'%'))
            ->orderBy('name')->paginate(20)->withQueryString();
        $ids = $gyms->getCollection()->pluck('id');
        $enabledIds = GymSetting::query()->whereIn('gym_id', $ids)->where('key', 'member_rewards_enabled')
            ->get()->filter(fn (GymSetting $setting) => (bool) ($setting->value['value'] ?? false))
            ->pluck('gym_id')->all();
        $points = DB::table('member_reward_events as events')->whereIn('events.gym_id', $ids)
            ->where('events.gym_points', '>', 0)
            ->whereNotExists(fn ($query) => $query->selectRaw('1')->from('member_reward_events as reversals')
                ->whereColumn('reversals.reversal_of_event_id', 'events.id'))
            ->selectRaw('events.gym_id, SUM(events.gym_points) as points, COUNT(*) as awards')
            ->groupBy('events.gym_id')->get()->keyBy('gym_id');
        $claims = DB::table('member_reward_perk_claims as claims')
            ->join('gym_reward_perks as perks', 'perks.id', '=', 'claims.perk_id')
            ->whereIn('perks.gym_id', $ids)->where('claims.status', 'pending')
            ->selectRaw('perks.gym_id, COUNT(*) as pending_claims')->groupBy('perks.gym_id')
            ->pluck('pending_claims', 'gym_id');
        $recent = MemberRewardEvent::query()->whereNotNull('gym_id')->where('gym_points', '>', 0)
            ->latest('earned_at')->limit(15)->get();
        $recentGymNames = Gym::query()->whereIn('id', $recent->pluck('gym_id'))->pluck('name', 'id');

        return view('web.admin.rewards.index', [
            'pageTitle' => 'Member Rewards', 'breadcrumbs' => ['Platform', 'Member Rewards'],
            'globalEnabled' => $this->rewards->enabled(),
            'configuredEnabled' => (bool) config('rewards.enabled'),
            'launchAt' => config('rewards.launch_at'),
            'search' => $search, 'gyms' => $gyms, 'enabledIds' => $enabledIds,
            'points' => $points, 'claims' => $claims,
            'recent' => $recent, 'recentGymNames' => $recentGymNames,
            'goals' => $this->goalService->listGlobal(),
            'totals' => [
                'gyms' => Gym::query()->count(),
                'enabled_gyms' => GymSetting::query()->where('key', 'member_rewards_enabled')
                    ->get()->filter(fn (GymSetting $setting) => (bool) ($setting->value['value'] ?? false))->count(),
                'awards' => MemberRewardEvent::query()->where('global_points', '>', 0)
                    ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                    ->count(),
                'pending_claims' => DB::table('member_reward_perk_claims')->where('status', 'pending')->count(),
            ],
        ]);
    }

    public function updateGym(Request $request, Gym $gym): RedirectResponse
    {
        $data = $request->validate(['gym_enabled' => ['required', 'boolean']]);
        $old = (bool) ($this->settings->all($gym)['member_rewards_enabled'] ?? false);
        $enabled = (bool) $data['gym_enabled'];
        $this->settings->update($gym, ['member_rewards_enabled' => $enabled]);
        $this->audit->log('platform.rewards.gym_setting.updated', 'update', $request, $gym, $gym,
            null, ['gym_enabled' => $old], ['gym_enabled' => $enabled]);

        return back()->with('status', $gym->name.' rewards setting saved.');
    }

    public function storeGoal(Request $request): RedirectResponse
    {
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GLOBAL);
        $goal = $this->goalService->create(RewardGoal::SCOPE_GLOBAL, null, $data, $request->user());
        $this->audit->log('platform.rewards.goal.created', 'create', $request, $goal, null, null, null, $goal->toArray());

        return back()->with('status', 'Global reward goal created.');
    }

    public function updateGoal(Request $request, RewardGoal $goal): RedirectResponse
    {
        abort_unless($goal->scope === RewardGoal::SCOPE_GLOBAL && $goal->gym_id === null, 404);
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GLOBAL);
        $old = $goal->toArray();
        $updated = $this->goalService->update($goal, $data);
        $this->audit->log('platform.rewards.goal.updated', 'update', $request, $updated, null, null, $old, $updated->toArray());

        return back()->with('status', 'Global reward goal updated.');
    }

    public function toggleGoal(Request $request, RewardGoal $goal): RedirectResponse
    {
        abort_unless($goal->scope === RewardGoal::SCOPE_GLOBAL && $goal->gym_id === null, 404);
        $old = ['is_active' => (bool) $goal->is_active];
        $updated = $this->goalService->toggle($goal);
        $this->audit->log('platform.rewards.goal.toggled', 'update', $request, $updated, null, null, $old, ['is_active' => (bool) $updated->is_active]);

        return back()->with('status', $updated->is_active ? 'Global goal resumed.' : 'Global goal paused.');
    }

    public function destroyGoal(Request $request, RewardGoal $goal): RedirectResponse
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

        return back()->with('status', $outcome === 'disabled' ? 'Goal disabled. Existing awards remain.' : 'Global goal removed.');
    }

    public function showGym(Request $request, Gym $gym): View
    {
        $gym->load('owner:id,name');
        $memberSearch = mb_substr(trim((string) $request->query('member', '')), 0, 100);
        $type = mb_substr(trim((string) $request->query('type', '')), 0, 80);
        $types = MemberRewardEvent::query()->where('gym_id', $gym->id)->where('gym_points', '!=', 0)
            ->distinct()->orderBy('type')->pluck('type')->all();
        $events = MemberRewardEvent::query()->with(['member:id,name,email', 'actor:id,name'])
            ->where('gym_id', $gym->id)->where('gym_points', '!=', 0)
            ->when($memberSearch !== '', fn ($query) => $query->whereHas('member', fn ($member) => $member
                ->where('name', 'like', '%'.$memberSearch.'%')
                ->orWhere('email', 'like', '%'.$memberSearch.'%')))
            ->when(in_array($type, $types, true), fn ($query) => $query->where('type', $type))
            ->latest('created_at')->latest('id')->paginate(25, ['*'], 'events_page')->withQueryString();
        $reversedIds = MemberRewardEvent::query()
            ->whereIn('reversal_of_event_id', $events->getCollection()->pluck('id'))
            ->pluck('reversal_of_event_id')->all();
        $activeAwards = MemberRewardEvent::query()->where('gym_id', $gym->id)->where('gym_points', '>', 0)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'));
        $claims = DB::table('member_reward_perk_claims as claims')
            ->join('gym_reward_perks as perks', 'perks.id', '=', 'claims.perk_id')
            ->join('users as members', 'members.id', '=', 'claims.member_id')
            ->where('perks.gym_id', $gym->id)->where('claims.status', 'pending')
            ->orderBy('claims.created_at')->paginate(20, ['claims.id', 'claims.created_at',
                'perks.title as perk_title', 'members.name as member_name'], 'claims_page')->withQueryString();

        return view('web.admin.rewards.show-gym', [
            'pageTitle' => $gym->name.' Rewards', 'breadcrumbs' => ['Platform', 'Member Rewards', $gym->name],
            'gym' => $gym, 'globalEnabled' => $this->rewards->enabled(),
            'gymEnabled' => (bool) ($this->settings->all($gym)['member_rewards_enabled'] ?? false),
            'memberSearch' => $memberSearch, 'type' => $type, 'types' => $types,
            'events' => $events, 'reversedIds' => $reversedIds, 'claims' => $claims,
            'summary' => [
                'active_members' => MemberMembership::query()->where('gym_id', $gym->id)
                    ->where('status', 'active')->whereDate('start_date', '<=', now(config('rewards.timezone'))->toDateString())
                    ->whereDate('expiry_date', '>=', now(config('rewards.timezone'))->toDateString())
                    ->distinct('member_id')->count('member_id'),
                'lifetime_points' => (int) (clone $activeAwards)->sum('gym_points'),
                'rolling_points' => (int) (clone $activeAwards)->where('earned_at', '>=', now(config('rewards.timezone'))->subDays(30))->sum('gym_points'),
                'pending_claims' => $claims->total(),
            ],
        ]);
    }
}
