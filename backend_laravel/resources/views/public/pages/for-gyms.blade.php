@php
    $gymLoginHref = Route::has('web.gym.login') ? route('web.gym.login') : null;
    $formRedirect = route('public.for-gyms').'#lead-form';

    $modules = [
        ['icon' => 'ti-users', 'title' => 'Members, CSV import & Self-Enrollment QR', 'copy' => 'Bulk-import existing Excel or register rosters via CSV, print Self-Enrollment QR posters for walk-ins, manage 360-degree member profiles, and assign trainers and branches.'],
        ['icon' => 'ti-id', 'title' => 'Plans, renewals, freezes & custom fees', 'copy' => 'Create membership plans and handle enrollments, renewals, freezes, reactivations, extensions, cancellations, and approved custom fees with complete history.'],
        ['icon' => 'ti-receipt', 'title' => 'Billing, pending dues & PDF invoices', 'copy' => 'Record collections across cash, UPI, or cards, track pending dues, issue downloadable PDF invoices and receipts, and audit edits on a reversible finance ledger.'],
        ['icon' => 'ti-currency-rupee', 'title' => 'Staff salaries, commissions & payroll', 'copy' => 'Configure staff salary profiles, trainer membership commission splits, and monthly payroll statements with payout tracking right inside the CRM.'],
        ['icon' => 'ti-fingerprint', 'title' => 'Manual, QR & biometric attendance', 'copy' => 'Check members in manually at reception, scan member QR codes on mobile, or sync eSSL (eBioServer New, ADMS, ePushServer, LAN), ZKTeco (PUSH/ADMS), and Hikvision (ISAPI) devices.'],
        ['icon' => 'ti-brand-whatsapp', 'title' => 'Official WhatsApp Business signup', 'copy' => 'Connect your existing WhatsApp Business app or API number via Meta Embedded Signup with revocable tokens. Manage member consent, templates, reminders, and campaigns.'],
        ['icon' => 'ti-trophy', 'title' => 'Member rewards, streaks & referrals', 'copy' => 'Keep members active with points, attendance and workout streaks, gym leaderboards, referral tracking, and redeemable gym perks.'],
        ['icon' => 'ti-calendar-event', 'title' => 'Public events & workshop booking', 'copy' => 'Publish challenges or workshops with shareable links, QR tickets, capacity caps, waitlists, and guest or member self-service booking management.'],
        ['icon' => 'ti-device-mobile', 'title' => 'Free iOS & Android Admin mobile app', 'copy' => 'Run your gym from your phone with 30-day collection and attendance trends, QR check-in scanning, PDF invoice sharing, payroll views, and branch switching.'],
        ['icon' => 'ti-target', 'title' => 'Trial leads & public gym discovery', 'copy' => 'Manage your public gym profile on gymatlas.in/gyms with branches, timings, trainers, facilities, and pricing visibility, and convert incoming trial requests.'],
        ['icon' => 'ti-report-analytics', 'title' => 'Reports, reminders & holiday closures', 'copy' => 'Review and export CSV reports for revenue, dues, memberships, attendance, trainers, custom fees, and leads, plus scheduled reminders and holiday closures.'],
        ['icon' => 'ti-shield-check', 'title' => 'Multi-branch roles & audit logs', 'copy' => 'Organize multiple locations, assign granular permissions to branch managers, staff, and trainers, and inspect traceable audit logs for sensitive changes.'],
    ];

    $workflow = [
        ['step' => '01', 'title' => 'Import & publish', 'copy' => 'Upload your member CSV, print your Self-Enrollment QR poster, and configure branches, plans, and your public directory profile.'],
        ['step' => '02', 'title' => 'Connect tools', 'copy' => 'Link WhatsApp Business through Meta Embedded Signup, connect eSSL/ZKTeco/Hikvision biometrics, and log in on the iOS & Android Admin app.'],
        ['step' => '03', 'title' => 'Capture & convert', 'copy' => 'Receive structured trial enquiries from public discovery, assign follow-up, and convert prospects directly into active memberships.'],
        ['step' => '04', 'title' => 'Operate & retain', 'copy' => 'Track attendance, dues, PDF invoices, trainer commissions, payroll, rewards, and events around one connected member record for ₹0.'],
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'For Gyms', 'item' => route('public.for-gyms')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="For Gyms: Free Gym CRM & Admin App (iOS & Android)"
    page-description="Run your gym for ₹0 software cost with Gym Atlas: Web CRM, iOS & Android Admin app, WhatsApp Business, eSSL/ZKTeco/Hikvision biometrics, PDF invoices, payroll, rewards, events, and public trial leads."
    :schemas="[$breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide ops-hero-grid">
            <div>
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">₹0 Software Fee</span>
                    <span class="atlas-platform-pill">0% Collection Cut</span>
                    <span class="atlas-platform-pill">Web + iOS &amp; Android Admin App</span>
                </div>
                <p class="public-eyebrow">For gym owners &amp; studio operators</p>
                <h1 class="ops-title mt-5">Run the gym from the same ecosystem that brings members in.</h1>
                <p class="ops-lede mt-6">Atlas gives commercial gyms, CrossFit boxes, PT studios, yoga studios, and multi-branch chains a complete Web CRM plus a native iOS and Android Admin app for ₹0.</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="#lead-form" class="public-button public-button-primary">Register your gym free</a>
                    @if ($gymLoginHref)
                        <a href="{{ $gymLoginHref }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Gym admin login</a>
                    @endif
                    <a href="{{ route('public.gym-admin-app') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">See Admin Mobile App</a>
                </div>
                <div class="ops-proofline"><span>12 CRM modules included</span><span>iOS &amp; Android Admin app</span><span>eSSL · ZKTeco · Hikvision</span></div>
            </div>
            <aside class="ops-window" aria-label="Gym Atlas operating loop overview">
                <div class="ops-window-bar"><div class="ops-window-dots"><i></i><i></i><i></i></div><span class="ops-window-label">Gym growth · ₹0 CRM loop</span><span class="ops-status">Connected</span></div>
                <div class="p-5 sm:p-7">
                    <p class="ops-canvas-kicker">Member journey</p><p class="ops-canvas-title">From first enquiry to long-term retention</p>
                    <div class="mt-6 space-y-3">@foreach ([['ti-world','Discovery & QR enrollment','Capture trial leads or walk-in QR signups'],['ti-brand-whatsapp','WhatsApp & follow-up','Send onboarding and renewal reminders'],['ti-receipt','Billing & PDF invoices','Track dues and issue receipts on a reversible ledger'],['ti-fingerprint','QR & biometric attendance','Sync eSSL, ZKTeco, Hikvision, or mobile QR'],['ti-currency-rupee','Payroll, rewards & reports','Manage commissions, streaks, perks, and CSV exports']] as $item)<div class="grid grid-cols-[auto_1fr_auto] items-center gap-3 rounded-xl border border-white/10 bg-white/[.04] p-3"><span class="ops-feed-icon"><i class="ti {{ $item[0] }}"></i></span><div><p class="text-sm font-semibold text-white">{{ $item[1] }}</p><p class="mt-1 text-[.7rem] text-slate-400">{{ $item[2] }}</p></div><i class="ti ti-arrow-right text-slate-500"></i></div>@endforeach</div>
                    <p class="mt-5 text-xs leading-6 text-slate-400">Gym Atlas records cash, UPI, and card collections with downloadable PDF receipts rather than charging a cut on member payments.</p>
                </div>
            </aside>
        </div>
    </section>

    <section class="ops-section bg-slate-50">
        <div class="public-container-wide">
            <figure class="ops-editorial">
                <img src="{{ asset('images/public-site/editorial/gym-operations-team.webp') }}" width="1800" height="900" loading="lazy" decoding="async" alt="Gym operations team coordinating member service at a modern front desk">
                <figcaption class="ops-editorial-caption"><span class="ops-editorial-chip"><i class="ti ti-building-community"></i> Built for the whole gym team</span><h2 class="text-3xl font-semibold tracking-[-.035em] sm:text-4xl">Front desk, trainers, and owners on one live system.</h2><p class="mt-4">Move away from registers, scattered Excel sheets, and ₹2,000+/month CRM subscriptions. Keep members, billing, attendance, coaching, and payroll together across desktop and mobile.</p></figcaption>
            </figure>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="gym-capabilities-heading">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
              <div class="public-section-heading">
                <p class="public-kicker">All 12 CRM modules</p>
                <h2 id="gym-capabilities-heading" class="mt-4">Every operational workflow included at ₹0.</h2>
              </div><p class="max-w-2xl leading-8 text-slate-600 lg:justify-self-end">All 12 modules below are shipped and ready in the Gym Atlas Web CRM and Admin Mobile App, with granular role and branch permissions. <a class="font-semibold text-brand-600" href="{{ route('public.compare') }}">Compare vs paid CRMs →</a></p></div>
            <div class="ops-index mt-12">
                @foreach ($modules as $module)
                    <article class="ops-module"><span class="ops-module-number">{{ str_pad($loop->iteration,2,'0',STR_PAD_LEFT) }}</span><h3>{{ $module['title'] }}</h3><p>{{ $module['copy'] }}</p><div class="ops-tags"><span><i class="ti {{ $module['icon'] }} mr-1"></i> ₹0 Included</span></div></article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50" aria-labelledby="gym-workflow-heading">
        <div class="public-container-wide">
            <div class="public-section-heading">
                <p class="public-kicker">Fast onboarding</p>
                <h2 id="gym-workflow-heading" class="mt-4">Go live without disrupting your reception desk.</h2>
                <p class="mt-5">Import your sheet, put up your Self-Enrollment QR poster, and review incoming trial requests cleanly in your gym inbox.</p>
            </div>
            <ol class="ops-timeline">
                @foreach ($workflow as $step)
                    <li class="ops-timeline-step"><span class="ops-timeline-dot">{{ $step['step'] }}</span><div><h3>{{ $step['title'] }}</h3><p>{{ $step['copy'] }}</p></div></li>
                @endforeach
            </ol>
            <div class="atlas-spoke-grid mt-12">
                <a class="atlas-spoke-card" href="{{ route('public.gym-biometric-attendance') }}">
                    <span class="atlas-spoke-icon"><i class="ti ti-fingerprint" aria-hidden="true"></i></span>
                    <h3>Biometric &amp; QR Attendance</h3>
                    <p>Native adapters for eSSL, ZKTeco &amp; Hikvision plus mobile QR scanning.</p>
                    <span class="atlas-spoke-cta">See attendance guide →</span>
                </a>
                <a class="atlas-spoke-card" href="{{ route('public.gym-whatsapp-automation') }}">
                    <span class="atlas-spoke-icon"><i class="ti ti-brand-whatsapp" aria-hidden="true"></i></span>
                    <h3>WhatsApp Automation</h3>
                    <p>Official Meta signup using your gym’s existing Business number.</p>
                    <span class="atlas-spoke-cta">See WhatsApp setup →</span>
                </a>
                <a class="atlas-spoke-card" href="{{ route('public.gym-billing-and-payroll') }}">
                    <span class="atlas-spoke-icon"><i class="ti ti-receipt" aria-hidden="true"></i></span>
                    <h3>Billing &amp; Trainer Payroll</h3>
                    <p>PDF invoices, pending dues, reversible ledger &amp; commission splits.</p>
                    <span class="atlas-spoke-cta">See finance details →</span>
                </a>
                <a class="atlas-spoke-card" href="{{ route('public.tools') }}">
                    <span class="atlas-spoke-icon"><i class="ti ti-calculator" aria-hidden="true"></i></span>
                    <h3>CRM Savings Calculator</h3>
                    <p>Estimate how much your gym saves annually at ₹0 software cost.</p>
                    <span class="atlas-spoke-cta">Calculate savings →</span>
                </a>
            </div>
        </div>
    </section>

    <section id="lead-form" class="ops-section bg-white" aria-labelledby="gym-inquiry-heading">
        <div class="public-container ops-form-shell">
            <div class="ops-form-intro">
                <p class="text-sm font-semibold uppercase tracking-[0.2em] text-cyan-300">Start free onboarding</p>
                <h2 id="gym-inquiry-heading" class="mt-4 text-3xl font-semibold tracking-[-0.035em] text-white sm:text-4xl">Tell us how your gym operates today.</h2>
                <p class="mt-5 leading-7 text-slate-300">Share your branch setup, member count, biometric devices, or migration needs. Our team sets up your free gym workspace and mobile Admin access.</p>
                <ul class="mt-7 space-y-3 text-sm leading-6 text-slate-300">
                    <li>• ₹0 software cost and 0% collection cut</li>
                    <li>• Web CRM + iOS &amp; Android Admin, Coach, and Member apps</li>
                    <li>• Existing operators can use Gym Admin login above</li>
                </ul>
            </div>
            <div class="ops-form-body">
                @if (session('success'))
                    <div role="status" class="mb-6 rounded-2xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-800">{{ session('success') }}</div>
                @endif
                @if ($errors->any())
                    <div role="alert" class="mb-6 rounded-2xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800">
                        <p class="font-semibold">Please correct the highlighted gym enquiry fields.</p>
                        <ul class="mt-2 list-disc space-y-1 pl-5">@foreach ($errors->all() as $error)<li>{{ $error }}</li>@endforeach</ul>
                    </div>
                @endif
                <form method="POST" action="{{ route('public.contact.store') }}" class="space-y-5">
                    @csrf
                    <input type="hidden" name="inquiry_type" value="gym">
                    <input type="hidden" name="redirect_to" value="{{ $formRedirect }}">
                    <div>
                        <label for="gym_name" class="mb-2 block text-sm font-semibold text-slate-800">Gym or owner name <span class="text-rose-600" aria-hidden="true">*</span></label>
                        <input id="gym_name" name="name" value="{{ old('name') }}" class="form-control @error('name') border-rose-400 @enderror" autocomplete="name" required @error('name') aria-invalid="true" aria-describedby="gym_name_error" @enderror>
                        @error('name')<p id="gym_name_error" class="mt-2 text-sm text-rose-600">{{ $message }}</p>@enderror
                    </div>
                    <div class="grid gap-5 sm:grid-cols-2">
                        <div>
                            <label for="gym_email" class="mb-2 block text-sm font-semibold text-slate-800">Email address <span class="text-rose-600" aria-hidden="true">*</span></label>
                            <input id="gym_email" name="email" type="email" value="{{ old('email') }}" class="form-control" autocomplete="email" required @error('email') aria-invalid="true" aria-describedby="gym_email_error" @enderror>
                            @error('email')<p id="gym_email_error" class="mt-2 text-sm text-rose-600">{{ $message }}</p>@enderror
                        </div>
                        <div>
                            <label for="gym_phone" class="mb-2 block text-sm font-semibold text-slate-800">Phone number <span class="font-normal text-slate-500">(optional)</span></label>
                            <input id="gym_phone" name="phone" value="{{ old('phone') }}" class="form-control" autocomplete="tel" @error('phone') aria-invalid="true" aria-describedby="gym_phone_error" @enderror>
                            @error('phone')<p id="gym_phone_error" class="mt-2 text-sm text-rose-600">{{ $message }}</p>@enderror
                        </div>
                    </div>
                    <div>
                        <label for="gym_message" class="mb-2 block text-sm font-semibold text-slate-800">How can Atlas help? <span class="text-rose-600" aria-hidden="true">*</span></label>
                        <textarea id="gym_message" name="message" rows="6" class="form-control" required @error('message') aria-invalid="true" aria-describedby="gym_message_error" @enderror>{{ old('message', 'I want to onboard my gym onto the free Gym Atlas CRM and Admin app.') }}</textarea>
                        @error('message')<p id="gym_message_error" class="mt-2 text-sm text-rose-600">{{ $message }}</p>@enderror
                    </div>
                    <button type="submit" class="public-button public-button-primary">Submit gym enquiry</button>
                </form>
            </div>
        </div>
    </section>
</x-public.layouts.app>
