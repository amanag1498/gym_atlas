<?php

namespace App\Http\Controllers\Web\Gym;

use App\Http\Controllers\Controller;
use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\GymClosure;
use App\Models\MemberMembership;
use App\Models\MemberRewardEvent;
use App\Models\RewardGoal;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Gym\GymSettingService;
use App\Services\Rewards\MemberRewardRankingService;
use App\Services\Rewards\MemberRewardService;
use App\Services\Rewards\RewardGoalService;
use App\Services\Web\GymWebPanelService;
use Carbon\Carbon;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
use Illuminate\View\View;

class RewardController extends Controller
{
    public function __construct(
        private readonly GymWebPanelService $panel,
        private readonly GymSettingService $settings,
        private readonly MemberRewardService $rewards,
        private readonly MemberRewardRankingService $rankings,
        private readonly RewardGoalService $goalService,
        private readonly AuditLogService $audit,
    ) {}

    public function index(Request $request): View
    {
        $gym = $this->ownerGym($request);
        $today = now(config('rewards.timezone'))->toDateString();
        $branches = Branch::query()->where('gym_id', $gym->id)->orderBy('name')->get();
        $memberIds = MemberMembership::query()->where('gym_id', $gym->id)->where('status', 'active')
            ->whereDate('start_date', '<=', $today)->whereDate('expiry_date', '>=', $today)
            ->distinct()->pluck('member_id');
        $search = trim((string) $request->query('member_search', ''));
        $members = User::query()->whereIn('id', $memberIds)
            ->when($search !== '', fn ($query) => $query->where(fn ($nested) => $nested
                ->where('name', 'like', '%'.$search.'%')->orWhere('email', 'like', '%'.$search.'%')))
            ->orderBy('name')->limit(50)->get(['id', 'name', 'email']);
        $monthStart = now(config('rewards.timezone'))->startOfMonth()->toDateString();
        $monthlySpent = MemberRewardEvent::query()->where('gym_id', $gym->id)
            ->whereIn('member_id', $members->pluck('id'))->where('type', 'owner_achievement')
            ->whereDate('local_date', '>=', $monthStart)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->selectRaw('member_id, SUM(gym_points) as points')->groupBy('member_id')->pluck('points', 'member_id');
        $awards = MemberRewardEvent::query()->with(['member:id,name', 'actor:id,name'])
            ->where('gym_id', $gym->id)->where('type', 'owner_achievement')
            ->latest('earned_at')->paginate(15, ['*'], 'awards_page')->withQueryString();
        $reversals = MemberRewardEvent::query()->with('actor:id,name')
            ->whereIn('reversal_of_event_id', $awards->getCollection()->pluck('id'))
            ->get()->keyBy('reversal_of_event_id');
        $perks = DB::table('gym_reward_perks')->where('gym_id', $gym->id)->orderByDesc('created_at')->get();
        $claims = DB::table('member_reward_perk_claims as claims')
            ->join('gym_reward_perks as perks', 'perks.id', '=', 'claims.perk_id')
            ->join('users', 'users.id', '=', 'claims.member_id')
            ->where('perks.gym_id', $gym->id)
            ->orderByRaw("CASE WHEN claims.status = 'pending' THEN 0 ELSE 1 END")
            ->orderByDesc('claims.created_at')
            ->paginate(20, ['claims.id', 'claims.status', 'claims.created_at', 'claims.fulfilled_at',
                'perks.title as perk_title', 'users.name as member_name'], 'claims_page')->withQueryString();
        $conversions = DB::table('member_gym_referral_conversions as conversions')
            ->join('member_referral_uses as uses', 'uses.id', '=', 'conversions.referral_use_id')
            ->join('users as inviters', 'inviters.id', '=', 'uses.referrer_id')
            ->join('users as invitees', 'invitees.id', '=', 'uses.referee_id')
            ->where('conversions.gym_id', $gym->id)->orderByDesc('conversions.awarded_at')
            ->paginate(20, ['conversions.awarded_at', 'inviters.name as inviter_name',
                'invitees.name as invitee_name'], 'referrals_page')->withQueryString();
        $activity = MemberRewardEvent::query()->with('member:id,name')->where('gym_id', $gym->id)
            ->where('gym_points', '!=', 0)->latest('earned_at')->latest('id')
            ->paginate(20, ['*'], 'activity_page')->withQueryString();
        $activeEvents = MemberRewardEvent::query()->where('gym_id', $gym->id)->where('gym_points', '>', 0)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'));

        return view('web.gym.rewards.index', [
            'pageTitle' => 'Member Rewards', 'breadcrumbs' => ['Gym', 'Member Rewards'],
            'gym' => $gym, 'globalEnabled' => $this->rewards->enabled(),
            'gymEnabled' => (bool) ($this->settings->all($gym)['member_rewards_enabled'] ?? false),
            'launchAt' => config('rewards.launch_at'), 'branches' => $branches,
            'closures' => GymClosure::query()->where('gym_id', $gym->id)->whereDate('closed_on', '>=', $today)
                ->with('branch')->orderBy('closed_on')->paginate(20, ['*'], 'closures_page')->withQueryString(),
            'members' => $members, 'memberSearch' => $search, 'monthlySpent' => $monthlySpent,
            'awards' => $awards, 'reversals' => $reversals, 'perks' => $perks, 'claims' => $claims,
            'goals' => $this->goalService->listForGym((int) $gym->id),
            'globalGoals' => $this->goalService->presentAdminList(
                RewardGoal::query()->global()->active()->orderBy('sort_order')->orderBy('id')->get(),
            ),
            'conversions' => $conversions, 'activity' => $activity,
            'leaderboard' => $this->rewards->gymEnabled((int) $gym->id)
                ? $this->rankings->gym((int) $gym->id, 0)['top_ten'] : [],
            'summary' => [
                'active_members' => $memberIds->count(),
                'gym_points' => (int) (clone $activeEvents)->sum('gym_points'),
                'owner_awards' => (clone $activeEvents)->where('type', 'owner_achievement')->count(),
                'referrals' => DB::table('member_gym_referral_conversions')->where('gym_id', $gym->id)->count(),
            ],
        ]);
    }

    public function updateSettings(Request $request): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        $data = $request->validate(['gym_enabled' => ['required', 'boolean']]);
        $old = (bool) ($this->settings->all($gym)['member_rewards_enabled'] ?? false);
        $enabled = (bool) $data['gym_enabled'];
        $this->settings->update($gym, ['member_rewards_enabled' => $enabled]);
        $this->audit->log('gym.rewards.settings.updated', 'update', $request, $gym, $gym,
            null, ['gym_enabled' => $old], ['gym_enabled' => $enabled]);

        return $this->back($gym, 'Gym rewards setting saved.');
    }

    public function updateWeeklyOff(Request $request, Branch $branch): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        abort_unless((int) $branch->gym_id === (int) $gym->id, 404);
        $data = $request->validate([
            'weekly_off' => ['nullable', 'array', 'max:7'],
            'weekly_off.*' => ['required', 'string', Rule::in(['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'])],
        ]);
        $old = $branch->weekly_off ?: [];
        $days = array_values(array_unique($data['weekly_off'] ?? []));
        if ($old !== $days) {
            $oldTimings = $branch->timings;
            $branch->update(['weekly_off' => $days]);
            $this->rewards->recordBranchScheduleChange($branch->fresh(), $old, $oldTimings, $request->user());
            $this->audit->log('gym.rewards.weekly_closure.updated', 'update', $request, $branch, $gym, $branch,
                ['weekly_off' => $old], ['weekly_off' => $days]);
        }

        return $this->back($gym, 'Weekly closed days saved.');
    }

    public function storeClosure(Request $request): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        $data = $request->validate([
            'branch_id' => ['nullable', 'integer', Rule::exists('branches', 'id')->where('gym_id', $gym->id)],
            'closed_on' => ['required', 'date_format:Y-m-d', 'after_or_equal:'.now(config('rewards.timezone'))->toDateString()],
            'reason' => ['required', 'string', 'max:200'],
        ]);
        $closure = DB::transaction(function () use ($gym, $data, $request): GymClosure {
            Gym::query()->whereKey($gym->id)->lockForUpdate()->firstOrFail();

            return GymClosure::query()->where('gym_id', $gym->id)
                ->where('branch_id', $data['branch_id'] ?? null)->whereDate('closed_on', $data['closed_on'])->first()
                ?? GymClosure::query()->create([
                    'gym_id' => $gym->id, 'branch_id' => $data['branch_id'] ?? null,
                    'closed_on' => $data['closed_on'], 'reason' => $data['reason'],
                    'created_by_user_id' => $request->user()->id,
                ]);
        });
        if ($closure->wasRecentlyCreated) {
            $this->rebuildClosureDay($gym, $data['closed_on'], $data['branch_id'] ?? null, 'closure:'.$closure->id, $request);
            $this->audit->log('gym.rewards.closure.created', 'create', $request, $closure, $gym,
                $closure->branch, null, $closure->toArray());
        }

        return $this->back($gym, $closure->wasRecentlyCreated ? 'Closure saved.' : 'This day is already marked closed.');
    }

    public function destroyClosure(Request $request, GymClosure $closure): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        abort_unless((int) $closure->gym_id === (int) $gym->id, 404);
        $day = $closure->closed_on->toDateString();
        $branchId = $closure->branch_id;
        $old = $closure->toArray();
        DB::transaction(function () use ($request, $closure, $gym, $day, $branchId, $old): void {
            $closure->delete();
            $this->audit->log('gym.rewards.closure.removed', 'delete', $request, $closure, $gym,
                $branchId ? Branch::query()->find($branchId) : null, $old);
            $this->rebuildClosureDay($gym, $day, $branchId, 'closure-removed:'.$closure->id, $request);
        });

        return $this->back($gym, 'Closure removed.');
    }

    public function award(Request $request): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        $data = $request->validate([
            'member_id' => ['required', 'integer', 'exists:users,id'],
            'points' => ['required', 'integer', 'between:1,50'],
            'achievement_type' => ['required', 'string', 'max:50'],
            'reason' => ['required', 'string', 'min:5', 'max:200'],
            'reference' => ['required', 'uuid'],
        ]);
        $event = $this->rewards->awardAchievement($request->user(), User::query()->findOrFail($data['member_id']),
            (int) $gym->id, (int) $data['points'], $data['reason'], $data['achievement_type'], $data['reference']);
        if ($event->wasRecentlyCreated) {
            $this->audit->log('gym.rewards.achievement.awarded', 'create', $request, $event, $gym,
                Branch::query()->find($event->branch_id), null, $event->toArray());
        }

        return $this->back($gym, 'Achievement points awarded.');
    }

    public function reverseAward(Request $request, MemberRewardEvent $event): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        abort_unless((int) $event->gym_id === (int) $gym->id && $event->type === 'owner_achievement', 404);
        $data = $request->validate(['reason' => ['required', 'string', 'min:5', 'max:200']]);
        $reversal = $this->rewards->reverseEvent($event, $data['reason'], $request->user());
        if ($reversal->wasRecentlyCreated) {
            $this->audit->log('gym.rewards.achievement.reversed', 'reverse', $request, $reversal, $gym,
                Branch::query()->find($event->branch_id), $event->toArray(), $reversal->toArray());
        }

        return $this->back($gym, 'Achievement award reversed.');
    }

    public function storePerk(Request $request): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        $data = $request->validate([
            'title' => ['required', 'string', 'max:80'],
            'description' => ['required', 'string', 'max:300'],
            'required_points' => ['required', 'integer', 'min:1', 'max:100000'],
            'claim_limit' => ['nullable', 'integer', 'min:1', 'max:100000'],
        ]);
        DB::transaction(function () use ($request, $gym, $data): void {
            $id = DB::table('gym_reward_perks')->insertGetId([
                ...$data, 'gym_id' => $gym->id, 'created_by_user_id' => $request->user()->id,
                'is_active' => true, 'created_at' => now(), 'updated_at' => now(),
            ]);
            $this->audit->log('gym.rewards.perk.created', 'create', $request, $gym, $gym,
                null, null, $data, ['perk_id' => $id]);
        });

        return $this->back($gym, 'Perk created.');
    }

    public function disablePerk(Request $request, int $perk): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        DB::transaction(function () use ($request, $gym, $perk): void {
            $record = DB::table('gym_reward_perks')->where('id', $perk)->where('gym_id', $gym->id)->lockForUpdate()->first();
            abort_unless($record, 404);
            if ($record->is_active) {
                DB::table('gym_reward_perks')->where('id', $perk)->update(['is_active' => false, 'updated_at' => now()]);
                $this->audit->log('gym.rewards.perk.disabled', 'update', $request, $gym, $gym,
                    null, ['is_active' => true], ['is_active' => false], ['perk_id' => $perk]);
            }
        });

        return $this->back($gym, 'Perk disabled. Existing claims remain visible.');
    }

    public function fulfillClaim(Request $request, int $claim): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        DB::transaction(function () use ($request, $gym, $claim): void {
            $record = DB::table('member_reward_perk_claims')->where('id', $claim)
                ->whereIn('perk_id', DB::table('gym_reward_perks')->where('gym_id', $gym->id)->select('id'))
                ->lockForUpdate()->first();
            if (! $record || $record->status !== 'pending') {
                throw ValidationException::withMessages(['claim' => ['Claim not found or already fulfilled.']]);
            }
            DB::table('member_reward_perk_claims')->where('id', $claim)->update([
                'status' => 'fulfilled', 'fulfilled_by_user_id' => $request->user()->id,
                'fulfilled_at' => now(), 'updated_at' => now(),
            ]);
            $this->audit->log('gym.rewards.perk_claim.fulfilled', 'update', $request, $gym, $gym,
                null, ['status' => 'pending'], ['status' => 'fulfilled'],
                ['claim_id' => $claim, 'perk_id' => $record->perk_id, 'member_id' => $record->member_id]);
        });

        return $this->back($gym, 'Perk marked fulfilled.');
    }

    public function storeGoal(Request $request): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GYM);
        $goal = $this->goalService->create(RewardGoal::SCOPE_GYM, (int) $gym->id, $data, $request->user());
        $this->audit->log('gym.rewards.goal.created', 'create', $request, $goal, $gym, null, null, $goal->toArray());

        return $this->back($gym, 'Gym reward goal created.');
    }

    public function updateGoal(Request $request, RewardGoal $goal): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        abort_unless($goal->scope === RewardGoal::SCOPE_GYM && (int) $goal->gym_id === (int) $gym->id, 404);
        $data = $this->goalService->validateRequest($request, RewardGoal::SCOPE_GYM);
        $old = $goal->toArray();
        $updated = $this->goalService->update($goal, $data);
        $this->audit->log('gym.rewards.goal.updated', 'update', $request, $updated, $gym, null, $old, $updated->toArray());

        return $this->back($gym, 'Gym reward goal updated.');
    }

    public function toggleGoal(Request $request, RewardGoal $goal): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        abort_unless($goal->scope === RewardGoal::SCOPE_GYM && (int) $goal->gym_id === (int) $gym->id, 404);
        $old = ['is_active' => (bool) $goal->is_active];
        $updated = $this->goalService->toggle($goal);
        $this->audit->log('gym.rewards.goal.toggled', 'update', $request, $updated, $gym, null, $old, ['is_active' => (bool) $updated->is_active]);

        return $this->back($gym, $updated->is_active ? 'Gym goal resumed.' : 'Gym goal paused.');
    }

    public function destroyGoal(Request $request, RewardGoal $goal): RedirectResponse
    {
        $gym = $this->ownerGym($request);
        abort_unless($goal->scope === RewardGoal::SCOPE_GYM && (int) $goal->gym_id === (int) $gym->id, 404);
        $old = $goal->toArray();
        $outcome = $this->goalService->deleteOrDisable($goal);
        $this->audit->log(
            'gym.rewards.goal.removed',
            $outcome === 'disabled' ? 'update' : 'delete',
            $request,
            $goal,
            $gym,
            null,
            $old,
            $outcome === 'disabled' ? ['is_active' => false] : null,
        );

        return $this->back($gym, $outcome === 'disabled' ? 'Gym goal disabled. Existing awards remain.' : 'Gym goal removed.');
    }

    private function ownerGym(Request $request): Gym
    {
        $gym = $this->panel->resolveGym($request);
        abort_unless((int) $request->user()->id === (int) $gym->owner_user_id, 403);

        return $gym;
    }

    private function rebuildClosureDay(Gym $gym, string $day, ?int $branchId, string $revision, Request $request): void
    {
        if (! $this->rewards->enabled()) {
            return;
        }
        $date = Carbon::parse($day, config('rewards.timezone'));
        AttendanceLog::query()->where('gym_id', $gym->id)
            ->when($branchId, fn ($query) => $query->where('branch_id', $branchId))
            ->whereBetween('checked_in_at', [$date->copy()->startOfDay(), $date->copy()->endOfDay()])
            ->distinct()->pluck('member_id')
            ->each(fn ($memberId) => $this->rewards->rebuildAttendanceRewardsFrom((int) $memberId, $day, $revision, $request->user()));
    }

    private function back(Gym $gym, string $message): RedirectResponse
    {
        return redirect()->route('web.gym.rewards.index', ['gym' => $gym->id])->with('status', $message);
    }
}
