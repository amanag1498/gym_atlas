@php
    $whatsappNumber = preg_replace('/\D+/', '', (string) config('services.public_whatsapp.number', '+917451008842')) ?: '917451008842';
    $whatsappUrl = 'https://wa.me/'.$whatsappNumber.'?text='.rawurlencode('Hello Atlas, I have a question about Gym Atlas.');

    // Structured list of consumer questions; append new questions here as visibility grows.
    $faqs = [
        // General & Pricing
        [
            'category' => 'general',
            'question' => 'What is Gym Atlas?',
            'answer' => 'Gym Atlas is a free connected fitness platform built by Techybugs for India and worldwide. It combines a Web Gym CRM, a native iOS and Android Gym Admin app, a standalone Workout and Diet Tracker Member app, a Personal Trainer Coach app, and a public gym discovery directory.',
        ],
        [
            'category' => 'general',
            'question' => 'Is Gym Atlas really ₹0, or is there a 7-day trial or hidden cut?',
            'answer' => 'Gym Atlas is permanently ₹0 for the Web CRM and all three mobile apps (Admin, Coach, and Member) on iOS and Android. There is no 7-day expiry, no per-member software charge, and 0% commission on your fee collections.',
        ],
        [
            'category' => 'general',
            'question' => 'Are the Gym Atlas mobile apps available on both iOS and Android?',
            'answer' => 'Yes. Gym Atlas (Member App), Gym Atlas Coach (Trainer App), and Gym Atlas Admin (Owner & Staff App) are all built for both iOS and Android.',
        ],

        // For Gym Owners (CRM & Operations)
        [
            'category' => 'gym',
            'question' => 'How does Gym Atlas compare to paid gym CRMs in India?',
            'answer' => 'Typical paid Indian gym CRMs charge ₹500 to ₹3,000+ per month (+ 18% GST) or take around 1.5% on collections, and many still lack a real owner mobile app or lock biometrics behind high tiers. Gym Atlas includes all 12 CRM modules plus the iOS and Android Admin, Coach, and Member apps for ₹0.',
        ],
        [
            'category' => 'gym',
            'question' => 'Can I run my gym from my iPhone or Android phone using the Admin app?',
            'answer' => 'Yes. Gym Atlas Admin runs on iOS and Android and syncs live with the Web CRM so owners, branch managers, and staff can check 30-day revenue and attendance trends, scan member QRs, collect dues, share PDF invoices, view payroll, and switch branches from mobile.',
        ],
        [
            'category' => 'gym',
            'question' => 'Which fitness businesses can use Gym Atlas CRM?',
            'answer' => 'Gym Atlas works for commercial gyms, strength and powerlifting clubs, CrossFit boxes, personal training studios, yoga and pilates studios, MMA and martial arts academies, and multi-branch fitness chains.',
        ],
        [
            'category' => 'gym',
            'question' => 'How do I migrate from paper registers or Excel spreadsheets?',
            'answer' => 'You can import your existing member list in minutes using CSV bulk upload and put a printed Self-Enrollment QR poster at reception so walk-in and current members enter their own details for staff approval.',
        ],
        [
            'category' => 'gym',
            'question' => 'Which biometric attendance machines and check-in methods are supported?',
            'answer' => 'Gym Atlas supports manual front-desk check-in, mobile QR code scanning (via Gym Atlas Admin and Member apps), and native biometric device adapters for eSSL (eBioServer New, ADMS, ePushServer, LAN), ZKTeco (PUSH/ADMS), and Hikvision (ISAPI), plus attendance correction logs and CSV exports.',
        ],
        [
            'category' => 'gym',
            'question' => 'How does WhatsApp Business integration work, and are there Meta fees?',
            'answer' => 'You connect your existing WhatsApp Business app or a new API number using official Meta Embedded Signup with a revocable token, without pasting manual API keys. Gym Atlas charges ₹0 for the integration; optional paid Meta template messages sent outside Meta free 24-hour customer service windows are billed directly by Meta.',
        ],
        [
            'category' => 'gym',
            'question' => 'Can Gym Atlas manage staff salaries, trainer commissions, and monthly payroll?',
            'answer' => 'Yes. Owners and authorized managers can configure staff salary profiles, set membership commission splits for trainers, generate monthly payroll statements, and track payouts directly inside the CRM and Admin app.',
        ],
        [
            'category' => 'gym',
            'question' => 'How do billing, pending dues, PDF invoices, freezes, and custom fees work?',
            'answer' => 'You can record cash, UPI, or card collections, monitor overdue balances, issue downloadable PDF invoices and receipts, handle plan renewals, freezes, extensions, and approved custom fees, and review every edit on a reversible finance ledger.',
        ],
        [
            'category' => 'gym',
            'question' => 'Does Gym Atlas include member retention tools like rewards and events?',
            'answer' => 'Yes. Gyms can enable member rewards with engagement points, attendance streaks, gym leaderboards, referrals, and perks, as well as publish public events and workshops with QR tickets, capacity limits, and waitlists.',
        ],
        [
            'category' => 'gym',
            'question' => 'Does Atlas support multiple gym branches and staff permissions?',
            'answer' => 'Yes. You can manage multiple branches under one owner account, switch branch scope cleanly, and restrict branch managers, front-desk staff, and trainers by role and permissions.',
        ],
        [
            'category' => 'gym',
            'question' => 'Does my gym get a free public listing to capture trial leads?',
            'answer' => 'Yes. Approved gyms get a public profile on gymatlas.in/gyms showing location, timings, facilities, branches, trainers, and optional pricing. Visitors can send trial or contact requests directly into your CRM inbox.',
        ],

        // For Members & Lifters (Workout & Diet Tracker)
        [
            'category' => 'member',
            'question' => 'Can I use the Member App on iOS and Android without joining a gym?',
            'answer' => 'Yes. The Member App works 100% standalone at ₹0 for personal workouts, Workout Books, diet plans, Food Catalog macros, and body progress tracking without needing any gym membership.',
        ],
        [
            'category' => 'member',
            'question' => 'Is there a cap on how many workout routines I can create for free?',
            'answer' => 'No. Unlike workout apps that cap free accounts at 3 or 4 routines, Gym Atlas lets you save unlimited personal routines alongside curated Workout Books and the Exercise Catalog.',
        ],
        [
            'category' => 'member',
            'question' => 'What workout analytics and sharing features are included?',
            'answer' => 'You can log sets, reps, and weights during sessions, review exercise history, volume trends, and Personal Records (PRs), export workout plans to PDF, or share public web links so others can copy a routine.',
        ],
        [
            'category' => 'member',
            'question' => 'Does the diet tracker work for Indian meals and everyday macros?',
            'answer' => 'Yes. You can build meal-based diet plans with custom meal names, use templates, search the Food Catalog with calories and macros for Indian and general foods, mark meals complete, and track weight, measurements, progress photos, and Android steps.',
        ],
        [
            'category' => 'member',
            'question' => 'What extra features appear if my gym joins Gym Atlas?',
            'answer' => 'When connected to a gym, your membership details, PDF receipts, QR and biometric check-in history, gym rewards, streaks, leaderboards, referrals, event bookings, and direct chat with your assigned trainer appear in the same app without losing your solo workout history.',
        ],
        [
            'category' => 'member',
            'question' => 'Can people find and contact gyms without signing in?',
            'answer' => 'Yes. Public gyms can be searched by city, facilities, trial availability, and open hours on gymatlas.in/gyms without signing in, and visitors can submit trial or enquiry forms directly to the gym.',
        ],

        // For Trainers & Access
        [
            'category' => 'trainer',
            'question' => 'What can trainers do in the Gym Atlas Coach app on iOS and Android?',
            'answer' => 'Trainers get a free iOS and Android workspace to view today’s client queue, check member workout logs and attendance, build reusable workout and diet templates, add custom exercises, track private notes and follow-up tasks, handle trial leads, and chat with clients.',
        ],
        [
            'category' => 'general',
            'question' => 'Does Gym Atlas include free 1RM, macro, and gym CRM savings calculators?',
            'answer' => 'Yes. The free Tools page includes an interactive Gym CRM Annual Savings Calculator, a 1-Rep Max (1RM) and working-set percentage calculator, and an Indian TDEE, calorie, and protein macro calculator with no sign-in required.',
        ],
        [
            'category' => 'gym',
            'question' => 'Can Gym Atlas record partial payments and correct wrong billing entries?',
            'answer' => 'Yes. Reception staff can collect partial payments, track pending dues per member, share downloadable PDF receipts, and fix entry mistakes cleanly using the reversible finance ledger with full audit history.',
        ],
        [
            'category' => 'gym',
            'question' => 'Does Gym Atlas automatically generate GST returns or charge member cards in-app?',
            'answer' => 'No. Gym Atlas records cash, UPI, and card collections made at your gym with 0% commission and generates downloadable PDF receipts, while formal GST tax filing and payment-gateway checkouts stay separate.',
        ],
        [
            'category' => 'member',
            'question' => 'Can I track body measurements, progress photos, and daily steps on mobile?',
            'answer' => 'Yes. Members can log body weight, tape measurements, and private progress photos over time, plus view daily steps, walking distance, and active calories on supported Android devices when permission is granted.',
        ],
        [
            'category' => 'gym',
            'question' => 'How do Self-Enrollment QR posters and Public Event bookings work?',
            'answer' => 'Gyms can print a Self-Enrollment QR poster so walk-ins enter their own details on their phone for quick staff approval, and publish challenges or workshops with shareable booking links, QR tickets, capacity caps, and automatic waitlists.',
        ],
        [
            'category' => 'access',
            'question' => 'Can a trainer coach both gym members and personal clients without mixing data?',
            'answer' => 'Yes. Trainers can use gym-assigned workflows immediately and complete platform verification separately to invite and coach personal clients. Gym-assigned and personal rosters stay strictly isolated.',
        ],
        [
            'category' => 'access',
            'question' => 'How do gyms and trainers get started, and is Atlas a trainer marketplace?',
            'answer' => 'Gyms can submit an onboarding enquiry on the For Gyms page. Trainers can register independently and verify their account before adding personal clients, or join through a gym. Gym Atlas is a coaching workspace rather than a public trainer hiring marketplace.',
        ],

        // Privacy & Account Control
        [
            'category' => 'privacy',
            'question' => 'How is private gym and member data protected?',
            'answer' => 'Only approved public directory fields appear on public gym pages. Operational billing, payroll, attendance, notes, and personal workout records remain protected by authentication, role, permission, gym, and branch boundaries.',
        ],
        [
            'category' => 'privacy',
            'question' => 'How can I ask for my Gym Atlas account to be deleted?',
            'answer' => 'Use the Account Deletion page to submit an account-removal request to support. The team reviews the request, verifies ownership, and handles removal according to the retention schedule in the Privacy Policy.',
        ],
    ];

    $faqStructuredData = [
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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'FAQ', 'item' => route('public.faq')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Frequently Asked Questions"
    page-description="Answers about Gym Atlas free Gym CRM (₹0), iOS & Android Admin, Coach, and Workout Tracker apps, eSSL/ZKTeco/Hikvision biometrics, WhatsApp Business, payroll, rewards, and privacy."
    :schemas="[$breadcrumbSchema]"
>
    <x-slot:head><script type="application/ld+json">{!! json_encode($faqStructuredData, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) !!}</script></x-slot:head>
    <section class="atlas-help-hero pb-20 pt-36 sm:pb-24 sm:pt-44">
        <div class="public-container relative z-10">
            <div class="max-w-4xl"><p class="public-kicker">Atlas knowledge desk</p><h1 class="mt-5 text-4xl font-semibold leading-[.98] tracking-[-.055em] text-slate-950 sm:text-6xl lg:text-7xl">Understand Atlas before choosing your next step.</h1><p class="mt-6 max-w-2xl text-base leading-8 text-slate-600 sm:text-lg">Direct answers for gym owners, lifters, and personal trainers covering ₹0 pricing, iOS and Android apps, biometrics, WhatsApp Business, payroll, workout tracking, and privacy.</p></div>
            <label class="atlas-help-search" for="faq-search"><i class="ti ti-search text-xl text-brand-600" aria-hidden="true"></i><span class="sr-only">Search Atlas questions</span><input id="faq-search" type="search" placeholder="Search questions (e.g. biometric, ₹0, WhatsApp, payroll, workout)" autocomplete="off" data-faq-search><kbd data-faq-count>{{ count($faqs) }} answers</kbd></label>
        </div>
    </section>

    <section class="border-y border-slate-200 bg-white py-5"><div class="public-container"><div class="atlas-topic-rail" role="group" aria-label="Filter FAQ topics"><button type="button" data-faq-filter="all" aria-pressed="true">All questions</button><button type="button" data-faq-filter="gym" aria-pressed="false">For gyms (CRM)</button><button type="button" data-faq-filter="member" aria-pressed="false">Workout tracker &amp; members</button><button type="button" data-faq-filter="trainer" aria-pressed="false">For trainers</button><button type="button" data-faq-filter="access" aria-pressed="false">Access &amp; scopes</button><button type="button" data-faq-filter="privacy" aria-pressed="false">Privacy &amp; safety</button></div></div></section>

    <section id="questions" class="public-section scroll-mt-24 bg-slate-50">
        <div class="public-container grid gap-12 lg:grid-cols-[.32fr_.68fr]">
            <aside class="lg:sticky lg:top-28 lg:self-start"><p class="public-kicker">Knowledge hub</p><h2 class="mt-4 text-3xl font-semibold tracking-[-.04em] text-slate-950">Plain answers, ₹0 across Web, iOS &amp; Android.</h2><p class="mt-5 leading-8 text-slate-600">Have a question not listed here? Ask our team directly on WhatsApp or via the enquiry form, and we keep expanding this FAQ as gyms and lifters ask new questions.</p><div class="mt-7 grid gap-3"><a href="{{ $whatsappUrl }}" target="_blank" rel="noopener noreferrer" class="public-button justify-center bg-[#25D366] text-white hover:bg-[#1fbd59]">Ask on WhatsApp</a><a href="{{ route('public.contact') }}" class="inline-flex items-center justify-center gap-2 font-semibold text-brand-600">Send a detailed enquiry <span aria-hidden="true">→</span></a></div></aside>
            <div class="atlas-faq-ledger rounded-[1.5rem] border border-slate-200 bg-white px-5 shadow-[0_28px_80px_rgba(15,23,42,.07)] sm:px-8">
                @foreach ($faqs as $faq)<details data-faq-item data-faq-category="{{ $faq['category'] }}" data-faq-text="{{ Str::lower($faq['question'].' '.$faq['answer']) }}"><summary><span>{{ $faq['question'] }}</span></summary><p class="atlas-faq-answer">{{ $faq['answer'] }}</p></details>@endforeach
                <div class="atlas-faq-empty" data-faq-empty hidden role="status"><i class="ti ti-search" aria-hidden="true"></i><strong>No matching answer yet.</strong><span>Try a broader phrase or ask us directly on WhatsApp.</span></div>
            </div>
        </div>
    </section>

    <section class="bg-slate-950 py-16 text-white"><div class="public-container grid items-center gap-6 md:grid-cols-[1fr_auto]"><div><p class="text-sm font-bold uppercase tracking-[.16em] text-cyan-300">Need a human answer?</p><h2 class="mt-3 text-3xl font-semibold tracking-[-.04em] text-white">Ask our team about your gym, trainer, or member setup.</h2><p class="mt-3 text-sm text-slate-400">WhatsApp Atlas at +91 74510 08842 or send a structured enquiry.</p></div><div class="flex flex-col gap-3 sm:flex-row"><a href="{{ $whatsappUrl }}" target="_blank" rel="noopener noreferrer" class="public-button bg-[#25D366] text-white hover:bg-[#1fbd59]">WhatsApp Atlas</a><a href="{{ route('public.contact') }}" class="public-button public-button-primary">Contact Atlas</a></div></div></section>
</x-public.layouts.app>
