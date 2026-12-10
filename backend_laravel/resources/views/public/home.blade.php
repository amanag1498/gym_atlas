@php
    $surfaces = [
        [
            'id' => 'crm',
            'tab' => 'Web Gym CRM',
            'badge' => 'Web CRM · ₹0',
            'title' => 'Run reception without paying ₹2,000+ a month.',
            'copy' => 'Bring in your existing member sheets in ten minutes, print a desk QR poster for walk-ins, send official Meta WhatsApp reminders, sync eSSL/ZKTeco/Hikvision biometrics, and close monthly staff salaries without Excel headaches.',
            'points' => [
                'Cash, UPI & card ledger with downloadable PDF invoices',
                'eSSL, ZKTeco, Hikvision biometrics + mobile QR attendance',
                'Official Meta WhatsApp Business using your existing number',
                'Staff salaries, trainer commissions & branch permissions',
            ],
            'href' => route('public.free-gym-crm'),
            'cta' => 'Explore Free Gym CRM',
            'type' => 'cinema',
            'image' => asset('images/product/web-crm/dashboard-1440.webp'),
            'image_alt' => 'Gym Atlas Web Gym CRM dashboard showing collections, open dues, active members, and daily action center.',
            'store_app' => null,
        ],
        [
            'id' => 'admin',
            'tab' => 'Gym Admin App',
            'badge' => 'iOS & Android · ₹0',
            'title' => 'Check today’s collections from anywhere, not just reception.',
            'copy' => 'Other software locks you to a desktop browser at the front desk. Gym Atlas Admin lives on your iPhone or Android so you can approve walk-in QRs, check 30-day revenue trends, scan entry codes, and switch branches on the move.',
            'points' => [
                '30-day INR collections and check-in trend charts',
                'Phone camera QR check-in scanner for the floor',
                'Send PDF invoices & receipts on WhatsApp in seconds',
                'Multi-branch switching under one owner login',
            ],
            'href' => route('public.gym-admin-app'),
            'cta' => 'Explore Admin App',
            'type' => 'trio',
            'phones' => [
                ['images/product/admin/branches-720.webp', 'Gym Atlas Admin mobile app branch switcher showing branch member and check-in metrics.'],
                ['images/product/admin/dashboard-720.webp', 'Gym Atlas Admin mobile dashboard showing ₹2,45,000 revenue, attendance, quick actions, and member stats.'],
                ['images/product/admin/payroll-720.webp', 'Gym Atlas Admin mobile payroll view showing fixed salaries and trainer commissions.'],
            ],
            'store_app' => 'admin',
        ],
        [
            'id' => 'member',
            'tab' => 'Workout Tracker',
            'badge' => 'iOS & Android · ₹0',
            'title' => 'A serious lifting logbook and Indian diet tracker with no routine caps.',
            'copy' => 'Save unlimited Push/Pull/Legs or Upper/Lower splits, follow ready-made Workout Books, export plans via PDF or share link, and log everyday Indian foods like roti, dal, paneer, and eggs. Connect your gym later if you want.',
            'points' => [
                'Unlimited custom workout routines — zero 3-routine paywalls',
                'Last-session weights beside every set + auto PR tracking',
                'Indian & general Food Catalog with protein & macro totals',
                'Syncs gym attendance, PDF receipts, streaks & rewards if linked',
            ],
            'href' => route('public.workout-tracker-app'),
            'cta' => 'Explore Workout Tracker',
            'type' => 'trio',
            'phones' => [
                ['images/product/member/activity-720.webp', 'Daily workouts, steps, and training streaks inside the Gym Atlas Member app.'],
                ['images/product/member/dashboard-720.webp', 'Gym Atlas Member dashboard showing today’s workout plan and activity summary.'],
                ['images/product/member/workout-history-720.webp', 'Workout history and Personal Record progression inside Gym Atlas.'],
            ],
            'store_app' => 'member',
        ],
        [
            'id' => 'trainer',
            'tab' => 'Coach App',
            'badge' => 'iOS & Android · ₹0',
            'title' => 'Keep gym clients and private coaching clients neatly separated.',
            'copy' => 'Coaches see today’s gym-assigned roster the moment they open the app—complete with client attendance, PR logs, and body stats—while verified personal clients live in a completely clean second workspace.',
            'points' => [
                'Daily coaching queue with follow-up tasks & private notes',
                'Reusable workout and Indian meal plan templates',
                'Direct in-app client chat with read state & safety controls',
                'Gym-assigned trial leads & announcement updates',
            ],
            'href' => route('public.trainer-app'),
            'cta' => 'Explore Coach App',
            'type' => 'trio',
            'phones' => [
                ['images/product/trainer/clients-720.webp', 'Coach client roster separating gym-assigned and personal clients.'],
                ['images/product/trainer/dashboard-720.webp', 'Gym Atlas Coach dashboard showing daily tasks, follow-ups, and assigned clients.'],
                ['images/product/trainer/workout-builder-720.webp', 'Coach workout builder used to assign structured client plans.'],
            ],
            'store_app' => 'trainer',
        ],
    ];

    $headaches = [
        [
            'tag' => '6:30 AM · Gate Rush',
            'title' => 'Twenty members walking in shouldn’t jam your front desk',
            'copy' => 'Most Indian CRMs charge ₹2,000+/month just to unlock biometric sync. Gym Atlas connects eSSL (eBioServer New, ADMS, ePushServer, LAN), ZKTeco, and Hikvision devices—or lets staff scan member QRs from mobile—for ₹0.',
        ],
        [
            'tag' => 'Quiet Revenue Leaks',
            'title' => 'Friendly WhatsApp reminders save awkward desk conversations',
            'copy' => 'Part-payments and missed renewals hurt more than any software bill. Track overdue balances clearly, trigger official Meta WhatsApp reminders from your existing gym number, and send PDF receipts with 0% Atlas commission.',
        ],
        [
            'tag' => '30th of Every Month',
            'title' => 'Payroll night shouldn’t end in an Excel argument',
            'copy' => 'Set fixed staff salaries and trainer membership or PT commission splits up front. At month-end, every renewal and payout closes into clean statements without manual formula checks.',
        ],
        [
            'tag' => 'Away From Reception',
            'title' => 'Own your gym — don’t get chained to a reception chair',
            'copy' => 'With the native Gym Atlas Admin app on iOS and Android, you can check evening cash & UPI collections, approve walk-in self-enrollments, and switch between branches from anywhere.',
        ],
    ];

    $spokes = [
        ['ti-fingerprint', 'Biometric & QR Attendance', 'eSSL, ZKTeco & Hikvision adapters plus mobile QR scanning at ₹0.', route('public.gym-biometric-attendance'), 'See hardware adapters'],
        ['ti-brand-whatsapp', 'WhatsApp Business Automation', 'Official Meta signup keeping your own number with zero Atlas markup.', route('public.gym-whatsapp-automation'), 'See WhatsApp setup'],
        ['ti-receipt', 'Billing, PDF Invoices & Payroll', '0% cut on collections, reversible finance ledger & commission splits.', route('public.gym-billing-and-payroll'), 'See billing & payroll'],
        ['ti-calculator', 'CRM Savings, 1RM & Macro Tools', 'Free calculators for annual CRM savings, 1-Rep Max & Indian macros.', route('public.tools'), 'Open free calculators'],
    ];

    $journey = [
        ['number' => '01', 'title' => 'Start solo or import your roster', 'copy' => 'Lifters track workouts and Indian food on iOS & Android without a gym. Owners import member sheets via CSV and put a Self-Enrollment QR poster on the desk.'],
        ['number' => '02', 'title' => 'Run daily floor ops in real time', 'copy' => 'Reception and owners log cash or UPI payments with PDF receipts, sync biometric or QR entries, trigger WhatsApp reminders, and close trainer payroll.'],
        ['number' => '03', 'title' => 'Coach in one calm shared view', 'copy' => 'When a lifter links a gym on Atlas, their membership status, check-in streaks, rewards, and assigned trainer sit neatly beside their personal workouts.'],
        ['number' => '04', 'title' => 'Keep more members renewing', 'copy' => 'Your public gym page brings local trial enquiries straight into your CRM inbox while streaks, rewards, leaderboards, and events keep members consistent.'],
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Free Gym CRM, Gym Admin App & Workout Tracker (iOS & Android)"
    page-description="Gym Atlas is the ₹0 gym platform for India and worldwide: a full Web Gym CRM, native iOS & Android Gym Admin app, free Workout & Diet Tracker app, and Personal Trainer Coach app with 0% collection cut."
    :schemas="[$breadcrumbSchema]"
>
    {{-- Chapter 1: Full-Bleed Sunlit Strength Club Hero --}}
    <section class="cine-hero-photo">
        <img class="cine-hero-bg" src="{{ asset('images/public-site/gyms/atlas-forge-strength.webp') }}" width="1600" height="900" alt="Gym Atlas partner strength floor in morning light." fetchpriority="high">
        <div class="cine-hero-scrim" aria-hidden="true"></div>

        <div class="public-container-wide cine-hero-inner">
            <div class="max-w-4xl">
                <span class="cine-pill-tag">Gym Atlas · Built for Indian Gyms &amp; Lifters</span>
                <h1 class="cine-display">Run a sharper gym. <br><span class="cine-gradient-word">Lift without limits.</span></h1>
                <p class="cine-lead">One connected platform for reception desks, mobile owners, coaches, and everyday lifters. Full Web Gym CRM, native iOS &amp; Android Admin app, Coach app, and unlimited Workout &amp; Diet Tracker—permanently ₹0 with 0% collection cuts.</p>

                <div class="cine-actions">
                    <a class="public-button public-button-primary cine-btn-pill" href="{{ route('public.free-gym-crm') }}">Start your gym free <span aria-hidden="true">→</span></a>
                    <a class="cine-btn-glass" href="{{ route('public.workout-tracker-app') }}">Get the Workout Tracker</a>
                    <a class="text-sm font-semibold text-white/90 underline underline-offset-4 hover:text-white px-2" href="{{ route('public.gyms.index') }}">Find a gym near you</a>
                </div>
            </div>
        </div>

        <div class="cine-whisper-bar">
            <div class="public-container-wide cine-whisper-grid">
                <div class="cine-whisper-item"><strong>₹0 Software Cost</strong><span>Web CRM, Admin, Coach &amp; Member apps</span></div>
                <div class="cine-whisper-item"><strong>0% Collection Cut</strong><span>Keep every cash &amp; UPI rupee collected</span></div>
                <div class="cine-whisper-item"><strong>eSSL · ZKTeco · Hikvision</strong><span>Biometric hardware + phone QR check-in</span></div>
                <div class="cine-whisper-item"><strong>Unlimited Workouts</strong><span>Zero routine paywalls + Indian macros</span></div>
            </div>
        </div>
    </section>

    {{-- Chapter 2: Open-Air Apple 4-Surface Switcher --}}
    <section class="public-section bg-white" aria-labelledby="ecosystem-title">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="atlas-section-eyebrow">One floor · Four dedicated tools</span>
                <h2 id="ecosystem-title" class="mt-3 text-4xl font-bold tracking-[-0.03em] text-[#0F172A] sm:text-5xl">Four apps. Zero overlap. Built for the exact job you do.</h2>
                <p class="mt-4 text-lg leading-8 text-[#475569]">Pick a workspace below to see how owners, front-desk teams, coaches, and lifters stay connected at ₹0.</p>
            </div>

            <div class="cine-switcher-bar" role="tablist" aria-label="Choose a Gym Atlas workspace" data-cine-tablist>
                @foreach ($surfaces as $surface)
                    <button
                        type="button"
                        class="cine-switcher-tab"
                        role="tab"
                        id="cine-tab-{{ $surface['id'] }}"
                        aria-controls="cine-panel-{{ $surface['id'] }}"
                        aria-selected="{{ $loop->first ? 'true' : 'false' }}"
                        data-cine-tab="{{ $surface['id'] }}"
                    >{{ $surface['tab'] }}</button>
                @endforeach
            </div>

            @foreach ($surfaces as $surface)
                <article
                    class="cine-switcher-panel"
                    role="tabpanel"
                    id="cine-panel-{{ $surface['id'] }}"
                    aria-labelledby="cine-tab-{{ $surface['id'] }}"
                    data-cine-panel="{{ $surface['id'] }}"
                    @unless ($loop->first) hidden @endunless
                >
                    @if ($surface['type'] === 'trio')
                        <div class="cine-phone-trio">
                            @foreach ($surface['phones'] as $idx => $phone)
                                <div class="cine-phone-trio-item {{ $idx === 1 ? 'is-center' : 'is-side' }}">
                                    <figure class="cine-phone-shell">
                                        <img src="{{ asset($phone[0]) }}" width="720" height="1280" alt="{{ $phone[1] }}" loading="{{ $loop->parent->first ? 'eager' : 'lazy' }}" decoding="async">
                                    </figure>
                                </div>
                            @endforeach
                        </div>
                    @else
                        <figure class="cine-cinema-stage">
                            <img src="{{ $surface['image'] }}" width="1200" height="720" alt="{{ $surface['image_alt'] }}" loading="{{ $loop->first ? 'eager' : 'lazy' }}" decoding="async">
                        </figure>
                    @endif

                    <div class="mx-auto mt-10 max-w-5xl grid gap-8 border-t border-[#E2E8F0] pt-8 lg:grid-cols-[1.1fr_.9fr] lg:items-start">
                        <div>
                            <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#465FFF]">{{ $surface['badge'] }}</span>
                            <h3 class="mt-2 text-2xl font-bold text-[#0F172A] sm:text-3xl">{{ $surface['title'] }}</h3>
                            <p class="mt-3 text-base leading-7 text-[#475569]">{{ $surface['copy'] }}</p>
                            <div class="mt-6 flex flex-wrap items-center gap-3">
                                <a class="public-button public-button-primary cine-btn-pill" href="{{ $surface['href'] }}">{{ $surface['cta'] }} <span aria-hidden="true">→</span></a>
                                @if (! empty($surface['store_app']))
                                    <x-public.store-badges :app="$surface['store_app']" tone="light" :compact="true" />
                                @endif
                            </div>
                        </div>
                        <ul class="atlas-check-list !m-0">
                            @foreach ($surface['points'] as $point)
                                <li><i class="ti ti-circle-check" aria-hidden="true"></i><span>{{ $point }}</span></li>
                            @endforeach
                        </ul>
                    </div>
                </article>
            @endforeach
        </div>
    </section>

    {{-- Chapter 3: Full-Bleed 50/50 Story Split + Hairline Deep-Dive Spokes --}}
    <section class="cine-split-bleed" aria-labelledby="headaches-title">
        <div class="cine-split-media">
            <img src="{{ asset('images/public-site/editorial/gym-operations-team.webp') }}" width="1200" height="800" alt="Gym owner reviewing daily check-ins and collections on the gym floor." loading="lazy" decoding="async">
        </div>
        <div class="cine-split-body">
            <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">Built for real gym hours</span>
            <h2 id="headaches-title" class="mt-3 text-3xl font-bold leading-tight text-white sm:text-5xl">Made for the 6:30 AM rush, not for monthly software bills.</h2>

            <div class="cine-story-list">
                @foreach ($headaches as $item)
                    <div class="cine-story-row">
                        <span class="cine-story-tag">{{ $item['tag'] }}</span>
                        <h3>{{ $item['title'] }}</h3>
                        <p>{{ $item['copy'] }}</p>
                    </div>
                @endforeach
            </div>

            <div class="mt-8 flex flex-wrap gap-3">
                <a class="public-button public-button-primary cine-btn-pill" href="{{ route('public.compare') }}">Compare vs paid CRMs <span aria-hidden="true">→</span></a>
                <a class="cine-btn-glass" href="{{ route('public.tools') }}">Calculate CRM savings</a>
            </div>
        </div>
    </section>

    <section class="bg-[#F8FAFC] border-b border-[#E2E8F0]" aria-label="Core CRM deep-dives">
        <div class="public-container-wide">
            <div class="cine-hairline-grid is-4 border-t-0">
                @foreach ($spokes as $spoke)
                    <a class="cine-hairline-cell" href="{{ $spoke[3] }}">
                        <span class="inline-flex h-10 w-10 items-center justify-center rounded-full bg-[#465FFF]/10 text-[#465FFF]"><i class="ti {{ $spoke[0] }}" aria-hidden="true"></i></span>
                        <h3 class="mt-4 text-lg font-bold text-[#0F172A]">{{ $spoke[1] }}</h3>
                        <p class="mt-2 text-sm leading-6 text-[#475569]">{{ $spoke[2] }}</p>
                        <span class="mt-auto pt-4 text-sm font-semibold text-[#3641F5]">{{ $spoke[4] }} →</span>
                    </a>
                @endforeach
            </div>
        </div>
    </section>

    {{-- Chapter 4: Pure White Apple-Style Member App Launch --}}
    <section class="cine-hero-light border-b border-[#E2E8F0]" aria-labelledby="member-title">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="atlas-section-eyebrow">Member App · iOS &amp; Android · ₹0</span>
                <h2 id="member-title" class="mt-3 text-4xl font-bold tracking-[-0.03em] text-[#0F172A] sm:text-6xl">Walk into the gym knowing the exact weight to beat.</h2>
                <p class="cine-lead cine-lead-light">Save unlimited workout splits without hitting a 3-routine paywall, see last session’s weights beside today’s working sets, export plans as PDFs, and track real Indian meals like roti, dal, paneer, and eggs.</p>
                <div class="cine-actions">
                    <a class="public-button public-button-primary cine-btn-pill" href="{{ route('public.workout-tracker-app') }}">Explore Workout Tracker <span aria-hidden="true">→</span></a>
                    <a class="public-button public-button-secondary cine-btn-pill" href="{{ route('public.tools') }}#macro-calc">1RM &amp; Macro Calculators</a>
                </div>
                <x-public.store-badges app="member" tone="light" />
            </div>

            <div class="cine-phone-trio">
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/member/activity-720.webp') }}" width="720" height="1280" alt="Gym Atlas Member activity view showing streaks and workouts." loading="lazy" decoding="async"></figure>
                </div>
                <div class="cine-phone-trio-item is-center">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/member/workouts-720.webp') }}" width="720" height="1280" alt="Gym Atlas Member workout plans screen." loading="lazy" decoding="async"></figure>
                </div>
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/member/workout-history-720.webp') }}" width="720" height="1280" alt="Gym Atlas Member training history and Personal Records." loading="lazy" decoding="async"></figure>
                </div>
            </div>

            <div class="cine-hairline-grid is-4 mt-14">
                <div class="cine-hairline-cell"><strong class="text-base font-bold text-[#0F172A]">Unlimited splits &amp; Workout Books</strong><span class="mt-1.5 text-sm leading-6 text-[#64748B]">Start fast with curated programs or build custom routines from the Exercise Catalog.</span></div>
                <div class="cine-hairline-cell"><strong class="text-base font-bold text-[#0F172A]">Auto PRs &amp; PDF sharing</strong><span class="mt-1.5 text-sm leading-6 text-[#64748B]">Track Personal Records, volume curves, and share web or PDF plans in one tap.</span></div>
                <div class="cine-hairline-cell"><strong class="text-base font-bold text-[#0F172A]">Real Indian meal macros</strong><span class="mt-1.5 text-sm leading-6 text-[#64748B]">Build flexible meal plans from home-cooked &amp; everyday Indian foods.</span></div>
                <div class="cine-hairline-cell"><strong class="text-base font-bold text-[#0F172A]">Your logbook stays yours</strong><span class="mt-1.5 text-sm leading-6 text-[#64748B]">Link a gym for receipts &amp; QR check-ins—never lose progress if you move cities.</span></div>
            </div>
        </div>
    </section>

    {{-- Chapter 5: Dark Keynote Coach App Showcase + Full-Bleed Floor Photo --}}
    <section class="cine-hero-dark" aria-labelledby="trainer-title">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="text-xs font-bold uppercase tracking-[0.1em] text-[#9cb9ff]">Coach App · iOS &amp; Android · ₹0</span>
                <h2 id="trainer-title" class="mt-3 text-4xl font-bold tracking-[-0.03em] text-white sm:text-6xl">Coach on the floor. Zero WhatsApp chaos.</h2>
                <p class="cine-lead">See every client’s check-ins, workouts, body stats, and notes in one calm workspace. Gym-assigned clients appear on day one, while verified private clients live cleanly in their own second scope.</p>
                <div class="cine-actions">
                    <a class="public-button public-button-primary cine-btn-pill" href="{{ route('public.trainer-app') }}">Explore Coach App <span aria-hidden="true">→</span></a>
                    <a class="cine-btn-glass" href="{{ route('public.for-trainers') }}">Request trainer access</a>
                </div>
                <x-public.store-badges app="trainer" tone="dark" />
            </div>

            <div class="cine-phone-trio">
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/trainer/clients-720.webp') }}" width="720" height="1280" alt="Gym Atlas Coach client roster screen." loading="lazy" decoding="async"></figure>
                </div>
                <div class="cine-phone-trio-item is-center">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/trainer/workout-builder-720.webp') }}" width="720" height="1280" alt="Gym Atlas Coach workout builder assigning structured splits." loading="lazy" decoding="async"></figure>
                </div>
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/trainer/notifications-720.webp') }}" width="720" height="1280" alt="Gym Atlas Coach notifications and trial follow-up alerts." loading="lazy" decoding="async"></figure>
                </div>
            </div>
        </div>
    </section>

    <section class="cine-split-bleed border-t border-white/10" aria-labelledby="operations-title">
        <div class="cine-split-body order-2 lg:order-1">
            <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">Web CRM + Mobile Admin App</span>
            <h2 id="operations-title" class="mt-3 text-3xl font-bold leading-tight text-white sm:text-5xl">Multi-branch gym control without the ₹2,500/month invoice.</h2>
            <p class="mt-4 max-w-xl text-base leading-8 text-slate-300">Switch out of registers or Excel in minutes with CSV bulk import and desk Self-Enrollment QR posters. Track dues, issue PDF receipts, sync eSSL/ZKTeco/Hikvision biometrics, automate WhatsApp reminders, and close trainer payroll across every branch.</p>
            <div class="mt-8 flex flex-wrap gap-3">
                <a class="public-button public-button-primary cine-btn-pill" href="{{ route('public.free-gym-crm') }}">Explore Free Gym CRM <span aria-hidden="true">→</span></a>
                <a class="cine-btn-glass" href="{{ route('public.gym-admin-app') }}">Explore Admin App</a>
            </div>
        </div>
        <div class="cine-split-media order-1 lg:order-2">
            <img src="{{ asset('images/public-site/editorial/trainer-member-coaching.webp') }}" width="1200" height="800" alt="Coach guiding a gym member through a strength set inside a Gym Atlas partner club." loading="lazy" decoding="async">
        </div>
    </section>

    {{-- Chapter 6: Connected Architecture + 4-Step Hairline Journey + Featured Gyms --}}
    <section class="cine-art-band border-t border-white/10" aria-labelledby="journey-title">
        <img class="cine-art-band-img" src="{{ asset('images/public-site/editorial/atlas-ecosystem-network.webp') }}" width="1600" height="900" alt="" aria-hidden="true" loading="lazy" decoding="async">
        <div class="cine-art-band-scrim" aria-hidden="true"></div>

        <div class="public-container-wide relative z-10">
            <div class="max-w-3xl">
                <span class="text-xs font-bold uppercase tracking-[0.1em] text-[#9cb9ff]">How it fits together</span>
                <h2 id="journey-title" class="mt-3 text-3xl font-bold leading-tight text-white sm:text-5xl">Start solo on the app, or bring an entire gym over in one afternoon.</h2>
            </div>

            <div class="cine-hairline-grid is-4 is-dark mt-12">
                @foreach ($journey as $step)
                    <article class="cine-hairline-cell">
                        <span class="text-4xl font-extrabold tracking-tight text-[#9cb9ff]">{{ $step['number'] }}</span>
                        <h3 class="mt-4 text-xl font-bold text-white">{{ $step['title'] }}</h3>
                        <p class="mt-3 text-sm leading-7 text-slate-300">{{ $step['copy'] }}</p>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="public-section bg-white" aria-labelledby="featured-title">
        <div class="public-container-wide">
            <div class="flex flex-col gap-5 lg:flex-row lg:items-end lg:justify-between">
                <div class="public-section-heading">
                    <span class="atlas-section-eyebrow">Gyms on Atlas</span>
                    <h2 id="featured-title" class="mt-2">Walk into a gym with a real public profile.</h2>
                    <p>Compare branches, facilities, trainers, and published plans before sending a trial request online.</p>
                </div>
                <a class="public-button public-button-secondary cine-btn-pill self-start lg:self-auto" href="{{ route('public.gyms.index') }}">Browse all gyms <span aria-hidden="true">→</span></a>
            </div>

            @if ($featuredGyms->isNotEmpty())
                <div class="mt-10 grid gap-8 sm:grid-cols-2 lg:grid-cols-3">
                    @foreach ($featuredGyms->take(6) as $gym)
                        @php($price = $gym->fee_summary['min_price'] ?? null)
                        @php($heroImage = $gym->cover_image_url ?: $gym->cover_image ?: $gym->logo_url ?: $gym->logo)
                        <a class="group flex h-full flex-col text-inherit hover:no-underline" href="{{ route('public.gyms.show', $gym->slug) }}">
                            <div class="relative aspect-[16/10] overflow-hidden rounded-2xl bg-[#F1F5F9]">
                                @if ($heroImage)
                                    <img src="{{ $heroImage }}" width="1200" height="800" alt="{{ $gym->name }} gym profile cover." class="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]" loading="lazy" decoding="async">
                                @endif
                                <span class="absolute left-3 top-3 rounded-full bg-white/95 px-3 py-1 text-xs font-bold text-[#3641F5] shadow-sm">{{ $gym->is_verified ? 'Atlas verified' : 'Public profile' }}</span>
                            </div>
                            <div class="flex flex-1 flex-col pt-4">
                                <div class="flex items-baseline justify-between gap-4">
                                    <h3 class="text-xl font-bold text-[#0F172A]">{{ $gym->name }}</h3>
                                    <span class="text-sm font-bold text-[#0F172A] shrink-0">@if ($gym->show_pricing && $price !== null) ₹{{ number_format((float) $price, 0) }} @else On enquiry @endif</span>
                                </div>
                                <p class="mt-1 text-sm text-[#64748B]">{{ collect([$gym->city, $gym->state])->filter()->implode(', ') ?: 'Location available on profile' }}</p>
                            </div>
                        </a>
                    @endforeach
                </div>
            @else
                <p class="mt-8 border-t border-[#E2E8F0] pt-6 text-sm text-[#64748B]">Featured gym profiles will appear here once published.</p>
            @endif
        </div>
    </section>

    <section class="public-section-compact bg-white border-t border-[#E2E8F0]">
        <div class="public-container-wide">
            <x-public.cta-section
                eyebrow="Start free today"
                title="Bring your gym floor together without adding another monthly software bill."
                copy="Full Web CRM plus iOS & Android Admin, Coach, and Member apps—₹0 software fee and 0% cut on collections."
                primary-label="Onboard your gym free"
                :primary-href="route('public.for-gyms')"
                secondary-label="Browse gyms or contact us"
                :secondary-href="route('public.contact')"
            />
        </div>
    </section>

    <script>
        (function () {
            const tablist = document.querySelector('[data-cine-tablist]');
            if (!tablist) return;

            const tabs = Array.from(tablist.querySelectorAll('[data-cine-tab]'));
            const panels = Array.from(document.querySelectorAll('[data-cine-panel]'));

            function activate(targetId) {
                tabs.forEach((tab) => {
                    const active = tab.dataset.cineTab === targetId;
                    tab.setAttribute('aria-selected', active ? 'true' : 'false');
                    tab.tabIndex = active ? 0 : -1;
                });

                panels.forEach((panel) => {
                    panel.hidden = panel.dataset.cinePanel !== targetId;
                });
            }

            tabs.forEach((tab, index) => {
                tab.tabIndex = tab.getAttribute('aria-selected') === 'true' ? 0 : -1;
                tab.addEventListener('click', () => activate(tab.dataset.cineTab));
                tab.addEventListener('keydown', (event) => {
                    let next = null;
                    if (event.key === 'ArrowRight') next = (index + 1) % tabs.length;
                    if (event.key === 'ArrowLeft') next = (index - 1 + tabs.length) % tabs.length;
                    if (event.key === 'Home') next = 0;
                    if (event.key === 'End') next = tabs.length - 1;
                    if (next === null) return;
                    event.preventDefault();
                    tabs[next].focus();
                    activate(tabs[next].dataset.cineTab);
                });
            });
        })();
    </script>
</x-public.layouts.app>
