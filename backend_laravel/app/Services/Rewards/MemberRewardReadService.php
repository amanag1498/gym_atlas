<?php

namespace App\Services\Rewards;

use App\Models\MemberDailyStep;
use App\Models\MemberReferralUse;
use App\Models\MemberRewardEvent;
use App\Models\MemberRewardProfile;
use App\Models\User;
use App\Services\Member\MemberAppService;
use Illuminate\Support\Facades\DB;

class MemberRewardReadService
{
    public function __construct(
        private readonly MemberRewardService $rewards,
        private readonly MemberAppService $members,
        private readonly MemberRewardRankingService $rankings,
        private readonly MemberReferralService $referrals,
        private readonly GymRewardPerkService $perks,
        private readonly RewardGoalService $goals,
    ) {}

    public function summary(User $member): array
    {
        if (! $this->rewards->enabled()) {
            return ['enabled' => false];
        }

        $this->members->assertRequestedGymContextAccessible($member);
        $today = now(config('rewards.timezone'))->toDateString();
        $rawMembership = $this->members->currentMembershipFor($member);
        $gymStatus = 'active';
        $membership = $rawMembership;

        if ($rawMembership === null) {
            $gymStatus = 'no_membership';
            $membership = null;
        } elseif ($rawMembership->status === 'frozen') {
            $gymStatus = 'membership_paused';
            $membership = null;
        } elseif ($rawMembership->status !== 'active'
            || $rawMembership->start_date->toDateString() > $today
            || $rawMembership->expiry_date->toDateString() < $today) {
            $gymStatus = 'membership_inactive';
            $membership = null;
        } elseif (! $this->rewards->gymEnabled((int) $rawMembership->gym_id)) {
            $gymStatus = 'gym_disabled';
            $membership = null;
        }

        $profile = MemberRewardProfile::query()->whereKey($member->id)->first();
        $global = $this->rankings->global((int) $member->id);
        $gym = $membership ? $this->rankings->gym((int) $membership->gym_id, (int) $member->id) : null;
        $historyQuery = MemberRewardEvent::query()->where('member_id', $member->id);
        $totalEvents = (clone $historyQuery)->count();
        $history = (clone $historyQuery)
            ->orderByDesc('earned_at')->orderByDesc('id')->limit(20)->get()
            ->map(fn (MemberRewardEvent $event) => $this->presentEvent($event))
            ->values()->all();

        $stepDate = now(config('rewards.timezone'))->toDateString();
        $steps = (int) (MemberDailyStep::query()->where('user_id', $member->id)
            ->whereDate('step_date', $stepDate)->where('source', '!=', 'manual')->value('steps') ?? 0);
        $stepPoints = (int) MemberRewardEvent::query()->where('member_id', $member->id)
            ->where('type', 'steps')->whereDate('local_date', $stepDate)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->sum('global_points');
        $nextStep = collect([3000, 6000, 9000, 12000, 15000])->first(fn (int $target) => $steps < $target);

        $badges = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->orderBy('earned_at')
            ->orderBy('id')
            ->get()
            ->map(fn (MemberRewardEvent $event) => [
                'slug' => $event->metadata['badge_slug'] ?? null,
                'scope' => $event->metadata['scope'] ?? null,
                'gym_id' => $event->gym_id,
                'earned_at' => $event->earned_at->toIso8601String(),
            ])
            ->values()
            ->all();

        $earnedBadgesBySlug = collect($badges)
            ->filter(fn (array $badge) => filled($badge['slug'] ?? null))
            ->keyBy('slug');

        $badgesCatalog = collect([
            [
                'slug' => 'first_visit',
                'title' => 'First Visit',
                'description' => 'Complete your first checked-in visit at your gym.',
            ],
            [
                'slug' => 'three_day_streak',
                'title' => '3-Day Streak',
                'description' => 'Check in on 3 consecutive open gym days.',
            ],
            [
                'slug' => 'centurion',
                'title' => 'Centurion',
                'description' => 'Earn 100 cumulative global reward points.',
            ],
            [
                'slug' => 'social_connector',
                'title' => 'Social Connector',
                'description' => 'Refer a friend who completes their first eligible activity.',
            ],
            [
                'slug' => 'gym_explorer',
                'title' => 'Gym Explorer',
                'description' => 'Refer a friend who joins and visits your gym.',
            ],
        ])->map(function (array $definition) use ($earnedBadgesBySlug): array {
            $earned = $earnedBadgesBySlug->get($definition['slug']);

            return [
                ...$definition,
                'earned' => $earned !== null,
                'earned_at' => $earned['earned_at'] ?? null,
            ];
        })->values()->all();

        $appliedUse = MemberReferralUse::query()->where('referee_id', $member->id)->first();
        $emailVerified = $member->email_verified_at !== null;
        $applied = $appliedUse !== null;
        $canApply = $emailVerified && ! $applied;

        $invitedCount = MemberReferralUse::query()->where('referrer_id', $member->id)->count();
        $convertedCount = DB::table('member_gym_referral_conversions as conversions')
            ->join('member_referral_uses as uses', 'uses.id', '=', 'conversions.referral_use_id')
            ->where('uses.referrer_id', $member->id)
            ->count();

        return [
            'enabled' => true,
            'timezone' => config('rewards.timezone'),
            'leaderboard_visible' => (bool) $profile?->leaderboard_visible,
            'display_name' => $profile?->display_name,
            'gym_status' => $gymStatus,
            'gym_status_gym_name' => $rawMembership?->gym?->name,
            'global' => $global,
            'global_streak' => $this->rewards->streakSnapshot((int) $member->id),
            'gym' => $membership ? [
                'gym_id' => $membership->gym_id,
                'gym_name' => $membership->gym?->name,
                'membership_id' => $membership->id,
                'window_days' => 30,
                'streak' => $this->rewards->streakSnapshot((int) $member->id, (int) $membership->gym_id, (int) $membership->id),
                ...$gym,
            ] : null,
            'today_steps' => [
                'steps' => $steps,
                'points' => $stepPoints,
                'next_target' => $nextStep,
                'next_target_points' => match ($nextStep) {
                    3000 => 3, 6000 => 7, 9000 => 10, 12000 => 15, 15000 => 20,
                    default => null,
                },
            ],
            'recent_events' => $history,
            'events_has_more' => $totalEvents > 20,
            'badges' => $badges,
            'badges_catalog' => $badgesCatalog,
            'weekly_quest' => $membership ? $this->rewards->weeklyQuestSnapshot($membership) : null,
            'goals' => $this->goals->snapshotsForMember($member, $membership),
            'perks' => $membership ? $this->perks->forMember($member, (int) $membership->gym_id) : [],
            'referral' => [
                'code' => $this->referrals->codeFor($member),
                'applied' => $applied,
                'can_apply' => $canApply,
                'email_verified' => $emailVerified,
                'applied_app_eligible' => (bool) ($appliedUse?->app_eligible ?? false),
                'invited_count' => $invitedCount,
                'converted_count' => $convertedCount,
                'can_apply_reason' => $canApply ? null : ($applied ? 'already_applied' : 'verify_email'),
            ],
        ];
    }

    public function events(User $member, int $page = 1, int $perPage = 20): array
    {
        if (! $this->rewards->enabled()) {
            return [
                'items' => [],
                'current_page' => 1,
                'last_page' => 1,
                'total' => 0,
                'has_more' => false,
            ];
        }

        $safePerPage = max(1, min(50, $perPage));
        $paginator = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->orderByDesc('earned_at')
            ->orderByDesc('id')
            ->paginate($safePerPage, ['*'], 'page', max(1, $page));

        return [
            'items' => $paginator->getCollection()->map(fn (MemberRewardEvent $event) => $this->presentEvent($event))->values()->all(),
            'current_page' => $paginator->currentPage(),
            'last_page' => $paginator->lastPage(),
            'total' => $paginator->total(),
            'has_more' => $paginator->hasMorePages(),
        ];
    }

    private function presentEvent(MemberRewardEvent $event): array
    {
        return [
            'id' => $event->id,
            'type' => $event->type,
            'description' => $event->description,
            'global_points' => $event->global_points,
            'gym_points' => $event->gym_points,
            'earned_at' => $event->earned_at->toIso8601String(),
            'gym_id' => $event->gym_id,
        ];
    }
}
