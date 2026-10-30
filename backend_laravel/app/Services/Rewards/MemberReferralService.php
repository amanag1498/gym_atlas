<?php

namespace App\Services\Rewards;

use App\Models\MemberMembership;
use App\Models\MemberReferralCode;
use App\Models\MemberReferralUse;
use App\Models\MemberRewardEvent;
use App\Models\User;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

class MemberReferralService
{
    public function __construct(private readonly MemberRewardService $rewards) {}

    public function codeFor(User $member): string
    {
        return DB::transaction(function () use ($member): string {
            User::query()->whereKey($member->id)->lockForUpdate()->firstOrFail();
            $record = MemberReferralCode::query()->where('member_id', $member->id)->first();
            if ($record) {
                return $record->code;
            }
            do {
                $code = strtoupper(Str::random(8));
            } while (MemberReferralCode::query()->where('code', $code)->exists());

            return MemberReferralCode::query()->create(['member_id' => $member->id, 'code' => $code])->code;
        });
    }

    public function applyCode(User $referee, string $code): bool
    {
        if (! $this->rewards->enabled() || ! $referee->email_verified_at) {
            return false;
        }
        $record = MemberReferralCode::query()->where('code', strtoupper(trim($code)))->first();
        if (! $record || (int) $record->member_id === (int) $referee->id) {
            return false;
        }

        return DB::transaction(function () use ($referee, $record): bool {
            User::query()->whereKey($referee->id)->lockForUpdate()->firstOrFail();
            if (MemberReferralUse::query()->where('referee_id', $referee->id)->exists()) {
                return false;
            }
            $hadActivity = MemberRewardEvent::query()->where('member_id', $referee->id)
                ->whereIn('type', ['attendance_global', 'workout_global'])->exists();
            MemberReferralUse::query()->create([
                'referrer_id' => $record->member_id,
                'referee_id' => $referee->id,
                'app_eligible' => $referee->created_at->gte(Carbon::parse(config('rewards.launch_at'), config('rewards.timezone')))
                    && ! $hadActivity,
            ]);

            return true;
        });
    }

    public function tryAwardAppReferral(User $referee): void
    {
        if (! $this->rewards->enabled() || ! $referee->email_verified_at) {
            return;
        }
        DB::transaction(function () use ($referee): void {
            $use = MemberReferralUse::query()->where('referee_id', $referee->id)->lockForUpdate()->first();
            if (! $use || ! $use->app_eligible || $use->app_referral_awarded_at || ! $this->activeActivity($referee->id, $use->created_at)) {
                return;
            }
            $event = $this->award($use, 'app_referral', null, null, 20, 0);
            if ($event->wasRecentlyCreated) {
                $use->update(['app_referral_awarded_at' => now()]);
                $this->badge((int) $use->referrer_id, 'social_connector', $use->id);
                $this->rewards->tryAwardCenturionBadge((int) $use->referrer_id, now(config('rewards.timezone'))->toDateString(), now());
            }
        });
    }

    public function tryAwardGymReferral(User $referee, int $gymId): void
    {
        if (! $this->rewards->gymEnabled($gymId) || ! $referee->email_verified_at) {
            return;
        }
        DB::transaction(function () use ($referee, $gymId): void {
            $use = MemberReferralUse::query()->where('referee_id', $referee->id)->lockForUpdate()->first();
            if (! $use || DB::table('member_gym_referral_conversions')->where('referral_use_id', $use->id)->where('gym_id', $gymId)->exists()) {
                return;
            }
            $today = now(config('rewards.timezone'))->toDateString();
            $inviterMembership = $this->activeMembership((int) $use->referrer_id, $gymId, $today);
            $refereeMembership = $this->activeMembership((int) $referee->id, $gymId, $today);
            if (! $inviterMembership || ! $refereeMembership || $refereeMembership->created_at->lt($use->created_at)) {
                return;
            }
            if (MemberMembership::query()->where('member_id', $referee->id)->where('gym_id', $gymId)
                ->where('created_at', '<', $use->created_at)->exists()) {
                return;
            }
            // A gym conversion requires the referee's first rewarded visit at this gym.
            $visit = MemberRewardEvent::query()->where('member_id', $referee->id)->where('gym_id', $gymId)
                ->where('type', 'attendance')
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->orderBy('earned_at')->orderBy('id')->first();
            if (! $visit || $visit->earned_at->lt($use->created_at)) {
                return;
            }
            $this->award($use, 'gym_referral', $gymId, $inviterMembership, 50, 50, (int) $visit->source_id);
            DB::table('member_gym_referral_conversions')->insert([
                'referral_use_id' => $use->id, 'gym_id' => $gymId, 'attendance_id' => $visit->source_id,
                'awarded_at' => now(), 'created_at' => now(), 'updated_at' => now(),
            ]);
            $this->badge((int) $use->referrer_id, 'gym_explorer', $use->id);
            $this->rewards->tryAwardCenturionBadge((int) $use->referrer_id, now(config('rewards.timezone'))->toDateString(), now());
        });
    }

    public function reconcileForReferee(User $referee, ?User $actor = null): void
    {
        $use = MemberReferralUse::query()->where('referee_id', $referee->id)->first();
        if (! $use) {
            return;
        }
        if ($use->app_referral_awarded_at && ! $this->activeActivity($referee->id, $use->created_at)) {
            $this->reverseActive($use, 'app_referral', null, $actor);
            $use->update(['app_referral_awarded_at' => null]);
        }
        $conversions = DB::table('member_gym_referral_conversions')->where('referral_use_id', $use->id)->get();
        foreach ($conversions as $conversion) {
            $valid = MemberRewardEvent::query()->where('member_id', $referee->id)
                ->where('type', 'attendance')->where('source_id', $conversion->attendance_id)
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->exists();
            if (! $valid) {
                $this->reverseActive($use, 'gym_referral', (int) $conversion->gym_id, $actor);
                DB::table('member_gym_referral_conversions')->where('id', $conversion->id)->delete();
            }
        }
        foreach (['social_connector' => 'app_referral', 'gym_explorer' => 'gym_referral'] as $slug => $type) {
            $hasReward = MemberRewardEvent::query()->where('member_id', $use->referrer_id)->where('type', $type)
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))->exists();
            if (! $hasReward) {
                MemberRewardEvent::query()->where('member_id', $use->referrer_id)->where('type', 'badge')
                    ->where('source_type', 'member_referral_use')->where('source_id', $use->id)
                    ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                    ->get()->filter(fn (MemberRewardEvent $badge) => ($badge->metadata['badge_slug'] ?? null) === $slug)
                    ->each(fn (MemberRewardEvent $badge) => $this->rewards->reverseEvent($badge, 'Referral evidence changed', $actor));
            }
        }
        $this->tryAwardAppReferral($referee);
        MemberRewardEvent::query()->where('member_id', $referee->id)->where('type', 'attendance')
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->distinct()->pluck('gym_id')
            ->each(fn ($gymId) => $this->tryAwardGymReferral($referee, (int) $gymId));
    }

    private function activeActivity(int $memberId, $after): bool
    {
        return MemberRewardEvent::query()->where('member_id', $memberId)
            ->whereIn('type', ['attendance_global', 'workout_global'])->where('earned_at', '>=', $after)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->exists();
    }

    private function activeMembership(int $memberId, int $gymId, string $today): ?MemberMembership
    {
        return MemberMembership::query()->where('member_id', $memberId)->where('gym_id', $gymId)
            ->where('status', 'active')->whereDate('start_date', '<=', $today)->whereDate('expiry_date', '>=', $today)
            ->latest('start_date')->first();
    }

    private function award(MemberReferralUse $use, string $type, ?int $gymId, ?MemberMembership $membership, int $global, int $gym, ?int $attendanceId = null): MemberRewardEvent
    {
        $base = "{$type}:use:{$use->id}:gym:".($gymId ?? 'global');
        $active = $this->activeEventForKey($base);
        if ($active) {
            return $active;
        }
        $previous = MemberRewardEvent::query()->where('event_key', $base)->first();
        $key = $previous && MemberRewardEvent::query()->where('reversal_of_event_id', $previous->id)->exists()
            ? $base.':reissue:'.MemberRewardEvent::query()->where('event_key', 'like', $base.':reissue:%')->count() : $base;

        return MemberRewardEvent::query()->firstOrCreate(['event_key' => $key], [
            'member_id' => $use->referrer_id, 'gym_id' => $gymId, 'branch_id' => $membership?->branch_id,
            'member_membership_id' => $membership?->id, 'type' => $type, 'source_type' => 'member_referral_use',
            'source_id' => $use->id, 'global_points' => $global, 'gym_points' => $gym,
            'local_date' => now(config('rewards.timezone'))->toDateString(), 'earned_at' => now(),
            'description' => $type === 'app_referral' ? 'App referral converted' : 'Gym referral converted',
            'metadata' => ['referee_id' => $use->referee_id, 'attendance_id' => $attendanceId],
        ]);
    }

    private function reverseActive(MemberReferralUse $use, string $type, ?int $gymId, ?User $actor): void
    {
        MemberRewardEvent::query()->where('source_type', 'member_referral_use')->where('source_id', $use->id)
            ->where('type', $type)->when($gymId !== null, fn ($query) => $query->where('gym_id', $gymId))
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->get()->each(fn (MemberRewardEvent $event) => $this->rewards->reverseEvent($event, 'Referral evidence changed', $actor));
    }

    private function badge(int $memberId, string $slug, int $useId): void
    {
        $base = "badge:{$slug}:member:{$memberId}";
        if ($this->activeEventForKey($base)) {
            return;
        }
        $previous = MemberRewardEvent::query()->where('event_key', $base)->first();
        $key = $previous && MemberRewardEvent::query()->where('reversal_of_event_id', $previous->id)->exists()
            ? $base.':reissue:'.MemberRewardEvent::query()->where('event_key', 'like', $base.':reissue:%')->count() : $base;
        MemberRewardEvent::query()->firstOrCreate(['event_key' => $key], [
            'member_id' => $memberId, 'type' => 'badge', 'source_type' => 'member_referral_use',
            'source_id' => $useId, 'global_points' => 0, 'gym_points' => 0,
            'local_date' => now(config('rewards.timezone'))->toDateString(), 'earned_at' => now(),
            'description' => "Badge unlocked: {$slug}", 'metadata' => ['badge_slug' => $slug, 'scope' => 'global'],
        ]);
    }

    private function activeEventForKey(string $key): ?MemberRewardEvent
    {
        return MemberRewardEvent::query()
            ->where(fn ($query) => $query->where('event_key', $key)->orWhere('event_key', 'like', $key.':reissue:%'))
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->latest('id')->first();
    }
}
