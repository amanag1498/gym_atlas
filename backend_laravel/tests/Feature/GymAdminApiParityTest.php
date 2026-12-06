<?php

namespace Tests\Feature;

use App\Enums\RoleName;
use App\Models\AttendanceLog;
use App\Models\BiometricDevice;
use App\Models\BiometricDeviceEvent;
use App\Models\Branch;
use App\Models\City;
use App\Models\CommissionEarning;
use App\Models\Event;
use App\Models\Facility;
use App\Models\Gym;
use App\Models\GymLedgerEntry;
use App\Models\GymPlatformSubscription;
use App\Models\GymSelfEnrollmentLink;
use App\Models\GymSelfEnrollmentSubmission;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MembershipCommissionAllocation;
use App\Models\MembershipPlan;
use App\Models\PayrollStatement;
use App\Models\TrainerProfile;
use App\Models\User;
use App\Services\Attendance\AttendanceService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class GymAdminApiParityTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(PermissionSeeder::class);
    }

    public function test_context_returns_only_accessible_branches_and_dashboard_rejects_mixed_scope(): void
    {
        [$owner, $gym, $assigned, , $staff] = $this->createGymContext();
        $restricted = $assigned->replicate();
        $restricted->forceFill(['name' => 'Restricted Branch', 'slug' => 'restricted-branch'])->save();

        $this->actingAs($staff, 'sanctum')
            ->getJson('/api/gym/context')
            ->assertOk()
            ->assertJsonCount(1, 'data.gyms.0.branches')
            ->assertJsonPath('data.gyms.0.branches.0.id', $assigned->id)
            ->assertJsonCount(1, 'data.user.gyms.0.branches');

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/context')
            ->assertOk()
            ->assertJsonCount(2, 'data.gyms.0.branches');

        [, $otherGym, $otherBranch] = $this->createGymContext();
        $otherGym->update(['owner_user_id' => $owner->id]);
        $this->getJson('/api/gym/dashboard', [
            'X-Gym-Id' => (string) $gym->id,
            'X-Branch-Id' => (string) $otherBranch->id,
        ])->assertForbidden();
    }

    public function test_reports_and_audit_logs_follow_the_active_admin_role(): void
    {
        [, $gym, $branch, , $staff] = $this->createGymContext();
        $staff->assignRole(RoleName::BranchManager->value);
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];

        $this->actingAs($staff, 'sanctum')->getJson('/api/gym/reports', $headers)->assertForbidden();
        $this->getJson('/api/gym/audit-logs', $headers)->assertForbidden();

        $staff->forceFill(['active_role' => RoleName::BranchManager->value])->save();
        $this->getJson('/api/gym/reports', $headers)->assertOk();
        $this->getJson('/api/gym/audit-logs', $headers)->assertOk();
    }

    public function test_staff_attendance_access_matches_the_scope_permissions_returned_to_the_app(): void
    {
        [, $gym, $branch, , $staff, $member] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];
        $operation = [
            'member_id' => $member->id,
            'branch_id' => $branch->id,
            'requested_check_in_at' => now()->subDay()->toIso8601String(),
            'reason' => 'Verify front desk correction access',
        ];
        $this->actingAs($staff, 'sanctum')->getJson('/api/gym/attendance/today', $headers)->assertForbidden();
        $staff->givePermissionTo('attendance.view');
        $this->getJson('/api/gym/attendance/today', $headers)->assertOk();
        $this->postJson('/api/gym/attendance/corrections', $operation, $headers)->assertForbidden();

        $staff->branches()->updateExistingPivot($branch->id, [
            'custom_permissions' => json_encode(['manage_attendance']),
        ]);
        $staff->unsetRelation('branches');
        $this->getJson('/api/gym/context')
            ->assertOk()
            ->assertJsonPath("data.scope_permissions.{$gym->id}.branches.{$branch->id}.0", 'manage_attendance');
        $this->postJson('/api/gym/attendance/corrections', $operation, $headers)->assertCreated();
    }

    public function test_master_catalogs_and_gym_profile_women_flags(): void
    {
        [$owner, $gym] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        $activeCity = City::query()->create([
            'name' => 'Bengaluru',
            'state' => 'Karnataka',
            'country' => 'India',
            'is_active' => true,
        ]);
        City::query()->create([
            'name' => 'Inactive City',
            'state' => 'Nowhere',
            'country' => 'India',
            'is_active' => false,
        ]);

        $activeFacility = Facility::query()->create([
            'name' => 'Steam & Sauna',
            'slug' => 'steam-sauna',
            'status' => 'active',
            'is_active' => true,
        ]);
        Facility::query()->create([
            'name' => 'Retired Locker',
            'slug' => 'retired-locker',
            'status' => 'inactive',
            'is_active' => false,
        ]);

        $facilitiesResponse = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/facilities', $headers)
            ->assertOk();

        $facilityNames = collect($facilitiesResponse->json('data'))->pluck('name')->all();
        $this->assertContains('Steam & Sauna', $facilityNames);
        $this->assertNotContains('Retired Locker', $facilityNames);

        $citiesResponse = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/cities', $headers)
            ->assertOk();

        $cityNames = collect($citiesResponse->json('data'))->pluck('name')->all();
        $this->assertContains('Bengaluru', $cityNames);
        $this->assertNotContains('Inactive City', $cityNames);

        $this->actingAs($owner, 'sanctum')
            ->putJson('/api/gym/profile', [
                'name' => 'Parity Fitness Hub',
                'city_id' => $activeCity->id,
                'city' => $activeCity->name,
                'state' => $activeCity->state,
                'country' => $activeCity->country,
                'facility_ids' => [$activeFacility->id],
                'women_friendly' => true,
                'women_only' => true,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.name', 'Parity Fitness Hub')
            ->assertJsonPath('data.women_friendly', true)
            ->assertJsonPath('data.women_only', true);

        $this->assertDatabaseHas('gyms', [
            'id' => $gym->id,
            'women_friendly' => true,
            'women_only' => true,
        ]);

        $this->actingAs($owner, 'sanctum')
            ->putJson('/api/gym/profile', [
                'name' => 'Parity Fitness Hub',
                'city_id' => $activeCity->id,
                'city' => $activeCity->name,
                'women_friendly' => true,
                'women_only' => false,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.women_friendly', true)
            ->assertJsonPath('data.women_only', false);
    }

    public function test_self_enrollment_qr_management_endpoints(): void
    {
        [$owner, $gym, $branch, , , $member] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        $this->assertSame(0, GymSelfEnrollmentLink::query()->where('gym_id', $gym->id)->count());

        $indexResponse = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/self-enrollment', $headers)
            ->assertOk()
            ->assertJsonStructure([
                'data' => [
                    'links',
                    'submissions',
                ],
            ]);

        $links = collect($indexResponse->json('data.links'));
        $this->assertGreaterThanOrEqual(1, $links->count());

        $branchLink = $links->firstWhere('branch_id', $branch->id) ?? $links->first();
        $linkId = (int) $branchLink['id'];
        $originalToken = (string) $branchLink['token'];

        GymSelfEnrollmentSubmission::query()->create([
            'gym_self_enrollment_link_id' => $linkId,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'user_id' => $member->id,
            'submitted_name' => $member->name,
            'submitted_email' => $member->email,
            'submitted_phone' => '+91 9876543210',
            'outcome' => 'enrolled',
            'source' => 'web',
            'consented_at' => now(),
        ]);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/self-enrollment', $headers)
            ->assertOk()
            ->assertJsonPath('data.submissions.0.user_id', $member->id)
            ->assertJsonPath('data.submissions.0.outcome', 'enrolled');

        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/self-enrollment/{$linkId}/toggle", [], $headers)
            ->assertOk()
            ->assertJsonPath('data.is_active', false);

        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/self-enrollment/{$linkId}/toggle", [], $headers)
            ->assertOk()
            ->assertJsonPath('data.is_active', true);

        $rotateResponse = $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/self-enrollment/{$linkId}/rotate", [], $headers)
            ->assertOk();

        $rotatedToken = (string) $rotateResponse->json('data.token');
        $this->assertNotSame($originalToken, $rotatedToken);
        $this->assertNotEmpty($rotateResponse->json('data.rotated_at'));

        $qrInline = $this->actingAs($owner, 'sanctum')
            ->get("/api/gym/self-enrollment/{$linkId}/qr.svg", $headers)
            ->assertOk()
            ->assertHeader('Content-Type', 'image/svg+xml');
        $this->assertStringContainsString('<svg', $qrInline->getContent());

        $qrDownload = $this->actingAs($owner, 'sanctum')
            ->get("/api/gym/self-enrollment/{$linkId}/qr.svg?download=1", $headers)
            ->assertOk()
            ->assertHeader('Content-Type', 'image/svg+xml');
        $this->assertStringContainsString('attachment;', (string) $qrDownload->headers->get('Content-Disposition'));
        $this->assertStringContainsString($gym->name, $qrDownload->getContent());
    }

    public function test_compensation_commissions_payroll_and_membership_commission_split(): void
    {
        [$owner, $gym, $branch, $trainer, $staff, $member, $plan] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        $recipientsResponse = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/compensation/recipients', $headers)
            ->assertOk();

        $recipientIds = collect($recipientsResponse->json('data'))->pluck('id')->all();
        $this->assertContains($trainer->id, $recipientIds);
        $this->assertContains($staff->id, $recipientIds);
        $this->assertNotContains($owner->id, $recipientIds);

        // POST /api/gym/member-memberships with pt_custom_fee + commissions[]
        $storeResponse = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/member-memberships', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'member_id' => $member->id,
                'membership_plan_id' => $plan->id,
                'start_date' => now()->toDateString(),
                'joining_fee_waived' => true,
                'pt_custom_fee' => 3500,
                'amount_paid' => 5000,
                'initial_payment_mode' => 'upi',
                'paid_at' => now()->toDateString(),
                'commissions' => [
                    [
                        'recipient_user_id' => $trainer->id,
                        'recipient_type' => 'trainer',
                        'category' => 'pt',
                        'calculation_type' => 'percentage',
                        'value' => 50,
                        'recurrence' => 'recurring',
                    ],
                    [
                        'recipient_user_id' => $staff->id,
                        'recipient_type' => 'staff',
                        'category' => 'sales',
                        'calculation_type' => 'fixed',
                        'value' => 350,
                        'recurrence' => 'one_time',
                    ],
                ],
            ], $headers)
            ->assertCreated();

        $membershipId = (int) $storeResponse->json('data.id');
        $this->assertGreaterThan(0, $membershipId);

        // Verify MembershipCommissionAllocation rows WERE persisted (no silent data loss!)
        $this->assertSame(
            2,
            MembershipCommissionAllocation::query()
                ->where('member_membership_id', $membershipId)
                ->where('status', 'active')
                ->count()
        );
        $this->assertCount(2, $storeResponse->json('data.commission_allocations'));

        // Verify GET /api/gym/member-memberships/{id} returns commission_allocations
        $this->actingAs($owner, 'sanctum')
            ->getJson("/api/gym/member-memberships/{$membershipId}", $headers)
            ->assertOk()
            ->assertJsonCount(2, 'data.commission_allocations')
            ->assertJsonCount(2, 'data.member_membership.commission_allocations');

        // Verify PUT /api/gym/member-memberships/{id}/commissions updates split
        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/member-memberships/{$membershipId}/commissions", [
                'commissions' => [
                    [
                        'recipient_user_id' => $trainer->id,
                        'recipient_type' => 'trainer',
                        'category' => 'pt',
                        'calculation_type' => 'percentage',
                        'value' => 60,
                        'recurrence' => 'recurring',
                    ],
                ],
            ], $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data.commission_allocations')
            ->assertJsonPath('data.commission_allocations.0.recipient_user_id', $trainer->id)
            ->assertJsonPath('data.commission_allocations.0.value', '60.00');

        // Create a second member + unpaid membership with commissions, then record payment so earned commission is generated cleanly in this month
        $secondMember = $this->createMemberForGym($gym, $branch);
        $secondMembershipResp = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/member-memberships', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'member_id' => $secondMember->id,
                'membership_plan_id' => $plan->id,
                'start_date' => now()->toDateString(),
                'joining_fee_waived' => true,
                'pt_custom_fee' => 2000,
                'amount_paid' => 0,
                'commissions' => [
                    [
                        'recipient_user_id' => $trainer->id,
                        'recipient_type' => 'trainer',
                        'category' => 'pt',
                        'calculation_type' => 'percentage',
                        'value' => 50,
                        'recurrence' => 'recurring',
                    ],
                ],
            ], $headers)
            ->assertCreated();

        $secondMembershipId = (int) $secondMembershipResp->json('data.id');
        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/member-memberships/{$secondMembershipId}/payments", [
                'amount' => 3500,
                'payment_mode' => 'cash',
                'paid_at' => now()->toDateTimeString(),
            ], $headers)
            ->assertCreated();

        $earnedForTrainer = (float) CommissionEarning::query()
            ->where('gym_id', $gym->id)
            ->where('recipient_user_id', $trainer->id)
            ->where('status', 'earned')
            ->sum('amount');
        $this->assertGreaterThan(0, $earnedForTrainer);

        // Save compensation profile
        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/compensation/profiles', [
                'user_id' => $trainer->id,
                'branch_id' => $branch->id,
                'monthly_salary' => 12000,
                'payout_day' => 5,
                'is_active' => true,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.user_id', $trainer->id)
            ->assertJsonPath('data.monthly_salary', 12000);

        $month = now()->format('Y-m');

        // Generate monthly payroll statements
        $generateResponse = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/compensation/generate', [
                'month' => $month,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.month', $month);

        $this->assertGreaterThanOrEqual(1, (int) $generateResponse->json('data.generated_count'));

        // Workspace index
        $this->actingAs($owner, 'sanctum')
            ->getJson("/api/gym/compensation?month={$month}", $headers)
            ->assertOk()
            ->assertJsonPath('data.month', $month)
            ->assertJsonPath('data.overview.active_profiles', 1)
            ->assertJsonStructure([
                'data' => [
                    'overview',
                    'profiles',
                    'statements',
                    'earnings',
                    'team_members',
                ],
            ]);

        $statement = PayrollStatement::query()
            ->where('gym_id', $gym->id)
            ->where('user_id', $trainer->id)
            ->firstOrFail();

        // Show statement
        $this->actingAs($owner, 'sanctum')
            ->getJson("/api/gym/compensation/statements/{$statement->id}", $headers)
            ->assertOk()
            ->assertJsonPath('data.statement.id', $statement->id)
            ->assertJsonStructure([
                'data' => [
                    'statement',
                    'payments',
                    'earnings',
                    'can_manage',
                ],
            ]);

        // Pay statement -> verify GymLedgerEntry outflow created
        $payableAmount = (float) $statement->net_payable_amount;
        $payResponse = $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/compensation/statements/{$statement->id}/pay", [
                'amount' => $payableAmount,
                'payment_mode' => 'bank',
                'reference' => 'NEFT-PARITY-001',
                'paid_at' => now()->toDateTimeString(),
                'notes' => 'Monthly payout settled',
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.statement.status', 'paid');

        $ledgerEntryId = (int) $payResponse->json('data.payment.gym_ledger_entry_id');
        $this->assertGreaterThan(0, $ledgerEntryId);

        $ledgerEntry = GymLedgerEntry::query()->findOrFail($ledgerEntryId);
        $this->assertSame('outflow', $ledgerEntry->direction);
        $this->assertSame('payroll', $ledgerEntry->category);
        $this->assertEquals($payableAmount, (float) $ledgerEntry->amount);
    }

    public function test_finance_ledger_entries_filters_summary_and_csv_export(): void
    {
        [$owner, $gym, $branch] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/payments/ledger-entries', [
                'branch_id' => $branch->id,
                'entry_type' => 'other_income',
                'category' => 'supplements',
                'title' => 'Whey Protein Retail Sale',
                'amount' => 2500,
                'payment_mode' => 'upi',
                'reference' => 'SUPP-101',
                'occurred_at' => now()->subHour()->toDateTimeString(),
            ], $headers)
            ->assertCreated();

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/payments/ledger-entries', [
                'branch_id' => $branch->id,
                'entry_type' => 'expense',
                'category' => 'utilities',
                'title' => 'Electricity Bill',
                'amount' => 900,
                'payment_mode' => 'bank',
                'reference' => 'ELEC-202',
                'occurred_at' => now()->toDateTimeString(),
            ], $headers)
            ->assertCreated();

        $ledgerResponse = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/payments/ledger-entries', $headers)
            ->assertOk()
            ->assertJsonPath('meta.summary.inflow', 2500)
            ->assertJsonPath('meta.summary.outflow', 900)
            ->assertJsonPath('meta.summary.net', 1600)
            ->assertJsonPath('meta.summary.closing_balance', 1600)
            ->assertJsonPath('meta.summary.manual_entries', 2);

        $this->assertCount(2, $ledgerResponse->json('data'));
        $this->assertSame($owner->name, $ledgerResponse->json('data.0.creator.name'));

        // Verify filtering
        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/payments/ledger-entries?direction=outflow&search=Electricity', $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.title', 'Electricity Bill');

        // CSV Export
        $exportResponse = $this->actingAs($owner, 'sanctum')
            ->get('/api/gym/payments/ledger-entries/export', $headers)
            ->assertOk();

        $this->assertStringContainsString('text/csv', (string) $exportResponse->headers->get('Content-Type'));
        $csvContent = $exportResponse->streamedContent();
        $this->assertStringContainsString('Date,Type,Direction,Category,Title,Amount,Status,Branch,Reference,"Recorded By"', $csvContent);
        $this->assertStringContainsString('Electricity Bill', $csvContent);
        $this->assertStringContainsString('Whey Protein Retail Sale', $csvContent);
    }

    public function test_staff_destroy_eligible_users_and_member_csv_import_export(): void
    {
        [$owner, $gym, $branch, $trainer, $staff, , $plan] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        // DELETE /api/gym/staff/{staff} removes staff cleanly without 500 error
        $this->actingAs($owner, 'sanctum')
            ->deleteJson("/api/gym/staff/{$staff->id}", [], $headers)
            ->assertOk();

        $this->assertFalse($staff->fresh()->gyms()->where('gyms.id', $gym->id)->exists());

        // Eligible users endpoints
        $outsideStaffCandidate = User::factory()->create([
            'name' => 'Candidate Receptionist',
            'email' => 'candidate-staff@example.com',
            'is_active' => true,
        ]);

        $outsideTrainerCandidate = $this->roleUser(RoleName::Trainer->value, [
            'name' => 'Candidate Coach',
            'email' => 'candidate-trainer@example.com',
        ]);
        TrainerProfile::query()->create([
            'user_id' => $outsideTrainerCandidate->id,
            'gym_id' => null,
            'branch_id' => null,
            'status' => 'active',
            'is_active' => true,
        ]);

        $outsideMemberCandidate = $this->roleUser(RoleName::Member->value, [
            'name' => 'Candidate Athlete',
            'email' => 'candidate-member@example.com',
        ]);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/staff/eligible-users?q=candidate-staff', $headers)
            ->assertOk()
            ->assertJsonFragment(['id' => $outsideStaffCandidate->id, 'email' => 'candidate-staff@example.com']);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/trainers/eligible-users?q=candidate-trainer@example.com', $headers)
            ->assertOk()
            ->assertJsonFragment(['id' => $outsideTrainerCandidate->id, 'email' => 'candidate-trainer@example.com']);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/members/eligible-users?q=candidate-member@example.com', $headers)
            ->assertOk()
            ->assertJsonFragment(['id' => $outsideMemberCandidate->id, 'email' => 'candidate-member@example.com']);

        // Member CSV Import Preview -> Import -> Export
        $today = now()->toDateString();
        $csvText = implode("\n", [
            'name,email,phone,gender,goal,branch,membership_plan,start_date,trainer',
            "ImportedCSV Member,csv-imported@example.com,+919988776655,female,Strength,{$branch->name},{$plan->name},{$today},{$trainer->email}",
        ]);

        $previewResponse = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/members/import/preview', [
                'csv_text' => $csvText,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.summary.total', 1)
            ->assertJsonPath('data.summary.ready', 1);

        $previewToken = (string) $previewResponse->json('data.preview_token');
        $this->assertNotEmpty($previewToken);

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/members/import', [
                'preview_token' => $previewToken,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.imported_count', 1)
            ->assertJsonPath('data.membership_count', 1)
            ->assertJsonPath('data.skipped_count', 0);

        $importedUser = User::query()->where('email', 'csv-imported@example.com')->firstOrFail();
        $this->assertDatabaseHas('member_profiles', [
            'user_id' => $importedUser->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'assigned_trainer_user_id' => $trainer->id,
        ]);
        $this->assertDatabaseHas('member_memberships', [
            'member_id' => $importedUser->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_plan_id' => $plan->id,
        ]);

        $exportResponse = $this->actingAs($owner, 'sanctum')
            ->get('/api/gym/members/export', $headers)
            ->assertOk();

        $this->assertStringContainsString('text/csv', (string) $exportResponse->headers->get('Content-Type'));
        $membersCsv = $exportResponse->streamedContent();
        $this->assertStringContainsString('csv-imported@example.com', $membersCsv);
        $this->assertStringContainsString($plan->name, $membersCsv);
    }

    public function test_attendance_checkout_corrections_and_biometric_event_resolve(): void
    {
        [$owner, $gym, $branch, , , $member, $plan] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(5)->toDateString(),
            'expiry_date' => now()->addDays(25)->toDateString(),
            'status' => 'active',
            'default_plan_price' => $plan->plan_price,
            'final_payable_amount' => $plan->plan_price,
            'amount_paid' => $plan->plan_price,
            'due_amount' => 0,
            'payment_status' => 'paid',
        ]);

        /** @var AttendanceLog $log */
        $log = app(AttendanceService::class)->recordManualCheckIn($gym, $branch, $member, $owner);

        // Submit two correction requests (one to approve, one to reject)
        $correction1Resp = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/attendance/corrections', [
                'branch_id' => $branch->id,
                'member_id' => $member->id,
                'requested_check_in_at' => now()->subDays(2)->setTime(9, 30)->toIso8601String(),
                'reason' => 'Member forgot phone at reception two days ago',
            ], $headers)
            ->assertCreated();

        $correction2Resp = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/attendance/corrections', [
                'branch_id' => $branch->id,
                'member_id' => $member->id,
                'requested_check_in_at' => now()->subDays(3)->setTime(18, 0)->toIso8601String(),
                'reason' => 'Duplicate request submitted in error',
            ], $headers)
            ->assertCreated();

        $correction1Id = (int) $correction1Resp->json('data.id');
        $correction2Id = (int) $correction2Resp->json('data.id');

        // GET /api/gym/attendance/today includes meta.current_presence & meta.pending_corrections_count
        $todayResponse = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/attendance/today', $headers)
            ->assertOk()
            ->assertJsonPath('meta.pending_corrections_count', 2);

        $presenceIds = collect($todayResponse->json('meta.current_presence'))->pluck('id')->all();
        $this->assertContains($log->id, $presenceIds);

        // POST /api/gym/attendance/{log}/checkout
        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/attendance/{$log->id}/checkout", [], $headers)
            ->assertOk();

        $this->assertNotNull($log->fresh()->checked_out_at);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/attendance/today', $headers)
            ->assertOk()
            ->assertJsonCount(0, 'meta.current_presence');

        // GET /api/gym/attendance/corrections, approve & reject
        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/attendance/corrections', $headers)
            ->assertOk()
            ->assertJsonCount(2, 'data');

        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/attendance/corrections/{$correction1Id}/approve", [
                'notes' => 'Verified on CCTV',
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'approved');

        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/attendance/corrections/{$correction2Id}/reject", [
                'notes' => 'Duplicate entry',
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'rejected');

        // Biometric devices recent_events & unmatched event resolution
        $biometricMember = $this->createMemberForGym($gym, $branch);
        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $biometricMember->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(5)->toDateString(),
            'expiry_date' => now()->addDays(25)->toDateString(),
            'status' => 'active',
            'default_plan_price' => $plan->plan_price,
            'final_payable_amount' => $plan->plan_price,
            'amount_paid' => $plan->plan_price,
            'due_amount' => 0,
            'payment_status' => 'paid',
        ]);

        $device = BiometricDevice::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'created_by_user_id' => $owner->id,
            'uuid' => (string) Str::uuid(),
            'name' => 'Front Desk Turnstile',
            'vendor' => 'eSSL',
            'model' => 'X990',
            'adapter_key' => 'essl_adms',
            'connection_method' => 'direct_push',
            'modalities' => ['fingerprint'],
            'secret_hash' => hash('sha256', 'test-secret'),
            'status' => 'online',
            'is_active' => true,
            'last_seen_at' => now(),
        ]);

        $unmatchedEvent = BiometricDeviceEvent::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'biometric_device_id' => $device->id,
            'vendor_event_id' => 'EVT-9001',
            'payload_hash' => hash('sha256', 'EVT-9001'),
            'external_user_id' => 'BIO-USER-77',
            'event_type' => 'check_in',
            'modality' => 'fingerprint',
            'direction' => 'in',
            'occurred_at_device' => now()->subMinutes(5),
            'received_at' => now()->subMinutes(5),
            'normalized_payload' => ['external_user_id' => 'BIO-USER-77'],
            'status' => 'unmatched',
            'attempts' => 1,
            'error_message' => 'No member is mapped to this device user ID.',
        ]);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/biometric-devices', $headers)
            ->assertOk()
            ->assertJsonPath('data.recent_events.0.id', $unmatchedEvent->id)
            ->assertJsonPath('data.recent_events.0.status', 'unmatched');

        $resolveResp = $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/biometric-events/{$unmatchedEvent->id}/resolve", [
                'member_id' => $biometricMember->id,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'accepted')
            ->assertJsonPath('data.member.id', $biometricMember->id);

        $this->assertNotNull($resolveResp->json('data.attendance_log_id'));
        $this->assertDatabaseHas('biometric_member_links', [
            'biometric_device_id' => $device->id,
            'external_user_id' => 'BIO-USER-77',
            'status' => 'enrolled',
        ]);
    }

    public function test_rewards_reports_and_events_parity_endpoints(): void
    {
        config()->set('rewards.enabled', true);
        config()->set('rewards.gym_default_enabled', true);
        config()->set('rewards.launch_at', '2026-01-01 00:00:00');

        [$owner, $gym, $branch, , , $member, $plan] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->subDays(5)->toDateString(),
            'expiry_date' => now()->addDays(25)->toDateString(),
            'status' => 'active',
            'default_plan_price' => $plan->plan_price,
            'final_payable_amount' => $plan->plan_price,
            'amount_paid' => $plan->plan_price,
            'due_amount' => 0,
            'payment_status' => 'paid',
        ]);

        // Set weekly_off to ['sunday'] then clear with weekly_off: [] (verify 200 OK, not 422!)
        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/rewards/branches/{$branch->id}/weekly-off", [
                'weekly_off' => ['sunday'],
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.weekly_off', ['sunday']);

        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/rewards/branches/{$branch->id}/weekly-off", [
                'weekly_off' => [],
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.weekly_off', []);

        $this->assertSame([], $branch->fresh()->weekly_off);

        // Award points so overview & ledger have reward activity
        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/rewards/awards', [
                'member_id' => $member->id,
                'points' => 30,
                'achievement_type' => 'milestone',
                'reason' => 'Consistent strength milestone',
                'reference' => (string) Str::uuid(),
            ], $headers)
            ->assertOk();

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/rewards/overview', $headers)
            ->assertOk()
            ->assertJsonPath('data.summary.active_members', 1)
            ->assertJsonPath('data.summary.gym_points', 30)
            ->assertJsonPath('data.summary.owner_awards', 1)
            ->assertJsonStructure([
                'data' => [
                    'summary' => ['active_members', 'gym_points', 'owner_awards', 'referrals'],
                    'leaderboard',
                    'conversions',
                ],
            ]);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/rewards/ledger', $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.member_id', $member->id)
            ->assertJsonPath('data.0.gym_points', 30)
            ->assertJsonPath('data.0.reversed', false);

        // Reports parity: inactive-members & branch-comparison (with filter_options)
        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/reports/inactive-members', $headers)
            ->assertOk()
            ->assertJsonStructure([
                'data' => [
                    'report_key',
                    'summary_cards',
                    'columns',
                    'rows',
                    'filter_options',
                ],
            ]);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/reports/branch-comparison', $headers)
            ->assertOk()
            ->assertJsonStructure([
                'data' => [
                    'report_key',
                    'summary_cards',
                    'columns',
                    'rows',
                    'filter_options',
                ],
            ]);

        // Events parity: GET /api/gym/events/{event} & GET /api/gym/events/{event}/qr.svg
        $event = Event::query()->create([
            'scope' => 'gym',
            'booking_audience' => 'anyone',
            'app_visibility' => 'hosting_gym',
            'public_booking_enabled' => true,
            'public_token' => (string) Str::uuid(),
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'created_by_user_id' => $owner->id,
            'title' => 'Saturday Hyrox Simulation',
            'category' => 'competition',
            'description' => 'Open community conditioning challenge.',
            'starts_at' => now()->addDays(7),
            'ends_at' => now()->addDays(7)->addHours(2),
            'timezone' => 'Asia/Kolkata',
            'capacity' => 40,
            'waitlist_enabled' => true,
            'pricing_type' => 'free',
            'price_amount' => 0,
            'currency' => 'INR',
            'location_name' => $branch->name,
            'status' => 'published',
            'published_at' => now(),
        ]);

        $eventShow = $this->actingAs($owner, 'sanctum')
            ->getJson("/api/gym/events/{$event->id}", $headers)
            ->assertOk()
            ->assertJsonPath('data.id', $event->id)
            ->assertJsonPath('data.confirmed_bookings_count', 0)
            ->assertJsonPath('data.waitlisted_bookings_count', 0)
            ->assertJsonPath('data.attended_bookings_count', 0);

        $this->assertNotEmpty($eventShow->json('data.public_url'));
        $this->assertNotEmpty($eventShow->json('data.qr_svg_url'));
        $this->assertNotEmpty($eventShow->json('data.poster_svg_url'));

        $eventQr = $this->actingAs($owner, 'sanctum')
            ->get("/api/gym/events/{$event->id}/qr.svg", $headers)
            ->assertOk()
            ->assertHeader('Content-Type', 'image/svg+xml');
        $this->assertStringContainsString('<svg', $eventQr->getContent());

        $eventPoster = $this->actingAs($owner, 'sanctum')
            ->get("/api/gym/events/{$event->id}/qr.svg?download=1", $headers)
            ->assertOk()
            ->assertHeader('Content-Type', 'image/svg+xml');
        $this->assertStringContainsString('attachment;', (string) $eventPoster->headers->get('Content-Disposition'));
    }

    public function test_admin_api_contract_and_permission_gaps_closed(): void
    {
        [$owner, $gym, $branch, $trainer, $staff, $member] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        // 1. Grant custom_permissions to gym_staff via staff endpoint & verify GET/PUT /api/gym/staff + /api/public/me
        $staffUpdateInitial = $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/staff/{$staff->id}", [
                'name' => $staff->name,
                'email' => $staff->email,
                'role' => RoleName::GymStaff->value,
                'branch_ids' => [$branch->id],
                'custom_permissions' => ['manage_attendance', 'view_billing', 'manage_staff'],
            ], $headers)
            ->assertOk();

        $this->assertNotEmpty($staffUpdateInitial->json('data.staff_assignments'));
        $this->assertContains('manage_attendance', $staffUpdateInitial->json('data.staff_assignments.0.custom_permissions'));
        $this->assertContains('manage_attendance', $staffUpdateInitial->json('data.permissions'));

        // GET /api/gym/staff includes staff_assignments & custom_permissions
        $staffIndex = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/staff', $headers)
            ->assertOk();
        $listedStaff = collect($staffIndex->json('data'))->firstWhere('id', $staff->id);
        $this->assertNotNull($listedStaff);
        $this->assertNotEmpty($listedStaff['staff_assignments']);
        $this->assertContains('view_billing', $listedStaff['staff_assignments'][0]['custom_permissions']);

        // PUT /api/gym/staff/{id} without custom_permissions preserves existing custom_permissions & staff_assignments
        $staffUpdatePreserved = $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/staff/{$staff->id}", [
                'name' => 'Updated Desk Staff',
                'email' => $staff->email,
                'role' => RoleName::GymStaff->value,
                'branch_ids' => [$branch->id],
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.name', 'Updated Desk Staff');

        $this->assertContains('manage_attendance', $staffUpdatePreserved->json('data.staff_assignments.0.custom_permissions'));
        $this->assertContains('view_billing', $staffUpdatePreserved->json('data.staff_assignments.0.custom_permissions'));

        // /api/public/me returns merged custom_permissions + staff_assignments for gym_staff
        $meResponse = $this->actingAs($staff->fresh(), 'sanctum')
            ->getJson('/api/public/me')
            ->assertOk();
        $this->assertContains('manage_attendance', $meResponse->json('data.permissions'));
        $this->assertContains('view_billing', $meResponse->json('data.permissions'));
        $this->assertContains('manage_staff', $meResponse->json('data.permissions'));
        $this->assertNotEmpty($meResponse->json('data.staff_assignments'));

        // Staff with view_billing + X-Gym-Id header (no ?gym_id query) can view payments & dues; manage_staff can view settings
        $this->actingAs($staff->fresh(), 'sanctum')
            ->getJson('/api/gym/payments', $headers)
            ->assertOk();
        $this->actingAs($staff->fresh(), 'sanctum')
            ->getJson('/api/gym/dues', $headers)
            ->assertOk();
        $this->actingAs($staff->fresh(), 'sanctum')
            ->getJson('/api/gym/settings', $headers)
            ->assertOk();

        // 2. GET /api/gym/trainers/{id} returns trainer_profile + assigned_members (in data & meta)
        $trainerShow = $this->actingAs($owner, 'sanctum')
            ->getJson("/api/gym/trainers/{$trainer->id}", $headers)
            ->assertOk()
            ->assertJsonPath('data.trainer_profile.gym_id', $gym->id)
            ->assertJsonPath('data.assigned_members_count', 1)
            ->assertJsonPath('data.assigned_members.0.id', $member->id)
            ->assertJsonPath('meta.assigned_members_count', 1)
            ->assertJsonPath('meta.assigned_members.0.id', $member->id);
        $this->assertSame($member->email, $trainerShow->json('data.assigned_members.0.email'));

        // 3. PUT /api/gym/membership-plans/{id} preserves billing_period, billing_type, billing_interval_count
        $createdPlanResp = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/membership-plans', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'name' => 'Quarterly Strength Plan',
                'billing_type' => 'paid',
                'billing_period' => 'quarter',
                'billing_interval_count' => 1,
                'duration_days' => 90,
                'plan_price' => 4200,
                'joining_fee' => 300,
                'pt_included' => false,
                'status' => 'active',
            ], $headers)
            ->assertCreated()
            ->assertJsonPath('data.billing_period', 'quarter');

        $quarterlyPlanId = (int) $createdPlanResp->json('data.id');

        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/membership-plans/{$quarterlyPlanId}", [
                'name' => 'Quarterly Strength Pro',
                'plan_price' => 4500,
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.name', 'Quarterly Strength Pro')
            ->assertJsonPath('data.billing_period', 'quarter')
            ->assertJsonPath('data.billing_type', 'paid')
            ->assertJsonPath('data.billing_interval_count', 1)
            ->assertJsonPath('data.duration_days', 90);

        // 4. Member current_membership_id, dues exclude_overdue=1, and custom-fees latest_custom_fee_audit_log
        $membershipResp = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/member-memberships', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'member_id' => $member->id,
                'membership_plan_id' => $quarterlyPlanId,
                'start_date' => now()->toDateString(),
                'due_date' => now()->addDays(5)->toDateString(),
                'custom_fee_enabled' => true,
                'custom_fee_amount' => 4000,
                'custom_fee_reason' => 'Early bird discount',
                'amount_paid' => 1500,
                'initial_payment_mode' => 'upi',
                'paid_at' => now()->toDateString(),
            ], $headers)
            ->assertCreated();

        $activeMembershipId = (int) $membershipResp->json('data.id');

        $membersIndex = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/members', $headers)
            ->assertOk();
        $listedMember = collect($membersIndex->json('data'))->firstWhere('id', $member->id);
        $this->assertSame($activeMembershipId, $listedMember['current_membership_id']);

        $customFeesIndex = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/custom-fees', $headers)
            ->assertOk();
        $customFeeItem = collect($customFeesIndex->json('data'))->firstWhere('id', $activeMembershipId);
        $this->assertNotNull($customFeeItem);
        $this->assertSame($owner->name, $customFeeItem['latest_custom_fee_audit_log']['changer']['name'] ?? null);

        // Create an overdue membership for another member and verify exclude_overdue=1
        $overdueMember = $this->createMemberForGym($gym, $branch);
        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $overdueMember->id,
            'membership_plan_id' => $quarterlyPlanId,
            'start_date' => now()->subDays(20)->toDateString(),
            'expiry_date' => now()->addDays(70)->toDateString(),
            'status' => 'active',
            'default_plan_price' => 4500,
            'final_payable_amount' => 4500,
            'amount_paid' => 0,
            'due_amount' => 4500,
            'due_date' => now()->subDays(2)->toDateString(),
            'payment_status' => 'overdue',
        ]);

        $pendingOnlyDues = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/dues?exclude_overdue=1', $headers)
            ->assertOk();
        $dueIds = collect($pendingOnlyDues->json('data'))->pluck('id')->all();
        $this->assertContains($activeMembershipId, $dueIds);
        $this->assertCount(1, $dueIds);

        // Ledger entry_type=membership_payment alias
        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/payments/ledger-entries?entry_type=membership_payment', $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data');

        // 5. GET /api/gym/dashboard returns 30-day charts.collections and charts.attendance
        $dashboardResp = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/dashboard', $headers)
            ->assertOk()
            ->assertJsonCount(30, 'data.charts.collections')
            ->assertJsonCount(30, 'data.charts.attendance');
        $this->assertArrayHasKey('date', $dashboardResp->json('data.charts.collections.0'));
        $this->assertArrayHasKey('value', $dashboardResp->json('data.charts.collections.0'));

        // 6. GET /api/gym/reports/attendance returns human-readable checked_in_by name instead of raw ID
        app(AttendanceService::class)->recordManualCheckIn($gym, $branch, $member, $owner);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/attendance?member_search='.urlencode($member->email), $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data');

        $attendanceReport = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/reports/attendance', $headers)
            ->assertOk();

        $firstRow = $attendanceReport->json('data.rows.0');
        $this->assertIsArray($firstRow);
        $this->assertSame($owner->name, $firstRow[4]);

        // Custom-fees report also returns human-readable changer name instead of raw ID
        $customFeeReport = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/reports/custom-fees', $headers)
            ->assertOk();
        $this->assertSame($owner->name, $customFeeReport->json('data.rows.0.5'));

        // Announcements resource includes status, read_recipients_count, branch, creator
        $announcementStore = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/announcements', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'audience_type' => 'branch_specific',
                'title' => 'Holiday Hours Notice',
                'message' => 'Main Branch closes at 8 PM on Sunday.',
            ], $headers)
            ->assertCreated()
            ->assertJsonPath('data.status', 'sent')
            ->assertJsonPath('data.read_recipients_count', 0)
            ->assertJsonPath('data.branch.id', $branch->id)
            ->assertJsonPath('data.creator.name', $owner->name);

        $this->assertNotEmpty($announcementStore->json('data.id'));

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/announcements', $headers)
            ->assertOk()
            ->assertJsonPath('data.0.status', 'sent')
            ->assertJsonPath('data.0.branch.name', $branch->name)
            ->assertJsonPath('data.0.creator.name', $owner->name);

        // Reminders search filter & Audit log sanitized context
        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/scheduled-reminders?search='.urlencode($member->name), $headers)
            ->assertOk();

        $auditLogsResp = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/audit-logs', $headers)
            ->assertOk();
        $this->assertArrayHasKey('context', $auditLogsResp->json('data.0'));
    }

    public function test_admin_app_config_privacy_and_report_chart_series_work_end_to_end(): void
    {
        [$owner, $gym, $branch] = $this->createGymContext();
        $headers = ['X-Gym-Id' => (string) $gym->id];

        // Public app-config supports admin app_type
        $this->getJson('/api/public/app-config?app_type=admin&platform=android&build_number=1')
            ->assertOk()
            ->assertJsonStructure(['data']);

        // Admin user can inspect privacy consents and submit privacy/deletion requests
        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/public/privacy/consents')
            ->assertOk()
            ->assertJsonStructure(['data' => ['items']]);

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/public/privacy/requests', [
                'type' => 'access',
            ])
            ->assertStatus(202);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/public/privacy/requests')
            ->assertOk()
            ->assertJsonPath('data.0.type', 'access');

        // Reports overview, revenue, and attendance return chart series for MetricTrendChart
        $overviewReport = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/reports?report=overview', $headers)
            ->assertOk();
        $this->assertIsArray($overviewReport->json('data.charts.revenue'));
        $this->assertIsArray($overviewReport->json('data.charts.attendance'));
        $this->assertNotEmpty($overviewReport->json('data.charts.revenue'));

        $revenueReport = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/reports/revenue', $headers)
            ->assertOk()
            ->assertJsonPath('data.chart_title', 'Revenue Trend')
            ->assertJsonPath('data.chart_unit', 'Rs');
        $this->assertIsArray($revenueReport->json('data.chart_series'));
        $this->assertArrayHasKey('date', $revenueReport->json('data.chart_series.0'));
        $this->assertArrayHasKey('value', $revenueReport->json('data.chart_series.0'));

        $attendanceReport = $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/reports/attendance', $headers)
            ->assertOk()
            ->assertJsonPath('data.chart_title', 'Attendance Trend')
            ->assertJsonPath('data.chart_unit', 'visits');
        $this->assertIsArray($attendanceReport->json('data.chart_series'));
    }

    /**
     * @return array{0: User, 1: Gym, 2: Branch, 3: User, 4: User, 5: User, 6: MembershipPlan}
     */
    private function createGymContext(): array
    {
        $owner = $this->roleUser(RoleName::GymOwner->value);
        $trainer = $this->roleUser(RoleName::Trainer->value, ['email' => 'trainer-'.Str::lower(Str::random(6)).'@example.com']);
        $staff = $this->roleUser(RoleName::GymStaff->value, ['email' => 'staff-'.Str::lower(Str::random(6)).'@example.com']);
        $member = $this->roleUser(RoleName::Member->value, ['email' => 'member-'.Str::lower(Str::random(6)).'@example.com']);

        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id,
            'name' => 'Parity Test Gym',
            'slug' => 'parity-gym-'.Str::lower(Str::random(8)),
            'city' => 'Mumbai',
            'timezone' => 'Asia/Kolkata',
            'status' => 'active',
            'approval_status' => 'approved',
            'is_active' => true,
            'operational_access_enabled' => true,
        ]);

        GymPlatformSubscription::query()->create([
            'gym_id' => $gym->id,
            'status' => 'active',
            'starts_at' => now()->subMonth()->toDateString(),
            'renews_at' => now()->addYear()->toDateString(),
            'billing_amount' => 1999,
        ]);

        $branch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Main Branch',
            'slug' => 'main-branch-'.Str::lower(Str::random(8)),
            'timezone' => 'Asia/Kolkata',
            'status' => 'active',
            'is_active' => true,
        ]);

        foreach ([[$owner, RoleName::GymOwner->value], [$trainer, RoleName::Trainer->value], [$staff, RoleName::GymStaff->value], [$member, RoleName::Member->value]] as [$person, $role]) {
            $person->gyms()->attach($gym->id, [
                'branch_id' => $branch->id,
                'role_name' => $role,
                'status' => 'active',
                'is_primary' => true,
            ]);
            $person->branches()->attach($branch->id, ['is_primary' => true]);
        }

        TrainerProfile::query()->create([
            'user_id' => $trainer->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'status' => 'active',
            'is_active' => true,
        ]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'assigned_trainer_user_id' => $trainer->id,
            'status' => 'active',
            'membership_status' => 'active',
            'is_active' => true,
        ]);

        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Monthly PT Plan',
            'duration_days' => 30,
            'plan_price' => 1500,
            'joining_fee' => 0,
            'pt_included' => true,
            'status' => 'active',
            'created_by_user_id' => $owner->id,
        ]);

        return [$owner, $gym, $branch, $trainer, $staff, $member, $plan];
    }

    private function createMemberForGym(Gym $gym, Branch $branch): User
    {
        $member = $this->roleUser(RoleName::Member->value, [
            'email' => 'extra-member-'.Str::lower(Str::random(6)).'@example.com',
        ]);
        $member->gyms()->attach($gym->id, [
            'branch_id' => $branch->id,
            'role_name' => RoleName::Member->value,
            'status' => 'active',
            'is_primary' => true,
        ]);
        $member->branches()->attach($branch->id, ['is_primary' => true]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'status' => 'active',
            'membership_status' => 'active',
            'is_active' => true,
        ]);

        return $member;
    }

    /**
     * @param  array<string, mixed>  $attributes
     */
    private function roleUser(string $role, array $attributes = []): User
    {
        $user = User::factory()->create(array_merge([
            'active_role' => $role,
            'is_active' => true,
        ], $attributes));
        $user->assignRole($role);

        return $user;
    }
}
