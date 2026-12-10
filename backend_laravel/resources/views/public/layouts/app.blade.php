@props([
    'pageTitle' => null,
    'pageDescription' => null,
    'canonical' => null,
    'socialImage' => null,
    'socialImageAlt' => 'Gym Atlas free gym CRM, gym admin app and workout tracker',
    'robots' => 'index, follow',
    'schemas' => [],
])

@php
    $siteName = 'Gym Atlas';
    $defaultDescription = 'Free Gym CRM, Gym Admin mobile app (iOS & Android), free Workout & Diet Tracker app, and Personal Trainer Coach app for Indian gyms and fitness teams worldwide.';
    $resolvedTitle = filled($pageTitle) ? trim($pageTitle).' | '.$siteName : $siteName.' | Free Gym CRM, Admin App & Workout Tracker';
    $resolvedDescription = filled($pageDescription) ? trim($pageDescription) : $defaultDescription;
    $resolvedCanonical = $canonical ?: request()->url();
    $resolvedSocialImage = $socialImage ?: asset('images/public-site/social/atlas-platform-social.jpg');
    $resolvedSocialImageAlt = filled($socialImageAlt) ? trim($socialImageAlt) : 'Gym Atlas free gym CRM, gym admin app and workout tracker';

    $configuredStoreUrls = collect(app(\App\Services\Platform\PlatformSettingService::class)->publicStoreUrls())
        ->flatMap(fn (array $platforms): array => array_values(array_filter($platforms)))
        ->unique()
        ->values()
        ->all();

    $organizationSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'Organization',
        'name' => $siteName,
        'alternateName' => 'Gym Atlas by Techybugs',
        'url' => route('public.home'),
        'logo' => asset('images/brand/gym-atlas-mark.png'),
        'description' => $defaultDescription,
        'areaServed' => ['IN', 'Worldwide'],
        'knowsAbout' => [
            'Free Gym CRM',
            'Gym Management Software India',
            'Gym Admin Mobile App for iOS and Android',
            'Free Workout Tracker App',
            'Personal Trainer Coaching App',
            'Biometric and QR Gym Attendance (eSSL, ZKTeco, Hikvision)',
            'WhatsApp Business Gym Reminders',
            'Gym Billing, Dues, PDF Invoices and Staff Payroll',
            'Member Rewards, Streaks and Referral Programs',
        ],
        'contactPoint' => [
            '@type' => 'ContactPoint',
            'contactType' => 'customer support',
            'url' => route('public.contact'),
        ],
    ];

    $applicationSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'SoftwareApplication',
        'name' => $siteName,
        'applicationCategory' => 'BusinessApplication, HealthApplication',
        'operatingSystem' => 'iOS, Android, Web',
        'url' => route('public.home'),
        'description' => $defaultDescription,
        'offers' => [
            '@type' => 'Offer',
            'price' => '0',
            'priceCurrency' => 'INR',
            'availability' => 'https://schema.org/InStock',
        ],
        'featureList' => [
            'Free Gym CRM and multi-branch web management panel',
            'Gym Atlas Admin mobile app for iOS and Android',
            'Gym Atlas Member workout and diet tracker app for iOS and Android',
            'Gym Atlas Coach personal trainer app for iOS and Android',
            'Member onboarding with CSV bulk import and self-enrollment QR posters',
            'Membership renewals, freezes, custom fees and audit history',
            'Payment collections, pending dues, PDF invoices and reversible finance ledger',
            'Staff salary profiles, trainer commissions and monthly payroll statements',
            'Manual, QR code and biometric attendance (eSSL, ZKTeco, Hikvision)',
            'Official Meta WhatsApp Business onboarding, reminders and campaigns',
            'Member rewards, attendance streaks, leaderboards and referrals',
            'Public gym events and workshop booking with QR tickets and waitlists',
            'Curated Workout Books, Exercise Catalog, PR analytics and PDF/link sharing',
            'Meal-based diet plans and Food Catalog calories and macros',
            'Verified public gym directory and trial lead management',
        ],
    ];

    if ($configuredStoreUrls !== []) {
        $organizationSchema['sameAs'] = $configuredStoreUrls;
        $applicationSchema['sameAs'] = $configuredStoreUrls;
    }

    $websiteSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'WebSite',
        'name' => $siteName,
        'url' => route('public.home'),
        'potentialAction' => [
            '@type' => 'SearchAction',
            'target' => [
                '@type' => 'EntryPoint',
                'urlTemplate' => route('public.gyms.index').'?search={search_term_string}',
            ],
            'query-input' => 'required name=search_term_string',
        ],
    ];
@endphp

<!doctype html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>{{ $resolvedTitle }}</title>
    <meta name="description" content="{{ $resolvedDescription }}">
    <meta name="robots" content="{{ $robots }}">
    <link rel="canonical" href="{{ $resolvedCanonical }}">
    @if (Route::has('public.llms'))
        <link rel="alternate" type="text/plain" title="LLMs.txt" href="{{ route('public.llms') }}">
    @endif

    <meta property="og:site_name" content="{{ $siteName }}">
    <meta property="og:type" content="website">
    <meta property="og:title" content="{{ $resolvedTitle }}">
    <meta property="og:description" content="{{ $resolvedDescription }}">
    <meta property="og:url" content="{{ $resolvedCanonical }}">
    <meta property="og:image" content="{{ $resolvedSocialImage }}">
    <meta property="og:image:alt" content="{{ $resolvedSocialImageAlt }}">
    @unless ($socialImage)
        <meta property="og:image:width" content="1200">
        <meta property="og:image:height" content="630">
    @endunless
    <meta name="twitter:card" content="summary_large_image">
    <meta name="twitter:title" content="{{ $resolvedTitle }}">
    <meta name="twitter:description" content="{{ $resolvedDescription }}">
    <meta name="twitter:image" content="{{ $resolvedSocialImage }}">

    <link rel="icon" type="image/png" href="{{ asset('images/public-site/brand/atlas-mark-64.png') }}">
    <link rel="apple-touch-icon" href="{{ asset('images/public-site/brand/apple-touch-icon.png') }}">

    <script type="application/ld+json">{!! json_encode($organizationSchema, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) !!}</script>
    <script type="application/ld+json">{!! json_encode($applicationSchema, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) !!}</script>
    <script type="application/ld+json">{!! json_encode($websiteSchema, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) !!}</script>
    @foreach ($schemas as $schema)
        @if (is_array($schema) && $schema !== [])
            <script type="application/ld+json">{!! json_encode($schema, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) !!}</script>
        @endif
    @endforeach

    @isset($head)
        {{ $head }}
    @endisset
    @stack('public-head')

    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght@400;500;600;700;800&display=swap" rel="stylesheet">
    <link rel="stylesheet" href="{{ asset('tailadmin/fonts/tabler-icons.min.css') }}">

    @vite(['resources/css/public-entry.css'])

</head>

<body class="public-site">
    <a href="#public-main-content" class="public-skip-link">Skip to main content</a>
    <div class="public-shell">
        <x-public.navbar />

        <main id="public-main-content" class="public-main" tabindex="-1">
            {{ $slot }}
        </main>

        <x-public.footer />
    </div>

    <script src="{{ asset('js/public.js') }}" defer></script>
</body>
</html>
