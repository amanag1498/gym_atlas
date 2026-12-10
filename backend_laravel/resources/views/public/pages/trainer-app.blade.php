@php
    $whatsappNumber = preg_replace('/\D+/', '', (string) config('services.public_whatsapp.number'));
    $whatsappHref = $whatsappNumber !== ''
        ? 'https://wa.me/'.$whatsappNumber.'?text='.urlencode('Hello Atlas, I would like help choosing the right Trainer App access path.')
        : null;

    $featureGroups = [
        [
            'number' => '01',
            'title' => 'Start with today’s client queue and full context',
            'copy' => 'Open your phone and see today’s focused client queue alongside your assigned and personal rosters. Review attendance, active workout plans, set logs, body measurements, and progress photos before you message or coach.',
            'items' => ['Today’s client queue', 'Gym-assigned & personal client rosters', 'Attendance, measurements & workout logbook'],
        ],
        [
            'number' => '02',
            'title' => 'Build reusable workout programs & exercises',
            'copy' => 'Create structured multi-day workout plans, maintain reusable workout templates, search the Exercise Catalog, add coaching-specific exercises, preview routines, and assign them in seconds.',
            'items' => ['Reusable workout templates', 'Multi-day member plan builder', 'Custom exercise library contributions'],
        ],
        [
            'number' => '03',
            'title' => 'Create meal-based diet plans & templates',
            'copy' => 'Build structured meal-based diet plans using the Food Catalog, maintain reusable diet templates, and assign them to eligible clients. Gym-connected trainers follow their gym’s permission settings.',
            'items' => ['Meal-based diet plan builder', 'Reusable diet templates', 'Food Catalog calories & macros'],
        ],
        [
            'number' => '04',
            'title' => 'Track notes, follow-up tasks & trial leads',
            'copy' => 'Keep private coaching notes on each client, mark follow-up tasks complete, update trial leads assigned by your gym, invite members, manage gym events, and publish trainer announcements.',
            'items' => ['Private notes & follow-up tasks', 'Assigned trial lead updates', 'Member invitations & announcements'],
        ],
        [
            'number' => '05',
            'title' => 'Keep coaching chat inside one app',
            'copy' => 'Message clients directly inside the coaching workspace with persistent history, read status, and report or block safety controls, plus actionable coaching notifications.',
            'items' => ['Persistent member inbox & threads', 'Read receipts & live notifications', 'Profile, certifications & safety controls'],
        ],
    ];

    $trainerStoreUrls = app(\App\Services\Platform\PlatformSettingService::class)->publicStoreUrls()['trainer'] ?? ['android' => null, 'ios' => null];
    $trainerSameAs = array_values(array_filter([$trainerStoreUrls['android'] ?? null, $trainerStoreUrls['ios'] ?? null]));

    $mobileAppSchema = array_filter([
        '@context' => 'https://schema.org',
        '@type' => 'MobileApplication',
        'name' => 'Gym Atlas Coach',
        'operatingSystem' => 'iOS, Android',
        'applicationCategory' => 'HealthApplication',
        'offers' => ['@type' => 'Offer', 'price' => '0', 'priceCurrency' => 'INR'],
        'description' => 'Free iOS and Android personal trainer coaching app for gym-connected trainers and verified independent coaches.',
        'installUrl' => $trainerSameAs[0] ?? null,
        'sameAs' => $trainerSameAs !== [] ? $trainerSameAs : null,
    ], static fn (mixed $value): bool => $value !== null);

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Trainer App', 'item' => route('public.trainer-app')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Gym Atlas Coach: Free Personal Trainer App (iOS & Android)"
    page-description="Free iOS & Android app for personal trainers and gym coaches. Manage clients, workout and diet templates, client progress logs, follow-ups, trial leads, and direct member chat at ₹0."
    :schemas="[$mobileAppSchema, $breadcrumbSchema]"
>
    <div class="atlas-app-story atlas-trainer-story">
        <section class="atlas-app-hero relative overflow-hidden bg-slate-950 py-20 text-white sm:py-24 lg:py-32">
            <div class="absolute inset-0 bg-[radial-gradient(circle_at_16%_18%,rgba(70,95,255,0.34),transparent_30rem),radial-gradient(circle_at_92%_75%,rgba(34,211,238,0.15),transparent_25rem)]" aria-hidden="true"></div>
            <div class="public-container relative grid items-center gap-14 lg:grid-cols-[1.05fr_0.95fr]">
                <div>
                    <div class="atlas-pill-bar">
                        <span class="atlas-platform-pill is-accent">iOS &amp; Android</span>
                        <span class="atlas-platform-pill">₹0 Free for Coaches</span>
                        <span class="atlas-platform-pill">Gym + Independent Scopes</span>
                    </div>
                    <p class="mb-4 text-sm font-semibold uppercase tracking-[0.24em] text-cyan-300">Gym Atlas Coach</p>
                    <h1 class="max-w-3xl text-4xl font-bold leading-[1.02] tracking-[-0.045em] text-white sm:text-5xl lg:text-7xl">Coach with the client context already in view.</h1>
                    <p class="mt-7 max-w-2xl text-lg leading-8 text-slate-300">Atlas gives independent and gym-connected trainers a free iOS and Android workspace for client rosters, workout and diet builders, follow-ups, trial leads, announcements, and chat.</p>
                    <div class="mt-9 flex flex-col gap-3 sm:flex-row">
                        <a href="{{ route('public.contact', ['inquiry_type' => 'trainer']) }}" class="public-button public-button-primary">Request trainer access</a>
                        <a href="#trainer-features" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Explore the workspace</a>
                    </div>
                    <x-public.store-badges app="trainer" tone="dark" />
                    <p class="mt-5 text-sm leading-6 text-slate-400">Every trainer can use gym-assigned features immediately. Platform verification separately unlocks personal member invitations and plans, even while the trainer remains connected to a gym.</p>
                </div>
                <figure class="atlas-app-hero-device mx-auto w-full max-w-[28rem] public-media-frame bg-white/5 p-3 sm:p-4">
                    <img src="{{ asset('images/product/trainer/dashboard-720.webp') }}" alt="Gym Atlas Coach dashboard showing the daily coaching workspace." class="public-app-shot rounded-[0.75rem]" width="720" height="1280" fetchpriority="high">
                </figure>
            </div>
        </section>

        <section class="atlas-coaching-day public-section bg-white" aria-labelledby="trainer-day-heading">
            <div class="public-container grid items-center gap-12 lg:grid-cols-[0.9fr_1.1fr]">
                <div class="public-section-heading">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">A clearer coaching day</p>
                    <h2 id="trainer-day-heading">See who needs attention, then act in context.</h2>
                    <p class="mt-5">Start with today’s client queue, check a member’s workout logs and attendance, update their plan from a reusable template, and log your follow-up note without switching apps.</p>
                    <ol class="mt-8 space-y-4">
                        @foreach (['Review today’s clients and alerts', 'Open the member’s training and progress context', 'Assign or update workout and diet templates', 'Record a private note, task, or chat reply'] as $step)
                            <li class="flex items-center gap-4 text-sm font-medium text-slate-700">
                                <span class="inline-flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-brand-50 font-bold text-brand-700">{{ $loop->iteration }}</span>
                                <span>{{ $step }}</span>
                            </li>
                        @endforeach
                    </ol>
                </div>
                <figure class="atlas-coaching-roster public-media-frame p-3 sm:p-4">
                    <img src="{{ asset('images/product/trainer/clients-720.webp') }}" alt="Gym Atlas Coach client roster showing assigned members." class="public-app-shot rounded-[0.75rem]" width="720" height="1280" loading="lazy" decoding="async">
                </figure>
            </div>
        </section>

        <section class="atlas-screen-gallery public-section bg-slate-50" aria-labelledby="trainer-screens-heading">
            <div class="public-container">
                <div class="public-section-heading mx-auto text-center">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">Real product views</p>
                    <h2 id="trainer-screens-heading">Your roster, plan builder, and daily alerts on iOS &amp; Android.</h2>
                    <p class="mt-5">Built specifically for coaches so you spend less time in spreadsheets and more time coaching on the floor.</p>
                </div>
                <div class="atlas-screen-stage mt-12 grid gap-6 md:grid-cols-3">
                    @foreach ([
                        ['image' => 'clients-720.webp', 'title' => 'Assigned & personal clients', 'alt' => 'Gym Atlas Coach client roster showing assigned members.'],
                        ['image' => 'workout-builder-720.webp', 'title' => 'Workout & template builder', 'alt' => 'Gym Atlas Coach workout builder showing a structured member program.'],
                        ['image' => 'notifications-720.webp', 'title' => 'Alerts and follow-ups', 'alt' => 'Gym Atlas Coach notifications screen showing coaching alerts.'],
                    ] as $screen)
                        <figure class="atlas-screen-card public-surface-premium overflow-hidden p-3">
                            <div class="overflow-hidden rounded-[0.625rem]">
                                <img src="{{ asset('images/product/trainer/'.$screen['image']) }}" alt="{{ $screen['alt'] }}" class="public-app-shot" width="720" height="1280" loading="lazy" decoding="async">
                            </div>
                            <figcaption class="px-3 pb-2 pt-5 text-center text-sm font-semibold text-slate-800">{{ $screen['title'] }}</figcaption>
                        </figure>
                    @endforeach
                </div>
            </div>
        </section>

        <section id="trainer-features" class="atlas-trainer-capabilities public-section bg-white" aria-labelledby="trainer-features-heading">
            <div class="public-container">
                <div class="public-section-heading">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">Detailed capabilities</p>
                    <h2 id="trainer-features-heading">Everything included in Gym Atlas Coach for ₹0.</h2>
                    <p class="mt-5">Available on iOS and Android without client-tier paywalls. Account verification keeps personal coaching clearly separated from gym-assigned rosters.</p>
                </div>
                <div class="mt-12 space-y-5">
                    @foreach ($featureGroups as $feature)
                        <article class="atlas-trainer-capability public-surface-premium grid gap-6 p-6 sm:p-8 lg:grid-cols-[8rem_1fr_1fr] lg:p-10">
                            <span class="text-4xl font-bold tracking-[-0.04em] text-brand-500">{{ $feature['number'] }}</span>
                            <div>
                                <h3 class="text-2xl font-semibold tracking-[-0.025em] text-slate-950">{{ $feature['title'] }}</h3>
                                <p class="mt-4 max-w-[65ch] leading-7 text-slate-600">{{ $feature['copy'] }}</p>
                            </div>
                            <ul class="space-y-3">
                                @foreach ($feature['items'] as $item)
                                    <li class="flex gap-3 text-sm leading-6 text-slate-700">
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

        <section class="public-section-compact bg-slate-50" aria-labelledby="trainer-boundary-heading">
            <div class="public-container public-surface-premium grid gap-8 p-7 sm:p-10 lg:grid-cols-[0.9fr_1.1fr] lg:items-center">
                <div>
                    <p class="text-sm font-semibold uppercase tracking-[0.18em] text-brand-600">Separate gym &amp; private client lists</p>
                    <h2 id="trainer-boundary-heading" class="mt-3 text-3xl font-semibold tracking-[-0.03em] text-slate-950">Two valid ways to coach inside one app.</h2>
                </div>
                <div class="space-y-4 leading-7 text-slate-600">
                    <p>Trainers can join through a gym and work with assigned members right away. After platform verification, the same account can also invite and coach private clients (for example, 25 gym clients plus 10 verified private clients) without ever mixing gym, branch, or client data.</p>
                    <p>Gym Atlas Coach is a private coaching workspace for your clients rather than a public trainer hiring marketplace, paid video-call platform, or AI plan generator.</p>
                </div>
            </div>
        </section>

        <section class="public-section-compact bg-white">
            <div class="public-container public-surface-dark px-6 py-12 text-center sm:px-12 sm:py-16">
                <p class="text-sm font-semibold uppercase tracking-[0.2em] text-cyan-300">Free on iOS &amp; Android</p>
                <h2 class="mx-auto mt-4 max-w-3xl text-3xl font-bold tracking-[-0.035em] text-white sm:text-5xl">Bring your coaching workflow onto Atlas for ₹0.</h2>
                <p class="mx-auto mt-5 max-w-2xl leading-7 text-slate-300">Tell us whether you coach independently or inside a gym, and we will guide your account setup and verification.</p>
                <div class="mt-8 flex flex-col justify-center gap-3 sm:flex-row">
                    <a href="{{ route('public.contact', ['inquiry_type' => 'trainer']) }}" class="public-button public-button-primary">Request trainer access</a>
                    @if ($whatsappHref)
                        <a href="{{ $whatsappHref }}" target="_blank" rel="noopener noreferrer" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Enquire on WhatsApp</a>
                    @endif
                    <a href="{{ route('public.compare') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Compare vs paid apps</a>
                </div>
            </div>
        </section>
    </div>
</x-public.layouts.app>
