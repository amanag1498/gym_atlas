<?php

use App\Http\Controllers\Api\Biometric\DeviceGatewayController;
use App\Http\Controllers\Api\Biometric\EbioServerWebhookController;
use App\Http\Controllers\Api\Chat\TrainerMemberChatController;
use App\Http\Controllers\Api\FoodCatalogController;
use App\Http\Controllers\Api\Gym\Admin\AttendanceController;
use App\Http\Controllers\Api\Gym\Admin\AuditLogController as GymAuditLogController;
use App\Http\Controllers\Api\Gym\Admin\BiometricDeviceController as GymBiometricDeviceController;
use App\Http\Controllers\Api\Gym\Admin\BranchController as GymBranchController;
use App\Http\Controllers\Api\Gym\Admin\DashboardController as GymDashboardController;
use App\Http\Controllers\Api\Gym\Admin\DietPlanController as GymDietPlanController;
use App\Http\Controllers\Api\Gym\Admin\EventController as GymEventController;
use App\Http\Controllers\Api\Gym\Admin\GymCatalogController;
use App\Http\Controllers\Api\Gym\Admin\GymProfileController;
use App\Http\Controllers\Api\Gym\Admin\GymRewardController;
use App\Http\Controllers\Api\Gym\Admin\GymRewardGoalController;
use App\Http\Controllers\Api\Gym\Admin\GymRewardPerkController;
use App\Http\Controllers\Api\Gym\Admin\MemberController as GymMemberController;
use App\Http\Controllers\Api\Gym\Admin\ReportController as GymReportController;
use App\Http\Controllers\Api\Gym\Admin\SelfEnrollmentController as GymSelfEnrollmentApiController;
use App\Http\Controllers\Api\Gym\Admin\SettingController as GymSettingController;
use App\Http\Controllers\Api\Gym\Admin\SmartAttendanceHubController as GymSmartAttendanceHubController;
use App\Http\Controllers\Api\Gym\Admin\StaffController as GymStaffController;
use App\Http\Controllers\Api\Gym\Admin\TrainerController as GymTrainerController;
use App\Http\Controllers\Api\Gym\Admin\TrialRequestController as GymTrialRequestController;
use App\Http\Controllers\Api\Gym\Billing\CompensationController;
use App\Http\Controllers\Api\Gym\Billing\CustomFeeAuditLogController;
use App\Http\Controllers\Api\Gym\Billing\MemberMembershipController;
use App\Http\Controllers\Api\Gym\Billing\MembershipPlanController;
use App\Http\Controllers\Api\Gym\Billing\PaymentController;
use App\Http\Controllers\Api\Gym\Billing\PaymentReceiptController;
use App\Http\Controllers\Api\Gym\Communication\AnnouncementController as GymAnnouncementController;
use App\Http\Controllers\Api\Gym\Communication\AutomationRuleController as GymAutomationRuleController;
use App\Http\Controllers\Api\Gym\Communication\CampaignController as GymCampaignController;
use App\Http\Controllers\Api\Gym\Communication\ReminderController as GymReminderController;
use App\Http\Controllers\Api\Gym\Communication\WhatsAppConnectionController as GymWhatsAppConnectionController;
use App\Http\Controllers\Api\Gym\Communication\WhatsAppInboxController as GymWhatsAppInboxController;
use App\Http\Controllers\Api\Gym\GymContextController;
use App\Http\Controllers\Api\Member\AttendanceController as MemberAttendanceController;
use App\Http\Controllers\Api\Member\DietPlanController as MemberDietPlanController;
use App\Http\Controllers\Api\Member\EventController as MemberEventController;
use App\Http\Controllers\Api\Member\ExerciseCatalogController as MemberExerciseCatalogController;
use App\Http\Controllers\Api\Member\FavoriteGymController;
use App\Http\Controllers\Api\Member\GymSelfEnrollmentController;
use App\Http\Controllers\Api\Member\IndependentTrainerController;
use App\Http\Controllers\Api\Member\MemberContextController;
use App\Http\Controllers\Api\Member\MemberGymController;
use App\Http\Controllers\Api\Member\MemberGymInvitationController;
use App\Http\Controllers\Api\Member\MemberMembershipController as MemberAppMembershipController;
use App\Http\Controllers\Api\Member\MemberProfileController;
use App\Http\Controllers\Api\Member\MemberReferralController;
use App\Http\Controllers\Api\Member\MemberRewardController;
use App\Http\Controllers\Api\Member\MemberRewardPerkController;
use App\Http\Controllers\Api\Member\MemberStepController;
use App\Http\Controllers\Api\Member\MemberTrainerController;
use App\Http\Controllers\Api\Member\ProgressController as MemberProgressController;
use App\Http\Controllers\Api\Member\TrialRequestController;
use App\Http\Controllers\Api\Member\WhatsAppConsentController;
use App\Http\Controllers\Api\Member\WorkoutController as MemberWorkoutController;
use App\Http\Controllers\Api\Member\WorkoutPortabilityController as MemberWorkoutPortabilityController;
use App\Http\Controllers\Api\PlatformAdmin\AnnouncementController as PlatformAnnouncementController;
use App\Http\Controllers\Api\PlatformAdmin\AuditLogController as PlatformAuditLogController;
use App\Http\Controllers\Api\PlatformAdmin\CatalogController;
use App\Http\Controllers\Api\PlatformAdmin\CommunicationAutomationRuleController as PlatformAutomationRuleController;
use App\Http\Controllers\Api\PlatformAdmin\CommunicationCampaignController as PlatformCampaignController;
use App\Http\Controllers\Api\PlatformAdmin\DashboardController as PlatformDashboardController;
use App\Http\Controllers\Api\PlatformAdmin\DietPlanTemplateController as PlatformDietPlanTemplateController;
use App\Http\Controllers\Api\PlatformAdmin\EventController as PlatformEventController;
use App\Http\Controllers\Api\PlatformAdmin\ExerciseController as PlatformExerciseController;
use App\Http\Controllers\Api\PlatformAdmin\ExerciseImportController as PlatformExerciseImportController;
use App\Http\Controllers\Api\PlatformAdmin\FoodCatalogController as PlatformFoodCatalogController;
use App\Http\Controllers\Api\PlatformAdmin\GymController as PlatformGymController;
use App\Http\Controllers\Api\PlatformAdmin\GymOwnerController as PlatformGymOwnerController;
use App\Http\Controllers\Api\PlatformAdmin\IndependentTrainerVerificationController as PlatformIndependentTrainerVerificationController;
use App\Http\Controllers\Api\PlatformAdmin\ListingController as PlatformListingController;
use App\Http\Controllers\Api\PlatformAdmin\PlatformAdminContextController;
use App\Http\Controllers\Api\PlatformAdmin\PlatformRewardController;
use App\Http\Controllers\Api\PlatformAdmin\PrivacyRequestAdminController;
use App\Http\Controllers\Api\PlatformAdmin\ReportController as PlatformReportController;
use App\Http\Controllers\Api\PlatformAdmin\SettingController as PlatformSettingController;
use App\Http\Controllers\Api\PlatformAdmin\UserController as PlatformUserController;
use App\Http\Controllers\Api\PlatformAdmin\WhatsAppConnectionController as PlatformWhatsAppConnectionController;
use App\Http\Controllers\Api\PlatformAdmin\WhatsAppInboxController as PlatformWhatsAppInboxController;
use App\Http\Controllers\Api\PlatformAdmin\WorkoutBookController as PlatformWorkoutBookController;
use App\Http\Controllers\Api\PrivacyConsentController;
use App\Http\Controllers\Api\PrivacyRequestController;
use App\Http\Controllers\Api\Public\AppConfigController;
use App\Http\Controllers\Api\Public\AuthController;
use App\Http\Controllers\Api\Public\DemoAuthController;
use App\Http\Controllers\Api\Public\DiscoveryController;
use App\Http\Controllers\Api\Public\EventController as PublicEventController;
use App\Http\Controllers\Api\Public\FcmTokenController;
use App\Http\Controllers\Api\Public\NotificationController as PublicNotificationController;
use App\Http\Controllers\Api\Public\PublicContextController;
use App\Http\Controllers\Api\Public\TrialRequestController as PublicTrialRequestController;
use App\Http\Controllers\Api\Realtime\RealtimeContextController;
use App\Http\Controllers\Api\SmartAttendance\HubGatewayController as SmartAttendanceHubGatewayController;
use App\Http\Controllers\Api\Trainer\AnnouncementController as TrainerAnnouncementController;
use App\Http\Controllers\Api\Trainer\AssignedMemberController as TrainerAssignedMemberController;
use App\Http\Controllers\Api\Trainer\DietPlanController as TrainerDietPlanController;
use App\Http\Controllers\Api\Trainer\EventController as TrainerEventController;
use App\Http\Controllers\Api\Trainer\ExerciseController as TrainerExerciseController;
use App\Http\Controllers\Api\Trainer\IndependentMemberCoachingController;
use App\Http\Controllers\Api\Trainer\IndependentMemberController;
use App\Http\Controllers\Api\Trainer\TaskController as TrainerTaskController;
use App\Http\Controllers\Api\Trainer\TrainerContextController;
use App\Http\Controllers\Api\Trainer\TrainerGymInvitationController;
use App\Http\Controllers\Api\Trainer\TrainerMemberInvitationController;
use App\Http\Controllers\Api\Trainer\TrainerMemberNoteController;
use App\Http\Controllers\Api\Trainer\TrainerNotificationController;
use App\Http\Controllers\Api\Trainer\TrainerProfileController;
use App\Http\Controllers\Api\Trainer\TrialRequestController as TrainerTrialRequestController;
use App\Http\Controllers\Api\Trainer\WorkoutPlanController as TrainerWorkoutPlanController;
use App\Http\Controllers\Api\Trainer\WorkoutTemplateController as TrainerWorkoutTemplateController;
use App\Http\Controllers\Api\Webhooks\WhatsAppWebhookController;
use Illuminate\Support\Facades\Route;

Route::get('webhooks/whatsapp', [WhatsAppWebhookController::class, 'verify']);
Route::post('webhooks/whatsapp', [WhatsAppWebhookController::class, 'receive']);

Route::prefix('biometric/devices/{deviceUuid}')->middleware('throttle:biometric-device')->group(function (): void {
    Route::post('events', [DeviceGatewayController::class, 'event']);
    Route::post('heartbeat', [DeviceGatewayController::class, 'heartbeat']);
    Route::get('commands', [DeviceGatewayController::class, 'commands']);
    Route::post('commands/{command}/acknowledge', [DeviceGatewayController::class, 'acknowledgeCommand']);
});
Route::prefix('smart-attendance/hubs/{hubUuid}')->middleware('throttle:smart-attendance-hub')->group(function (): void {
    Route::post('activate', [SmartAttendanceHubGatewayController::class, 'activate']);
    Route::post('heartbeat', [SmartAttendanceHubGatewayController::class, 'heartbeat']);
    Route::get('config', [SmartAttendanceHubGatewayController::class, 'config']);
});
Route::post('integrations/essl/ebioserver/{deviceUuid}/{webhookToken}', EbioServerWebhookController::class)
    ->middleware('throttle:biometric-device')
    ->where('webhookToken', '[A-Za-z0-9]{64}');

Route::prefix('public')->group(function (): void {
    Route::get('health', [PublicContextController::class, 'health']);
    Route::get('app-config', AppConfigController::class)->middleware('throttle:60,1');
    Route::get('events/{publicToken}', [PublicEventController::class, 'show'])->whereUuid('publicToken')->middleware('throttle:60,1');
    Route::post('auth/google/login', [AuthController::class, 'googleLogin']);
    Route::post('auth/firebase/login', [AuthController::class, 'firebaseLogin']);
    Route::post('auth/demo/login', DemoAuthController::class)->middleware('throttle:5,1');
    Route::get('discovery/gyms', [DiscoveryController::class, 'index']);
    Route::get('discovery/gyms/nearby', [DiscoveryController::class, 'nearby'])->name('public.discovery.nearby');
    Route::get('discovery/cities/{city}/gyms', [DiscoveryController::class, 'cityGyms']);
    Route::get('discovery/gyms/{slug}', [DiscoveryController::class, 'show']);
    Route::post('trial-requests', [PublicTrialRequestController::class, 'store']);

    Route::middleware(['auth:sanctum', 'active_account'])->group(function (): void {
        Route::get('me', [AuthController::class, 'me']);
        Route::get('realtime/context', RealtimeContextController::class)->middleware('throttle:60,1');
        Route::post('auth/logout', [AuthController::class, 'logout']);
        Route::post('auth/active-role', [AuthController::class, 'switchActiveRole']);
        Route::get('notifications', [PublicNotificationController::class, 'index'])->middleware('core_consent');
        Route::post('notifications/{notification}/read', [PublicNotificationController::class, 'markRead'])->middleware('core_consent');
        Route::post('notifications/{notification}/unread', [PublicNotificationController::class, 'markUnread'])->middleware('core_consent');
        Route::post('notifications/read-all', [PublicNotificationController::class, 'markAllRead'])->middleware('core_consent');
        Route::get('notification-preferences', [PublicNotificationController::class, 'preferences'])->middleware('core_consent');
        Route::put('notification-preferences', [PublicNotificationController::class, 'updatePreferences'])->middleware('core_consent');
        Route::post('app-presence', [FcmTokenController::class, 'presence'])->middleware('core_consent');
        Route::post('fcm-tokens', [FcmTokenController::class, 'store'])->middleware(['core_consent', 'consent:notifications']);
        Route::delete('fcm-tokens', [FcmTokenController::class, 'destroy']);
        Route::get('privacy/consents', [PrivacyConsentController::class, 'index']);
        Route::post('privacy/consents', [PrivacyConsentController::class, 'grant']);
        Route::delete('privacy/consents/{purpose}', [PrivacyConsentController::class, 'withdraw']);
        Route::get('privacy/requests', [PrivacyRequestController::class, 'index']);
        Route::post('privacy/requests', [PrivacyRequestController::class, 'store'])->middleware('throttle:5,1');
    });
});

Route::middleware(['auth:sanctum', 'active_account', 'core_consent'])->group(function (): void {
    Route::get('notifications', [PublicNotificationController::class, 'index']);
    Route::post('notifications/{notification}/read', [PublicNotificationController::class, 'markRead']);
    Route::post('notifications/{notification}/unread', [PublicNotificationController::class, 'markUnread']);
    Route::post('notifications/read-all', [PublicNotificationController::class, 'markAllRead']);
    Route::get('notification-preferences', [PublicNotificationController::class, 'preferences']);
    Route::put('notification-preferences', [PublicNotificationController::class, 'updatePreferences']);
    Route::post('app-presence', [FcmTokenController::class, 'presence']);
    Route::post('fcm-tokens', [FcmTokenController::class, 'store'])->middleware('consent:notifications');
    Route::delete('fcm-tokens', [FcmTokenController::class, 'destroy']);
    Route::get('chat/conversations', [TrainerMemberChatController::class, 'conversations']);
    Route::get('chat/messages', [TrainerMemberChatController::class, 'index']);
    Route::post('chat/messages', [TrainerMemberChatController::class, 'store'])->middleware('throttle:30,1');
    Route::post('chat/read', [TrainerMemberChatController::class, 'markRead'])->middleware('throttle:120,1');
    Route::get('chat/safety', [TrainerMemberChatController::class, 'safetyStatus']);
    Route::post('chat/safety/terms', [TrainerMemberChatController::class, 'acceptSafetyTerms']);
    Route::post('chat/safety/report', [TrainerMemberChatController::class, 'report'])->middleware('throttle:10,1');
    Route::post('chat/safety/block', [TrainerMemberChatController::class, 'block']);
    Route::delete('chat/safety/block/{user}', [TrainerMemberChatController::class, 'unblock']);
});

Route::prefix('internal')
    ->group(function (): void {
        Route::get('chat/health', [TrainerMemberChatController::class, 'internalHealth'])->middleware('throttle:60,1');
        Route::post('chat/messages', [TrainerMemberChatController::class, 'internalStore'])->middleware('throttle:internal-chat-send');
        Route::post('chat/read', [TrainerMemberChatController::class, 'internalRead'])->middleware('throttle:internal-chat-read');
    });

Route::prefix('platform-admin')
    ->middleware([
        'auth:sanctum',
        'active_account',
        'role:platform_admin',
        'active_role:platform_admin',
        'permission:platform.access|platform_admins.view',
    ])
    ->group(function (): void {
        Route::get('dashboard', PlatformDashboardController::class)
            ->middleware('permission:platform.dashboard.view');
        Route::get('reports', [PlatformReportController::class, 'index'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('reports/gyms', [PlatformReportController::class, 'gyms'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('reports/users', [PlatformReportController::class, 'users'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('reports/payments', [PlatformReportController::class, 'payments'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('reports/attendance', [PlatformReportController::class, 'attendance'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('reports/custom-fees', [PlatformReportController::class, 'customFees'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('settings', [PlatformSettingController::class, 'index'])
            ->middleware('permission:platform.dashboard.view');
        Route::put('settings', [PlatformSettingController::class, 'update'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('audit-logs', [PlatformAuditLogController::class, 'index'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('rewards/overview', [PlatformRewardController::class, 'overview'])
            ->middleware('permission:platform.dashboard.view');
        Route::put('rewards/gyms/{gym}', [PlatformRewardController::class, 'updateGym'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('rewards/goals', [PlatformRewardController::class, 'goals'])
            ->middleware('permission:platform.dashboard.view');
        Route::post('rewards/goals', [PlatformRewardController::class, 'storeGoal'])
            ->middleware('permission:platform.dashboard.view');
        Route::put('rewards/goals/{goal}', [PlatformRewardController::class, 'updateGoal'])
            ->middleware('permission:platform.dashboard.view');
        Route::post('rewards/goals/{goal}/toggle', [PlatformRewardController::class, 'toggleGoal'])
            ->middleware('permission:platform.dashboard.view');
        Route::delete('rewards/goals/{goal}', [PlatformRewardController::class, 'destroyGoal'])
            ->middleware('permission:platform.dashboard.view');
        Route::get('context', PlatformAdminContextController::class);
        Route::get('communications/whatsapp', [PlatformWhatsAppConnectionController::class, 'show'])
            ->middleware('permission:communications.view|platform.communications.manage');
        Route::post('communications/whatsapp/connect', [PlatformWhatsAppConnectionController::class, 'connect'])
            ->middleware('permission:platform.communications.manage');
        Route::post('communications/whatsapp/onboarding-session', [PlatformWhatsAppConnectionController::class, 'onboardingSession'])
            ->middleware('permission:platform.communications.manage');
        Route::post('communications/whatsapp/sync-templates', [PlatformWhatsAppConnectionController::class, 'syncTemplates'])
            ->middleware('permission:platform.communications.manage');
        Route::post('communications/whatsapp/templates', [PlatformWhatsAppConnectionController::class, 'storeTemplate'])
            ->middleware('permission:platform.communications.manage');
        Route::put('communications/whatsapp/templates/{template}', [PlatformWhatsAppConnectionController::class, 'updateTemplate'])
            ->middleware('permission:platform.communications.manage');
        Route::delete('communications/whatsapp', [PlatformWhatsAppConnectionController::class, 'disconnect'])
            ->middleware('permission:platform.communications.manage');
        Route::get('communications/whatsapp/inbox', [PlatformWhatsAppInboxController::class, 'index'])
            ->middleware('permission:communications.view');
        Route::get('communications/whatsapp/inbox/{conversation}', [PlatformWhatsAppInboxController::class, 'show'])
            ->middleware('permission:communications.view');
        Route::post('communications/whatsapp/inbox/{conversation}/reply', [PlatformWhatsAppInboxController::class, 'reply'])
            ->middleware('permission:platform.communications.manage');
        Route::get('communications/campaigns', [PlatformCampaignController::class, 'index'])
            ->middleware('permission:communications.view');
        Route::post('communications/campaigns', [PlatformCampaignController::class, 'store'])
            ->middleware('permission:platform.communications.manage');
        Route::get('communications/campaigns/{campaign}/preview', [PlatformCampaignController::class, 'preview'])
            ->middleware('permission:communications.view');
        Route::post('communications/campaigns/{campaign}/send', [PlatformCampaignController::class, 'send'])
            ->middleware('permission:platform.communications.manage');
        Route::post('communications/campaigns/{campaign}/cancel', [PlatformCampaignController::class, 'cancel'])
            ->middleware('permission:platform.communications.manage');
        Route::get('communications/automations', [PlatformAutomationRuleController::class, 'index'])
            ->middleware('permission:communications.view');
        Route::get('communications/notification-types', [PlatformAutomationRuleController::class, 'types'])
            ->middleware('permission:communications.view');
        Route::put('communications/automations', [PlatformAutomationRuleController::class, 'store'])
            ->middleware('permission:platform.communications.manage');
        Route::get('gyms', [PlatformGymController::class, 'index'])
            ->middleware('permission:platform.gyms.view');
        Route::post('gyms', [PlatformGymController::class, 'store'])
            ->middleware('permission:platform.gyms.manage');
        Route::get('gyms/{gym}', [PlatformGymController::class, 'show'])
            ->middleware('permission:platform.gyms.view');
        Route::put('gyms/{gym}', [PlatformGymController::class, 'update'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/approve', [PlatformGymController::class, 'approve'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/reject', [PlatformGymController::class, 'reject'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/activate', [PlatformGymController::class, 'activate'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/deactivate', [PlatformGymController::class, 'deactivate'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/verify', [PlatformGymController::class, 'verify'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/feature', [PlatformGymController::class, 'feature'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/promote', [PlatformGymController::class, 'promote'])
            ->middleware('permission:platform.gyms.manage');
        Route::post('gyms/{gym}/hide-listing', [PlatformGymController::class, 'hideListing'])
            ->middleware('permission:platform.public_listings.manage');
        Route::post('gyms/{gym}/show-listing', [PlatformGymController::class, 'showListing'])
            ->middleware('permission:platform.public_listings.manage');
        Route::patch('gyms/{gym}/approval', [PlatformGymController::class, 'updateApproval'])
            ->middleware('permission:platform.gyms.manage');
        Route::patch('gyms/{gym}/status', [PlatformGymController::class, 'updateStatus'])
            ->middleware('permission:platform.gyms.manage');
        Route::patch('gyms/{gym}/verification', [PlatformGymController::class, 'updateVerification'])
            ->middleware('permission:platform.gyms.manage');
        Route::patch('gyms/{gym}/listing-flags', [PlatformGymController::class, 'updateListingFlags'])
            ->middleware('permission:platform.gyms.manage');
        Route::patch('gyms/{gym}/public-listing', [PlatformGymController::class, 'updatePublicListing'])
            ->middleware('permission:platform.public_listings.manage');
        Route::get('listings', [PlatformListingController::class, 'index'])
            ->middleware('permission:platform.public_listings.manage');
        Route::get('featured-gyms', [PlatformListingController::class, 'featured'])
            ->middleware('permission:platform.public_listings.manage');
        Route::get('promoted-gyms', [PlatformListingController::class, 'promoted'])
            ->middleware('permission:platform.public_listings.manage');
        Route::get('gym-owners', [PlatformGymOwnerController::class, 'index'])
            ->middleware('permission:platform.users.view');
        Route::post('gym-owners', [PlatformGymOwnerController::class, 'store'])
            ->middleware('permission:platform.users.view');
        Route::get('gym-owners/{user}', [PlatformGymOwnerController::class, 'show'])
            ->middleware('permission:platform.users.view');
        Route::put('gym-owners/{user}', [PlatformGymOwnerController::class, 'update'])
            ->middleware('permission:platform.users.view');
        Route::post('gym-owners/{user}/activate', [PlatformGymOwnerController::class, 'activate'])
            ->middleware('permission:platform.users.view');
        Route::post('gym-owners/{user}/deactivate', [PlatformGymOwnerController::class, 'deactivate'])
            ->middleware('permission:platform.users.view');
        Route::get('users', [PlatformUserController::class, 'index'])
            ->middleware('permission:platform.users.view');
        Route::get('privacy-requests', [PrivacyRequestAdminController::class, 'index'])
            ->middleware('permission:platform.users.view');
        Route::patch('privacy-requests/{privacyRequest}', [PrivacyRequestAdminController::class, 'update'])
            ->middleware('permission:platform.users.view');
        Route::get('trainer-verifications', [PlatformIndependentTrainerVerificationController::class, 'index'])
            ->middleware('permission:platform.users.view');
        Route::get('trainer-verifications/{trainerProfile}', [PlatformIndependentTrainerVerificationController::class, 'show'])
            ->middleware('permission:platform.users.view');
        Route::patch('trainer-verifications/{trainerProfile}', [PlatformIndependentTrainerVerificationController::class, 'update'])
            ->middleware('permission:platform.users.view');
        Route::get('trainers', [PlatformUserController::class, 'trainers'])
            ->middleware('permission:platform.users.view');
        Route::get('members', [PlatformUserController::class, 'members'])
            ->middleware('permission:platform.users.view');
        Route::get('users/{user}', [PlatformUserController::class, 'show'])
            ->middleware('permission:platform.users.view');
        Route::get('workout-books', [PlatformWorkoutBookController::class, 'index'])
            ->middleware('permission:workout_template.view');
        Route::post('workout-books', [PlatformWorkoutBookController::class, 'store'])
            ->middleware('permission:workout_template.manage');
        Route::get('workout-books/{workoutBook}', [PlatformWorkoutBookController::class, 'show'])
            ->middleware('permission:workout_template.view');
        Route::put('workout-books/{workoutBook}', [PlatformWorkoutBookController::class, 'update'])
            ->middleware('permission:workout_template.manage');
        Route::delete('workout-books/{workoutBook}', [PlatformWorkoutBookController::class, 'destroy'])
            ->middleware('permission:workout_template.manage');
        Route::get('diet-templates', [PlatformDietPlanTemplateController::class, 'index'])
            ->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::post('diet-templates', [PlatformDietPlanTemplateController::class, 'store'])
            ->middleware('permission:diet_plan.manage');
        Route::get('diet-templates/{dietPlanTemplate}', [PlatformDietPlanTemplateController::class, 'show'])
            ->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::put('diet-templates/{dietPlanTemplate}', [PlatformDietPlanTemplateController::class, 'update'])
            ->middleware('permission:diet_plan.manage');
        Route::get('food-catalog', [PlatformFoodCatalogController::class, 'index'])
            ->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::post('food-catalog', [PlatformFoodCatalogController::class, 'store'])
            ->middleware('permission:diet_plan.manage');
        Route::put('food-catalog/{foodCatalogItem}', [PlatformFoodCatalogController::class, 'update'])
            ->middleware('permission:diet_plan.manage');
        Route::post('users/{user}/activate', [PlatformUserController::class, 'activate'])
            ->middleware('permission:platform.users.view');
        Route::post('users/{user}/deactivate', [PlatformUserController::class, 'deactivate'])
            ->middleware('permission:platform.users.view');
        Route::get('cities', [CatalogController::class, 'cities'])
            ->middleware('permission:platform.locations.manage');
        Route::post('cities', [CatalogController::class, 'storeCity'])
            ->middleware('permission:platform.locations.manage');
        Route::put('cities/{city}', [CatalogController::class, 'updateCity'])
            ->middleware('permission:platform.locations.manage');
        Route::delete('cities/{city}', [CatalogController::class, 'deleteCity'])
            ->middleware('permission:platform.locations.manage');
        Route::get('facilities', [CatalogController::class, 'facilities'])
            ->middleware('permission:platform.facilities.manage');
        Route::post('facilities', [CatalogController::class, 'storeFacility'])
            ->middleware('permission:platform.facilities.manage');
        Route::get('facilities/{facility}', [CatalogController::class, 'showFacility'])
            ->middleware('permission:platform.facilities.manage');
        Route::put('facilities/{facility}', [CatalogController::class, 'updateFacility'])
            ->middleware('permission:platform.facilities.manage');
        Route::post('facilities/{facility}/toggle-status', [CatalogController::class, 'toggleFacilityStatus'])
            ->middleware('permission:platform.facilities.manage');
        Route::delete('facilities/{facility}', [CatalogController::class, 'deleteFacility'])
            ->middleware('permission:platform.facilities.manage');
        Route::get('fitness-goals', [CatalogController::class, 'fitnessGoals'])
            ->middleware('permission:platform.fitness_goals.manage');
        Route::post('fitness-goals', [CatalogController::class, 'storeFitnessGoal'])
            ->middleware('permission:platform.fitness_goals.manage');
        Route::get('fitness-goals/{fitnessGoal}', [CatalogController::class, 'showFitnessGoal'])
            ->middleware('permission:platform.fitness_goals.manage');
        Route::put('fitness-goals/{fitnessGoal}', [CatalogController::class, 'updateFitnessGoal'])
            ->middleware('permission:platform.fitness_goals.manage');
        Route::post('fitness-goals/{fitnessGoal}/toggle-status', [CatalogController::class, 'toggleFitnessGoalStatus'])
            ->middleware('permission:platform.fitness_goals.manage');
        Route::delete('fitness-goals/{fitnessGoal}', [CatalogController::class, 'deleteFitnessGoal'])
            ->middleware('permission:platform.fitness_goals.manage');
        Route::get('trainer-specializations', [CatalogController::class, 'trainerSpecializations'])
            ->middleware('permission:platform.users.view');
        Route::post('trainer-specializations', [CatalogController::class, 'storeTrainerSpecialization'])
            ->middleware('permission:platform.users.view');
        Route::get('trainer-specializations/{trainerSpecialization}', [CatalogController::class, 'showTrainerSpecialization'])
            ->middleware('permission:platform.users.view');
        Route::put('trainer-specializations/{trainerSpecialization}', [CatalogController::class, 'updateTrainerSpecialization'])
            ->middleware('permission:platform.users.view');
        Route::post('trainer-specializations/{trainerSpecialization}/toggle-status', [CatalogController::class, 'toggleTrainerSpecializationStatus'])
            ->middleware('permission:platform.users.view');
        Route::delete('trainer-specializations/{trainerSpecialization}', [CatalogController::class, 'deleteTrainerSpecialization'])
            ->middleware('permission:platform.users.view');
        Route::get('banners', [CatalogController::class, 'banners'])
            ->middleware('permission:platform.banners.manage');
        Route::post('banners', [CatalogController::class, 'storeBanner'])
            ->middleware('permission:platform.banners.manage');
        Route::put('banners/{banner}', [CatalogController::class, 'updateBanner'])
            ->middleware('permission:platform.banners.manage');
        Route::delete('banners/{banner}', [CatalogController::class, 'deleteBanner'])
            ->middleware('permission:platform.banners.manage');
        Route::get('exercises', [PlatformExerciseController::class, 'index'])
            ->middleware('permission:exercise.view|exercise.manage');
        Route::get('exercise-imports', [PlatformExerciseImportController::class, 'index'])
            ->middleware('permission:exercise.view|exercise.manage');
        Route::get('exercise-imports/{exerciseImportBatch}', [PlatformExerciseImportController::class, 'show'])
            ->middleware('permission:exercise.view|exercise.manage');
        Route::post('exercise-imports/{exerciseImportBatch}/publish', [PlatformExerciseImportController::class, 'publish'])
            ->middleware('permission:exercise.manage');
        Route::post('exercises', [PlatformExerciseController::class, 'store'])
            ->middleware('permission:exercise.manage');
        Route::put('exercises/{exercise}', [PlatformExerciseController::class, 'update'])
            ->middleware('permission:exercise.manage');
        Route::get('exercises/{exercise}/substitutions', [PlatformExerciseController::class, 'substitutions'])
            ->middleware('permission:exercise.view|exercise.manage');
        Route::post('exercises/{exercise}/substitutions', [PlatformExerciseController::class, 'storeSubstitution'])
            ->middleware('permission:exercise.manage');
        Route::delete('exercise-substitutions/{exerciseSubstitution}', [PlatformExerciseController::class, 'destroySubstitution'])
            ->middleware('permission:exercise.manage');
        Route::get('announcements', [PlatformAnnouncementController::class, 'index'])
            ->middleware('permission:announcement.view|announcement.manage');
        Route::post('announcements', [PlatformAnnouncementController::class, 'store'])
            ->middleware('permission:announcement.manage');
        Route::get('events', [PlatformEventController::class, 'index'])->middleware('permission:event.view');
        Route::post('events', [PlatformEventController::class, 'store'])->middleware('permission:event.manage');
        Route::put('events/{event}', [PlatformEventController::class, 'update'])->middleware('permission:event.manage');
        Route::post('events/{event}/cancel', [PlatformEventController::class, 'cancel'])->middleware('permission:event.manage');
        Route::get('events/{event}/bookings', [PlatformEventController::class, 'roster'])->middleware('permission:event_booking.view');
        Route::put('events/{event}/bookings/{booking}/attendance', [PlatformEventController::class, 'attendance'])->middleware('permission:event.check_in');
    });

Route::prefix('gym')
    ->middleware([
        'auth:sanctum',
        'active_account',
        'role:platform_admin|gym_owner|branch_manager|gym_staff',
        'active_role:platform_admin,gym_owner,branch_manager,gym_staff',
        'permission:gym.view',
        'gym_scope',
        'branch_scope',
    ])
    ->group(function (): void {
        Route::get('dashboard', GymDashboardController::class)
            ->middleware('permission:gym.dashboard.view');
        Route::get('diet-plans', [GymDietPlanController::class, 'index'])->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::get('food-catalog', FoodCatalogController::class)->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::post('diet-plans', [GymDietPlanController::class, 'store'])->middleware('permission:diet_plan.manage');
        Route::get('diet-templates', [GymDietPlanController::class, 'templates'])->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::post('diet-templates/{dietPlanTemplate}/assign', [GymDietPlanController::class, 'assignTemplate'])->middleware('permission:diet_plan.manage');
        Route::get('diet-plans/{dietPlan}', [GymDietPlanController::class, 'show'])->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::put('diet-plans/{dietPlan}', [GymDietPlanController::class, 'update'])->middleware('permission:diet_plan.manage');
        Route::delete('diet-plans/{dietPlan}', [GymDietPlanController::class, 'destroy'])->middleware('permission:diet_plan.manage');
        Route::get('context', GymContextController::class);
        Route::get('facilities', [GymCatalogController::class, 'facilities'])
            ->middleware('permission:gym.view|branch.view');
        Route::get('cities', [GymCatalogController::class, 'cities'])
            ->middleware('permission:gym.view|branch.view');
        Route::get('profile', [GymProfileController::class, 'show'])
            ->middleware('permission:gym.view');
        Route::put('profile', [GymProfileController::class, 'update'])
            ->middleware('permission:gym.profile.manage');
        Route::get('public-listing-settings', [GymProfileController::class, 'publicListingSettings'])
            ->middleware('permission:gym.view');
        Route::put('public-listing-settings', [GymProfileController::class, 'updatePublicListingSettings'])
            ->middleware('permission:gym.profile.manage');
        Route::get('settings', [GymSettingController::class, 'index']);
        Route::put('settings', [GymSettingController::class, 'update']);
        Route::get('rewards/overview', [GymRewardController::class, 'overview']);
        Route::put('rewards/settings', [GymRewardController::class, 'updateSettings']);
        Route::get('rewards/members', [GymRewardController::class, 'members']);
        Route::put('rewards/branches/{branch}/weekly-off', [GymRewardController::class, 'updateWeeklyOff']);
        Route::get('rewards/closures', [GymRewardController::class, 'closures']);
        Route::post('rewards/closures', [GymRewardController::class, 'storeClosure']);
        Route::delete('rewards/closures/{closure}', [GymRewardController::class, 'destroyClosure']);
        Route::get('rewards/awards', [GymRewardController::class, 'awards']);
        Route::post('rewards/awards', [GymRewardController::class, 'award']);
        Route::post('rewards/awards/{event}/reverse', [GymRewardController::class, 'reverseAward']);
        Route::get('rewards/perks', [GymRewardPerkController::class, 'index']);
        Route::post('rewards/perks', [GymRewardPerkController::class, 'store']);
        Route::post('rewards/perks/{perk}/disable', [GymRewardPerkController::class, 'disable']);
        Route::post('rewards/perk-claims/{claim}/fulfill', [GymRewardPerkController::class, 'fulfill']);
        Route::get('rewards/goals', [GymRewardGoalController::class, 'index']);
        Route::post('rewards/goals', [GymRewardGoalController::class, 'store']);
        Route::put('rewards/goals/{goal}', [GymRewardGoalController::class, 'update']);
        Route::post('rewards/goals/{goal}/toggle', [GymRewardGoalController::class, 'toggle']);
        Route::delete('rewards/goals/{goal}', [GymRewardGoalController::class, 'destroy']);
        Route::get('rewards/ledger', [GymRewardController::class, 'ledger']);
        Route::get('self-enrollment', [GymSelfEnrollmentApiController::class, 'index'])
            ->middleware('permission:member.manage');
        Route::post('self-enrollment/{link}/toggle', [GymSelfEnrollmentApiController::class, 'toggle'])
            ->middleware('permission:member.manage');
        Route::post('self-enrollment/{link}/rotate', [GymSelfEnrollmentApiController::class, 'rotate'])
            ->middleware('permission:member.manage');
        Route::get('self-enrollment/{link}/qr.svg', [GymSelfEnrollmentApiController::class, 'qr'])
            ->middleware('permission:member.manage');
        Route::get('audit-logs', [GymAuditLogController::class, 'index']);
        Route::get('audit-logs/export', [GymAuditLogController::class, 'export']);
        Route::get('branches', [GymBranchController::class, 'index'])
            ->middleware('permission:branch.view');
        Route::post('branches', [GymBranchController::class, 'store'])
            ->middleware('permission:branch.manage');
        Route::get('branches/{branch}', [GymBranchController::class, 'show'])
            ->middleware('permission:branch.view');
        Route::put('branches/{branch}', [GymBranchController::class, 'update'])
            ->middleware('permission:branch.manage');
        Route::delete('branches/{branch}', [GymBranchController::class, 'destroy'])
            ->middleware('permission:branch.manage');
        Route::post('branches/{branch}/toggle-status', [GymBranchController::class, 'toggleStatus'])
            ->middleware('permission:branch.manage');
        Route::get('staff/eligible-users', [GymStaffController::class, 'eligibleUsers'])
            ->middleware('permission:staff.manage');
        Route::get('staff', [GymStaffController::class, 'index'])
            ->middleware('permission:staff.manage');
        Route::post('staff', [GymStaffController::class, 'store'])
            ->middleware('permission:staff.manage');
        Route::get('staff/{staff}', [GymStaffController::class, 'show'])
            ->middleware('permission:staff.manage');
        Route::put('staff/{staff}', [GymStaffController::class, 'update'])
            ->middleware('permission:staff.manage');
        Route::post('staff/{staff}/activate', [GymStaffController::class, 'activate'])
            ->middleware('permission:staff.manage');
        Route::post('staff/{staff}/deactivate', [GymStaffController::class, 'deactivate'])
            ->middleware('permission:staff.manage');
        Route::delete('staff/{staff}', [GymStaffController::class, 'destroy'])
            ->middleware('permission:staff.manage');
        Route::get('trainers/eligible-users', [GymTrainerController::class, 'eligibleUsers'])
            ->middleware('permission:trainer.manage');
        Route::get('trainers', [GymTrainerController::class, 'index'])
            ->middleware('permission:trainer.view');
        Route::post('trainers', [GymTrainerController::class, 'store'])
            ->middleware('permission:trainer.manage');
        Route::get('trainers/{trainer}', [GymTrainerController::class, 'show'])
            ->middleware('permission:trainer.view');
        Route::put('trainers/{trainer}', [GymTrainerController::class, 'update'])
            ->middleware('permission:trainer.manage');
        Route::post('trainers/{trainer}/activate', [GymTrainerController::class, 'activate'])
            ->middleware('permission:trainer.manage');
        Route::post('trainers/{trainer}/deactivate', [GymTrainerController::class, 'deactivate'])
            ->middleware('permission:trainer.manage');
        Route::post('trainers/{trainer}/assign-members', [GymTrainerController::class, 'assignMembers'])
            ->middleware('permission:trainer.manage');
        Route::delete('trainers/{trainer}', [GymTrainerController::class, 'destroy'])
            ->middleware('permission:trainer.manage');
        Route::get('members/eligible-users', [GymMemberController::class, 'eligibleUsers'])
            ->middleware('permission:member.manage|membership.manage');
        Route::get('members/export', [GymMemberController::class, 'export'])
            ->middleware('permission:member.view');
        Route::post('members/import/preview', [GymMemberController::class, 'previewImport'])
            ->middleware('permission:member.manage|membership.manage');
        Route::post('members/import', [GymMemberController::class, 'import'])
            ->middleware('permission:member.manage|membership.manage');
        Route::get('members', [GymMemberController::class, 'index'])
            ->middleware('permission:member.view');
        Route::post('members', [GymMemberController::class, 'store'])
            ->middleware('permission:member.manage');
        Route::get('members/{member}', [GymMemberController::class, 'show'])
            ->middleware('permission:member.view');
        Route::put('members/{member}', [GymMemberController::class, 'update'])
            ->middleware('permission:member.manage');
        Route::post('members/{member}/activate', [GymMemberController::class, 'activate'])
            ->middleware('permission:member.manage');
        Route::post('members/{member}/deactivate', [GymMemberController::class, 'deactivate'])
            ->middleware('permission:member.manage');
        Route::post('members/{member}/assign-trainer', [GymMemberController::class, 'assignTrainer'])
            ->middleware('permission:member.manage');
        Route::delete('members/{member}', [GymMemberController::class, 'destroy'])
            ->middleware('permission:member.manage');
        Route::get('attendance', [AttendanceController::class, 'index'])
            ->middleware('permission:attendance.view|attendance.manage');
        Route::get('attendance/today', [AttendanceController::class, 'today'])
            ->middleware('permission:attendance.view|attendance.manage');
        Route::get('attendance/branch-summary', [AttendanceController::class, 'branchWise'])
            ->middleware('permission:attendance.view|attendance.manage');
        Route::get('attendance/members/{member}', [AttendanceController::class, 'memberHistory'])
            ->middleware('permission:attendance.view|attendance.manage');
        Route::get('members/{member}/attendance', [AttendanceController::class, 'memberHistory'])
            ->middleware('permission:attendance.view|attendance.manage');
        Route::post('attendance/manual', [AttendanceController::class, 'manual'])
            ->middleware('permission:attendance.manage');
        Route::post('attendance/biometric-scan', [AttendanceController::class, 'biometricScan'])
            ->middleware('permission:attendance.manage');
        Route::get('attendance/corrections', [AttendanceController::class, 'corrections'])
            ->middleware('permission:attendance.view|attendance.manage');
        Route::post('attendance/corrections', [AttendanceController::class, 'storeCorrection'])
            ->middleware('permission:attendance.manage');
        Route::post('attendance/corrections/{correction}/approve', [AttendanceController::class, 'approveCorrection'])
            ->middleware('permission:attendance.manage');
        Route::post('attendance/corrections/{correction}/reject', [AttendanceController::class, 'rejectCorrection'])
            ->middleware('permission:attendance.manage');
        Route::post('attendance/{attendanceLog}/checkout', [AttendanceController::class, 'checkout'])
            ->middleware('permission:attendance.manage');
        Route::post('biometric-events/{event}/resolve', [GymBiometricDeviceController::class, 'resolveEvent'])
            ->middleware('permission:attendance.manage');
        Route::get('biometric-devices', [GymBiometricDeviceController::class, 'index'])
            ->middleware('permission:attendance.manage');
        Route::post('biometric-devices', [GymBiometricDeviceController::class, 'store'])
            ->middleware('permission:attendance.manage');
        Route::put('biometric-devices/{device}', [GymBiometricDeviceController::class, 'update'])
            ->middleware('permission:attendance.manage');
        Route::post('biometric-devices/{device}/toggle', [GymBiometricDeviceController::class, 'toggle'])
            ->middleware('permission:attendance.manage');
        Route::post('biometric-devices/{device}/rotate-secret', [GymBiometricDeviceController::class, 'rotateSecret'])
            ->middleware('permission:attendance.manage');
        Route::post('biometric-devices/{device}/test-connection', [GymBiometricDeviceController::class, 'testConnection'])
            ->middleware('permission:attendance.manage');
        Route::get('members/{member}/biometric-enrollments', [GymBiometricDeviceController::class, 'member'])
            ->middleware('permission:attendance.manage');
        Route::post('members/{member}/biometric-enrollments', [GymBiometricDeviceController::class, 'enroll'])
            ->middleware('permission:attendance.manage');
        Route::post('biometric-enrollments/{link}/confirm', [GymBiometricDeviceController::class, 'confirm'])
            ->middleware('permission:attendance.manage');
        Route::post('biometric-enrollments/{link}/revoke', [GymBiometricDeviceController::class, 'revoke'])
            ->middleware('permission:attendance.manage');
        Route::get('smart-attendance-hubs', [GymSmartAttendanceHubController::class, 'index'])
            ->middleware('permission:attendance.manage');
        Route::post('smart-attendance-hubs', [GymSmartAttendanceHubController::class, 'store'])
            ->middleware('permission:attendance.manage');
        Route::put('smart-attendance-hubs/{hub}', [GymSmartAttendanceHubController::class, 'update'])
            ->middleware('permission:attendance.manage');
        Route::post('smart-attendance-hubs/{hub}/toggle', [GymSmartAttendanceHubController::class, 'toggle'])
            ->middleware('permission:attendance.manage');
        Route::post('smart-attendance-hubs/{hub}/rotate-secret', [GymSmartAttendanceHubController::class, 'rotateSecret'])
            ->middleware('permission:attendance.manage');
        Route::get('membership-plans', [MembershipPlanController::class, 'index'])
            ->middleware('permission:membership_plan.view|membership_plan.manage');
        Route::post('membership-plans', [MembershipPlanController::class, 'store'])
            ->middleware('permission:membership_plan.manage');
        Route::get('membership-plans/{membershipPlan}', [MembershipPlanController::class, 'show'])
            ->middleware('permission:membership_plan.view|membership_plan.manage');
        Route::put('membership-plans/{membershipPlan}', [MembershipPlanController::class, 'update'])
            ->middleware('permission:membership_plan.manage');
        Route::post('membership-plans/{membershipPlan}/activate', [MembershipPlanController::class, 'activate'])
            ->middleware('permission:membership_plan.manage');
        Route::post('membership-plans/{membershipPlan}/deactivate', [MembershipPlanController::class, 'deactivate'])
            ->middleware('permission:membership_plan.manage');
        Route::get('member-memberships', [MemberMembershipController::class, 'index'])
            ->middleware('permission:membership.view|membership.manage|payment.view|payment.manage');
        Route::get('custom-fees', [MemberMembershipController::class, 'customFeesIndex'])
            ->middleware('permission:membership.view|membership.manage|payment.view|payment.manage');
        Route::get('custom-fees/audit-logs', [MemberMembershipController::class, 'customFeeAuditLogs'])
            ->middleware('permission:membership.view|membership.manage|payment.view|payment.manage');
        Route::post('member-memberships', [MemberMembershipController::class, 'store'])
            ->middleware('permission:membership.manage');
        Route::get('member-memberships/{memberMembership}', [MemberMembershipController::class, 'show'])
            ->middleware('permission:membership.view|membership.manage|payment.view|payment.manage');
        Route::put('member-memberships/{memberMembership}/commissions', [CompensationController::class, 'updateMembership'])
            ->middleware('permission:payment.manage|membership.manage');
        Route::post('member-memberships/{memberMembership}/custom-fee', [MemberMembershipController::class, 'updateCustomFee']);
        Route::post('member-memberships/{memberMembership}/renew', [MemberMembershipController::class, 'renew'])
            ->middleware('permission:membership.manage');
        Route::post('member-memberships/{memberMembership}/freeze', [MemberMembershipController::class, 'freeze'])
            ->middleware('permission:membership.manage');
        Route::post('member-memberships/{memberMembership}/reactivate', [MemberMembershipController::class, 'reactivate'])
            ->middleware('permission:membership.manage');
        Route::post('member-memberships/{memberMembership}/extend', [MemberMembershipController::class, 'extend'])
            ->middleware('permission:membership.manage');
        Route::post('member-memberships/{memberMembership}/cancel', [MemberMembershipController::class, 'cancel'])
            ->middleware('permission:membership.manage');
        Route::get('compensation', [CompensationController::class, 'index'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('compensation/recipients', [CompensationController::class, 'recipients'])
            ->middleware('permission:payment.view|payment.manage|membership.view|membership.manage');
        Route::post('compensation/profiles', [CompensationController::class, 'storeProfile'])
            ->middleware('permission:payment.manage');
        Route::post('compensation/generate', [CompensationController::class, 'generate'])
            ->middleware('permission:payment.manage');
        Route::get('compensation/statements/{statement}', [CompensationController::class, 'showStatement'])
            ->middleware('permission:payment.view|payment.manage');
        Route::post('compensation/statements/{statement}/pay', [CompensationController::class, 'pay'])
            ->middleware('permission:payment.manage');
        Route::get('memberships', [MemberMembershipController::class, 'index'])
            ->middleware('permission:membership.view|membership.manage|payment.view|payment.manage');
        Route::get('members/{member}/custom-fee', [MemberMembershipController::class, 'customFeeForMember'])
            ->middleware('permission:membership.view|membership.manage|payment.view|payment.manage');
        Route::post('members/{member}/custom-fee', [MemberMembershipController::class, 'updateCustomFeeForMember']);
        Route::post('members/{member}/assign-membership', [MemberMembershipController::class, 'assignForMember'])
            ->middleware('permission:membership.manage');
        Route::post('memberships/{memberMembership}/renew', [MemberMembershipController::class, 'renew'])
            ->middleware('permission:membership.manage');
        Route::post('memberships/{memberMembership}/freeze', [MemberMembershipController::class, 'freeze'])
            ->middleware('permission:membership.manage');
        Route::post('memberships/{memberMembership}/reactivate', [MemberMembershipController::class, 'reactivate'])
            ->middleware('permission:membership.manage');
        Route::post('memberships/{memberMembership}/extend', [MemberMembershipController::class, 'extend'])
            ->middleware('permission:membership.manage');
        Route::post('memberships/{memberMembership}/cancel', [MemberMembershipController::class, 'cancel'])
            ->middleware('permission:membership.manage');
        Route::get('member-memberships/{memberMembership}/custom-fee-audits', [CustomFeeAuditLogController::class, 'index'])
            ->middleware('permission:membership.view|membership.manage|payment.view|payment.manage');
        Route::get('payments', [PaymentController::class, 'index'])
            ->middleware('permission:payment.view|payment.manage');
        Route::post('payments', [PaymentController::class, 'store'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('payments/reports', [PaymentController::class, 'reports'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('payments/ledger-entries/export', [PaymentController::class, 'exportLedgerEntries'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('payments/ledger-entries', [PaymentController::class, 'ledgerEntries'])
            ->middleware('permission:payment.view|payment.manage');
        Route::post('payments/ledger-entries', [PaymentController::class, 'storeLedgerEntry'])
            ->middleware('permission:payment.manage');
        Route::post('payments/ledger-entries/{ledgerEntry}/reverse', [PaymentController::class, 'reverseLedgerEntry'])
            ->middleware('permission:payment.manage');
        Route::get('reports', [GymReportController::class, 'index']);
        Route::get('reports/revenue', [GymReportController::class, 'revenue']);
        Route::get('reports/dues', [GymReportController::class, 'dues']);
        Route::get('reports/memberships', [GymReportController::class, 'memberships']);
        Route::get('reports/attendance', [GymReportController::class, 'attendance']);
        Route::get('reports/trainers', [GymReportController::class, 'trainers']);
        Route::get('reports/custom-fees', [GymReportController::class, 'customFees']);
        Route::get('reports/leads', [GymReportController::class, 'leads']);
        Route::get('reports/inactive-members', [GymReportController::class, 'inactiveMembers']);
        Route::get('reports/branch-comparison', [GymReportController::class, 'branchComparison']);
        Route::get('reports/export/{type}', [GymReportController::class, 'export']);
        Route::get('payments/{payment}', [PaymentController::class, 'show'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('dues', [PaymentController::class, 'dues'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('members/{member}/payments', [PaymentController::class, 'memberPayments'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('member-memberships/{memberMembership}/payments', [PaymentController::class, 'history'])
            ->middleware('permission:payment.view|payment.manage');
        Route::post('member-memberships/{memberMembership}/payments', [PaymentController::class, 'storeForMembership'])
            ->middleware('permission:payment.view|payment.manage');
        Route::post('member-memberships/{memberMembership}/mark-paid', [PaymentController::class, 'markPaid'])
            ->middleware('permission:payment.view|payment.manage');
        Route::post('member-memberships/{memberMembership}/mark-unpaid', [PaymentController::class, 'markUnpaid'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('payments/{payment}/receipt', [PaymentReceiptController::class, 'show'])
            ->middleware('permission:payment.view|payment.manage');
        Route::get('payments/{payment}/invoice', [PaymentController::class, 'invoice'])
            ->middleware('permission:payment.view|payment.manage');
        Route::post('payments/{payment}/reverse', [PaymentController::class, 'reverse'])
            ->middleware('permission:payment.manage');
        Route::get('announcements', [GymAnnouncementController::class, 'index'])
            ->middleware('permission:announcement.view|announcement.manage');
        Route::post('announcements', [GymAnnouncementController::class, 'store'])
            ->middleware('permission:announcement.view|announcement.manage|notification.manage');
        Route::get('events', [GymEventController::class, 'index'])->middleware('permission:event.view');
        Route::post('events', [GymEventController::class, 'store'])->middleware('permission:event.manage');
        Route::get('events/{event}/qr.svg', [GymEventController::class, 'qr'])->middleware('permission:event.view|event.manage');
        Route::get('events/{event}', [GymEventController::class, 'show'])->middleware('permission:event.view|event_booking.view');
        Route::put('events/{event}', [GymEventController::class, 'update'])->middleware('permission:event.manage');
        Route::post('events/{event}/cancel', [GymEventController::class, 'cancel'])->middleware('permission:event.manage');
        Route::get('events/{event}/bookings', [GymEventController::class, 'roster'])->middleware('permission:event_booking.view');
        Route::put('events/{event}/bookings/{booking}/attendance', [GymEventController::class, 'attendance'])->middleware('permission:event.check_in');
        Route::get('announcements/member-options', [GymAnnouncementController::class, 'memberOptions'])
            ->middleware('permission:announcement.view|announcement.manage|notification.manage');
        Route::get('announcements/{announcement}', [GymAnnouncementController::class, 'show'])
            ->middleware('permission:announcement.view|announcement.manage');
        Route::delete('announcements/{announcement}', [GymAnnouncementController::class, 'destroy'])
            ->middleware('permission:announcement.view|announcement.manage|notification.manage');
        Route::get('scheduled-reminders', [GymReminderController::class, 'index'])
            ->middleware('permission:notification.manage');
        Route::post('scheduled-reminders/run-due', [GymReminderController::class, 'runDue'])
            ->middleware('permission:notification.manage');
        Route::get('communications/whatsapp', [GymWhatsAppConnectionController::class, 'show'])
            ->middleware('permission:communications.view');
        Route::post('communications/whatsapp/connect', [GymWhatsAppConnectionController::class, 'connect'])
            ->middleware('permission:whatsapp.connect');
        Route::post('communications/whatsapp/onboarding-session', [GymWhatsAppConnectionController::class, 'onboardingSession'])
            ->middleware('permission:whatsapp.connect');
        Route::post('communications/whatsapp/sync-templates', [GymWhatsAppConnectionController::class, 'syncTemplates'])
            ->middleware('permission:whatsapp.templates.manage');
        Route::post('communications/whatsapp/templates', [GymWhatsAppConnectionController::class, 'storeTemplate'])
            ->middleware('permission:whatsapp.templates.manage');
        Route::put('communications/whatsapp/templates/{template}', [GymWhatsAppConnectionController::class, 'updateTemplate'])
            ->middleware('permission:whatsapp.templates.manage');
        Route::delete('communications/whatsapp', [GymWhatsAppConnectionController::class, 'disconnect'])
            ->middleware('permission:whatsapp.connect');
        Route::get('communications/campaigns', [GymCampaignController::class, 'index'])
            ->middleware('permission:communications.view');
        Route::post('communications/campaigns', [GymCampaignController::class, 'store'])
            ->middleware('permission:campaigns.send');
        Route::get('communications/campaigns/{campaign}', [GymCampaignController::class, 'show'])
            ->middleware('permission:communications.view');
        Route::get('communications/campaigns/{campaign}/preview', [GymCampaignController::class, 'preview'])
            ->middleware('permission:communications.view');
        Route::post('communications/campaigns/{campaign}/send', [GymCampaignController::class, 'send'])
            ->middleware('permission:campaigns.send');
        Route::post('communications/campaigns/{campaign}/cancel', [GymCampaignController::class, 'cancel'])
            ->middleware('permission:campaigns.send');
        Route::get('communications/whatsapp/inbox', [GymWhatsAppInboxController::class, 'index'])
            ->middleware('permission:communications.view');
        Route::get('communications/whatsapp/inbox/{conversation}', [GymWhatsAppInboxController::class, 'show'])
            ->middleware('permission:communications.view');
        Route::post('communications/whatsapp/inbox/{conversation}/reply', [GymWhatsAppInboxController::class, 'reply'])
            ->middleware('permission:whatsapp.inbox.reply');
        Route::get('communications/automations', [GymAutomationRuleController::class, 'index'])
            ->middleware('permission:communications.view');
        Route::get('communications/notification-types', [GymAutomationRuleController::class, 'types'])
            ->middleware('permission:communications.view');
        Route::put('communications/automations', [GymAutomationRuleController::class, 'store'])
            ->middleware('permission:communications.manage');
        Route::get('trial-requests', [GymTrialRequestController::class, 'index'])
            ->middleware('permission:trial_request.view|trial_request.manage');
        Route::get('trial-requests/{trialRequest}', [GymTrialRequestController::class, 'show'])
            ->middleware('permission:trial_request.view|trial_request.manage');
        Route::put('trial-requests/{trialRequest}', [GymTrialRequestController::class, 'update'])
            ->middleware('permission:trial_request.manage');
        Route::post('trial-requests/{trialRequest}/accept', [GymTrialRequestController::class, 'accept'])
            ->middleware('permission:trial_request.manage');
        Route::post('trial-requests/{trialRequest}/reject', [GymTrialRequestController::class, 'reject'])
            ->middleware('permission:trial_request.manage');
        Route::post('trial-requests/{trialRequest}/complete', [GymTrialRequestController::class, 'complete'])
            ->middleware('permission:trial_request.manage');
        Route::post('trial-requests/{trialRequest}/convert', [GymTrialRequestController::class, 'convert'])
            ->middleware('permission:trial_request.manage');
        Route::post('trial-requests/{trialRequest}/assign-trainer', [GymTrialRequestController::class, 'assignTrainer'])
            ->middleware('permission:trial_request.manage');
    });

Route::prefix('trainer')
    ->middleware([
        'auth:sanctum',
        'active_account',
        'role:platform_admin|gym_owner|branch_manager|trainer',
        'active_role:platform_admin,gym_owner,branch_manager,trainer',
        'core_consent',
        'permission:trainer.view',
        'gym_scope',
        'branch_scope',
    ])
    ->group(function (): void {
        Route::get('context', TrainerContextController::class);
        Route::get('profile', [TrainerProfileController::class, 'show'])
            ->middleware('permission:trainer.view');
        Route::put('profile', [TrainerProfileController::class, 'update'])
            ->middleware('permission:trainer.self.manage|trainer.manage');
        Route::post('profile/photo', [TrainerProfileController::class, 'uploadPhoto'])
            ->middleware(['permission:trainer.self.manage|trainer.manage', 'consent:photos']);
        Route::post('profile/certifications/upload', [TrainerProfileController::class, 'uploadCertificationFile'])
            ->middleware('permission:trainer.self.manage|trainer.manage');
        Route::post('profile/verification/submit', [TrainerProfileController::class, 'submitVerification'])
            ->middleware('permission:trainer.self.manage');
        Route::get('assigned-members', [TrainerAssignedMemberController::class, 'index'])
            ->middleware('permission:trainer.view|member.view');
        Route::post('member-invitations', [TrainerMemberInvitationController::class, 'store'])
            ->middleware('permission:trainer.view|member.view');
        Route::get('independent-context', [IndependentMemberController::class, 'context']);
        Route::get('independent-member-invitations', [IndependentMemberController::class, 'invitations']);
        Route::post('independent-member-invitations', [IndependentMemberController::class, 'store'])
            ->middleware('permission:trainer.view|member.view');
        Route::post('independent-member-invitations/{invitation}/cancel', [IndependentMemberController::class, 'cancel'])
            ->middleware('permission:trainer.self.manage');
        Route::get('independent-members', [IndependentMemberController::class, 'members']);
        Route::post('independent-members/{relationship}/revoke', [IndependentMemberController::class, 'revoke'])
            ->middleware('permission:trainer.self.manage');
        Route::get('independent-members/{relationship}', [IndependentMemberCoachingController::class, 'show'])
            ->middleware(['permission:trainer.view|member.view', 'member_sharing_consent']);
        Route::get('independent-members/{relationship}/progress', [IndependentMemberCoachingController::class, 'progress'])
            ->middleware(['permission:progress.view|member.view', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('independent-members/{relationship}/notes', [IndependentMemberCoachingController::class, 'notes'])
            ->middleware(['permission:trainer.view|member.view', 'member_sharing_consent']);
        Route::post('independent-members/{relationship}/notes', [IndependentMemberCoachingController::class, 'storeNote'])
            ->middleware(['permission:trainer.self.manage', 'member_sharing_consent']);
        Route::get('independent-members/{relationship}/workout-plans', [IndependentMemberCoachingController::class, 'workoutPlans'])
            ->middleware(['permission:workout_plan.view|workout_plan.manage', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('independent-members/{relationship}/workout-logbook', [IndependentMemberCoachingController::class, 'workoutLogbook'])
            ->middleware(['permission:workout_session.view|progress.view', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('independent-members/{relationship}/workout-analytics', [IndependentMemberCoachingController::class, 'workoutAnalytics'])
            ->middleware(['permission:workout_session.view|progress.view', 'member_sharing_consent:health_and_fitness_data']);
        Route::post('independent-members/{relationship}/workout-schedule-overrides', [IndependentMemberCoachingController::class, 'storeWorkoutScheduleOverride'])
            ->middleware(['permission:workout_plan.manage', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('assigned-members/{member}', [TrainerAssignedMemberController::class, 'show'])
            ->middleware(['permission:trainer.view|member.view', 'member_sharing_consent']);
        Route::get('assigned-members/{member}/attendance', [TrainerAssignedMemberController::class, 'attendance'])
            ->middleware(['permission:trainer.view|attendance.view', 'member_sharing_consent']);
        Route::get('assigned-members/{member}/progress', [TrainerAssignedMemberController::class, 'progress'])
            ->middleware(['permission:trainer.view|member.view', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('assigned-members/{member}/notes', [TrainerMemberNoteController::class, 'index'])
            ->middleware(['permission:trainer.view|member.view', 'member_sharing_consent']);
        Route::post('assigned-members/{member}/notes', [TrainerMemberNoteController::class, 'store'])
            ->middleware(['permission:trainer.self.manage', 'member_sharing_consent']);
        Route::put('notes/{trainerMemberNote}', [TrainerMemberNoteController::class, 'update'])
            ->middleware('permission:trainer.self.manage');
        Route::post('notes/{trainerMemberNote}/complete', [TrainerMemberNoteController::class, 'complete'])
            ->middleware('permission:trainer.self.manage');
        Route::get('today-clients', [TrainerTaskController::class, 'todayClients'])
            ->middleware('permission:trainer.view|member.view');
        Route::get('pending-follow-ups', [TrainerTaskController::class, 'pendingFollowUps'])
            ->middleware('permission:trainer.view|member.view');
        Route::get('tasks', [TrainerTaskController::class, 'summary'])
            ->middleware('permission:trainer.view|member.view');
        Route::get('assigned-members/{member}/workout-plans', [TrainerAssignedMemberController::class, 'workoutPlans'])
            ->middleware(['permission:workout_plan.view|workout_plan.manage', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('assigned-members/{member}/workout-logbook', [TrainerAssignedMemberController::class, 'workoutLogbook'])
            ->middleware(['permission:workout_session.view|progress.view', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('assigned-members/{member}/workout-analytics', [TrainerAssignedMemberController::class, 'workoutAnalytics'])
            ->middleware(['permission:workout_session.view|progress.view', 'member_sharing_consent:health_and_fitness_data']);
        Route::post('assigned-members/{member}/workout-schedule-overrides', [TrainerAssignedMemberController::class, 'storeWorkoutScheduleOverride'])
            ->middleware(['permission:workout_plan.manage', 'member_sharing_consent:health_and_fitness_data']);
        Route::get('exercises', [TrainerExerciseController::class, 'index'])
            ->middleware('permission:exercise.view|exercise.manage');
        Route::get('exercises/{exercise}', [TrainerExerciseController::class, 'show'])
            ->middleware('permission:exercise.view|exercise.manage');
        Route::post('exercises', [TrainerExerciseController::class, 'store'])
            ->middleware('permission:exercise.manage');
        Route::get('workout-templates', [TrainerWorkoutTemplateController::class, 'index'])
            ->middleware('permission:workout_template.view|workout_template.manage');
        Route::post('workout-templates', [TrainerWorkoutTemplateController::class, 'store'])
            ->middleware('permission:workout_template.manage');
        Route::get('workout-templates/{workoutTemplate}', [TrainerWorkoutTemplateController::class, 'show'])
            ->middleware('permission:workout_template.view|workout_template.manage');
        Route::put('workout-templates/{workoutTemplate}', [TrainerWorkoutTemplateController::class, 'update'])
            ->middleware('permission:workout_template.manage');
        Route::post('workout-templates/{workoutTemplate}/assign', [TrainerWorkoutTemplateController::class, 'assign'])
            ->middleware('permission:workout_plan.manage');
        Route::get('workout-plans', [TrainerWorkoutPlanController::class, 'index'])
            ->middleware('permission:workout_plan.view|workout_plan.manage');
        Route::post('workout-plans', [TrainerWorkoutPlanController::class, 'store'])
            ->middleware('permission:workout_plan.manage');
        Route::get('workout-plans/{workoutPlan}', [TrainerWorkoutPlanController::class, 'show'])
            ->middleware('permission:workout_plan.view|workout_plan.manage');
        Route::get('workout-plans/{workoutPlan}/pdf', [TrainerWorkoutPlanController::class, 'pdf'])
            ->middleware('permission:workout_plan.view|workout_plan.manage');
        Route::post('workout-plans/{workoutPlan}/shares', [TrainerWorkoutPlanController::class, 'share'])
            ->middleware('permission:workout_plan.manage');
        Route::delete('workout-plan-shares/{share}', [TrainerWorkoutPlanController::class, 'revokeShare'])
            ->middleware('permission:workout_plan.manage');
        Route::put('workout-plans/{workoutPlan}', [TrainerWorkoutPlanController::class, 'update'])
            ->middleware('permission:workout_plan.manage');
        Route::delete('workout-plans/{workoutPlan}', [TrainerWorkoutPlanController::class, 'destroy'])
            ->middleware('permission:workout_plan.manage');
        Route::get('workout-progression-recommendations', [TrainerWorkoutPlanController::class, 'progressionRecommendations'])
            ->middleware('permission:workout_plan.view|workout_plan.manage');
        Route::post('workout-progression-recommendations/{workoutProgressionRecommendation}/review', [TrainerWorkoutPlanController::class, 'reviewProgression'])
            ->middleware('permission:workout_plan.manage');
        Route::get('diet-plans', [TrainerDietPlanController::class, 'index'])->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::get('food-catalog', FoodCatalogController::class)->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::post('diet-plans', [TrainerDietPlanController::class, 'store'])->middleware('permission:diet_plan.manage');
        Route::get('diet-templates', [TrainerDietPlanController::class, 'templates'])->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::post('diet-templates', [TrainerDietPlanController::class, 'storeTemplate'])->middleware('permission:diet_plan.manage');
        Route::put('diet-templates/{dietPlanTemplate}', [TrainerDietPlanController::class, 'updateTemplate'])->middleware('permission:diet_plan.manage');
        Route::delete('diet-templates/{dietPlanTemplate}', [TrainerDietPlanController::class, 'destroyTemplate'])->middleware('permission:diet_plan.manage');
        Route::post('diet-templates/{dietPlanTemplate}/assign', [TrainerDietPlanController::class, 'assignTemplate'])->middleware('permission:diet_plan.manage');
        Route::get('diet-plans/{dietPlan}', [TrainerDietPlanController::class, 'show'])->middleware('permission:diet_plan.view|diet_plan.manage');
        Route::put('diet-plans/{dietPlan}', [TrainerDietPlanController::class, 'update'])->middleware('permission:diet_plan.manage');
        Route::delete('diet-plans/{dietPlan}', [TrainerDietPlanController::class, 'destroy'])->middleware('permission:diet_plan.manage');
        Route::get('notifications', [TrainerNotificationController::class, 'index'])
            ->middleware('permission:trainer.view');
        Route::post('notifications/{notification}/read', [TrainerNotificationController::class, 'markRead'])
            ->middleware('permission:trainer.self.manage');
        Route::post('announcements', [TrainerAnnouncementController::class, 'store'])
            ->middleware('permission:notification.manage');
        Route::get('events', [TrainerEventController::class, 'index'])->middleware('permission:event.view');
        Route::get('events/{event}', [TrainerEventController::class, 'show'])->middleware('permission:event.view');
        Route::put('events/{event}', [TrainerEventController::class, 'update'])->middleware('permission:event.manage');
        Route::post('events/{event}/cancel', [TrainerEventController::class, 'cancel'])->middleware('permission:event.manage');
        Route::get('events/{event}/bookings', [TrainerEventController::class, 'roster'])->middleware('permission:event_booking.view');
        Route::put('events/{event}/bookings/{booking}/attendance', [TrainerEventController::class, 'attendance'])->middleware('permission:event.check_in');
        Route::get('trial-requests', [TrainerTrialRequestController::class, 'index'])
            ->middleware('permission:trial_request.view|trial_request.manage');
        Route::get('trial-requests/{trialRequest}', [TrainerTrialRequestController::class, 'show'])
            ->middleware('permission:trial_request.view|trial_request.manage');
        Route::put('trial-requests/{trialRequest}', [TrainerTrialRequestController::class, 'update'])
            ->middleware('permission:trial_request.manage');
    });

Route::prefix('trainer-invitations')->middleware(['auth:sanctum', 'active_account', 'role:trainer', 'active_role:trainer', 'core_consent'])->group(function (): void {
    Route::post('{invitation}/respond', [TrainerGymInvitationController::class, 'respond']);
});

Route::prefix('member')
    ->middleware([
        'auth:sanctum',
        'active_account',
        'role:member',
        'active_role:member',
        'core_consent',
        'permission:member.view',
    ])
    ->group(function (): void {
        Route::get('trial-requests', [TrialRequestController::class, 'index']);
        Route::post('trial-requests', [TrialRequestController::class, 'store']);
        Route::get('trial-requests/eligibility/{gym}', [TrialRequestController::class, 'eligibility']);
        Route::get('trial-requests/{trialRequest}', [TrialRequestController::class, 'show']);
        Route::get('gym-invitations', [MemberGymInvitationController::class, 'index']);
        Route::post('gym-invitations/{invitation}/accept', [MemberGymInvitationController::class, 'accept']);
        Route::post('gym-invitations/{invitation}/reject', [MemberGymInvitationController::class, 'reject']);
        Route::get('self-enrollment/{token}/preview', [GymSelfEnrollmentController::class, 'preview'])->middleware('throttle:60,1');
        Route::post('self-enrollment/{token}', [GymSelfEnrollmentController::class, 'store'])->middleware('throttle:12,1');
        Route::get('independent-trainer-invitations', [IndependentTrainerController::class, 'invitations']);
        Route::post('independent-trainer-invitations/{invitation}/accept', [IndependentTrainerController::class, 'accept']);
        Route::post('independent-trainer-invitations/{invitation}/reject', [IndependentTrainerController::class, 'reject']);
        Route::get('independent-trainers', [IndependentTrainerController::class, 'trainers']);
        Route::post('independent-trainers/{relationship}/revoke', [IndependentTrainerController::class, 'revoke']);
        Route::get('context', MemberContextController::class);
        Route::get('rewards', [MemberRewardController::class, 'show']);
        Route::get('rewards/events', [MemberRewardController::class, 'events']);
        Route::put('rewards/profile', [MemberRewardController::class, 'updateProfile']);
        Route::post('rewards/perks/{perk}/claim', [MemberRewardPerkController::class, 'claim']);
        Route::get('referral', [MemberReferralController::class, 'show']);
        Route::post('referral/apply', [MemberReferralController::class, 'apply']);
        Route::get('whatsapp-consents', [WhatsAppConsentController::class, 'index']);
        Route::put('whatsapp-consents', [WhatsAppConsentController::class, 'update']);
        Route::get('events', [MemberEventController::class, 'index'])->middleware('permission:event.view');
        Route::get('events/bookings', [MemberEventController::class, 'bookings'])->middleware('permission:event.view');
        Route::get('events/public/{publicToken}', [MemberEventController::class, 'publicShow'])->whereUuid('publicToken')->middleware('permission:event.view');
        Route::post('events/public/{publicToken}/book', [MemberEventController::class, 'bookPublic'])->whereUuid('publicToken')->middleware(['permission:event.view', 'throttle:30,1']);
        Route::get('events/{event}', [MemberEventController::class, 'show'])->middleware('permission:event.view');
        Route::post('events/{event}/book', [MemberEventController::class, 'book'])->middleware(['permission:event.view', 'throttle:30,1']);
        Route::post('events/{event}/cancel-booking', [MemberEventController::class, 'cancel'])->middleware(['permission:event.view', 'throttle:30,1']);
        Route::post('events/{event}/claim-booking', [MemberEventController::class, 'claim'])->middleware(['permission:event.view', 'throttle:10,1']);
    });

Route::prefix('member')
    ->middleware([
        'auth:sanctum',
        'active_account',
        'role:member',
        'active_role:member',
        'core_consent',
        'permission:member.view',
        'gym_scope',
        'branch_scope',
    ])
    ->group(function (): void {
        Route::get('profile', [MemberProfileController::class, 'show']);
        Route::put('profile', [MemberProfileController::class, 'update']);
        Route::post('profile/photo', [MemberProfileController::class, 'uploadPhoto'])
            ->middleware('consent:photos');
        Route::get('favorite-gyms', [FavoriteGymController::class, 'index']);
        Route::post('favorite-gyms/{publicGym}', [FavoriteGymController::class, 'store']);
        Route::delete('favorite-gyms/{publicGym}', [FavoriteGymController::class, 'destroy']);
        Route::get('gym', [MemberGymController::class, 'show']);
        Route::get('membership', [MemberAppMembershipController::class, 'show']);
        Route::post('membership/leave', [MemberAppMembershipController::class, 'leave']);
        Route::get('trainer', [MemberTrainerController::class, 'show']);
        Route::delete('trainer-assignment', [MemberTrainerController::class, 'destroy']);
        Route::get('attendance/biometric-profile', [MemberAttendanceController::class, 'biometricProfile'])
            ->middleware('consent:biometric_attendance');
        Route::get('attendance', [MemberAttendanceController::class, 'history'])
            ->middleware('consent:biometric_attendance');
        Route::get('attendance/status', [MemberAttendanceController::class, 'status'])
            ->middleware('consent:biometric_attendance');
        Route::post('attendance/smart-check-in', [MemberAttendanceController::class, 'smartCheckIn'])
            ->middleware(['consent:biometric_attendance', 'throttle:30,1']);
        Route::post('attendance/smart-check-out', [MemberAttendanceController::class, 'smartCheckOut'])
            ->middleware(['consent:biometric_attendance', 'throttle:30,1']);
        Route::get('attendance/smart-session/{attendanceLog}', [MemberAttendanceController::class, 'smartSession'])
            ->middleware('consent:biometric_attendance');
        Route::get('attendance/history', [MemberAttendanceController::class, 'history'])
            ->middleware('consent:biometric_attendance');
        Route::get('workout-plans', [MemberWorkoutController::class, 'plans'])
            ->middleware('permission:workout_plan.view');
        Route::get('diet-plans', [MemberDietPlanController::class, 'index'])->middleware('consent:health_and_fitness_data');
        Route::get('food-catalog', FoodCatalogController::class);
        Route::post('diet-plans', [MemberDietPlanController::class, 'store'])->middleware('consent:health_and_fitness_data');
        Route::get('diet-templates', [MemberDietPlanController::class, 'templates']);
        Route::post('diet-templates/{dietPlanTemplate}/adopt', [MemberDietPlanController::class, 'adoptTemplate'])->middleware('consent:health_and_fitness_data');
        Route::get('diet-plans/{dietPlan}', [MemberDietPlanController::class, 'show'])->middleware('consent:health_and_fitness_data');
        Route::put('diet-plans/{dietPlan}', [MemberDietPlanController::class, 'update'])->middleware('consent:health_and_fitness_data');
        Route::delete('diet-plans/{dietPlan}', [MemberDietPlanController::class, 'destroy'])->middleware('consent:health_and_fitness_data');
        Route::post('diet-plans/{dietPlan}/meals/{meal}/log', [MemberDietPlanController::class, 'logMeal'])->middleware('consent:health_and_fitness_data');
        Route::post('workout-plans', [MemberWorkoutController::class, 'storePlan'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::get('workout-plans/{workoutPlan}', [MemberWorkoutController::class, 'showPlan'])
            ->middleware('permission:workout_plan.view');
        Route::get('workout-plans/{workoutPlan}/pdf', [MemberWorkoutPortabilityController::class, 'planPdf'])
            ->middleware('permission:workout_plan.view');
        Route::post('workout-plans/{workoutPlan}/shares', [MemberWorkoutPortabilityController::class, 'createShare'])
            ->middleware('permission:workout_plan.view|workout_plan.manage');
        Route::put('workout-plans/{workoutPlan}', [MemberWorkoutController::class, 'updatePlan'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::delete('workout-plans/{workoutPlan}', [MemberWorkoutController::class, 'destroyPlan'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::get('workout-books', [MemberWorkoutController::class, 'books'])
            ->middleware('permission:workout_template.view|workout_plan.view');
        Route::get('workout-books/recommended', [MemberWorkoutController::class, 'recommendedBooks'])
            ->middleware('permission:workout_template.view|workout_plan.view');
        Route::get('workout-exercises', [MemberWorkoutController::class, 'exercises'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::get('workout-exercises/{exercise}', [MemberExerciseCatalogController::class, 'show'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::post('workout-exercises/{exercise}/favourite', [MemberExerciseCatalogController::class, 'favourite'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::delete('workout-exercises/{exercise}/favourite', [MemberExerciseCatalogController::class, 'unfavourite'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::get('equipment-profiles', [MemberExerciseCatalogController::class, 'equipmentProfiles'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::post('equipment-profiles', [MemberExerciseCatalogController::class, 'storeEquipmentProfile'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::put('equipment-profiles/{equipmentProfile}', [MemberExerciseCatalogController::class, 'updateEquipmentProfile'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::delete('equipment-profiles/{equipmentProfile}', [MemberExerciseCatalogController::class, 'destroyEquipmentProfile'])
            ->middleware('permission:exercise.view|workout_plan.view|workout_session.manage');
        Route::post('workout-book-plans/{workoutTemplate}/adopt', [MemberWorkoutController::class, 'adoptPlan'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::post('workout-plans/{workoutPlan}/duplicate', [MemberWorkoutController::class, 'duplicatePlan'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::get('workout-plan-shares/{token}', [MemberWorkoutPortabilityController::class, 'showShare'])
            ->middleware('permission:workout_plan.view');
        Route::post('workout-plan-shares/{token}/adopt', [MemberWorkoutPortabilityController::class, 'adoptShare'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::delete('workout-plan-shares/{share}', [MemberWorkoutPortabilityController::class, 'revokeShare'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::post('workout-history/imports/preview', [MemberWorkoutPortabilityController::class, 'previewImport'])
            ->middleware('permission:workout_session.manage');
        Route::post('workout-history/imports/{batch}/confirm', [MemberWorkoutPortabilityController::class, 'confirmImport'])
            ->middleware('permission:workout_session.manage');
        Route::get('workout-data/export', [MemberWorkoutPortabilityController::class, 'exportData'])
            ->middleware('permission:workout_session.view|progress.view');
        Route::post('workout-sessions/start', [MemberWorkoutController::class, 'start'])
            ->middleware(['permission:workout_session.manage', 'consent:health_and_fitness_data']);
        Route::get('workout-sessions/active', [MemberWorkoutController::class, 'activeSession'])
            ->middleware(['permission:workout_session.view|workout_session.manage', 'consent:health_and_fitness_data']);
        Route::get('workout-sessions/{workoutSession}', [MemberWorkoutController::class, 'showSession'])
            ->middleware(['permission:workout_session.view|workout_session.manage', 'consent:health_and_fitness_data']);
        Route::put('workout-sessions/{workoutSession}/progress', [MemberWorkoutController::class, 'saveProgress'])
            ->middleware(['permission:workout_session.manage', 'consent:health_and_fitness_data']);
        Route::post('workout-sessions/{workoutSession}/exercises', [MemberWorkoutController::class, 'addExercise'])
            ->middleware(['permission:workout_session.manage', 'consent:health_and_fitness_data']);
        Route::post('workout-sessions/{workoutSession}/complete', [MemberWorkoutController::class, 'complete'])
            ->middleware(['permission:workout_session.manage', 'consent:health_and_fitness_data']);
        Route::get('workout-history', [MemberWorkoutController::class, 'history'])
            ->middleware(['permission:workout_session.view', 'consent:health_and_fitness_data']);
        Route::get('exercise-history/{exerciseId}', [MemberWorkoutController::class, 'exerciseHistory'])
            ->middleware('permission:workout_session.view|progress.view');
        Route::get('logbook-summary', [MemberWorkoutController::class, 'logbookSummary'])
            ->middleware('permission:workout_session.view|progress.view');
        Route::get('workout-progression-recommendations', [MemberWorkoutController::class, 'progressionRecommendations'])
            ->middleware('permission:workout_session.view|progress.view');
        Route::get('progress/summary', [MemberProgressController::class, 'summary'])
            ->middleware(['permission:progress.view', 'consent:health_and_fitness_data']);
        Route::get('progress/workout-analytics', [MemberProgressController::class, 'analytics'])
            ->middleware(['permission:progress.view', 'consent:health_and_fitness_data']);
        Route::get('workout-calendar', [MemberProgressController::class, 'calendar'])
            ->middleware('permission:workout_plan.view|workout_session.manage');
        Route::get('workout-preferences', [MemberProgressController::class, 'workoutPreferences'])
            ->middleware('permission:progress.view|progress.manage');
        Route::put('workout-preferences', [MemberProgressController::class, 'updateWorkoutPreferences'])
            ->middleware('permission:progress.manage');
        Route::post('workout-schedule-overrides', [MemberProgressController::class, 'storeScheduleOverride'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::delete('workout-schedule-overrides/{workoutScheduleOverride}', [MemberProgressController::class, 'cancelScheduleOverride'])
            ->middleware('permission:workout_plan.manage|workout_session.manage');
        Route::post('steps/sync', [MemberStepController::class, 'sync'])
            ->middleware(['permission:progress.manage', 'consent:health_and_fitness_data']);
        Route::get('steps/today', [MemberStepController::class, 'today'])
            ->middleware(['permission:progress.view', 'consent:health_and_fitness_data']);
        Route::get('steps/summary', [MemberStepController::class, 'summary'])
            ->middleware(['permission:progress.view', 'consent:health_and_fitness_data']);
        Route::get('progress/weight-logs', [MemberProgressController::class, 'weightLogs'])
            ->middleware(['permission:progress.view', 'consent:health_and_fitness_data']);
        Route::post('progress/weight-logs', [MemberProgressController::class, 'storeWeightLog'])
            ->middleware(['permission:progress.manage', 'consent:health_and_fitness_data']);
        Route::get('progress/body-measurements', [MemberProgressController::class, 'bodyMeasurements'])
            ->middleware(['permission:progress.view', 'consent:health_and_fitness_data']);
        Route::post('progress/body-measurements', [MemberProgressController::class, 'storeBodyMeasurement'])
            ->middleware(['permission:progress.manage', 'consent:health_and_fitness_data']);
        Route::get('progress/photos', [MemberProgressController::class, 'photos'])
            ->middleware(['permission:progress.view', 'consent:photos']);
        Route::post('progress/photos', [MemberProgressController::class, 'storePhoto'])
            ->middleware(['permission:progress.manage', 'consent:photos']);
    });
