@php
    $modules = [
        ['Members & CSV / QR onboarding', 'Import existing Excel or register sheets via CSV, print Self-Enrollment QR posters, assign trainers, and manage branch-level 360 profiles.', ['CSV import', 'QR posters', '360 profiles', 'Trainer link']],
        ['Membership lifecycle control', 'Handle enrollments, renewals, freezes, reactivations, extensions, cancellations, and approved custom fees with clear change logs.', ['Plans', 'Renewals', 'Freezes', 'Custom fees']],
        ['Billing, dues & PDF invoices', 'Record cash, UPI, or card collections, track overdue balances, issue PDF invoices and receipts, and review edits on a reversible ledger.', ['Collections', 'PDF invoices', 'Pending dues', 'Ledger']],
        ['Salaries, commissions & payroll', 'Set staff salary profiles, configure trainer membership commission splits, and produce monthly payroll statements and payout logs.', ['Salaries', 'Commissions', 'Payroll', 'Payouts']],
        ['Manual, QR & biometric attendance', 'Track daily check-ins manually, via Admin app QR scanning, or with eSSL, ZKTeco, and Hikvision biometric hardware + correction review.', ['QR scan', 'eSSL & ZKTeco', 'Hikvision', 'Corrections']],
        ['WhatsApp Business integration', 'Connect your WhatsApp Business app or API number via Meta Embedded Signup with consent tracking, templates, reminders, and campaigns.', ['Meta signup', 'Keep number', 'Reminders', 'Campaigns']],
        ['Rewards, streaks & referrals', 'Improve member retention with engagement points, attendance streaks, gym leaderboards, referral tracking, and redeemable gym perks.', ['Points', 'Streaks', 'Leaderboards', 'Referrals']],
        ['Public events & workshops', 'Publish workshops or challenges with shareable booking links, QR tickets, capacity caps, waitlists, and guest or member bookings.', ['Event links', 'QR tickets', 'Waitlists', 'Rosters']],
        ['Gym Atlas Admin app (iOS & Android)', 'Run daily operations from iPhone or Android: 30-day trends, branch switching, QR scanner, PDF invoice sharing, and payroll views.', ['iOS app', 'Android app', 'Live sync', 'Mobile QR']],
        ['Branches, staff & permissions', 'Manage multiple branches under one account with strict role-based permissions for branch managers, front desk, and trainers.', ['Multi-branch', 'Staff roles', 'Permissions', 'Audit log']],
        ['Trials, leads & public listing', 'Publish approved details on gymatlas.in/gyms and move incoming trial enquiries through follow-up into active membership.', ['Trial inbox', 'Public listing', 'Follow-up', 'Conversion']],
        ['Reports, reminders & closures', 'Export CSV reports across revenue, dues, attendance, memberships, trainers, and leads, plus manage announcements and holiday closures.', ['CSV exports', 'Announcements', 'Closures', 'Reminders']],
    ];
    $journey = [
        ['Migrate in minutes', 'Bulk-import existing members from CSV and print your Self-Enrollment QR poster.'],
        ['Capture leads & walk-ins', 'Public directory trials and QR signups flow straight into your CRM workflow.'],
        ['Run daily ops anywhere', 'Manage check-ins, collections, PDF receipts, WhatsApp, and payroll on Web, iOS, and Android.'],
        ['Retain with evidence', 'Use 30-day trends, dues reports, rewards, and events to keep renewals strong.'],
    ];
    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Gym Management', 'item' => route('public.gym-management')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Gym Management Software & Mobile Admin App (₹0)"
    page-description="Manage gym members, CSV imports, Self-Enrollment QR, billing, PDF invoices, payroll, WhatsApp Business, eSSL/ZKTeco/Hikvision biometrics, rewards, and branches for ₹0 on Web, iOS, and Android."
    :schemas="[$breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide ops-hero-grid">
            <div>
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">₹0 Free CRM</span>
                    <span class="atlas-platform-pill">Web + iOS &amp; Android Admin</span>
                    <span class="atlas-platform-pill">Multi-Branch Ready</span>
                </div>
                <p class="public-eyebrow">Gym management</p>
                <h1 class="ops-title mt-5">Run the member relationship from first enquiry to renewal.</h1>
                <p class="ops-lede mt-6">One free workspace for your front desk, owners, branch managers, and trainers, covering billing, payroll, WhatsApp, biometrics, rewards, and public discovery.</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary">Register your gym free</a>
                    <a href="{{ route('web.gym.login') }}" class="public-button border-white/15 bg-white/10 text-white hover:bg-white/15 hover:text-white">Open Gym Admin</a>
                    <a href="{{ route('public.free-gym-crm') }}" class="public-button border-white/15 bg-white/10 text-white hover:bg-white/15 hover:text-white">Full CRM breakdown</a>
                </div>
                <div class="ops-proofline"><span>₹0 software fee</span><span>Branch-scoped access</span><span>Audit-logged ledger</span></div>
            </div>
            <div class="ops-window" aria-label="Gym Atlas Admin daily workspace overview">
                <div class="ops-window-bar"><div class="ops-window-dots"><i></i><i></i><i></i></div><span class="ops-window-label">Gym Admin · Web, iOS &amp; Android</span><span class="ops-status">12 modules active</span></div>
                <div class="ops-workspace">
                    <div class="ops-rail" aria-hidden="true">@foreach (['ti-dashboard','ti-users','ti-id','ti-fingerprint','ti-cash-banknote','ti-report-analytics'] as $icon)<span><i class="ti {{ $icon }}"></i></span>@endforeach</div>
                    <div class="ops-canvas">
                        <div class="ops-canvas-head"><div><p class="ops-canvas-kicker">Operations overview</p><p class="ops-canvas-title">Today at your gym</p></div><span class="text-xs text-slate-400">Live sync</span></div>
                        <div class="ops-metrics"><div class="ops-metric"><small>Collections</small><strong>PDF Invoices</strong></div><div class="ops-metric"><small>Attendance</small><strong>QR &amp; Biometric</strong></div><div class="ops-metric"><small>Payroll</small><strong>Commissions</strong></div></div>
                        <div class="grid gap-3 pt-4 sm:grid-cols-[1.15fr_.85fr]">
                            <div class="rounded-xl border border-white/10 bg-white/[.035] p-3"><p class="text-[.65rem] font-semibold uppercase tracking-widest text-slate-400">30-day rhythm</p><div class="ops-bars" aria-hidden="true">@foreach ([48,68,52,82,64,91,72,86] as $height)<i style="height: {{ $height }}%"></i>@endforeach</div></div>
                            <div class="rounded-xl border border-white/10 bg-white/[.035] p-3"><p class="text-[.65rem] font-semibold uppercase tracking-widest text-slate-400">Action queue</p><div class="ops-feed"><div class="ops-feed-row"><span class="ops-feed-icon"><i class="ti ti-target"></i></span><span>Trial leads</span><em>CRM</em></div><div class="ops-feed-row"><span class="ops-feed-icon"><i class="ti ti-receipt"></i></span><span>Pending dues</span><em>Ledger</em></div><div class="ops-feed-row"><span class="ops-feed-icon"><i class="ti ti-brand-whatsapp"></i></span><span>Renewals</span><em>WhatsApp</em></div></div></div>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.7fr_1.3fr] lg:items-end"><div><p class="public-kicker">12 connected modules</p><h2 class="mt-4 text-4xl font-semibold tracking-[-.04em] text-slate-950 sm:text-5xl">Not twelve separate tools. One live member record.</h2></div><p class="max-w-2xl text-base leading-8 text-slate-600 lg:justify-self-end">Every module below is built into Gym Atlas at ₹0 across the Web CRM and the iOS &amp; Android Admin app, with clear permissions for owners, branch managers, and reception staff.</p></div>
            <div class="ops-index mt-12">
                @foreach ($modules as $module)
                    <article class="ops-module"><span class="ops-module-number">{{ str_pad($loop->iteration, 2, '0', STR_PAD_LEFT) }}</span><h3>{{ $module[0] }}</h3><p>{{ $module[1] }}</p><div class="ops-tags">@foreach ($module[2] as $item)<span>{{ $item }}</span>@endforeach</div></article>
                @endforeach
            </div>
            <div class="atlas-spoke-grid mt-12">
                <a class="atlas-spoke-card" href="{{ route('public.gym-biometric-attendance') }}"><span class="atlas-spoke-icon"><i class="ti ti-fingerprint" aria-hidden="true"></i></span><h3>Biometrics &amp; QR</h3><p>eSSL, ZKTeco, Hikvision &amp; phone QR scanning.</p><span class="atlas-spoke-cta">Read guide →</span></a>
                <a class="atlas-spoke-card" href="{{ route('public.gym-whatsapp-automation') }}"><span class="atlas-spoke-icon"><i class="ti ti-brand-whatsapp" aria-hidden="true"></i></span><h3>WhatsApp Business</h3><p>Official Meta reminders &amp; renewal alerts.</p><span class="atlas-spoke-cta">Read guide →</span></a>
                <a class="atlas-spoke-card" href="{{ route('public.gym-billing-and-payroll') }}"><span class="atlas-spoke-icon"><i class="ti ti-receipt" aria-hidden="true"></i></span><h3>Billing &amp; Payroll</h3><p>PDF receipts, dues &amp; trainer commission payouts.</p><span class="atlas-spoke-cta">Read guide →</span></a>
                <a class="atlas-spoke-card" href="{{ route('public.gym-admin-app') }}"><span class="atlas-spoke-icon"><i class="ti ti-device-mobile" aria-hidden="true"></i></span><h3>Admin Mobile App</h3><p>Manage everything on iOS &amp; Android.</p><span class="atlas-spoke-cta">Read guide →</span></a>
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50">
        <div class="public-container-wide">
            <div class="grid gap-10 lg:grid-cols-[.7fr_1.3fr]"><div><p class="public-kicker">One operating loop</p><h2 class="mt-4 text-4xl font-semibold tracking-[-.04em] text-slate-950">From Excel import to daily mobile control.</h2><p class="mt-5 leading-8 text-slate-600">Every handoff between reception, coaches, and members shares the same up-to-date record.</p></div><ol class="ops-timeline mt-0">@foreach ($journey as $step)<li class="ops-timeline-step"><span class="ops-timeline-dot">{{ str_pad($loop->iteration, 2, '0', STR_PAD_LEFT) }}</span><div><h3>{{ $step[0] }}</h3><p>{{ $step[1] }}</p></div></li>@endforeach</ol></div>
            <figure class="ops-editorial mt-12"><img src="{{ asset('images/public-site/editorial/gym-operations-team.webp') }}" width="1800" height="900" loading="lazy" alt="Gym operations team coordinating daily member service"><figcaption class="ops-editorial-caption"><span class="ops-editorial-chip"><i class="ti ti-users"></i> Built for real gym floors</span><h3 class="text-3xl font-semibold tracking-[-.035em]">Give every staff member the exact tools they need.</h3><p class="mt-4">Owners, branch managers, front-desk staff, and trainers work together without sharing master passwords or spreadsheets.</p></figcaption></figure>
        </div>
    </section>

    <section class="ops-section bg-white"><div class="public-container"><x-public.cta-section eyebrow="₹0 Gym CRM & Mobile Admin" title="Bring your gym operations into one free workspace." copy="Share your branch setup, member count, or biometric hardware and start onboarding at ₹0." primary-label="Start free gym onboarding" :primary-href="route('public.for-gyms').'#lead-form'" secondary-label="Compare vs paid CRMs" :secondary-href="route('public.compare')" /></div></section>
</x-public.layouts.app>
