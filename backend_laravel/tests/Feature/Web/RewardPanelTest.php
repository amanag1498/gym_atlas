<?php

namespace Tests\Feature\Web;

use App\Enums\RoleName;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\GymClosure;
use App\Models\GymPlatformSubscription;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MemberRewardEvent;
use App\Models\MembershipPlan;
use App\Models\User;
use App\Services\Gym\GymSettingService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;

class RewardPanelTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->withoutVite();
        $this->seed(PermissionSeeder::class);
        config()->set('rewards.enabled', true);
        config()->set('rewards.gym_default_enabled', false);
        config()->set('rewards.launch_at', '2026-10-01 00:00:00');
        $this->travelTo('2026-10-29 12:00:00');
    }

    protected function tearDown(): void
    {
        $this->travelBack();
        parent::tearDown();
    }

    public function test_platform_admin_can_view_and_switch_gym_participation(): void
    {
        [, $gym] = $this->gym();
        $admin = User::factory()->create(['active_role' => RoleName::PlatformAdmin->value]);
        $admin->assignRole(RoleName::PlatformAdmin->value);

        $this->actingAs($admin)->get(route('web.admin.rewards.index'))
            ->assertOk()->assertSee('Member rewards')->assertSee($gym->name);
        $this->actingAs($admin)->put(route('web.admin.rewards.gyms.update', $gym), [
            'gym_enabled' => 0,
        ])->assertRedirect();
        $this->assertDatabaseHas('activity_logs', [
            'event' => 'platform.rewards.gym_setting.updated', 'gym_id' => $gym->id,
            'actor_user_id' => $admin->id,
        ]);
        $this->assertFalse((bool) app(GymSettingService::class)->all($gym)['member_rewards_enabled']);
    }

    public function test_gym_owner_can_manage_web_rewards_and_other_owner_cannot(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        [$otherOwner] = $this->gym();
        $otherOwner->gyms()->attach($gym->id);
        $otherOwner->branches()->attach($branch->id);
        $member = $this->member($gym, $branch, $plan);
        $query = ['gym' => $gym->id];

        $this->actingAs($otherOwner)->get(route('web.gym.rewards.index', $query))->assertRedirect();
        $this->actingAs($owner)->get(route('web.gym.rewards.index', $query))
            ->assertOk()->assertSee('Reward an achievement')->assertSee($member->name);
        $this->actingAs($owner)->put(route('web.gym.rewards.settings.update', $query), [
            'gym_enabled' => 1,
        ])->assertRedirect()->assertSessionHasNoErrors();

        $this->actingAs($owner)->put(route('web.gym.rewards.branches.weekly-off.update', ['branch' => $branch->id] + $query), [
            'weekly_off' => ['sunday'],
        ])->assertRedirect()->assertSessionHasNoErrors();
        $this->assertSame(['sunday'], $branch->fresh()->weekly_off);

        $this->actingAs($owner)->post(route('web.gym.rewards.closures.store', $query), [
            'branch_id' => $branch->id, 'closed_on' => '2026-11-01', 'reason' => 'Holiday',
        ])->assertRedirect()->assertSessionHasNoErrors();
        $this->assertDatabaseHas('gym_closures', ['gym_id' => $gym->id, 'branch_id' => $branch->id]);
        $closureId = DB::table('gym_closures')->where('gym_id', $gym->id)->value('id');
        $this->actingAs($owner)->delete(route('web.gym.rewards.closures.destroy', ['closure' => $closureId] + $query))
            ->assertRedirect()->assertSessionHasNoErrors();
        $this->assertDatabaseMissing('gym_closures', ['id' => $closureId]);

        $this->actingAs($owner)->post(route('web.gym.rewards.awards.store', $query), [
            'member_id' => $member->id, 'points' => 20, 'achievement_type' => 'challenge',
            'reason' => 'Completed a challenge', 'reference' => (string) Str::uuid(),
        ])->assertRedirect()->assertSessionHasNoErrors();
        $award = MemberRewardEvent::query()->where('type', 'owner_achievement')->firstOrFail();
        $this->actingAs($owner)->get(route('web.gym.rewards.index', $query))->assertOk()
            ->assertSee('Completed a challenge')->assertSee('80 points left this month')
            ->assertSee('Gym point activity');

        $this->actingAs($owner)->post(route('web.gym.rewards.awards.reverse', ['event' => $award->id] + $query), [
            'reason' => 'Challenge result corrected',
        ])->assertRedirect()->assertSessionHasNoErrors();
        $this->assertDatabaseHas('member_reward_events', ['reversal_of_event_id' => $award->id]);
        $this->actingAs($owner)->get(route('web.gym.rewards.index', $query))->assertOk()
            ->assertSee('Challenge result corrected')->assertSee('100 points left this month');

        $this->actingAs($owner)->post(route('web.gym.rewards.perks.store', $query), [
            'title' => 'Guest pass', 'description' => 'One guest workout', 'required_points' => 10,
        ])->assertRedirect()->assertSessionHasNoErrors();
        $perkId = DB::table('gym_reward_perks')->where('gym_id', $gym->id)->value('id');
        $claimId = DB::table('member_reward_perk_claims')->insertGetId([
            'perk_id' => $perkId, 'member_id' => $member->id,
            'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
        ]);
        $this->actingAs($owner)->post(route('web.gym.rewards.claims.fulfill', ['claim' => $claimId] + $query))
            ->assertRedirect()->assertSessionHasNoErrors();
        $this->assertDatabaseHas('member_reward_perk_claims', ['id' => $claimId, 'status' => 'fulfilled']);
        $this->actingAs($owner)->post(route('web.gym.rewards.perks.disable', ['perk' => $perkId] + $query))->assertRedirect();
        $this->assertDatabaseHas('gym_reward_perks', ['id' => $perkId, 'is_active' => false]);
    }

    public function test_platform_gym_detail_filters_scoped_point_history_and_shows_reversals(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        [$otherOwner, $otherGym, $otherBranch, $otherPlan] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        $otherMember = $this->member($otherGym, $otherBranch, $otherPlan);
        $member->update(['name' => 'Reward Member Alpha']);
        $otherMember->update(['name' => 'Reward Member Beta']);
        $award = MemberRewardEvent::query()->create([
            'event_key' => 'web-review-award', 'member_id' => $member->id,
            'gym_id' => $gym->id, 'actor_user_id' => $owner->id,
            'type' => 'owner_achievement', 'source_type' => 'owner_award',
            'global_points' => 20, 'gym_points' => 20,
            'local_date' => '2026-10-29', 'earned_at' => now(),
            'description' => 'Completed a challenge',
        ]);
        MemberRewardEvent::query()->create([
            'event_key' => 'web-review-reversal', 'member_id' => $member->id,
            'gym_id' => $gym->id, 'actor_user_id' => $owner->id,
            'type' => 'owner_achievement_reversal', 'source_type' => 'owner_award',
            'reversal_of_event_id' => $award->id,
            'global_points' => -20, 'gym_points' => -20,
            'local_date' => '2026-10-29', 'earned_at' => now(),
            'description' => 'Reversed: challenge corrected',
        ]);
        MemberRewardEvent::query()->create([
            'event_key' => 'web-review-other-gym', 'member_id' => $otherMember->id,
            'gym_id' => $otherGym->id, 'actor_user_id' => $otherOwner->id,
            'type' => 'membership_joined', 'source_type' => 'membership',
            'global_points' => 25, 'gym_points' => 25,
            'local_date' => '2026-10-29', 'earned_at' => now(),
            'description' => 'Other gym enrollment',
        ]);
        $admin = User::factory()->create(['active_role' => RoleName::PlatformAdmin->value]);
        $admin->assignRole(RoleName::PlatformAdmin->value);

        $this->actingAs($admin)->get(route('web.admin.rewards.gyms.show', $gym))
            ->assertOk()->assertSee('Completed a challenge')->assertSee('Reversed: challenge corrected')
            ->assertSee('Reward Member Alpha')->assertDontSee('Reward Member Beta')
            ->assertSee('Lifetime gym points');
        $this->actingAs($admin)->get(route('web.admin.rewards.gyms.show', [
            'gym' => $gym, 'member' => 'Reward Member Alpha', 'type' => 'owner_achievement',
        ]))->assertOk()->assertSee('Completed a challenge')->assertDontSee('Reversed: challenge corrected');
        $this->actingAs($owner)->get(route('web.admin.rewards.gyms.show', $gym))->assertForbidden();
    }

    public function test_non_owner_cannot_use_gym_reward_controls(): void
    {
        [, $gym] = $this->gym();
        $staff = User::factory()->create(['active_role' => RoleName::GymStaff->value]);
        $staff->assignRole(RoleName::GymStaff->value);
        $staff->gyms()->attach($gym->id);

        $this->actingAs($staff)->get(route('web.gym.rewards.index', ['gym' => $gym->id]))->assertForbidden();
        $this->actingAs($staff)->put(route('web.gym.rewards.settings.update', ['gym' => $gym->id]), [
            'gym_enabled' => 0,
        ])->assertForbidden();
    }

    public function test_owner_can_reach_later_closures_and_pending_claims(): void
    {
        [$owner, $gym, $branch, $plan] = $this->gym();
        $member = $this->member($gym, $branch, $plan);
        for ($number = 1; $number <= 21; $number++) {
            GymClosure::query()->create([
                'gym_id' => $gym->id, 'branch_id' => $branch->id,
                'closed_on' => now()->addDays($number)->toDateString(),
                'reason' => 'Holiday '.$number, 'created_by_user_id' => $owner->id,
            ]);
            $perkId = DB::table('gym_reward_perks')->insertGetId([
                'gym_id' => $gym->id, 'created_by_user_id' => $owner->id,
                'title' => 'Claim '.$number, 'description' => 'Guest workout',
                'required_points' => 10, 'is_active' => true,
                'created_at' => now()->addMinutes($number), 'updated_at' => now(),
            ]);
            DB::table('member_reward_perk_claims')->insert([
                'perk_id' => $perkId, 'member_id' => $member->id, 'status' => 'pending',
                'created_at' => now()->addMinutes($number), 'updated_at' => now(),
            ]);
        }

        $this->actingAs($owner)->get(route('web.gym.rewards.index', [
            'gym' => $gym->id, 'closures_page' => 2, 'claims_page' => 2,
        ]))->assertOk()->assertSee('Holiday 21')->assertSee('Claim 1');
    }

    private function gym(): array
    {
        $owner = User::factory()->create(['active_role' => RoleName::GymOwner->value]);
        $owner->assignRole(RoleName::GymOwner->value);
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id, 'name' => 'Reward Gym '.Str::random(5),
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
        $owner->gyms()->attach($gym->id, ['is_primary' => true]);
        $owner->branches()->attach($branch->id, ['is_primary' => true]);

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
