@php
    $routeHref = static fn (string $route, string $fallback): string => Route::has($route)
        ? route($route)
        : route($fallback);

    $productLinks = [
        [
            'label' => 'Free Gym CRM',
            'description' => '12 CRM modules, billing, payroll, WhatsApp & biometrics at ₹0.',
            'route' => 'public.free-gym-crm',
            'fallback' => 'public.for-gyms',
            'icon' => 'building',
        ],
        [
            'label' => 'Gym Admin App',
            'description' => 'Free iOS & Android mobile app for gym owners and staff.',
            'route' => 'public.gym-admin-app',
            'fallback' => 'public.for-gyms',
            'icon' => 'sparkles',
        ],
        [
            'label' => 'Workout Tracker App',
            'description' => 'Free iOS & Android workout logbook and diet tracker.',
            'route' => 'public.workout-tracker-app',
            'fallback' => 'public.member-app',
            'icon' => 'member',
        ],
        [
            'label' => 'Member App',
            'description' => 'Train solo or connect with your gym on iOS & Android.',
            'route' => 'public.member-app',
            'fallback' => 'public.gyms.index',
            'icon' => 'member',
        ],
        [
            'label' => 'Trainer App',
            'description' => 'Free iOS & Android coaching workspace for trainers.',
            'route' => 'public.trainer-app',
            'fallback' => 'public.for-trainers',
            'icon' => 'trainer',
        ],
        [
            'label' => 'Gym Management',
            'description' => 'Run branches, members, attendance, dues and reports.',
            'route' => 'public.gym-management',
            'fallback' => 'public.for-gyms',
            'icon' => 'building',
        ],
        [
            'label' => 'Biometric & QR Attendance',
            'description' => 'eSSL, ZKTeco, Hikvision & mobile QR check-ins at ₹0.',
            'route' => 'public.gym-biometric-attendance',
            'fallback' => 'public.free-gym-crm',
            'icon' => 'building',
        ],
        [
            'label' => 'WhatsApp Automation',
            'description' => 'Official Meta signup using your existing gym number.',
            'route' => 'public.gym-whatsapp-automation',
            'fallback' => 'public.free-gym-crm',
            'icon' => 'sparkles',
        ],
        [
            'label' => 'Billing & Trainer Payroll',
            'description' => 'PDF receipts, pending dues & commission splits with 0% cut.',
            'route' => 'public.gym-billing-and-payroll',
            'fallback' => 'public.free-gym-crm',
            'icon' => 'building',
        ],
        [
            'label' => 'Free Tools & Calculators',
            'description' => 'CRM savings, 1RM strength & Indian macro calculators.',
            'route' => 'public.tools',
            'fallback' => 'public.pricing',
            'icon' => 'flow',
        ],
        [
            'label' => 'Product overview',
            'description' => 'See how all 4 free Gym Atlas surfaces connect.',
            'route' => 'public.product',
            'fallback' => 'public.home',
            'icon' => 'sparkles',
        ],
        [
            'label' => 'How Atlas works',
            'description' => 'Follow the journey from setup to daily progress.',
            'route' => 'public.how-it-works',
            'fallback' => 'public.home',
            'icon' => 'flow',
        ],
    ];

    $productRouteNames = array_column($productLinks, 'route');
    $isProductActive = request()->routeIs(...$productRouteNames)
        || request()->routeIs('public.for-gyms', 'public.for-trainers');
@endphp

<header class="public-header" data-public-header>
    <div class="public-header-inner public-container-wide">
        <a class="public-brand" href="{{ route('public.home') }}" aria-label="Gym Atlas home">
            <img
                class="public-brand-lockup"
                src="{{ asset('images/brand/gym-atlas-lockup.png') }}"
                width="180"
                height="60"
                alt="Gym Atlas — Discipline in Motion"
            >
        </a>

        <button
            class="public-nav-toggle"
            type="button"
            data-public-nav-toggle
            aria-controls="public-navigation"
            aria-expanded="false"
        >
            <span class="sr-only">Open navigation</span>
            <span class="public-nav-toggle-lines" aria-hidden="true"><span></span><span></span><span></span></span>
        </button>

        <div class="public-navigation" id="public-navigation" data-public-nav-menu>
            <div class="public-navigation-top">
                <span class="public-navigation-title">Explore Atlas</span>
                <button class="public-navigation-close" type="button" data-public-nav-close>
                    <span class="sr-only">Close navigation</span>
                    <svg viewBox="0 0 24 24" aria-hidden="true"><path d="m6 6 12 12M18 6 6 18"/></svg>
                </button>
            </div>

            <nav class="public-primary-navigation" aria-label="Primary navigation">
                <div class="public-product-menu" data-public-product-menu>
                    <button
                        class="public-nav-link public-product-toggle {{ $isProductActive ? 'is-active' : '' }}"
                        type="button"
                        data-public-product-toggle
                        aria-controls="public-product-panel"
                        aria-expanded="false"
                    >
                        Product
                        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="m8 10 4 4 4-4"/></svg>
                    </button>

                    <div class="public-product-panel" id="public-product-panel" data-public-product-panel aria-hidden="true" inert>
                        <div class="public-product-panel-intro">
                            <span class="public-footer-eyebrow">₹0 Connected Ecosystem</span>
                            <strong>Web reception CRM plus real iOS &amp; Android apps.</strong>
                            <p>Pick the tool built for owners, floor trainers, or everyday lifters.</p>
                        </div>
                        <div class="public-product-links">
                            @foreach ($productLinks as $link)
                                <a href="{{ $routeHref($link['route'], $link['fallback']) }}" class="public-product-link">
                                    <span class="public-product-link-icon public-product-link-icon-{{ $link['icon'] }}" aria-hidden="true"></span>
                                    <span>
                                        <strong>{{ $link['label'] }}</strong>
                                        <small>{{ $link['description'] }}</small>
                                    </span>
                                    <svg viewBox="0 0 24 24" aria-hidden="true"><path d="m9 18 6-6-6-6"/></svg>
                                </a>
                            @endforeach
                        </div>
                    </div>
                </div>

                <a class="public-nav-link {{ request()->routeIs('public.gyms.*') ? 'is-active' : '' }}" href="{{ route('public.gyms.index') }}" @if (request()->routeIs('public.gyms.*')) aria-current="page" @endif>Find Gyms</a>
                <a class="public-nav-link {{ request()->routeIs('public.tools') ? 'is-active' : '' }}" href="{{ $routeHref('public.tools', 'public.pricing') }}" @if (request()->routeIs('public.tools')) aria-current="page" @endif>Calculators</a>
                <a class="public-nav-link {{ request()->routeIs('public.compare') ? 'is-active' : '' }}" href="{{ $routeHref('public.compare', 'public.pricing') }}" @if (request()->routeIs('public.compare')) aria-current="page" @endif>Compare</a>
                <a class="public-nav-link {{ request()->routeIs('public.pricing') ? 'is-active' : '' }}" href="{{ route('public.pricing') }}" @if (request()->routeIs('public.pricing')) aria-current="page" @endif>Pricing (₹0)</a>
                <a class="public-nav-link {{ request()->routeIs('public.faq') ? 'is-active' : '' }}" href="{{ $routeHref('public.faq', 'public.contact') }}" @if (request()->routeIs('public.faq')) aria-current="page" @endif>FAQ</a>
                <a class="public-nav-link {{ request()->routeIs('public.about') ? 'is-active' : '' }}" href="{{ route('public.about') }}" @if (request()->routeIs('public.about')) aria-current="page" @endif>About</a>
            </nav>

            <div class="public-nav-actions">
                <a href="{{ route('web.gym.login') }}" class="public-button public-button-secondary">Gym Login</a>
                <a href="{{ route('public.for-gyms') }}" class="public-button public-button-primary">Start Free</a>
            </div>
        </div>
    </div>
    <button class="public-navigation-backdrop" type="button" data-public-nav-backdrop tabindex="-1" aria-label="Close navigation"></button>
</header>
