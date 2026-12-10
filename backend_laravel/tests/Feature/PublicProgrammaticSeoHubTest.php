<?php

namespace Tests\Feature;

use App\Models\Exercise;
use App\Models\FoodCatalogItem;
use App\Models\Gym;
use App\Models\GymPlatformSubscription;
use App\Models\PlatformSetting;
use App\Models\PlatformSubscriptionPlan;
use App\Models\User;
use App\Models\WorkoutBook;
use App\Models\WorkoutTemplate;
use App\Models\WorkoutTemplateDay;
use App\Models\WorkoutTemplateExercise;
use App\Http\Controllers\Web\Public\PublicSeoHubController;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class PublicProgrammaticSeoHubTest extends TestCase
{
    use RefreshDatabase;

    public function test_public_exercise_library_exposes_global_exercises_only_with_howto_schema_and_canonical_redirect(): void
    {
        $gym = Gym::query()->create([
            'name' => 'Private Gym',
            'slug' => 'private-gym',
            'timezone' => 'Asia/Kolkata',
            'status' => 'active',
            'is_active' => true,
        ]);

        $globalExercise = Exercise::query()->create([
            'name' => 'Barbell Bench Press',
            'body_part' => 'chest',
            'muscle_group' => 'chest',
            'target_muscle' => 'pectoralis major',
            'secondary_muscles' => ['triceps', 'anterior deltoid'],
            'equipment' => 'barbell',
            'difficulty' => 'intermediate',
            'movement_pattern' => 'horizontal push',
            'instructions' => "1. Lie flat on the bench and grip the bar outside shoulder width.\n2. Lower the bar under control to mid-chest.\n3. Press back up cleanly without bouncing.",
            'is_global' => true,
            'is_active' => true,
            'status' => 'active',
        ]);

        $privateExercise = Exercise::query()->create([
            'gym_id' => $gym->id,
            'name' => 'Secret Studio Isometric',
            'muscle_group' => 'core',
            'equipment' => 'bodyweight',
            'is_global' => false,
            'is_active' => true,
            'status' => 'active',
        ]);

        $this->get(route('public.exercises.index'))
            ->assertOk()
            ->assertSee('Barbell Bench Press')
            ->assertDontSee('Secret Studio Isometric')
            ->assertSee('CollectionPage', false);

        $canonicalUrl = route('public.exercises.show', [
            'exercise' => $globalExercise->id,
            'slug' => 'barbell-bench-press',
        ]);

        $this->get(route('public.exercises.show', [
            'exercise' => $globalExercise->id,
            'slug' => 'wrong-slug',
        ]))->assertStatus(301)->assertRedirect($canonicalUrl);

        $detail = $this->get($canonicalUrl)
            ->assertOk()
            ->assertSee('Barbell Bench Press')
            ->assertSee('Lie flat on the bench')
            ->assertSee('HowTo', false)
            ->assertSee('BreadcrumbList', false);

        $schemas = $this->structuredDataFrom($detail->getContent());
        $this->assertNotNull(collect($schemas)->firstWhere('@type', 'HowTo'));

        $this->get(route('public.exercises.show', [
            'exercise' => $privateExercise->id,
            'slug' => 'secret-studio-isometric',
        ]))->assertNotFound();
    }

    public function test_public_workout_books_show_published_programs_and_hide_drafts(): void
    {
        $user = User::factory()->create();
        $exercise = Exercise::query()->create([
            'name' => 'Goblet Squat',
            'muscle_group' => 'quads',
            'equipment' => 'dumbbell',
            'is_global' => true,
            'is_active' => true,
            'status' => 'active',
        ]);

        $publishedBook = WorkoutBook::query()->create([
            'created_by_user_id' => $user->id,
            'name' => '4-Day Indian Strength Foundation',
            'slug' => '4-day-indian-strength-foundation',
            'goal' => 'strength',
            'difficulty' => 'beginner',
            'days_per_week' => 4,
            'duration_weeks' => 8,
            'description' => 'Four sessions a week focused on squat, hinge, press, and row basics.',
            'status' => 'published',
        ]);

        $template = WorkoutTemplate::query()->create([
            'workout_book_id' => $publishedBook->id,
            'created_by_user_id' => $user->id,
            'name' => 'Foundation Upper/Lower',
            'status' => 'active',
            'is_public_catalog' => true,
        ]);

        $day = WorkoutTemplateDay::query()->create([
            'workout_template_id' => $template->id,
            'day_number' => 1,
            'label' => 'Lower Body A',
            'focus' => 'Quads & Glutes',
        ]);

        WorkoutTemplateExercise::query()->create([
            'workout_template_day_id' => $day->id,
            'exercise_id' => $exercise->id,
            'sort_order' => 1,
            'sets' => 4,
            'reps' => '8-10',
            'rest_seconds' => 90,
        ]);

        WorkoutBook::query()->create([
            'created_by_user_id' => $user->id,
            'name' => 'Unpublished Internal Draft',
            'slug' => 'unpublished-internal-draft',
            'status' => 'draft',
        ]);

        $this->get(route('public.workout-books.index'))
            ->assertOk()
            ->assertSee('4-Day Indian Strength Foundation')
            ->assertDontSee('Unpublished Internal Draft');

        $this->get(route('public.workout-books.show', $publishedBook->slug))
            ->assertOk()
            ->assertSee('4-Day Indian Strength Foundation')
            ->assertSee('Lower Body A')
            ->assertSee('Goblet Squat')
            ->assertSee('BreadcrumbList', false);

        $this->get(route('public.workout-books.show', 'unpublished-internal-draft'))
            ->assertNotFound();
    }

    public function test_public_food_catalog_exposes_global_active_foods_only(): void
    {
        $user = User::factory()->create();

        FoodCatalogItem::query()->create([
            'created_by_user_id' => null,
            'name' => 'Low-Fat Paneer',
            'category' => 'dairy',
            'default_quantity' => '100 g',
            'serving_size_g' => 100,
            'calories' => 180,
            'protein_g' => 20.0,
            'carbs_g' => 3.5,
            'fats_g' => 9.0,
            'fiber_g' => 0,
            'is_active' => true,
        ]);

        FoodCatalogItem::query()->create([
            'created_by_user_id' => $user->id,
            'name' => 'Member Private Shake',
            'category' => 'supplement',
            'calories' => 300,
            'protein_g' => 30,
            'carbs_g' => 10,
            'fats_g' => 5,
            'is_active' => true,
        ]);

        $this->get(route('public.foods.index'))
            ->assertOk()
            ->assertSee('Low-Fat Paneer')
            ->assertSee('180 kcal')
            ->assertSee('Dataset', false)
            ->assertDontSee('Member Private Shake');
    }

    public function test_city_gym_directory_page_lists_approved_gyms_with_item_list_schema(): void
    {
        $plan = PlatformSubscriptionPlan::query()->create([
            'name' => 'Free Standard',
            'slug' => 'free-standard',
            'status' => 'active',
            'billing_period' => 'month',
            'billing_interval_count' => 1,
            'price' => 0,
        ]);

        $gym = Gym::query()->create([
            'name' => 'Indiranagar Barbell Club',
            'slug' => 'indiranagar-barbell-club',
            'timezone' => 'Asia/Kolkata',
            'status' => 'active',
            'approval_status' => 'approved',
            'is_active' => true,
            'city' => 'Bengaluru',
            'state' => 'Karnataka',
            'public_listing_enabled' => true,
            'public_listing_approval_status' => 'approved',
            'operational_access_enabled' => true,
        ]);

        GymPlatformSubscription::query()->create([
            'gym_id' => $gym->id,
            'platform_subscription_plan_id' => $plan->id,
            'status' => 'active',
            'starts_at' => now()->subDay(),
            'ends_at' => now()->addMonth(),
        ]);

        $response = $this->get(route('public.gyms.city', 'bengaluru'))
            ->assertOk()
            ->assertSee('Best gyms in Bengaluru')
            ->assertSee('Indiranagar Barbell Club')
            ->assertSee('ItemList', false)
            ->assertSee('BreadcrumbList', false);

        $schemas = collect($this->structuredDataFrom($response->getContent()));
        $this->assertSame('Best Gyms in Bengaluru', $schemas->firstWhere('@type', 'ItemList')['name'] ?? null);

        $this->get(route('public.gyms.city', 'atlantis-unknown'))
            ->assertNotFound();
    }

    public function test_all_indian_city_crm_pages_and_alternative_guides_render_cleanly_with_synced_faqs(): void
    {
        foreach (PublicSeoHubController::indianCities() as $slug => $city) {
            $response = $this->get(route('public.gym-crm-city', $slug))
                ->assertOk()
                ->assertSee($city['name'])
                ->assertSee('₹0')
                ->assertDontSee('Platform Admin')
                ->assertDontSee('Smart Attendance')
                ->assertDontSee('BLE Hub');

            $faqSchema = collect($this->structuredDataFrom($response->getContent()))->firstWhere('@type', 'FAQPage');
            $this->assertIsArray($faqSchema);
            $this->assertGreaterThanOrEqual(4, count($faqSchema['mainEntity'] ?? []));
        }

        foreach (PublicSeoHubController::alternatives() as $slug => $alt) {
            $response = $this->get(route('public.alternatives.show', $slug))
                ->assertOk()
                ->assertSee($alt['h1'])
                ->assertDontSee('Platform Admin')
                ->assertDontSee('Smart Attendance')
                ->assertDontSee('BLE Hub');

            $faqSchema = collect($this->structuredDataFrom($response->getContent()))->firstWhere('@type', 'FAQPage');
            $this->assertIsArray($faqSchema);
            $this->assertGreaterThanOrEqual(4, count($faqSchema['mainEntity'] ?? []));
        }

        $this->get(route('public.gym-crm-city', 'non-existent-city'))->assertNotFound();
        $this->get(route('public.alternatives.show', 'non-existent-alt'))->assertNotFound();
    }

    public function test_sitemap_dynamically_includes_wave_2_hubs_cities_exercises_and_workout_books(): void
    {
        $user = User::factory()->create();

        $exercise = Exercise::query()->create([
            'name' => 'Romanian Deadlift',
            'muscle_group' => 'hamstrings',
            'is_global' => true,
            'is_active' => true,
            'status' => 'active',
        ]);

        $book = WorkoutBook::query()->create([
            'created_by_user_id' => $user->id,
            'name' => 'Upper Lower Split',
            'slug' => 'upper-lower-split',
            'status' => 'published',
        ]);

        $response = $this->get(route('public.sitemap'))->assertOk();
        $xml = simplexml_load_string($response->getContent());
        $this->assertNotFalse($xml);

        $urls = [];
        foreach ($xml->url as $entry) {
            $urls[] = (string) $entry->loc;
        }

        $this->assertContains(route('public.exercises.index'), $urls);
        $this->assertContains(route('public.workout-books.index'), $urls);
        $this->assertContains(route('public.foods.index'), $urls);
        $this->assertContains(route('public.exercises.show', ['exercise' => $exercise->id, 'slug' => Str::slug($exercise->name)]), $urls);
        $this->assertContains(route('public.workout-books.show', $book->slug), $urls);
        $this->assertContains(route('public.gym-crm-city', 'mumbai'), $urls);
        $this->assertContains(route('public.alternatives.show', 'paid-indian-gym-crms'), $urls);
        $this->assertSame($urls, array_values(array_unique($urls)));
    }

    public function test_public_app_pages_render_store_links_admin_asset_and_dynamic_ios_urls(): void
    {
        foreach (['dashboard', 'branches', 'payments', 'payroll', 'workspaces'] as $screen) {
            $this->assertFileExists(public_path("images/product/admin/{$screen}-720.webp"));
        }

        foreach (['dashboard', 'members', 'payments', 'attendance', 'payroll'] as $screen) {
            $this->assertFileExists(public_path("images/product/web-crm/{$screen}-1440.webp"));
        }

        $adminResponse = $this->get(route('public.gym-admin-app'))
            ->assertOk()
            ->assertSee('https://play.google.com/store/apps/details?id=com.techybugs.gymatlas.admin', false)
            ->assertSee('images/product/admin/dashboard-720.webp', false)
            ->assertSee('images/product/admin/branches-720.webp', false)
            ->assertSee('images/product/admin/payments-720.webp', false)
            ->assertSee('images/product/admin/payroll-720.webp', false)
            ->assertSee('images/product/admin/workspaces-720.webp', false)
            ->assertSee('href="https://apps.apple.com/in/app/id6844947470"', false)
            ->assertDontSee('Smart Attendance')
            ->assertDontSee('BLE Hub');

        $adminMobileSchema = collect($this->structuredDataFrom($adminResponse->getContent()))
            ->firstWhere('@type', 'MobileApplication');
        $this->assertSame(
            'https://play.google.com/store/apps/details?id=com.techybugs.gymatlas.admin',
            $adminMobileSchema['installUrl'] ?? null,
        );

        $this->get(route('public.free-gym-crm'))
            ->assertOk()
            ->assertSee('images/product/web-crm/dashboard-1440.webp', false)
            ->assertSee('images/product/web-crm/payments-1440.webp', false)
            ->assertSee('images/product/admin/dashboard-720.webp', false)
            ->assertSee('https://play.google.com/store/apps/details?id=com.techybugs.gymatlas.admin', false)
            ->assertDontSee('Smart Attendance')
            ->assertDontSee('BLE Hub');

        $this->get(route('public.home'))
            ->assertOk()
            ->assertSee('images/product/web-crm/dashboard-1440.webp', false)
            ->assertSee('images/product/admin/dashboard-720.webp', false);

        foreach ([
            route('public.member-app') => 'com.techybugs.gymatlas.member',
            route('public.workout-tracker-app') => 'com.techybugs.gymatlas.member',
            route('public.trainer-app') => 'com.techybugs.gymatlas.trainer',
        ] as $url => $packageId) {
            $iosUrl = $packageId === 'com.techybugs.gymatlas.trainer'
                ? 'https://apps.apple.com/in/app/gym-atlas-coach/id6796442592'
                : 'https://apps.apple.com/in/app/gym-atlas-fitness-workouts/id6796442492';

            $res = $this->get($url)
                ->assertOk()
                ->assertSee('https://play.google.com/store/apps/details?id='.$packageId, false)
                ->assertSee('href="'.$iosUrl.'"', false)
                ->assertDontSee('Smart Attendance');

            $schema = collect($this->structuredDataFrom($res->getContent()))
                ->firstWhere('@type', 'MobileApplication');
            $this->assertSame(
                'https://play.google.com/store/apps/details?id='.$packageId,
                $schema['installUrl'] ?? null,
            );
        }

        PlatformSetting::query()->updateOrCreate(
            ['key' => 'admin_ios_store_url'],
            ['value' => ['value' => 'https://apps.apple.com/in/app/gym-atlas-admin/id999999999']],
        );

        $updatedAdmin = $this->get(route('public.gym-admin-app'))
            ->assertOk()
            ->assertSee('https://apps.apple.com/in/app/gym-atlas-admin/id999999999', false)
            ->assertSee('App Store (iOS)');

        $updatedSchema = collect($this->structuredDataFrom($updatedAdmin->getContent()))
            ->firstWhere('@type', 'MobileApplication');
        $this->assertContains(
            'https://apps.apple.com/in/app/gym-atlas-admin/id999999999',
            $updatedSchema['sameAs'] ?? [],
        );
    }

    private function structuredDataFrom(string $html): array
    {
        preg_match_all(
            '~<script\s+type=["\']application/ld\+json["\']>(.*?)</script>~s',
            $html,
            $matches,
        );

        return array_map(
            fn (string $json): array => json_decode($json, true, flags: JSON_THROW_ON_ERROR),
            $matches[1],
        );
    }
}
