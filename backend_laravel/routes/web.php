<?php

use App\Http\Controllers\Web\Admin\AnnouncementController as AdminAnnouncementController;
use App\Http\Controllers\Web\Admin\AuditLogController as AdminAuditLogController;
use App\Http\Controllers\Web\Admin\CatalogController as AdminCatalogController;
use App\Http\Controllers\Web\Admin\DashboardController as AdminDashboardController;
use App\Http\Controllers\Web\Admin\DietPlanController as AdminDietPlanController;
use App\Http\Controllers\Web\Admin\DietPlanTemplateController as AdminDietPlanTemplateController;
use App\Http\Controllers\Web\Admin\EnquiryController as AdminEnquiryController;
use App\Http\Controllers\Web\Admin\EventController as AdminEventController;
use App\Http\Controllers\Web\Admin\FoodCatalogController as AdminFoodCatalogController;
use App\Http\Controllers\Web\Admin\GymController as AdminGymController;
use App\Http\Controllers\Web\Admin\GymOwnerController as AdminGymOwnerController;
use App\Http\Controllers\Web\Admin\GymPlatformSubscriptionController as AdminGymPlatformSubscriptionController;
use App\Http\Controllers\Web\Admin\IndependentTrainerVerificationController as AdminIndependentTrainerVerificationController;
use App\Http\Controllers\Web\Admin\ListingController as AdminListingController;
use App\Http\Controllers\Web\Admin\PlatformSubscriptionPlanController as AdminPlatformSubscriptionPlanController;
use App\Http\Controllers\Web\Admin\ReportController as AdminReportController;
use App\Http\Controllers\Web\Admin\RewardController as AdminRewardController;
use App\Http\Controllers\Web\Admin\SettingController as AdminSettingController;
use App\Http\Controllers\Web\Admin\UserController as AdminUserController;
use App\Http\Controllers\Web\Admin\WorkoutBookController as AdminWorkoutBookController;
use App\Http\Controllers\Web\Auth\PanelAuthController;
use App\Http\Controllers\Web\CommunicationController as WebCommunicationController;
use App\Http\Controllers\Web\Gym\AnnouncementController as WebGymAnnouncementController;
use App\Http\Controllers\Web\Gym\AttendanceController as WebGymAttendanceController;
use App\Http\Controllers\Web\Gym\AuditLogController as WebGymAuditLogController;
use App\Http\Controllers\Web\Gym\BiometricDeviceController as WebGymBiometricDeviceController;
use App\Http\Controllers\Web\Gym\BranchController as WebGymBranchController;
use App\Http\Controllers\Web\Gym\CompensationController as WebGymCompensationController;
use App\Http\Controllers\Web\Gym\DashboardController as WebGymDashboardController;
use App\Http\Controllers\Web\Gym\DietPlanController as WebGymDietPlanController;
use App\Http\Controllers\Web\Gym\EventController as WebGymEventController;
use App\Http\Controllers\Web\Gym\GymProfileController as WebGymProfileController;
use App\Http\Controllers\Web\Gym\MemberBiometricController as WebGymMemberBiometricController;
use App\Http\Controllers\Web\Gym\MemberController as WebGymMemberController;
use App\Http\Controllers\Web\Gym\MemberMembershipController as WebGymMemberMembershipController;
use App\Http\Controllers\Web\Gym\MembershipPlanController as WebGymMembershipPlanController;
use App\Http\Controllers\Web\Gym\PaymentController as WebGymPaymentController;
use App\Http\Controllers\Web\Gym\PublicListingController as WebGymPublicListingController;
use App\Http\Controllers\Web\Gym\ReminderController as WebGymReminderController;
use App\Http\Controllers\Web\Gym\ReportController as WebGymReportController;
use App\Http\Controllers\Web\Gym\RewardController as WebGymRewardController;
use App\Http\Controllers\Web\Gym\SelfEnrollmentController as WebGymSelfEnrollmentController;
use App\Http\Controllers\Web\Gym\SettingController as WebGymSettingController;
use App\Http\Controllers\Web\Gym\SmartAttendanceHubController as WebGymSmartAttendanceHubController;
use App\Http\Controllers\Web\Gym\StaffController as WebGymStaffController;
use App\Http\Controllers\Web\Gym\TrainerController as WebGymTrainerController;
use App\Http\Controllers\Web\Gym\TrialRequestController as WebGymTrialRequestController;
use App\Http\Controllers\Web\IndependentTrainerMemberInvitationController;
use App\Http\Controllers\Web\MemberEmailInvitationController;
use App\Http\Controllers\Web\Public\EventBookingController as PublicEventBookingController;
use App\Http\Controllers\Web\Public\GymSelfEnrollmentController as PublicGymSelfEnrollmentController;
use App\Http\Controllers\Web\Public\PublicSeoHubController;
use App\Http\Controllers\Web\Public\SharedWorkoutPlanController as PublicSharedWorkoutPlanController;
use App\Http\Controllers\Web\Public\WhatsAppOnboardingController;
use App\Http\Controllers\Web\TrainerEmailInvitationController;
use App\Http\Requests\Web\Public\StoreContactSubmissionRequest;
use App\Http\Requests\Web\Public\StoreGymTrialRequest;
use App\Models\ContactSubmission;
use App\Models\Exercise;
use App\Models\Facility;
use App\Models\Gym;
use App\Models\MemberProfile;
use App\Models\TrainerProfile;
use App\Models\TrialRequest;
use App\Models\WorkoutBook;
use Illuminate\Support\Str;
use App\Services\Discovery\GymDiscoveryService;
use App\Services\Platform\PlatformSettingService;
use App\Services\Trials\TrialRequestService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Facades\Schema;

Route::get('/workouts/shared/{token}', [PublicSharedWorkoutPlanController::class, 'show'])
    ->whereAlphaNumeric('token')->middleware('throttle:60,1')->name('public.workout-plans.shared');

Route::get('/events/{publicToken}', [PublicEventBookingController::class, 'show'])
    ->whereUuid('publicToken')->middleware('throttle:60,1')->name('public.events.show');
Route::post('/events/{publicToken}/book', [PublicEventBookingController::class, 'store'])
    ->whereUuid('publicToken')->middleware('throttle:10,1')->name('public.events.book');
Route::get('/events/{publicToken}/bookings/{booking}/{manageToken}', [PublicEventBookingController::class, 'manage'])
    ->whereUuid('publicToken')->whereNumber('booking')->whereAlphaNumeric('manageToken')
    ->middleware('throttle:30,1')->name('public.events.manage');
Route::post('/events/{publicToken}/bookings/{booking}/{manageToken}/cancel', [PublicEventBookingController::class, 'cancel'])
    ->whereUuid('publicToken')->whereNumber('booking')->whereAlphaNumeric('manageToken')
    ->middleware('throttle:10,1')->name('public.events.cancel');

Route::get('/whatsapp/onboarding/{token}', [WhatsAppOnboardingController::class, 'show'])
    ->middleware('throttle:30,1')
    ->name('whatsapp.onboarding.show');
Route::post('/whatsapp/onboarding/{token}', [WhatsAppOnboardingController::class, 'complete'])
    ->middleware('throttle:10,1')
    ->name('whatsapp.onboarding.complete');

Route::get('/', function (GymDiscoveryService $discoveryService) {
    if (! Schema::hasTable('gyms')) {
        return view('public.home', [
            'stats' => [
                'active_gyms' => 0,
                'trainers' => 0,
                'members' => 0,
                'trial_requests' => 0,
            ],
            'featuredGyms' => collect(),
        ]);
    }

    $stats = [
        'active_gyms' => Gym::query()
            ->where('is_active', true)
            ->where('status', 'active')
            ->count(),
        'trainers' => TrainerProfile::query()
            ->where('is_active', true)
            ->count(),
        'members' => MemberProfile::query()->count(),
        'trial_requests' => TrialRequest::query()->count(),
    ];

    $featuredGyms = collect($discoveryService->list([
        'featured_only' => true,
        'per_page' => 6,
        'page' => 1,
    ])->items());

    return view('public.home', [
        'stats' => $stats,
        'featuredGyms' => $featuredGyms,
    ]);
})->name('public.home');

Route::get('/sitemap.xml', function () {
    $staticRoutes = collect([
        ['url' => route('public.home'), 'priority' => '1.0', 'changefreq' => 'weekly'],
        ['url' => route('public.free-gym-crm'), 'priority' => '0.95', 'changefreq' => 'weekly'],
        ['url' => route('public.gym-admin-app'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.gym-biometric-attendance'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.gym-whatsapp-automation'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.gym-billing-and-payroll'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.workout-tracker-app'), 'priority' => '0.95', 'changefreq' => 'weekly'],
        ['url' => route('public.tools'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.compare'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.exercises.index'), 'priority' => '0.9', 'changefreq' => 'weekly'],
        ['url' => route('public.workout-books.index'), 'priority' => '0.85', 'changefreq' => 'weekly'],
        ['url' => route('public.foods.index'), 'priority' => '0.85', 'changefreq' => 'weekly'],
        ['url' => route('public.product'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.member-app'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.trainer-app'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.gym-management'), 'priority' => '0.9', 'changefreq' => 'monthly'],
        ['url' => route('public.how-it-works'), 'priority' => '0.8', 'changefreq' => 'monthly'],
        ['url' => route('public.gyms.index'), 'priority' => '0.9', 'changefreq' => 'daily'],
        ['url' => route('public.for-gyms'), 'priority' => '0.85', 'changefreq' => 'monthly'],
        ['url' => route('public.for-trainers'), 'priority' => '0.85', 'changefreq' => 'monthly'],
        ['url' => route('public.pricing'), 'priority' => '0.8', 'changefreq' => 'monthly'],
        ['url' => route('public.about'), 'priority' => '0.6', 'changefreq' => 'monthly'],
        ['url' => route('public.faq'), 'priority' => '0.8', 'changefreq' => 'weekly'],
        ['url' => route('public.contact'), 'priority' => '0.6', 'changefreq' => 'monthly'],
        ['url' => route('public.privacy-policy'), 'priority' => '0.3', 'changefreq' => 'yearly'],
        ['url' => route('public.terms'), 'priority' => '0.3', 'changefreq' => 'yearly'],
        ['url' => route('public.account-deletion'), 'priority' => '0.3', 'changefreq' => 'yearly'],
    ]);

    $indiaCityCrmRoutes = collect(PublicSeoHubController::indianCities())
        ->map(fn (array $city): array => [
            'url' => route('public.gym-crm-city', $city['slug']),
            'priority' => '0.8',
            'changefreq' => 'monthly',
        ]);

    $alternativeRoutes = collect(PublicSeoHubController::alternatives())
        ->map(fn (array $alt): array => [
            'url' => route('public.alternatives.show', $alt['slug']),
            'priority' => '0.85',
            'changefreq' => 'monthly',
        ]);

    $gymRoutes = Schema::hasTable('gyms')
        ? Gym::query()
            ->where('public_listing_enabled', true)
            ->where('public_listing_approval_status', 'approved')
            ->where(function ($query): void {
                $query->where('approval_status', 'approved')
                    ->orWhereNull('approval_status');
            })
            ->where('is_active', true)
            ->where('status', 'active')
            ->whereNotNull('slug')
            ->get(['slug', 'city', 'operational_access_enabled', 'updated_at'])
        : collect();

    $gymProfileEntries = $gymRoutes->map(fn (Gym $gym): array => [
        'url' => route('public.gyms.show', $gym->slug),
        'priority' => '0.7',
        'changefreq' => 'weekly',
        'lastmod' => $gym->updated_at?->toAtomString(),
    ]);

    $gymCityEntries = Schema::hasTable('gyms')
        ? Gym::query()
            ->where('public_listing_enabled', true)
            ->where('public_listing_approval_status', 'approved')
            ->where(function ($query): void {
                $query->where('approval_status', 'approved')
                    ->orWhereNull('approval_status');
            })
            ->where('is_active', true)
            ->where('status', 'active')
            ->where('operational_access_enabled', true)
            ->whereNotNull('city')
            ->where('city', '!=', '')
            ->withPlatformAccess()
            ->pluck('city')
            ->map(fn (string $city): string => Str::slug($city))
            ->filter()
            ->unique()
            ->map(fn (string $citySlug): array => [
                'url' => route('public.gyms.city', $citySlug),
                'priority' => '0.75',
                'changefreq' => 'daily',
            ])
        : collect();

    $workoutBookEntries = Schema::hasTable('workout_books')
        ? WorkoutBook::query()
            ->where('status', 'published')
            ->whereNotNull('slug')
            ->get(['slug', 'updated_at'])
            ->map(fn (WorkoutBook $book): array => [
                'url' => route('public.workout-books.show', $book->slug),
                'priority' => '0.75',
                'changefreq' => 'weekly',
                'lastmod' => $book->updated_at?->toAtomString(),
            ])
        : collect();

    $exerciseEntries = Schema::hasTable('exercises')
        ? Exercise::query()
            ->where('is_global', true)
            ->where('is_active', true)
            ->where('status', 'active')
            ->whereNull('gym_id')
            ->orderBy('id')
            ->limit(2000)
            ->get(['id', 'name', 'updated_at'])
            ->map(fn (Exercise $exercise): array => [
                'url' => route('public.exercises.show', [
                    'exercise' => $exercise->id,
                    'slug' => Str::slug($exercise->name) ?: 'exercise',
                ]),
                'priority' => '0.65',
                'changefreq' => 'monthly',
                'lastmod' => $exercise->updated_at?->toAtomString(),
            ])
        : collect();

    $allEntries = $staticRoutes
        ->concat($indiaCityCrmRoutes)
        ->concat($alternativeRoutes)
        ->concat($gymCityEntries)
        ->concat($gymProfileEntries)
        ->concat($workoutBookEntries)
        ->concat($exerciseEntries)
        ->unique('url')
        ->values();

    return response()
        ->view('public.sitemap', ['entries' => $allEntries])
        ->header('Content-Type', 'application/xml; charset=UTF-8');
})->name('public.sitemap');

Route::get('/robots.txt', function () {
    $lines = [
        'User-agent: *',
        'Allow: /',
        'Disallow: /admin/',
        'Disallow: /admin/login',
        'Disallow: /gym/login',
        '',
        'User-agent: GPTBot',
        'Allow: /',
        '',
        'User-agent: OAI-SearchBot',
        'Allow: /',
        '',
        'User-agent: ChatGPT-User',
        'Allow: /',
        '',
        'User-agent: ClaudeBot',
        'Allow: /',
        '',
        'User-agent: PerplexityBot',
        'Allow: /',
        '',
        'User-agent: Google-Extended',
        'Allow: /',
        '',
        'User-agent: Applebot-Extended',
        'Allow: /',
        '',
        'Sitemap: '.route('public.sitemap'),
        '# AI Product Reference: '.route('public.llms'),
    ];

    return response(implode("\n", $lines)."\n", 200, [
        'Content-Type' => 'text/plain; charset=UTF-8',
    ]);
})->name('public.robots');

Route::get('/llms.txt', fn () => response()
    ->view('public.llms')
    ->header('Content-Type', 'text/plain; charset=UTF-8'))
    ->name('public.llms');

Route::get('/llms-full.txt', fn () => response()
    ->view('public.llms-full')
    ->header('Content-Type', 'text/plain; charset=UTF-8'))
    ->name('public.llms-full');

Route::get('/gyms', function (Request $request, GymDiscoveryService $discoveryService) {
    $filters = array_filter([
        'search' => trim((string) $request->string('search')),
        'city' => trim((string) $request->string('city')),
        'facilities' => array_values(array_filter((array) $request->input('facilities', []))),
        'trial_available' => $request->boolean('trial_available') ? true : null,
        'verified_only' => $request->boolean('verified_only') ? true : null,
        'featured_only' => $request->boolean('featured_only') ? true : null,
        'women_friendly' => $request->boolean('women_friendly') ? true : null,
        'women_only' => $request->boolean('women_only') ? true : null,
        'personal_training_available' => $request->boolean('personal_training_available') ? true : null,
        'open_now' => $request->boolean('open_now') ? true : null,
        'min_price' => $request->filled('min_price') ? $request->input('min_price') : null,
        'max_price' => $request->filled('max_price') ? $request->input('max_price') : null,
        'latitude' => $request->filled('latitude') ? $request->input('latitude') : null,
        'longitude' => $request->filled('longitude') ? $request->input('longitude') : null,
        'distance' => $request->filled('distance') ? $request->input('distance') : null,
        'per_page' => 12,
        'page' => $request->integer('page', 1),
    ], static fn ($value) => $value !== null && $value !== '' && $value !== []);

    $gyms = $discoveryService->list($filters);

    $publicGymQuery = Gym::query()
        ->where('public_listing_enabled', true)
        ->where('public_listing_approval_status', 'approved')
        ->where(function ($query): void {
            $query->where('approval_status', 'approved')
                ->orWhereNull('approval_status');
        })
        ->where('is_active', true)
        ->where('status', 'active');

    $cities = (clone $publicGymQuery)
        ->whereNotNull('city')
        ->where('city', '!=', '')
        ->orderBy('city')
        ->pluck('city')
        ->unique()
        ->values();

    $facilities = Facility::query()
        ->where('status', 'active')
        ->orderBy('name')
        ->get(['id', 'name', 'slug']);

    return view('public.gyms.index', [
        'gyms' => $gyms,
        'cities' => $cities,
        'facilities' => $facilities,
    ]);
})->name('public.gyms.index');

Route::post('/gyms/{slug}/trial-request', function (
    StoreGymTrialRequest $request,
    string $slug,
    GymDiscoveryService $discoveryService,
    TrialRequestService $trialRequestService,
) {
    $gym = $discoveryService->publicGymBySlug($slug);

    $payload = array_merge($request->validated(), [
        'gym_id' => $gym->id,
    ]);

    $trialRequestService->createPublic(
        $payload,
        $request->user(),
        $request,
    );

    return redirect()
        ->route('public.gyms.show', $gym->slug)
        ->with('success', ($payload['request_type'] ?? 'trial') === 'contact'
            ? 'Your enquiry has been sent to the gym successfully.'
            : 'Trial request submitted successfully.')
        ->withFragment('request-trial');
})->name('public.gyms.trial-request');

Route::get('/gyms/city/{citySlug}', [PublicSeoHubController::class, 'gymsByCity'])->name('public.gyms.city');

Route::get('/gyms/{slug}', function (string $slug, GymDiscoveryService $discoveryService) {
    return view('public.gyms.show', [
        'gym' => $discoveryService->publicGymBySlug($slug),
    ]);
})->name('public.gyms.show');

Route::get('/exercises', [PublicSeoHubController::class, 'exercisesIndex'])->name('public.exercises.index');
Route::get('/exercises/{exercise}/{slug?}', [PublicSeoHubController::class, 'exercisesShow'])
    ->whereNumber('exercise')
    ->name('public.exercises.show');
Route::get('/workout-books', [PublicSeoHubController::class, 'workoutBooksIndex'])->name('public.workout-books.index');
Route::get('/workout-books/{slug}', [PublicSeoHubController::class, 'workoutBooksShow'])->name('public.workout-books.show');
Route::get('/foods', [PublicSeoHubController::class, 'foodsIndex'])->name('public.foods.index');
Route::get('/gym-crm-india/{citySlug}', [PublicSeoHubController::class, 'gymCrmCity'])->name('public.gym-crm-city');
Route::get('/alternatives/{slug}', [PublicSeoHubController::class, 'alternativeShow'])->name('public.alternatives.show');

Route::view('/for-gyms', 'public.pages.for-gyms')->name('public.for-gyms');
Route::view('/free-gym-crm', 'public.pages.free-gym-crm')->name('public.free-gym-crm');
Route::view('/gym-admin-app', 'public.pages.gym-admin-app')->name('public.gym-admin-app');
Route::view('/gym-biometric-attendance', 'public.pages.gym-biometric-attendance')->name('public.gym-biometric-attendance');
Route::view('/gym-whatsapp-automation', 'public.pages.gym-whatsapp-automation')->name('public.gym-whatsapp-automation');
Route::view('/gym-billing-and-payroll', 'public.pages.gym-billing-and-payroll')->name('public.gym-billing-and-payroll');
Route::view('/workout-tracker-app', 'public.pages.workout-tracker-app')->name('public.workout-tracker-app');
Route::view('/tools', 'public.pages.tools')->name('public.tools');
Route::view('/compare', 'public.pages.compare')->name('public.compare');
Route::view('/for-trainers', 'public.pages.for-trainers')->name('public.for-trainers');
Route::view('/product', 'public.pages.product')->name('public.product');
Route::view('/member-app', 'public.pages.member-app')->name('public.member-app');
Route::view('/trainer-app', 'public.pages.trainer-app')->name('public.trainer-app');
Route::view('/gym-management', 'public.pages.gym-management')->name('public.gym-management');
Route::permanentRedirect('/platform-administration', '/product');
Route::view('/how-it-works', 'public.pages.how-it-works')->name('public.how-it-works');
Route::view('/faq', 'public.pages.faq')->name('public.faq');
Route::view('/pricing', 'public.pages.pricing')->name('public.pricing');
Route::view('/about', 'public.pages.about')->name('public.about');
Route::get('/contact', function (Request $request, PlatformSettingService $platformSettingService) {
    return view('public.pages.contact', [
        'inquiryType' => (string) $request->query('inquiry_type', 'user'),
        'settings' => $platformSettingService->all(),
    ]);
})->name('public.contact');
Route::post('/contact', function (StoreContactSubmissionRequest $request) {
    $validated = $request->validated();

    ContactSubmission::query()->create(collect($validated)
        ->except('redirect_to')
        ->all());

    $redirectTo = (string) ($validated['redirect_to'] ?? '');
    $allowedRedirects = [
        route('public.contact', ['inquiry_type' => $validated['inquiry_type']]),
        route('public.account-deletion'),
        route('public.for-gyms').'#lead-form',
        route('public.for-trainers').'#trainer-access',
    ];

    if (in_array($redirectTo, $allowedRedirects, true)) {
        return redirect($redirectTo)
            ->with('success', 'Your message has been submitted successfully.');
    }

    return redirect()
        ->route('public.contact', ['inquiry_type' => $request->validated('inquiry_type')])
        ->with('success', 'Your message has been submitted successfully.');
})->name('public.contact.store');
Route::get('/privacy-policy', function (PlatformSettingService $platformSettingService) {
    return view('public.pages.privacy-policy', [
        'settings' => $platformSettingService->all(),
    ]);
})->name('public.privacy-policy');

Route::get('/account-deletion', function (Request $request, PlatformSettingService $platformSettingService) {
    $appType = in_array($request->query('app'), ['member', 'trainer', 'admin'], true)
        ? (string) $request->query('app')
        : 'account';

    return view('public.pages.account-deletion', [
        'appType' => $appType,
        'settings' => $platformSettingService->all(),
    ]);
})->name('public.account-deletion');

Route::get('/terms', function (PlatformSettingService $platformSettingService) {
    return view('public.pages.terms', [
        'settings' => $platformSettingService->all(),
    ]);
})->name('public.terms');

Route::middleware('guest')->group(function (): void {
    Route::get('/admin/login', [PanelAuthController::class, 'showAdminLogin'])->name('web.admin.login');
    Route::post('/admin/login', [PanelAuthController::class, 'loginAdmin'])->name('web.admin.login.store');
    Route::post('/admin/login/firebase', [PanelAuthController::class, 'loginAdminWithFirebase'])->name('web.admin.login.firebase');
    Route::get('/gym/login', [PanelAuthController::class, 'showGymLogin'])->name('web.gym.login');
    Route::post('/gym/login', [PanelAuthController::class, 'loginGym'])->name('web.gym.login.store');
    Route::post('/gym/login/firebase', [PanelAuthController::class, 'loginGymWithFirebase'])->name('web.gym.login.firebase');
});

Route::get('/join/{token}', [PublicGymSelfEnrollmentController::class, 'show'])
    ->middleware('throttle:60,1')
    ->name('public.self-enrollment.show');
Route::post('/join/{token}', [PublicGymSelfEnrollmentController::class, 'store'])
    ->middleware('throttle:12,1')
    ->name('public.self-enrollment.store');
Route::get('/join/{token}/success', [PublicGymSelfEnrollmentController::class, 'completed'])
    ->middleware('throttle:60,1')
    ->name('public.self-enrollment.success');

Route::post('/logout', [PanelAuthController::class, 'logout'])
    ->middleware('auth')
    ->name('web.logout');

Route::post('/admin/impersonation/stop', [AdminGymOwnerController::class, 'stopMockDashboard'])
    ->middleware('auth')
    ->name('web.admin.impersonation.stop');

Route::prefix('admin')
    ->name('web.admin.')
    ->middleware(['auth', 'web_platform_admin'])
    ->group(function (): void {
        Route::get('/dashboard', AdminDashboardController::class)->name('dashboard');
        Route::get('/diet-plans', [AdminDietPlanController::class, 'index'])->name('diet-plans.index');
        Route::get('/events', [AdminEventController::class, 'index'])->name('events.index');
        Route::post('/events', [AdminEventController::class, 'store'])->name('events.store');
        Route::get('/events/{event}', [AdminEventController::class, 'show'])->name('events.show');
        Route::get('/events/{event}/edit', [AdminEventController::class, 'edit'])->name('events.edit');
        Route::put('/events/{event}', [AdminEventController::class, 'update'])->name('events.update');
        Route::get('/events/{event}/qr.svg', [AdminEventController::class, 'qr'])->name('events.qr');
        Route::post('/events/{event}/cancel', [AdminEventController::class, 'cancel'])->name('events.cancel');
        Route::put('/events/{event}/bookings/{booking}/attendance', [AdminEventController::class, 'attendance'])->name('events.attendance');
        Route::get('/diet-plans/{dietPlan}', [AdminDietPlanController::class, 'show'])->name('diet-plans.show');
        Route::post('/diet-plans/{dietPlan}/status', [AdminDietPlanController::class, 'updateStatus'])->name('diet-plans.status');
        Route::get('/diet-templates', [AdminDietPlanTemplateController::class, 'index'])->name('diet-templates.index');
        Route::get('/diet-templates/create', [AdminDietPlanTemplateController::class, 'create'])->name('diet-templates.create');
        Route::post('/diet-templates', [AdminDietPlanTemplateController::class, 'store'])->name('diet-templates.store');
        Route::get('/diet-templates/{dietTemplate}/edit', [AdminDietPlanTemplateController::class, 'edit'])->name('diet-templates.edit');
        Route::put('/diet-templates/{dietTemplate}', [AdminDietPlanTemplateController::class, 'update'])->name('diet-templates.update');
        Route::get('/food-catalog', [AdminFoodCatalogController::class, 'index'])->name('food-catalog.index');
        Route::get('/food-catalog/create', [AdminFoodCatalogController::class, 'create'])->name('food-catalog.create');
        Route::post('/food-catalog', [AdminFoodCatalogController::class, 'store'])->name('food-catalog.store');
        Route::get('/food-catalog/{foodCatalogItem}/edit', [AdminFoodCatalogController::class, 'edit'])->name('food-catalog.edit');
        Route::put('/food-catalog/{foodCatalogItem}', [AdminFoodCatalogController::class, 'update'])->name('food-catalog.update');

        Route::get('/gyms', [AdminGymController::class, 'index'])->name('gyms.index');
        Route::get('/gyms/create', [AdminGymController::class, 'create'])->name('gyms.create');
        Route::post('/gyms', [AdminGymController::class, 'store'])->name('gyms.store');
        Route::get('/gyms/{gym}', [AdminGymController::class, 'show'])->name('gyms.show');
        Route::get('/gyms/{gym}/edit', [AdminGymController::class, 'edit'])->name('gyms.edit');
        Route::put('/gyms/{gym}', [AdminGymController::class, 'update'])->name('gyms.update');
        Route::post('/gyms/{gym}/approve', [AdminGymController::class, 'approve'])->name('gyms.approve');
        Route::post('/gyms/{gym}/reject', [AdminGymController::class, 'reject'])->name('gyms.reject');
        Route::post('/gyms/{gym}/activate', [AdminGymController::class, 'activate'])->name('gyms.activate');
        Route::post('/gyms/{gym}/deactivate', [AdminGymController::class, 'deactivate'])->name('gyms.deactivate');
        Route::post('/gyms/{gym}/verify', [AdminGymController::class, 'verify'])->name('gyms.verify');
        Route::post('/gyms/{gym}/feature', [AdminGymController::class, 'feature'])->name('gyms.feature');
        Route::post('/gyms/{gym}/promote', [AdminGymController::class, 'promote'])->name('gyms.promote');
        Route::post('/gyms/{gym}/hide-listing', [AdminGymController::class, 'hideListing'])->name('gyms.hide-listing');
        Route::post('/gyms/{gym}/show-listing', [AdminGymController::class, 'showListing'])->name('gyms.show-listing');
        Route::post('/gyms/{gym}/listing', [AdminGymController::class, 'updateListingStatus'])->name('gyms.listing');

        Route::get('/gym-owners', [AdminGymOwnerController::class, 'index'])->name('gym-owners.index');
        Route::get('/gym-owners/create', [AdminGymOwnerController::class, 'create'])->name('gym-owners.create');
        Route::post('/gym-owners', [AdminGymOwnerController::class, 'store'])->name('gym-owners.store');
        Route::get('/gym-owners/{user}/dashboard', [AdminGymOwnerController::class, 'mockDashboard'])->name('gym-owners.dashboard');
        Route::get('/gym-owners/{user}/gyms/{gym}/dashboard', [AdminGymOwnerController::class, 'mockDashboard'])->name('gym-owners.gyms.dashboard');
        Route::get('/gym-owners/{user}/activity', [AdminGymOwnerController::class, 'activity'])->name('gym-owners.activity');
        Route::get('/gym-owners/{user}', [AdminGymOwnerController::class, 'show'])->name('gym-owners.show');
        Route::get('/gym-owners/{user}/edit', [AdminGymOwnerController::class, 'edit'])->name('gym-owners.edit');
        Route::put('/gym-owners/{user}', [AdminGymOwnerController::class, 'update'])->name('gym-owners.update');
        Route::post('/gym-owners/{user}/activate', [AdminGymOwnerController::class, 'activate'])->name('gym-owners.activate');
        Route::post('/gym-owners/{user}/deactivate', [AdminGymOwnerController::class, 'deactivate'])->name('gym-owners.deactivate');

        Route::get('/users', [AdminUserController::class, 'index'])->name('users.index');
        Route::get('/trainer-verifications', [AdminIndependentTrainerVerificationController::class, 'index'])->name('trainer-verifications.index');
        Route::get('/trainer-verifications/{trainerProfile}', [AdminIndependentTrainerVerificationController::class, 'show'])->name('trainer-verifications.show');
        Route::patch('/trainer-verifications/{trainerProfile}', [AdminIndependentTrainerVerificationController::class, 'update'])->name('trainer-verifications.update');
        Route::get('/trainers', [AdminUserController::class, 'trainers'])->name('trainers.index');
        Route::get('/members', [AdminUserController::class, 'members'])->name('members.index');
        Route::get('/users/trainers', [AdminUserController::class, 'trainers'])->name('users.trainers');
        Route::get('/users/members', [AdminUserController::class, 'members'])->name('users.members');
        Route::get('/users/{user}/activity', [AdminUserController::class, 'activity'])->name('users.activity');
        Route::get('/users/{user}', [AdminUserController::class, 'show'])->name('users.show');
        Route::post('/users/{user}/activate', [AdminUserController::class, 'activate'])->name('users.activate');
        Route::post('/users/{user}/deactivate', [AdminUserController::class, 'deactivate'])->name('users.deactivate');
        Route::post('/users/{user}/toggle-active', [AdminUserController::class, 'toggleActive'])->name('users.toggle-active');

        Route::get('/facilities', [AdminCatalogController::class, 'facilities'])->name('facilities.index');
        Route::get('/exercise-book', [AdminCatalogController::class, 'exercises'])->name('exercises.index');
        Route::get('/exercise-book/imports', [AdminCatalogController::class, 'exerciseImports'])->name('exercise-imports.index');
        Route::get('/exercise-book/imports/{exerciseImportBatch}', [AdminCatalogController::class, 'exerciseImport'])->name('exercise-imports.show');
        Route::post('/exercise-book/imports/{exerciseImportBatch}/publish', [AdminCatalogController::class, 'publishExerciseImport'])->name('exercise-imports.publish');
        Route::get('/exercise-book/create', [AdminCatalogController::class, 'createExercise'])->name('exercises.create');
        Route::post('/exercise-book', [AdminCatalogController::class, 'storeExercise'])->name('exercises.store');
        Route::get('/exercise-book/{exercise}/edit', [AdminCatalogController::class, 'editExercise'])->name('exercises.edit');
        Route::put('/exercise-book/{exercise}', [AdminCatalogController::class, 'updateExercise'])->name('exercises.update');
        Route::get('/facilities/create', [AdminCatalogController::class, 'createFacility'])->name('facilities.create');
        Route::post('/facilities', [AdminCatalogController::class, 'storeFacility'])->name('facilities.store');
        Route::get('/facilities/{facility}/edit', [AdminCatalogController::class, 'editFacility'])->name('facilities.edit');
        Route::put('/facilities/{facility}', [AdminCatalogController::class, 'updateFacility'])->name('facilities.update');
        Route::delete('/facilities/{facility}', [AdminCatalogController::class, 'destroyFacility'])->name('facilities.destroy');
        Route::post('/facilities/{facility}/toggle-status', [AdminCatalogController::class, 'toggleFacilityStatus'])->name('facilities.toggle-status');

        Route::get('/workout-books', [AdminWorkoutBookController::class, 'index'])->name('workout-books.index');
        Route::get('/workout-books/create', [AdminWorkoutBookController::class, 'create'])->name('workout-books.create');
        Route::post('/workout-books', [AdminWorkoutBookController::class, 'store'])->name('workout-books.store');
        Route::get('/workout-books/{workoutBook}/edit', [AdminWorkoutBookController::class, 'edit'])->name('workout-books.edit');
        Route::put('/workout-books/{workoutBook}', [AdminWorkoutBookController::class, 'update'])->name('workout-books.update');
        Route::delete('/workout-books/{workoutBook}', [AdminWorkoutBookController::class, 'destroy'])->name('workout-books.destroy');

        Route::get('/fitness-goals', [AdminCatalogController::class, 'fitnessGoals'])->name('fitness-goals.index');
        Route::get('/fitness-goals/create', [AdminCatalogController::class, 'createFitnessGoal'])->name('fitness-goals.create');
        Route::post('/fitness-goals', [AdminCatalogController::class, 'storeFitnessGoal'])->name('fitness-goals.store');
        Route::get('/fitness-goals/{fitnessGoal}/edit', [AdminCatalogController::class, 'editFitnessGoal'])->name('fitness-goals.edit');
        Route::put('/fitness-goals/{fitnessGoal}', [AdminCatalogController::class, 'updateFitnessGoal'])->name('fitness-goals.update');
        Route::delete('/fitness-goals/{fitnessGoal}', [AdminCatalogController::class, 'destroyFitnessGoal'])->name('fitness-goals.destroy');
        Route::post('/fitness-goals/{fitnessGoal}/toggle-status', [AdminCatalogController::class, 'toggleFitnessGoalStatus'])->name('fitness-goals.toggle-status');

        Route::get('/trainer-specializations', [AdminCatalogController::class, 'trainerSpecializations'])->name('trainer-specializations.index');
        Route::get('/trainer-specializations/create', [AdminCatalogController::class, 'createTrainerSpecialization'])->name('trainer-specializations.create');
        Route::post('/trainer-specializations', [AdminCatalogController::class, 'storeTrainerSpecialization'])->name('trainer-specializations.store');
        Route::get('/trainer-specializations/{trainerSpecialization}/edit', [AdminCatalogController::class, 'editTrainerSpecialization'])->name('trainer-specializations.edit');
        Route::put('/trainer-specializations/{trainerSpecialization}', [AdminCatalogController::class, 'updateTrainerSpecialization'])->name('trainer-specializations.update');
        Route::delete('/trainer-specializations/{trainerSpecialization}', [AdminCatalogController::class, 'destroyTrainerSpecialization'])->name('trainer-specializations.destroy');
        Route::post('/trainer-specializations/{trainerSpecialization}/toggle-status', [AdminCatalogController::class, 'toggleTrainerSpecializationStatus'])->name('trainer-specializations.toggle-status');

        Route::get('/banners', [AdminCatalogController::class, 'banners'])->name('banners.index');
        Route::get('/banners/create', [AdminCatalogController::class, 'createBanner'])->name('banners.create');
        Route::post('/banners', [AdminCatalogController::class, 'storeBanner'])->name('banners.store');
        Route::get('/banners/{banner}/edit', [AdminCatalogController::class, 'editBanner'])->name('banners.edit');
        Route::put('/banners/{banner}', [AdminCatalogController::class, 'updateBanner'])->name('banners.update');
        Route::delete('/banners/{banner}', [AdminCatalogController::class, 'destroyBanner'])->name('banners.destroy');

        Route::get('/cities', [AdminCatalogController::class, 'cities'])->name('cities.index');
        Route::post('/cities', [AdminCatalogController::class, 'storeCity'])->name('cities.store');
        Route::put('/cities/{city}', [AdminCatalogController::class, 'updateCity'])->name('cities.update');
        Route::delete('/cities/{city}', [AdminCatalogController::class, 'destroyCity'])->name('cities.destroy');

        Route::get('/listings', [AdminListingController::class, 'index'])->name('listings.index');
        Route::get('/featured-gyms', [AdminListingController::class, 'featured'])->name('featured-gyms.index');
        Route::get('/promoted-gyms', [AdminListingController::class, 'promoted'])->name('promoted-gyms.index');
        Route::get('/platform-subscription-plans', [AdminPlatformSubscriptionPlanController::class, 'index'])->name('platform-subscription-plans.index');
        Route::get('/platform-subscription-plans/create', [AdminPlatformSubscriptionPlanController::class, 'create'])->name('platform-subscription-plans.create');
        Route::post('/platform-subscription-plans', [AdminPlatformSubscriptionPlanController::class, 'store'])->name('platform-subscription-plans.store');
        Route::get('/platform-subscription-plans/{platformSubscriptionPlan}/edit', [AdminPlatformSubscriptionPlanController::class, 'edit'])->name('platform-subscription-plans.edit');
        Route::put('/platform-subscription-plans/{platformSubscriptionPlan}', [AdminPlatformSubscriptionPlanController::class, 'update'])->name('platform-subscription-plans.update');
        Route::get('/gym-platform-subscriptions', [AdminGymPlatformSubscriptionController::class, 'index'])->name('gym-platform-subscriptions.index');
        Route::get('/gym-platform-subscriptions/create', [AdminGymPlatformSubscriptionController::class, 'create'])->name('gym-platform-subscriptions.create');
        Route::post('/gym-platform-subscriptions', [AdminGymPlatformSubscriptionController::class, 'store'])->name('gym-platform-subscriptions.store');
        Route::get('/gym-platform-subscriptions/{gymPlatformSubscription}/edit', [AdminGymPlatformSubscriptionController::class, 'edit'])->name('gym-platform-subscriptions.edit');
        Route::get('/gym-platform-subscriptions/{gymPlatformSubscription}/ledger', [AdminGymPlatformSubscriptionController::class, 'ledger'])->name('gym-platform-subscriptions.ledger');
        Route::put('/gym-platform-subscriptions/{gymPlatformSubscription}', [AdminGymPlatformSubscriptionController::class, 'update'])->name('gym-platform-subscriptions.update');
        Route::post('/gym-platform-subscriptions/{gymPlatformSubscription}/renew', [AdminGymPlatformSubscriptionController::class, 'renew'])->name('gym-platform-subscriptions.renew');
        Route::post('/gym-platform-subscription-invoices/{gymPlatformSubscriptionInvoice}/mark-paid', [AdminGymPlatformSubscriptionController::class, 'markInvoicePaid'])->name('gym-platform-subscription-invoices.mark-paid');
        Route::get('/enquiries', [AdminEnquiryController::class, 'index'])->name('enquiries.index');
        Route::post('/enquiries/{enquiry}/status', [AdminEnquiryController::class, 'updateStatus'])->name('enquiries.update-status');

        Route::get('/reports', [AdminReportController::class, 'index'])->name('reports.index');
        Route::get('/reports/gyms', [AdminReportController::class, 'gyms'])->name('reports.gyms');
        Route::get('/reports/users', [AdminReportController::class, 'users'])->name('reports.users');
        Route::get('/reports/payments', [AdminReportController::class, 'payments'])->name('reports.payments');
        Route::get('/reports/platform-billing', [AdminReportController::class, 'platformBilling'])->name('reports.platform-billing');
        Route::get('/reports/attendance', [AdminReportController::class, 'attendance'])->name('reports.attendance');
        Route::get('/reports/custom-fees', [AdminReportController::class, 'customFees'])->name('reports.custom-fees');
        Route::get('/reports/export/{type}', [AdminReportController::class, 'export'])->name('reports.export');
        Route::get('/announcements', [AdminAnnouncementController::class, 'index'])->name('announcements.index');
        Route::get('/announcements/create', [AdminAnnouncementController::class, 'create'])->name('announcements.create');
        Route::post('/announcements', [AdminAnnouncementController::class, 'store'])->name('announcements.store');
        Route::get('/announcements/{announcement}', [AdminAnnouncementController::class, 'show'])->name('announcements.show');
        Route::get('/notifications', [AdminAnnouncementController::class, 'notifications'])->name('notifications.index');
        Route::get('/communications', [WebCommunicationController::class, 'index'])->name('communications.index');
        Route::post('/communications/whatsapp/onboarding', [WebCommunicationController::class, 'startOnboarding'])->name('communications.whatsapp.onboarding');
        Route::post('/communications/whatsapp/sync', [WebCommunicationController::class, 'syncTemplates'])->name('communications.whatsapp.sync');
        Route::delete('/communications/whatsapp', [WebCommunicationController::class, 'disconnect'])->name('communications.whatsapp.disconnect');
        Route::post('/communications/templates', [WebCommunicationController::class, 'storeTemplate'])->name('communications.templates.store');
        Route::put('/communications/templates/{template}', [WebCommunicationController::class, 'updateTemplate'])->name('communications.templates.update');
        Route::post('/communications/campaigns', [WebCommunicationController::class, 'storeCampaign'])->name('communications.campaigns.store');
        Route::post('/communications/campaigns/{campaign}/send', [WebCommunicationController::class, 'sendCampaign'])->name('communications.campaigns.send');
        Route::post('/communications/campaigns/{campaign}/cancel', [WebCommunicationController::class, 'cancelCampaign'])->name('communications.campaigns.cancel');
        Route::put('/communications/automations', [WebCommunicationController::class, 'storeAutomation'])->name('communications.automations.store');
        Route::post('/communications/inbox/{conversation}/reply', [WebCommunicationController::class, 'reply'])->name('communications.inbox.reply');
        Route::get('/settings', [AdminSettingController::class, 'index'])->name('settings.index');
        Route::put('/settings', [AdminSettingController::class, 'update'])->name('settings.update');
        Route::get('/audit-logs', [AdminAuditLogController::class, 'index'])->name('audit-logs.index');
        Route::get('/rewards', [AdminRewardController::class, 'index'])->name('rewards.index');
        Route::get('/rewards/gyms/{gym}', [AdminRewardController::class, 'showGym'])->name('rewards.gyms.show');
        Route::put('/rewards/gyms/{gym}', [AdminRewardController::class, 'updateGym'])->name('rewards.gyms.update');
        Route::post('/rewards/goals', [AdminRewardController::class, 'storeGoal'])->name('rewards.goals.store');
        Route::put('/rewards/goals/{goal}', [AdminRewardController::class, 'updateGoal'])->name('rewards.goals.update');
        Route::post('/rewards/goals/{goal}/toggle', [AdminRewardController::class, 'toggleGoal'])->name('rewards.goals.toggle');
        Route::delete('/rewards/goals/{goal}', [AdminRewardController::class, 'destroyGoal'])->name('rewards.goals.destroy');
    });

Route::prefix('gym')
    ->name('web.gym.')
    ->middleware(['auth', 'web_gym_panel'])
    ->group(function (): void {
        Route::get('/dashboard', WebGymDashboardController::class)->name('dashboard');

        Route::get('/events', [WebGymEventController::class, 'index'])->name('events.index');
        Route::post('/events', [WebGymEventController::class, 'store'])->name('events.store');
        Route::get('/events/{event}', [WebGymEventController::class, 'show'])->name('events.show');
        Route::get('/events/{event}/edit', [WebGymEventController::class, 'edit'])->name('events.edit');
        Route::put('/events/{event}', [WebGymEventController::class, 'update'])->name('events.update');
        Route::get('/events/{event}/qr.svg', [WebGymEventController::class, 'qr'])->name('events.qr');
        Route::post('/events/{event}/cancel', [WebGymEventController::class, 'cancel'])->name('events.cancel');
        Route::put('/events/{event}/bookings/{booking}/attendance', [WebGymEventController::class, 'attendance'])->name('events.attendance');

        Route::get('/profile', [WebGymProfileController::class, 'edit'])->name('profile.edit');
        Route::put('/profile', [WebGymProfileController::class, 'update'])->name('profile.update');

        Route::get('/branches', [WebGymBranchController::class, 'index'])->name('branches.index');
        Route::get('/branches/create', [WebGymBranchController::class, 'create'])->name('branches.create');
        Route::post('/branches', [WebGymBranchController::class, 'store'])->name('branches.store');
        Route::get('/branches/{branch}', [WebGymBranchController::class, 'show'])->name('branches.show');
        Route::get('/branches/{branch}/edit', [WebGymBranchController::class, 'edit'])->name('branches.edit');
        Route::put('/branches/{branch}', [WebGymBranchController::class, 'update'])->name('branches.update');
        Route::delete('/branches/{branch}', [WebGymBranchController::class, 'destroy'])->name('branches.destroy');
        Route::post('/branches/{branch}/toggle-status', [WebGymBranchController::class, 'toggleStatus'])->name('branches.toggle-status');

        Route::get('/trainers', [WebGymTrainerController::class, 'index'])->name('trainers.index');
        Route::get('/trainers/create', [WebGymTrainerController::class, 'create'])->name('trainers.create');
        Route::get('/trainers/search/eligible-users', [WebGymTrainerController::class, 'searchEligibleUsers'])->name('trainers.search.eligible-users');
        Route::post('/trainers', [WebGymTrainerController::class, 'store'])->name('trainers.store');
        Route::get('/trainers/{trainer}', [WebGymTrainerController::class, 'show'])->name('trainers.show');
        Route::get('/trainers/{trainer}/edit', [WebGymTrainerController::class, 'edit'])->name('trainers.edit');
        Route::put('/trainers/{trainer}', [WebGymTrainerController::class, 'update'])->name('trainers.update');
        Route::post('/trainers/{trainer}/activate', [WebGymTrainerController::class, 'activate'])->name('trainers.activate');
        Route::post('/trainers/{trainer}/deactivate', [WebGymTrainerController::class, 'deactivate'])->name('trainers.deactivate');
        Route::post('/trainers/{trainer}/assign-members', [WebGymTrainerController::class, 'assignMembers'])->name('trainers.assign-members');
        Route::post('/trainers/{trainer}/toggle-active', [WebGymTrainerController::class, 'toggleActive'])->name('trainers.toggle-active');

        Route::get('/staff', [WebGymStaffController::class, 'index'])->name('staff.index');
        Route::get('/staff/create', [WebGymStaffController::class, 'create'])->name('staff.create');
        Route::get('/staff/search/eligible-users', [WebGymStaffController::class, 'searchEligibleUsers'])->name('staff.search.eligible-users');
        Route::post('/staff', [WebGymStaffController::class, 'store'])->name('staff.store');
        Route::get('/staff/{staff}', [WebGymStaffController::class, 'show'])->name('staff.show');
        Route::get('/staff/{staff}/edit', [WebGymStaffController::class, 'edit'])->name('staff.edit');
        Route::put('/staff/{staff}', [WebGymStaffController::class, 'update'])->name('staff.update');
        Route::post('/staff/{staff}/activate', [WebGymStaffController::class, 'activate'])->name('staff.activate');
        Route::post('/staff/{staff}/deactivate', [WebGymStaffController::class, 'deactivate'])->name('staff.deactivate');
        Route::post('/staff/{staff}/toggle-active', [WebGymStaffController::class, 'toggleActive'])->name('staff.toggle-active');
        Route::delete('/staff/{staff}', [WebGymStaffController::class, 'destroy'])->name('staff.destroy');

        Route::get('/members', [WebGymMemberController::class, 'index'])->name('members.index');
        Route::get('/members/create', [WebGymMemberController::class, 'create'])->name('members.create');
        Route::get('/members/search/eligible-users', [WebGymMemberController::class, 'searchEligibleUsers'])->name('members.search.eligible-users');
        Route::post('/members', [WebGymMemberController::class, 'store'])->name('members.store');
        Route::post('/members/import/preview', [WebGymMemberController::class, 'previewImport'])->name('members.import.preview');
        Route::post('/members/import', [WebGymMemberController::class, 'import'])->name('members.import.store');
        Route::get('/members/{member}', [WebGymMemberController::class, 'show'])->name('members.show');
        Route::get('/members/{member}/edit', [WebGymMemberController::class, 'edit'])->name('members.edit');
        Route::put('/members/{member}', [WebGymMemberController::class, 'update'])->name('members.update');
        Route::post('/members/{member}/activate', [WebGymMemberController::class, 'activate'])->name('members.activate');
        Route::post('/members/{member}/deactivate', [WebGymMemberController::class, 'deactivate'])->name('members.deactivate');
        Route::post('/members/{member}/remove-from-gym', [WebGymMemberController::class, 'removeFromGym'])->name('members.remove-from-gym');
        Route::post('/members/{member}/assign-trainer', [WebGymMemberController::class, 'assignTrainer'])->name('members.assign-trainer');
        Route::get('/self-enrollment', [WebGymSelfEnrollmentController::class, 'index'])->name('self-enrollment.index');
        Route::post('/self-enrollment/{link}/toggle', [WebGymSelfEnrollmentController::class, 'toggle'])->name('self-enrollment.toggle');
        Route::post('/self-enrollment/{link}/rotate', [WebGymSelfEnrollmentController::class, 'rotate'])->name('self-enrollment.rotate');
        Route::get('/self-enrollment/{link}/qr.svg', [WebGymSelfEnrollmentController::class, 'qr'])->name('self-enrollment.qr');
        Route::get('/diet-plans', [WebGymDietPlanController::class, 'index'])->name('diet-plans.index');
        Route::post('/diet-plans', [WebGymDietPlanController::class, 'store'])->name('diet-plans.store');
        Route::get('/diet-plans/{dietPlan}/edit', [WebGymDietPlanController::class, 'edit'])->name('diet-plans.edit');
        Route::put('/diet-plans/{dietPlan}', [WebGymDietPlanController::class, 'update'])->name('diet-plans.update');
        Route::post('/diet-plans/{dietPlan}/status', [WebGymDietPlanController::class, 'updateStatus'])->name('diet-plans.status');
        Route::get('/members/{member}/assign-membership', [WebGymMemberMembershipController::class, 'assignForm'])->name('members.assign-membership');
        Route::post('/members/{member}/assign-membership', [WebGymMemberMembershipController::class, 'assign'])->name('members.assign-membership.store');
        Route::get('/memberships', [WebGymMemberMembershipController::class, 'index'])->name('memberships.index');
        Route::get('/memberships/active', [WebGymMemberMembershipController::class, 'active'])->name('memberships.active');
        Route::get('/memberships/expired', [WebGymMemberMembershipController::class, 'expired'])->name('memberships.expired');
        Route::get('/memberships/expiring-soon', [WebGymMemberMembershipController::class, 'expiringSoon'])->name('memberships.expiring-soon');
        Route::get('/memberships/{membership}', [WebGymMemberMembershipController::class, 'show'])->name('memberships.show');
        Route::get('/custom-fees', [WebGymMemberMembershipController::class, 'customFeesIndex'])->name('custom-fees.index');
        Route::get('/custom-fees/audit-logs', [WebGymMemberMembershipController::class, 'customFeeAuditLogs'])->name('custom-fees.audit-logs');
        Route::post('/memberships/{membership}/renew', [WebGymMemberMembershipController::class, 'renew'])->name('memberships.renew');
        Route::post('/memberships/{membership}/freeze', [WebGymMemberMembershipController::class, 'freeze'])->name('memberships.freeze');
        Route::post('/memberships/{membership}/reactivate', [WebGymMemberMembershipController::class, 'reactivate'])->name('memberships.reactivate');
        Route::post('/memberships/{membership}/extend', [WebGymMemberMembershipController::class, 'extend'])->name('memberships.extend');
        Route::post('/memberships/{membership}/cancel', [WebGymMemberMembershipController::class, 'cancel'])->name('memberships.cancel');
        Route::get('/members/{member}/custom-fee', [WebGymMemberMembershipController::class, 'customFeeForm'])->name('members.custom-fee');
        Route::post('/members/{member}/custom-fee', [WebGymMemberMembershipController::class, 'updateMemberCustomFee'])->name('members.custom-fee.update');
        Route::post('/memberships/{memberMembership}/custom-fee', [WebGymMemberMembershipController::class, 'updateCustomFee'])->name('memberships.custom-fee.update');

        Route::get('/membership-plans', [WebGymMembershipPlanController::class, 'index'])->name('membership-plans.index');
        Route::get('/membership-plans/create', [WebGymMembershipPlanController::class, 'create'])->name('membership-plans.create');
        Route::post('/membership-plans', [WebGymMembershipPlanController::class, 'store'])->name('membership-plans.store');
        Route::get('/membership-plans/{plan}', [WebGymMembershipPlanController::class, 'show'])->name('membership-plans.show');
        Route::get('/membership-plans/{plan}/edit', [WebGymMembershipPlanController::class, 'edit'])->name('membership-plans.edit');
        Route::put('/membership-plans/{plan}', [WebGymMembershipPlanController::class, 'update'])->name('membership-plans.update');
        Route::post('/membership-plans/{plan}/activate', [WebGymMembershipPlanController::class, 'activate'])->name('membership-plans.activate');
        Route::post('/membership-plans/{plan}/deactivate', [WebGymMembershipPlanController::class, 'deactivate'])->name('membership-plans.deactivate');

        Route::get('/payments', [WebGymPaymentController::class, 'index'])->name('payments.index');
        Route::get('/payments/create', [WebGymPaymentController::class, 'create'])->name('payments.create');
        Route::post('/payments', [WebGymPaymentController::class, 'store'])->name('payments.store');
        Route::post('/payments/ledger-entries', [WebGymPaymentController::class, 'storeLedgerEntry'])->name('payments.ledger-entries.store');
        Route::post('/payments/ledger-entries/{ledgerEntry}/reverse', [WebGymPaymentController::class, 'reverseLedgerEntry'])->name('payments.ledger-entries.reverse');
        Route::get('/payments/{payment}', [WebGymPaymentController::class, 'show'])->name('payments.show');
        Route::get('/payments/{payment}/invoice', [WebGymPaymentController::class, 'invoice'])->name('payments.invoice');
        Route::get('/dues', [WebGymPaymentController::class, 'dues'])->name('dues.index');
        Route::get('/members/{member}/payments', [WebGymPaymentController::class, 'memberPayments'])->name('members.payments');
        Route::get('/reports/payments', [WebGymPaymentController::class, 'reports'])->name('reports.payments');
        Route::post('/payments/{memberMembership}/mark-paid', [WebGymPaymentController::class, 'markPaid'])->name('payments.mark-paid');
        Route::post('/payments/{memberMembership}/mark-unpaid', [WebGymPaymentController::class, 'markUnpaid'])->name('payments.mark-unpaid');
        Route::post('/payments/{payment}/reverse', [WebGymPaymentController::class, 'reverse'])->name('payments.reverse');
        Route::get('/compensation', [WebGymCompensationController::class, 'index'])->name('compensation.index');
        Route::get('/compensation/statements/{statement}', [WebGymCompensationController::class, 'showStatement'])->name('compensation.statements.show');
        Route::post('/compensation/profiles', [WebGymCompensationController::class, 'storeProfile'])->name('compensation.profiles.store');
        Route::post('/compensation/generate', [WebGymCompensationController::class, 'generate'])->name('compensation.generate');
        Route::post('/compensation/statements/{statement}/pay', [WebGymCompensationController::class, 'pay'])->name('compensation.statements.pay');
        Route::put('/memberships/{membership}/commissions', [WebGymCompensationController::class, 'updateMembership'])->name('memberships.commissions.update');

        Route::get('/attendance', [WebGymAttendanceController::class, 'index'])->name('attendance.index');
        Route::get('/attendance/search/members', [WebGymAttendanceController::class, 'searchMembers'])->name('attendance.search.members');
        Route::get('/attendance/manual', [WebGymAttendanceController::class, 'manualForm'])->name('attendance.manual');
        Route::post('/attendance/manual', [WebGymAttendanceController::class, 'storeManual'])->name('attendance.manual.store');
        Route::post('/attendance/{attendanceLog}/checkout', [WebGymAttendanceController::class, 'checkout'])->name('attendance.checkout');
        Route::post('/attendance/{attendanceLog}/reset-smart-test', [WebGymAttendanceController::class, 'resetSmartAttendanceTest'])->name('attendance.smart-test-reset');
        Route::post('/attendance/biometric-scan', [WebGymAttendanceController::class, 'biometricScan'])->name('attendance.biometric-scan');
        Route::get('/biometric-devices', [WebGymBiometricDeviceController::class, 'index'])->name('biometric-devices.index');
        Route::post('/biometric-devices', [WebGymBiometricDeviceController::class, 'store'])->name('biometric-devices.store');
        Route::put('/biometric-devices/{device}', [WebGymBiometricDeviceController::class, 'update'])->name('biometric-devices.update');
        Route::post('/biometric-devices/{device}/test-connection', [WebGymBiometricDeviceController::class, 'testConnection'])->name('biometric-devices.test-connection');
        Route::post('/biometric-devices/{device}/rotate-secret', [WebGymBiometricDeviceController::class, 'rotateSecret'])->name('biometric-devices.rotate-secret');
        Route::post('/biometric-devices/{device}/toggle', [WebGymBiometricDeviceController::class, 'toggle'])->name('biometric-devices.toggle');
        Route::get('/smart-attendance-hubs', [WebGymSmartAttendanceHubController::class, 'index'])->name('smart-attendance-hubs.index');
        Route::post('/smart-attendance-hubs', [WebGymSmartAttendanceHubController::class, 'store'])->name('smart-attendance-hubs.store');
        Route::put('/smart-attendance-hubs/{hub}', [WebGymSmartAttendanceHubController::class, 'update'])->name('smart-attendance-hubs.update');
        Route::post('/smart-attendance-hubs/{hub}/toggle', [WebGymSmartAttendanceHubController::class, 'toggle'])->name('smart-attendance-hubs.toggle');
        Route::post('/smart-attendance-hubs/{hub}/rotate-secret', [WebGymSmartAttendanceHubController::class, 'rotateSecret'])->name('smart-attendance-hubs.rotate-secret');
        Route::post('/biometric-events/{event}/resolve', [WebGymBiometricDeviceController::class, 'resolveEvent'])->name('biometric-events.resolve');
        Route::get('/members/{member}/biometrics', [WebGymMemberBiometricController::class, 'show'])->name('members.biometrics.show');
        Route::post('/members/{member}/biometrics', [WebGymMemberBiometricController::class, 'store'])->name('members.biometrics.store');
        Route::post('/member-biometric-links/{link}/confirm', [WebGymMemberBiometricController::class, 'confirm'])->name('members.biometrics.confirm');
        Route::post('/member-biometric-links/{link}/revoke', [WebGymMemberBiometricController::class, 'revoke'])->name('members.biometrics.revoke');
        Route::post('/attendance/corrections', [WebGymAttendanceController::class, 'storeCorrection'])->name('attendance.corrections.store');
        Route::post('/attendance/corrections/{correction}/approve', [WebGymAttendanceController::class, 'approveCorrection'])->name('attendance.corrections.approve');
        Route::post('/attendance/corrections/{correction}/reject', [WebGymAttendanceController::class, 'rejectCorrection'])->name('attendance.corrections.reject');
        Route::get('/attendance/today', [WebGymAttendanceController::class, 'today'])->name('attendance.today');
        Route::get('/members/{member}/attendance', [WebGymAttendanceController::class, 'memberHistory'])->name('members.attendance');

        Route::get('/announcements', [WebGymAnnouncementController::class, 'index'])->name('announcements.index');
        Route::get('/announcements/create', [WebGymAnnouncementController::class, 'create'])->name('announcements.create');
        Route::get('/announcements/member-options', [WebGymAnnouncementController::class, 'memberOptions'])->name('announcements.member-options');
        Route::post('/announcements', [WebGymAnnouncementController::class, 'store'])->name('announcements.store');
        Route::get('/announcements/{announcement}', [WebGymAnnouncementController::class, 'show'])->name('announcements.show');
        Route::delete('/announcements/{announcement}', [WebGymAnnouncementController::class, 'destroy'])->name('announcements.destroy');
        Route::get('/notifications', [WebGymAnnouncementController::class, 'notifications'])->name('notifications.index');
        Route::get('/scheduled-reminders', [WebGymReminderController::class, 'index'])->name('reminders.index');
        Route::post('/scheduled-reminders/run-due', [WebGymReminderController::class, 'runDue'])->name('reminders.run-due');
        Route::get('/communications', [WebCommunicationController::class, 'index'])->name('communications.index');
        Route::post('/communications/whatsapp/onboarding', [WebCommunicationController::class, 'startOnboarding'])->name('communications.whatsapp.onboarding');
        Route::post('/communications/whatsapp/sync', [WebCommunicationController::class, 'syncTemplates'])->name('communications.whatsapp.sync');
        Route::delete('/communications/whatsapp', [WebCommunicationController::class, 'disconnect'])->name('communications.whatsapp.disconnect');
        Route::post('/communications/templates', [WebCommunicationController::class, 'storeTemplate'])->name('communications.templates.store');
        Route::put('/communications/templates/{template}', [WebCommunicationController::class, 'updateTemplate'])->name('communications.templates.update');
        Route::post('/communications/campaigns', [WebCommunicationController::class, 'storeCampaign'])->name('communications.campaigns.store');
        Route::post('/communications/campaigns/{campaign}/send', [WebCommunicationController::class, 'sendCampaign'])->name('communications.campaigns.send');
        Route::post('/communications/campaigns/{campaign}/cancel', [WebCommunicationController::class, 'cancelCampaign'])->name('communications.campaigns.cancel');
        Route::put('/communications/automations', [WebCommunicationController::class, 'storeAutomation'])->name('communications.automations.store');
        Route::post('/communications/inbox/{conversation}/reply', [WebCommunicationController::class, 'reply'])->name('communications.inbox.reply');

        Route::get('/leads', [WebGymTrialRequestController::class, 'index'])->name('leads.index');
        Route::get('/trial-requests', [WebGymTrialRequestController::class, 'index'])->name('trial-requests.index');
        Route::get('/trial-requests/{trial}', [WebGymTrialRequestController::class, 'show'])->name('trial-requests.show');
        Route::put('/trial-requests/{trialRequest}', [WebGymTrialRequestController::class, 'update'])->name('trial-requests.update');
        Route::post('/trial-requests/{trial}/accept', [WebGymTrialRequestController::class, 'accept'])->name('trial-requests.accept');
        Route::post('/trial-requests/{trial}/reject', [WebGymTrialRequestController::class, 'reject'])->name('trial-requests.reject');
        Route::post('/trial-requests/{trial}/complete', [WebGymTrialRequestController::class, 'complete'])->name('trial-requests.complete');
        Route::post('/trial-requests/{trial}/convert', [WebGymTrialRequestController::class, 'convert'])->name('trial-requests.convert');
        Route::post('/trial-requests/{trial}/assign-trainer', [WebGymTrialRequestController::class, 'assignTrainer'])->name('trial-requests.assign-trainer');

        Route::get('/reports', [WebGymReportController::class, 'index'])->name('reports.index');
        Route::get('/reports/revenue', [WebGymReportController::class, 'revenue'])->name('reports.revenue');
        Route::get('/reports/dues', [WebGymReportController::class, 'dues'])->name('reports.dues');
        Route::get('/reports/memberships', [WebGymReportController::class, 'memberships'])->name('reports.memberships');
        Route::get('/reports/attendance', [WebGymReportController::class, 'attendance'])->name('reports.attendance');
        Route::get('/reports/trainers', [WebGymReportController::class, 'trainers'])->name('reports.trainers');
        Route::get('/reports/custom-fees', [WebGymReportController::class, 'customFees'])->name('reports.custom-fees');
        Route::get('/reports/leads', [WebGymReportController::class, 'leads'])->name('reports.leads');
        Route::get('/reports/export/{type}', [WebGymReportController::class, 'export'])->name('reports.export');
        Route::get('/settings', [WebGymSettingController::class, 'index'])->name('settings.index');
        Route::get('/rewards', [WebGymRewardController::class, 'index'])->name('rewards.index');
        Route::put('/rewards/settings', [WebGymRewardController::class, 'updateSettings'])->name('rewards.settings.update');
        Route::put('/rewards/branches/{branch}/weekly-off', [WebGymRewardController::class, 'updateWeeklyOff'])->name('rewards.branches.weekly-off.update');
        Route::post('/rewards/closures', [WebGymRewardController::class, 'storeClosure'])->name('rewards.closures.store');
        Route::delete('/rewards/closures/{closure}', [WebGymRewardController::class, 'destroyClosure'])->name('rewards.closures.destroy');
        Route::post('/rewards/awards', [WebGymRewardController::class, 'award'])->name('rewards.awards.store');
        Route::post('/rewards/awards/{event}/reverse', [WebGymRewardController::class, 'reverseAward'])->name('rewards.awards.reverse');
        Route::post('/rewards/perks', [WebGymRewardController::class, 'storePerk'])->name('rewards.perks.store');
        Route::post('/rewards/perks/{perk}/disable', [WebGymRewardController::class, 'disablePerk'])->name('rewards.perks.disable');
        Route::post('/rewards/claims/{claim}/fulfill', [WebGymRewardController::class, 'fulfillClaim'])->name('rewards.claims.fulfill');
        Route::post('/rewards/goals', [WebGymRewardController::class, 'storeGoal'])->name('rewards.goals.store');
        Route::put('/rewards/goals/{goal}', [WebGymRewardController::class, 'updateGoal'])->name('rewards.goals.update');
        Route::post('/rewards/goals/{goal}/toggle', [WebGymRewardController::class, 'toggleGoal'])->name('rewards.goals.toggle');
        Route::delete('/rewards/goals/{goal}', [WebGymRewardController::class, 'destroyGoal'])->name('rewards.goals.destroy');
        Route::put('/settings', [WebGymSettingController::class, 'update'])->name('settings.update');
        Route::get('/audit-logs', [WebGymAuditLogController::class, 'index'])->name('audit-logs.index');
        Route::get('/audit-logs/export', [WebGymAuditLogController::class, 'export'])->name('audit-logs.export');

        Route::get('/public-listing-settings', [WebGymPublicListingController::class, 'edit'])->name('public-listing.edit');
        Route::put('/public-listing-settings', [WebGymPublicListingController::class, 'update'])->name('public-listing.update');
    });
Route::middleware('signed')->group(function (): void {
    Route::get('/independent-trainer-member-invitations/{invitation}/review', [IndependentTrainerMemberInvitationController::class, 'review'])->name('independent-trainer-member-invitations.review');
    Route::post('/independent-trainer-member-invitations/{invitation}/review', [IndependentTrainerMemberInvitationController::class, 'respond'])->name('independent-trainer-member-invitations.respond');
    Route::get('/member-email-invitations/{invitation}/review', [MemberEmailInvitationController::class, 'review'])->name('member-email-invitations.review');
    Route::post('/member-email-invitations/{invitation}/review', [MemberEmailInvitationController::class, 'respond'])->name('member-email-invitations.respond');
    Route::get('/trainer-email-invitations/{invitation}/review', [TrainerEmailInvitationController::class, 'review'])->name('trainer-email-invitations.review');
    Route::post('/trainer-email-invitations/{invitation}/review', [TrainerEmailInvitationController::class, 'respond'])->name('trainer-email-invitations.respond');
});
