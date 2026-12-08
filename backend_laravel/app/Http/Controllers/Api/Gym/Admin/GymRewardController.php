<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Http\Controllers\Controller;
use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\GymClosure;
use App\Models\MemberMembership;
use App\Models\MemberRewardEvent;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopeResolver;
use App\Services\Gym\GymSettingService;
use App\Services\Rewards\MemberRewardRankingService;
use App\Services\Rewards\MemberRewardService;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

class GymRewardController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly MemberRewardService $rewards,
        private readonly MemberRewardRankingService $rankings,
        private readonly AuditLogService $auditLogService,
        private readonly GymSettingService $gymSettingService,
    ) {}

    public function overview(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        $today = now(config('rewards.timezone'))->toDateString();
        $monthStart = now(config('rewards.timezone'))->startOfMonth()->toDateString();

        $activeMembersCount = MemberMembership::query()
            ->where('gym_id', $gym->id)
            ->where('status', 'active')
            ->whereDate('start_date', '<=', $today)
            ->whereDate('expiry_date', '>=', $today)
            ->distinct('member_id')
            ->count('member_id');

        $activeEvents = MemberRewardEvent::query()
            ->where('gym_id', $gym->id)
            ->where('gym_points', '>', 0)
            ->whereNotIn(
                'id',
                MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'),
            );

        $conversions = DB::table('member_gym_referral_conversions as conversions')
            ->join('member_referral_uses as uses', 'uses.id', '=', 'conversions.referral_use_id')
            ->join('users as inviters', 'inviters.id', '=', 'uses.referrer_id')
            ->join('users as invitees', 'invitees.id', '=', 'uses.referee_id')
            ->where('conversions.gym_id', $gym->id)
            ->orderByDesc('conversions.awarded_at')
            ->limit(20)
            ->get([
                'conversions.id',
                'conversions.awarded_at',
                'uses.referrer_id as inviter_id',
                'inviters.name as inviter_name',
                'uses.referee_id as invitee_id',
                'invitees.name as invitee_name',
            ])
            ->map(fn ($row): array => [
                'id' => (int) $row->id,
                'awarded_at' => $row->awarded_at,
                'inviter_id' => (int) $row->inviter_id,
                'inviter_name' => $row->inviter_name,
                'invitee_id' => (int) $row->invitee_id,
                'invitee_name' => $row->invitee_name,
                'points_awarded' => 50,
            ])
            ->values()
            ->all();

        return $this->success([
            'enabled' => $this->rewards->enabled(),
            'gym_enabled' => $this->rewards->gymEnabled((int) $gym->id) || (! $this->rewards->enabled()
                && (bool) ($this->gymSettingService->all($gym)['member_rewards_enabled'] ?? false)),
            'launch_at' => config('rewards.launch_at'),
            'timezone' => config('rewards.timezone'),
            'award_limit' => 50,
            'monthly_member_limit' => 100,
            'awards_this_month' => MemberRewardEvent::query()->where('gym_id', $gym->id)
                ->where('type', 'owner_achievement')->whereDate('local_date', '>=', $monthStart)
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->count(),
            'branches' => Branch::query()->where('gym_id', $gym->id)->orderBy('name')
                ->get(['id', 'name', 'weekly_off', 'timings']),
            'summary' => [
                'active_members' => $activeMembersCount,
                'gym_points' => (int) (clone $activeEvents)->sum('gym_points'),
                'owner_awards' => (clone $activeEvents)->where('type', 'owner_achievement')->count(),
                'referrals' => DB::table('member_gym_referral_conversions')->where('gym_id', $gym->id)->count(),
                'pending_claims' => DB::table('member_reward_perk_claims as claims')
                    ->join('gym_reward_perks as perks', 'perks.id', '=', 'claims.perk_id')
                    ->where('perks.gym_id', $gym->id)
                    ->where('claims.status', 'pending')
                    ->count(),
            ],
            'leaderboard' => $this->rankings->gym((int) $gym->id, 0, ownerView: true)['top_ten'],
            'conversions' => $conversions,
        ]);
    }

    public function updateSettings(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        $data = $request->validate(['gym_enabled' => ['required', 'boolean']]);
        $old = (bool) ($this->gymSettingService->all($gym)['member_rewards_enabled'] ?? false);
        $this->gymSettingService->update($gym, ['member_rewards_enabled' => (bool) $data['gym_enabled']]);
        $this->auditLogService->log('gym.rewards.settings.updated', 'update', $request, $gym, $gym,
            null, ['gym_enabled' => $old], ['gym_enabled' => (bool) $data['gym_enabled']]);

        return $this->success(['gym_enabled' => (bool) $data['gym_enabled']], 'Gym rewards setting saved.');
    }

    public function members(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        $today = now(config('rewards.timezone'))->toDateString();
        $monthStart = now(config('rewards.timezone'))->startOfMonth()->toDateString();
        $memberIds = MemberMembership::query()->where('gym_id', $gym->id)->where('status', 'active')
            ->whereDate('start_date', '<=', $today)->whereDate('expiry_date', '>=', $today)
            ->distinct()->pluck('member_id');
        $search = trim((string) $request->query('search', ''));
        $members = User::query()->whereIn('id', $memberIds)
            ->when($search !== '', fn ($query) => $query->where(fn ($nested) => $nested
                ->where('name', 'like', '%'.$search.'%')->orWhere('email', 'like', '%'.$search.'%')))
            ->orderBy('name')->limit(50)->get(['id', 'name', 'email']);
        $spent = MemberRewardEvent::query()->where('gym_id', $gym->id)
            ->whereIn('member_id', $members->pluck('id'))->where('type', 'owner_achievement')
            ->whereDate('local_date', '>=', $monthStart)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->selectRaw('member_id, SUM(gym_points) as points')->groupBy('member_id')->pluck('points', 'member_id');

        return $this->success($members->map(fn (User $member) => [
            'id' => $member->id, 'name' => $member->name, 'email' => $member->email,
            'monthly_award_points' => (int) ($spent[$member->id] ?? 0),
            'monthly_remaining_points' => max(0, 100 - (int) ($spent[$member->id] ?? 0)),
        ]));
    }

    public function updateWeeklyOff(Request $request, Branch $branch)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        abort_unless((int) $branch->gym_id === (int) $gym->id, 404);
        $data = $request->validate([
            'weekly_off' => ['present', 'array', 'max:7'],
            'weekly_off.*' => ['required', 'string', Rule::in(['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'])],
        ]);
        $old = $branch->weekly_off ?: [];
        $oldTimings = $branch->timings;
        $days = array_values(array_unique($data['weekly_off'] ?? []));
        $branch->update(['weekly_off' => $days]);
        if ($old !== $days) {
            $this->rewards->recordBranchScheduleChange($branch->fresh(), $old, $oldTimings, $request->user());
        }
        $this->auditLogService->log('gym.rewards.weekly_closure.updated', 'update', $request, $branch, $gym, $branch,
            ['weekly_off' => $old], ['weekly_off' => $days]);

        return $this->success($branch->only(['id', 'name', 'weekly_off']), 'Weekly closure days saved.');
    }

    public function closures(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);

        return $this->success(GymClosure::query()->where('gym_id', $gym->id)
            ->whereDate('closed_on', '>=', now(config('rewards.timezone'))->toDateString())
            ->orderBy('closed_on')->get());
    }

    public function storeClosure(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        $data = $request->validate([
            'branch_id' => ['nullable', 'integer', Rule::exists('branches', 'id')->where('gym_id', $gym->id)],
            'closed_on' => ['required', 'date_format:Y-m-d', 'after_or_equal:'.now(config('rewards.timezone'))->toDateString()],
            'reason' => ['required', 'string', 'max:200'],
        ]);
        if (isset($data['branch_id'])) {
            Branch::query()->where('gym_id', $gym->id)->findOrFail($data['branch_id']);
        }
        $closure = DB::transaction(function () use ($gym, $data, $request): GymClosure {
            $gym->newQuery()->whereKey($gym->id)->lockForUpdate()->firstOrFail();

            return GymClosure::query()->where('gym_id', $gym->id)
                ->where('branch_id', $data['branch_id'] ?? null)
                ->whereDate('closed_on', $data['closed_on'])->first()
                ?? GymClosure::query()->create([
                    'gym_id' => $gym->id,
                    'branch_id' => $data['branch_id'] ?? null,
                    'closed_on' => $data['closed_on'],
                    'reason' => $data['reason'],
                    'created_by_user_id' => $request->user()->id,
                ]);
        });

        if ($closure->wasRecentlyCreated && $this->rewards->enabled()) {
            $day = Carbon::parse($data['closed_on'], config('rewards.timezone'));
            AttendanceLog::query()->where('gym_id', $gym->id)
                ->when(isset($data['branch_id']), fn ($query) => $query->where('branch_id', $data['branch_id']))
                ->whereBetween('checked_in_at', [$day->copy()->startOfDay(), $day->copy()->endOfDay()])
                ->distinct()->pluck('member_id')
                ->each(fn ($memberId) => $this->rewards->rebuildAttendanceRewardsFrom((int) $memberId, $data['closed_on'], 'closure:'.$closure->id, $request->user()));
        }
        if ($closure->wasRecentlyCreated) {
            $this->auditLogService->log('gym.rewards.closure.created', 'create', $request, $closure, $gym,
                isset($data['branch_id']) ? Branch::query()->find($data['branch_id']) : null,
                null, $closure->toArray());
        }

        return $this->success($closure, 'Gym closure saved.');
    }

    public function destroyClosure(Request $request, GymClosure $closure)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        abort_unless((int) $closure->gym_id === (int) $gym->id, 404);
        $day = $closure->closed_on->toDateString();
        $branchId = $closure->branch_id;
        $old = $closure->toArray();
        DB::transaction(function () use ($request, $closure, $gym, $day, $branchId, $old): void {
            $closure->delete();
            $this->auditLogService->log('gym.rewards.closure.removed', 'delete', $request, $closure, $gym,
                $branchId ? Branch::query()->find($branchId) : null, $old);
            if ($this->rewards->enabled()) {
                $date = Carbon::parse($day, config('rewards.timezone'));
                AttendanceLog::query()->where('gym_id', $gym->id)
                    ->when($branchId, fn ($query) => $query->where('branch_id', $branchId))
                    ->whereBetween('checked_in_at', [$date->copy()->startOfDay(), $date->copy()->endOfDay()])
                    ->distinct()->pluck('member_id')
                    ->each(fn ($memberId) => $this->rewards->rebuildAttendanceRewardsFrom((int) $memberId, $day, 'closure-removed:'.$closure->id, $request->user()));
            }
        });

        return $this->success(null, 'Gym closure removed.');
    }

    public function award(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        $data = $request->validate([
            'member_id' => ['required', 'integer', 'exists:users,id'],
            'points' => ['required', 'integer', 'between:1,50'],
            'achievement_type' => ['required', 'string', 'max:50'],
            'reason' => ['required', 'string', 'min:5', 'max:200'],
            'reference' => ['required', 'uuid'],
        ]);
        $event = $this->rewards->awardAchievement(
            $request->user(), User::query()->findOrFail($data['member_id']),
            (int) $gym->id, (int) $data['points'], $data['reason'],
            $data['achievement_type'], $data['reference'],
        );
        if ($event->wasRecentlyCreated) {
            $this->auditLogService->log('gym.rewards.achievement.awarded', 'create', $request, $event, $gym,
                Branch::query()->find($event->branch_id), null, $event->toArray());
        }

        return $this->success($event, 'Achievement points awarded.');
    }

    public function awards(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);

        $page = MemberRewardEvent::query()->where('gym_id', $gym->id)
            ->where('type', 'owner_achievement')->latest('earned_at')->paginate(20);
        $reversals = MemberRewardEvent::query()->whereIn('reversal_of_event_id', $page->getCollection()->pluck('id'))
            ->get(['reversal_of_event_id', 'description', 'actor_user_id', 'created_at'])->keyBy('reversal_of_event_id');
        $names = User::query()->whereIn('id', $page->getCollection()->pluck('member_id')->merge($page->getCollection()->pluck('actor_user_id')))
            ->pluck('name', 'id');
        $reversalActors = User::query()->whereIn('id', $reversals->pluck('actor_user_id'))->pluck('name', 'id');
        $page->setCollection($page->getCollection()->map(function (MemberRewardEvent $event) use ($reversals, $names, $reversalActors): array {
            $data = $event->toArray();
            $data['member_name'] = $names[$event->member_id] ?? 'Member';
            $data['awarded_by_name'] = $names[$event->actor_user_id] ?? 'Owner';
            $reversal = $reversals->get($event->id);
            $data['reversed'] = $reversal !== null;
            $data['reversal_reason'] = $reversal?->description;
            $data['reversed_by_name'] = $reversal ? ($reversalActors[$reversal->actor_user_id] ?? 'Owner') : null;
            $data['reversed_at'] = $reversal?->created_at?->toIso8601String();

            return $data;
        }));

        return $this->paginated($page, $page->getCollection());
    }

    public function ledger(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);

        $sourceType = trim((string) $request->query('source_type', ''));
        $type = trim((string) $request->query('type', ''));
        $search = trim((string) $request->query('search', ''));

        $page = MemberRewardEvent::query()
            ->with(['member:id,name,email', 'actor:id,name'])
            ->where('gym_id', $gym->id)
            ->where('gym_points', '!=', 0)
            ->when($sourceType !== '', fn ($query) => $query->where(function ($nested) use ($sourceType): void {
                $nested->where('source_type', $sourceType)
                    ->orWhere('type', $sourceType);
            }))
            ->when($type !== '', fn ($query) => $query->where('type', $type))
            ->when($search !== '', fn ($query) => $query->where(function ($nested) use ($search): void {
                $like = '%'.$search.'%';
                $nested->where('description', 'like', $like)
                    ->orWhere('type', 'like', $like)
                    ->orWhere('source_type', 'like', $like)
                    ->orWhereHas('member', fn ($memberQuery) => $memberQuery
                        ->where('name', 'like', $like)
                        ->orWhere('email', 'like', $like));
            }))
            ->latest('earned_at')
            ->latest('id')
            ->paginate((int) $request->integer('per_page', 20));

        $reversedIds = MemberRewardEvent::query()
            ->whereIn('reversal_of_event_id', $page->getCollection()->pluck('id'))
            ->pluck('reversal_of_event_id')
            ->flip();

        $items = $page->getCollection()->map(function (MemberRewardEvent $event) use ($reversedIds): array {
            $data = $event->toArray();
            $data['reversed'] = $reversedIds->has($event->id);

            return $data;
        })->values();

        return $this->paginated($page, $items, 'Gym reward ledger fetched successfully.');
    }

    public function reverseAward(Request $request, MemberRewardEvent $event)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $this->assertOwner($request, $gym->owner_user_id);
        abort_unless((int) $event->gym_id === (int) $gym->id && $event->type === 'owner_achievement', 404);
        $data = $request->validate(['reason' => ['required', 'string', 'min:5', 'max:200']]);
        $reversal = $this->rewards->reverseEvent($event, $data['reason'], $request->user());
        if ($reversal->wasRecentlyCreated) {
            $this->auditLogService->log('gym.rewards.achievement.reversed', 'reverse', $request, $reversal, $gym,
                Branch::query()->find($event->branch_id), $event->toArray(), $reversal->toArray());
        }

        return $this->success($reversal, 'Achievement award reversed.');
    }

    private function assertOwner(Request $request, int $ownerId): void
    {
        abort_unless((int) $request->user()->id === $ownerId, 403, 'Only the gym owner can manage rewards.');
    }
}
