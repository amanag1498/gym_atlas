@php
    $gymLoginHref = Route::has('web.gym.login') ? route('web.gym.login') : null;

    $niches = [
        ['ti-activity', 'Commercial Gyms'],
        ['ti-flame', 'CrossFit Boxes'],
        ['ti-scale', 'Powerlifting Clubs'],
        ['ti-user-check', 'Personal Training Studios'],
        ['ti-heart', 'Yoga & Pilates Studios'],
        ['ti-shield', 'MMA & Martial Arts Academies'],
        ['ti-building-community', 'Multi-Branch Chains'],
    ];

    $dayInLife = [
        ['6:30 AM · Morning Gate Rush', 'Biometric & QR entries stream without queue friction', 'Members punch at your eSSL, ZKTeco, or Hikvision device—or scan a QR on your reception phone—and staff see expiring plans before anyone walks past.'],
        ['11:00 AM · Walk-In Enquiry', 'Print a Self-Enrollment QR instead of typing forms', 'Prospects scan the desk poster on their own phone, enter their contact details and preferred plan, and reception approves them in two taps.'],
        ['4:00 PM · Quiet Revenue Leaks', 'Send polite WhatsApp reminders without saving numbers', 'Filter members with overdue balances or upcoming renewals, message through official Meta WhatsApp Business, and issue clean PDF invoices.'],
        ['Month-End · Payroll Night', 'Settle staff salaries & trainer commissions calmly', 'Base salaries and trainer membership/PT splits roll into monthly statements automatically so nobody argues over manual Excel sheets.'],
    ];

    $spokes = [
        ['ti-fingerprint', 'Biometric & QR Attendance', 'eSSL eBioServer/ADMS/LAN, ZKTeco, Hikvision & mobile QR.', route('public.gym-biometric-attendance'), 'Explore attendance'],
        ['ti-brand-whatsapp', 'WhatsApp Business Setup', 'Official Meta signup keeping your existing gym number.', route('public.gym-whatsapp-automation'), 'Explore WhatsApp'],
        ['ti-receipt', 'Billing, PDF Invoices & Payroll', '0% cut, reversible ledger & trainer commission splits.', route('public.gym-billing-and-payroll'), 'Explore finance'],
        ['ti-device-mobile', 'iOS & Android Admin App', 'Run every branch on your phone synced live with Web.', route('public.gym-admin-app'), 'Explore Admin app'],
    ];

    $modules = [
        ['ti-users', 'Members & fast Excel/CSV migration', 'Import your existing register or spreadsheet in minutes, put a Self-Enrollment QR poster on the counter, and keep clean member profiles with trainer and branch assignments.'],
        ['ti-id', 'Plans, renewals, freezes & custom fees', 'Build monthly, quarterly, or annual plans. Freeze vacations, handle reactivations, extend memberships, or record custom fees with clear change logs.'],
        ['ti-receipt', 'Cash, UPI & card dues + PDF invoices', 'Record full or part-payments against the right membership, send downloadable PDF invoices and receipts, and reverse human typos cleanly on an audited ledger.'],
        ['ti-currency-rupee', 'Staff salaries & trainer commissions', 'Configure fixed staff salaries alongside trainer membership commission percentages and close monthly payroll statements without late-night spreadsheet math.'],
        ['ti-fingerprint', 'Manual, QR & biometric hardware sync', 'Run reception manually, scan member QRs with your phone, or hook up eSSL (eBioServer New, ADMS, ePushServer, LAN), ZKTeco (PUSH/ADMS), and Hikvision (ISAPI).'],
        ['ti-brand-whatsapp', 'Official Meta WhatsApp Business signup', 'Connect your current gym WhatsApp Business number through official Meta Embedded Signup—no grey-market spam tools, no Atlas markup per message.'],
        ['ti-trophy', 'Rewards, streaks, leaderboards & referrals', 'Give regulars a reason to keep showing up with check-in streaks, engagement points, gym leaderboards, referral tracking, and redeemable perks.'],
        ['ti-calendar-event', 'Public events & workshop booking', 'Run Sunday bootcamps, transformation challenges, or lifting meets with shareable booking links, QR tickets, capacity limits, and automatic waitlists.'],
        ['ti-device-mobile', 'Native iOS & Android Admin companion', 'Check 30-day revenue trends, approve walk-in QRs, scan check-ins, send PDF receipts, and toggle across branches from the Gym Atlas Admin phone app.'],
        ['ti-target', 'Free public gym profile & trial CRM', 'Publish branches, timings, facilities, coaches, and pricing controls on gymatlas.in/gyms so nearby prospects send trial enquiries straight into your CRM inbox.'],
        ['ti-report-analytics', 'CSV exports, announcements & holidays', 'Download clean CSV sheets for revenue, dues, attendance, trainers, and leads. Schedule reminders and publish dated gym holiday closures cleanly.'],
        ['ti-shield-lock', 'Multi-branch access & audit trails', 'Keep multiple branches tidy under one owner account while giving reception and managers only the permissions their job actually requires.'],
    ];

    $faqs = [
        [
            'question' => 'Is Gym Atlas CRM really ₹0 or just a 7-day trial?',
            'answer' => 'Gym Atlas is permanently ₹0 for the Web CRM, the Gym Atlas Admin app (iOS and Android), the Member app, and the Coach trainer app. There is no 7-day trial expiry, no member cap paywall, and 0% commission on your membership collections.',
        ],
        [
            'question' => 'Why is Gym Atlas free? Are there any hidden third-party charges?',
            'answer' => 'Gym Atlas charges ₹0 for the software so gyms, trainers, and members can run on one connected system. You only pay third parties if you choose optional third-party services, such as Meta WhatsApp Cloud API fees for paid template messages sent outside Meta free 24-hour customer service windows, or biometric hardware bought from a device vendor.',
        ],
        [
            'question' => 'Which biometric machines work with Gym Atlas?',
            'answer' => 'Gym Atlas includes native adapters for eSSL (eBioServer New, ADMS, ePushServer, LAN), ZKTeco (PUSH/ADMS), and Hikvision (ISAPI), alongside QR code check-in and manual front-desk check-in.',
        ],
        [
            'question' => 'How fast can I move my gym off registers or Excel sheets?',
            'answer' => 'Most gyms import their active member sheet using bulk CSV import in minutes and place a printed Self-Enrollment QR poster at reception so walk-ins and existing members fill in their own details for staff approval.',
        ],
        [
            'question' => 'Can I manage trainer commissions and staff salaries inside the CRM?',
            'answer' => 'Yes. You can configure staff salary profiles, set membership commission splits for trainers, generate monthly payroll statements, and track payouts directly inside the CRM and Admin app.',
        ],
        [
            'question' => 'Does Gym Atlas include a mobile app for gym owners and staff?',
            'answer' => 'Yes. Unlike web-only gym software, Gym Atlas includes the native Gym Atlas Admin app on both iOS and Android for ₹0, plus free iOS and Android apps for your trainers and members.',
        ],
    ];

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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Free Gym CRM', 'item' => route('public.free-gym-crm')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Free Gym CRM & Gym Management Software in India"
    page-description="Run your gym for ₹0 with Gym Atlas: Web CRM, native iOS & Android Gym Admin app, WhatsApp Business, eSSL/ZKTeco/Hikvision biometrics, billing, PDF invoices, payroll, rewards, and companion Member and Coach apps."
    :schemas="[$faqSchema, $breadcrumbSchema]"
>
    {{-- Full-Bleed Performance Club Hero --}}
    <section class="cine-hero-photo">
        <img class="cine-hero-bg" src="{{ asset('images/public-site/gyms/atlas-performance-club.webp') }}" width="1600" height="900" alt="Modern functional gym turf and strength facility running on Gym Atlas Free Gym CRM." fetchpriority="high">
        <div class="cine-hero-scrim" aria-hidden="true"></div>

        <div class="public-container-wide cine-hero-inner">
            <div class="max-w-4xl">
                <span class="cine-pill-tag">Free Gym CRM · India &amp; Worldwide</span>
                <h1 class="cine-display">Built for the 6 AM rush, <span class="cine-gradient-word">not for monthly software bills.</span></h1>
                <p class="cine-lead">Run your reception desk, biometric turnstiles, cash &amp; UPI dues, PDF invoices, WhatsApp reminders, and trainer salaries in one Web CRM + iOS &amp; Android Admin app—permanently ₹0 with 0% cut on collections.</p>
                <div class="cine-actions">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary cine-btn-pill">Onboard your gym free <span aria-hidden="true">→</span></a>
                    @if ($gymLoginHref)
                        <a href="{{ $gymLoginHref }}" class="cine-btn-glass">Gym Admin login</a>
                    @endif
                    <a href="{{ route('public.compare') }}" class="text-sm font-semibold text-white/90 underline underline-offset-4 hover:text-white px-2">Compare vs paid CRMs</a>
                </div>
            </div>
        </div>

        <div class="cine-whisper-bar">
            <div class="public-container-wide cine-whisper-grid">
                <div class="cine-whisper-item"><strong>₹0 / month</strong><span>No trial timer and 0% collection cut</span></div>
                <div class="cine-whisper-item"><strong>All 12 CRM Modules</strong><span>Web CRM + iOS &amp; Android Admin, Coach, Member</span></div>
                <div class="cine-whisper-item"><strong>3 Check-In Modes</strong><span>Manual, QR scan &amp; eSSL / ZKTeco / Hikvision</span></div>
                <div class="cine-whisper-item"><strong>10-Min Migration</strong><span>CSV bulk import + Self-Enrollment desk QR</span></div>
            </div>
        </div>
    </section>

    {{-- Inside the Web Gym CRM Interactive Screenshot Gallery --}}
    @php
        $webCrmScreens = [
            ['id' => 'dashboard', 'tab' => 'Live Dashboard', 'img' => 'dashboard-1440.webp', 'caption' => 'Command Center with monthly INR collection, open dues, active members, renewals, and today’s follow-up queue.'],
            ['id' => 'members', 'tab' => 'Members & QR', 'img' => 'members-1440.webp', 'caption' => 'Filterable Member Directory with CSV import, Self-Enrollment QR links, engagement risk alerts, and trainer assignment.'],
            ['id' => 'payments', 'tab' => 'Billing & PDF Receipts', 'img' => 'payments-1440.webp', 'caption' => 'Track cash, UPI & card collections, inspect pending dues, filter the reversible finance ledger, and download PDF invoices.'],
            ['id' => 'attendance', 'tab' => 'Biometric & QR Desk', 'img' => 'attendance-1440.webp', 'caption' => 'Real-time check-in desk with manual toggle, attendance correction approvals, and visit history across branches.'],
            ['id' => 'payroll', 'tab' => 'Salary & Commission', 'img' => 'payroll-1440.webp', 'caption' => 'Set staff fixed salaries, tie trainer commission rules directly to memberships, and generate monthly payout statements.'],
        ];
    @endphp
    <section class="public-section bg-white border-b border-[#E2E8F0]" aria-labelledby="crm-screens-heading">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="atlas-section-eyebrow">Inside the Web Gym CRM</span>
                <h2 id="crm-screens-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-5xl">See the real reception &amp; owner workspace.</h2>
                <p class="mt-3 text-base text-[#475569]">Click through actual screens from the Gym Atlas Web CRM—every view below comes standard for ₹0.</p>
            </div>

            <div class="cine-switcher-bar" role="tablist" aria-label="Choose a Web Gym CRM screen" data-crm-screen-tablist>
                @foreach ($webCrmScreens as $scr)
                    <button
                        type="button"
                        class="cine-switcher-tab"
                        role="tab"
                        id="crm-scr-tab-{{ $scr['id'] }}"
                        aria-controls="crm-scr-panel-{{ $scr['id'] }}"
                        aria-selected="{{ $loop->first ? 'true' : 'false' }}"
                        data-crm-screen-tab="{{ $scr['id'] }}"
                    >{{ $scr['tab'] }}</button>
                @endforeach
            </div>

            @foreach ($webCrmScreens as $scr)
                <figure
                    class="cine-cinema-stage"
                    role="tabpanel"
                    id="crm-scr-panel-{{ $scr['id'] }}"
                    aria-labelledby="crm-scr-tab-{{ $scr['id'] }}"
                    data-crm-screen-panel="{{ $scr['id'] }}"
                    @unless ($loop->first) hidden @endunless
                >
                    <img src="{{ asset('images/product/web-crm/'.$scr['img']) }}" width="1440" height="900" alt="Gym Atlas Web CRM {{ $scr['tab'] }} desktop screenshot." loading="{{ $loop->first ? 'eager' : 'lazy' }}" decoding="async">
                    <figcaption class="mt-5 text-center text-sm font-medium text-[#475569]">{{ $scr['caption'] }}</figcaption>
                </figure>
            @endforeach
        </div>
    </section>

    {{-- Full-Width Dark Savings Stage --}}
    <section class="cine-hero-dark border-t border-white/10" aria-labelledby="crm-savings-inline-heading">
        <div class="public-container-wide grid gap-12 lg:grid-cols-[1fr_1.15fr] lg:items-center">
            <div>
                <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">Annual Savings Stage</span>
                <h2 id="crm-savings-inline-heading" class="mt-3 text-3xl font-bold leading-tight text-white sm:text-5xl">See what stays in your bank account at ₹0.</h2>
                <p class="mt-4 text-base leading-7 text-slate-300">Adjust your branches and monthly CRM invoice (+ 18% GST) to see what paying zero software subscriptions saves you.</p>
                <div class="mt-8 border-t border-white/15 pt-6">
                    <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">Estimated Annual Savings (incl. 18% GST)</span>
                    <div id="fc-annual-savings" class="mt-2 text-5xl font-extrabold tracking-tight text-white sm:text-6xl">₹28,320 / yr</div>
                    <div class="mt-6">
                        <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary cine-btn-pill">Onboard your gym free <span aria-hidden="true">→</span></a>
                    </div>
                </div>
            </div>
            <div class="rounded-3xl bg-white p-6 text-[#0F172A] sm:p-8 space-y-6">
                <label class="atlas-calc-field">
                    <span class="atlas-calc-field-head"><span>Branches</span><output id="fc-branches-out">1 branch</output></span>
                    <input id="fc-branches" class="atlas-calc-range" type="range" min="1" max="15" value="1">
                </label>
                <label class="atlas-calc-field">
                    <span class="atlas-calc-field-head"><span>Monthly CRM fee per branch (₹)</span><output id="fc-fee-out">₹1,500 / mo</output></span>
                    <input id="fc-fee" class="atlas-calc-range" type="range" min="500" max="5000" step="100" value="1500">
                </label>
                <label class="atlas-calc-field">
                    <span class="atlas-calc-field-head"><span>Biometric / WhatsApp add-on (₹/mo)</span><output id="fc-addon-out">₹500 / mo</output></span>
                    <input id="fc-addon" class="atlas-calc-range" type="range" min="0" max="3000" step="100" value="500">
                </label>
                <div class="border-t border-[#E2E8F0] pt-4 text-xs text-[#64748B]">Includes full Web CRM + native iOS &amp; Android Admin, Coach, and Member apps.</div>
            </div>
        </div>
    </section>

    {{-- Full-Bleed Day-in-the-Life Split --}}
    <section class="cine-split-bleed border-t border-white/10" aria-labelledby="crm-niches-heading">
        <div class="cine-split-media">
            <img src="{{ asset('images/public-site/editorial/gym-operations-team.webp') }}" width="1200" height="800" alt="Gym team coordinating check-ins, walk-ins, and collections." loading="lazy" decoding="async">
        </div>
        <div class="cine-split-body">
            <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">A real day on the floor</span>
            <h2 id="crm-niches-heading" class="mt-3 text-3xl font-bold leading-tight text-white sm:text-4xl">From 6:30 AM rush to month-end trainer payouts.</h2>
            <div class="atlas-niche-strip mt-5">
                @foreach ($niches as $niche)
                    <span class="inline-flex items-center gap-1.5 rounded-full bg-white/10 px-3 py-1 text-xs font-semibold text-slate-200"><i class="ti {{ $niche[0] }} text-[#9cb9ff]" aria-hidden="true"></i> {{ $niche[1] }}</span>
                @endforeach
            </div>
            <div class="cine-story-list">
                @foreach ($dayInLife as $card)
                    <div class="cine-story-row">
                        <span class="cine-story-tag">{{ $card[0] }}</span>
                        <h3>{{ $card[1] }}</h3>
                        <p>{{ $card[2] }}</p>
                    </div>
                @endforeach
            </div>
        </div>
    </section>

    <section class="bg-[#F8FAFC] border-b border-[#E2E8F0]">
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

    <section class="ops-section bg-white" aria-labelledby="crm-modules-heading">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
                <div class="public-section-heading">
                    <p class="atlas-section-eyebrow">All 12 shipped CRM modules</p>
                    <h2 id="crm-modules-heading" class="mt-2">Nothing stripped down, nothing gated behind upgrades.</h2>
                </div>
                <p class="max-w-2xl leading-8 text-[#475569] lg:justify-self-end">Paid CRMs split biometrics, payroll, mobile admin, and WhatsApp across expensive tiers. Gym Atlas ships everything at ₹0 across Web, iOS, and Android.</p>
            </div>
            <div class="ops-index mt-10">
                @foreach ($modules as $module)
                    <article class="ops-module">
                        <span class="ops-module-number">{{ str_pad((string) $loop->iteration, 2, '0', STR_PAD_LEFT) }}</span>
                        <h3>{{ $module[1] }}</h3>
                        <p>{{ $module[2] }}</p>
                        <div class="ops-tags"><span><i class="ti {{ $module[0] }} mr-1" aria-hidden="true"></i> Included free</span></div>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="cine-hero-dark" aria-label="Gym Atlas Admin mobile companion">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">Mobile Companion Included · ₹0</span>
                <h2 class="mt-3 text-3xl font-bold text-white sm:text-5xl">Plus the native Gym Atlas Admin app on iPhone &amp; Android.</h2>
                <p class="cine-lead">Approve walk-in QRs, scan check-ins from your camera, send PDF receipts on WhatsApp, and switch branches anywhere.</p>
                <div class="cine-actions">
                    <a href="{{ route('public.gym-admin-app') }}" class="public-button public-button-primary cine-btn-pill">Explore Gym Admin App <span aria-hidden="true">→</span></a>
                </div>
                <x-public.store-badges app="admin" tone="dark" />
            </div>
            <div class="cine-phone-trio">
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/admin/branches-720.webp') }}" width="720" height="1561" loading="lazy" alt="Gym Atlas Admin branches overview on mobile."></figure>
                </div>
                <div class="cine-phone-trio-item is-center">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/admin/dashboard-720.webp') }}" width="720" height="1561" loading="lazy" alt="Gym Atlas Admin owner mobile dashboard."></figure>
                </div>
                <div class="cine-phone-trio-item is-side">
                    <figure class="cine-phone-shell"><img src="{{ asset('images/product/admin/payroll-720.webp') }}" width="720" height="1561" loading="lazy" alt="Gym Atlas Admin mobile salary and trainer commission screen."></figure>
                </div>
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50 border-t border-[#E2E8F0]" aria-labelledby="crm-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="atlas-section-eyebrow">Gym owner questions</p>
                <h2 id="crm-faq-heading" class="mt-2">Straight answers before you switch.</h2>
            </div>
            <div class="atlas-faq-ledger mt-10 rounded-[1.25rem] px-5 sm:px-8">
                @foreach ($faqs as $faq)
                    <details>
                        <summary><span>{{ $faq['question'] }}</span></summary>
                        <p class="atlas-faq-answer">{{ $faq['answer'] }}</p>
                    </details>
                @endforeach
            </div>

            <div class="mt-12">
                <p class="atlas-section-eyebrow">Free Gym CRM across India</p>
                <h3 class="mt-2 text-2xl font-bold text-[#0F172A]">Explore city-specific Gym CRM guides</h3>
                <div class="atlas-city-rail mt-4">
                    @foreach (\App\Http\Controllers\Web\Public\PublicSeoHubController::indianCities() as $cityItem)
                        <a href="{{ route('public.gym-crm-city', $cityItem['slug']) }}" class="atlas-city-pill">{{ $cityItem['name'] }}</a>
                    @endforeach
                </div>
            </div>
        </div>
    </section>

    <section class="public-section-compact bg-white border-t border-[#E2E8F0]">
        <div class="public-container">
            <x-public.cta-section
                eyebrow="₹0 Gym CRM + iOS & Android Apps"
                title="Bring your gym operations onto Gym Atlas free."
                copy="Submit your gym details to get started, or compare Gym Atlas side by side against paid Indian gym CRMs."
                primary-label="Onboard your gym free"
                :primary-href="route('public.for-gyms').'#lead-form'"
                secondary-label="Compare vs paid CRMs"
                :secondary-href="route('public.compare')"
            />
        </div>
    </section>

    <script>
        document.addEventListener('DOMContentLoaded', function () {
            const b = document.getElementById('fc-branches');
            const f = document.getElementById('fc-fee');
            const a = document.getElementById('fc-addon');
            if (!b || !f || !a) return;
            const fmt = (n) => '₹' + Math.round(n).toLocaleString('en-IN');
            const update = () => {
                const bv = Number(b.value || 1), fv = Number(f.value || 0), av = Number(a.value || 0);
                document.getElementById('fc-branches-out').textContent = bv + (bv === 1 ? ' branch' : ' branches');
                document.getElementById('fc-fee-out').textContent = fmt(fv) + ' / mo';
                document.getElementById('fc-addon-out').textContent = fmt(av) + ' / mo';
                document.getElementById('fc-annual-savings').textContent = fmt((fv + av) * bv * 12 * 1.18) + ' / yr';
            };
            [b, f, a].forEach((el) => el.addEventListener('input', update));
            update();
        });

        (function () {
            const tablist = document.querySelector('[data-crm-screen-tablist]');
            if (!tablist) return;
            const tabs = Array.from(tablist.querySelectorAll('[data-crm-screen-tab]'));
            const panels = Array.from(document.querySelectorAll('[data-crm-screen-panel]'));
            function activate(targetId) {
                tabs.forEach((tab) => {
                    const active = tab.dataset.crmScreenTab === targetId;
                    tab.setAttribute('aria-selected', active ? 'true' : 'false');
                    tab.tabIndex = active ? 0 : -1;
                });
                panels.forEach((panel) => {
                    panel.hidden = panel.dataset.crmScreenPanel !== targetId;
                });
            }
            tabs.forEach((tab, index) => {
                tab.tabIndex = tab.getAttribute('aria-selected') === 'true' ? 0 : -1;
                tab.addEventListener('click', () => activate(tab.dataset.crmScreenTab));
                tab.addEventListener('keydown', (event) => {
                    let next = null;
                    if (event.key === 'ArrowRight') next = (index + 1) % tabs.length;
                    if (event.key === 'ArrowLeft') next = (index - 1 + tabs.length) % tabs.length;
                    if (next === null) return;
                    event.preventDefault();
                    tabs[next].focus();
                    activate(tabs[next].dataset.crmScreenTab);
                });
            });
        })();
    </script>
</x-public.layouts.app>
