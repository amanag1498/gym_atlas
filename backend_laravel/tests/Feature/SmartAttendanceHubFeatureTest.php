<?php

namespace Tests\Feature;

use App\Enums\NotificationType;
use App\Enums\RoleName;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\MembershipPlan;
use App\Models\SmartAttendanceHub;
use App\Models\User;
use App\Services\SmartAttendance\SmartAttendanceHubService;
use Database\Seeders\PermissionSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class SmartAttendanceHubFeatureTest extends TestCase
{
    use RefreshDatabase;

    public function test_gym_admin_can_create_list_update_toggle_and_rotate_smart_attendance_hub(): void
    {
        [$owner, , $gym, $branch] = $this->makeGymScope();
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];

        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Reception Android Hub',
                'platform' => 'android',
                'firmware_version' => '1.0.0',
            ], $headers)
            ->assertCreated()
            ->assertJsonPath('success', true)
            ->assertJsonPath('data.hub.name', 'Reception Android Hub')
            ->assertJsonPath('data.hub.platform', 'android')
            ->assertJsonPath('data.hub.branch_id', $branch->id)
            ->assertJsonStructure(['data' => ['hub' => ['uuid', 'public_id'], 'device_secret', 'activation_endpoint', 'heartbeat_endpoint', 'config_endpoint']]);

        $hubId = $create->json('data.hub.id');
        $secret = $create->json('data.device_secret');
        $this->assertNotEmpty($secret);
        $this->assertDatabaseHas('smart_attendance_hubs', [
            'id' => $hubId,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'name' => 'Reception Android Hub',
            'platform' => 'android',
        ]);
        $this->assertNotSame($secret, SmartAttendanceHub::query()->findOrFail($hubId)->device_secret_hash);

        $this->actingAs($owner, 'sanctum')
            ->getJson('/api/gym/smart-attendance-hubs', $headers)
            ->assertOk()
            ->assertJsonPath('data.hubs.0.id', $hubId)
            ->assertJsonPath('data.hubs.0.public_id', SmartAttendanceHub::query()->findOrFail($hubId)->public_id)
            ->assertJsonMissingPath('data.hubs.0.device_secret')
            ->assertJsonMissingPath('data.hubs.0.device_secret_hash');

        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/smart-attendance-hubs/{$hubId}", [
                'branch_id' => $branch->id,
                'name' => 'Reception ESP Hub',
                'platform' => 'esp32',
                'firmware_version' => '1.0.1',
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.name', 'Reception ESP Hub')
            ->assertJsonPath('data.platform', 'esp32');

        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/smart-attendance-hubs/{$hubId}/toggle", [], $headers)
            ->assertOk()
            ->assertJsonPath('data.is_active', false)
            ->assertJsonPath('data.status', 'disabled');

        $rotate = $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/smart-attendance-hubs/{$hubId}/rotate-secret", [], $headers)
            ->assertOk()
            ->assertJsonStructure(['data' => ['hub', 'device_secret']]);
        $this->assertNotSame($secret, $rotate->json('data.device_secret'));
    }

    public function test_gym_admin_cannot_manage_another_gym_hub(): void
    {
        [$owner, , $gym, $branch] = $this->makeGymScope();
        [$otherOwner, , $otherGym, $otherBranch] = $this->makeGymScope(slugSuffix: 'other');
        $hub = SmartAttendanceHub::query()->create([
            'uuid' => (string) Str::uuid(),
            'public_id' => 'SAHOTHER1234567',
            'gym_id' => $otherGym->id,
            'branch_id' => $otherBranch->id,
            'created_by_user_id' => $otherOwner->id,
            'name' => 'Other Gym Hub',
            'platform' => 'android',
            'device_secret_hash' => hash('sha256', 'secret'),
            'status' => 'pending',
            'is_active' => true,
        ]);

        $this->actingAs($owner, 'sanctum')
            ->putJson("/api/gym/smart-attendance-hubs/{$hub->id}", [
                'branch_id' => $branch->id,
                'name' => 'Bad Update',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertNotFound();

        $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $otherBranch->id,
                'name' => 'Unauthorized Branch Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertForbidden();
    }

    public function test_device_activation_heartbeat_and_config_use_per_hub_secret(): void
    {
        [$owner, , $gym, $branch] = $this->makeGymScope();
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Door Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated();

        $uuid = $create->json('data.hub.uuid');
        $hubId = (int) $create->json('data.hub.id');
        $publicId = $create->json('data.hub.public_id');
        $secret = $create->json('data.device_secret');

        $this->postJson("/api/smart-attendance/hubs/{$uuid}/heartbeat", [
            'firmware_version' => 'hub-1.2.0',
        ], ['X-GymAtlas-Device-Token' => 'wrong-secret'])->assertUnauthorized();

        $this->postJson("/api/smart-attendance/hubs/{$uuid}/activate", [
            'firmware_version' => 'hub-1.2.0',
            'battery_percent' => 87,
            'ble_advertising' => true,
        ], ['X-GymAtlas-Device-Token' => $secret])
            ->assertOk()
            ->assertJsonPath('data.hub.public_id', $publicId)
            ->assertJsonPath('data.hub.status', 'online')
            ->assertJsonPath('data.ble.protocol_version', 2)
            ->assertJsonPath('data.ble.service_uuid', SmartAttendanceHubService::BLE_SERVICE_UUID)
            ->assertJsonPath('data.ble.ibeacon.uuid', SmartAttendanceHubService::BLE_SERVICE_UUID)
            ->assertJsonPath('data.ble.ibeacon.major', ($hubId >> 16) & 0xFFFF)
            ->assertJsonPath('data.ble.ibeacon.minor', $hubId & 0xFFFF)
            ->assertJsonPath('data.ble.ibeacon.protocol_version', 3)
            ->assertJsonStructure(['data' => ['ble' => ['service_data_hex']]])
            ->assertJsonMissing(['device_secret' => $secret]);

        $this->assertDatabaseHas('smart_attendance_hubs', [
            'uuid' => $uuid,
            'status' => 'online',
            'firmware_version' => 'hub-1.2.0',
        ]);
        $this->assertNotNull(SmartAttendanceHub::query()->where('uuid', $uuid)->value('last_seen_at'));

        $this->postJson("/api/smart-attendance/hubs/{$uuid}/heartbeat", [
            'firmware_version' => 'hub-1.2.1',
        ], ['X-GymAtlas-Device-Token' => $secret])
            ->assertOk()
            ->assertJsonPath('data.hub.firmware_version', 'hub-1.2.1');

        $this->getJson("/api/smart-attendance/hubs/{$uuid}/config", ['X-GymAtlas-Device-Token' => $secret])
            ->assertOk()
            ->assertJsonPath('data.hub.public_id', $publicId)
            ->assertJsonPath('data.gym.id', $gym->id)
            ->assertJsonPath('data.branch.id', $branch->id)
            ->assertJsonMissing(['device_secret_hash' => SmartAttendanceHub::query()->where('uuid', $uuid)->value('device_secret_hash')]);
    }

    public function test_rotated_and_disabled_hub_credentials_are_enforced(): void
    {
        [$owner, , $gym, $branch] = $this->makeGymScope();
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Credential Test Hub',
                'platform' => 'android',
            ], $headers)
            ->assertCreated();

        $hubId = (int) $create->json('data.hub.id');
        $uuid = $create->json('data.hub.uuid');
        $oldSecret = $create->json('data.device_secret');
        $rotate = $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/smart-attendance-hubs/{$hubId}/rotate-secret", [], $headers)
            ->assertOk();
        $newSecret = $rotate->json('data.device_secret');

        $this->postJson("/api/smart-attendance/hubs/{$uuid}/activate", [], [
            'X-GymAtlas-Device-Token' => $oldSecret,
        ])->assertUnauthorized();
        $this->postJson("/api/smart-attendance/hubs/{$uuid}/activate", [], [
            'X-GymAtlas-Device-Token' => $newSecret,
        ])->assertOk();

        $this->actingAs($owner, 'sanctum')
            ->postJson("/api/gym/smart-attendance-hubs/{$hubId}/toggle", [], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', 'disabled');
        $this->postJson("/api/smart-attendance/hubs/{$uuid}/heartbeat", [], [
            'X-GymAtlas-Device-Token' => $newSecret,
        ])->assertUnauthorized();
    }

    public function test_member_can_check_in_with_active_smart_attendance_hub_detection(): void
    {
        [$owner, $member, $gym, $branch] = $this->makeGymScope();
        $attendanceHeaders = [
            'X-Gym-Id' => (string) $gym->id,
            'X-Branch-Id' => (string) $branch->id,
        ];
        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/attendance/status', $attendanceHeaders)
            ->assertOk()
            ->assertJsonPath('data.smart_attendance_available', false);

        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Entrance Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated();
        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/attendance/status', $attendanceHeaders)
            ->assertOk()
            ->assertJsonPath('data.smart_attendance_available', false);
        $this->markHubOnline((int) $create->json('data.hub.id'));

        $this->actingAs($member, 'sanctum')
            ->getJson('/api/member/attendance/status', $attendanceHeaders)
            ->assertOk()
            ->assertJsonPath('data.smart_attendance_available', true);

        $checkIn = $this->actingAs($member, 'sanctum')
            ->postJson('/api/member/attendance/smart-check-in', [
                'hub_public_id' => strtolower($create->json('data.hub.public_id')),
                'protocol_version' => 2,
                'rssi' => -58,
                'detected_at' => now()->toIso8601String(),
                'source' => 'android_foreground_ble',
                'metadata' => ['presence_window_ms' => 2400],
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated()
            ->assertJsonPath('data.attendance.check_in_method', 'smart_attendance')
            ->assertJsonPath('data.attendance.smart_attendance_hub_id', $create->json('data.hub.id'))
            ->assertJsonPath('data.attendance.smart_attendance_detection.protocol_version', 2)
            ->assertJsonPath('data.attendance.smart_attendance_detection.rssi', -58)
            ->assertJsonPath('data.check_in_status.checked_in_today', true)
            ->assertJsonPath('data.check_in_status.check_in_method', 'smart_attendance')
            ->assertJsonStructure(['data' => ['attendance_date', 'duplicate_suppression_until']]);

        $this->assertDatabaseHas('attendance_logs', [
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'check_in_method' => 'smart_attendance',
            'smart_attendance_hub_id' => $create->json('data.hub.id'),
        ]);
        $this->assertDatabaseHas('notifications', [
            'user_id' => $member->id,
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'type' => NotificationType::SmartAttendanceCheckIn->value,
            'title' => 'Welcome to '.$gym->name,
        ]);

        $attendanceLogId = (int) $checkIn->json('data.attendance.id');
        $this->actingAs($member, 'sanctum')
            ->getJson("/api/member/attendance/smart-session/{$attendanceLogId}", $attendanceHeaders)
            ->assertOk()
            ->assertJsonPath('data.exists', true)
            ->assertJsonPath('data.attendance.id', $attendanceLogId);

        $this->actingAs($owner)
            ->post(route('web.gym.attendance.smart-test-reset', [
                'gym' => $gym->id,
                'branch' => $branch->id,
                'attendanceLog' => $attendanceLogId,
            ]))
            ->assertRedirect()
            ->assertSessionHas('status');

        $this->assertDatabaseMissing('attendance_logs', ['id' => $attendanceLogId]);
        $this->actingAs($member, 'sanctum')
            ->getJson("/api/member/attendance/smart-session/{$attendanceLogId}", $attendanceHeaders)
            ->assertNotFound();
    }

    public function test_member_can_check_in_while_an_activated_hub_is_offline_from_the_backend(): void
    {
        [$owner, $member, $gym, $branch] = $this->makeGymScope();
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Offline Entrance Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated();

        $hub = SmartAttendanceHub::query()->findOrFail($create->json('data.hub.id'));
        $hub->forceFill([
            'status' => 'online',
            'last_seen_at' => now()->subMinutes(10),
        ])->save();
        $this->assertSame('offline', $hub->fresh()->effectiveStatus());

        $this->actingAs($member, 'sanctum')
            ->postJson('/api/member/attendance/smart-check-in', [
                'hub_public_id' => $hub->public_id,
                'protocol_version' => 1,
                'source' => 'android_foreground_ble',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated()
            ->assertJsonPath('data.attendance.smart_attendance_hub_id', $hub->id);
    }

    public function test_member_smart_attendance_rejects_hub_from_another_selected_gym(): void
    {
        [, $member, $gym, $branch] = $this->makeGymScope();
        [$otherOwner, , $otherGym, $otherBranch] = $this->makeGymScope(slugSuffix: 'other-smart');
        $otherHub = $this->actingAs($otherOwner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $otherBranch->id,
                'name' => 'Other Entrance Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $otherGym->id, 'X-Branch-Id' => (string) $otherBranch->id])
            ->assertCreated();
        $this->markHubOnline((int) $otherHub->json('data.hub.id'));

        $this->actingAs($member, 'sanctum')
            ->postJson('/api/member/attendance/smart-check-in', [
                'hub_public_id' => $otherHub->json('data.hub.public_id'),
                'protocol_version' => 1,
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertUnprocessable()
            ->assertJsonValidationErrors('hub_public_id');

        $this->assertDatabaseMissing('attendance_logs', [
            'member_id' => $member->id,
            'check_in_method' => 'smart_attendance',
        ]);
    }

    public function test_member_smart_attendance_updates_presence_within_six_hour_window(): void
    {
        [$owner, $member, $gym, $branch] = $this->makeGymScope();
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Duplicate Test Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated();
        $this->markHubOnline((int) $create->json('data.hub.id'));
        $firstPresence = now()->subMinutes(5)->startOfSecond();
        $payload = [
            'hub_public_id' => $create->json('data.hub.public_id'),
            'protocol_version' => 1,
            'detected_at' => $firstPresence->toIso8601String(),
        ];
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];

        $first = $this->actingAs($member, 'sanctum')->postJson('/api/member/attendance/smart-check-in', $payload, $headers)->assertCreated();
        $lastPresence = now()->startOfSecond();
        $payload['detected_at'] = $lastPresence->toIso8601String();
        $this->actingAs($member, 'sanctum')
            ->postJson('/api/member/attendance/smart-check-in', $payload, $headers)
            ->assertOk()
            ->assertJsonPath('data.attendance.id', $first->json('data.attendance.id'));

        $this->assertSame(1, SmartAttendanceHub::query()->findOrFail($create->json('data.hub.id'))->attendanceLogs()->count());
        $this->assertDatabaseHas('attendance_logs', [
            'id' => $first->json('data.attendance.id'),
            'last_presence_at' => $lastPresence->format('Y-m-d H:i:s'),
            'checked_out_at' => null,
        ]);
        $this->assertDatabaseCount('notifications', 1);
        $this->assertDatabaseHas('notifications', [
            'user_id' => $member->id,
            'type' => NotificationType::SmartAttendanceCheckIn->value,
        ]);

        $this->travel(2)->hours();
        $nextWindow = $this->actingAs($member, 'sanctum')->postJson('/api/member/attendance/smart-check-in', [
            'hub_public_id' => $create->json('data.hub.public_id'),
            'protocol_version' => 1,
            'detected_at' => now()->toIso8601String(),
        ], $headers)->assertCreated();
        $this->assertNotSame($first->json('data.attendance.id'), $nextWindow->json('data.attendance.id'));
        $this->assertSame(2, SmartAttendanceHub::query()->findOrFail($create->json('data.hub.id'))->attendanceLogs()->count());
    }

    public function test_member_smart_attendance_saves_last_presence_as_out_time_and_can_reopen_window(): void
    {
        [$owner, $member, $gym, $branch] = $this->makeGymScope();
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Session Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated();
        $this->markHubOnline((int) $create->json('data.hub.id'));
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];
        $firstPresence = now()->subMinutes(90)->startOfSecond();
        $lastPresence = now()->subMinutes(60)->startOfSecond();

        $checkIn = $this->actingAs($member, 'sanctum')->postJson('/api/member/attendance/smart-check-in', [
            'hub_public_id' => $create->json('data.hub.public_id'),
            'protocol_version' => 1,
            'detected_at' => $firstPresence->toIso8601String(),
        ], $headers)->assertCreated();
        $this->actingAs($member, 'sanctum')->postJson('/api/member/attendance/smart-check-in', [
            'hub_public_id' => $create->json('data.hub.public_id'),
            'protocol_version' => 1,
            'detected_at' => $lastPresence->toIso8601String(),
        ], $headers)->assertOk();

        $this->actingAs($member, 'sanctum')->postJson('/api/member/attendance/smart-check-out', [
            'attendance_log_id' => $checkIn->json('data.attendance.id'),
            'last_presence_at' => $lastPresence->toIso8601String(),
        ], $headers)
            ->assertOk()
            ->assertJsonPath('data.attendance.checked_out_at', $lastPresence->toIso8601String())
            ->assertJsonPath('data.attendance.checkout_source', 'smart_attendance');

        $returnPresence = now()->startOfSecond();
        $this->actingAs($member, 'sanctum')->postJson('/api/member/attendance/smart-check-in', [
            'hub_public_id' => $create->json('data.hub.public_id'),
            'protocol_version' => 1,
            'detected_at' => $returnPresence->toIso8601String(),
        ], $headers)
            ->assertOk()
            ->assertJsonPath('data.attendance.id', $checkIn->json('data.attendance.id'))
            ->assertJsonPath('data.attendance.checked_out_at', null);

        $this->actingAs($member, 'sanctum')->postJson('/api/member/attendance/smart-check-out', [
            'attendance_log_id' => $checkIn->json('data.attendance.id'),
            'last_presence_at' => $returnPresence->toIso8601String(),
        ], $headers)
            ->assertOk()
            ->assertJsonPath('data.attendance.checked_out_at', $returnPresence->toIso8601String());
    }

    public function test_ios_beacon_visit_uses_hub_id_and_waits_for_exit_within_two_hours(): void
    {
        [$owner, $member, $gym, $branch] = $this->makeGymScope();
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Scalable Beacon Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated();
        $hubId = (int) $create->json('data.hub.id');
        $this->markHubOnline($hubId);
        $headers = ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id];
        $entry = now()->subMinutes(90)->startOfSecond();

        $checkIn = $this->actingAs($member, 'sanctum')
            ->postJson('/api/member/attendance/smart-check-in', [
                'hub_id' => $hubId,
                'protocol_version' => 3,
                'detected_at' => $entry->toIso8601String(),
                'source' => 'ios_background_beacon',
            ], $headers)
            ->assertCreated()
            ->assertJsonPath('data.attendance.smart_attendance_hub_id', $hubId);

        $logId = (int) $checkIn->json('data.attendance.id');
        $this->assertDatabaseHas('attendance_logs', [
            'id' => $logId,
            'smart_attendance_exit_managed' => true,
            'checked_out_at' => null,
        ]);

        $this->artisan('attendance:finalize-smart-visits')->assertSuccessful();
        $this->assertDatabaseHas('attendance_logs', ['id' => $logId, 'checked_out_at' => null]);

        $exit = now()->startOfSecond();
        $this->actingAs($member, 'sanctum')
            ->postJson('/api/member/attendance/smart-check-out', [
                'attendance_log_id' => $logId,
                'last_presence_at' => $exit->toIso8601String(),
            ], $headers)
            ->assertOk()
            ->assertJsonPath('data.attendance.checked_out_at', $exit->toIso8601String());
    }

    public function test_member_smart_attendance_rejects_hub_before_device_activation(): void
    {
        [$owner, $member, $gym, $branch] = $this->makeGymScope();
        $create = $this->actingAs($owner, 'sanctum')
            ->postJson('/api/gym/smart-attendance-hubs', [
                'branch_id' => $branch->id,
                'name' => 'Pending Hub',
                'platform' => 'android',
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertCreated();

        $this->actingAs($member, 'sanctum')
            ->postJson('/api/member/attendance/smart-check-in', [
                'hub_public_id' => $create->json('data.hub.public_id'),
                'protocol_version' => 1,
            ], ['X-Gym-Id' => (string) $gym->id, 'X-Branch-Id' => (string) $branch->id])
            ->assertUnprocessable()
            ->assertJsonValidationErrors('hub_public_id');

        $this->assertDatabaseMissing('attendance_logs', [
            'member_id' => $member->id,
            'check_in_method' => 'smart_attendance',
        ]);
    }

    public function test_web_gym_admin_can_create_and_view_smart_attendance_hub(): void
    {
        [$owner, , $gym, $branch] = $this->makeGymScope();

        $this->actingAs($owner)
            ->post(route('web.gym.smart-attendance-hubs.store', ['gym' => $gym->id, 'branch' => $branch->id]), [
                'branch_id' => $branch->id,
                'name' => 'Web Smart Hub',
                'platform' => 'android',
            ])
            ->assertRedirect(route('web.gym.smart-attendance-hubs.index', ['gym' => $gym->id, 'branch' => $branch->id]))
            ->assertSessionHas('smart_hub_secret')
            ->assertSessionHas('smart_hub_uuid')
            ->assertSessionHas('smart_hub_public_id');

        $this->actingAs($owner)
            ->get(route('web.gym.smart-attendance-hubs.index', ['gym' => $gym->id, 'branch' => $branch->id]))
            ->assertOk()
            ->assertSee('Smart Attendance Hubs')
            ->assertSee('Web Smart Hub')
            ->assertSee('Setup checklist')
            ->assertSee('Create hub and show secret');
    }

    private function makeGymScope(string $role = 'gym_owner', string $slugSuffix = 'main'): array
    {
        $this->seed(PermissionSeeder::class);

        $actor = User::factory()->create([
            'is_active' => true,
            'active_role' => $role,
        ]);
        $actor->assignRole($role);

        $member = User::factory()->create([
            'is_active' => true,
            'active_role' => RoleName::Member->value,
        ]);
        $member->assignRole(RoleName::Member->value);

        $gym = Gym::query()->create([
            'owner_user_id' => $role === RoleName::GymOwner->value ? $actor->id : null,
            'name' => 'Smart Attendance Gym '.$slugSuffix,
            'slug' => 'smart-attendance-gym-'.$slugSuffix.'-'.str()->random(6),
            'status' => 'active',
            'approval_status' => 'approved',
            'is_active' => true,
        ]);

        $branch = Branch::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Smart Attendance Branch '.$slugSuffix,
            'slug' => 'smart-attendance-branch-'.$slugSuffix.'-'.str()->random(6),
            'status' => 'active',
            'is_active' => true,
        ]);

        $gym->users()->syncWithoutDetaching([
            $actor->id => ['is_primary' => true, 'custom_permissions' => json_encode(['manage_attendance'])],
            $member->id => ['is_primary' => false],
        ]);
        $branch->users()->syncWithoutDetaching([
            $actor->id => ['is_primary' => true, 'custom_permissions' => json_encode(['manage_attendance'])],
            $member->id => ['is_primary' => false],
        ]);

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
            'name' => 'Smart Attendance Plan '.$slugSuffix,
            'duration_days' => 30,
            'plan_price' => 1000,
            'joining_fee' => 0,
            'status' => 'active',
        ]);
        MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => now()->toDateString(),
            'expiry_date' => now()->addDays(30)->toDateString(),
            'status' => 'active',
            'default_plan_price' => 1000,
            'default_joining_fee' => 0,
            'discount_type' => 'none',
            'discount_amount' => 0,
            'custom_fee_enabled' => false,
            'joining_fee_waived' => false,
            'partial_month_fee' => 0,
            'pt_custom_fee' => 0,
            'final_payable_amount' => 1000,
            'amount_paid' => 1000,
            'due_amount' => 0,
            'payment_status' => 'paid',
        ]);

        return [$actor, $member, $gym, $branch];
    }

    private function markHubOnline(int $hubId): void
    {
        SmartAttendanceHub::query()->findOrFail($hubId)->forceFill([
            'status' => 'online',
            'last_seen_at' => now(),
        ])->save();
    }
}
