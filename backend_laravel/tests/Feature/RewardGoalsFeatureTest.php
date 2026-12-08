<?php

namespace Tests\Feature;

use App\Enums\RoleName;
use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\Exercise;
use App\Models\Gym;
use App\Models\GymPlatformSubscription;
use App\Models\MemberDailyStep;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MemberRewardEvent;
use App\Models\MembershipPlan;
use App\Models\RewardGoal;
use App\Models\User;
use App\Models\WorkoutSession;
use App\Services\Rewards\MemberRewardService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class RewardGoalsFeatureTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->withoutVite();
        $this->seed(PermissionSeeder::class);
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

    public function test_platform_admin_can_crud_global_goals_and_gym_owner_is_blocked(): void
    {
        $admin = $this->user(RoleName::PlatformAdmin->value);
        $owner = $this->user(RoleName::GymOwner->value);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/platform-admin/rewards/goals')
            ->assertForbidden();

        $create = $this->actingAs($admin, 'sanctum')
            ->postJson('/api/platform-admin/rewards/goals', [
                'title' => 'Weekly 20k Step Sprint',
                'description' => 'Hit 20,000 synced steps this week',
                'metric_type' => 'total_steps',
                'cadence' => 'weekly',
                'target_value' => 20000,
                'points' => 30,
            ])
            ->assertStatus(201)
            ->assertJsonPath('data.goal.scope', 'global')
            ->assertJsonPath('data.goal.global_points', 30)
            ->assertJsonPath('data.goal.gym_points', 0);

        $goalId = (int) $create->json('data.goal.id');

        $this->actingAs($admin, 'sanctum')
            ->putJson("/api/platform-admin/rewards/goals/{$goalId}", [
                'title' => 'Weekly 25k Step Sprint',
                'metric_type' => 'total_steps',
                'cadence' => 'weekly',
                'target_value' => 25000,
                'points' => 40,
            ])
            ->assertOk()
            ->assertJsonPath('data.goal.target_value', 25000)
            ->assertJsonPath('data.goal.global_points', 40);

        $this->actingAs($admin, 'sanctum')
            ->postJson("/api/platform-admin/rewards/goals/{$goalId}/toggle")
            ->assertOk()
            ->assertJsonPath('data.goal.is_active', false);

        $this->actingAs($admin, 'sanctum')
            ->deleteJson("/api/platform-admin/rewards/goals/{$goalId}")
            ->assertOk()
            ->assertJsonPath('data.outcome', 'deleted');

        $this->assertDatabaseMissing('reward_goals', ['id' => $goalId]);
    }

    public function test_gym_owner_can_manage_only_own_gym_goals(): void
    {
        [$owner, $gym] = $this->gym();
        [$otherOwner, $otherGym] = $this->gym();

        $headers = ['X-Gym-Id' => (string) $gym->id];
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/rewards/goals', [
                'title' => '2 Visit Weekly Push',
                'metric_type' => 'gym_visits',
                'cadence' => 'weekly',
                'target_value' => 2,
                'points' => 25,
            ], $headers)
            ->assertStatus(201)
            ->assertJsonPath('data.goal.scope', 'gym')
            ->assertJsonPath('data.goal.gym_points', 25)
            ->assertJsonPath('data.goal.global_points', 0);

        $goalId = (int) $create->json('data.goal.id');

        $this->actingAs($otherOwner, 'sanctum')
            ->putJson("/api/gym/rewards/goals/{$goalId}", [
                'title' => 'Hijack',
                'metric_type' => 'gym_visits',
                'cadence' => 'weekly',
                'target_value' => 1,
                'points' => 10,
            ], ['X-Gym-Id' => (string) $otherGym->id])
            ->assertNotFound();

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/rewards/goals', $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data.goals')
            ->assertJsonPath('data.goals.0.title', '2 Visit Weekly Push');
    }

    public function test_goals_auto_evaluate_idempotently_on_visits_workouts_and_steps_and_disable_when_completed(): void
    {
        $admin = $this->user(RoleName::PlatformAdmin->value);
        [$owner, $gym, $branch, $plan] = $this->gym();
        $member = $this->memberWithGym($gym, $branch, $plan);

        // Global step goal (daily 5k steps -> +15 global pts)
        $stepGoal = RewardGoal::query()->create([
            'scope' => RewardGoal::SCOPE_GLOBAL,
            'title' => 'Daily 5k Steps',
            'metric_type' => 'daily_steps',
            'cadence' => 'daily',
            'target_value' => 5000,
            'global_points' => 15,
            'gym_points' => 0,
            'created_by_user_id' => $admin->id,
        ]);

        // Gym visit goal (2 visits this week -> +35 gym pts)
        $visitGoal = RewardGoal::query()->create([
            'scope' => RewardGoal::SCOPE_GYM,
            'gym_id' => $gym->id,
            'title' => 'Two Visits This Week',
            'metric_type' => 'gym_visits',
            'cadence' => 'weekly',
            'target_value' => 2,
            'global_points' => 0,
            'gym_points' => 35,
            'created_by_user_id' => $owner->id,
        ]);

        // Gym workout goal (1 in-gym workout this week -> +20 gym pts)
        RewardGoal::query()->create([
            'scope' => RewardGoal::SCOPE_GYM,
            'gym_id' => $gym->id,
            'title' => 'First Workout This Week',
            'metric_type' => 'in_gym_workouts',
            'cadence' => 'weekly',
            'target_value' => 1,
            'global_points' => 0,
            'gym_points' => 20,
            'created_by_user_id' => $owner->id,
        ]);

        $rewardService = app(MemberRewardService::class);

        // 1) Steps sync twice on same day awards +15 once
        $step = MemberDailyStep::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'step_date' => '2026-10-29',
            'steps' => 5500,
            'source' => 'health_connect',
            'synced_at' => now(),
        ]);
        $rewardService->awardSteps($step);
        $rewardService->awardSteps($step);

        // 2) Two check-ins on separate days awards visitGoal once (+35 gym pts)
        $this->recordAttendance($member, $gym, $branch, '2026-10-27 08:00:00');
        $attendanceToday = $this->recordAttendance($member, $gym, $branch, '2026-10-29 08:00:00');
        // Repeat evaluation does not duplicate
        $rewardService->awardAttendance($attendanceToday);

        // 3) Completed workout during check-in window awards workout goal (+20 gym pts)
        $this->recordWorkout($member, $gym, $branch, '2026-10-29 08:15:00', '2026-10-29 08:50:00');

        $this->assertSame(1, MemberRewardEvent::query()->where('member_id', $member->id)->where('source_type', 'reward_goal')->where('source_id', $stepGoal->id)->count(), 'Steps should award the goal once.');
        $this->assertSame(1, MemberRewardEvent::query()->where('member_id', $member->id)->where('source_type', 'reward_goal')->where('source_id', $visitGoal->id)->count(), 'Visits should award the goal once.');

        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/rewards')
            ->assertOk()
            ->assertJsonCount(3, 'data.goals')
            ->assertJsonPath('data.goals.0.completed', true);

        // Deleting a goal with completions archives it (is_active=false) rather than deleting row
        $this->actingAs($owner, 'sanctum')
            ->deleteJson("/api/gym/rewards/goals/{$visitGoal->id}", [], ['X-Gym-Id' => (string) $gym->id])
            ->assertOk()
            ->assertJsonPath('data.outcome', 'disabled');
        $this->assertFalse($visitGoal->fresh()->is_active);
    }

    public function test_web_panels_can_create_toggle_and_remove_goals(): void
    {
        $admin = $this->user(RoleName::PlatformAdmin->value);
        [$owner, $gym] = $this->gym();

        $this->actingAs($admin)->post(route('web.admin.rewards.goals.store'), [
            'title' => 'Platform Monthly 100k',
            'metric_type' => 'total_steps',
            'cadence' => 'monthly',
            'target_value' => 100000,
            'points' => 50,
        ])->assertRedirect()->assertSessionHasNoErrors();

        $globalGoal = RewardGoal::query()->global()->firstOrFail();

        $this->actingAs($owner)->post(route('web.gym.rewards.goals.store', ['gym' => $gym->id]), [
            'title' => 'Club 10 Visits',
            'metric_type' => 'gym_visits',
            'cadence' => 'monthly',
            'target_value' => 10,
            'points' => 45,
        ])->assertRedirect()->assertSessionHasNoErrors();

        $gymGoal = RewardGoal::query()->forGym($gym->id)->firstOrFail();

        $this->actingAs($admin)->get(route('web.admin.rewards.index'))
            ->assertOk()
            ->assertSee('Platform Monthly 100k');

        $this->actingAs($owner)->get(route('web.gym.rewards.index', ['gym' => $gym->id]))
            ->assertOk()
            ->assertSee('Club 10 Visits')
            ->assertSee('Platform Monthly 100k');

        $this->actingAs($admin)->post(route('web.admin.rewards.goals.toggle', $globalGoal->id))
            ->assertRedirect();
        $this->assertFalse($globalGoal->fresh()->is_active);

        $this->actingAs($owner)->delete(route('web.gym.rewards.goals.destroy', ['goal' => $gymGoal->id, 'gym' => $gym->id]))
            ->assertRedirect();
        $this->assertDatabaseMissing('reward_goals', ['id' => $gymGoal->id]);
    }

    private function user(string $role): User
    {
        $user = User::factory()->create(['active_role' => $role]);
        $user->forceFill(['created_at' => '2026-10-01 00:00:00'])->save();
        $user->assignRole($role);

        return $user;
    }

    private function gym(): array
    {
        $owner = $this->user(RoleName::GymOwner->value);
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id,
            'name' => 'Goals Club '.str()->random(4),
            'slug' => 'goals-club-'.str()->random(6),
            'status' => 'active',
            'is_active' => true,
            'operational_access_enabled' => true,
        ]);
        GymPlatformSubscription::query()->create([
            'gym_id' => $gym->id,
            'status' => 'active',
            'starts_at' => '2026-01-01',
            'renews_at' => '2026-12-31',
            'billing_amount' => 1999,
        ]);
        $branch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Main Branch',
            'slug' => 'main-'.str()->random(6),
            'timezone' => 'Asia/Kolkata',
            'status' => 'active',
            'is_active' => true,
        ]);
        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Monthly',
            'duration_days' => 30,
            'plan_price' => 1500,
        ]);

        return [$owner, $gym, $branch, $plan];
    }

    private function memberWithGym(Gym $gym, Branch $branch, MembershipPlan $plan): User
    {
        $member = $this->user(RoleName::Member->value);
        $member->gyms()->attach($gym->id);
        $member->branches()->attach($branch->id);
        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'fitness_goal' => 'Strength',
            'membership_status' => 'active',
            'is_active' => true,
        ]);
        MemberMembership::query()->create([
            'member_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_plan_id' => $plan->id,
            'start_date' => '2026-10-01',
            'expiry_date' => '2026-11-30',
            'status' => 'active',
            'default_plan_price' => 1500,
        ]);

        return $member;
    }

    private function recordAttendance(User $member, Gym $gym, Branch $branch, string $when): AttendanceLog
    {
        $log = AttendanceLog::query()->create([
            'member_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'checked_in_at' => $when,
            'check_in_method' => 'manual',
        ]);
        app(MemberRewardService::class)->awardAttendance($log);

        return $log;
    }

    private function recordWorkout(User $member, Gym $gym, Branch $branch, string $start, string $end): void
    {
        $exercise = Exercise::query()->firstOrCreate([
            'name' => 'Barbell Squat',
            'muscle_group' => 'Legs',
        ], [
            'is_global' => true,
        ]);
        $session = WorkoutSession::query()->create([
            'member_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'started_by_user_id' => $member->id,
            'title' => 'Leg Day',
            'session_date' => substr($start, 0, 10),
            'status' => 'completed',
            'started_at' => $start,
            'completed_at' => $end,
        ]);
        $sessionExercise = $session->exercises()->create([
            'exercise_id' => $exercise->id,
            'sort_order' => 1,
            'performed_status' => 'completed',
        ]);
        $sessionExercise->sets()->create([
            'set_number' => 1,
            'reps' => 8,
            'weight_kg' => 80,
            'is_completed' => true,
        ]);
        app(MemberRewardService::class)->awardWorkout($session->fresh());
    }
}
