@php
    $adapters = [
        ['eSSL eBioServer New (Recommended)', 'Connect your public HTTPS eBioServer New Webservice endpoint and Atlas webhook. Gym Atlas creates the device user automatically and sends fingerprint or face capture prompts to the terminal beside the member.', 'Auto-provision + capture'],
        ['eSSL ADMS / ePushServer / LAN', 'Works with direct ADMS push, ePushServer / Gym Atlas Connector, and LAN / SDK bridge setups so existing eSSL biometric terminals at Indian gyms plug right into your member roster.', 'Direct push & LAN'],
        ['ZKTeco PUSH / ADMS', 'Sync member check-ins directly from ZKTeco PUSH and ADMS attendance machines into daily attendance logs without exporting USB pen-drive files.', 'ZKTeco PUSH / ADMS'],
        ['Hikvision ISAPI Connector', 'Receive biometric punch events from supported Hikvision face and fingerprint terminals into the exact same live member attendance timeline.', 'Hikvision ISAPI'],
        ['Mobile QR Code Check-In', 'Zero extra hardware needed. Reception staff scan member QR codes using the Gym Atlas Admin app on iOS or Android in under a second.', 'Included on iOS & Android'],
        ['Manual Check-In & Correction Review', 'Mark members in manually during power cuts or forgotten scans, review attendance corrections with audit logs, and export attendance CSVs anytime.', 'Audit-logged & CSV ready'],
    ];

    $comparisonRows = [
        ['Monthly software fee', '₹0 (included in Free Gym CRM)', '₹1,500 – ₹3,000/month (+ GST) for biometric tiers'],
        ['eSSL, ZKTeco & Hikvision adapters', 'Included free out of the box', 'Often charged as an extra hardware-sync add-on'],
        ['Mobile QR check-in (iOS & Android)', 'Included free on Admin & Member apps', 'Extra app fee or web-only check-in'],
        ['Manual check-in + correction audit', 'Included with full staff audit log', 'Basic mark-in with limited correction tracking'],
        ['Connection to rewards & streaks', 'Check-ins update member streaks & leaderboard automatically', 'Not connected to member loyalty'],
    ];

    $faqs = [
        [
            'question' => 'Which biometric machines work with Gym Atlas?',
            'answer' => 'Gym Atlas ships native adapters for eSSL (eBioServer New, ADMS, ePushServer, and LAN), ZKTeco (PUSH and ADMS), and Hikvision (ISAPI), alongside mobile QR scanning and manual front-desk check-in.',
        ],
        [
            'question' => 'Do I have to pay extra for biometric sync in Gym Atlas?',
            'answer' => 'No. Biometric device sync, QR attendance scanning, and manual check-ins are all included for ₹0 inside the Gym Atlas CRM and Admin app.',
        ],
        [
            'question' => 'Can I start with QR attendance first and connect a biometric machine later?',
            'answer' => 'Yes. Many gyms start on day one using the mobile QR scanner in the Gym Atlas Admin app on iOS and Android, then link their eSSL, ZKTeco, or Hikvision device later without changing member records.',
        ],
        [
            'question' => 'Does eSSL eBioServer New enroll members automatically on the machine?',
            'answer' => 'Yes. Once your eBioServer New Webservice endpoint and Atlas webhook are connected, Gym Atlas creates the member on the terminal and triggers the fingerprint or face capture prompt while the member stands at the device.',
        ],
        [
            'question' => 'What happens if the internet drops or a member forgets to scan?',
            'answer' => 'Front-desk staff can mark attendance manually or submit an attendance correction for review. Every correction keeps an audit log showing who updated the entry and why.',
        ],
        [
            'question' => 'Does attendance connect to trainer views and member rewards?',
            'answer' => 'Yes. Every check-in updates daily branch totals, lets assigned trainers see how consistently a client is showing up, and feeds member attendance streaks and gym leaderboards when rewards are enabled.',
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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Biometric & QR Attendance', 'item' => route('public.gym-biometric-attendance')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Gym Biometric & QR Attendance Software India (eSSL, ZKTeco, Hikvision)"
    page-description="Free gym biometric and QR attendance software in India for ₹0. Connect eSSL eBioServer New, ADMS, ZKTeco, and Hikvision devices or scan member QRs from the iOS & Android Admin app."
    :schemas="[$faqSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide ops-hero-grid">
            <div>
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">₹0 Biometric Sync</span>
                    <span class="atlas-platform-pill">eSSL · ZKTeco · Hikvision</span>
                    <span class="atlas-platform-pill">Mobile QR + Manual</span>
                </div>
                <p class="public-eyebrow">Gym attendance for India</p>
                <h1 class="ops-title mt-5">Stop paying ₹2,000/month just to sync your biometric machine.</h1>
                <p class="ops-lede mt-6">Most Indian gym CRMs lock eSSL, ZKTeco, and Hikvision attendance behind expensive monthly tiers. Gym Atlas connects your biometric machines, mobile QR check-ins, and manual desk logs for ₹0.</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary">Connect your gym free</a>
                    <a href="{{ route('public.free-gym-crm') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">See full Free CRM</a>
                </div>
            </div>
            <aside class="ops-window" aria-label="Supported attendance adapters in Gym Atlas">
                <div class="ops-window-bar">
                    <div class="ops-window-dots"><i></i><i></i><i></i></div>
                    <span class="ops-window-label">Attendance Control Room</span>
                    <span class="ops-status">Live Sync · ₹0</span>
                </div>
                <div class="p-5 sm:p-7 atlas-ui-mockup">
                    <div class="atlas-device-status">
                        <div><strong>eSSL eBioServer New / ADMS / LAN</strong><small>Auto user creation + fingerprint &amp; face prompt</small></div>
                        <span class="atlas-device-badge">Supported</span>
                    </div>
                    <div class="atlas-device-status">
                        <div><strong>ZKTeco PUSH / ADMS Terminals</strong><small>Direct punch sync into daily member logs</small></div>
                        <span class="atlas-device-badge">Supported</span>
                    </div>
                    <div class="atlas-device-status">
                        <div><strong>Hikvision ISAPI Connector</strong><small>Face &amp; biometric punch stream into CRM</small></div>
                        <span class="atlas-device-badge">Supported</span>
                    </div>
                    <div class="atlas-device-status">
                        <div><strong>Mobile QR + Front-Desk Manual</strong><small>Scan from Gym Atlas Admin on iOS &amp; Android</small></div>
                        <span class="atlas-device-badge">₹0 Hardware</span>
                    </div>
                </div>
            </aside>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="morning-rush-heading">
        <div class="public-container-wide">
            <div class="max-w-3xl">
                <p class="public-kicker">How it works at 7:00 AM</p>
                <h2 id="morning-rush-heading" class="mt-3 text-3xl font-semibold tracking-[-.035em] text-slate-950 sm:text-4xl">Built for the morning and evening gym rush.</h2>
                <p class="mt-4 leading-7 text-slate-600">When 60 members walk in between 6:30 AM and 8:00 AM, reception cannot stop to copy registers or pull USB logs from a wall machine.</p>
            </div>
            <div class="atlas-scenario-grid mt-8">
                <article class="atlas-scenario-card">
                    <span class="atlas-scenario-tag">01 · Wall Biometric Terminal</span>
                    <h3>Member punches at your eSSL, ZKTeco, or Hikvision device</h3>
                    <p>The punch arrives straight in your CRM and Admin mobile app within seconds, keeping a live list of who checked in across every branch without manual pen-drive exports.</p>
                </article>
                <article class="atlas-scenario-card">
                    <span class="atlas-scenario-tag">02 · Zero-Hardware QR Option</span>
                    <h3>Or scan a member QR right from iOS or Android</h3>
                    <p>If your gym does not own a biometric terminal yet, members show their QR in the Gym Atlas app and your front desk scans it on Gym Atlas Admin for ₹0 hardware cost.</p>
                </article>
                <article class="atlas-scenario-card">
                    <span class="atlas-scenario-tag">03 · Instant Expiry &amp; Dues Context</span>
                    <h3>Spot expiring plans &amp; dues before renewals slip</h3>
                    <p>Check-in records sit right alongside active plan end dates and pending dues, so staff never miss an overdue renewal at the desk.</p>
                </article>
                <article class="atlas-scenario-card">
                    <span class="atlas-scenario-tag">04 · Streaks &amp; Coach Visibility</span>
                    <h3>Attendance feeds streaks, rewards &amp; trainer follow-ups</h3>
                    <p>Every valid check-in updates the member's attendance streak, contributes to leaderboard points, and lets trainers see if an assigned client stopped showing up.</p>
                </article>
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50" aria-labelledby="adapters-heading">
        <div class="public-container-wide">
            <div class="grid gap-8 lg:grid-cols-[.75fr_1.25fr] lg:items-end">
                <div class="public-section-heading">
                    <p class="public-kicker">All supported setups</p>
                    <h2 id="adapters-heading" class="mt-4">Every attendance adapter built into Gym Atlas.</h2>
                </div>
                <p class="max-w-2xl leading-8 text-slate-600 lg:justify-self-end">Whether you already have an eSSL wall unit or run a studio with zero hardware, all six workflows live inside the same free CRM.</p>
            </div>
            <div class="ops-index mt-12">
                @foreach ($adapters as $adapter)
                    <article class="ops-module">
                        <span class="ops-module-number">{{ str_pad((string) $loop->iteration, 2, '0', STR_PAD_LEFT) }}</span>
                        <h3>{{ $adapter[0] }}</h3>
                        <p>{{ $adapter[1] }}</p>
                        <div class="ops-tags"><span>{{ $adapter[2] }}</span></div>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="bio-compare-heading">
        <div class="public-container">
            <h2 id="bio-compare-heading" class="text-3xl font-semibold tracking-[-.035em] text-slate-950 sm:text-4xl">Biometric attendance: Gym Atlas vs paid Indian CRMs</h2>
            <div class="atlas-compare-wrap mt-8">
                <table class="atlas-compare-table">
                    <thead>
                        <tr><th>Feature</th><th class="is-atlas">Gym Atlas</th><th>Typical Paid CRM</th></tr>
                    </thead>
                    <tbody>
                        @foreach ($comparisonRows as $row)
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

    <section class="ops-section bg-slate-50" aria-labelledby="bio-faq-heading">
        <div class="public-container">
            <div class="public-section-heading">
                <p class="public-kicker">Biometric FAQ</p>
                <h2 id="bio-faq-heading" class="mt-4">Questions gym owners ask about attendance.</h2>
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
                eyebrow="₹0 Biometric & QR Software"
                title="Connect your gym attendance without monthly software fees."
                copy="Onboard your gym in minutes, link eSSL/ZKTeco/Hikvision or start with mobile QR right away."
                primary-label="Onboard your gym free"
                :primary-href="route('public.for-gyms').'#lead-form'"
                secondary-label="Explore WhatsApp Automation"
                :secondary-href="route('public.gym-whatsapp-automation')"
            />
        </div>
    </section>
</x-public.layouts.app>
