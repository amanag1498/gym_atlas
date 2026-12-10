@php
    $roles = [
        ['Gym Owner', 'Check 30-day revenue graphs, pending fees, and trainer payouts while you are away from the gym—across every branch from one login.'],
        ['Branch Manager', 'Approve walk-in Self-Enrollment QRs at reception, fix missed check-ins, assign trial leads to floor coaches, and post holiday hours.'],
        ['Front-Desk Staff', 'Scan member QR codes at entry, record cash or UPI renewals, send PDF receipts on the spot, and spot expiring plans today.'],
    ];

    $capabilities = [
        ['ti-chart-bar', 'Live 30-day revenue & check-in trends', 'Open your phone and see how today’s collections, pending dues, and morning footfall compare to last month—no laptop needed.'],
        ['ti-building-community', 'Switch branches in one tap', 'Run one neighbourhood gym or five city branches under a single owner login while keeping staff and billing scoped cleanly.'],
        ['ti-users', 'Walk-in QR onboarding & full profiles', 'Approve self-enrollment QR signups submitted at the front desk, follow up on trial leads, and check every member’s plan history.'],
        ['ti-id', 'Renewals, freezes & custom fee changes', 'Handle plan switches, vacation freezes, extensions, and custom fee approvals from the floor instead of writing sticky notes for later.'],
        ['ti-file-invoice', 'Instant cash/UPI receipts & PDF invoices', 'Collect fees beside the floor, avoid double entry, and share clean downloadable PDF receipts with members on WhatsApp immediately.'],
        ['ti-cash-banknote', 'Staff salaries & trainer commissions', 'Review fixed salaries alongside trainer membership commission splits and closed monthly payroll statements from anywhere.'],
        ['ti-qrcode', 'Mobile QR scanner & biometric logs', 'Scan member entry codes with your phone camera or review eSSL, ZKTeco, and Hikvision attendance punches in real time.'],
        ['ti-trophy', 'Rewards, streaks, perks & events', 'Run member engagement streaks, gym leaderboards, perk redemptions, and public workshop waitlists right from mobile.'],
        ['ti-shield-check', 'Strict role permissions & audit history', 'Front-desk staff see check-ins and renewals without seeing owner payroll numbers, with every ledger change logged cleanly.'],
    ];

    $faqs = [
        [
            'question' => 'Is the Gym Atlas Admin app available on both iOS and Android?',
            'answer' => 'Yes. Gym Atlas Admin runs natively on both iPhone and Android and reads from the exact same live database as your Web CRM.',
        ],
        [
            'question' => 'Does the mobile Admin app cost extra on top of the Web CRM?',
            'answer' => 'No. Both the Web CRM and the Gym Atlas Admin app on iOS and Android are ₹0 with no per-staff or per-branch charges.',
        ],
        [
            'question' => 'Can my front-desk staff use the Admin app without seeing owner payroll or revenue?',
            'answer' => 'Yes. Staff only see the tools matching their assigned role and branch permissions, so reception can handle QR check-ins and renewals while salaries and totals stay private.',
        ],
        [
            'question' => 'Can I scan member attendance QRs and share PDF receipts from my phone?',
            'answer' => 'Yes. Built-in QR camera scanning and instant PDF invoice/receipt sharing are both native inside the Admin app.',
        ],
        [
            'question' => 'Do all changes in the mobile app sync with the Web CRM?',
            'answer' => 'Yes. Everything recorded on your phone—fees, renewals, check-ins, trial leads, and attendance fixes—shows up immediately on your reception browser and vice versa.',
        ],
    ];

    $adminStoreUrls = app(\App\Services\Platform\PlatformSettingService::class)->publicStoreUrls()['admin'] ?? ['android' => null, 'ios' => null];
    $adminSameAs = array_values(array_filter([$adminStoreUrls['android'] ?? null, $adminStoreUrls['ios'] ?? null]));

    $mobileAppSchema = array_filter([
        '@context' => 'https://schema.org',
        '@type' => 'MobileApplication',
        'name' => 'Gym Atlas Admin',
        'operatingSystem' => 'iOS, Android',
        'applicationCategory' => 'BusinessApplication',
        'offers' => ['@type' => 'Offer', 'price' => '0', 'priceCurrency' => 'INR'],
        'description' => 'Free iOS and Android mobile command center for gym owners, branch managers, and staff to manage members, billing, PDF invoices, QR attendance, payroll, rewards, and branches.',
        'installUrl' => $adminSameAs[0] ?? null,
        'sameAs' => $adminSameAs !== [] ? $adminSameAs : null,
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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Gym Admin App', 'item' => route('public.gym-admin-app')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Gym Atlas Admin App: Free iOS & Android App for Gym Owners"
    page-description="Run your gym from your iPhone or Android phone for ₹0. Gym Atlas Admin connects live to your Web CRM for 30-day revenue trends, QR attendance, PDF invoices, payroll, rewards, and multi-branch control."
    :schemas="[$mobileAppSchema, $faqSchema, $breadcrumbSchema]"
>
    {{-- Apple Keynote Dark Stage Hero --}}
    <section class="cine-hero-dark">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="cine-pill-tag">Gym Atlas Admin · iOS &amp; Android · ₹0</span>
                <h1 class="cine-display">Step off the reception desk <span class="cine-gradient-word">without losing sight of your floor.</span></h1>
                <p class="cine-lead">Most gym software traps owners on a desktop PC at the front counter. Gym Atlas Admin puts live INR collections, QR check-ins, pending renewals, PDF receipts, and multi-branch switching right in your pocket.</p>
                <div class="cine-actions">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary cine-btn-pill">Get your gym on Atlas <span aria-hidden="true">→</span></a>
                    <a href="{{ route('public.free-gym-crm') }}" class="cine-btn-glass">See full Web CRM</a>
                </div>
                <x-public.store-badges app="admin" tone="dark" />
            </div>

            <div class="cine-phone-trio">
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/admin/branches-720.webp') }}" width="720" height="1561" alt="Gym Atlas Admin branches screen comparing Downtown and North branches." fetchpriority="high"></figure>
                </div>
                <div class="cine-phone-trio-item is-center">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/admin/dashboard-720.webp') }}" width="720" height="1561" alt="Gym Atlas Admin mobile dashboard showing revenue, overdue dues, attendance, quick actions, and active members." fetchpriority="high"></figure>
                </div>
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/admin/payroll-720.webp') }}" width="720" height="1561" alt="Gym Atlas Admin monthly payroll screen showing salaries and trainer commissions." fetchpriority="high"></figure>
                </div>
            </div>

            <div class="cine-hairline-grid is-4 is-dark mt-12">
                <div class="cine-hairline-cell"><strong class="text-lg font-bold text-white">30-Day Trends</strong><span class="mt-1 text-sm text-slate-300">Live collections &amp; attendance vs last month</span></div>
                <div class="cine-hairline-cell"><strong class="text-lg font-bold text-white">Camera QR Scanner</strong><span class="mt-1 text-sm text-slate-300">Scan entries + view eSSL/ZKTeco/Hikvision logs</span></div>
                <div class="cine-hairline-cell"><strong class="text-lg font-bold text-white">Instant PDF Receipts</strong><span class="mt-1 text-sm text-slate-300">Record cash or UPI and share directly</span></div>
                <div class="cine-hairline-cell"><strong class="text-lg font-bold text-white">Multi-Branch Switch</strong><span class="mt-1 text-sm text-slate-300">Role-scoped permissions for every branch</span></div>
            </div>
        </div>
    </section>

    <section class="public-section bg-[#F8FAFC] border-b border-[#E2E8F0]" aria-labelledby="admin-screens-heading">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="atlas-section-eyebrow">Inside the Gym Atlas Admin App</span>
                <h2 id="admin-screens-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">Real mobile screens built for gym floor speed.</h2>
                <p class="mt-3 text-base text-[#475569]">Check revenue and active members, switch branches, collect pending fees, settle trainer commissions, and jump to every workspace in one tap.</p>
            </div>
            <div class="mt-10 grid grid-cols-2 gap-6 sm:grid-cols-3 lg:grid-cols-5">
                @foreach ([
                    ['dashboard-720.webp', 'Owner Dashboard', 'Revenue, overdue dues & quick actions'],
                    ['branches-720.webp', 'Multi-Branch Switch', 'Compare locations & active footfall'],
                    ['payments-720.webp', 'Collect Payments', 'Record cash/UPI fees & view pending dues'],
                    ['payroll-720.webp', 'Salary & Commission', 'Monthly trainer payouts & fixed pay'],
                    ['workspaces-720.webp', 'All Workspaces', 'Staff, members, QR enrollment & billing'],
                ] as $screen)
                    <figure class="text-center">
                        <div class="cine-phone-shell mx-auto max-w-[13.5rem]">
                            <img src="{{ asset('images/product/admin/'.$screen[0]) }}" width="720" height="1561" alt="Gym Atlas Admin {{ $screen[1] }} mobile screenshot." loading="lazy" decoding="async">
                        </div>
                        <figcaption class="mt-4">
                            <strong class="block text-sm font-bold text-[#0F172A]">{{ $screen[1] }}</strong>
                            <span class="mt-1 block text-xs text-[#64748B]">{{ $screen[2] }}</span>
                        </figcaption>
                    </figure>
                @endforeach
            </div>
        </div>
    </section>

    <section class="public-section bg-white border-b border-[#E2E8F0]" aria-labelledby="admin-roles-heading">
        <div class="public-container-wide">
            <div class="max-w-3xl">
                <p class="atlas-section-eyebrow">Built for the whole team</p>
                <h2 id="admin-roles-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">Every person on your gym team opens what they actually need.</h2>
            </div>
            <div class="cine-hairline-grid is-3 mt-10">
                @foreach ($roles as $role)
                    <article class="cine-hairline-cell">
                        <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#465FFF]">0{{ $loop->iteration }} · Team Role</span>
                        <h3 class="mt-3 text-2xl font-bold text-[#0F172A]">{{ $role[0] }}</h3>
                        <p class="mt-3 text-sm leading-7 text-[#475569]">{{ $role[1] }}</p>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50" aria-labelledby="admin-capabilities-heading">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
                <div class="public-section-heading">
                    <p class="atlas-section-eyebrow">Nine workflows on mobile</p>
                    <h2 id="admin-capabilities-heading" class="mt-2">Control your floor from iPhone or Android.</h2>
                </div>
                <p class="max-w-2xl leading-8 text-[#475569] lg:justify-self-end">Nothing is held back as a "Pro Owner App" add-on. Every permission, ledger action, and attendance check works cleanly on the move.</p>
            </div>
            <div class="ops-index mt-10">
                @foreach ($capabilities as $item)
                    <article class="ops-module">
                        <span class="ops-module-number">{{ str_pad((string) $loop->iteration, 2, '0', STR_PAD_LEFT) }}</span>
                        <h3>{{ $item[1] }}</h3>
                        <p>{{ $item[2] }}</p>
                        <div class="ops-tags"><span><i class="ti {{ $item[0] }} mr-1" aria-hidden="true"></i> iOS &amp; Android</span></div>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-white border-t border-[#E2E8F0]" aria-labelledby="admin-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="atlas-section-eyebrow">Admin App FAQ</p>
                <h2 id="admin-faq-heading" class="mt-2">Questions owners ask before installing.</h2>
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
                eyebrow="Included free with every gym"
                title="Web CRM plus iOS & Android Admin, Coach, and Member apps."
                copy="Start onboarding your gym at ₹0 with zero cut on your collections."
                primary-label="Onboard your gym free"
                :primary-href="route('public.for-gyms').'#lead-form'"
                secondary-label="Explore Billing & Payroll"
                :secondary-href="route('public.gym-billing-and-payroll')"
            />
        </div>
    </section>
</x-public.layouts.app>
