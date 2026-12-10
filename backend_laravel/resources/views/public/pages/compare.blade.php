@php
    $crmComparison = [
        ['Monthly software fee', '₹0 forever (no trial limit)', '₹500 – ₹3,000/month + 18% GST or annual lock-in'],
        ['Cut on member fee collections', '0%', 'Some "free" plans take ~1.5% on collections'],
        ['Dedicated Gym Admin mobile app', 'Included free on iOS & Android', 'Often web-only or paid add-on'],
        ['Member & Trainer apps', 'Included free on iOS & Android', 'Often extra cost per branch or gated on higher tiers'],
        ['Attendance modes', 'Manual + QR scan + eSSL, ZKTeco & Hikvision biometrics', 'Biometrics locked behind ₹2,000+/month tiers'],
        ['WhatsApp Business integration', 'Official Meta Embedded Signup (keep your number)', 'Credit caps or paid higher-tier add-on'],
        ['Billing, dues & invoices', 'PDF invoices, receipts, dues & reversible ledger', 'Basic billing; reversible audit trails vary'],
        ['Staff salaries & trainer commissions', 'Built-in salary profiles & monthly payroll', 'Missing in budget CRMs or enterprise tier only'],
        ['Member retention tools', 'Rewards, streaks, leaderboards & referrals built in', 'Usually missing or requires separate tools'],
        ['Walk-in & Excel migration', 'CSV bulk import + Self-Enrollment QR posters', 'Manual setup or paid onboarding'],
        ['Public events & workshops', 'Shareable booking links, QR tickets & waitlists', 'Not built in'],
        ['Public gym discovery & trials', 'Free gym listing on gymatlas.in/gyms + trial CRM', 'Requires separate website or paid ads'],
    ];

    $trackerComparison = [
        ['Price', '₹0 on iOS & Android', '₹0 basic, ₹300–₹800/month Pro'],
        ['Custom workout routine limit', 'Unlimited personal & assigned routines', 'Often capped at 3–4 routines on free plans'],
        ['Workout Books & Exercise Catalog', 'Included free', 'Partially locked behind Pro tiers'],
        ['PRs, volume graphs & exercise history', 'Included free', 'Full analytics often gated behind Pro'],
        ['Export & share routines', 'PDF export + public web share links', 'Text-only or Pro-only exports'],
        ['Meal-based diet & Food Catalog', 'Built in (Indian & everyday food macros)', 'Requires a separate calorie app'],
        ['Optional gym sync', 'Syncs attendance, receipts, rewards & coach chat', 'Standalone only'],
    ];

    $coachComparison = [
        ['Software cost', '₹0 on iOS & Android', '$20 – $250/month per coach'],
        ['Client roster & daily queue', 'Included free', 'Tiered by client count (5 / 20 / 50 clients)'],
        ['Workout & diet builders + templates', 'Included free', 'Core paid features'],
        ['Gym + personal client separation', 'Strictly separate scopes in one app', 'Usually single workspace only'],
        ['Notes, follow-up tasks & trial leads', 'Built in', 'Limited on starter plans'],
        ['Direct member chat & alerts', 'Included free', 'Included on paid plans'],
    ];

    $faqs = [
        [
            'question' => 'How does Gym Atlas offer a full CRM and three mobile apps for ₹0?',
            'answer' => 'Gym Atlas provides the Web CRM, Admin app, Coach app, and Member app at ₹0 software cost with 0% cut on collections so gyms, trainers, and lifters can adopt one shared platform without subscription paywalls.',
        ],
        [
            'question' => 'Does Gym Atlas charge any percentage on gym membership payments?',
            'answer' => 'No. Gym Atlas takes 0% of your membership fees. You record cash, UPI, or card collections in the CRM and issue PDF receipts directly.',
        ],
        [
            'question' => 'What about Meta WhatsApp Cloud API charges?',
            'answer' => 'Gym Atlas charges ₹0 to connect your WhatsApp Business account via Meta Embedded Signup. If you send paid WhatsApp template campaigns outside Meta free 24-hour customer service windows, Meta bills those template charges directly on your Meta Business account.',
        ],
        [
            'question' => 'When should a gym NOT choose Gym Atlas?',
            'answer' => 'If your gym specifically requires automated GST tax-splitting on invoices or an in-app member UPI AutoPay payment gateway today, you may need a dedicated accounting or payment-gateway tool alongside or instead of Gym Atlas.',
        ],
        [
            'question' => 'Can I switch from Hevy, Strong, or spreadsheets without losing progress?',
            'answer' => 'Gyms can import member records via CSV spreadsheets right away. Individual lifters can build unlimited routines from the Exercise Catalog and Workout Books on iOS and Android without paying for routine slots.',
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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Compare', 'item' => route('public.compare')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Compare Gym Atlas vs Paid Gym CRMs, Workout Trackers & Trainer Apps"
    page-description="Factual comparison of Gym Atlas (₹0) against paid Indian gym CRMs, routine-capped workout tracker apps, and paid personal trainer software — including what Gym Atlas does and does not include."
    :schemas="[$faqSchema, $breadcrumbSchema]"
>
    {{-- Typographic Clash Dark Hero --}}
    <section class="cine-hero-dark">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="cine-pill-tag">Side-by-side comparison</span>
                <div class="cine-clash" aria-hidden="true">
                    <span class="cine-clash-win">₹0</span>
                    <span class="cine-clash-vs">vs</span>
                    <span class="cine-clash-lose">₹30,000/yr</span>
                </div>
                <h1 class="cine-display mt-4">Why pay ₹30,000 a year for software that still locks your best features?</h1>
                <p class="cine-lead">Most fitness tools charge separately for reception CRM, owner mobile apps, biometric sync, unlimited workout routines, and coaching rosters. Here is an honest look at what Gym Atlas gives you for ₹0.</p>
                <div class="cine-actions">
                    <a href="{{ route('public.tools') }}#crm-savings" class="public-button public-button-primary cine-btn-pill">Calculate your annual CRM savings <span aria-hidden="true">→</span></a>
                    <a href="{{ route('public.free-gym-crm') }}" class="cine-btn-glass">Explore Free Gym CRM</a>
                </div>
            </div>

            <div class="cine-hairline-grid is-3 is-dark mt-14">
                <div class="cine-hairline-cell"><span class="text-xs font-bold uppercase tracking-wider text-[#9cb9ff]">Gym Atlas Ecosystem</span><strong class="mt-2 text-2xl font-bold text-[#34d399]">₹0 / year</strong><span class="mt-1 text-sm text-slate-300">Web CRM + iOS &amp; Android Admin, Coach &amp; Member · 0% cut</span></div>
                <div class="cine-hairline-cell"><span class="text-xs font-bold uppercase tracking-wider text-slate-400">Typical Paid Indian CRM</span><strong class="mt-2 text-2xl font-bold text-rose-300">₹21,240 – ₹42,480 / yr</strong><span class="mt-1 text-sm text-slate-300">Extra per-branch fees, paid biometrics, or ~1.5% collection cut</span></div>
                <div class="cine-hairline-cell"><span class="text-xs font-bold uppercase tracking-wider text-slate-400">Pro Workout Trackers</span><strong class="mt-2 text-2xl font-bold text-amber-300">₹3,600 – ₹9,600 / yr</strong><span class="mt-1 text-sm text-slate-300">Typically cap free lifters at 3–4 workout templates</span></div>
            </div>
        </div>
    </section>

    <section class="public-section bg-slate-50 border-b border-[#E2E8F0]" aria-labelledby="why-switch-heading">
        <div class="public-container-wide">
            <div class="max-w-3xl">
                <p class="atlas-section-eyebrow">Why gyms &amp; lifters move</p>
                <h2 id="why-switch-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">From torn paper registers and ₹2,000+/month bills to one calm platform.</h2>
            </div>

            <div class="cine-hairline-grid is-2 mt-10 bg-white">
                <article class="cine-hairline-cell">
                    <span class="text-xs font-bold uppercase tracking-wider text-[#465FFF]">Paper Registers &amp; Excel</span>
                    <h3 class="mt-2 text-xl font-bold text-[#0F172A]">Forgotten renewals and hidden dues every single month</h3>
                    <p class="mt-2 text-sm leading-7 text-[#475569]">Paper books hide part-payments, cannot trigger WhatsApp nudges, and force late-night payroll math. Moving your roster onto Atlas takes 10 minutes via CSV upload and a desk Self-Enrollment QR poster.</p>
                </article>
                <article class="cine-hairline-cell">
                    <span class="text-xs font-bold uppercase tracking-wider text-[#465FFF]">Paid Indian CRMs &amp; Trackers</span>
                    <h3 class="mt-2 text-xl font-bold text-[#0F172A]">Paying extra just for biometric sync, phone admin &amp; extra splits</h3>
                    <p class="mt-2 text-sm leading-7 text-[#475569]">Paid CRMs charge ₹18,000–₹36,000/year (+ 18% GST) while routine trackers lock lifters out after 3 splits. Gym Atlas gives owners, coaches, and lifters their dedicated tools for ₹0.</p>
                </article>
            </div>

            <div class="cine-hairline-grid is-4 mt-10 bg-white">
                @foreach (\App\Http\Controllers\Web\Public\PublicSeoHubController::alternatives() as $altItem)
                    <a class="cine-hairline-cell" href="{{ route('public.alternatives.show', $altItem['slug']) }}">
                        <span class="inline-flex h-10 w-10 items-center justify-center rounded-full bg-[#465FFF]/10 text-[#465FFF]"><i class="ti ti-exchange" aria-hidden="true"></i></span>
                        <h3 class="mt-4 text-lg font-bold text-[#0F172A]">{{ $altItem['eyebrow'] }}</h3>
                        <p class="mt-2 text-sm text-[#475569]">{{ $altItem['title'] }}</p>
                        <span class="mt-auto pt-4 text-sm font-semibold text-[#3641F5]">Read detailed guide →</span>
                    </a>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="compare-crm-heading">
        <div class="public-container-wide">
            <div class="max-w-3xl">
                <p class="atlas-section-eyebrow">01 · For gym owners</p>
                <h2 id="compare-crm-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">Gym Atlas (₹0) vs Typical Paid Gym CRMs in India</h2>
                <p class="mt-4 leading-7 text-[#475569]">Typical Indian gym CRMs cost ₹500 to ₹3,000+ per month (+ 18% GST) or take ~1.5% on fee collections, while locking biometrics, payroll, or mobile admin behind higher tiers.</p>
            </div>
            <div class="atlas-compare-wrap mt-8">
                <table class="atlas-compare-table">
                    <thead>
                        <tr>
                            <th>Capability</th>
                            <th class="is-atlas">Gym Atlas</th>
                            <th>Typical Paid Gym CRM</th>
                        </tr>
                    </thead>
                    <tbody>
                        @foreach ($crmComparison as $row)
                            <tr>
                                <td>{{ $row[0] }}</td>
                                <td class="is-atlas"><span class="atlas-compare-win"><i class="ti ti-check" aria-hidden="true"></i> {{ $row[1] }}</span></td>
                                <td>{{ $row[2] }}</td>
                            </tr>
                        @endforeach
                    </tbody>
                </table>
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50 border-t border-[#E2E8F0]" aria-labelledby="compare-tracker-heading">
        <div class="public-container-wide grid gap-12 lg:grid-cols-2">
            <div>
                <p class="atlas-section-eyebrow">02 · For lifters &amp; members</p>
                <h2 id="compare-tracker-heading" class="mt-2 text-2xl font-bold text-[#0F172A] sm:text-3xl">Gym Atlas Member App vs Routine-Capped Trackers</h2>
                <div class="atlas-compare-wrap mt-6">
                    <table class="atlas-compare-table" style="min-width: 32rem;">
                        <thead>
                            <tr>
                                <th>Feature</th>
                                <th class="is-atlas">Gym Atlas</th>
                                <th>Typical Free Tier</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($trackerComparison as $row)
                                <tr>
                                    <td>{{ $row[0] }}</td>
                                    <td class="is-atlas"><span class="atlas-compare-win"><i class="ti ti-check" aria-hidden="true"></i> {{ $row[1] }}</span></td>
                                    <td>{{ $row[2] }}</td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            </div>

            <div>
                <p class="atlas-section-eyebrow">03 · For personal trainers</p>
                <h2 class="mt-2 text-2xl font-bold text-[#0F172A] sm:text-3xl">Gym Atlas Coach vs Paid Coaching Platforms</h2>
                <div class="atlas-compare-wrap mt-6">
                    <table class="atlas-compare-table" style="min-width: 32rem;">
                        <thead>
                            <tr>
                                <th>Feature</th>
                                <th class="is-atlas">Gym Atlas Coach</th>
                                <th>Typical Paid Coach App</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($coachComparison as $row)
                                <tr>
                                    <td>{{ $row[0] }}</td>
                                    <td class="is-atlas"><span class="atlas-compare-win"><i class="ti ti-check" aria-hidden="true"></i> {{ $row[1] }}</span></td>
                                    <td>{{ $row[2] }}</td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            </div>
        </div>
    </section>

    <section class="ops-section bg-white border-t border-[#E2E8F0]" aria-labelledby="honest-fit-heading">
        <div class="public-container grid gap-10 lg:grid-cols-[.85fr_1.15fr]">
            <div>
                <p class="atlas-section-eyebrow">Honest scope check</p>
                <h2 id="honest-fit-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">When another tool might fit you better.</h2>
                <p class="mt-4 leading-7 text-[#475569]">We would rather tell you upfront what Gym Atlas does not do today than surprise you after setup.</p>
            </div>
            <ul class="space-y-4 border-t border-[#E2E8F0] pt-6 lg:border-t-0 lg:pt-0 text-sm leading-7 text-[#475569]">
                <li class="border-b border-[#E2E8F0] pb-4"><strong class="text-[#0F172A]">In-app member checkout / UPI AutoPay:</strong> Gym Atlas tracks collections, pending dues, and PDF invoices recorded by your gym rather than processing member payments inside the app.</li>
                <li class="border-b border-[#E2E8F0] pb-4"><strong class="text-[#0F172A]">Automated GST tax filing:</strong> Invoices record clear membership amounts and receipts; CA/GST tax splitting is handled outside the app.</li>
                <li class="border-b border-[#E2E8F0] pb-4"><strong class="text-[#0F172A]">AI-generated plans or live video calls:</strong> Workout and diet plans are created by real trainers or members, and coaching runs through chat, logs, and in-person sessions.</li>
                <li><strong class="text-[#0F172A]">Public trainer hiring marketplace:</strong> Trainers verify their account to coach their own personal clients or gym-assigned members rather than competing in a public hiring feed.</li>
            </ul>
        </div>
    </section>

    <section class="ops-section bg-slate-50 border-t border-[#E2E8F0]" aria-labelledby="compare-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="atlas-section-eyebrow">Comparison FAQ</p>
                <h2 id="compare-faq-heading" class="mt-2">Questions owners ask before making the switch.</h2>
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
                eyebrow="Start for ₹0"
                title="Try Gym Atlas without subscriptions or contracts."
                copy="Onboard your gym, calculate your savings, or browse public gyms across India."
                primary-label="Onboard your gym free"
                :primary-href="route('public.for-gyms').'#lead-form'"
                secondary-label="Free CRM Savings Calculator"
                :secondary-href="route('public.tools')"
            />
        </div>
    </section>
</x-public.layouts.app>
