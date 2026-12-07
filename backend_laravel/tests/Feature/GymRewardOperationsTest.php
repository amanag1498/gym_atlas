<?php

namespace Tests\Feature;

use App\Enums\RoleName;
use App\Models\ActivityLog;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\GymClosure;
use App\Models\GymPlatformSubscription;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MemberRewardEvent;
use App\Models\MembershipPlan;
use App\Models\User;
use App\Services\Attendance\AttendanceService;
use App\Services\Rewards\MemberRewardService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

class GymRewardOperationsTest extends TestCase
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

    public function test_owner_can_manage_weekly_and_dated_closures_with_audit_history(): void
    {
        [$owner, $gym, $branch] = $this->gym();
        $headers = ['X-Gym-Id' => (string) $gym->id];
        $this->actingAs($owner, 'sanctum')->putJson("/api/gym/rewards/branches/{$branch->id}/weekly-off", [
            'weekly_off' => ['sunday'],
        ], $headers)->assertOk()->assertJsonPath('data.weekly_off.0', 'sunday');
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/closures', [
            'branch_id' => $branch->id, 'closed_on' => '2026-11-01', 'reason' => 'Holiday',
        ], $headers)->assertOk();
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/closures', [
            'branch_id' => $branch->id, 'closed_on' => '2026-11-01', 'reason' => 'Holiday',
        ], $headers)->assertOk();
        $this->assertDatabaseCount('gym_closures', 1);
        $closureId = (int) GymClosure::query()->value('id');
        $this->actingAs($owner, 'sanctum')->deleteJson("/api/gym/rewards/closures/{$closureId}", [], $headers)->assertOk();
        $this->assertDatabaseCount('gym_closures', 0);
        $this->assertSame(1, ActivityLog::query()->where('event', 'gym.rewards.closure.created')->count());
        $this->assertSame(1, ActivityLog::query()->where('event', 'gym.rewards.closure.removed')->count());
    }

    public function test_only_owner_of_selected_gym_can_award_and_reverse(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        [$otherOwner, $otherGym, $otherBranch] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        $payload = [
            'member_id' => $member->id, 'points' => 50, 'achievement_type' => 'milestone',
            'reason' => 'Completed a gym challenge', 'reference' => (string) Str::uuid(),
        ];
        $headers = ['X-Gym-Id' => (string) $gym->id];
        $this->actingAs($otherOwner, 'sanctum')->postJson('/api/gym/rewards/awards', $payload, $headers)->assertStatus(403);
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', $payload, $headers)->assertOk();
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', $payload, $headers)->assertOk();
        $this->assertDatabaseCount('member_reward_events', 1);
        $event = MemberRewardEvent::query()->firstOrFail();
        $this->actingAs($otherOwner, 'sanctum')->postJson("/api/gym/rewards/awards/{$event->id}/reverse", [
            'reason' => 'Incorrect award',
        ], ['X-Gym-Id' => (string) $otherGym->id])->assertNotFound();
        $this->actingAs($owner, 'sanctum')->postJson("/api/gym/rewards/awards/{$event->id}/reverse", [
            'reason' => 'Incorrect award',
        ], $headers)->assertOk();
        $this->assertSame(0, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('global_points'));
        $this->assertSame(1, ActivityLog::query()->where('event', 'gym.rewards.achievement.awarded')->count());
        $this->assertSame(1, ActivityLog::query()->where('event', 'gym.rewards.achievement.reversed')->count());
    }

    public function test_owner_standings_include_members_who_keep_their_public_rank_private(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        $headers = ['X-Gym-Id' => (string) $gym->id];

        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', [
            'member_id' => $member->id, 'points' => 35, 'achievement_type' => 'milestone',
            'reason' => 'Completed a gym challenge', 'reference' => (string) Str::uuid(),
        ], $headers)->assertOk();

        $this->getJson('/api/gym/rewards/overview', $headers)
            ->assertOk()
            ->assertJsonPath('data.leaderboard.0.display_name', $member->name)
            ->assertJsonPath('data.leaderboard.0.points', 35);

        $public = app(\App\Services\Rewards\MemberRewardRankingService::class)->gym($gym->id, $member->id);
        $this->assertSame([], $public['top_ten']);
        $this->assertSame(35, $public['points']);
    }

    public function test_monthly_limit_and_member_picker_reflect_reversals(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        $headers = ['X-Gym-Id' => (string) $gym->id];
        foreach ([1, 2] as $number) {
            $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', [
                'member_id' => $member->id, 'points' => 50, 'achievement_type' => 'challenge',
                'reason' => "Completed challenge {$number}", 'reference' => (string) Str::uuid(),
            ], $headers)->assertOk();
        }
        $this->actingAs($owner, 'sanctum')->getJson('/api/gym/rewards/members', $headers)
            ->assertOk()->assertJsonPath('data.0.monthly_remaining_points', 0);
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', [
            'member_id' => $member->id, 'points' => 1, 'achievement_type' => 'other',
            'reason' => 'Extra achievement', 'reference' => (string) Str::uuid(),
        ], $headers)->assertStatus(422);
        $event = MemberRewardEvent::query()->where('type', 'owner_achievement')->firstOrFail();
        $this->actingAs($owner, 'sanctum')->postJson("/api/gym/rewards/awards/{$event->id}/reverse", [
            'reason' => 'Award made by mistake',
        ], $headers)->assertOk();
        $this->actingAs($owner, 'sanctum')->getJson('/api/gym/rewards/members', $headers)
            ->assertOk()->assertJsonPath('data.0.monthly_remaining_points', 50);
        $this->actingAs($owner, 'sanctum')->getJson('/api/gym/rewards/awards', $headers)
            ->assertOk()->assertJsonPath('data.0.reversed', true)
            ->assertJsonPath('data.0.reversal_reason', 'Reversed: Award made by mistake');
    }

    public function test_gym_switch_gates_new_awards_and_is_owner_only(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        [$otherOwner] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        $headers = ['X-Gym-Id' => (string) $gym->id];
        $this->actingAs($otherOwner, 'sanctum')->putJson('/api/gym/rewards/settings', [
            'gym_enabled' => false,
        ], $headers)->assertStatus(403);
        $this->actingAs($owner, 'sanctum')->putJson('/api/gym/rewards/settings', [
            'gym_enabled' => false,
        ], $headers)->assertOk();
        $payload = [
            'member_id' => $member->id, 'points' => 10, 'achievement_type' => 'milestone',
            'reason' => 'Completed milestone', 'reference' => (string) Str::uuid(),
        ];
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', $payload, $headers)->assertStatus(422);
        $this->actingAs($owner, 'sanctum')->putJson('/api/gym/rewards/settings', [
            'gym_enabled' => true,
        ], $headers)->assertOk();
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', $payload, $headers)->assertOk();
        $this->assertSame(2, ActivityLog::query()->where('event', 'gym.rewards.settings.updated')->count());
    }

    public function test_owner_perk_catalog_and_member_claim_are_scoped_and_do_not_spend_points(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        [$otherOwner] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        $headers = ['X-Gym-Id' => (string) $gym->id];
        $payload = ['title' => 'Guest pass', 'description' => 'One guest workout', 'required_points' => 50];

        $this->actingAs($otherOwner, 'sanctum')->postJson('/api/gym/rewards/perks', $payload, $headers)->assertForbidden();
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/perks', $payload, $headers)->assertOk();
        $perkId = (int) DB::table('gym_reward_perks')->value('id');
        $this->actingAs($member, 'sanctum')->postJson("/api/member/rewards/perks/{$perkId}/claim")->assertStatus(422);

        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', [
            'member_id' => $member->id, 'points' => 50, 'achievement_type' => 'milestone',
            'reason' => 'Completed a gym challenge', 'reference' => (string) Str::uuid(),
        ], $headers)->assertOk();
        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards')
            ->assertOk()->assertJsonPath('data.perks.0.unlocked', true);
        $this->actingAs($member, 'sanctum')->postJson("/api/member/rewards/perks/{$perkId}/claim")->assertOk();
        $this->actingAs($member, 'sanctum')->postJson("/api/member/rewards/perks/{$perkId}/claim")->assertStatus(422);
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/perk-claims/1/fulfill', [], $headers)->assertOk();
        $this->assertSame(50, (int) MemberRewardEvent::query()->where('member_id', $member->id)->sum('gym_points'));
        $this->assertDatabaseHas('member_reward_perk_claims', ['perk_id' => $perkId, 'member_id' => $member->id, 'status' => 'fulfilled']);
        $this->actingAs($owner, 'sanctum')->postJson("/api/gym/rewards/perks/{$perkId}/disable", [], $headers)->assertOk();
        $this->assertSame(1, ActivityLog::query()->where('event', 'gym.rewards.perk.created')->count());
        $this->assertSame(1, ActivityLog::query()->where('event', 'gym.rewards.perk_claim.fulfilled')->count());
        $this->assertSame(1, ActivityLog::query()->where('event', 'gym.rewards.perk.disabled')->count());
    }

    public function test_member_journey_from_check_in_and_steps_to_rank_perk_and_reversal(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        $headers = ['X-Gym-Id' => (string) $gym->id];
        $membership = MemberMembership::query()->where('member_id', $member->id)->firstOrFail();
        app(MemberRewardService::class)->awardMembership($membership);
        app(AttendanceService::class)->recordManualCheckIn($gym, $branch, $member, $owner);

        $this->actingAs($member, 'sanctum')->postJson('/api/member/steps/sync', [
            'date' => '2026-10-29', 'steps' => 12000, 'goalSteps' => 15000,
            'source' => 'health_connect',
        ], $headers)->assertOk();
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/perks', [
            'title' => 'Guest pass', 'description' => 'One guest workout', 'required_points' => 50,
        ], $headers)->assertOk();
        $perkId = (int) DB::table('gym_reward_perks')->value('id');
        $this->actingAs($owner, 'sanctum')->postJson('/api/gym/rewards/awards', [
            'member_id' => $member->id, 'points' => 50, 'achievement_type' => 'challenge',
            'reason' => 'Completed a gym challenge', 'reference' => (string) Str::uuid(),
        ], $headers)->assertOk();
        $award = MemberRewardEvent::query()->where('type', 'owner_achievement')->firstOrFail();

        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards', $headers)
            ->assertOk()->assertJsonPath('data.global.points', 100)
            ->assertJsonPath('data.gym.points', 85)
            ->assertJsonPath('data.today_steps.points', 15)
            ->assertJsonPath('data.perks.0.unlocked', true);
        $this->actingAs($member, 'sanctum')->postJson("/api/member/rewards/perks/{$perkId}/claim", [], $headers)->assertOk();
        $this->actingAs($owner, 'sanctum')->postJson("/api/gym/rewards/awards/{$award->id}/reverse", [
            'reason' => 'Challenge result corrected',
        ], $headers)->assertOk();
        $this->actingAs($member, 'sanctum')->getJson('/api/member/rewards', $headers)
            ->assertOk()->assertJsonPath('data.global.points', 50)
            ->assertJsonPath('data.gym.points', 35)
            ->assertJsonPath('data.perks.0.claim_status', 'pending');
    }

    private function gym(): array
    {
        $owner = User::factory()->create(['active_role' => RoleName::GymOwner->value]);
        $owner->assignRole(RoleName::GymOwner->value);
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id, 'name' => 'Reward Gym',
            'slug' => 'reward-gym-'.Str::random(8), 'status' => 'active',
            'is_active' => true, 'operational_access_enabled' => true,
        ]);
        GymPlatformSubscription::query()->create([
            'gym_id' => $gym->id, 'status' => 'active', 'starts_at' => '2026-01-01',
            'renews_at' => '2026-12-31', 'billing_amount' => 1999,
        ]);
        $branch = Branch::query()->create([
            'gym_id' => $gym->id, 'name' => 'Main', 'slug' => 'reward-main-'.Str::random(8),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id, 'name' => 'Monthly',
            'duration_days' => 30, 'plan_price' => 1000,
        ]);

        return [$owner, $gym, $branch, $plan];
    }

    private function member(Gym $gym, Branch $branch, MembershipPlan $plan): User
    {
        $member = User::factory()->create(['active_role' => RoleName::Member->value]);
        $member->assignRole(RoleName::Member->value);
        $member->gyms()->attach($gym->id);
        $member->branches()->attach($branch->id);
        MemberProfile::query()->create([
            'user_id' => $member->id, 'gym_id' => $gym->id, 'branch_id' => $branch->id,
            'membership_status' => 'active', 'is_active' => true,
        ]);
        MemberMembership::query()->create([
            'member_id' => $member->id, 'gym_id' => $gym->id, 'branch_id' => $branch->id,
            'membership_plan_id' => $plan->id, 'start_date' => '2026-10-01',
            'expiry_date' => '2026-11-30', 'status' => 'active', 'default_plan_price' => 1000,
        ]);

        return $member;
    }
}
