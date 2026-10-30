<?php

namespace Tests\Feature;

use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\Exercise;
use App\Models\Gym;
use App\Models\GymClosure;
use App\Models\MemberDailyStep;
use App\Models\MemberMembership;
use App\Models\MemberRewardEvent;
use App\Models\MembershipPlan;
use App\Models\User;
use App\Models\WorkoutSession;
use App\Models\WorkoutSessionExercise;
use App\Models\WorkoutSet;
use App\Services\Attendance\AttendanceCorrectionService;
use App\Services\Rewards\MemberRewardService;
use Carbon\Carbon;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Validation\ValidationException;
use Tests\TestCase;

class MemberRewardServiceTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config()->set('rewards.enabled', true);
        config()->set('rewards.gym_default_enabled', true);
        config()->set('rewards.launch_at', '2026-10-01 00:00:00');
        $this->travelTo('2026-10-29 12:00:00');
    }

    protected function tearDown(): void
    {
        $this->travelBack();
        parent::tearDown();
    }

    public function test_step_thresholds_are_incremental_and_idempotent(): void
    {
        $member = User::factory()->create(['created_at' => '2026-10-01 00:00:00']);
        $step = MemberDailyStep::query()->create([
            'user_id' => $member->id, 'step_date' => '2026-10-29',
            'steps' => 12000, 'goal_steps' => 15000, 'distance_meters' => 8000,
            'calories_estimated' => 400, 'source' => 'health_connect', 'synced_at' => now(),
        ]);
        $rewards = app(MemberRewardService::class);
        $rewards->awardSteps($step);
        $rewards->awardSteps($step);
        $this->assertSame(15, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('global_points'));

        $step->update(['steps' => 15000]);
        $rewards->awardSteps($step->refresh());
        $this->assertSame(20, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('global_points'));
        $this->assertSame(5, MemberRewardEvent::query()->where('member_id', $member->id)->count());
    }

    public function test_corrected_historical_step_total_reverses_and_reissues_only_earned_tiers(): void
    {
        $member = User::factory()->create(['created_at' => '2026-10-01 00:00:00']);
        $step = MemberDailyStep::query()->create([
            'user_id' => $member->id, 'step_date' => '2026-10-28',
            'steps' => 15000, 'goal_steps' => 15000, 'distance_meters' => 10000,
            'calories_estimated' => 500, 'source' => 'health_connect', 'synced_at' => now(),
        ]);
        $rewards = app(MemberRewardService::class);
        $rewards->awardSteps($step);
        $step->update(['steps' => 6000]);
        $rewards->awardSteps($step->refresh());
        $this->assertSame(7, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('global_points'));
        $step->update(['steps' => 12000]);
        $rewards->awardSteps($step->refresh());
        $rewards->awardSteps($step->refresh());
        $this->assertSame(15, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('global_points'));
    }

    public function test_reissued_milestone_and_badge_remain_idempotent_on_retry(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $membership = $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        $earnedAt = Carbon::parse('2026-10-29 10:00:00', config('rewards.timezone'));
        $rewards->awardStreakMilestones((int) $member->id, 3, 3, '2026-10-29', $earnedAt,
            (int) $gym->id, (int) $branch->id, (int) $membership->id);
        $rewards->awardFirstVisitBadge((int) $member->id, (int) $gym->id, (int) $membership->id, '2026-10-29', $earnedAt);
        foreach (MemberRewardEvent::query()->whereIn('type', ['streak_milestone', 'streak_milestone_global', 'badge'])->get() as $event) {
            $rewards->reverseEvent($event, 'Corrected attendance');
        }
        for ($attempt = 0; $attempt < 2; $attempt++) {
            $rewards->awardStreakMilestones((int) $member->id, 3, 3, '2026-10-29', $earnedAt,
                (int) $gym->id, (int) $branch->id, (int) $membership->id);
            $rewards->awardFirstVisitBadge((int) $member->id, (int) $gym->id, (int) $membership->id, '2026-10-29', $earnedAt);
        }
        $active = MemberRewardEvent::query()->whereIn('type', ['streak_milestone', 'streak_milestone_global', 'badge'])
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'));
        $this->assertSame(3, $active->count());
        $this->assertSame(5, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('global_points'));
        $this->assertSame(5, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('gym_points'));
    }

    public function test_manual_and_pre_account_steps_do_not_earn_points(): void
    {
        $member = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);
        $rewards = app(MemberRewardService::class);
        foreach ([['2026-10-19', 'health_connect'], ['2026-10-29', 'manual']] as [$date, $source]) {
            $step = MemberDailyStep::query()->create([
                'user_id' => $member->id, 'step_date' => $date,
                'steps' => 15000, 'goal_steps' => 15000, 'distance_meters' => 10000,
                'calories_estimated' => 500, 'source' => $source, 'synced_at' => now(),
            ]);
            $rewards->awardSteps($step);
        }
        $this->assertSame(0, MemberRewardEvent::query()->where('member_id', $member->id)->count());
    }

    public function test_membership_join_and_renewal_credit_once_each(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $rewards = app(MemberRewardService::class);
        $first = $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-10-29');
        $rewards->awardMembership($first);
        $rewards->awardMembership($first);
        $second = $this->membership($member, $gym, $branch, $plan, '2026-10-29', '2026-11-29');
        $rewards->awardMembership($second);

        $this->assertSame(35, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('global_points'));
        $this->assertSame(35, (int) MemberRewardEvent::query()->where('gym_id', $gym->id)->sum('gym_points'));
        $this->assertSame(2, MemberRewardEvent::query()->where('member_id', $member->id)->count());
    }

    public function test_weekly_closed_day_and_dated_closure_preserve_visit_streak(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $branch->update(['weekly_off' => ['sunday']]);
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);

        foreach (['2026-10-24 10:00:00', '2026-10-26 10:00:00'] as $when) {
            $rewards->awardAttendance($this->attendance($member, $gym, $branch, $when));
        }
        GymClosure::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id,
            'closed_on' => '2026-10-27', 'reason' => 'Holiday', 'created_by_user_id' => $gym->owner_user_id,
        ]);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-28 10:00:00'));

        $last = MemberRewardEvent::query()->where('type', 'attendance')->latest('local_date')->firstOrFail();
        $this->assertSame(3, $last->metadata['streak_days']);
        $this->assertSame(12, $last->gym_points);
        $this->assertSame(3, MemberRewardEvent::query()->where('type', 'attendance_global')->latest('local_date')->firstOrFail()->metadata['streak_days']);
    }

    public function test_weekly_schedule_change_preserves_earlier_open_days(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-26 10:00:00'));
        $prior = $branch->weekly_off ?: [];
        $branch->update(['weekly_off' => ['monday']]);
        $rewards->recordBranchScheduleChange($branch->fresh(), $prior);

        $this->assertSame(10, (int) MemberRewardEvent::query()->whereIn('type', ['attendance', 'attendance_reversal'])->sum('gym_points'));
        $this->travelTo('2026-11-02 12:00:00');
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-11-02 10:00:00'));
        $this->assertSame(10, (int) MemberRewardEvent::query()->whereIn('type', ['attendance', 'attendance_reversal'])->sum('gym_points'));
    }

    public function test_three_visits_award_one_weekly_bonus_in_each_scope(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        foreach (['2026-10-26', '2026-10-27', '2026-10-28'] as $date) {
            $log = $this->attendance($member, $gym, $branch, "$date 10:00:00");
            $rewards->awardAttendance($log);
            $rewards->awardAttendance($log);
        }

        $this->assertSame(20, (int) MemberRewardEvent::query()->where('type', 'weekly_consistency')->sum('gym_points'));
        $this->assertSame(20, (int) MemberRewardEvent::query()->where('type', 'weekly_consistency_global')->sum('global_points'));
        $this->assertSame(3, MemberRewardEvent::query()->where('type', 'attendance')->count());
    }

    public function test_two_open_day_week_awards_consistency_on_second_visit(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $branch->update(['weekly_off' => ['wednesday', 'thursday', 'friday', 'saturday', 'sunday']]);
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-26 10:00:00'));
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-27 10:00:00'));

        $this->assertSame(20, (int) MemberRewardEvent::query()->where('type', 'weekly_consistency')->sum('gym_points'));
    }

    public function test_frozen_days_pause_streak_and_contiguous_renewal_preserves_it(): void
    {
        $this->travelTo('2026-10-26 12:00:00');
        [$member, $gym, $branch, $plan] = $this->context();
        $first = $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-10-29');
        $rewards = app(MemberRewardService::class);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-26 10:00:00'));
        $this->travelTo('2026-10-27 12:00:00');
        $rewards->pauseMembership($first);
        $this->travelTo('2026-10-29 09:00:00');
        $rewards->resumeMembership($first);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-29 10:00:00'));
        $second = $this->membership($member, $gym, $branch, $plan, '2026-10-30', '2026-11-30');
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-30 10:00:00'));

        $last = MemberRewardEvent::query()->where('type', 'attendance')->latest('local_date')->firstOrFail();
        $this->assertSame(3, $last->metadata['streak_days']);
        $this->assertSame($second->id, $last->member_membership_id);
    }

    public function test_leaving_resets_gym_streak_but_global_streak_pauses(): void
    {
        $this->travelTo('2026-10-14 12:00:00');
        [$member, $gym, $branch, $plan] = $this->context();
        $first = $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-14 10:00:00'));
        $this->travelTo('2026-10-15 12:00:00');
        $first->update(['status' => 'cancelled']);
        $rewards->endMembership($first);
        $this->travelTo('2026-10-29 12:00:00');
        $this->membership($member, $gym, $branch, $plan, '2026-10-29', '2026-11-30');
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-29 10:00:00'));

        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'attendance')->latest('local_date')->firstOrFail()->metadata['streak_days']);
        $this->assertSame(2, MemberRewardEvent::query()->where('type', 'attendance_global')->latest('local_date')->firstOrFail()->metadata['streak_days']);
    }

    public function test_approved_correction_offsets_and_rebuilds_weekly_and_streak_awards(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-26 10:00:00'));
        $moved = $this->attendance($member, $gym, $branch, '2026-10-27 10:00:00');
        $rewards->awardAttendance($moved);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-28 10:00:00'));
        $this->assertSame(20, (int) MemberRewardEvent::query()->where('type', 'weekly_consistency')->sum('gym_points'));

        $corrections = app(AttendanceCorrectionService::class);
        $request = $corrections->request($gym, $branch, $member, User::query()->findOrFail($gym->owner_user_id), '2026-10-24 10:00:00', 'Wrong check-in day', $moved);
        $corrections->approve($request, User::query()->findOrFail($gym->owner_user_id));

        $this->assertSame(0, (int) MemberRewardEvent::query()->whereIn('type', ['weekly_consistency', 'weekly_consistency_reversal'])->sum('gym_points'));
        $last = MemberRewardEvent::query()->where('type', 'attendance')->whereDate('local_date', '2026-10-28')->latest('id')->firstOrFail();
        $this->assertSame(1, $last->metadata['streak_days']);
        $this->assertGreaterThan(0, MemberRewardEvent::query()->whereNotNull('reversal_of_event_id')->count());
    }

    public function test_correction_within_same_week_reissues_one_consistency_award(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        foreach (['2026-10-26', '2026-10-27', '2026-10-28'] as $date) {
            $log = $this->attendance($member, $gym, $branch, "$date 10:00:00");
            $rewards->awardAttendance($log);
            if ($date === '2026-10-27') {
                $moved = $log;
            }
        }

        $corrections = app(AttendanceCorrectionService::class);
        $owner = User::query()->findOrFail($gym->owner_user_id);
        $request = $corrections->request($gym, $branch, $member, $owner, '2026-10-27 11:00:00', 'Corrected time', $moved);
        $corrections->approve($request, $owner);

        $this->assertSame(20, (int) MemberRewardEvent::query()->whereIn('type', ['weekly_consistency', 'weekly_consistency_reversal'])->sum('gym_points'));
        $this->assertSame(20, (int) MemberRewardEvent::query()->whereIn('type', ['weekly_consistency_global', 'weekly_consistency_global_reversal'])->sum('global_points'));
        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'weekly_consistency')
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))->count());
    }

    public function test_workout_accepts_later_check_in_at_two_hour_boundary_and_rejects_after_it(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);

        $eligible = $this->workout($member, $gym, $branch, '2026-10-29 10:00:00');
        $rewards->awardWorkout($eligible);
        $this->assertSame(0, MemberRewardEvent::query()->where('type', 'workout')->count());
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-29 12:00:00'));
        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'workout')->count());

        $outside = $this->workout($member, $gym, $branch, '2026-10-30 10:00:00');
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-30 12:00:01'));
        $rewards->awardWorkout($outside);
        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'workout')->count());

        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-28 09:00:00'));
        $rewards->awardWorkout($this->workout($member, $gym, $branch, '2026-10-28 10:00:00'));
        $this->assertSame(2, MemberRewardEvent::query()->where('type', 'workout')->count());
    }

    public function test_two_gyms_on_one_day_credit_each_gym_but_global_once(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $other = Gym::query()->create([
            'owner_user_id' => $gym->owner_user_id, 'name' => 'Second Gym',
            'slug' => 'second-gym', 'status' => 'active', 'is_active' => true,
        ]);
        $otherBranch = Branch::query()->create([
            'gym_id' => $other->id, 'name' => 'Second Branch', 'slug' => 'second-branch',
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $otherPlan = MembershipPlan::query()->create([
            'gym_id' => $other->id, 'branch_id' => $otherBranch->id,
            'name' => 'Monthly', 'duration_days' => 30, 'plan_price' => 1000,
        ]);
        $this->membership($member, $other, $otherBranch, $otherPlan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-29 09:00:00'));
        $rewards->awardAttendance($this->attendance($member, $other, $otherBranch, '2026-10-29 17:00:00'));

        $this->assertSame(2, MemberRewardEvent::query()->where('type', 'attendance')->count());
        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'attendance_global')->count());
        $this->assertSame(10, (int) MemberRewardEvent::query()->sum('global_points'));
    }

    public function test_workout_requires_logged_work_and_attendance_at_the_same_branch(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $otherBranch = Branch::query()->create([
            'gym_id' => $gym->id, 'name' => 'Annex', 'slug' => 'reward-annex',
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $rewards = app(MemberRewardService::class);
        $session = $this->workout($member, $gym, $branch, '2026-10-29 10:00:00');
        $rewards->awardAttendance($this->attendance($member, $gym, $otherBranch, '2026-10-29 10:30:00'));
        $rewards->awardWorkout($session);
        $this->assertSame(0, MemberRewardEvent::query()->where('type', 'workout')->count());

        $rightBranchLog = $this->attendance($member, $gym, $branch, '2026-10-29 11:00:00');
        $session->exercises()->firstOrFail()->sets()->delete();
        $rewards->awardAttendance($rightBranchLog);
        $this->assertSame(0, MemberRewardEvent::query()->where('type', 'workout')->count());

        $exercise = $session->exercises()->firstOrFail();
        WorkoutSet::query()->create([
            'workout_session_exercise_id' => $exercise->id, 'set_number' => 1,
            'reps' => 5, 'weight' => 20, 'is_completed' => true,
        ]);
        $rewards->awardWorkout($session);
        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'workout')->count());
    }

    public function test_owner_awards_are_idempotent_and_capped_per_member(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $owner = User::query()->findOrFail($gym->owner_user_id);
        $rewards = app(MemberRewardService::class);

        $first = $rewards->awardAchievement($owner, $member, $gym->id, 50, 'Completed gym challenge', 'challenge', 'award-1');
        $duplicate = $rewards->awardAchievement($owner, $member, $gym->id, 50, 'Completed gym challenge', 'challenge', 'award-1');
        $this->assertSame($first->id, $duplicate->id);
        $rewards->awardAchievement($owner, $member, $gym->id, 50, 'Helped new members', 'community', 'award-2');

        try {
            $rewards->awardAchievement($owner, $member, $gym->id, 1, 'Extra reward', 'other', 'award-3');
            $this->fail('Expected the monthly limit to reject another award.');
        } catch (ValidationException $exception) {
            $this->assertArrayHasKey('points', $exception->errors());
        }
        $this->assertSame(100, (int) MemberRewardEvent::query()->where('type', 'owner_achievement')->sum('gym_points'));
    }

    public function test_future_membership_is_awarded_when_its_start_day_arrives(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $future = $this->membership($member, $gym, $branch, $plan, '2026-10-30', '2026-11-30');
        $rewards = app(MemberRewardService::class);
        $rewards->awardMembership($future);
        $this->assertSame(0, MemberRewardEvent::query()->count());

        $this->travelTo('2026-10-30 12:00:00');
        $rewards->reconcileStartedMemberships();
        $this->assertSame(25, (int) MemberRewardEvent::query()->sum('gym_points'));
    }

    public function test_launch_cutoff_uses_ist_midnight(): void
    {
        config()->set('rewards.launch_at', '2026-10-30 00:00:00');
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $rewards = app(MemberRewardService::class);

        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-29 23:59:59'));
        $this->assertSame(0, MemberRewardEvent::query()->where('type', 'attendance')->count());
        $this->travelTo('2026-10-30 00:00:00');
        $rewards->awardAttendance($this->attendance($member, $gym, $branch, '2026-10-30 00:00:00'));
        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'attendance')->count());
        $this->assertSame('2026-10-30', MemberRewardEvent::query()->where('type', 'attendance')->firstOrFail()->local_date->toDateString());
    }

    private function context(): array
    {
        $owner = User::factory()->create();
        $member = User::factory()->create(['created_at' => '2026-10-01 00:00:00']);
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id, 'name' => 'Reward Gym', 'slug' => 'reward-gym-'.str()->random(8),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $branch = Branch::query()->create([
            'gym_id' => $gym->id, 'name' => 'Main', 'slug' => 'reward-branch-'.str()->random(8),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id, 'name' => 'Monthly',
            'duration_days' => 30, 'plan_price' => 1000, 'created_by_user_id' => $owner->id,
        ]);

        return [$member, $gym, $branch, $plan];
    }

    private function membership(User $member, Gym $gym, Branch $branch, MembershipPlan $plan, string $start, string $end): MemberMembership
    {
        return MemberMembership::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id, 'member_id' => $member->id,
            'membership_plan_id' => $plan->id, 'start_date' => $start, 'expiry_date' => $end,
            'status' => 'active', 'default_plan_price' => 1000,
        ]);
    }

    private function attendance(User $member, Gym $gym, Branch $branch, string $when): AttendanceLog
    {
        return AttendanceLog::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id, 'member_id' => $member->id,
            'check_in_method' => 'manual', 'checked_in_at' => $when,
        ]);
    }

    private function workout(User $member, Gym $gym, Branch $branch, string $start): WorkoutSession
    {
        $exercise = Exercise::query()->create([
            'name' => 'Squat', 'muscle_group' => 'Legs', 'is_global' => true,
            'status' => 'active', 'is_active' => true,
        ]);
        $session = WorkoutSession::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id,
            'member_id' => $member->id, 'started_by_user_id' => $member->id,
            'session_date' => substr($start, 0, 10), 'status' => 'completed',
            'started_at' => $start, 'completed_at' => Carbon::parse($start)->addMinutes(30),
        ]);
        $sessionExercise = WorkoutSessionExercise::query()->create([
            'workout_session_id' => $session->id, 'exercise_id' => $exercise->id,
            'sort_order' => 1, 'performed_status' => 'completed',
        ]);
        WorkoutSet::query()->create([
            'workout_session_exercise_id' => $sessionExercise->id,
            'set_number' => 1, 'reps' => 8, 'weight' => 20, 'is_completed' => true,
        ]);

        return $session;
    }
}
