<?php

namespace Tests\Feature;

use App\Enums\ReminderType;
use App\Enums\RoleName;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MembershipCommissionAllocation;
use App\Models\MembershipPlan;
use App\Models\ScheduledReminder;
use App\Models\User;
use App\Services\Notification\ReminderService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class MembershipLifecycleFeatureTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        $this->withoutVite();
        $this->seed(PermissionSeeder::class);
    }

    public function test_gym_owner_can_assign_membership_and_expiry_is_calculated_correctly(): void
    {
        $owner = $this->makeRoleUser(RoleName::GymOwner->value);
        $member = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'member-lifecycle@example.com');
        [$gym, $branch] = $this->makeGymWithBranch($owner, 'membership-lifecycle-gym', 'Main Branch');

        $this->attachToGym($owner, $gym, [$branch]);
        $this->attachToGym($member, $gym, [$branch]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => 'inactive',
            'is_active' => true,
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Quarterly',
            'duration_days' => 90,
            'plan_price' => 3000,
            'joining_fee' => 200,
            'pt_included' => false,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        $this->loginGymUser($owner);

        $startDate = now()->toDateString();

        $this->post(route('web.gym.members.assign-membership.store', ['gym' => $gym->id, 'branch' => $branch->id, 'member' => $member->id]), [
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => $startDate,
            'amount_paid' => 500,
            'due_date' => $startDate,
        ])->assertRedirect(route('web.gym.members.custom-fee', [
            'member' => $member->id,
            'gym' => $gym->id,
            'branch' => $branch->id,
        ]));

        $membership = MemberMembership::query()->latest('id')->firstOrFail();

        $this->assertSame($member->id, $membership->member_id);
        $this->assertSame(now()->addDays(90)->toDateString(), $membership->expiry_date?->toDateString());
        $this->assertSame(3000.0, (float) $membership->default_plan_price);
        $this->assertSame(200.0, (float) $membership->default_joining_fee);
        $this->assertSame(3200.0, (float) $membership->final_payable_amount);
        $this->assertSame(2700.0, (float) $membership->due_amount);

        $this->get(route('web.gym.memberships.active', ['gym' => $gym->id, 'branch' => $branch->id]))
            ->assertOk()
            ->assertSee('Active Memberships')
            ->assertSee('Quarterly')
            ->assertSee('Pause')
            ->assertSee('Extend')
            ->assertSee('Cancel');
    }

    public function test_membership_renew_freeze_extend_and_cancel_work_without_corrupting_old_snapshot(): void
    {
        $owner = $this->makeRoleUser(RoleName::GymOwner->value);
        $member = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'renew-member@example.com');
        [$gym, $branch] = $this->makeGymWithBranch($owner, 'renew-membership-gym', 'Renew Branch');

        $this->attachToGym($owner, $gym, [$branch]);
        $this->attachToGym($member, $gym, [$branch]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => 'active',
            'membership_expires_on' => now()->addDays(30)->toDateString(),
            'is_active' => true,
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Monthly',
            'duration_days' => 30,
            'plan_price' => 2000,
            'joining_fee' => 100,
            'pt_included' => false,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        $membership = MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDay()->toDateString(),
            'expiry_date' => now()->addDays(30)->toDateString(),
            'status' => 'active',
            'default_plan_price' => 2000,
            'default_joining_fee' => 100,
            'custom_fee_enabled' => false,
            'discount_type' => 'none',
            'discount_amount' => 0,
            'joining_fee_waived' => false,
            'partial_month_fee' => 0,
            'pt_custom_fee' => 0,
            'final_payable_amount' => 2100,
            'amount_paid' => 0,
            'due_amount' => 2100,
            'payment_status' => 'unpaid',
            'due_date' => now()->toDateString(),
            'approved_by_admin_id' => $owner->id,
        ]);

        $this->loginGymUser($owner);

        $this->get(route('web.gym.memberships.show', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $membership->id]))
            ->assertOk()
            ->assertSee('Membership controls')
            ->assertSee('Pause Membership')
            ->assertSee('Extend Membership')
            ->assertSee('Cancel Membership');

        $this->get(route('web.gym.memberships.show', [
            'gym' => $gym->id,
            'branch' => $branch->id,
            'membership' => $membership->id,
            'flow' => 'lifecycle',
            'action' => 'freeze',
        ]))
            ->assertOk()
            ->assertSee('id="status-control"', false)
            ->assertSee('id="pause-membership"', false);

        $attendanceReminder = ScheduledReminder::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_membership_id' => null,
            'type' => ReminderType::AttendanceInactivity->value,
            'title' => 'Attendance Inactivity Reminder',
            'body' => 'We have not seen you at the gym recently.',
            'scheduled_for' => now(),
            'status' => 'pending',
        ]);

        $this->post(route('web.gym.memberships.freeze', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $membership->id]))
            ->assertRedirect();
        $this->assertSame('frozen', $membership->fresh()->status);
        $this->assertSame('cancelled', $attendanceReminder->fresh()->status);
        app(ReminderService::class)->scheduleAttendanceInactivityReminders($gym->id, $branch->id);
        $this->assertDatabaseMissing('scheduled_reminders', [
            'user_id' => $member->id,
            'type' => ReminderType::AttendanceInactivity->value,
            'status' => 'pending',
        ]);

        $this->get(route('web.gym.memberships.show', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $membership->id]))
            ->assertOk()
            ->assertSee('Resume Membership');

        $this->post(route('web.gym.memberships.reactivate', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $membership->id]))
            ->assertRedirect();
        $this->assertSame('active', $membership->fresh()->status);

        $originalExpiry = $membership->expiry_date?->toDateString();

        $this->post(route('web.gym.memberships.extend', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $membership->id]), [
            'extra_days' => 7,
        ])->assertRedirect();

        $membership->refresh();
        $this->assertSame(now()->parse($originalExpiry)->addDays(7)->toDateString(), $membership->expiry_date?->toDateString());

        $plan->update([
            'plan_price' => 2600,
            'joining_fee' => 150,
        ]);

        $renewStart = now()->parse($membership->expiry_date)->addDay()->toDateString();

        $this->post(route('web.gym.memberships.renew', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $membership->id]), [
            'start_date' => $renewStart,
            'due_date' => $renewStart,
            'amount_paid' => 0,
        ])->assertRedirect();

        $renewed = MemberMembership::query()->latest('id')->firstOrFail();

        $this->assertNotSame($membership->id, $renewed->id);
        $this->assertSame(2000.0, (float) $membership->fresh()->default_plan_price);
        $this->assertSame(2600.0, (float) $renewed->default_plan_price);
        $this->assertSame(150.0, (float) $renewed->default_joining_fee);

        $this->post(route('web.gym.memberships.cancel', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $renewed->id]))
            ->assertRedirect();

        $this->assertSame('cancelled', $renewed->fresh()->status);

        $cancelledExpiry = $renewed->expiry_date?->toDateString();
        $this->post(route('web.gym.memberships.extend', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $renewed->id]), [
            'extra_days' => 7,
        ])->assertSessionHasErrors('membership');
        $this->assertSame($cancelledExpiry, $renewed->fresh()->expiry_date?->toDateString());

        $this->post(route('web.gym.memberships.cancel', ['gym' => $gym->id, 'branch' => $branch->id, 'membership' => $renewed->id]))
            ->assertSessionHasErrors('membership');
    }

    public function test_api_membership_alias_routes_work(): void
    {
        $owner = $this->makeRoleUser(RoleName::GymOwner->value);
        $member = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'api-member@example.com');
        [$gym, $branch] = $this->makeGymWithBranch($owner, 'api-membership-gym', 'Api Branch');

        $this->attachToGym($owner, $gym, [$branch]);
        $this->attachToGym($member, $gym, [$branch]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => 'active',
            'is_active' => true,
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'API Plan',
            'duration_days' => 30,
            'plan_price' => 1500,
            'joining_fee' => 0,
            'pt_included' => false,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        $headers = [
            'X-Gym-Id' => (string) $gym->id,
            'X-Branch-Id' => (string) $branch->id,
        ];

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/members/'.$member->id.'/assign-membership', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'member_id' => $member->id,
                'membership_plan_id' => $plan->id,
                'start_date' => now()->toDateString(),
                'due_date' => now()->toDateString(),
            ], $headers)
            ->assertCreated()
            ->assertJsonPath('success', true);

        $membership = MemberMembership::query()->latest('id')->firstOrFail();

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/memberships/'.$membership->id.'/freeze', [], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'frozen')
            ->assertJsonPath('data.paused_at', now()->toDateString());

        $originalExpiry = $membership->fresh()->expiry_date?->toDateString();
        $originalDueDate = $membership->fresh()->due_date?->toDateString();
        $this->travel(4)->days();

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/memberships/'.$membership->id.'/reactivate', [], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'active')
            ->assertJsonPath('data.total_paused_days', 4);

        $membership->refresh();
        $this->assertNull($membership->paused_at);
        $this->assertSame(now()->parse($originalExpiry)->addDays(4)->toDateString(), $membership->expiry_date?->toDateString());
        $this->assertSame(now()->parse($originalDueDate)->addDays(4)->toDateString(), $membership->due_date?->toDateString());

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/memberships/'.$membership->id.'/extend', [
                'extra_days' => 5,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'active');

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/memberships/'.$membership->id.'/cancel', [], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'cancelled');
    }

    public function test_expired_membership_ledger_and_renewal_form_show_and_edit_pt_custom_fee(): void
    {
        $owner = $this->makeRoleUser(RoleName::GymOwner->value);
        $trainer = $this->makeRoleUser(RoleName::Trainer->value, 'secret123', 'pt-trainer@example.com');
        $member = $this->makeRoleUser(RoleName::Member->value, 'secret123', 'pt-member@example.com');
        [$gym, $branch] = $this->makeGymWithBranch($owner, 'pt-renewal-gym', 'Main Branch');

        $this->attachToGym($owner, $gym, [$branch]);
        $this->attachToGym($trainer, $gym, [$branch]);
        $this->attachToGym($member, $gym, [$branch]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => 'expired',
            'membership_expires_on' => now()->subDay()->toDateString(),
            'is_active' => false,
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Starter',
            'duration_days' => 30,
            'plan_price' => 1000,
            'joining_fee' => 0,
            'pt_included' => false,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        $expiredMembership = MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(31)->toDateString(),
            'expiry_date' => now()->subDay()->toDateString(),
            'status' => 'expired',
            'default_plan_price' => 1000,
            'default_joining_fee' => 0,
            'custom_fee_enabled' => true,
            'custom_fee_amount' => 1000,
            'discount_type' => 'none',
            'discount_amount' => 0,
            'custom_joining_fee' => 0,
            'joining_fee_waived' => true,
            'partial_month_fee' => 0,
            'pt_custom_fee' => 4000,
            'final_payable_amount' => 5000,
            'amount_paid' => 5000,
            'due_amount' => 0,
            'payment_status' => 'paid',
            'due_date' => now()->subDay()->toDateString(),
            'custom_fee_reason' => 'Monthly PT add-on',
            'approved_by_admin_id' => $owner->id,
        ]);

        MembershipCommissionAllocation::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_membership_id' => $expiredMembership->id,
            'recipient_user_id' => $trainer->id,
            'recipient_type' => 'trainer',
            'category' => 'pt',
            'calculation_type' => 'percentage',
            'value' => 50,
            'recurrence' => 'recurring',
            'commissionable_extra_amount' => 4000,
            'expected_commission_amount' => 2000,
            'status' => 'active',
        ]);

        $this->loginGymUser($owner);

        $this->get(route('web.gym.memberships.index', ['gym' => $gym->id, 'branch' => $branch->id]))
            ->assertOk()
            ->assertSee('action=renew#renew-membership', false)
            ->assertDontSee('action=freeze#pause-membership', false);

        $this->get(route('web.gym.memberships.show', [
            'gym' => $gym->id,
            'branch' => $branch->id,
            'membership' => $expiredMembership->id,
            'flow' => 'lifecycle',
            'action' => 'renew',
        ]))
            ->assertOk()
            ->assertSee('PT ₹4,000.00')
            ->assertSee('Previous cycle payable ₹5,000.00')
            ->assertSee('Monthly PT add-on')
            ->assertSee('1 recurring commission')
            ->assertSee('name="pt_custom_fee" value="4000"', false)
            ->assertDontSee('id="pause-membership"', false);

        $firstRenewStart = now()->toDateString();
        $firstRenewDue = now()->addDays(30)->toDateString();

        $response = $this->post(route('web.gym.memberships.renew', [
            'gym' => $gym->id,
            'branch' => $branch->id,
            'membership' => $expiredMembership->id,
        ]), [
            'start_date' => $firstRenewStart,
            'due_date' => $firstRenewDue,
            'custom_fee_enabled' => 1,
            'custom_fee_amount' => 1000,
            'discount_type' => 'none',
            'discount_amount' => 0,
            'pt_custom_fee' => 4000,
            'custom_fee_reason' => 'Monthly PT add-on',
            'amount_paid' => 5000,
            'initial_payment_mode' => 'upi',
        ]);

        $renewedWithPt = MemberMembership::query()->latest('id')->firstOrFail();
        $response->assertRedirect(route('web.gym.memberships.show', [
            'membership' => $renewedWithPt->id,
            'gym' => $gym->id,
            'branch' => $branch->id,
        ]));

        $this->assertSame(4000.0, (float) $renewedWithPt->pt_custom_fee);
        $this->assertSame(5000.0, (float) $renewedWithPt->final_payable_amount);
        $this->assertSame(5000.0, (float) $renewedWithPt->amount_paid);
        $this->assertSame('paid', $renewedWithPt->payment_status);
        $this->assertCount(1, $renewedWithPt->commissionAllocations);
        $this->assertGreaterThan(0, $renewedWithPt->customFeeAuditLogs()->count());

        $nextCycleStart = $renewedWithPt->expiry_date->copy()->addDay()->toDateString();
        $nextCycleDue = $renewedWithPt->expiry_date->copy()->addDays(31)->toDateString();

        $this->post(route('web.gym.memberships.renew', [
            'gym' => $gym->id,
            'branch' => $branch->id,
            'membership' => $renewedWithPt->id,
        ]), [
            'start_date' => $nextCycleStart,
            'due_date' => $nextCycleDue,
            'custom_fee_enabled' => 0,
            'discount_type' => 'none',
            'discount_amount' => 0,
            'pt_custom_fee' => 0,
            'amount_paid' => 1000,
            'initial_payment_mode' => 'cash',
        ])->assertRedirect();

        $renewedPlanOnly = MemberMembership::query()->latest('id')->firstOrFail();
        $this->assertNotSame($renewedWithPt->id, $renewedPlanOnly->id);
        $this->assertFalse((bool) $renewedPlanOnly->custom_fee_enabled);
        $this->assertSame(0.0, (float) $renewedPlanOnly->pt_custom_fee);
        $this->assertSame(1000.0, (float) $renewedPlanOnly->final_payable_amount);
        $this->assertCount(0, $renewedPlanOnly->commissionAllocations);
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
        ])->assertRedirect(route('web.gym.dashboard'));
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
