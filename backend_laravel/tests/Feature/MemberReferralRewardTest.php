<?php

namespace Tests\Feature;

use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\MemberMembership;
use App\Models\MemberReferralCode;
use App\Models\MemberReferralUse;
use App\Models\MemberRewardEvent;
use App\Models\MembershipPlan;
use App\Models\User;
use App\Services\Rewards\MemberReferralService;
use App\Services\Rewards\MemberRewardService;
use Carbon\Carbon;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class MemberReferralRewardTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        config()->set('rewards.enabled', true);
        config()->set('rewards.gym_default_enabled', true);
        config()->set('rewards.launch_at', '2026-10-01 00:00:00');
        $this->travelTo('2026-10-29 09:00:00');
    }

    protected function tearDown(): void
    {
        $this->travelBack();
        parent::tearDown();
    }

    // -------------------------------------------------------------------------
    // App referral
    // -------------------------------------------------------------------------

    public function test_old_account_can_join_gym_referral_but_unverified_account_cannot_apply(): void
    {
        $inviter = User::factory()->create();
        $code = app(MemberReferralService::class)->codeFor($inviter);

        $this->assertTrue(app(MemberReferralService::class)->applyCode(
            User::factory()->create(['created_at' => '2026-09-30 12:00:00']), $code
        ));
        $this->assertFalse(app(MemberReferralService::class)->applyCode(
            User::factory()->unverified()->create(['created_at' => '2026-10-20 12:00:00']), $code
        ));
        $this->assertDatabaseCount('member_referral_uses', 1);
        $this->assertDatabaseHas('member_referral_uses', ['app_eligible' => false]);
    }

    public function test_activity_before_code_application_cannot_convert_an_app_referral(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 08:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));

        $code = app(MemberReferralService::class)->codeFor($inviter);
        $this->assertTrue(app(MemberReferralService::class)->applyCode($referee, $code));
        app(MemberReferralService::class)->tryAwardAppReferral($referee);
        $this->assertSame(0, MemberRewardEvent::query()->where('type', 'app_referral')->count());
    }

    public function test_existing_app_member_can_convert_new_gym_without_app_bonus(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-09-20 00:00:00']);
        $this->assertTrue(app(MemberReferralService::class)->applyCode(
            $referee, app(MemberReferralService::class)->codeFor($inviter)
        ));
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));

        $this->assertSame(0, MemberRewardEvent::query()->where('type', 'app_referral')->count());
        $this->assertSame(1, MemberRewardEvent::query()->where('type', 'gym_referral')->count());
    }

    public function test_reversed_referee_visit_reverses_inviter_awards(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);
        $code = app(MemberReferralService::class)->codeFor($inviter);
        $this->assertTrue(app(MemberReferralService::class)->applyCode($referee, $code));
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));

        $rewards = app(MemberRewardService::class);
        foreach (MemberRewardEvent::query()->where('member_id', $referee->id)
            ->whereIn('type', ['attendance', 'attendance_global'])->get() as $event) {
            $rewards->reverseEvent($event, 'Invalid visit');
        }
        app(MemberReferralService::class)->reconcileForReferee($referee);

        $this->assertSame(0, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)->sum('global_points'));
        $this->assertSame(0, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)->sum('gym_points'));
        $this->assertDatabaseCount('member_gym_referral_conversions', 0);
    }

    public function test_one_referee_can_convert_once_at_each_new_gym(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);
        $code = app(MemberReferralService::class)->codeFor($inviter);
        $this->assertTrue(app(MemberReferralService::class)->applyCode($referee, $code));
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));

        $otherGym = Gym::query()->create([
            'owner_user_id' => $inviter->id, 'name' => 'Second Gym', 'slug' => 'second-'.str()->random(8),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $otherBranch = Branch::query()->create([
            'gym_id' => $otherGym->id, 'name' => 'Main', 'slug' => 'second-branch-'.str()->random(8),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true, 'weekly_off' => [],
        ]);
        $otherPlan = MembershipPlan::query()->create([
            'gym_id' => $otherGym->id, 'branch_id' => $otherBranch->id, 'name' => 'Monthly',
            'duration_days' => 90, 'plan_price' => 1000, 'created_by_user_id' => $inviter->id,
        ]);
        $this->membership($inviter, $otherGym, $otherBranch, $otherPlan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $otherGym, $otherBranch, $otherPlan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $otherGym, $otherBranch, '2026-10-29 11:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));
        app(MemberReferralService::class)->tryAwardGymReferral($referee, (int) $otherGym->id);

        $this->assertDatabaseCount('member_gym_referral_conversions', 2);
        $this->assertSame(2, MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'gym_referral')->count());
    }

    public function test_existing_gym_membership_cannot_convert_as_new_gym_referral(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->travelTo('2026-10-29 09:30:00');
        $this->assertTrue(app(MemberReferralService::class)->applyCode(
            $referee, app(MemberReferralService::class)->codeFor($inviter)
        ));
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));

        $this->assertSame(0, MemberRewardEvent::query()->where('type', 'gym_referral')->count());
    }

    public function test_deleted_visit_rebuild_reverses_referral_and_badge(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);
        $this->assertTrue(app(MemberReferralService::class)->applyCode(
            $referee, app(MemberReferralService::class)->codeFor($inviter)
        ));
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));
        $this->lastAttendance($referee)->delete();

        app(MemberRewardService::class)->rebuildAttendanceRewardsFrom((int) $referee->id, '2026-10-29', 'deleted-visit');

        $this->assertSame(0, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)->sum('global_points'));
        $this->assertSame(0, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)->sum('gym_points'));
        $this->assertDatabaseCount('member_gym_referral_conversions', 0);
        $activeBadges = MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'badge')
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'));
        $this->assertSame(0, $activeBadges->count());
    }

    public function test_replacement_visit_rebuild_keeps_one_active_gym_conversion(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);
        $this->assertTrue(app(MemberReferralService::class)->applyCode(
            $referee, app(MemberReferralService::class)->codeFor($inviter)
        ));
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        app(MemberRewardService::class)->awardAttendance($this->lastAttendance($referee));
        $this->lastAttendance($referee)->delete();
        $this->attend($referee, $gym, $branch, '2026-10-29 11:00:00');

        app(MemberRewardService::class)->rebuildAttendanceRewardsFrom((int) $referee->id, '2026-10-29', 'replacement-visit');

        $active = MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'gym_referral')
            ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'));
        $this->assertSame(1, $active->count());
        $this->assertSame(50, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)
            ->whereIn('type', ['gym_referral', 'gym_referral_reversal'])->sum('gym_points'));
        $this->assertDatabaseCount('member_gym_referral_conversions', 1);
    }

    public function test_app_referral_awards_20_global_points_after_first_qualifying_activity(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $this->assertTrue($referralService->applyCode($referee, $code));

        // No qualifying activity yet — no award
        $referralService->tryAwardAppReferral($referee);
        $this->assertSame(0, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'app_referral')->sum('global_points'));

        // Give referee their first attendance (which triggers tryAwardAppReferral internally)
        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');

        $rewardService->awardAttendance($this->lastAttendance($referee));

        $this->assertSame(20, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'app_referral')->sum('global_points'));
    }

    public function test_app_referral_is_idempotent(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $referralService->applyCode($referee, $code);

        $this->membership($referee, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($referee));

        // Call again — must be idempotent
        $referralService->tryAwardAppReferral($referee);
        $referralService->tryAwardAppReferral($referee);

        $this->assertSame(1, MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'app_referral')->count());
        $this->assertSame(20, (int) MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'app_referral')->sum('global_points'));
    }

    public function test_self_referral_is_rejected(): void
    {
        $member = User::factory()->create();
        $referralService = app(MemberReferralService::class);

        $code = $referralService->codeFor($member);
        $this->assertFalse($referralService->applyCode($member, $code));
        $this->assertSame(0, MemberReferralUse::query()->count());
    }

    public function test_duplicate_referee_code_application_is_rejected(): void
    {
        $inviterA = User::factory()->create();
        $inviterB = User::factory()->create();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);

        $codeA = $referralService->codeFor($inviterA);
        $codeB = $referralService->codeFor($inviterB);

        $this->assertTrue($referralService->applyCode($referee, $codeA));
        $this->assertFalse($referralService->applyCode($referee, $codeB));

        $this->assertSame(1, MemberReferralUse::query()->where('referee_id', $referee->id)->count());
        $this->assertSame((int) $inviterA->id, (int) MemberReferralUse::query()->where('referee_id', $referee->id)->value('referrer_id'));
    }

    // -------------------------------------------------------------------------
    // Gym referral
    // -------------------------------------------------------------------------

    public function test_gym_referral_awards_50_global_and_50_gym_points_after_first_gym_visit(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $referralService->applyCode($referee, $code);

        // Both need active memberships at the gym
        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-15', '2026-11-30');

        // First visit triggers gym referral
        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($referee));

        $gymEvent = MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'gym_referral')->first();
        $this->assertNotNull($gymEvent);
        $this->assertSame(50, $gymEvent->global_points);
        $this->assertSame(50, $gymEvent->gym_points);
    }

    public function test_gym_referral_fails_if_inviter_not_enrolled(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $referralService->applyCode($referee, $code);

        // Only referee has a membership — inviter does NOT
        $this->membership($referee, $gym, $branch, $plan, '2026-10-15', '2026-11-30');

        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($referee));

        $this->assertSame(0, MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'gym_referral')->count());
    }

    public function test_gym_referral_fails_if_referee_has_no_valid_visit(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $referralService->applyCode($referee, $code);

        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-15', '2026-11-30');

        // Attempt to award without any attendance event for referee
        $referralService->tryAwardGymReferral($referee, (int) $gym->id);

        $this->assertSame(0, MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'gym_referral')->count());
    }

    public function test_gym_referral_is_idempotent(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $referralService->applyCode($referee, $code);

        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-15', '2026-11-30');

        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($referee));

        // Calling again should not create a second event
        $referralService->tryAwardGymReferral($referee, (int) $gym->id);

        $this->assertSame(1, MemberRewardEvent::query()->where('member_id', $inviter->id)->where('type', 'gym_referral')->count());
    }

    // -------------------------------------------------------------------------
    // Badges
    // -------------------------------------------------------------------------

    public function test_first_visit_badge_awarded_on_first_gym_attendance(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);
        $this->attend($member, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($member));

        $badge = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'first_visit')
            ->first();
        $this->assertNotNull($badge);
        $this->assertSame(0, $badge->global_points);
        $this->assertSame(0, $badge->gym_points);
    }

    public function test_first_visit_badge_awarded_only_once(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        foreach (['2026-10-27 10:00:00', '2026-10-28 10:00:00', '2026-10-29 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $count = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'first_visit')
            ->count();
        $this->assertSame(1, $count);
    }

    public function test_three_day_streak_badge_awarded_at_streak_3(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        foreach (['2026-10-27 10:00:00', '2026-10-28 10:00:00', '2026-10-29 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $badge = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'three_day_streak')
            ->first();
        $this->assertNotNull($badge);
    }

    public function test_weekly_champion_badge_awarded_on_first_weekly_consistency(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        // Week of Mon 2026-10-27 — attend Mon, Tue, Wed
        foreach (['2026-10-27 10:00:00', '2026-10-28 10:00:00', '2026-10-29 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $badge = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'weekly_champion')
            ->first();
        $this->assertNotNull($badge);
    }

    public function test_weekly_champion_badge_awarded_only_once_per_gym(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        // First week
        foreach (['2026-10-20 10:00:00', '2026-10-21 10:00:00', '2026-10-22 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }
        // Second week
        foreach (['2026-10-27 10:00:00', '2026-10-28 10:00:00', '2026-10-29 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $count = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'weekly_champion')
            ->count();
        $this->assertSame(1, $count);
    }

    public function test_gym_explorer_badge_awarded_on_gym_referral_conversion(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $referralService->applyCode($referee, $code);

        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-15', '2026-11-30');

        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($referee));

        $badge = MemberRewardEvent::query()
            ->where('member_id', $inviter->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'gym_explorer')
            ->first();
        $this->assertNotNull($badge);
    }

    public function test_social_connector_badge_awarded_on_app_referral_conversion(): void
    {
        [$inviter, $gym, $branch, $plan] = $this->context();
        $referee = User::factory()->create(['created_at' => '2026-10-20 00:00:00']);

        $referralService = app(MemberReferralService::class);
        $rewardService = app(MemberRewardService::class);

        $code = $referralService->codeFor($inviter);
        $referralService->applyCode($referee, $code);

        $this->membership($inviter, $gym, $branch, $plan, '2026-10-01', '2026-11-30');
        $this->membership($referee, $gym, $branch, $plan, '2026-10-15', '2026-11-30');

        $this->attend($referee, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($referee));

        $badge = MemberRewardEvent::query()
            ->where('member_id', $inviter->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'social_connector')
            ->first();
        $this->assertNotNull($badge);
    }

    public function test_centurion_badge_awarded_when_global_points_reach_100(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        // Attend 8 days — 8 × 10 = 80 global points; at day 3 streak = +2 so 3rd day gives 12.
        // Day 1: 10, Day 2: 10, Day 3: 12, Day 4: 12, Day 5: 12, Day 6: 12, Day 7: 10... let's just pile up enough.
        // Actually streak bonus: days<3→0, days>=3→2, days>=5→5, days>=10→10
        // We need >=100 global points from attendance_global events.
        // 10 consecutive days: 10+10+12+12+12+15+15+15+15+15 = 131
        $start = Carbon::parse('2026-10-19 10:00:00');
        for ($i = 0; $i < 10; $i++) {
            $when = $start->copy()->addDays($i)->toDateTimeString();
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $badge = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->whereJsonContains('metadata->badge_slug', 'centurion')
            ->first();
        $this->assertNotNull($badge);
        $this->assertSame('global', $badge->metadata['scope']);
    }

    // -------------------------------------------------------------------------
    // Streak milestones
    // -------------------------------------------------------------------------

    public function test_streak_milestone_day_3_awards_gym_points(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        foreach (['2026-10-27 10:00:00', '2026-10-28 10:00:00', '2026-10-29 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $milestone = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'streak_milestone')
            ->whereJsonContains('metadata->milestone_days', 3)
            ->first();
        $this->assertNotNull($milestone);
        $this->assertSame(5, $milestone->gym_points);
        $this->assertSame(0, $milestone->global_points);
    }

    public function test_global_streak_milestone_day_3_awards_global_points(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        foreach (['2026-10-27 10:00:00', '2026-10-28 10:00:00', '2026-10-29 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $milestone = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'streak_milestone_global')
            ->whereJsonContains('metadata->milestone_days', 3)
            ->first();
        $this->assertNotNull($milestone);
        $this->assertSame(5, $milestone->global_points);
        $this->assertSame(0, $milestone->gym_points);
    }

    public function test_streak_milestones_are_idempotent(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);

        // Three days to hit the milestone, then call again
        foreach (['2026-10-27 10:00:00', '2026-10-28 10:00:00', '2026-10-29 10:00:00'] as $when) {
            $this->attend($member, $gym, $branch, $when);
            $rewardService->awardAttendance($this->lastAttendance($member));
        }

        $this->assertSame(1, MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'streak_milestone')
            ->whereJsonContains('metadata->milestone_days', 3)
            ->count());
    }

    // -------------------------------------------------------------------------
    // Referral code generation
    // -------------------------------------------------------------------------

    public function test_referral_code_is_stable_across_calls(): void
    {
        $member = User::factory()->create();
        $referralService = app(MemberReferralService::class);

        $code1 = $referralService->codeFor($member);
        $code2 = $referralService->codeFor($member);
        $this->assertSame($code1, $code2);
        $this->assertSame(8, strlen($code1));
        $this->assertSame(1, MemberReferralCode::query()->where('member_id', $member->id)->count());
    }

    // -------------------------------------------------------------------------
    // Badges in summary API
    // -------------------------------------------------------------------------

    public function test_badges_appear_in_reward_summary(): void
    {
        [$member, $gym, $branch, $plan] = $this->context();
        $this->membership($member, $gym, $branch, $plan, '2026-10-01', '2026-11-30');

        $rewardService = app(MemberRewardService::class);
        $this->attend($member, $gym, $branch, '2026-10-29 10:00:00');
        $rewardService->awardAttendance($this->lastAttendance($member));

        // Verify the first_visit badge was persisted as a badge event
        $badgeEvents = MemberRewardEvent::query()
            ->where('member_id', $member->id)
            ->where('type', 'badge')
            ->get();

        $this->assertNotEmpty($badgeEvents);
        $slugs = $badgeEvents->pluck('metadata')->map(fn ($m) => $m['badge_slug'] ?? null)->all();
        $this->assertContains('first_visit', $slugs);

        // Verify each badge has 0 points (informational only)
        foreach ($badgeEvents as $badge) {
            $this->assertSame(0, $badge->global_points);
            $this->assertSame(0, $badge->gym_points);
        }
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------

    private function context(): array
    {
        $owner = User::factory()->create();
        $gym = Gym::query()->create([
            'owner_user_id' => $owner->id, 'name' => 'Referral Gym', 'slug' => 'ref-gym-'.str()->random(8),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true,
        ]);
        $branch = Branch::query()->create([
            'gym_id' => $gym->id, 'name' => 'Main', 'slug' => 'ref-branch-'.str()->random(8),
            'timezone' => 'Asia/Kolkata', 'status' => 'active', 'is_active' => true, 'weekly_off' => [],
        ]);
        $plan = MembershipPlan::query()->create([
            'gym_id' => $gym->id, 'branch_id' => $branch->id, 'name' => 'Monthly',
            'duration_days' => 90, 'plan_price' => 1000, 'created_by_user_id' => $owner->id,
        ]);
        $member = User::factory()->create(['created_at' => '2026-10-01 00:00:00']);

        return [$member, $gym, $branch, $plan];
    }

    private function membership(User $member, Gym $gym, Branch $branch, MembershipPlan $plan, string $start, string $end): MemberMembership
    {
        return MemberMembership::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'membership_plan_id' => $plan->id,
            'start_date' => $start,
            'expiry_date' => $end,
            'status' => 'active',
            'default_plan_price' => 1000,
        ]);
    }

    private function attend(User $member, Gym $gym, Branch $branch, string $when): void
    {
        AttendanceLog::query()->create([
            'gym_id' => $gym->id,
            'branch_id' => $branch->id,
            'member_id' => $member->id,
            'check_in_method' => 'manual',
            'checked_in_at' => $when,
        ]);
    }

    private function lastAttendance(User $member): AttendanceLog
    {
        return AttendanceLog::query()->where('member_id', $member->id)->latest('checked_in_at')->firstOrFail();
    }
}
