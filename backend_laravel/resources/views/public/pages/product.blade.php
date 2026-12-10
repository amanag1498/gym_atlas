@php
    $whatsappNumber = preg_replace('/\D+/', '', (string) config('services.public_whatsapp.number', '+917451008842')) ?: '917451008842';
    $whatsappUrl = 'https://wa.me/'.$whatsappNumber.'?text='.rawurlencode('Hello Atlas, I would like help choosing the right app or access path.');
    $surfaces = [
        [
            'number' => '01',
            'eyebrow' => 'Web CRM · ₹0',
            'title' => 'Gym Atlas Web CRM & Directory',
            'copy' => 'Manage members, CSV imports, Self-Enrollment QR posters, memberships, pending dues, PDF invoices, staff salaries, trainer commissions, WhatsApp Business, biometrics (eSSL, ZKTeco, Hikvision), rewards, events, and your public gym listing.',
            'points' => ['12 CRM modules included for ₹0', '0% cut on fee collections', 'Public gym listing & trial lead inbox'],
            'href' => route('public.free-gym-crm'),
            'cta' => 'Explore Free Gym CRM',
        ],
        [
            'number' => '02',
            'eyebrow' => 'Admin App · iOS & Android · ₹0',
            'title' => 'Gym Atlas Admin Mobile App',
            'copy' => 'Run your gym from your iPhone or Android phone synced live with the Web CRM. Check 30-day collection trends, scan member QRs, share PDF invoices, switch branches, and manage payroll or rewards on the floor.',
            'points' => ['30-day trends & multi-branch switching', 'Built-in QR scanner & biometric logs', 'PDF invoice sharing & payroll views'],
            'href' => route('public.gym-admin-app'),
            'cta' => 'Explore Gym Admin App',
        ],
        [
            'number' => '03',
            'eyebrow' => 'Member App · iOS & Android · ₹0',
            'title' => 'Free Workout & Diet Tracker',
            'copy' => 'Train independently with unlimited workout plans, Workout Books, Exercise Catalog, PR and volume analytics, PDF and link sharing, and Indian & everyday Food Catalog macros — then connect a gym whenever you choose.',
            'points' => ['Unlimited routines with zero paywalls', 'Workout Books, PRs & PDF sharing', 'Optional QR/biometric check-in & rewards'],
            'href' => route('public.workout-tracker-app'),
            'cta' => 'Explore Workout Tracker',
        ],
        [
            'number' => '04',
            'eyebrow' => 'Coach App · iOS & Android · ₹0',
            'title' => 'Gym Atlas Coach Trainer App',
            'copy' => 'Coach gym-assigned members immediately and, once verified, invite and manage personal clients in a separate scope with reusable workout and diet templates, private notes, tasks, and direct chat.',
            'points' => ['Gym & verified personal client scopes', 'Reusable workout & diet templates', 'Follow-up queue, notes & member chat'],
            'href' => route('public.trainer-app'),
            'cta' => 'Explore Coach App',
        ],
    ];

    $workflows = [
        ['title' => 'Discover & Enroll', 'copy' => 'Visitors discover gyms on gymatlas.in/gyms or scan a front-desk Self-Enrollment QR poster.'],
        ['title' => 'Operate Anywhere', 'copy' => 'Gym teams manage dues, PDF invoices, WhatsApp, biometrics, and payroll across Web, iOS, and Android.'],
        ['title' => 'Coach in Context', 'copy' => 'Trainers assign workout and diet plans and follow client logs, notes, and chat inside Atlas Coach.'],
        ['title' => 'Log & Retain', 'copy' => 'Members log sets, PRs, and meals while streaks, leaderboards, referrals, and events keep consistency high.'],
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Product', 'item' => route('public.product')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Atlas Product: Free Gym CRM, Admin App, Coach & Member Apps"
    page-description="Explore all 4 free Gym Atlas surfaces on Web, iOS, and Android: Free Gym CRM, Gym Atlas Admin App, Workout & Diet Tracker App, and Gym Atlas Coach."
    :schemas="[$breadcrumbSchema]"
>
    <div class="atlas-product-story">
        <section class="atlas-product-hero relative overflow-hidden bg-slate-950 py-20 text-white sm:py-24 lg:py-32">
            <div class="absolute inset-0 bg-[radial-gradient(circle_at_18%_10%,rgba(70,95,255,0.34),transparent_30rem),radial-gradient(circle_at_90%_70%,rgba(34,211,238,0.14),transparent_26rem)]" aria-hidden="true"></div>
            <div class="public-container relative grid items-center gap-14 lg:grid-cols-[1.02fr_0.98fr]">
                <div>
                    <div class="atlas-pill-bar">
                        <span class="atlas-platform-pill is-accent">₹0 Free Software</span>
                        <span class="atlas-platform-pill">iOS, Android &amp; Web</span>
                    </div>
                    <p class="mb-4 text-sm font-semibold uppercase tracking-[0.24em] text-cyan-300">One connected ecosystem</p>
                    <h1 class="max-w-4xl text-4xl font-bold leading-[1.02] tracking-[-0.045em] text-white sm:text-5xl lg:text-7xl">From finding a gym to managing every member journey.</h1>
                    <p class="mt-7 max-w-2xl text-lg leading-8 text-slate-300">Gym Atlas connects a full Web Gym CRM, a native iOS and Android Gym Admin app, a standalone Workout and Diet Tracker app, and a Personal Trainer Coach app for ₹0.</p>
                    <div class="mt-9 flex flex-col gap-3 sm:flex-row">
                        <a href="#explore-by-role" class="public-button public-button-primary">Explore every surface</a>
                        <a href="{{ route('public.compare') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Compare vs paid software</a>
                    </div>
                </div>

                <div class="atlas-product-devices grid grid-cols-2 gap-3 sm:gap-5" aria-label="Gym Atlas and Gym Atlas Coach product previews">
                    <figure class="public-media-frame mt-10 rotate-[-2deg] bg-white/5 p-2 sm:p-3">
                        <img src="{{ asset('images/product/member/dashboard-720.webp') }}" alt="Gym Atlas dashboard showing connected training and membership information." class="public-app-shot rounded-[1.1rem]" width="720" height="1280" fetchpriority="high">
                    </figure>
                    <figure class="public-media-frame rotate-[2deg] bg-white/5 p-2 sm:p-3">
                        <img src="{{ asset('images/product/trainer/dashboard-720.webp') }}" alt="Gym Atlas Coach dashboard showing the coach's daily workspace." class="public-app-shot rounded-[1.1rem]" width="720" height="1280">
                    </figure>
                </div>
            </div>
        </section>

        <section class="atlas-network-editorial" aria-labelledby="atlas-network-title">
            <div class="public-container-wide">
                <figure class="atlas-network-figure">
                    <img
                        src="{{ asset('images/public-site/editorial/gym-operations-team.webp') }}"
                        width="1800"
                        height="900"
                        alt="A gym operations team using Atlas to coordinate the member journey."
                        loading="eager"
                        decoding="async"
                    >
                    <figcaption class="atlas-network-caption">
                        <p class="public-eyebrow">Built as one connected system</p>
                        <h2 id="atlas-network-title">Four free surfaces. Every role stays in sync.</h2>
                        <p>Lifters can start solo without a gym. Verified trainers can coach personal or gym clients. Gym owners run billing, payroll, WhatsApp, biometrics, and mobile Admin from Web, iOS, and Android.</p>
                    </figcaption>
                </figure>
            </div>
        </section>

        <section class="atlas-product-flow public-section bg-white" aria-labelledby="workflow-heading">
            <div class="public-container">
                <div class="public-section-heading">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">The connected workflow</p>
                    <h2 id="workflow-heading">One relationship across four stages.</h2>
                    <p class="mt-5">From initial gym discovery or CSV migration through daily coaching, billing, attendance, and member rewards.</p>
                </div>
                <ol class="atlas-flow-rail mt-12 grid gap-4 md:grid-cols-4">
                    @foreach ($workflows as $workflow)
                        <li class="atlas-flow-stop public-surface-premium relative p-6">
                            <span class="mb-5 inline-flex h-9 w-9 items-center justify-center rounded-full bg-brand-50 text-sm font-bold text-brand-700">{{ $loop->iteration }}</span>
                            <h3 class="text-xl font-semibold text-slate-950">{{ $workflow['title'] }}</h3>
                            <p class="mt-3 text-sm leading-6 text-slate-600">{{ $workflow['copy'] }}</p>
                        </li>
                    @endforeach
                </ol>
            </div>
        </section>

        <section id="explore-by-role" class="atlas-role-section public-section bg-slate-50" aria-labelledby="surfaces-heading">
            <div class="public-container">
                <div class="public-section-heading mx-auto text-center">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">Explore every part</p>
                    <h2 id="surfaces-heading">Dedicated tools for gyms, owners, coaches, and members.</h2>
                    <p class="mt-5">Every app and CRM module below costs ₹0 with zero cut on collections.</p>
                </div>

                <div class="atlas-role-mosaic mt-14">
                    @foreach ($surfaces as $surface)
                        <article class="atlas-role-panel public-surface-premium grid gap-7 p-6 sm:p-8 lg:grid-cols-[10rem_1fr_1fr] lg:items-start lg:p-10">
                            <div>
                                <span class="text-4xl font-bold tracking-[-0.04em] text-brand-500">{{ $surface['number'] }}</span>
                                <p class="mt-2 text-xs font-semibold uppercase tracking-[0.18em] text-slate-500">{{ $surface['eyebrow'] }}</p>
                            </div>
                            <div>
                                <h3 class="text-2xl font-semibold leading-tight tracking-[-0.025em] text-slate-950 sm:text-3xl">{{ $surface['title'] }}</h3>
                                <p class="mt-4 leading-7 text-slate-600">{{ $surface['copy'] }}</p>
                                <a href="{{ $surface['href'] }}" class="mt-5 inline-flex items-center gap-2 text-sm font-bold text-brand-600">{{ $surface['cta'] }} <span aria-hidden="true">→</span></a>
                            </div>
                            <ul class="space-y-3" aria-label="{{ $surface['eyebrow'] }} highlights">
                                @foreach ($surface['points'] as $point)
                                    <li class="flex gap-3 text-sm leading-6 text-slate-700">
                                        <span class="mt-2 h-2 w-2 shrink-0 rounded-full bg-cyan-400" aria-hidden="true"></span>
                                        <span>{{ $point }}</span>
                                    </li>
                                @endforeach
                            </ul>
                        </article>
                    @endforeach
                </div>
            </div>
        </section>

        <section class="atlas-coaching-loop public-section bg-white">
            <div class="public-container grid items-center gap-12 lg:grid-cols-2">
                <div class="public-section-heading">
                    <p class="mb-3 text-sm font-semibold uppercase tracking-[0.2em] text-brand-600">Connected coaching loop</p>
                    <h2>Plans, logs, and follow-ups stay in sync.</h2>
                    <p class="mt-5">A trainer assigns a workout or diet plan on Coach, the member logs sets and meals on iOS or Android, and progress, attendance, and messages stay visible to both sides.</p>
                    <div class="mt-8 flex flex-wrap gap-3">
                        <a href="{{ route('public.member-app') }}" class="public-button public-button-primary">Explore Member App</a>
                        <a href="{{ route('public.trainer-app') }}" class="public-button public-button-secondary">Explore Coach App</a>
                    </div>
                </div>
                <div class="atlas-loop-devices grid grid-cols-2 gap-4">
                    <figure class="public-media-frame p-2">
                        <img src="{{ asset('images/product/member/workouts-720.webp') }}" alt="Member workout plans in Gym Atlas." class="public-app-shot rounded-2xl" width="720" height="1280" loading="lazy" decoding="async">
                    </figure>
                    <figure class="public-media-frame mt-8 p-2">
                        <img src="{{ asset('images/product/trainer/workout-builder-720.webp') }}" alt="Workout plan builder in Gym Atlas Coach." class="public-app-shot rounded-2xl" width="720" height="1280" loading="lazy" decoding="async">
                    </figure>
                </div>
            </div>
        </section>

        <section class="public-section-compact bg-white">
            <div class="public-container public-surface-dark relative overflow-hidden px-6 py-12 text-center sm:px-12 sm:py-16">
                <p class="text-sm font-semibold uppercase tracking-[0.2em] text-cyan-300">Start for ₹0</p>
                <h2 class="mx-auto mt-4 max-w-3xl text-3xl font-bold tracking-[-0.035em] text-white sm:text-5xl">Explore Atlas as a member, trainer, or gym owner.</h2>
                <p class="mx-auto mt-5 max-w-2xl leading-7 text-slate-300">Browse public gyms, compare Gym Atlas against paid software, or contact our team on WhatsApp.</p>
                <div class="mt-8 flex flex-col justify-center gap-3 sm:flex-row">
                    <a href="{{ route('public.for-gyms') }}" class="public-button public-button-primary">Onboard a gym free</a>
                    <a href="{{ route('public.tools') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Free Calculators</a>
                    <a href="{{ route('public.gyms.index') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Find gyms</a>
                    <a href="{{ $whatsappUrl }}" target="_blank" rel="noopener noreferrer" class="public-button border border-emerald-300/40 bg-emerald-400/15 text-white hover:bg-emerald-400/25">WhatsApp Atlas</a>
                </div>
            </div>
        </section>
    </div>
</x-public.layouts.app>
