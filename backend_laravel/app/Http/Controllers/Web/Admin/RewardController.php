<?php

namespace App\Http\Controllers\Web\Admin;

use App\Http\Controllers\Controller;
use App\Models\Gym;
use App\Models\GymSetting;
use App\Models\MemberRewardEvent;
use App\Services\Audit\AuditLogService;
use App\Services\Gym\GymSettingService;
use App\Services\Rewards\MemberRewardService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\View\View;

class RewardController extends Controller
{
    public function __construct(
        private readonly GymSettingService $settings,
        private readonly MemberRewardService $rewards,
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
}
