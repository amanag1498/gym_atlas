@php
    $features = [
        ['Official Meta Embedded Signup', 'Connect directly with Meta in a few clicks inside Gym Atlas. You authorize a revocable token instead of copying fragile API keys or relying on unofficial browser extensions that risk number bans.', 'Zero raw API keys'],
        ['Keep your existing Business number', 'Already using the WhatsApp Business app at your reception desk? Meta Embedded Signup lets you keep your existing gym number or connect a dedicated Cloud API number.', 'Keep your number'],
        ['Consent & WhatsApp onboarding links', 'Capture member WhatsApp opt-in consent cleanly and use structured WhatsApp onboarding links so member records stay verified and compliant.', 'Opt-in tracked'],
        ['Renewal, dues & trial reminders', 'Send timely membership expiry reminders, payment follow-ups, and trial visit updates using approved message templates and scheduled reminder campaigns.', 'Automated campaigns'],
        ['Gym announcements & broadcast updates', 'Reach active members about holiday closures, new equipment, schedule shifts, or weekend gym events without maintaining messy manual broadcast lists.', 'Branch-targeted'],
        ['₹0 software fee from Gym Atlas', 'Gym Atlas charges ₹0 to connect and run WhatsApp Business inside the CRM. You pay only if you send paid Meta template conversations outside Meta free 24-hour customer service windows.', '0% Atlas markup'],
    ];

    $faqs = [
        [
            'question' => 'Can I keep my existing gym WhatsApp Business phone number?',
            'answer' => 'Yes. Gym Atlas uses official Meta Embedded Signup, which supports onboarding with your existing WhatsApp Business app number as well as connecting a new WhatsApp Cloud API number.',
        ],
        [
            'question' => 'Does Gym Atlas charge per WhatsApp message or mark up Meta rates?',
            'answer' => 'No. Gym Atlas charges ₹0 for the WhatsApp Business integration with zero markup. Any paid conversation templates sent outside Meta free 24-hour customer service windows are billed directly by Meta on your Meta Business account.',
        ],
        [
            'question' => 'Why is official Meta signup safer than unofficial WhatsApp Chrome extensions?',
            'answer' => 'Unofficial WhatsApp automation scripts violate WhatsApp terms and frequently get gym phone numbers banned. Official Meta Embedded Signup uses authorized, revocable tokens from Meta so your number stays protected.',
        ],
        [
            'question' => 'What kinds of gym messages can we manage through Atlas?',
            'answer' => 'Gyms manage onboarding flows, membership renewal reminders, pending dues follow-ups, holiday closure notices, event updates, and member campaigns with explicit consent tracking.',
        ],
        [
            'question' => 'Do I need to manually copy and paste Meta API keys?',
            'answer' => 'No. You sign in through the guided Meta Embedded Signup window inside Gym Atlas, and Atlas stores a revocable access token automatically.',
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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'WhatsApp Automation', 'item' => route('public.gym-whatsapp-automation')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="WhatsApp Business Automation for Gyms in India (Official Meta)"
    page-description="Connect your gym's WhatsApp Business number via official Meta Embedded Signup for ₹0 software fee. Send renewal reminders, payment follow-ups, and campaigns safely without risking number bans."
    :schemas="[$faqSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide ops-hero-grid">
            <div>
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">Official Meta Embedded Signup</span>
                    <span class="atlas-platform-pill">₹0 Atlas Markup</span>
                    <span class="atlas-platform-pill">Keep Existing Number</span>
                </div>
                <p class="public-eyebrow">WhatsApp Business for Gyms</p>
                <h1 class="ops-title mt-5">Official WhatsApp reminders without risking your gym number.</h1>
                <p class="ops-lede mt-6">In India, members read WhatsApp far faster than email. Connect your existing WhatsApp Business app through Meta Embedded Signup in minutes, charge ₹0 software fee, and stay ahead of renewals and dues.</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary">Onboard your gym free</a>
                    <a href="{{ route('public.gym-billing-and-payroll') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Billing &amp; Payroll</a>
                </div>
            </div>
            <aside class="ops-window" aria-label="Sample WhatsApp renewal reminder flow in Gym Atlas">
                <div class="ops-window-bar">
                    <div class="ops-window-dots"><i></i><i></i><i></i></div>
                    <span class="ops-window-label">WhatsApp Business · Meta Connected</span>
                    <span class="ops-status">Consent verified</span>
                </div>
                <div class="p-5 sm:p-7 atlas-ui-mockup">
                    <div class="atlas-wa-bubble">
                        <div class="atlas-wa-bubble-meta"><span><i class="ti ti-brand-whatsapp mr-1"></i> IronCore Gym · Official Template</span><span>10:15 AM</span></div>
                        <p>Hi Aarav, your 3-Month Strength Plan expires in 4 days (13 Dec). Visit the front desk or reply here to renew and keep your 22-day attendance streak going.</p>
                    </div>
                    <div class="atlas-wa-bubble" style="background: rgba(15, 23, 42, 0.72); border-color: rgba(148, 163, 184, 0.25);">
                        <div class="atlas-wa-bubble-meta" style="color: #93c5fd;"><span><i class="ti ti-shield-check mr-1"></i> Revocable Meta Connection</span><span>₹0 Atlas Fee</span></div>
                        <p>Member consent recorded. Zero unofficial browser plugins. Works with your current WhatsApp Business app or a new Cloud API number.</p>
                    </div>
                </div>
            </aside>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="wa-why-heading">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
                <div class="public-section-heading">
                    <p class="public-kicker">Official &amp; safe</p>
                    <h2 id="wa-why-heading" class="mt-4">Why Meta Embedded Signup beats bulk spam tools.</h2>
                </div>
                <p class="max-w-2xl leading-8 text-slate-600 lg:justify-self-end">Many cheap gym CRMs push risky browser automation scripts that get your reception number blocked. Gym Atlas connects officially through Meta so you stay compliant and keep your number.</p>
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

    <section class="ops-section bg-slate-50" aria-labelledby="wa-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="public-kicker">WhatsApp FAQ</p>
                <h2 id="wa-faq-heading" class="mt-4">Common questions from gym owners.</h2>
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
                eyebrow="₹0 CRM Integration"
                title="Connect WhatsApp Business cleanly on Gym Atlas."
                copy="Start with ₹0 software fee and pair WhatsApp reminders with billing, attendance, and trial follow-up."
                primary-label="Onboard your gym free"
                :primary-href="route('public.for-gyms').'#lead-form'"
                secondary-label="Calculate annual savings"
                :secondary-href="route('public.tools')"
            />
        </div>
    </section>
</x-public.layouts.app>
