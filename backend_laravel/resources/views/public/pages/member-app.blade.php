@php
    $capabilityGroups = [
        [
            'eyebrow' => 'Free personal tracker from day one',
            'title' => 'Start logging workouts and meals without joining a gym.',
            'copy' => 'Use the Member App on iOS and Android independently for unlimited personal workout routines, Workout Books, diet plans, and progress history. A gym connection is optional and can be added whenever you want.',
            'items' => ['Unlimited personal routines & Workout Books', 'Meal-based diet plans & Food Catalog macros', 'Weight, body measurements & progress photos'],
        ],
        [
            'eyebrow' => 'Training & progressive overload',
            'title' => 'Log sets in seconds and share routines cleanly.',
            'copy' => 'Follow trainer-assigned routines or build your own from the Exercise Catalog. Log exercises, sets, reps, and weights during your session, review PRs and volume trends, or export plans as PDFs and shareable web links.',
            'items' => ['Guided live set, rep & weight logging', 'PRs, volume trends & exercise history', 'PDF export & public shareable plan links'],
        ],
        [
            'eyebrow' => 'Diet, Food Catalog & Android steps',
            'title' => 'Keep Indian and everyday nutrition practical.',
            'copy' => 'Create personal meal plans with custom meal names, reuse diet templates, search the built-in Food Catalog for calories and macros, mark meals complete, and view daily steps, distance, and active calories on supported Android devices.',
            'items' => ['Indian & general Food Catalog macros', 'Flexible meal logs & diet templates', 'Android steps, distance & active calories'],
        ],
        [
            'eyebrow' => 'Optional gym connection',
            'title' => 'Connect a gym later without losing your history.',
            'copy' => 'When your gym uses Atlas, your membership status, PDF fee receipts, QR and biometric check-in logs, gym rewards, attendance streaks, leaderboards, referrals, and event bookings appear right inside the same app.',
            'items' => ['QR & biometric check-in history + PDF receipts', 'Gym rewards, streaks, leaderboards & referrals', 'Public gym discovery, trials & event booking'],
        ],
        [
            'eyebrow' => 'Direct coaching',
            'title' => 'Keep trainer plans and chat right next to your logs.',
            'copy' => 'When assigned a coach, view your trainer, follow assigned workout and diet updates, and exchange persistent messages with read status plus report and block safety controls.',
            'items' => ['Assigned trainer context', 'Realtime chat & read receipts', 'Notifications & safety controls'],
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
        'description' => 'Free iOS and Android workout tracker, Workout Books, PR analytics, PDF workout sharing, Food Catalog macro tracker, and connected gym member app.',
        'installUrl' => $memberSameAs[0] ?? null,
        'sameAs' => $memberSameAs !== [] ? $memberSameAs : null,
    ], static fn (mixed $value): bool => $value !== null);

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Member App', 'item' => route('public.member-app')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Gym Atlas Member App: Free Workout & Diet Tracker (iOS & Android)"
    page-description="Start individually with personal workouts, diet plans and progress tracking on iOS & Android for ₹0. Connect a gym later for memberships, QR & biometric attendance, PDF receipts, rewards, and trainer chat."
    :schemas="[$mobileAppSchema, $breadcrumbSchema]"
>
    <div class="atlas-app-story atlas-member-story">
        <section class="atlas-app-hero relative overflow-hidden bg-slate-950 py-20 text-white sm:py-24 lg:py-32">
            <div class="absolute inset-0 bg-[radial-gradient(circle_at_12%_20%,rgba(70,95,255,0.38),transparent_30rem),radial-gradient(circle_at_90%_78%,rgba(34,211,238,0.13),transparent_25rem)]" aria-hidden="true"></div>
            <div class="public-container relative grid items-center gap-14 lg:grid-cols-[1.05fr_0.95fr]">
                <div>
                    <div class="atlas-pill-bar">
                        <span class="atlas-platform-pill is-accent">iOS &amp; Android</span>
                        <span class="atlas-platform-pill">₹0 Free Forever</span>
                        <span class="atlas-platform-pill">No Routine Limits</span>
                    </div>
                    <p class="mb-4 text-sm font-semibold uppercase tracking-[0.24em] text-cyan-300">Gym Atlas</p>
                    <h1 class="max-w-3xl text-4xl font-bold leading-[1.02] tracking-[-0.045em] text-white sm:text-5xl lg:text-7xl">Your training and progress, with or without a gym.</h1>
                    <p class="mt-7 max-w-2xl text-lg leading-8 text-slate-300">Start individually with personal workouts, diet plans and progress tracking on iOS and Android for ₹0. Connect a gym later to add membership, QR and biometric attendance, rewards, trainer assignments, and gym features without losing your history.</p>
                    <div class="mt-9 flex flex-col gap-3 sm:flex-row">
                        <a href="#member-features" class="public-button public-button-primary">Explore every feature</a>
                        <a href="{{ route('public.workout-tracker-app') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Workout Tracker overview</a>
                    </div>
                    <x-public.store-badges app="member" tone="dark" />
                    <p class="mt-5 text-sm leading-6 text-slate-400">Available on iOS and Android — 100% free with unlimited workout routines, Workout Books, and Food Catalog macro tracking.</p>
                </div>
                <figure class="atlas-app-hero-device mx-auto w-full max-w-[28rem] public-media-frame bg-white/5 p-3 sm:p-4">
                    <img src="{{ asset('images/product/member/dashboard-720.webp') }}" alt="Gym Atlas dashboard with membership and fitness information." class="public-app-shot rounded-[0.75rem]" width="720" height="1280" fetchpriority="high">
                </figure>
            </div>
        </section>

        <section class="atlas-app-overview public-section bg-white" aria-labelledby="member-overview-heading">
            <div class="public-container">
                <div class="public-section-heading mx-auto text-center">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">Built for daily consistency</p>
                    <h2 id="member-overview-heading">One free logbook for lifting, meals, and gym life.</h2>
                    <p class="mt-5 mx-auto">Use Gym Atlas solo from day one on iOS or Android, then link a gym whenever you want your membership, check-ins, and coach in one place.</p>
                </div>
                <div class="atlas-app-pillars mt-12 grid gap-5 sm:grid-cols-2 lg:grid-cols-4">
                    @foreach ([
                        ['title' => 'Your choice', 'copy' => 'Use Atlas solo on iOS & Android or connect a gym later.'],
                        ['title' => 'Training', 'copy' => 'Unlimited routines, Workout Books, PRs, volume & PDF sharing.'],
                        ['title' => 'Diet', 'copy' => 'Flexible meal plans, templates & Indian/global Food Catalog.'],
                        ['title' => 'Progress & Gym', 'copy' => 'Weight, measurements, photos, steps, rewards & check-ins.'],
                    ] as $item)
                        <article class="atlas-app-pillar public-surface-premium p-6">
                            <h3 class="text-xl font-semibold text-slate-950">{{ $item['title'] }}</h3>
                            <p class="mt-3 text-sm leading-6 text-slate-600">{{ $item['copy'] }}</p>
                        </article>
                    @endforeach
                </div>
            </div>
        </section>

        <section class="atlas-screen-gallery public-section bg-slate-50" aria-labelledby="screens-heading">
            <div class="public-container">
                <div class="public-section-heading">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">Real product screens</p>
                    <h2 id="screens-heading">Fast set logging and clear progress over time.</h2>
                    <p class="mt-5">Screens from the Gym Atlas Member App on iOS and Android.</p>
                </div>
                <div class="atlas-screen-stage mt-12 grid gap-6 md:grid-cols-3">
                    @foreach ([
                        ['image' => 'activity-720.webp', 'title' => 'Daily activity', 'alt' => 'Gym Atlas activity screen showing current fitness activity.'],
                        ['image' => 'workouts-720.webp', 'title' => 'Workout plans', 'alt' => 'Gym Atlas workout screen showing available plans.'],
                        ['image' => 'workout-history-720.webp', 'title' => 'Training history', 'alt' => 'Gym Atlas workout history screen showing completed sessions.'],
                    ] as $screen)
                        <figure class="atlas-screen-card public-surface-premium overflow-hidden p-3">
                            <div class="overflow-hidden rounded-[0.625rem]">
                                <img src="{{ asset('images/product/member/'.$screen['image']) }}" alt="{{ $screen['alt'] }}" class="public-app-shot" width="720" height="1280" loading="lazy" decoding="async">
                            </div>
                            <figcaption class="px-3 pb-2 pt-5 text-center text-sm font-semibold text-slate-800">{{ $screen['title'] }}</figcaption>
                        </figure>
                    @endforeach
                </div>
            </div>
        </section>

        <section id="member-features" class="atlas-capability-ledger public-section bg-white" aria-labelledby="member-features-heading">
            <div class="public-container">
                <div class="public-section-heading">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">Detailed capabilities</p>
                    <h2 id="member-features-heading">Everything the Member App includes for ₹0.</h2>
                    <p class="mt-5">Personal workouts, Workout Books, diet plans, and body progress require no gym. Membership, QR/biometric attendance, rewards, events, and trainer chat unlock automatically when you connect with a gym.</p>
                </div>
                <div class="mt-12 divide-y divide-slate-200 border-y border-slate-200">
                    @foreach ($capabilityGroups as $group)
                        <article class="atlas-capability-row grid gap-6 py-9 lg:grid-cols-[0.9fr_1.1fr] lg:gap-14 lg:py-12">
                            <div>
                                <p class="text-xs font-semibold uppercase tracking-[0.18em] text-brand-600">{{ $group['eyebrow'] }}</p>
                                <h3 class="mt-3 text-2xl font-semibold tracking-[-0.025em] text-slate-950 sm:text-3xl">{{ $group['title'] }}</h3>
                                <p class="mt-4 max-w-[65ch] leading-7 text-slate-600">{{ $group['copy'] }}</p>
                            </div>
                            <ul class="grid content-start gap-3 sm:grid-cols-3 lg:grid-cols-1">
                                @foreach ($group['items'] as $item)
                                    <li class="public-surface-premium flex gap-3 p-4 text-sm font-medium leading-6 text-slate-700">
                                        <span class="mt-2 h-2 w-2 shrink-0 rounded-full bg-cyan-400" aria-hidden="true"></span>
                                        <span>{{ $item }}</span>
                                    </li>
                                @endforeach
                            </ul>
                        </article>
                    @endforeach
                </div>
            </div>
        </section>

        <section class="public-section-compact bg-slate-50" aria-labelledby="member-boundaries-heading">
            <div class="public-container grid gap-6 lg:grid-cols-2">
                <div class="public-surface-premium p-7 sm:p-9">
                    <p class="text-sm font-semibold uppercase tracking-[0.18em] text-brand-600">Standalone or gym-connected</p>
                    <h2 id="member-boundaries-heading" class="mt-3 text-2xl font-semibold tracking-[-0.025em] text-slate-950">Your workout history stays yours forever.</h2>
                    <p class="mt-4 leading-7 text-slate-600">Even if you change gyms or pause a membership, your personal routines, PRs, Indian meal logs, and body progress stay in your account. Android step trends use supported device health services when you grant permission. <a class="font-semibold text-brand-600" href="{{ route('public.tools') }}#onerm-calc">Try free 1RM &amp; Macro Calculators →</a></p>
                </div>
                <div class="rounded-[1.35rem] border border-slate-200 bg-white p-7 sm:p-9">
                    <p class="text-sm font-semibold uppercase tracking-[0.18em] text-brand-600">How gym payments appear</p>
                    <h3 class="mt-3 text-2xl font-semibold tracking-[-0.025em] text-slate-950">Clear payment records &amp; PDF receipts from your gym.</h3>
                    <p class="mt-4 leading-7 text-slate-600">When connected to a gym, you can check active plan dates, amounts paid, pending dues, and downloadable PDF receipts recorded by your gym. Fees are paid directly to your gym rather than through an in-app checkout.</p>
                </div>
            </div>
        </section>

        <section class="public-section-compact bg-white">
            <div class="public-container public-surface-dark px-6 py-12 text-center sm:px-12 sm:py-16">
                <p class="text-sm font-semibold uppercase tracking-[0.2em] text-cyan-300">Free on iOS &amp; Android</p>
                <h2 class="mx-auto mt-4 max-w-3xl text-3xl font-bold tracking-[-0.035em] text-white sm:text-5xl">Train independently now. Connect a gym when you want.</h2>
                <p class="mx-auto mt-5 max-w-2xl leading-7 text-slate-300">Start logging workouts and meals today, or browse public gyms on Atlas by city, facilities, plans, and trial availability.</p>
                <div class="mt-8 flex flex-col justify-center gap-3 sm:flex-row">
                    <a href="{{ route('public.gyms.index') }}" class="public-button public-button-primary">Find gyms</a>
                    <a href="{{ route('public.contact', ['inquiry_type' => 'user']) }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Ask Atlas</a>
                </div>
            </div>
        </section>
    </div>
</x-public.layouts.app>
