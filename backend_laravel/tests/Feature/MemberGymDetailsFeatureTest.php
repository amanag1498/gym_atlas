<?php

namespace Tests\Feature;

use App\Enums\RoleName;
use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\Facility;
use App\Models\Gym;
use App\Models\GymClosure;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MembershipPlan;
use App\Models\TrainerProfile;
use App\Models\User;
use Carbon\Carbon;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class MemberGymDetailsFeatureTest extends TestCase
{
    use RefreshDatabase;

    protected function tearDown(): void
    {
        Carbon::setTestNow();
        parent::tearDown();
    }

    public function test_enrolled_member_receives_live_status_occupancy_holidays_and_gym_details_even_when_unlisted(): void
    {
        $this->seed(PermissionSeeder::class);
        Carbon::setTestNow(Carbon::create(2026, 12, 8, 9, 30, 0, 'Asia/Kolkata'));

        $owner = $this->createUser(RoleName::GymOwner->value, 'owner-status@example.com');
        $member = $this->createUser(RoleName::Member->value, 'member-status@example.com');
        $otherActiveMember = $this->createUser(RoleName::Member->value, 'active-in-gym@example.com');
        $staleMember = $this->createUser(RoleName::Member->value, 'stale-in-gym@example.com');
        $trainer = $this->createUser(RoleName::Trainer->value, 'coach-status@example.com');

        // Unlisted private gym with fallback gym hours.
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id,
            'name' => 'Atlas Private Strength',
            'slug' => 'atlas-private-strength',
            'description' => 'Coaching-led barbell club.',
            'contact_number' => '+91 98765 43210',
            'instagram_profile' => '@atlasprivate',
            'address_line' => '21 Residency Road',
            'city' => 'Bengaluru',
            'state' => 'Karnataka',
            'country' => 'India',
            'pincode' => '560025',
            'latitude' => 12.9716,
            'longitude' => 77.5946,
            'timezone' => 'Asia/Kolkata',
            'opening_time' => '05:00',
            'closing_time' => '23:00',
            'weekly_off' => ['sunday'],
            'status' => 'active',
            'approval_status' => 'approved',
            'is_active' => true,
            'operational_access_enabled' => true,
            'public_listing_enabled' => false,
            'contact_visible' => false,
            'women_friendly' => true,
        ]);

        // Branch overrides gym hours with split shifts (currently open in morning slot).
        $branch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Indiranagar Studio',
            'slug' => 'indiranagar-studio',
            'address_line' => '100 Feet Road, HAL 2nd Stage',
            'city' => 'Bengaluru',
            'state' => 'Karnataka',
            'country' => 'India',
            'pincode' => '560038',
            'timezone' => 'UTC',
            'timings' => [
                'monday' => [['open' => '06:00', 'close' => '11:00'], ['open' => '16:00', 'close' => '22:00']],
                'tuesday' => [['open' => '06:00', 'close' => '11:00'], ['open' => '16:00', 'close' => '22:00']],
                'wednesday' => [['open' => '06:00', 'close' => '22:00']],
                'thursday' => [['open' => '06:00', 'close' => '22:00']],
                'friday' => [['open' => '06:00', 'close' => '22:00']],
                'saturday' => [['open' => '07:00', 'close' => '20:00']],
                'sunday' => [],
            ],
            'weekly_off' => ['sunday'],
            'status' => 'active',
            'is_active' => true,
        ]);

        $sauna = Facility::query()->create(['name' => 'Sauna', 'slug' => 'sauna']);
        $branch->facilities()->attach($sauna->id);

        TrainerProfile::query()->create([
            'user_id' => $trainer->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'bio' => 'Strength coach',
            'specializations' => ['Powerlifting'],
            'experience_years' => 6,
            'status' => 'active',
            'is_active' => true,
            'verification_status' => 'verified',
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Monthly Pro',
            'billing_type' => 'recurring',
            'billing_period' => 'month',
            'billing_interval_count' => 1,
            'duration_days' => 30,
            'plan_price' => 3000,
            'joining_fee' => 0,
            'status' => 'active',
        ]);

        $this->attachMember($member, $gym, $branch, $plan);
        $this->attachMember($otherActiveMember, $gym, $branch, $plan);
        $this->attachMember($staleMember, $gym, $branch, $plan);

        // Two members currently checked in within 2 hours; one checked in 3 hours ago (should be excluded by currentlyInGym); one already checked out.
        AttendanceLog::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'check_in_method' => 'manual',
            'check_in_date' => '2026-12-08',
            'checked_in_at' => Carbon::create(2026, 12, 8, 9, 0, 0, 'Asia/Kolkata'),
            'attendance_window_ends_at' => Carbon::create(2026, 12, 8, 11, 0, 0, 'Asia/Kolkata'),
            'status' => 'present',
        ]);
        AttendanceLog::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $otherActiveMember->id,
            'check_in_method' => 'manual',
            'check_in_date' => '2026-12-08',
            'checked_in_at' => Carbon::create(2026, 12, 8, 9, 10, 0, 'Asia/Kolkata'),
            'attendance_window_ends_at' => Carbon::create(2026, 12, 8, 11, 10, 0, 'Asia/Kolkata'),
            'status' => 'present',
        ]);
        AttendanceLog::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $staleMember->id,
            'check_in_method' => 'manual',
            'check_in_date' => '2026-12-08',
            'checked_in_at' => Carbon::create(2026, 12, 8, 6, 30, 0, 'Asia/Kolkata'),
            'attendance_window_ends_at' => Carbon::create(2026, 12, 8, 8, 30, 0, 'Asia/Kolkata'),
            'status' => 'present',
        ]);

        // Upcoming closure tomorrow (within 3 days for Home banner) and next week.
        GymClosure::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'closed_on' => '2026-12-09',
            'reason' => 'Floor resurfacing',
            'created_by_user_id' => $owner->id,
        ]);

        // 1) /member/context exposes status, count, busyness, and upcoming_closure.
        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/context')
            ->assertOk()
            ->assertJsonPath('data.gym_relationships.0.operating_status.state', 'open')
            ->assertJsonPath('data.gym_relationships.0.operating_status.is_open_now', true)
            ->assertJsonPath('data.gym_relationships.0.operating_status.timezone', 'Asia/Kolkata')
            ->assertJsonPath('data.gym_relationships.0.operating_status.next_change_at', '2026-12-08T10:15:00+05:30')
            ->assertJsonPath('data.gym_relationships.0.operating_status.detail', 'Closes at 11:00 AM')
            ->assertJsonPath('data.gym_relationships.0.live_occupancy.members_in_gym_count', 2)
            ->assertJsonPath('data.gym_relationships.0.live_occupancy.busyness_level', 'quiet')
            ->assertJsonPath('data.gym_relationships.0.live_occupancy.busyness_label', 'Quiet')
            ->assertJsonPath('data.gym_relationships.0.upcoming_closure.reason', 'Floor resurfacing');

        // 2) /member/membership exposes status & occupancy.
        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/membership')
            ->assertOk()
            ->assertJsonPath('data.operating_status.state', 'open')
            ->assertJsonPath('data.live_occupancy.members_in_gym_count', 2)
            ->assertJsonPath('data.upcoming_closure.reason', 'Floor resurfacing');

        // 3) Dedicated /member/gym works for private/unlisted gym & shows full schedule + facilities + trainers.
        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/gym')
            ->assertOk()
            ->assertJsonPath('data.gym.name', 'Atlas Private Strength')
            ->assertJsonPath('data.gym.contact_number', '+91 98765 43210')
            ->assertJsonPath('data.gym.facilities.0.name', 'Sauna')
            ->assertJsonPath('data.active_branch.name', 'Indiranagar Studio')
            ->assertJsonPath('data.operating_status.state', 'open')
            ->assertJsonPath('data.live_occupancy.members_in_gym_count', 2)
            ->assertJsonPath('data.live_occupancy.busyness_label', 'Quiet')
            ->assertJsonPath('data.upcoming_closures.0.reason', 'Floor resurfacing')
            ->assertJsonCount(7, 'data.weekly_schedule')
            ->assertJsonPath('data.trainers.0.name', $trainer->name);

        // 4) On closure date itself, operating_status flips to holiday and skips to next open day.
        Carbon::setTestNow(Carbon::create(2026, 12, 9, 10, 0, 0, 'Asia/Kolkata'));
        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/gym')
            ->assertOk()
            ->assertJsonPath('data.operating_status.state', 'holiday')
            ->assertJsonPath('data.operating_status.is_open_now', false)
            ->assertJsonPath('data.operating_status.closure_reason', 'Floor resurfacing');
    }

    public function test_unconfigured_hours_return_empty_weekly_schedule_and_non_default_timezone_counts_live_checkins(): void
    {
        $this->seed(PermissionSeeder::class);
        Carbon::setTestNow(Carbon::create(2026, 7, 15, 10, 0, 0, 'Asia/Kolkata'));

        $owner = $this->createUser(RoleName::GymOwner->value, 'owner-tz@example.com');
        $gym = Gym::query()->create([
            'name' => 'UTC Barbell Club',
            'slug' => 'utc-barbell-club',
            'owner_id' => $owner->id,
            'timezone' => 'UTC',
            'status' => 'active',
            'is_active' => true,
            'operational_access_enabled' => true,
            'listed_in_marketplace' => false,
            'timings' => null,
            'opening_time' => null,
            'closing_time' => null,
            'weekly_off' => [],
        ]);
        $branch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Central Branch',
            'slug' => 'central-branch',
            'timezone' => 'UTC',
            'is_active' => true,
            'timings' => null,
            'opening_time' => null,
            'closing_time' => null,
            'weekly_off' => [],
        ]);
        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Monthly',
            'billing_type' => 'recurring',
            'billing_period' => 'month',
            'billing_interval_count' => 1,
            'duration_days' => 30,
            'plan_price' => 3000,
            'joining_fee' => 0,
            'status' => 'active',
        ]);

        $member = $this->createUser(RoleName::Member->value, 'member-tz@example.com');
        $this->attachMember($member, $gym, $branch, $plan);

        AttendanceLog::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'check_in_method' => 'manual',
            'checked_in_at' => now()->subMinutes(20),
            'attendance_window_ends_at' => now()->addMinutes(100),
            'checked_out_at' => null,
        ]);

        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/gym')
            ->assertOk()
            ->assertJsonPath('data.operating_status.state', 'unconfigured')
            ->assertJsonPath('data.weekly_schedule', [])
            ->assertJsonPath('data.live_occupancy.members_in_gym_count', 1)
            ->assertJsonPath('data.live_occupancy.busyness_level', 'quiet');
    }

    public function test_independent_user_without_gym_gets_404_on_member_gym(): void
    {
        $this->seed(PermissionSeeder::class);
        $independent = $this->createUser(RoleName::Member->value, 'solo@example.com');

        $this->actingAs($independent, 'sanctum')
            ->getJson('/api/member/gym')
            ->assertNotFound();
    }

    private function createUser(string $role, string $email): User
    {
        $user = User::factory()->create([
            'name' => str($email)->before('@')->headline()->toString(),
            'email' => $email,
            'active_role' => $role,
            'is_active' => true,
        ]);
        $user->assignRole($role);

        return $user;
    }

    private function attachMember(User $member, Gym $gym, Branch $branch, MembershipPlan $plan): void
    {
        $member->gyms()->syncWithoutDetaching([$gym->id => [
            'branch_id' => $branch->id,
            'role_name' => RoleName::Member->value,
            'status' => 'active',
            'is_primary' => true,
        ]]);
        $member->branches()->syncWithoutDetaching([$branch->id => ['is_primary' => true]]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => 'active',
            'membership_expires_on' => now()->addDays(30)->toDateString(),
            'is_active' => true,
        ]);

        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'status' => 'active',
            'start_date' => now()->subDay()->toDateString(),
            'expiry_date' => now()->addDays(29)->toDateString(),
            'payment_status' => 'paid',
            'amount_paid' => 3000,
            'due_amount' => 0,
            'default_plan_price' => 3000,
            'default_joining_fee' => 0,
            'final_payable_amount' => 3000,
        ]);
    }
}
