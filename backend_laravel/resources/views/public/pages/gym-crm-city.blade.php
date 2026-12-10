@php
    $faqs = [
        [
            'question' => 'Is Gym Atlas CRM really ₹0 for gyms in '.$city['name'].'?',
            'answer' => 'Yes. Gyms, fitness studios, and multi-branch chains in '.$city['name'].' get the full Web CRM, native iOS and Android Gym Atlas Admin app, Coach app, and Member app for ₹0 software cost and 0% cut on membership collections.',
        ],
        [
            'question' => 'Can '.$city['name'].' gyms connect existing eSSL, ZKTeco, or Hikvision biometric machines?',
            'answer' => 'Yes. Gym Atlas includes free native adapters for eSSL (eBioServer New, ADMS, ePushServer, LAN), ZKTeco (PUSH/ADMS), and Hikvision (ISAPI), plus mobile QR check-ins from iOS and Android.',
        ],
        [
            'question' => 'Does Gym Atlas support WhatsApp renewal reminders and INR billing?',
            'answer' => 'Yes. Connect your existing gym WhatsApp Business number through official Meta Embedded Signup, record cash, UPI, or card collections in INR with PDF receipts, track pending dues, and calculate trainer commissions and monthly payroll.',
        ],
        [
            'question' => 'Do '.$city['name'].' gyms also get listed in the public gym directory?',
            'answer' => 'Yes. Approved gyms in '.$city['name'].' get a public listing showing neighborhoods, branches, facilities, timings, trainers, and optional pricing so local members can send trial enquiries straight into your CRM.',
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
            ['@type' => 'ListItem', 'position' => 3, 'name' => $city['name'], 'item' => route('public.gym-crm-city', $city['slug'])],
        ],
    ];
@endphp

<x-public.layouts.app
    :page-title="'Free Gym CRM & Gym Management Software in '.$city['name']"
    :page-description="'Run your gym in '.$city['name'].', '.$city['state'].' for ₹0 with Gym Atlas: Web CRM, iOS & Android Gym Admin app, WhatsApp Business, eSSL/ZKTeco biometrics, PDF invoices, payroll, and rewards.'"
    :schemas="[$faqSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide ops-hero-grid">
            <div>
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">₹0 in {{ $city['name'] }}</span>
                    <span class="atlas-platform-pill">0% Collection Cut</span>
                    <span class="atlas-platform-pill">Web + iOS &amp; Android Admin</span>
                </div>
                <p class="public-eyebrow">Gym Management Software · {{ $city['name'] }}, {{ $city['state'] }}</p>
                <h1 class="ops-title mt-5">Free Gym CRM &amp; Admin App for gyms in {{ $city['name'] }}.</h1>
                <p class="ops-lede mt-6">{{ $city['local_angle'] }} Built for clubs across {{ $city['areas'] }}—with billing, PDF receipts, trainer payroll, WhatsApp reminders, and eSSL/ZKTeco/Hikvision biometrics included for ₹0.</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary">Onboard your {{ $city['name'] }} gym free</a>
                    @if ($publicGymCount > 0)
                        <a href="{{ route('public.gyms.city', $city['slug']) }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Browse {{ $city['name'] }} gyms ({{ $publicGymCount }})</a>
                    @else
                        <a href="{{ route('public.compare') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Compare vs paid CRMs</a>
                    @endif
                </div>
            </div>
            <aside class="ops-window" aria-label="Included in the free {{ $city['name'] }} Gym CRM">
                <div class="ops-window-bar">
                    <div class="ops-window-dots"><i></i><i></i><i></i></div>
                    <span class="ops-window-label">{{ $city['name'] }} · ₹0 Stack</span>
                    <span class="ops-status">Web + iOS + Android</span>
                </div>
                <div class="p-5 sm:p-7 atlas-ui-mockup">
                    <div class="atlas-device-status"><div><strong>Gym Atlas Web CRM + Admin App</strong><small>iOS &amp; Android mobile app for owners &amp; staff</small></div><span class="atlas-device-badge">₹0</span></div>
                    <div class="atlas-device-status"><div><strong>eSSL · ZKTeco · Hikvision + Mobile QR</strong><small>Skip ₹2,000/mo biometric sync charges</small></div><span class="atlas-device-badge">Included</span></div>
                    <div class="atlas-device-status"><div><strong>WhatsApp Business + PDF Receipts</strong><small>Official Meta signup &amp; 0% cut on dues</small></div><span class="atlas-device-badge">Included</span></div>
                    <div class="atlas-device-status"><div><strong>Staff Payroll &amp; Trainer Commissions</strong><small>Monthly payout statements without Excel</small></div><span class="atlas-device-badge">Included</span></div>
                </div>
            </aside>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container-wide">
            <div class="atlas-spoke-grid">
                <a class="atlas-spoke-card" href="{{ route('public.gym-biometric-attendance') }}"><span class="atlas-spoke-icon"><i class="ti ti-fingerprint"></i></span><h3>Biometric &amp; QR Check-Ins</h3><p>Sync eSSL, ZKTeco, or Hikvision terminals and scan member QRs.</p><span class="atlas-spoke-cta">See attendance →</span></a>
                <a class="atlas-spoke-card" href="{{ route('public.gym-whatsapp-automation') }}"><span class="atlas-spoke-icon"><i class="ti ti-brand-whatsapp"></i></span><h3>WhatsApp Reminders</h3><p>Connect your existing Business number via official Meta signup.</p><span class="atlas-spoke-cta">See WhatsApp →</span></a>
                <a class="atlas-spoke-card" href="{{ route('public.gym-billing-and-payroll') }}"><span class="atlas-spoke-icon"><i class="ti ti-receipt"></i></span><h3>Billing, Dues &amp; Payroll</h3><p>PDF invoices, reversible ledger &amp; trainer commissions at 0% cut.</p><span class="atlas-spoke-cta">See finance →</span></a>
                <a class="atlas-spoke-card" href="{{ route('public.tools') }}#crm-savings"><span class="atlas-spoke-icon"><i class="ti ti-calculator"></i></span><h3>CRM Savings Calculator</h3><p>Calculate what your {{ $city['name'] }} branches save every year.</p><span class="atlas-spoke-cta">Calculate savings →</span></a>
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50" aria-labelledby="city-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="public-kicker">{{ $city['name'] }} Gym CRM FAQ</p>
                <h2 id="city-faq-heading" class="mt-4">Questions from gym owners in {{ $city['name'] }}.</h2>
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
        <div class="public-container-wide">
            <p class="public-kicker">Free Gym CRM across India</p>
            <h2 class="mt-2 text-2xl font-bold text-slate-950">Explore other Indian cities</h2>
            <div class="atlas-city-rail mt-5">
                @foreach ($otherCities as $other)
                    <a href="{{ route('public.gym-crm-city', $other['slug']) }}" class="atlas-city-pill">{{ $other['name'] }}</a>
                @endforeach
            </div>
        </div>
    </section>
</x-public.layouts.app>
