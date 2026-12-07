<?php

namespace Tests\Feature;

use App\Enums\NotificationType;
use App\Enums\RoleName;
use App\Models\Announcement;
use App\Models\AnnouncementRecipient;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\MemberProfile;
use App\Models\Notification;
use App\Models\User;
use App\Services\Communication\AnnouncementService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class AnnouncementNotificationManagementFeatureTest extends TestCase
{
    use RefreshDatabase;

    public function test_gym_web_announcement_page_filters_sends_and_reports_delivery(): void
    {
        [$owner, $gym, $branch, $member] = $this->makeGymScope();

        $this->actingAs($owner)
            ->post(route('web.gym.announcements.store', ['gym' => $gym->id, 'branch' => $branch->id]), [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'audience_type' => 'gym_wide',
                'title' => 'Web member update',
                'message' => 'A complete update sent from the dashboard.',
            ])
            ->assertRedirect()
            ->assertSessionHasNoErrors();

        $announcement = Announcement::query()->where('title', 'Web member update')->firstOrFail();
        $this->assertNull($announcement->branch_id);
        $this->assertDatabaseHas('announcement_recipients', [
            'announcement_id' => $announcement->id,
            'user_id' => $member->id,
        ]);

        $this->actingAs($owner)
            ->get(route('web.gym.announcements.index', [
                'gym' => $gym->id,
                'search' => 'Web member',
                'audience_type' => 'gym_wide',
            ]))
            ->assertOk()
            ->assertSee('Search announcements')
            ->assertSee('aria-current="page"', false)
            ->assertDontSee('data-open-member-picker', false)
            ->assertSee('Web member update')
            ->assertSee('1 recipients');

        $this->actingAs($owner)
            ->get(route('web.gym.announcements.index', ['gym' => $gym->id, 'tab' => 'compose']))
            ->assertOk()
            ->assertSee('id="send_audience_type"', false)
            ->assertSee('data-open-member-picker', false)
            ->assertDontSee('Search announcements');

        $this->actingAs($owner)
            ->get(route('web.gym.announcements.show', ['gym' => $gym->id, 'announcement' => $announcement->id]))
            ->assertOk()
            ->assertSee('Delivery coverage')
            ->assertSee($member->email);

        $this->actingAs($owner)
            ->get(route('web.gym.notifications.index', ['gym' => $gym->id]))
            ->assertOk()
            ->assertSee('Notification list')
            ->assertSee('max-w-none');
    }

    public function test_member_picker_search_returns_only_eligible_members_in_the_requested_branch(): void
    {
        [$owner, $gym, $branch, $member] = $this->makeGymScope();
        $member->update(['name' => 'Alice Member']);

        $otherBranch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Other Branch',
            'slug' => 'other-branch-'.str()->random(6),
            'status' => 'active',
            'is_active' => true,
        ]);
        $otherMember = User::factory()->create(['name' => 'Alice Elsewhere', 'active_role' => RoleName::Member->value, 'is_active' => true]);
        MemberProfile::query()->create([
            'user_id' => $otherMember->id,
            'gym_id' => $gym->id,
            'branch_id' => $otherBranch->id,
            'membership_status' => 'active',
            'is_active' => true,
        ]);

        $this->actingAs($owner)
            ->getJson(route('web.gym.announcements.member-options', ['gym' => $gym->id, 'branch_id' => $branch->id, 'q' => 'Alice']))
            ->assertOk()
            ->assertJsonPath('data.0.id', $member->id)
            ->assertJsonCount(1, 'data');

        $this->actingAs($owner)
            ->getJson(route('web.gym.announcements.member-options', ['gym' => $gym->id, 'branch_id' => $branch->id]))
            ->assertOk()
            ->assertJsonPath('data.0.id', $member->id)
            ->assertJsonCount(1, 'data');
    }

    public function test_announcement_detail_and_delete_cannot_cross_the_selected_gym_context(): void
    {
        [$owner, $gym] = $this->makeGymScope();
        $otherGym = Gym::query()->create([
            'owner_user_id' => $owner->id,
            'name' => 'Other Announcement Gym',
            'slug' => 'other-announcement-gym-'.str()->random(6),
            'status' => 'active',
            'approval_status' => 'approved',
            'is_active' => true,
        ]);
        $owner->gyms()->syncWithoutDetaching([$otherGym->id => ['is_primary' => false]]);
        $announcement = Announcement::query()->create([
            'gym_id' => $otherGym->id,
            'created_by_user_id' => $owner->id,
            'created_by' => $owner->id,
            'audience_type' => 'gym_wide',
            'title' => 'Other gym only',
            'message' => 'This must not cross gym context.',
            'status' => 'sent',
            'send_at' => now(),
        ]);

        $this->actingAs($owner)
            ->get(route('web.gym.announcements.show', ['gym' => $gym->id, 'announcement' => $announcement->id]))
            ->assertNotFound();
        $this->actingAs($owner)
            ->delete(route('web.gym.announcements.destroy', ['gym' => $gym->id, 'announcement' => $announcement->id]))
            ->assertNotFound();
        $this->assertDatabaseHas('announcements', ['id' => $announcement->id]);
    }

    public function test_gym_announcement_creates_member_notifications_and_show_delete_work(): void
    {
        [$owner, $gym, $branch, $member] = $this->makeGymScope();

        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];

        $announcementId = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/announcements', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'audience_type' => 'branch_specific',
                'title' => 'Branch Alert',
                'message' => 'Today closes at 9 PM.',
            ], $headers)
            ->assertCreated()
            ->assertJsonPath('data.title', 'Branch Alert')
            ->json('data.id');

        $this->assertDatabaseHas('notifications', [
            'user_id' => $member->id,
            'type' => NotificationType::GymAnnouncement->value,
            'announcement_id' => $announcementId,
        ]);

        $this->actingAs($owner, 'sanctum')
            ->getJson("/api/gym/announcements/{$announcementId}", $headers)
            ->assertOk()
            ->assertJsonPath('data.id', $announcementId);

        $this->actingAs($owner)
            ->get(route('web.gym.announcements.show', ['gym' => $gym->id, 'branch' => $branch->id, 'announcement' => $announcementId]))
            ->assertOk()
            ->assertSee('Branch Alert');

        $this->actingAs($owner, 'sanctum')
            ->deleteJson("/api/gym/announcements/{$announcementId}", [], $headers)
            ->assertOk();

        $this->assertDatabaseMissing('announcements', ['id' => $announcementId]);
    }

    public function test_notification_alias_routes_support_read_read_all_and_preferences(): void
    {
        [$owner, $gym, $branch, $member] = $this->makeGymScope();

        $announcement = Announcement::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'created_by_user_id' => $owner->id,
            'created_by' => $owner->id,
            'audience_type' => 'branch_specific',
            'title' => 'Reminder',
            'message' => 'Bring water.',
            'status' => 'sent',
            'send_at' => now(),
        ]);

        $notification = Notification::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'announcement_id' => $announcement->id,
            'type' => NotificationType::GymAnnouncement->value,
            'title' => 'Reminder',
            'message' => 'Bring water.',
            'body' => 'Bring water.',
        ]);
        AnnouncementRecipient::query()->create([
            'announcement_id' => $announcement->id,
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'notification_id' => $notification->id,
        ]);

        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];

        $notificationId = $this->actingAs($member, 'sanctum')
            ->getJson('/api/notifications', $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data')
            ->json('data.0.id');

        $this->actingAs($member, 'sanctum')
            ->postJson("/api/notifications/{$notificationId}/read", [], $headers)
            ->assertOk();
        $this->assertDatabaseHas('announcement_recipients', [
            'announcement_id' => $announcement->id,
            'user_id' => $member->id,
        ]);
        $this->assertNotNull($announcement->recipients()->where('user_id', $member->id)->firstOrFail()->read_at);

        $this->actingAs($member, 'sanctum')
            ->postJson('/api/notifications/read-all', [], $headers)
            ->assertOk()
            ->assertJsonPath('data.marked_count', 0);

        $this->actingAs($member, 'sanctum')
            ->putJson('/api/notification-preferences', [
                'preferences' => [[
                    'notification_type' => NotificationType::GymAnnouncement->value,
                    'is_enabled' => false,
                ]],
            ], $headers)
            ->assertOk();

        $this->assertDatabaseHas('notification_preferences', [
            'user_id' => $member->id,
            'notification_type' => NotificationType::GymAnnouncement->value,
            'is_enabled' => false,
        ]);
    }

    public function test_branch_manager_is_branch_scoped_for_announcements(): void
    {
        [$owner, $gym, $branchA, $memberA] = $this->makeGymScope();
        $manager = User::factory()->create(['active_role' => RoleName::BranchManager->value, 'is_active' => true]);
        $manager->assignRole(RoleName::BranchManager->value);

        $branchB = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Branch B',
            'slug' => 'branch-b-'.str()->random(6),
            'status' => 'active',
            'is_active' => true,
        ]);

        $memberB = User::factory()->create(['active_role' => RoleName::Member->value, 'is_active' => true]);
        $memberB->assignRole(RoleName::Member->value);
        MemberProfile::query()->create([
            'user_id' => $memberB->id,
            'gym_id' => $gym->id,
            'branch_id' => $branchB->id,
            'membership_status' => 'active',
            'is_active' => true,
        ]);

        $gym->users()->syncWithoutDetaching([$manager->id => ['is_primary' => false]]);
        $branchA->users()->syncWithoutDetaching([$manager->id => ['is_primary' => true]]);

        Announcement::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branchA->id,
            'created_by_user_id' => $owner->id,
            'created_by' => $owner->id,
            'audience_type' => 'branch_specific',
            'title' => 'A Only',
            'message' => 'A',
            'status' => 'sent',
            'send_at' => now(),
        ]);
        Announcement::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branchB->id,
            'created_by_user_id' => $owner->id,
            'created_by' => $owner->id,
            'audience_type' => 'branch_specific',
            'title' => 'B Only',
            'message' => 'B',
            'status' => 'sent',
            'send_at' => now(),
        ]);

        $this->actingAs($manager, 'sanctum')
            ->getJson('/api/gym/announcements', ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branchA->id])
            ->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.title', 'A Only');

        $this->actingAs($manager, 'sanctum')
            ->postJson('/api/gym/announcements', [
                'gym_id' => $gym->id,
                'branch_id' => $branchA->id,
                'audience_type' => 'gym_wide',
                'title' => 'Forbidden gym broadcast',
                'message' => 'Must remain branch scoped.',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branchA->id])
            ->assertUnprocessable()
            ->assertJsonPath('errors.audience_type.0', 'Branch managers cannot send gym-wide announcements.');
    }

    public function test_gym_staff_needs_send_announcements_custom_permission(): void
    {
        [$owner, $gym, $branch, $member] = $this->makeGymScope();

        $staff = User::factory()->create(['active_role' => RoleName::GymStaff->value, 'is_active' => true]);
        $staff->assignRole(RoleName::GymStaff->value);
        $gym->users()->syncWithoutDetaching([$staff->id => ['is_primary' => false, 'custom_permissions' => json_encode([])]]);
        $branch->users()->syncWithoutDetaching([$staff->id => ['is_primary' => true, 'custom_permissions' => json_encode([])]]);

        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];

        $this->actingAs($staff, 'sanctum')
            ->postJson('/api/gym/announcements', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'audience_type' => 'branch_specific',
                'title' => 'Blocked',
                'message' => 'Should fail',
            ], $headers)
            ->assertForbidden();

        $gym->users()->updateExistingPivot($staff->id, ['custom_permissions' => json_encode(['send_announcements'])]);
        $branch->users()->updateExistingPivot($staff->id, ['custom_permissions' => json_encode(['send_announcements'])]);
        $staff->unsetRelation('gyms');
        $staff->unsetRelation('branches');
        $staff->refresh();

        $this->actingAs($staff, 'sanctum')
            ->postJson('/api/gym/announcements', [
                'gym_id' => $gym->id,
                'branch_id' => $branch->id,
                'audience_type' => 'branch_specific',
                'title' => 'Allowed',
                'message' => 'Now allowed',
            ], $headers)
            ->assertCreated();
    }

    public function test_gym_announcements_exclude_independent_and_inactive_gym_members(): void
    {
        [$owner, $gym, $branch, $activeMember] = $this->makeGymScope();

        $independentMember = User::factory()->create(['active_role' => RoleName::Member->value, 'is_active' => true]);
        $independentMember->assignRole(RoleName::Member->value);
        MemberProfile::query()->create([
            'user_id' => $independentMember->id,
            'gym_id' => null,
            'branch_id' => null,
            'membership_status' => 'independent',
            'status' => 'active',
            'is_active' => true,
        ]);

        $formerMember = User::factory()->create(['active_role' => RoleName::Member->value, 'is_active' => true]);
        $formerMember->assignRole(RoleName::Member->value);
        MemberProfile::query()->create([
            'user_id' => $formerMember->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => 'cancelled',
            'status' => 'inactive',
            'is_active' => false,
        ]);

        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];
        $announcementId = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/announcements', [
                'gym_id' => $gym->id,
                'audience_type' => 'gym_wide',
                'title' => 'Active members only',
                'message' => 'This is scoped to current gym members.',
            ], $headers)
            ->assertCreated()
            ->json('data.id');

        $this->assertDatabaseHas('announcement_recipients', [
            'announcement_id' => $announcementId,
            'user_id' => $activeMember->id,
        ]);
        $this->assertDatabaseMissing('announcement_recipients', [
            'announcement_id' => $announcementId,
            'user_id' => $independentMember->id,
        ]);
        $this->assertDatabaseMissing('announcement_recipients', [
            'announcement_id' => $announcementId,
            'user_id' => $formerMember->id,
        ]);

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/announcements', [
                'gym_id' => $gym->id,
                'audience_type' => 'selected_members',
                'title' => 'Invalid target',
                'message' => 'Should not reach an independent account.',
                'member_ids' => [$independentMember->id],
            ], $headers)
            ->assertUnprocessable()
            ->assertJsonPath('errors.member_ids.0', 'Selected members must have current access to this gym and branch.');
    }

    public function test_scheduled_announcement_does_not_create_notifications_before_its_due_time(): void
    {
        [$owner, $gym, $branch, $member] = $this->makeGymScope();
        $service = app(AnnouncementService::class);
        $announcement = $service->createAnnouncement($owner, [
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'audience_type' => 'branch_specific',
            'title' => 'Tomorrow opening',
            'message' => 'The gym opens at 7 AM tomorrow.',
            'send_at' => now()->addHour()->toIso8601String(),
        ]);

        $this->assertSame('scheduled', $announcement->status);
        $this->assertDatabaseMissing('notifications', [
            'announcement_id' => $announcement->id,
            'user_id' => $member->id,
        ]);

        $announcement->forceFill(['send_at' => now()->subMinute()])->save();
        $this->artisan('communications:dispatch-announcements')->assertSuccessful();

        $this->assertDatabaseHas('notifications', [
            'announcement_id' => $announcement->id,
            'user_id' => $member->id,
        ]);
        $this->assertSame('sent', $announcement->fresh()->status);
    }

    public function test_mobile_can_select_a_recipient_and_schedule_using_a_utc_instant(): void
    {
        [$owner, $gym, $branch, $member] = $this->makeGymScope();
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];
        $this->travelTo(now()->startOfDay()->addHours(8));
        $delivery = now()->addHours(2);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/announcements/member-options', $headers)
            ->assertOk()
            ->assertJsonPath('data.0.id', $member->id);

        $announcement = $this->postJson('/api/gym/announcements', [
            'branch_id' => $branch->id,
            'audience_type' => 'selected_members',
            'member_ids' => [$member->id],
            'title' => 'Tomorrow opening',
            'message' => 'The gym opens at 7 AM tomorrow.',
            'send_at' => $delivery->copy()->utc()->toIso8601String(),
        ], $headers)->assertCreated()
            ->assertJsonPath('data.status', 'scheduled')
            ->assertJsonPath('data.recipient_count', 1)
            ->assertJsonPath('data.send_at', $delivery->toIso8601String())
            ->json('data.id');

        $this->travelTo($delivery->copy()->subMinute());
        $this->artisan('communications:dispatch-announcements')->assertSuccessful();
        $this->assertDatabaseMissing('notifications', ['announcement_id' => $announcement]);
        $this->travelTo($delivery);
        $this->artisan('communications:dispatch-announcements')->assertSuccessful();
        $this->assertDatabaseHas('notifications', ['announcement_id' => $announcement, 'user_id' => $member->id]);
    }

    /**
     * @return array{0: User, 1: Gym, 2: Branch, 3: User}
     */
    private function makeGymScope(): array
    {
        $this->seed(PermissionSeeder::class);

        $owner = User::factory()->create(['active_role' => RoleName::GymOwner->value, 'is_active' => true]);
        $owner->assignRole(RoleName::GymOwner->value);

        $member = User::factory()->create(['active_role' => RoleName::Member->value, 'is_active' => true]);
        $member->assignRole(RoleName::Member->value);

        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id,
            'name' => 'Notify Gym',
            'slug' => 'notify-gym-'.str()->random(6),
            'status' => 'active',
            'approval_status' => 'approved',
            'is_active' => true,
        ]);

        $branch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Notify Branch',
            'slug' => 'notify-branch-'.str()->random(6),
            'status' => 'active',
            'is_active' => true,
        ]);

        $gym->users()->syncWithoutDetaching([
            $owner->id => ['is_primary' => true],
            $member->id => ['is_primary' => false],
        ]);
        $branch->users()->syncWithoutDetaching([
            $owner->id => ['is_primary' => true],
            $member->id => ['is_primary' => false],
        ]);

        MemberProfile::query()->create([
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'membership_status' => 'active',
            'is_active' => true,
        ]);

        return [$owner, $gym, $branch, $member];
    }
}
