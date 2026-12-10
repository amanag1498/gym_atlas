@php
    $features = [
        ['Cash, UPI & card collection tracking (0% cut)', 'Record part-payments, full renewals, registration fees, and custom charges directly against each member plan. Gym Atlas takes 0% of every rupee you collect.', '0% collection cut'],
        ['Automated PDF invoices & receipts', 'Generate clean PDF invoices and payment receipts immediately after collection, and download or share them straight from the Web CRM or iOS & Android Admin app.', 'Instant PDF receipts'],
        ['Pending dues queue & follow-ups', 'See every member with an overdue balance or split installment due today so reception never forgets to collect the remaining ₹2,000 balance.', 'Dues visibility'],
        ['Reversible finance ledger & audit trail', 'When staff make a billing entry mistake, correct it transparently on a reversible finance ledger that preserves full history instead of silently deleting rows.', 'Audit-safe ledger'],
        ['Staff salaries & trainer commission splits', 'Set fixed monthly staff salaries plus percentage or flat membership commission rules for trainers, linked directly to the plans and personal training packs they sell.', 'Auto-calculated splits'],
        ['Monthly payroll statements & payout tracking', 'Generate clean monthly payroll breakdowns for every coach and staff member, mark payouts settled, and avoid end-of-month Excel arguments.', 'Monthly payroll'],
    ];

    $faqs = [
        [
            'question' => 'Does Gym Atlas take a percentage cut on gym membership collections?',
            'answer' => 'No. Gym Atlas takes 0% on your cash, UPI, or card collections. You record payments in the CRM and keep 100% of your revenue.',
        ],
        [
            'question' => 'Can I share PDF receipts from my phone?',
            'answer' => 'Yes. Both the Web CRM and the Gym Atlas Admin app on iOS and Android let you generate and share downloadable PDF invoices and receipts with members.',
        ],
        [
            'question' => 'How does Gym Atlas handle part-payments and pending dues?',
            'answer' => 'You can accept partial payment on a membership plan, track the exact remaining due balance, and review all overdue members in one pending dues report.',
        ],
        [
            'question' => 'Can I calculate trainer commissions on membership and PT sales?',
            'answer' => 'Yes. You can configure salary profiles and trainer membership commission splits, then generate monthly payroll statements and track payouts.',
        ],
        [
            'question' => 'What happens if a receptionist records a wrong payment amount?',
            'answer' => 'Gym Atlas uses a reversible finance ledger so authorized staff can record reversals or adjustments cleanly with full audit history.',
        ],
        [
            'question' => 'Does Gym Atlas file GST returns automatically?',
            'answer' => 'Gym Atlas focuses on clear payment recording, PDF invoices, dues tracking, and payroll statements. Formal GST return filing and tax accounting are handled separately with your CA or accounting tool.',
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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Billing & Payroll', 'item' => route('public.gym-billing-and-payroll')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Free Gym Billing, PDF Invoices & Trainer Payroll Software India"
    page-description="Manage gym fee collections, pending dues, PDF invoices, reversible finance ledger, staff salaries, and trainer membership commissions in INR for ₹0 with 0% transaction cut."
    :schemas="[$faqSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide ops-hero-grid">
            <div>
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">0% Collection Cut</span>
                    <span class="atlas-platform-pill">PDF Invoices &amp; Dues</span>
                    <span class="atlas-platform-pill">Salaries &amp; Commissions</span>
                </div>
                <p class="public-eyebrow">Gym Finance &amp; Payroll</p>
                <h1 class="ops-title mt-5">Stop losing money to missed dues and month-end Excel payroll.</h1>
                <p class="ops-lede mt-6">Record cash and UPI collections with 0% platform cut, issue instant PDF receipts, track custom fees on a reversible ledger, and calculate trainer commissions and monthly payroll in one ₹0 system.</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary">Start free on Atlas</a>
                    <a href="{{ route('public.tools') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Calculate CRM savings</a>
                </div>
            </div>
            <aside class="ops-window" aria-label="Sample PDF receipt and payroll statement summary">
                <div class="ops-window-bar">
                    <div class="ops-window-dots"><i></i><i></i><i></i></div>
                    <span class="ops-window-label">Finance Ledger &amp; Payroll</span>
                    <span class="ops-status">INR · 0% Cut</span>
                </div>
                <div class="p-5 sm:p-7 atlas-ui-mockup">
                    <div class="atlas-receipt-card">
                        <p class="atlas-mobile-preview-kicker">PDF Receipt · #INV-2048</p>
                        <div class="mt-3">
                            <div class="atlas-receipt-row"><span>Quarterly Strength + Cardio</span><strong>₹6,500</strong></div>
                            <div class="atlas-receipt-row"><span>Paid today via UPI</span><strong>₹4,500</strong></div>
                            <div class="atlas-receipt-row"><span>Pending balance tracked</span><strong style="color:#fcd34d;">₹2,000</strong></div>
                        </div>
                    </div>
                    <div class="atlas-receipt-card">
                        <p class="atlas-mobile-preview-kicker">Monthly Trainer Payroll</p>
                        <div class="mt-3">
                            <div class="atlas-receipt-row"><span>Base monthly salary</span><strong>₹18,000</strong></div>
                            <div class="atlas-receipt-row"><span>Membership commission split</span><strong>₹7,250</strong></div>
                            <div class="atlas-receipt-row"><span>Monthly payout statement</span><strong style="color:#6ee7b7;">₹25,250</strong></div>
                        </div>
                    </div>
                </div>
            </aside>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="finance-modules-heading">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
                <div class="public-section-heading">
                    <p class="public-kicker">Built for Indian gym accounting</p>
                    <h2 id="finance-modules-heading" class="mt-4">Every rupee accounted for across reception and trainers.</h2>
                </div>
                <p class="max-w-2xl leading-8 text-slate-600 lg:justify-self-end">Budget CRMs skip trainer payroll or hide reversible audit trails. Enterprise CRMs charge ₹3,000+/month. Gym Atlas gives you all six finance workflows for ₹0.</p>
            </div>
            <div class="ops-index mt-12">
                @foreach ($features as $feature)
                    <article class="ops-module">
                        <span class="ops-module-number">{{ str_pad((string) $loop->iteration, 2, '0', STR_PAD_LEFT) }}</span>
                        <h3>{{ $feature[0] }}</h3>
                        <p>{{ $feature[1] }}</p>
                        <div class="ops-tags"><span>{{ $feature[2] }}</span></div>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50" aria-labelledby="finance-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="public-kicker">Billing &amp; payroll FAQ</p>
                <h2 id="finance-faq-heading" class="mt-4">Straight answers about collections, receipts &amp; payouts.</h2>
            </div>
            <div class="atlas-faq-ledger mt-10 rounded-[1.5rem] border border-slate-200 bg-white px-5 shadow-[0_20px_60px_rgba(15,23,42,.06)] sm:px-8">
                @foreach ($faqs as $faq)
                    <details>
                        <summary><span>{{ $faq['question'] }}</span></summary>
                        <p class="atlas-faq-answer">{{ $faq['answer'] }}</p>
                    </details>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container">
            <x-public.cta-section
                eyebrow="0% Cut · ₹0 Software"
                title="Run clean billing, dues, and trainer payroll on Gym Atlas."
                copy="Check how much your gym saves annually vs paid CRMs or onboard your gym free today."
                primary-label="Onboard your gym free"
                :primary-href="route('public.for-gyms').'#lead-form'"
                secondary-label="Explore Gym Admin App"
                :secondary-href="route('public.gym-admin-app')"
            />
        </div>
    </section>
</x-public.layouts.app>
