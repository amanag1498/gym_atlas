@php
    $features = [
        ['ti-activity', 'Unlimited splits — zero paywall caps', 'Save every Push/Pull/Legs, Upper/Lower, or 5-day strength block you want. Never hit a "3-routine limit" asking for a monthly Pro upgrade.'],
        ['ti-book', 'Workout Books & Exercise Catalog', 'Need structure? Pick a ready-to-run split from Workout Books or browse the Exercise Catalog by muscle group and equipment.'],
        ['ti-player-play', 'Fast logging between heavy sets', 'Your previous session numbers sit right beside today’s working sets, so progressive overload takes two taps instead of guesswork.'],
        ['ti-trending-up', 'Automatic PRs & weekly volume', 'Watch Personal Records and weekly set volume climb on squat, bench, deadlift, and accessories over weeks and months.'],
        ['ti-share', 'PDF export & public routine links', 'Send a workout plan as a clean PDF or share a web link so training partners can preview and copy it straight into their own app.'],
        ['ti-apple', 'Everyday Indian meals & macro tracking', 'Log roti, dal, paneer, curd, eggs, chicken, or whey using the built-in Food Catalog and build flexible meal plans without fighting Western-only apps.'],
        ['ti-camera', 'Body weight, measurements & private photos', 'Track morning weight, tape measurements, and progress photos privately—plus daily steps, distance, and active calories on supported Android phones.'],
        ['ti-building', 'Keep everything even if you switch gyms', 'Your training logbook stays yours independently. Link a gym on Atlas whenever you want receipts, QR/biometric check-ins, streaks, and coach chat alongside it.'],
    ];

    $faqs = [
        [
            'question' => 'Can I use the Gym Atlas workout tracker without joining a gym?',
            'answer' => 'Yes. You can create a free account on iOS or Android and use workouts, Workout Books, PR and volume analytics, diet plans, Food Catalog macros, and body progress tracking completely independently.',
        ],
        [
            'question' => 'Is there a limit on how many workout routines I can save for free?',
            'answer' => 'No. Unlike workout apps that limit free accounts to 3 or 4 templates, Gym Atlas lets you build and save unlimited personal workout plans at ₹0.',
        ],
        [
            'question' => 'Can I export or share my workout routine with a friend?',
            'answer' => 'Yes. You can export workout plans to PDF or create a public share link so anyone can preview the routine in a browser and copy it into their own Gym Atlas account.',
        ],
        [
            'question' => 'Does the diet tracker support Indian home meals and macros?',
            'answer' => 'Yes. You can build flexible meal-based plans, reuse templates, search the built-in Food Catalog with calories and macros for Indian and general foods, and log meal completion.',
        ],
        [
            'question' => 'What happens if I join a gym on Atlas later?',
            'answer' => 'All of your personal workout logs, PRs, diet records, and body measurements stay in your account, while your gym membership, PDF receipts, attendance history, rewards, and assigned trainer appear alongside them.',
        ],
    ];

    $memberStoreUrls = app(\App\Services\Platform\PlatformSettingService::class)->publicStoreUrls()['member'] ?? ['android' => null, 'ios' => null];
    $memberSameAs = array_values(array_filter([$memberStoreUrls['android'] ?? null, $memberStoreUrls['ios'] ?? null]));

    $mobileAppSchema = array_filter([
        '@context' => 'https://schema.org',
        '@type' => 'MobileApplication',
        'name' => 'Gym Atlas',
        'operatingSystem' => 'iOS, Android',
        'applicationCategory' => 'HealthApplication',
        'offers' => ['@type' => 'Offer', 'price' => '0', 'priceCurrency' => 'INR'],
        'description' => 'Free iOS and Android workout tracker, gym logbook, Workout Books, PR analytics, PDF workout export, and Indian & global Food Catalog diet tracker. No gym required.',
        'installUrl' => $memberSameAs[0] ?? null,
        'sameAs' => $memberSameAs !== [] ? $memberSameAs : null,
    ], static fn (mixed $value): bool => $value !== null);

    $faqSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'FAQPage',
        'mainEntity' => collect($faqs)->map(fn (array $faq): array => [
            '@type' => 'Question',
            'name' => $faq['question'],
            'acceptedAnswer' => ['@type' => 'Answer', 'text' => $faq['answer']],
        ])->all(),
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Workout Tracker App', 'item' => route('public.workout-tracker-app')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Free Workout Tracker, Gym Logbook & Diet App (iOS & Android)"
    page-description="Log unlimited workouts, track PRs and volume, follow Workout Books, export plans to PDF, and track Indian & everyday food macros for ₹0 on iOS and Android. No gym required."
    :schemas="[$mobileAppSchema, $faqSchema, $breadcrumbSchema]"
>
    <div class="atlas-app-story atlas-member-story">
        {{-- Pure White Apple Launch 3-Phone Hero --}}
        <section class="cine-hero-light border-b border-[#E2E8F0]">
            <div class="public-container-wide">
                <div class="cine-center-head">
                    <span class="atlas-section-eyebrow">Free Workout &amp; Diet Tracker · iOS &amp; Android · ₹0</span>
                    <h1 class="cine-display cine-display-light">Walk into the gym knowing <span class="cine-gradient-word-light">the exact weight to beat.</span></h1>
                    <p class="cine-lead cine-lead-light">Your everyday lifting logbook and Indian meal tracker on iPhone &amp; Android. Save unlimited splits with zero paywalls, track Personal Records, and keep every kilo logged—even without a gym.</p>
                    <div class="cine-actions">
                        <a href="#tracker-features" class="public-button public-button-primary cine-btn-pill">See all tracker features <span aria-hidden="true">→</span></a>
                        <a href="{{ route('public.tools') }}#onerm-calc" class="public-button public-button-secondary cine-btn-pill">1RM &amp; Macro Calculators</a>
                        <a href="{{ route('public.compare') }}" class="public-button public-button-secondary cine-btn-pill">Compare vs paid trackers</a>
                    </div>
                    <x-public.store-badges app="member" tone="light" />
                </div>

                <div class="cine-phone-trio">
                    <div class="cine-phone-trio-item is-side">
                        <figure class="cine-phone-shell">
                            <img src="{{ asset('images/product/member/activity-720.webp') }}" alt="Gym Atlas daily activity screen showing workouts and metrics." width="720" height="1280" fetchpriority="high">
                        </figure>
                    </div>
                    <div class="cine-phone-trio-item is-center">
                        <figure class="cine-phone-shell">
                            <img src="{{ asset('images/product/member/workouts-720.webp') }}" alt="Gym Atlas free workout tracker app showing workout routines and training plans." width="720" height="1280" fetchpriority="high">
                        </figure>
                    </div>
                    <div class="cine-phone-trio-item is-side">
                        <figure class="cine-phone-shell">
                            <img src="{{ asset('images/product/member/workout-history-720.webp') }}" alt="Gym Atlas workout history screen showing past training sessions." width="720" height="1280" fetchpriority="high">
                        </figure>
                    </div>
                </div>
            </div>
        </section>

        <section id="tracker-features" class="ops-section bg-slate-50" aria-labelledby="tracker-features-heading">
            <div class="public-container-wide">
                <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
                    <div class="public-section-heading">
                        <p class="atlas-section-eyebrow">Everything included free</p>
                        <h2 id="tracker-features-heading" class="mt-2">Built for steady progression, not subscription prompts.</h2>
                    </div>
                    <p class="max-w-2xl leading-8 text-[#475569] lg:justify-self-end">Train completely solo on iOS and Android for ₹0. Connect a gym later only if you want membership receipts, check-ins, streaks, and coach chat in one place.</p>
                </div>
                <div class="ops-index mt-10">
                    @foreach ($features as $feature)
                        <article class="ops-module">
                            <span class="ops-module-number">{{ str_pad((string) $loop->iteration, 2, '0', STR_PAD_LEFT) }}</span>
                            <h3>{{ $feature[1] }}</h3>
                            <p>{{ $feature[2] }}</p>
                            <div class="ops-tags"><span><i class="ti {{ $feature[0] }} mr-1" aria-hidden="true"></i> Free on iOS &amp; Android</span></div>
                        </article>
                    @endforeach
                </div>

                <div class="cine-hairline-grid is-4 mt-14 bg-white">
                    <a class="cine-hairline-cell" href="{{ route('public.exercises.index') }}"><span class="inline-flex h-10 w-10 items-center justify-center rounded-full bg-[#465FFF]/10 text-[#465FFF]"><i class="ti ti-activity"></i></span><h3 class="mt-4 text-lg font-bold text-[#0F172A]">Free Exercise Library</h3><p class="mt-2 text-sm text-[#475569]">Search exercises by target muscle, equipment, and form steps.</p><span class="mt-auto pt-4 text-sm font-semibold text-[#3641F5]">Browse exercises →</span></a>
                    <a class="cine-hairline-cell" href="{{ route('public.workout-books.index') }}"><span class="inline-flex h-10 w-10 items-center justify-center rounded-full bg-[#465FFF]/10 text-[#465FFF]"><i class="ti ti-book"></i></span><h3 class="mt-4 text-lg font-bold text-[#0F172A]">Free Workout Books</h3><p class="mt-2 text-sm text-[#475569]">Ready-to-run 3- to 6-day splits for strength and fat loss.</p><span class="mt-auto pt-4 text-sm font-semibold text-[#3641F5]">Browse programs →</span></a>
                    <a class="cine-hairline-cell" href="{{ route('public.foods.index') }}"><span class="inline-flex h-10 w-10 items-center justify-center rounded-full bg-[#465FFF]/10 text-[#465FFF]"><i class="ti ti-apple"></i></span><h3 class="mt-4 text-lg font-bold text-[#0F172A]">Indian Food Macros</h3><p class="mt-2 text-sm text-[#475569]">Calories, protein, carbs &amp; fats across Indian and daily meals.</p><span class="mt-auto pt-4 text-sm font-semibold text-[#3641F5]">Browse foods →</span></a>
                    <a class="cine-hairline-cell" href="{{ route('public.tools') }}#onerm-calc"><span class="inline-flex h-10 w-10 items-center justify-center rounded-full bg-[#465FFF]/10 text-[#465FFF]"><i class="ti ti-calculator"></i></span><h3 class="mt-4 text-lg font-bold text-[#0F172A]">1RM &amp; Macro Calculators</h3><p class="mt-2 text-sm text-[#475569]">Estimate working weights and daily Indian protein targets.</p><span class="mt-auto pt-4 text-sm font-semibold text-[#3641F5]">Open calculators →</span></a>
                </div>
            </div>
        </section>

        <section class="ops-section bg-white border-t border-[#E2E8F0]" aria-labelledby="tracker-faq-heading">
            <div class="public-container">
                <div class="public-section-heading">
                    <p class="atlas-section-eyebrow">Lifter &amp; member questions</p>
                    <h2 id="tracker-faq-heading" class="mt-2">Straight answers about the free tracker.</h2>
                </div>
                <div class="atlas-faq-ledger mt-10 rounded-[1.25rem] px-5 sm:px-8">
                    @foreach ($faqs as $faq)
                        <details>
                            <summary><span>{{ $faq['question'] }}</span></summary>
                            <p class="atlas-faq-answer">{{ $faq['answer'] }}</p>
                        </details>
                    @endforeach
                </div>
            </div>
        </section>

        <section class="public-section-compact bg-white border-t border-[#E2E8F0]">
            <div class="public-container">
                <x-public.cta-section
                    eyebrow="Free on iOS & Android"
                    title="Start logging every set today with zero routine limits."
                    copy="Try our free 1RM & Indian Macro Calculators, or browse public gyms near you."
                    primary-label="Open 1RM & Macro Calculators"
                    :primary-href="route('public.tools')"
                    secondary-label="Find gyms near you"
                    :secondary-href="route('public.gyms.index')"
                />
            </div>
        </section>
    </div>
</x-public.layouts.app>
