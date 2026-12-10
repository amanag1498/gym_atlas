@php
    $supportEmail = $settings['support_email'] ?? null;
    $externalUrl = $settings['terms_url'] ?? null;
    $sections = [
        ['id' => 'public-use', 'title' => 'Public website & discovery use', 'copy' => 'The Gym Atlas website is built for gym discovery, free CRM onboarding, trial enquiries, and shared workout previews. Use across the Web CRM and mobile apps must remain lawful, accurate, and respectful.'],
        ['id' => 'gym-information', 'title' => 'Gym-published profiles & pricing', 'copy' => 'Gyms are responsible for keeping their public listing details accurate, including branch addresses, timings, facilities, pricing visibility, contact numbers, WhatsApp Business connections, and trial availability.'],
        ['id' => 'requests', 'title' => 'Trial enquiries & self-enrollment', 'copy' => 'Submitting a public trial request, event booking, or reception Self-Enrollment QR form sends your details to that gym for review. Acceptance, membership terms, and fee collection happen directly with the gym.'],
        ['id' => 'messaging', 'title' => 'Messaging & community safety', 'copy' => 'Member-trainer chat is strictly for fitness coaching. Harassment, threats, hate speech, sexual or exploitative content, spam, impersonation, unlawful material, or dangerous advice are not allowed.'],
        ['id' => 'safety', 'title' => 'Reports, blocks & enforcement', 'copy' => 'Before sending chat messages, participants accept the in-app messaging rules. Anyone can block or report a conversation at any time. Atlas may review reported chats, restrict messaging, retain evidence needed for safety, suspend accounts, and comply with lawful requests.'],
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Terms of Service', 'item' => route('public.terms')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Terms of Service"
    page-description="Clear rules for using Gym Atlas Web CRM, Gym Atlas Admin, Gym Atlas Coach, Gym Atlas Member app, and public gym discovery."
    :schemas="[$breadcrumbSchema]"
>
    <section class="atlas-document-hero pb-16 pt-36 sm:pb-20 sm:pt-44">
        <div class="public-container relative z-10"><p class="public-kicker">Trust centre / Terms</p><h1 class="mt-5 max-w-4xl text-4xl font-semibold leading-[1] tracking-[-.055em] text-slate-950 sm:text-6xl">Use Atlas accurately, lawfully and with real intent.</h1><p class="mt-6 max-w-2xl text-base leading-8 text-slate-600 sm:text-lg">Clear ground rules for public gym discovery, CRM operations, trial requests, and coaching across Web, iOS, and Android.</p><div class="atlas-document-meta mt-8"><span>Plain-language overview</span><span>5 core rules</span><span>Safety and accountability</span></div></div>
    </section>
    <section class="public-section bg-[#f3f6fa]">
        <div class="public-container atlas-document-layout">
            <aside class="atlas-document-nav"><p class="public-kicker">On this page</p><nav class="mt-4" aria-label="Terms sections"><ul>@foreach ($sections as $section)<li><a href="#{{ $section['id'] }}"><span>0{{ $loop->iteration }}</span>{{ $section['title'] }}</a></li>@endforeach</ul></nav><div class="mt-7 rounded-2xl border border-slate-200 bg-white p-5 text-sm leading-7 text-slate-600"><strong class="block text-slate-950">Simple rule</strong><span class="mt-2 block">Keep gym information honest, respect member privacy, and treat coaching spaces safely.</span></div></aside>
            <article class="atlas-document-paper">
                <header class="atlas-document-intro"><p class="public-kicker">Using Gym Atlas</p><h2 class="mt-4 text-3xl font-semibold tracking-[-.045em] text-slate-950 sm:text-4xl">Clear expectations across discovery, gyms, and coaching.</h2><p class="mt-5 max-w-2xl leading-8 text-slate-600">These terms explain how public listings, trial enquiries, and the Gym Atlas, Coach, and Admin apps work together.</p></header>
                @foreach ($sections as $section)<section id="{{ $section['id'] }}" class="atlas-document-clause"><span class="atlas-document-number">0{{ $loop->iteration }}</span><div><h3>{{ $section['title'] }}</h3><p>{{ $section['copy'] }}</p>@if ($section['id'] === 'safety')<p>Blocking stops new messages between participants until the person who initiated the block removes it. Reported content is reviewed promptly by authorized Atlas or gym personnel.</p>@endif</div></section>@endforeach
                @if ($supportEmail)<div class="atlas-document-callout">Questions about these terms can be raised via <a href="mailto:{{ $supportEmail }}" class="break-all font-semibold text-brand-600">{{ $supportEmail }}</a>.</div>@endif
                @if ($externalUrl)<div class="atlas-document-callout">The configured production terms are also available at <a href="{{ $externalUrl }}" target="_blank" rel="noopener noreferrer" class="break-all font-semibold text-brand-600">{{ $externalUrl }}</a>.</div>@endif
            </article>
        </div>
    </section>
</x-public.layouts.app>
