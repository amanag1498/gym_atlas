@php
    $steps = [
        [
            'number' => '01',
            'role' => 'Start',
            'title' => 'Start solo or import your gym in minutes',
            'copy' => 'Members start logging workouts, Workout Books, and Food Catalog meals on iOS and Android without joining a gym. Trainers verify their account for personal coaching. Gym owners bulk-import members via CSV and print a Self-Enrollment QR poster.',
            'image' => null,
            'alt' => null,
            'highlights' => ['Free iOS & Android standalone tracker', 'CSV spreadsheet import for gyms', 'Printable Self-Enrollment QR posters'],
        ],
        [
            'number' => '02',
            'role' => 'Capture',
            'title' => 'Turn public discovery and walk-ins into members',
            'copy' => 'Visitors browse approved gyms by city, facilities, branches, trainers, and pricing on gymatlas.in/gyms, then submit a structured trial request or scan your reception QR poster directly into your CRM inbox.',
            'image' => null,
            'alt' => null,
            'highlights' => ['Public gym directory & trial inbox', 'Public event & workshop booking links', 'WhatsApp Business reminders via Meta'],
        ],
        [
            'number' => '03',
            'role' => 'Operate',
            'title' => 'Run billing, attendance, payroll & rewards on Web + Mobile',
            'copy' => 'Track membership renewals, freezes, pending dues, and PDF invoices on a reversible ledger. Run check-ins via manual entry, QR scan, or eSSL/ZKTeco/Hikvision biometrics, and manage trainer commissions and monthly payroll from Web or the iOS & Android Admin app.',
            'image' => null,
            'alt' => null,
            'highlights' => ['PDF invoices & reversible finance ledger', 'eSSL, ZKTeco, Hikvision & QR attendance', 'Staff salaries, commissions & rewards'],
        ],
        [
            'number' => '04',
            'role' => 'Coach',
            'title' => 'Coach with member logs and context in view',
            'copy' => 'Trainers review assigned and verified personal rosters separately in Gym Atlas Coach on iOS and Android, build reusable workout and diet templates, track private follow-up notes, and chat directly with clients.',
            'image' => '/images/product/trainer/clients-720.webp',
            'alt' => 'Gym Atlas Coach assigned clients screen.',
            'highlights' => [],
        ],
        [
            'number' => '05',
            'role' => 'Progress',
            'title' => 'Log training, hit PRs, and earn gym rewards',
            'copy' => 'Members record sets, reps, weights, and meals, view PRs and volume trends, export or share routines by PDF and web link, and unlock gym attendance streaks, leaderboard ranks, and perks when connected to a gym.',
            'image' => '/images/product/member/workouts-720.webp',
            'alt' => 'Gym Atlas workout selection and tracking screen.',
            'highlights' => [],
        ],
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'How Atlas Works', 'item' => route('public.how-it-works')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="How Atlas Works: Discovery, Free Gym CRM, Coaching & Progress"
    page-description="See how Gym Atlas connects CSV/QR gym onboarding, billing, payroll, biometric attendance, verified coaching, and free iOS & Android workout tracking at ₹0."
    :schemas="[$breadcrumbSchema]"
>
    <div class="atlas-journey-story">
        <section class="atlas-journey-hero relative overflow-hidden bg-slate-950 pb-20 pt-36 text-white sm:pb-24 sm:pt-40">
            <div class="absolute inset-0 opacity-35" style="background-image: url('{{ asset('images/product/member/feature-network-1024.webp') }}'); background-position: center; background-size: cover;" aria-hidden="true"></div>
            <div class="absolute inset-0 bg-slate-950/70" aria-hidden="true"></div>
            <div class="public-container relative text-center">
                <p class="public-eyebrow">How Atlas works</p>
                <h1 class="mx-auto mt-6 max-w-5xl text-4xl font-semibold leading-[1.02] tracking-[-0.045em] text-white sm:text-6xl lg:text-7xl">One journey, shared by every side of the gym relationship.</h1>
                <p class="mx-auto mt-6 max-w-3xl text-base leading-8 text-slate-300 sm:text-lg">Lifters can start solo and trainers can coach independently after verification. When a gym connects on Atlas, discovery, billing, attendance, coaching, and rewards all run on one shared record for ₹0.</p>
            </div>
        </section>

        <section class="atlas-journey-section public-section bg-white">
            <div class="public-container">
                <div class="atlas-journey-line space-y-8">
                    @foreach ($steps as $step)
                        <article class="atlas-journey-step public-surface-premium grid overflow-hidden lg:grid-cols-2 lg:items-center">
                            <div class="p-7 sm:p-10 {{ $loop->even ? 'lg:order-2' : '' }}">
                                <div class="flex items-center gap-3">
                                    <span class="atlas-journey-number text-xs font-bold tracking-[0.2em] text-brand-500">{{ $step['number'] }}</span>
                                    <span class="rounded-full bg-brand-50 px-3 py-1 text-xs font-semibold text-brand-700">{{ $step['role'] }}</span>
                                </div>
                                <h2 class="mt-5 text-3xl font-semibold tracking-tight text-slate-950">{{ $step['title'] }}</h2>
                                <p class="mt-4 text-base leading-8 text-slate-600">{{ $step['copy'] }}</p>
                            </div>
                            <div class="min-h-72 bg-[linear-gradient(145deg,#eef3ff,#ffffff)] p-6 {{ $loop->even ? 'lg:order-1' : '' }}">
                                @if ($step['image'])
                                    <img src="{{ asset(ltrim($step['image'], '/')) }}" alt="{{ $step['alt'] }}" width="720" height="1280" loading="lazy" decoding="async" class="mx-auto max-h-[30rem] w-auto rounded-[1.5rem] border border-slate-200 shadow-2xl shadow-slate-950/10">
                                @else
                                    <div class="atlas-journey-connection flex h-full min-h-64 items-center justify-center rounded-[1.5rem] border border-brand-100 bg-white/85 p-7">
                                        <div class="w-full max-w-sm">
                                            <span class="inline-flex h-12 w-12 items-center justify-center rounded-2xl bg-brand-500 text-lg font-semibold text-white">{{ $step['number'] }}</span>
                                            <ul class="mt-5 space-y-2.5 text-sm font-semibold text-slate-800">
                                                @foreach ($step['highlights'] as $highlight)
                                                    <li class="flex items-center gap-2.5 rounded-xl bg-slate-50 px-3.5 py-2.5 border border-slate-200/80">
                                                        <i class="ti ti-check text-brand-600" aria-hidden="true"></i>
                                                        <span>{{ $highlight }}</span>
                                                    </li>
                                                @endforeach
                                            </ul>
                                        </div>
                                    </div>
                                @endif
                            </div>
                        </article>
                    @endforeach
                </div>
            </div>
        </section>

        <section class="public-section bg-slate-50">
            <div class="public-container">
                <x-public.cta-section
                    eyebrow="Free on Web, iOS & Android"
                    title="Explore the part of Atlas built for you."
                    copy="Check out the Free Gym CRM, iOS & Android Admin app, Coach app, or standalone Workout Tracker."
                    primary-label="Explore Free Gym CRM"
                    :primary-href="route('public.free-gym-crm')"
                    secondary-label="Explore Workout Tracker"
                    :secondary-href="route('public.workout-tracker-app')"
                />
            </div>
        </section>
    </div>
</x-public.layouts.app>
