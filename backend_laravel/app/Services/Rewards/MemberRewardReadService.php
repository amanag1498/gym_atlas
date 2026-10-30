<?php

namespace App\Services\Rewards;

use App\Models\MemberDailyStep;
use App\Models\MemberReferralUse;
use App\Models\MemberRewardEvent;
use App\Models\MemberRewardProfile;
use App\Models\User;
use App\Services\Member\MemberAppService;

class MemberRewardReadService
{
    public function __construct(
        private readonly MemberRewardService $rewards,
        private readonly MemberAppService $members,
        private readonly MemberRewardRankingService $rankings,
        private readonly MemberReferralService $referrals,
        private readonly GymRewardPerkService $perks,
    ) {}

    public function summary(User $member): array
    {
        if (! $this->rewards->enabled()) {
            return ['enabled' => false];
        }

        $this->members->assertRequestedGymContextAccessible($member);
        $today = now(config('rewards.timezone'))->toDateString();
        $membership = $this->members->currentMembershipFor($member);
        if ($membership?->status !== 'active' || $membership->start_date->toDateString() > $today
            || $membership->expiry_date->toDateString() < $today
            || ! $this->rewards->gymEnabled((int) $membership->gym_id)) {
            $membership = null;
        }

        $profile = MemberRewardProfile::query()->whereKey($member->id)->first();
        $global = $this->rankings->global((int) $member->id);
        $gym = $membership ? $this->rankings->gym((int) $membership->gym_id, (int) $member->id) : null;
        $history = MemberRewardEvent::query()->where('member_id', $member->id)
            ->orderByDesc('earned_at')->orderByDesc('id')->limit(20)->get()
            ->map(fn (MemberRewardEvent $event) => [
                'type' => $event->type,
                'description' => $event->description,
                'global_points' => $event->global_points,
                'gym_points' => $event->gym_points,
                'earned_at' => $event->earned_at->toIso8601String(),
                'gym_id' => $event->gym_id,
            ])->values()->all();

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

        return [
            'enabled' => true,
            'timezone' => config('rewards.timezone'),
            'leaderboard_visible' => (bool) $profile?->leaderboard_visible,
            'display_name' => $profile?->display_name,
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
            'badges' => $badges,
            'weekly_quest' => $membership ? $this->rewards->weeklyQuestSnapshot($membership) : null,
            'perks' => $membership ? $this->perks->forMember($member, (int) $membership->gym_id) : [],
            'referral' => [
                'code' => $this->referrals->codeFor($member),
                'applied' => MemberReferralUse::query()->where('referee_id', $member->id)->exists(),
                'can_apply' => $member->email_verified_at !== null
                    && ! MemberReferralUse::query()->where('referee_id', $member->id)->exists(),
            ],
        ];
    }
}
