@php
    $whatsappNumber = preg_replace('/\D+/', '', (string) config('services.public_whatsapp.number', '917451008842'));
    $whatsappHref = 'https://wa.me/'.$whatsappNumber.'?text='.urlencode('Hello Atlas, I would like help getting started on the free platform.');
    $paths = [
        [
            'Member · ₹0',
            'Use the Member App independently',
            'Track unlimited workouts, follow Workout Books, log Indian home food macros, and watch PRs climb—then connect a gym later whenever you want.',
            ['₹0 forever with no routine limits', 'iOS & Android app included', 'Optional gym connection, receipts & rewards'],
            route('public.contact', ['inquiry_type' => 'user']),
            false,
        ],
        [
            'Gym Operator · ₹0',
            'Full Web CRM + iOS & Android Admin App',
            'Run your gym, studio, or multi-branch chain at ₹0 software cost and 0% cut on collections—billing, PDF receipts, payroll, WhatsApp, biometrics & rewards.',
            ['₹0 software cost · 0% collection cut', 'Web CRM + iOS & Android Admin app', 'eSSL/ZKTeco/Hikvision biometrics, payroll & WhatsApp'],
            route('public.for-gyms').'#lead-form',
            true,
        ],
        [
            'Trainer · ₹0',
            'Coach independently after verification',
            'Use Gym Atlas Coach on iOS and Android for ₹0. Atlas verifies independent trainer accounts before independent coaching access is enabled to add members and manage their plans.',
            ['₹0 forever with no client-count fee', 'iOS & Android Coach app included', 'Separate gym-assigned & personal scopes'],
            route('public.for-trainers').'#trainer-access',
            false,
        ],
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Pricing', 'item' => route('public.pricing')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Pricing: ₹0 Free Gym CRM, Admin App, Coach & Member Apps"
    page-description="Every Gym Atlas product is ₹0 free of cost: Web Gym CRM, iOS & Android Gym Admin app, Workout & Diet Tracker app, and Coach Trainer app, with 0% cut on gym collections."
    :schemas="[$breadcrumbSchema]"
>
    {{-- Apple Minimalist Monumental ₹0 Hero --}}
    <section class="cine-hero-light border-b border-[#E2E8F0]">
        <div class="public-container-wide">
            <div class="cine-center-head">
                <span class="atlas-section-eyebrow">Pricing · Zero Subscription · Zero Commission</span>
                <div class="mt-4 text-7xl font-extrabold tracking-[-0.04em] text-[#465FFF] sm:text-8xl" aria-hidden="true">₹0</div>
                <h1 class="cine-display cine-display-light mt-2">₹0 software. Zero cuts. Keep every rupee your gym earns.</h1>
                <p class="cine-lead cine-lead-light">No monthly invoice, no per-member tax, no 7-day trial lockout, and 0% commission on cash or UPI collections. Use the Web CRM and native iOS &amp; Android Admin, Coach, and Member apps completely free.</p>
                <div class="cine-actions">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary cine-btn-pill">Onboard your gym free <span aria-hidden="true">→</span></a>
                    <a href="{{ $whatsappHref }}" target="_blank" rel="noopener noreferrer" class="public-button public-button-secondary cine-btn-pill">Ask on WhatsApp</a>
                    <a href="#pricing-paths" class="public-button public-button-secondary cine-btn-pill">See what is included</a>
                </div>
            </div>

            <div class="cine-hairline-grid is-4 mt-14">
                <div class="cine-hairline-cell"><i class="ti ti-device-laptop text-xl text-[#465FFF]" aria-hidden="true"></i><strong class="mt-3 text-base font-bold text-[#0F172A]">Web Gym CRM</strong><span class="mt-1 text-sm text-[#64748B]">₹0 · All 12 modules</span></div>
                <div class="cine-hairline-cell"><i class="ti ti-device-mobile text-xl text-[#465FFF]" aria-hidden="true"></i><strong class="mt-3 text-base font-bold text-[#0F172A]">Admin, Coach &amp; Member</strong><span class="mt-1 text-sm text-[#64748B]">₹0 · iOS &amp; Android</span></div>
                <div class="cine-hairline-cell"><i class="ti ti-percentage text-xl text-[#465FFF]" aria-hidden="true"></i><strong class="mt-3 text-base font-bold text-[#0F172A]">Collection Fee Cut</strong><span class="mt-1 text-sm text-[#64748B]">0% · Direct gym receipts</span></div>
                <div class="cine-hairline-cell"><i class="ti ti-brand-whatsapp text-xl text-[#465FFF]" aria-hidden="true"></i><strong class="mt-3 text-base font-bold text-[#0F172A]">Meta WhatsApp API</strong><span class="mt-1 text-sm text-[#64748B]">Billed only by Meta if used</span></div>
            </div>
        </div>
    </section>

    <section id="pricing-paths" class="ops-section bg-slate-50 border-b border-[#E2E8F0]" aria-labelledby="pricing-audiences-heading">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
                <div>
                    <p class="atlas-section-eyebrow">Every role free</p>
                    <h2 id="pricing-audiences-heading" class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-5xl">₹0 for members, coaches, and gym owners.</h2>
                </div>
                <p class="max-w-2xl leading-8 text-[#475569] lg:justify-self-end">Member and Trainer Apps work with or without a gym connection. Independent Trainer coaching tools require account verification before member and plan management is enabled.</p>
            </div>
            <div class="mt-10 grid gap-5 lg:grid-cols-3">
                @foreach ($paths as $path)
                    <article class="ops-price-path" @if($path[5]) data-featured @endif>
                        <div class="flex items-center justify-between gap-3">
                            <span class="text-xs font-bold uppercase tracking-[0.12em] {{ $path[5] ? 'text-[#9cb9ff]' : 'text-[#465FFF]' }}">{{ $path[0] }}</span>
                            @if($path[5])<span class="rounded-full bg-[#465FFF] px-3 py-1 text-[0.68rem] font-bold uppercase tracking-wider text-white">Gym CRM + Admin App</span>@endif
                        </div>
                        <h3 class="mt-5 text-2xl font-bold tracking-tight">{{ $path[1] }}</h3>
                        <p class="mt-4 min-h-[5.2rem] text-sm leading-7 {{ $path[5] ? 'text-slate-300' : 'text-[#475569]' }}">{{ $path[2] }}</p>
                        <div class="ops-price-rule"></div>
                        <div class="space-y-3">
                            @foreach ($path[3] as $item)<p class="ops-check">{{ $item }}</p>@endforeach
                        </div>
                        <a href="{{ $path[4] }}" class="atlas-inline-action mt-7 gap-2 text-sm font-bold {{ $path[5] ? 'text-[#9cb9ff]' : 'text-[#465FFF]' }}">Get started free <i class="ti ti-arrow-right"></i></a>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="cine-hero-dark" aria-labelledby="pricing-calc-heading">
        <div class="public-container-wide grid gap-12 lg:grid-cols-[1fr_1.15fr] lg:items-center">
            <div>
                <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">See the real savings</span>
                <h2 id="pricing-calc-heading" class="mt-3 text-3xl font-bold leading-tight text-white sm:text-5xl">How much does ₹0 leave inside your gym every year?</h2>
                <p class="mt-4 text-base leading-7 text-slate-300">Slide your branches and current monthly CRM fee (+ 18% GST) to see what stays in your business.</p>
                <div class="mt-8 border-t border-white/15 pt-6">
                    <span class="text-xs font-bold uppercase tracking-[0.08em] text-[#9cb9ff]">Estimated annual savings (incl. 18% GST)</span>
                    <div id="pr-annual-savings" class="mt-2 text-5xl font-extrabold tracking-tight text-white sm:text-6xl">₹21,240 / yr</div>
                    <p class="mt-2 text-sm text-slate-300">Plus ₹0 for your iOS &amp; Android Admin, Coach, and Member apps.</p>
                    <div class="mt-6">
                        <a href="{{ route('public.tools') }}" class="public-button public-button-primary cine-btn-pill">Open all free calculators <span aria-hidden="true">→</span></a>
                    </div>
                </div>
            </div>
            <div class="rounded-3xl bg-white p-6 text-[#0F172A] sm:p-8 space-y-6">
                <label class="atlas-calc-field">
                    <span class="atlas-calc-field-head"><span>Branches</span><output id="pr-branches-out">1 branch</output></span>
                    <input id="pr-branches" class="atlas-calc-range" type="range" min="1" max="15" value="1">
                </label>
                <label class="atlas-calc-field">
                    <span class="atlas-calc-field-head"><span>Monthly CRM fee per branch (₹)</span><output id="pr-fee-out">₹1,500 / mo</output></span>
                    <input id="pr-fee" class="atlas-calc-range" type="range" min="500" max="5000" step="100" value="1500">
                </label>
            </div>
        </div>
    </section>

    <section class="ops-section bg-white border-t border-[#E2E8F0]">
        <div class="public-container-wide grid gap-10 lg:grid-cols-[.7fr_1.3fr]">
            <div>
                <p class="atlas-section-eyebrow">Third-party clarity</p>
                <h2 class="mt-2 text-3xl font-bold text-[#0F172A] sm:text-4xl">No surprise invoices six months in.</h2>
                <p class="mt-5 leading-8 text-[#475569]">Gym Atlas software is free. Optional external services are paid only to the third-party provider if you decide to use them.</p>
            </div>
            <ol class="ops-timeline mt-0">
                @foreach ([
                    ['All 4 Gym Atlas surfaces are ₹0','Web Gym CRM, iOS & Android Admin app, iOS & Android Coach app, and iOS & Android Member Workout Tracker cost ₹0.'],
                    ['Zero commission on fee collections','You collect cash, UPI, or card directly at your gym and record receipts inside Atlas with 0% platform cut.'],
                    ['Meta WhatsApp Cloud API note','Connecting WhatsApp Business via Meta Embedded Signup is free in Atlas; paid template messages outside Meta free 24-hour windows are billed directly by Meta.'],
                    ['Optional biometric hardware','QR and manual check-ins need no hardware. If you connect an eSSL, ZKTeco, or Hikvision device, you buy the hardware from your preferred vendor.'],
                ] as $step)
                    <li class="ops-timeline-step"><span class="ops-timeline-dot">{{ str_pad($loop->iteration,2,'0',STR_PAD_LEFT) }}</span><div><h3>{{ $step[0] }}</h3><p>{{ $step[1] }}</p></div></li>
                @endforeach
            </ol>
        </div>
    </section>

    <section class="public-section-compact bg-white border-t border-[#E2E8F0]">
        <div class="public-container">
            <x-public.cta-section
                eyebrow="Start at ₹0"
                title="See how Gym Atlas stacks up against paid software."
                copy="Read our side-by-side comparison or contact our team to onboard your gym or verify your trainer account."
                primary-label="Compare vs paid CRMs"
                :primary-href="route('public.compare')"
                secondary-label="Contact Atlas"
                :secondary-href="route('public.contact')"
            />
        </div>
    </section>

    <script>
        document.addEventListener('DOMContentLoaded', function () {
            const b = document.getElementById('pr-branches');
            const f = document.getElementById('pr-fee');
            if (!b || !f) return;
            const fmt = (n) => '₹' + Math.round(n).toLocaleString('en-IN');
            const update = () => {
                const bv = Number(b.value || 1), fv = Number(f.value || 0);
                document.getElementById('pr-branches-out').textContent = bv + (bv === 1 ? ' branch' : ' branches');
                document.getElementById('pr-fee-out').textContent = fmt(fv) + ' / mo';
                document.getElementById('pr-annual-savings').textContent = fmt(fv * bv * 12 * 1.18) + ' / yr';
            };
            [b, f].forEach((el) => el.addEventListener('input', update));
            update();
        });
    </script>
</x-public.layouts.app>
