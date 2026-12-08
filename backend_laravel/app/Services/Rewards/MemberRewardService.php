<?php

namespace App\Services\Rewards;

use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\BranchRewardSchedule;
use App\Models\Gym;
use App\Models\GymClosure;
use App\Models\GymSetting;
use App\Models\MemberDailyStep;
use App\Models\MemberMembership;
use App\Models\MemberRewardEvent;
use App\Models\MemberRewardExit;
use App\Models\MemberRewardPause;
use App\Models\User;
use App\Models\WorkoutSession;
use App\Support\Scheduling\OperatingHours;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

class MemberRewardService
{
    public function enabled(): bool
    {
        return (bool) config('rewards.enabled', false)
            && filled(config('rewards.launch_at'))
            && now(config('rewards.timezone'))->gte($this->launchAt());
    }

    public function gymEnabled(int $gymId): bool
    {
        $stored = GymSetting::query()->where('gym_id', $gymId)->where('key', 'member_rewards_enabled')->first();

        return $this->enabled() && (bool) ($stored?->value['value'] ?? config('rewards.gym_default_enabled', false));
    }

    public function recordBranchScheduleChange(Branch $branch, array $previousWeeklyOff, ?array $previousTimings = null, ?User $actor = null): void
    {
        if (! $this->enabled()) {
            return;
        }
        $today = now(config('rewards.timezone'))->toDateString();
        $launchDate = filled(config('rewards.launch_at')) ? $this->launchAt()->toDateString() : $today;
        DB::transaction(function () use ($branch, $previousWeeklyOff, $previousTimings, $actor, $today, $launchDate): void {
            if ($launchDate < $today && ! BranchRewardSchedule::query()->where('branch_id', $branch->id)->exists()) {
                BranchRewardSchedule::query()->create([
                    'branch_id' => $branch->id, 'effective_on' => $launchDate,
                    'weekly_off' => $previousWeeklyOff, 'timings' => $previousTimings,
                ]);
            }
            $existingSchedule = BranchRewardSchedule::query()
                ->where('branch_id', $branch->id)
                ->whereDate('effective_on', $today)
                ->first();
            if ($existingSchedule) {
                $existingSchedule->update([
                    'weekly_off' => $branch->weekly_off ?: [],
                    'timings' => $branch->timings,
                ]);
            } else {
                BranchRewardSchedule::query()->create([
                    'branch_id' => $branch->id,
                    'effective_on' => $today,
                    'weekly_off' => $branch->weekly_off ?: [],
                    'timings' => $branch->timings,
                ]);
            }
            if (! $this->gymEnabled((int) $branch->gym_id)) {
                return;
            }
            $weekStart = now(config('rewards.timezone'))->startOfWeek();
            $revision = 'schedule:'.Str::uuid();
            AttendanceLog::query()->where('branch_id', $branch->id)
                ->whereBetween('checked_in_at', [$weekStart, now(config('rewards.timezone'))])
                ->distinct()->pluck('member_id')
                ->each(fn ($memberId) => $this->rebuildAttendanceRewardsFrom((int) $memberId, $today, $revision, $actor));
        });
    }

    public function pauseMembership(MemberMembership $membership): void
    {
        if (! $this->enabled()) {
            return;
        }
        $today = now(config('rewards.timezone'))->toDateString();
        $hasVisitToday = $this->hasActiveAward((int) $membership->member_id, 'attendance', $today, (int) $membership->gym_id);
        MemberRewardPause::query()->firstOrCreate([
            'member_membership_id' => $membership->id,
            'started_on' => $hasVisitToday
                ? now(config('rewards.timezone'))->addDay()->toDateString()
                : $today,
        ]);
    }

    public function resumeMembership(MemberMembership $membership): void
    {
        if (! $this->enabled()) {
            return;
        }
        $pause = MemberRewardPause::query()->where('member_membership_id', $membership->id)
            ->whereNull('ended_on')->latest('started_on')->first();
        if ($pause) {
            $lastPausedDay = now(config('rewards.timezone'))->subDay()->toDateString();
            if ($pause->started_on->toDateString() > $lastPausedDay) {
                $pause->delete();
            } else {
                $pause->update(['ended_on' => $lastPausedDay]);
            }
        }
        $this->awardMembership($membership);
    }

    public function endMembership(MemberMembership $membership): void
    {
        if (! $this->enabled()) {
            return;
        }
        $today = now(config('rewards.timezone'))->toDateString();
        $hasVisitToday = $this->hasActiveAward((int) $membership->member_id, 'attendance', $today, (int) $membership->gym_id);
        MemberRewardExit::query()->firstOrCreate([
            'member_membership_id' => $membership->id,
        ], ['ended_on' => $hasVisitToday ? $today : now(config('rewards.timezone'))->subDay()->toDateString()]);
    }

    public function reverseEvent(MemberRewardEvent $event, string $reason, ?User $actor = null): MemberRewardEvent
    {
        if (! $this->enabled() || $event->reversal_of_event_id !== null || ($event->global_points === 0 && $event->gym_points === 0 && $event->type !== 'badge')) {
            throw ValidationException::withMessages(['event' => ['This reward cannot be reversed.']]);
        }

        return DB::transaction(function () use ($event, $reason, $actor): MemberRewardEvent {
            $this->lockMember((int) $event->member_id);

            return MemberRewardEvent::query()->firstOrCreate(
                ['event_key' => "reversal:{$event->id}"],
                [
                    'member_id' => $event->member_id,
                    'gym_id' => $event->gym_id,
                    'branch_id' => $event->branch_id,
                    'member_membership_id' => $event->member_membership_id,
                    'actor_user_id' => $actor?->id,
                    'type' => $event->type.'_reversal',
                    'rule_version' => $event->rule_version,
                    'source_type' => $event->source_type,
                    'source_id' => $event->source_id,
                    'reversal_of_event_id' => $event->id,
                    'global_points' => -$event->global_points,
                    'gym_points' => -$event->gym_points,
                    'local_date' => $event->local_date,
                    'earned_at' => $event->earned_at,
                    'description' => mb_substr('Reversed: '.$reason, 0, 200),
                    'metadata' => ['original_event_id' => $event->id],
                ],
            );
        });
    }

    public function rebuildAttendanceRewardsFrom(int $memberId, string $changedDate, string $revision, ?User $actor = null): void
    {
        if (! $this->enabled()) {
            return;
        }

        DB::transaction(function () use ($memberId, $changedDate, $revision, $actor): void {
            $this->lockMember($memberId);
            $start = Carbon::parse($changedDate, config('rewards.timezone'))->startOfWeek();
            $types = ['attendance', 'attendance_global', 'workout', 'workout_global', 'weekly_consistency', 'weekly_consistency_global', 'streak_milestone', 'streak_milestone_global'];
            MemberRewardEvent::query()->where('member_id', $memberId)
                ->whereIn('type', $types)->whereDate('local_date', '>=', $start->toDateString())
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->orderBy('id')->get()
                ->each(fn (MemberRewardEvent $event) => $this->reverseEvent($event, 'Attendance evidence changed', $actor));

            MemberRewardEvent::query()->where('member_id', $memberId)->where('type', 'badge')
                ->where('source_type', 'attendance')->whereDate('local_date', '>=', $start->toDateString())
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->get()->each(fn (MemberRewardEvent $event) => $this->reverseEvent($event, 'Attendance evidence changed', $actor));

            AttendanceLog::query()->where('member_id', $memberId)
                ->where('checked_in_at', '>=', $start)
                ->orderBy('checked_in_at')->orderBy('id')
                ->get()->each(fn (AttendanceLog $log) => $this->awardAttendance($log, $revision));

            app(MemberReferralService::class)->reconcileForReferee(User::query()->findOrFail($memberId), $actor);

            $activeGlobalPoints = (int) MemberRewardEvent::query()->where('member_id', $memberId)
                ->where('global_points', '>', 0)
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->sum('global_points');
            if ($activeGlobalPoints < 100) {
                MemberRewardEvent::query()->where('member_id', $memberId)->where('type', 'badge')
                    ->where('source_type', 'member_reward_event')
                    ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                    ->get()->each(fn (MemberRewardEvent $event) => $this->reverseEvent($event, 'Points threshold changed', $actor));
            }
        });
    }

    public function streakSnapshot(int $memberId, ?int $gymId = null, ?int $membershipId = null): array
    {
        $events = MemberRewardEvent::query()->where('member_id', $memberId)
            ->where('type', $gymId === null ? 'attendance_global' : 'attendance')
            ->when($gymId !== null, fn ($query) => $query->where('gym_id', $gymId))
            ->when($membershipId !== null, function ($query) use ($membershipId): void {
                $membership = MemberMembership::query()->findOrFail($membershipId);
                $query->whereDate('local_date', '>=', $this->enrollmentPeriodStart($membership));
            })
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->orderByDesc('local_date')->orderByDesc('id')->get();
        $latest = $events->first();
        $best = $events->max(fn (MemberRewardEvent $event) => (int) ($event->metadata['streak_days'] ?? 1)) ?? 0;
        if (! $latest) {
            return ['current_days' => 0, 'best_days' => 0, 'last_visit_on' => null];
        }

        $current = (int) ($latest->metadata['streak_days'] ?? 1);
        $last = $latest->local_date->toDateString();
        $cursor = Carbon::parse($last, config('rewards.timezone'))->addDay();
        $today = now(config('rewards.timezone'))->startOfDay();
        while ($cursor->lt($today)) {
            if ($this->eligibleOpenDay($memberId, $cursor->toDateString(), $gymId)) {
                $current = 0;
                break;
            }
            $cursor->addDay();
        }

        return ['current_days' => $current, 'best_days' => $best, 'last_visit_on' => $last];
    }

    public function weeklyQuestSnapshot(MemberMembership $membership): array
    {
        $start = now(config('rewards.timezone'))->startOfWeek();
        $end = $start->copy()->endOfWeek();
        $eligible = 0;
        for ($day = $start->copy(); $day->lte($end); $day->addDay()) {
            if ($day->toDateString() >= $this->enrollmentPeriodStart($membership)
                && $this->eligibleOpenDay((int) $membership->member_id, $day->toDateString(), (int) $membership->gym_id)) {
                $eligible++;
            }
        }
        $visits = MemberRewardEvent::query()->where('member_id', $membership->member_id)
            ->where('gym_id', $membership->gym_id)->where('type', 'attendance')
            ->whereDate('local_date', '>=', $start->toDateString())
            ->whereDate('local_date', '<=', $end->toDateString())
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->distinct()->count('local_date');
        $target = $eligible >= 2 ? min(3, $eligible) : null;

        return ['week_start' => $start->toDateString(), 'visits' => $visits, 'target' => $target,
            'gym_points' => $target ? 20 : 0, 'global_points' => $target ? 20 : 0];
    }

    private function enrollmentPeriodStart(MemberMembership $membership): string
    {
        $start = $membership->start_date;
        $prior = MemberMembership::query()->where('member_id', $membership->member_id)
            ->where('gym_id', $membership->gym_id)
            ->whereDate('start_date', '<', $start->toDateString())
            ->orderByDesc('start_date')->get();
        foreach ($prior as $earlier) {
            if (MemberRewardExit::query()->whereKey($earlier->id)->exists()
                || $start->gt($earlier->expiry_date->copy()->addDay())) {
                break;
            }
            $start = $earlier->start_date;
        }

        return $start->toDateString();
    }

    public function awardAttendance(AttendanceLog $attendance, ?string $revision = null): void
    {
        if (! $this->gymEnabled((int) $attendance->gym_id) || $attendance->checked_in_at->lt($this->launchAt())) {
            return;
        }

        DB::transaction(function () use ($attendance, $revision): void {
            $member = $this->lockMember((int) $attendance->member_id);
            if ($attendance->checked_in_at->lt($member->created_at)) {
                return;
            }
            $branch = Branch::query()->find($attendance->branch_id);
            if (! $branch) {
                return;
            }
            $date = $attendance->checked_in_at->copy()->timezone(config('rewards.timezone'))->toDateString();
            $membership = $this->membershipOnDate((int) $attendance->member_id, (int) $attendance->gym_id, $date);
            if (! $membership || ! $this->isOpenDate($branch, $date)) {
                return;
            }

            $suffix = $revision ? ":{$revision}" : '';
            $key = "attendance:gym:{$attendance->gym_id}:member:{$attendance->member_id}:{$date}{$suffix}";
            $gymStreak = 0;
            if (! $this->hasActiveAward((int) $attendance->member_id, 'attendance', $date, (int) $attendance->gym_id)) {
                $gymStreak = $this->streakBefore($attendance, $membership, $date, false) + 1;
                $gymPoints = 10 + $this->streakBonus($gymStreak);
                $gymEvent = $this->record($key, (int) $attendance->member_id, 'attendance', 'attendance', (int) $attendance->id, 0, $gymPoints, $date, $attendance->checked_in_at, "Gym visit · +{$gymPoints}", (int) $attendance->gym_id, (int) $branch->id, (int) $membership->id, null, ['streak_days' => $gymStreak]);

                // First-visit badge: only on very first attendance at this gym ever
                $isFirstGymVisit = MemberRewardEvent::query()
                    ->where('member_id', $attendance->member_id)
                    ->where('gym_id', $attendance->gym_id)
                    ->where('type', 'attendance')
                    ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                    ->count() === 1;
                if ($isFirstGymVisit) {
                    $this->awardFirstVisitBadge((int) $attendance->member_id, (int) $attendance->gym_id, (int) $membership->id, $date, $attendance->checked_in_at, (int) $attendance->id);
                }

                // Three-day streak badge
                if ($gymStreak === 3) {
                    $this->awardThreeDayStreakBadge((int) $attendance->member_id, (int) $attendance->gym_id, (int) $membership->id, (int) $branch->id, $date, $attendance->checked_in_at, (int) $attendance->id);
                }
            }

            $globalStreak = 0;
            $globalEventCreated = false;
            if (! $this->hasActiveAward((int) $attendance->member_id, 'attendance_global', $date)) {
                $globalStreak = $this->streakBefore($attendance, $membership, $date, true) + 1;
                $globalPoints = 10 + $this->streakBonus($globalStreak);
                $globalEvent = $this->record("attendance:global:{$attendance->member_id}:{$date}{$suffix}", (int) $attendance->member_id, 'attendance_global', 'attendance', (int) $attendance->id, $globalPoints, 0, $date, $attendance->checked_in_at, "Gym visit · +{$globalPoints}", null, null, null, null, ['streak_days' => $globalStreak]);
                $globalEventCreated = $globalEvent->wasRecentlyCreated;
            }

            // Streak milestone awards (gym and global)
            if ($gymStreak > 0 || $globalStreak > 0) {
                $this->awardStreakMilestones(
                    (int) $attendance->member_id,
                    $gymStreak,
                    $globalStreak,
                    $date,
                    $attendance->checked_in_at,
                    (int) $attendance->gym_id,
                    (int) $branch->id,
                    (int) $membership->id,
                    (int) $attendance->id,
                );
            }

            // Trigger app referral check after the member's first qualifying global attendance
            if ($globalEventCreated) {
                app(MemberReferralService::class)->tryAwardAppReferral($member);
            }
            // Trigger gym referral check after every attendance (idempotent)
            app(MemberReferralService::class)->tryAwardGymReferral($member, (int) $attendance->gym_id);

            // Check centurion badge after any points may have been awarded this visit
            if ($globalStreak > 0) {
                $this->tryAwardCenturionBadge((int) $attendance->member_id, $date, $attendance->checked_in_at);
            }

            $this->awardWeeklyConsistency($attendance, $membership, $branch, $date, $revision);

            // A member can begin a workout before staff records the visit.
            WorkoutSession::query()
                ->where('member_id', $attendance->member_id)
                ->where('status', 'completed')
                ->whereBetween('started_at', [
                    $attendance->checked_in_at->copy()->subHours(2),
                    $attendance->checked_in_at->copy()->addHour(),
                ])
                ->get()
                ->each(fn (WorkoutSession $session) => $this->awardWorkout($session, $revision));

            app(RewardGoalService::class)->evaluateForMember(
                $member,
                (int) $attendance->gym_id,
                ['gym_visits'],
                $attendance->checked_in_at,
            );
        });
    }

    public function awardWorkout(WorkoutSession $session, ?string $revision = null): void
    {
        if (! $this->enabled() || ($session->gym_id && ! $this->gymEnabled((int) $session->gym_id))
            || $session->status !== 'completed' || ! $session->started_at || ! $session->completed_at
            || $session->started_at->lt($this->launchAt())) {
            return;
        }
        if (! $session->exercises()->where('performed_status', 'completed')
            ->whereHas('sets', fn ($sets) => $sets->where('is_completed', true)
                ->where(fn ($work) => $work->where('reps', '>', 0)
                    ->orWhere('duration_seconds', '>', 0)
                    ->orWhere('distance_meters', '>', 0)))
            ->exists()) {
            return;
        }

        DB::transaction(function () use ($session, $revision): void {
            $member = $this->lockMember((int) $session->member_id);
            if ($session->started_at->lt($member->created_at)) {
                return;
            }
            $attendance = AttendanceLog::query()
                ->where('member_id', $session->member_id)
                ->whereBetween('checked_in_at', [
                    $session->started_at->copy()->subHour(),
                    $session->started_at->copy()->addHours(2),
                ])
                ->when($session->gym_id !== null, fn ($query) => $query->where('gym_id', $session->gym_id))
                ->when($session->branch_id !== null, fn ($query) => $query->where('branch_id', $session->branch_id))
                ->orderBy('checked_in_at')
                ->get()
                ->first(function (AttendanceLog $log): bool {
                    $branch = Branch::query()->find($log->branch_id);
                    if (! $branch) {
                        return false;
                    }
                    $date = $log->checked_in_at->copy()->timezone(config('rewards.timezone'))->toDateString();

                    return $this->isOpenDate($branch, $date)
                        && $this->membershipOnDate((int) $log->member_id, (int) $log->gym_id, $date) !== null;
                });
            if (! $attendance) {
                return;
            }
            if (! $this->gymEnabled((int) $attendance->gym_id)) {
                return;
            }
            $branch = Branch::query()->findOrFail($attendance->branch_id);
            $date = $attendance->checked_in_at->copy()->timezone(config('rewards.timezone'))->toDateString();
            $membership = $this->membershipOnDate((int) $session->member_id, (int) $attendance->gym_id, $date);
            if (! $membership) {
                return;
            }
            $suffix = $revision ? ":{$revision}" : '';
            $key = "workout:gym:{$attendance->gym_id}:member:{$session->member_id}:{$date}{$suffix}";
            if (! $this->hasActiveAward((int) $session->member_id, 'workout', $date, (int) $attendance->gym_id)) {
                $this->record($key, (int) $session->member_id, 'workout', 'workout_session', (int) $session->id, 0, 15, $date, $session->completed_at, 'In-gym workout · +15', (int) $attendance->gym_id, (int) $branch->id, (int) $membership->id, null, ['attendance_log_id' => $attendance->id]);
            }
            if (! $this->hasActiveAward((int) $session->member_id, 'workout_global', $date)) {
                $this->record("workout:global:{$session->member_id}:{$date}{$suffix}", (int) $session->member_id, 'workout_global', 'workout_session', (int) $session->id, 15, 0, $date, $session->completed_at, 'In-gym workout · +15');
            }
            app(RewardGoalService::class)->evaluateForMember(
                $member,
                (int) $attendance->gym_id,
                ['in_gym_workouts'],
                $session->completed_at,
            );
        });
    }

    public function awardSteps(MemberDailyStep $step): void
    {
        if (! $this->enabled()) {
            return;
        }
        DB::transaction(function () use ($step): void {
            $member = $this->lockMember((int) $step->user_id);
            $date = $step->step_date->toDateString();
            $eligible = $step->source !== 'manual'
                && $date >= $this->launchAt()->toDateString()
                && $date >= $member->created_at->timezone(config('rewards.timezone'))->toDateString();
            foreach ([3000 => 3, 6000 => 4, 9000 => 3, 12000 => 5, 15000 => 5] as $threshold => $points) {
                $key = "steps:{$step->user_id}:{$date}:{$threshold}";
                if (! $eligible || $step->steps < $threshold) {
                    $active = MemberRewardEvent::query()
                        ->where(fn ($query) => $query->where('event_key', $key)->orWhere('event_key', 'like', $key.':reissue:%'))
                        ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                        ->latest('id')->first();
                    if ($active) {
                        $this->reverseEvent($active, 'Step total changed');
                    }

                    continue;
                }
                $this->record($key, (int) $step->user_id, 'steps', 'member_daily_step', (int) $step->id, $points, 0, $date, $step->synced_at ?: now(), "{$threshold} daily steps · +{$points}");
            }
            if ($eligible) {
                app(RewardGoalService::class)->evaluateForMember(
                    $member,
                    $step->gym_id ? (int) $step->gym_id : null,
                    ['daily_steps', 'total_steps'],
                    $step->synced_at ?: now(),
                );
            }
        });
    }

    public function awardMembership(MemberMembership $membership): void
    {
        if (! $this->gymEnabled((int) $membership->gym_id) || $membership->status !== 'active' || $membership->start_date->isFuture()
            || $membership->created_at->lt($this->launchAt())) {
            return;
        }
        DB::transaction(function () use ($membership): void {
            $this->lockMember((int) $membership->member_id);
            $prior = MemberMembership::query()
                ->where('member_id', $membership->member_id)
                ->where('gym_id', $membership->gym_id)
                ->whereKeyNot($membership->id)
                ->exists();
            $points = $prior ? 10 : 25;
            $type = $prior ? 'membership_renewal' : 'membership_joined';
            $this->record("membership:{$membership->id}", (int) $membership->member_id, $type, 'member_membership', (int) $membership->id, $points, $points, $membership->start_date->toDateString(), now(), $prior ? 'Gym membership renewed · +10' : 'Joined a gym · +25', (int) $membership->gym_id, (int) $membership->branch_id, (int) $membership->id);
        });
    }

    public function reconcileStartedMemberships(): void
    {
        if (! $this->enabled()) {
            return;
        }

        MemberMembership::query()
            ->where('status', 'active')
            ->whereDate('start_date', '<=', now(config('rewards.timezone'))->toDateString())
            ->whereDate('expiry_date', '>=', now(config('rewards.timezone'))->toDateString())
            ->where('created_at', '>=', $this->launchAt())
            ->chunkById(200, function ($memberships): void {
                foreach ($memberships as $membership) {
                    $this->awardMembership($membership);
                }
            });
    }

    public function awardAchievement(User $actor, User $member, int $gymId, int $points, string $reason, string $achievementType, string $reference): MemberRewardEvent
    {
        if (! $this->gymEnabled($gymId)) {
            throw ValidationException::withMessages(['rewards' => ['Gym rewards are not enabled.']]);
        }
        if ($points < 1 || $points > 50 || $actor->id === $member->id) {
            throw ValidationException::withMessages(['points' => ['Award between 1 and 50 points to another member.']]);
        }
        abort_unless((int) Gym::query()->findOrFail($gymId)->owner_user_id === (int) $actor->id, 403, 'Only the gym owner can award points.');

        return DB::transaction(function () use ($actor, $member, $gymId, $points, $reason, $achievementType, $reference): MemberRewardEvent {
            $this->lockMember((int) $member->id);
            $key = "achievement:{$gymId}:{$reference}";
            $existing = MemberRewardEvent::query()->where('event_key', $key)->first();
            if ($existing) {
                if ((int) $existing->member_id !== (int) $member->id || $existing->gym_points !== $points) {
                    throw ValidationException::withMessages(['reference' => ['This award reference was already used for another award.']]);
                }

                return $existing;
            }
            $today = now(config('rewards.timezone'))->toDateString();
            $membership = $this->activeMembership((int) $member->id, $gymId, $today);
            if (! $membership) {
                throw ValidationException::withMessages(['member_id' => ['The member needs an active membership at this gym.']]);
            }
            $monthly = (int) MemberRewardEvent::query()->where('member_id', $member->id)->where('gym_id', $gymId)
                ->where('type', 'owner_achievement')
                ->whereDate('local_date', '>=', now(config('rewards.timezone'))->startOfMonth()->toDateString())
                ->whereDate('local_date', '<=', now(config('rewards.timezone'))->endOfMonth()->toDateString())
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->sum('gym_points');
            if ($monthly + $points > 100) {
                throw ValidationException::withMessages(['points' => ['The monthly achievement-award limit is 100 points per member.']]);
            }

            return $this->record($key, (int) $member->id, 'owner_achievement', 'owner_award', null, $points, $points, $today, now(), $reason, $gymId, (int) $membership->branch_id, (int) $membership->id, (int) $actor->id, ['achievement_type' => $achievementType]);
        });
    }

    private function activeMembership(int $memberId, int $gymId, string $date): ?MemberMembership
    {
        return MemberMembership::query()->where('member_id', $memberId)->where('gym_id', $gymId)
            ->where('status', 'active')->whereDate('start_date', '<=', $date)
            ->whereDate('expiry_date', '>=', $date)->latest('start_date')->first();
    }

    private function membershipOnDate(int $memberId, int $gymId, string $date): ?MemberMembership
    {
        return MemberMembership::query()->where('member_id', $memberId)->where('gym_id', $gymId)
            ->whereDate('start_date', '<=', $date)->whereDate('expiry_date', '>=', $date)
            ->orderByDesc('start_date')->orderByDesc('id')->get()
            ->first(function (MemberMembership $membership) use ($date): bool {
                $exit = MemberRewardExit::query()->whereKey($membership->id)->first();
                if ($membership->status === 'cancelled' && ! $exit) {
                    return false;
                }
                if ($exit && $exit->ended_on->toDateString() < $date) {
                    return false;
                }

                return ! $this->membershipPausedOn($membership, $date);
            });
    }

    private function hasActiveAward(int $memberId, string $type, string $date, ?int $gymId = null): bool
    {
        return MemberRewardEvent::query()->where('member_id', $memberId)->where('type', $type)
            ->whereDate('local_date', $date)
            ->when($gymId !== null, fn ($query) => $query->where('gym_id', $gymId))
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->exists();
    }

    private function membershipPausedOn(MemberMembership $membership, string $date): bool
    {
        return MemberRewardPause::query()->where('member_membership_id', $membership->id)
            ->whereDate('started_on', '<=', $date)
            ->where(fn ($query) => $query->whereNull('ended_on')->orWhereDate('ended_on', '>=', $date))
            ->exists();
    }

    private function isOpenDate(Branch $branch, string $date): bool
    {
        if (GymClosure::query()->where('gym_id', $branch->gym_id)
            ->where(function ($query) use ($branch): void {
                $query->whereNull('branch_id')->orWhere('branch_id', $branch->id);
            })->whereDate('closed_on', $date)->exists()) {
            return false;
        }
        $day = strtolower(Carbon::parse($date, config('rewards.timezone'))->englishDayOfWeek);
        $schedule = BranchRewardSchedule::query()->where('branch_id', $branch->id)
            ->whereDate('effective_on', '<=', $date)->latest('effective_on')->first();
        $weeklyOff = $schedule ? ($schedule->weekly_off ?: []) : ($branch->weekly_off ?: []);
        $timings = $schedule ? $schedule->timings : $branch->timings;
        if (in_array($day, array_map('strtolower', $weeklyOff), true)) {
            return false;
        }
        if (is_array($timings) && $timings !== []) {
            return (OperatingHours::normalize($timings, $weeklyOff)[$day] ?? []) !== [];
        }

        return true;
    }

    private function streakBefore(AttendanceLog $attendance, MemberMembership $membership, string $date, bool $global): int
    {
        $previous = MemberRewardEvent::query()->where('member_id', $attendance->member_id)
            ->when(! $global, fn ($query) => $query->where('gym_id', $attendance->gym_id))
            ->where('type', $global ? 'attendance_global' : 'attendance')
            ->whereDate('local_date', '<', $date)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->orderByDesc('local_date')->orderByDesc('id')->first();
        if (! $previous) {
            return 0;
        }

        if (! $global && (int) $previous->member_membership_id !== (int) $membership->id) {
            $priorMembership = MemberMembership::query()->find($previous->member_membership_id);
            if (! $priorMembership || MemberRewardExit::query()->whereKey($priorMembership->id)->exists()
                || $membership->start_date->gt($priorMembership->expiry_date->copy()->addDay())) {
                return 0;
            }
        }

        $cursor = Carbon::parse($previous->local_date, config('rewards.timezone'))->addDay();
        $end = Carbon::parse($date, config('rewards.timezone'));
        while ($cursor->lt($end)) {
            if ($this->eligibleOpenDay((int) $attendance->member_id, $cursor->toDateString(), $global ? null : (int) $attendance->gym_id)) {
                return 0;
            }
            $cursor->addDay();
        }

        return (int) ($previous->metadata['streak_days'] ?? 1);
    }

    private function streakBonus(int $days): int
    {
        return $days >= 10 ? 10 : ($days >= 5 ? 5 : ($days >= 3 ? 2 : 0));
    }

    private function eligibleOpenDay(int $memberId, string $date, ?int $gymId): bool
    {
        $memberships = MemberMembership::query()->where('member_id', $memberId)
            ->when($gymId !== null, fn ($query) => $query->where('gym_id', $gymId))
            ->whereDate('start_date', '<=', $date)->whereDate('expiry_date', '>=', $date)
            ->get();
        foreach ($memberships as $membership) {
            if (! $this->gymEnabled((int) $membership->gym_id)) {
                continue;
            }
            $exit = MemberRewardExit::query()->whereKey($membership->id)->first();
            if ($membership->status === 'cancelled' && ! $exit) {
                continue;
            }
            if ($exit && $exit->ended_on->toDateString() < $date) {
                continue;
            }
            if ($this->membershipPausedOn($membership, $date)) {
                continue;
            }
            $branch = Branch::query()->find($membership->branch_id);
            if ($branch && $this->isOpenDate($branch, $date)) {
                return true;
            }
        }

        return false;
    }

    private function awardWeeklyConsistency(AttendanceLog $attendance, MemberMembership $membership, Branch $branch, string $date, ?string $revision): void
    {
        $start = Carbon::parse($date, config('rewards.timezone'))->startOfWeek();
        $end = $start->copy()->endOfWeek();
        $periodStart = $this->enrollmentPeriodStart($membership);
        $eligibleDays = 0;
        for ($day = $start->copy(); $day->lte($end); $day->addDay()) {
            if ($day->toDateString() >= $periodStart
                && $this->eligibleOpenDay((int) $attendance->member_id, $day->toDateString(), (int) $attendance->gym_id)) {
                $eligibleDays++;
            }
        }
        if ($eligibleDays < 2) {
            return;
        }
        $target = min(3, $eligibleDays);
        $visits = MemberRewardEvent::query()->where('member_id', $attendance->member_id)
            ->where('gym_id', $attendance->gym_id)->where('type', 'attendance')
            ->whereDate('local_date', '>=', $start->toDateString())
            ->whereDate('local_date', '<=', $end->toDateString())
            ->whereDate('local_date', '>=', $periodStart)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->distinct()->count('local_date');
        if ($visits < $target) {
            return;
        }

        $week = $start->toDateString();
        $suffix = $revision ? ":{$revision}" : '';
        $gymKey = "weekly:gym:{$attendance->gym_id}:member:{$attendance->member_id}:{$week}:membership:{$membership->id}{$suffix}";
        $alreadyAwarded = MemberRewardEvent::query()->where('event_key', 'like', "weekly:gym:{$attendance->gym_id}:member:{$attendance->member_id}:{$week}:%")
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->exists();
        if (! $alreadyAwarded) {
            $this->record($gymKey, (int) $attendance->member_id, 'weekly_consistency', 'attendance', (int) $attendance->id, 0, 20, $date, $attendance->checked_in_at, 'Weekly consistency · +20', (int) $attendance->gym_id, (int) $branch->id, (int) $membership->id);
            // Award weekly_champion badge on the member's first weekly consistency event at this gym
            $this->awardWeeklyChampionBadge((int) $attendance->member_id, (int) $attendance->gym_id, (int) $membership->id, (int) $branch->id, $date, $attendance->checked_in_at, (int) $attendance->id);
        }
        $globalAwarded = MemberRewardEvent::query()->where('event_key', 'like', "weekly:global:{$attendance->member_id}:{$week}%")
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->exists();
        if (! $globalAwarded) {
            $globalKey = "weekly:global:{$attendance->member_id}:{$week}{$suffix}";
            $this->record($globalKey, (int) $attendance->member_id, 'weekly_consistency_global', 'attendance', (int) $attendance->id, 20, 0, $date, $attendance->checked_in_at, 'Weekly consistency · +20');
        }
    }

    /**
     * Award streak milestones when a gym or global attendance streak hits 3, 7, 14, or 30 days.
     * Gym streak milestones award gym_points only; global streak milestones award global_points only.
     * Each milestone fires once per enrollment period (gym) and once ever (global).
     */
    public function awardStreakMilestones(int $memberId, int $gymStreak, int $globalStreak, string $date, Carbon $earnedAt, int $gymId, int $branchId, int $membershipId, ?int $attendanceId = null): void
    {
        $milestones = [3 => 5, 7 => 10, 14 => 15, 30 => 25];
        foreach ($milestones as $days => $points) {
            if ($gymStreak === $days) {
                $key = "streak_milestone:gym:{$gymId}:member:{$memberId}:days:{$days}:membership:{$membershipId}";
                $this->record($key, $memberId, 'streak_milestone', 'attendance', $attendanceId, 0, $points, $date, $earnedAt, "Streak milestone {$days} days · +{$points}", $gymId, $branchId, $membershipId, null, ['milestone_days' => $days, 'scope' => 'gym']);
            }
            if ($globalStreak === $days) {
                $key = "streak_milestone:global:member:{$memberId}:days:{$days}";
                $this->record($key, $memberId, 'streak_milestone_global', 'attendance', $attendanceId, $points, 0, $date, $earnedAt, "Streak milestone {$days} days · +{$points}", null, null, null, null, ['milestone_days' => $days, 'scope' => 'global']);
            }
        }
    }

    /**
     * Award the first_visit badge on a member's first ever gym check-in at this gym.
     */
    public function awardFirstVisitBadge(int $memberId, int $gymId, int $membershipId, string $date, Carbon $earnedAt, ?int $attendanceId = null): void
    {
        $key = "badge:first_visit:gym:{$gymId}:member:{$memberId}";
        $this->record($key, $memberId, 'badge', 'attendance', $attendanceId, 0, 0, $date, $earnedAt, 'Badge unlocked: first_visit', $gymId, null, $membershipId, null, ['badge_slug' => 'first_visit', 'scope' => 'gym']);
    }

    /**
     * Award the three_day_streak badge when a member first hits a 3-day streak at this gym.
     */
    public function awardThreeDayStreakBadge(int $memberId, int $gymId, int $membershipId, int $branchId, string $date, Carbon $earnedAt, ?int $attendanceId = null): void
    {
        $key = "badge:three_day_streak:gym:{$gymId}:member:{$memberId}";
        $this->record($key, $memberId, 'badge', 'attendance', $attendanceId, 0, 0, $date, $earnedAt, 'Badge unlocked: three_day_streak', $gymId, $branchId, $membershipId, null, ['badge_slug' => 'three_day_streak', 'scope' => 'gym']);
    }

    /**
     * Award the weekly_champion badge on a member's first weekly consistency award at this gym.
     */
    public function awardWeeklyChampionBadge(int $memberId, int $gymId, int $membershipId, int $branchId, string $date, Carbon $earnedAt, ?int $attendanceId = null): void
    {
        $key = "badge:weekly_champion:gym:{$gymId}:member:{$memberId}";
        $this->record($key, $memberId, 'badge', 'attendance', $attendanceId, 0, 0, $date, $earnedAt, 'Badge unlocked: weekly_champion', $gymId, $branchId, $membershipId, null, ['badge_slug' => 'weekly_champion', 'scope' => 'gym']);
    }

    /**
     * Check whether the member has reached 100 global points and award the centurion badge if so.
     */
    public function tryAwardCenturionBadge(int $memberId, string $date, Carbon $earnedAt): void
    {
        $total = (int) MemberRewardEvent::query()
            ->where('member_id', $memberId)
            ->where('global_points', '>', 0)
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->sum('global_points');

        if ($total >= 100) {
            $key = "badge:centurion:member:{$memberId}";
            $sourceId = MemberRewardEvent::query()->where('member_id', $memberId)->where('global_points', '>', 0)
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->latest('id')->value('id');
            $this->record($key, $memberId, 'badge', 'member_reward_event', $sourceId, 0, 0, $date, $earnedAt, 'Badge unlocked: centurion', null, null, null, null, ['badge_slug' => 'centurion', 'scope' => 'global']);
        }
    }

    private function lockMember(int $memberId): User
    {
        return User::query()->whereKey($memberId)->lockForUpdate()->firstOrFail();
    }

    private function launchAt(): Carbon
    {
        return Carbon::parse(config('rewards.launch_at'), config('rewards.timezone'));
    }

    private function record(string $key, int $memberId, string $type, string $sourceType, ?int $sourceId, int $global, int $gym, string $date, Carbon $earnedAt, string $description, ?int $gymId = null, ?int $branchId = null, ?int $membershipId = null, ?int $actorId = null, ?array $metadata = null): MemberRewardEvent
    {
        $active = MemberRewardEvent::query()
            ->where(fn ($query) => $query->where('event_key', $key)->orWhere('event_key', 'like', $key.':reissue:%'))
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
            ->latest('id')->first();
        if ($active) {
            return $active;
        }
        $existing = MemberRewardEvent::query()->where('event_key', $key)->first();
        if ($existing && MemberRewardEvent::query()->where('reversal_of_event_id', $existing->id)->exists()) {
            $key .= ':reissue:'.MemberRewardEvent::query()->where('event_key', 'like', $key.':reissue:%')->count();
        }

        return MemberRewardEvent::query()->firstOrCreate(['event_key' => $key], [
            'member_id' => $memberId, 'type' => $type, 'source_type' => $sourceType,
            'source_id' => $sourceId, 'global_points' => $global, 'gym_points' => $gym,
            'gym_id' => $gymId, 'branch_id' => $branchId,
            'member_membership_id' => $membershipId, 'actor_user_id' => $actorId,
            'local_date' => $date, 'earned_at' => $earnedAt,
            'description' => $description, 'metadata' => $metadata,
        ]);
    }
}
