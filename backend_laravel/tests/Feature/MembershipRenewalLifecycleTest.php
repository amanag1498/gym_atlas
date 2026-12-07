<?php

namespace Tests\Feature;

use App\Enums\MembershipStatus;
use App\Enums\RoleName;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MembershipPlan;
use App\Models\User;
use App\Models\UserAppPresence;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class MembershipRenewalLifecycleTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        $this->withoutVite();
        $this->seed(PermissionSeeder::class);
    }

    public function test_assigning_membership_to_expired_member_links_lineage_and_excludes_old_cycle_from_expired_views(): void
    {
        $owner = $this->makeRoleUser(RoleName::GymOwner->value);
        $member = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'renew-flow@example.com');
        [$gym, $branch] = $this->makeGymWithBranch($owner, 'renewal-lineage-gym', 'Main Branch');

        $this->attachToGym($owner, $gym, [$branch]);
        $this->attachToGym($member, $gym, [$branch]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => MembershipStatus::Expired->value,
            'membership_expires_on' => now()->subDays(3)->toDateString(),
            'is_active' => false,
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Monthly Pro',
            'duration_days' => 30,
            'plan_price' => 2500,
            'joining_fee' => 500,
            'pt_included' => false,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        $oldExpired = MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(33)->toDateString(),
            'expiry_date' => now()->subDays(3)->toDateString(),
            'status' => MembershipStatus::Expired->value,
            'default_plan_price' => 2500,
            'default_joining_fee' => 500,
            'final_payable_amount' => 3000,
            'amount_paid' => 3000,
            'due_amount' => 0,
            'payment_status' => 'paid',
            'approved_by_admin_id' => $owner->id,
        ]);

        Sanctum::actingAs($owner);

        // Before renewal, the expired membership appears in GET /api/gym/memberships?status=expired.
        $beforeExpired = $this->getJson("/api/gym/memberships?gym_id={$gym->id}&status=expired")
            ->assertOk()
            ->json('data');
        $this->assertCount(1, $beforeExpired);
        $this->assertSame($oldExpired->id, $beforeExpired[0]['id']);

        // Owner assigns a new membership via API.
        $assignResponse = $this->postJson("/api/gym/members/{$member->id}/assign-membership", [
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->toDateString(),
            'amount_paid' => 2500,
            'joining_fee_waived' => true,
        ])->assertCreated();

        $newMembershipId = $assignResponse->json('data.id');
        $this->assertNotNull($newMembershipId);

        $oldExpired->refresh();
        $this->assertSame($newMembershipId, $oldExpired->renewed_by_membership_id);

        // Default status=expired must NOT show the already-renewed cycle.
        $afterExpired = $this->getJson("/api/gym/memberships?gym_id={$gym->id}&status=expired")
            ->assertOk()
            ->json('data');
        $this->assertCount(0, $afterExpired);

        // Explicit include_renewed=1 still reveals the historical expired record with is_renewed=true.
        $withHistory = $this->getJson("/api/gym/memberships?gym_id={$gym->id}&status=expired&include_renewed=1")
            ->assertOk()
            ->json('data');
        $this->assertCount(1, $withHistory);
        $this->assertSame($oldExpired->id, $withHistory[0]['id']);
        $this->assertTrue($withHistory[0]['is_renewed']);

        // Dashboard KPIs reflect 0 expired members now.
        $dashboard = $this->getJson("/api/gym/dashboard?gym_id={$gym->id}")
            ->assertOk()
            ->json('data');
        $this->assertSame(0, $dashboard['expired_members']);

        // Web panel expired view excludes the renewed row, while active view shows the new cycle.
        $this->loginGymUser($owner);
        $this->get(route('web.gym.memberships.expired', ['gym' => $gym->id]))
            ->assertOk()
            ->assertDontSee('renew-flow@example.com');
        $this->get(route('web.gym.memberships.active', ['gym' => $gym->id]))
            ->assertOk()
            ->assertSee('renew-flow@example.com');
    }

    public function test_extending_renewed_cycle_fails_and_cancelling_old_cycle_keeps_new_active_access(): void
    {
        $owner = $this->makeRoleUser(RoleName::GymOwner->value);
        $member = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'safe-cancel@example.com');
        [$gym, $branch] = $this->makeGymWithBranch($owner, 'safe-cancel-gym', 'North Branch');

        $this->attachToGym($owner, $gym, [$branch]);
        $this->attachToGym($member, $gym, [$branch]);

        $profile = MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => MembershipStatus::Active->value,
            'membership_expires_on' => now()->addDays(25)->toDateString(),
            'is_active' => true,
        ]);

        UserAppPresence::query()->create([
            'user_id' => $member->id,
            'app_role' => 'member',
            'device_key' => 'device-renewal-test',
            'platform' => 'ios',
            'last_seen_at' => now(),
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Standard Plan',
            'duration_days' => 30,
            'plan_price' => 2000,
            'joining_fee' => 0,
            'pt_included' => false,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        $newActive = MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(5)->toDateString(),
            'expiry_date' => now()->addDays(25)->toDateString(),
            'status' => MembershipStatus::Active->value,
            'default_plan_price' => 2000,
            'default_joining_fee' => 0,
            'final_payable_amount' => 2000,
            'amount_paid' => 2000,
            'due_amount' => 0,
            'payment_status' => 'paid',
            'approved_by_admin_id' => $owner->id,
        ]);

        $oldExpired = MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(40)->toDateString(),
            'expiry_date' => now()->subDays(10)->toDateString(),
            'status' => MembershipStatus::Expired->value,
            'renewed_by_membership_id' => $newActive->id,
            'default_plan_price' => 2000,
            'default_joining_fee' => 0,
            'final_payable_amount' => 2000,
            'amount_paid' => 2000,
            'due_amount' => 0,
            'payment_status' => 'paid',
            'approved_by_admin_id' => $owner->id,
        ]);

        Sanctum::actingAs($owner);

        // Attempting to extend an already-renewed expired cycle must fail with 422.
        $this->postJson("/api/gym/memberships/{$oldExpired->id}/extend", [
            'extra_days' => 10,
        ])->assertStatus(422);

        // Cancelling an old historical cycle must NOT revoke current gym access or deactivate member profile.
        $this->postJson("/api/gym/memberships/{$oldExpired->id}/cancel", [
            'notes' => 'Cleanup old expired cycle',
        ])->assertOk();

        $profile->refresh();
        $this->assertTrue((bool) $profile->is_active);
        $this->assertSame(MembershipStatus::Active->value, $profile->membership_status);
        $this->assertSame(now()->addDays(25)->toDateString(), $profile->membership_expires_on?->toDateString());
    }

    public function test_dashboard_expiring_memberships_ignores_cancelled_and_expired_cycles(): void
    {
        $owner = $this->makeRoleUser(RoleName::GymOwner->value);
        $memberA = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'dash-active@example.com');
        $memberB = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'dash-cancelled@example.com');
        [$gym, $branch] = $this->makeGymWithBranch($owner, 'dash-kpi-gym', 'Main Branch');

        $this->attachToGym($owner, $gym, [$branch]);
        $this->attachToGym($memberA, $gym, [$branch]);
        $this->attachToGym($memberB, $gym, [$branch]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Monthly',
            'duration_days' => 30,
            'plan_price' => 2000,
            'joining_fee' => 0,
            'pt_included' => false,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $memberA->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(25)->toDateString(),
            'expiry_date' => now()->addDays(5)->toDateString(),
            'status' => MembershipStatus::Active->value,
            'default_plan_price' => 2000,
            'default_joining_fee' => 0,
            'final_payable_amount' => 2000,
            'amount_paid' => 2000,
            'due_amount' => 0,
            'payment_status' => 'paid',
            'approved_by_admin_id' => $owner->id,
        ]);

        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $memberB->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(25)->toDateString(),
            'expiry_date' => now()->addDays(5)->toDateString(),
            'status' => MembershipStatus::Cancelled->value,
            'default_plan_price' => 2000,
            'default_joining_fee' => 0,
            'final_payable_amount' => 2000,
            'amount_paid' => 2000,
            'due_amount' => 0,
            'payment_status' => 'paid',
            'approved_by_admin_id' => $owner->id,
        ]);

        Sanctum::actingAs($owner);

        $dashboard = $this->getJson("/api/gym/dashboard?gym_id={$gym->id}")
            ->assertOk()
            ->json('data');

        $this->assertSame(1, $dashboard['expiring_memberships']);
    }

    private function makeGymWithBranch(User $owner, string $gymSlug, string $branchName): array
    {
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id,
            'name' => ucwords(str_replace('-', ' ', $gymSlug)),
            'slug' => $gymSlug,
            'status' => 'active',
            'approval_status' => 'approved',
            'is_active' => true,
        ]);

        $branch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => $branchName,
            'slug' => strtolower(str_replace(' ', '-', $branchName)).'-'.$gym->id,
            'status' => 'active',
            'is_active' => true,
        ]);

        return [$gym, $branch];
    }

    private function attachToGym(User $user, Gym $gym, array $branches = []): void
    {
        $user->gyms()->syncWithoutDetaching([$gym->id => ['is_primary' => true]]);

        foreach ($branches as $branch) {
            $user->branches()->syncWithoutDetaching([$branch->id => ['is_primary' => false]]);
        }
    }

    private function loginGymUser(User $user, string $password = 'secret123'): void
    {
        $this->post('/gym/login', [
            'email' => $user->email,
            'password' => $password,
        ])->assertRedirect();
    }

    private function makeRoleUser(string $role, string $password = 'secret123', ?string $email = null): User
    {
        $user = User::factory()->create([
            'password' => $password,
            'email' => $email ?? fake()->unique()->safeEmail(),
            'is_active' => true,
            'active_role' => $role,
        ]);
        $user->assignRole($role);

        return $user;
    }
}
