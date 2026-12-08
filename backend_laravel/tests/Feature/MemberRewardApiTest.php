<?php

namespace Tests\Feature;

use App\Enums\RoleName;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\GymPlatformSubscription;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MemberRewardEvent;
use App\Models\MemberRewardExit;
use App\Models\MemberRewardProfile;
use App\Models\MembershipPlan;
use App\Models\User;
use App\Services\Rewards\MemberRewardService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class MemberRewardApiTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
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

    public function test_private_rank_includes_hidden_members_while_public_board_requires_opt_in(): void
    {
        $viewer = $this->member('Viewer');
        $leader = $this->member('Leader');
        $this->event($viewer, 'viewer-visit', 10, 'attendance_global');
        $this->event($leader, 'leader-visit', 20, 'attendance_global');
        MemberRewardProfile::query()->create([
            'member_id' => $leader->id, 'leaderboard_visible' => true, 'display_name' => 'Strong One',
        ]);

        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()
            ->assertJsonPath('data.global.points', 10)
            ->assertJsonPath('data.global.private_rank', 2)
            ->assertJsonPath('data.global.top_ten.0.display_name', 'Strong One')
            ->assertJsonCount(1, 'data.global.top_ten')
            ->assertJsonPath('data.gym', null);

        $this->actingAs($viewer, 'sanctum')->putJson('/api/member/rewards/profile', [
            'leaderboard_visible' => true, 'display_name' => 'Viewer Alias',
        ])->assertOk();
        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()->assertJsonCount(2, 'data.global.top_ten')
            ->assertJsonPath('data.global.top_ten.1.display_name', 'Viewer Alias');
    }

    public function test_disabled_rewards_do_not_expose_a_board(): void
    {
        config()->set('rewards.enabled', false);
        $member = $this->member('Viewer');
        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()->assertJsonPath('data.enabled', false);
    }

    public function test_future_launch_time_keeps_rewards_and_referrals_hidden(): void
    {
        config()->set('rewards.launch_at', '2026-10-30 00:00:00');
        $member = $this->member('Early member');
        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()->assertJsonPath('data.enabled', false);
        $this->actingAs($member, 'sanctum')->getJson('/api/member/referral')
            ->assertOk()->assertJsonPath('data.enabled', false);
    }

    public function test_new_independent_member_sees_zero_points_and_next_step_goal(): void
    {
        $member = $this->member('New member');
        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()
            ->assertJsonPath('data.global.points', 0)
            ->assertJsonPath('data.global.private_rank', 1)
            ->assertJsonPath('data.global_streak.current_days', 0)
            ->assertJsonPath('data.today_steps.next_target', 3000)
            ->assertJsonPath('data.gym', null);
    }

    public function test_reversed_award_disappears_from_points_and_public_board(): void
    {
        $viewer = $this->member('Viewer');
        $leader = $this->member('Leader');
        $this->event($leader, 'reversible-award', 50, 'membership_joined');
        MemberRewardProfile::query()->create(['member_id' => $leader->id, 'leaderboard_visible' => true]);
        $award = MemberRewardEvent::query()->where('event_key', 'reversible-award')->firstOrFail();
        app(MemberRewardService::class)->reverseEvent($award, 'Invalid enrollment');

        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()->assertJsonPath('data.global.points', 0)
            ->assertJsonCount(0, 'data.global.top_ten');
        $this->assertSame(0, (int) MemberRewardEvent::query()->where('member_id', $leader->id)->sum('global_points'));
    }

    public function test_gym_rank_uses_current_enrollment_and_rolling_thirty_day_points(): void
    {
        $viewer = $this->member('Viewer');
        $leader = $this->member('Leader');
        [$gym, $branch, $plan] = $this->gym();
        $this->attachGym($viewer, $gym, $branch);
        $this->attachGym($leader, $gym, $branch);
        $old = $this->membership($viewer, $gym, $branch, $plan, '2026-08-01', '2026-08-31', 'cancelled');
        $current = $this->membership($viewer, $gym, $branch, $plan, '2026-10-01', '2026-11-30', 'active');
        $leaderMembership = $this->membership($leader, $gym, $branch, $plan, '2026-08-01', '2026-11-30', 'active');
        $this->gymEvent($viewer, $gym, $old, 'old-enrollment', 100, '2026-10-20 12:00:00');
        $this->gymEvent($viewer, $gym, $current, 'current-enrollment', 10, '2026-10-20 12:00:00');
        $this->gymEvent($leader, $gym, $leaderMembership, 'old-window', 100, '2026-09-01 12:00:00');
        $this->gymEvent($leader, $gym, $leaderMembership, 'current-window', 20, '2026-10-20 12:00:00');
        MemberRewardProfile::query()->create(['member_id' => $viewer->id, 'leaderboard_visible' => true]);
        MemberRewardProfile::query()->create(['member_id' => $leader->id, 'leaderboard_visible' => true]);

        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $gym->id])
            ->assertOk()->assertJsonPath('data.gym.points', 10)
            ->assertJsonPath('data.gym.private_rank', 2)
            ->assertJsonPath('data.gym.participant_count', 2);

        $current->update(['status' => 'frozen']);
        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $gym->id])
            ->assertOk()->assertJsonPath('data.gym', null);
        $this->actingAs($leader, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $gym->id])
            ->assertOk()->assertJsonCount(1, 'data.gym.top_ten')
            ->assertJsonPath('data.gym.top_ten.0.display_name', 'Leader');
        $current->update(['status' => 'active']);
        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $gym->id])
            ->assertOk()->assertJsonPath('data.gym.points', 10);
    }

    public function test_seamless_renewal_keeps_gym_points_but_an_exit_starts_a_new_period(): void
    {
        $viewer = $this->member('Viewer');
        [$gym, $branch, $plan] = $this->gym();
        $this->attachGym($viewer, $gym, $branch);
        $first = $this->membership($viewer, $gym, $branch, $plan, '2026-10-01', '2026-10-20', 'expired');
        $current = $this->membership($viewer, $gym, $branch, $plan, '2026-10-21', '2026-11-30', 'active');
        $this->gymEvent($viewer, $gym, $first, 'first-period-score', 25, '2026-10-10 12:00:00');
        $this->gymEvent($viewer, $gym, $current, 'renewal-score', 10, '2026-10-22 12:00:00');

        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $gym->id])
            ->assertOk()->assertJsonPath('data.gym.points', 35);

        MemberRewardExit::query()->create([
            'member_membership_id' => $first->id, 'ended_on' => '2026-10-20',
        ]);
        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $gym->id])
            ->assertOk()->assertJsonPath('data.gym.points', 10);
    }

    public function test_ties_use_visit_days_then_score_time_then_member_id(): void
    {
        $viewer = $this->member('Viewer');
        $moreVisits = $this->member('More Visits');
        $early = $this->member('Early');
        foreach ([$viewer, $moreVisits, $early] as $member) {
            MemberRewardProfile::query()->create(['member_id' => $member->id, 'leaderboard_visible' => true]);
        }
        $this->event($viewer, 'viewer-award', 20, 'membership_joined');
        $this->event($early, 'early-award', 20, 'membership_joined');
        MemberRewardEvent::query()->where('event_key', 'early-award')->update(['earned_at' => now()->subHour()]);
        $this->event($moreVisits, 'visit-1', 10, 'attendance_global');
        $this->event($moreVisits, 'visit-2', 10, 'attendance_global');

        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()
            ->assertJsonPath('data.global.top_ten.0.display_name', 'More Visits')
            ->assertJsonPath('data.global.private_rank', 3);
    }

    public function test_selected_gym_changes_only_gym_board_and_global_score_is_stable(): void
    {
        $viewer = $this->member('Viewer');
        [$firstGym, $firstBranch, $firstPlan] = $this->gym();
        [$secondGym, $secondBranch, $secondPlan] = $this->gym();
        $this->attachGym($viewer, $firstGym, $firstBranch);
        $this->attachGym($viewer, $secondGym, $secondBranch);
        $first = $this->membership($viewer, $firstGym, $firstBranch, $firstPlan, '2026-10-01', '2026-11-30', 'active');
        $second = $this->membership($viewer, $secondGym, $secondBranch, $secondPlan, '2026-10-01', '2026-11-30', 'active');
        $this->event($viewer, 'global-steps', 15, 'steps');
        $this->gymEvent($viewer, $firstGym, $first, 'first-score', 25, '2026-10-20 12:00:00');
        $this->gymEvent($viewer, $secondGym, $second, 'second-score', 10, '2026-10-20 12:00:00');

        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $firstGym->id])
            ->assertOk()->assertJsonPath('data.gym.points', 25)->assertJsonPath('data.global.points', 15);
        $this->actingAs($viewer, 'sanctum')->getJson('/api/member/rewards', ['X-Gym-Id' => (string) $secondGym->id])
            ->assertOk()->assertJsonPath('data.gym.points', 10)->assertJsonPath('data.global.points', 15);
    }

    public function test_enhanced_member_rewards_summary_exposes_perk_limits_self_flag_badges_catalog_and_paginated_events(): void
    {
        $member = $this->member('Maya');
        $other = $this->member('Noah');
        [$gym, $branch, $plan] = $this->gym();
        $this->attachGym($member, $gym, $branch);
        $this->attachGym($other, $gym, $branch);
        $memberMembership = $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30', 'active');
        $otherMembership = $this->membership($other, $gym, $branch, $plan, '2026-10-01', '2026-11-30', 'active');

        MemberRewardProfile::query()->create(['member_id' => $member->id, 'leaderboard_visible' => true, 'display_name' => 'Maya M']);
        MemberRewardProfile::query()->create(['member_id' => $other->id, 'leaderboard_visible' => true, 'display_name' => 'Noah N']);

        $this->gymEvent($member, $gym, $memberMembership, 'm-gym-pts', 60, '2026-10-20 12:00:00');
        $this->gymEvent($other, $gym, $otherMembership, 'o-gym-pts', 80, '2026-10-20 12:00:00');

        for ($i = 1; $i <= 23; $i++) {
            $this->event($member, "global-evt-$i", 1, 'steps');
        }

        $exhaustedPerkId = DB::table('gym_reward_perks')->insertGetId([
            'gym_id' => $gym->id,
            'created_by_user_id' => $gym->owner_user_id,
            'title' => 'Limited Bottle',
            'description' => 'One per limit',
            'required_points' => 50,
            'claim_limit' => 1,
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        DB::table('member_reward_perk_claims')->insert([
            'perk_id' => $exhaustedPerkId,
            'member_id' => $other->id,
            'status' => 'pending',
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()
            ->assertJsonPath('data.gym_status', 'active')
            ->assertJsonPath('data.events_has_more', true)
            ->assertJsonCount(5, 'data.badges_catalog')
            ->assertJsonPath('data.gym.top_ten.0.is_current_user', false)
            ->assertJsonPath('data.gym.top_ten.1.is_current_user', true)
            ->assertJsonPath('data.perks.0.is_exhausted', true)
            ->assertJsonPath('data.perks.0.remaining_claims', 0)
            ->assertJsonPath('data.perks.0.can_claim', false);

        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards/events?page=2&per_page=20')
            ->assertOk()
            ->assertJsonPath('data.current_page', 2)
            ->assertJsonPath('data.has_more', false)
            ->assertJsonCount(4, 'data.items');
    }

    public function test_referral_apply_reports_app_eligibility_honestly_after_prior_activity(): void
    {
        $referrer = $this->member('Referrer');
        $referee = $this->member('Referee');
        $codeResponse = $this->actingAs($referrer, 'sanctum')->getJson('/api/member/referral')->assertOk();
        $code = $codeResponse->json('data.referral_code');

        // Referee already had workout_global activity before applying the code.
        $this->event($referee, 'prior-workout', 5, 'workout_global');

        $this->actingAs($referee, 'sanctum')->postJson('/api/member/referral/apply', ['code' => $code])
            ->assertOk()
            ->assertJsonPath('data.accepted', true)
            ->assertJsonPath('data.app_eligible', false);
    }

    private function member(string $name): User
    {
        $member = User::factory()->create(['name' => $name, 'active_role' => RoleName::Member->value]);
        $member->assignRole(RoleName::Member->value);
        MemberProfile::query()->create([
            'user_id' => $member->id, 'fitness_goal' => 'General fitness',
            'membership_status' => 'inactive', 'is_active' => true,
        ]);

        return $member;
    }

    private function event(User $member, string $key, int $points, string $type): void
    {
        MemberRewardEvent::query()->create([
            'event_key' => $key, 'member_id' => $member->id, 'type' => $type,
            'source_type' => 'test', 'global_points' => $points,
            'gym_points' => 0, 'local_date' => now()->toDateString(),
            'earned_at' => now(), 'description' => 'Test award',
        ]);
    }

    private function gym(): array
    {
        $owner = User::factory()->create();
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id, 'name' => 'Rewards Club', 'slug' => 'rewards-club-'.str()->random(6),
            'status' => 'active', 'is_active' => true, 'operational_access_enabled' => true,
        ]);
        GymPlatformSubscription::query()->create([
            'gym_id' => $gym->id, 'status' => 'active',
            'starts_at' => '2026-01-01', 'renews_at' => '2026-12-31', 'billing_amount' => 1999,
        ]);
        $branch = Branch::query()->create([
            'gym_id' => $gym->id, 'name' => 'Main', 'slug' => 'rewards-main-'.str()->random(6),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id, 'name' => 'Monthly',
            'duration_days' => 30, 'plan_price' => 1000,
        ]);

        return [$gym, $branch, $plan];
    }

    private function attachGym(User $member, Gym $gym, Branch $branch): void
    {
        $member->gyms()->attach($gym->id);
        $member->branches()->attach($branch->id);
        MemberProfile::query()->create([
            'user_id' => $member->id, 'gym_id' => $gym->id, 'branch_id' => $branch->id,
            'fitness_goal' => 'General fitness', 'membership_status' => 'active',
            'is_active' => true,
        ]);
    }

    private function membership(User $member, Gym $gym, Branch $branch, MembershipPlan $plan, string $start, string $end, string $status): MemberMembership
    {
        return MemberMembership::query()->create([
            'member_id' => $member->id, 'gym_id' => $gym->id, 'branch_id' => $branch->id,
            'membership_plan_id' => $plan->id, 'start_date' => $start,
            'expiry_date' => $end, 'status' => $status, 'default_plan_price' => 1000,
        ]);
    }

    private function gymEvent(User $member, Gym $gym, MemberMembership $membership, string $key, int $points, string $when): void
    {
        MemberRewardEvent::query()->create([
            'event_key' => $key, 'member_id' => $member->id, 'gym_id' => $gym->id,
            'member_membership_id' => $membership->id, 'type' => 'owner_achievement',
            'source_type' => 'test', 'global_points' => 0, 'gym_points' => $points,
            'local_date' => substr($when, 0, 10), 'earned_at' => $when,
            'description' => 'Test award',
        ]);
    }
}
