@php
    use Illuminate\Support\Str;

    $canonicalUrl = route('public.gyms.city', $citySlug);

    $itemListSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'ItemList',
        'name' => 'Best Gyms in '.$cityName,
        'url' => $canonicalUrl,
        'numberOfItems' => $gyms->count(),
        'itemListElement' => $gyms->values()->map(fn ($gym, int $index): array => [
            '@type' => 'ListItem',
            'position' => $index + 1,
            'item' => [
                '@type' => 'HealthClub',
                'name' => $gym->name,
                'url' => route('public.gyms.show', $gym->slug),
            ],
        ])->all(),
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Find Gyms', 'item' => route('public.gyms.index')],
            ['@type' => 'ListItem', 'position' => 3, 'name' => $cityName, 'item' => $canonicalUrl],
        ],
    ];
@endphp

@push('public-head')
    <link rel="stylesheet" href="{{ asset('css/public-gyms.css') }}?v={{ filemtime(public_path('css/public-gyms.css')) }}">
@endpush

<x-public.layouts.app
    :page-title="'Best Gyms in '.$cityName.': Facilities, Membership Plans & Free Trials'"
    :page-description="'Compare '.$gyms->total().' verified gyms in '.$cityName.' on Gym Atlas. Check timings, trainers, facilities, and published plans, then request a trial directly.'"
    :canonical="$canonicalUrl"
    :schemas="[$itemListSchema, $breadcrumbSchema]"
>
    <div class="gym-discovery-v3">
        <header class="gym-discovery-v3__hero">
            <div class="public-container-wide">
                <nav aria-label="Breadcrumb" class="mb-4 flex flex-wrap items-center gap-2 text-xs font-semibold text-slate-400">
                    <a href="{{ route('public.home') }}" class="hover:text-white">Home</a>
                    <span>/</span>
                    <a href="{{ route('public.gyms.index') }}" class="hover:text-white">Find Gyms</a>
                    <span>/</span>
                    <span class="text-cyan-300">{{ $cityName }}</span>
                </nav>
                <div class="gym-discovery-v3__hero-grid">
                    <div>
                        <span class="gym-v3-kicker">Gyms in {{ $cityName }}</span>
                        <h1>Best gyms in {{ $cityName }}.</h1>
                        <p>Compare {{ number_format($gyms->total()) }} {{ str('gym')->plural($gyms->total()) }} in {{ $cityName }} by facilities, branches, trainers, timings, and plans, and submit a trial enquiry directly.</p>
                    </div>
                    <div class="flex flex-wrap gap-3 lg:justify-end">
                        <a href="{{ route('public.gyms.index', ['city' => $cityName]) }}" class="public-button public-button-primary">Filter {{ $cityName }} gyms</a>
                        @if ($crmCity)
                            <a href="{{ route('public.gym-crm-city', $crmCity['slug']) }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Run a gym in {{ $cityName }}?</a>
                        @endif
                    </div>
                </div>
            </div>
        </header>

        <section class="public-container-wide gym-discovery-v3__main">
            @if ($allCities->count() > 1)
                <div class="atlas-city-rail" aria-label="Switch city">
                    <a href="{{ route('public.gyms.index') }}" class="atlas-city-pill">All cities</a>
                    @foreach ($allCities->take(12) as $otherCity)
                        @php $otherSlug = Str::slug($otherCity); @endphp
                        <a href="{{ route('public.gyms.city', $otherSlug) }}" class="atlas-city-pill {{ $otherSlug === $citySlug ? 'is-active' : '' }}">{{ $otherCity }}</a>
                    @endforeach
                </div>
            @endif

            <div class="gym-v3-results-grid">
                @foreach ($gyms as $gym)
                    @php
                        $priceSummary = $gym->fee_summary;
                        $heroImage = $gym->cover_image_url ?: $gym->cover_image ?: $gym->logo_url ?: $gym->logo ?: [
                            asset('images/public-site/editorial/trainer-member-coaching.webp'),
                            asset('images/public-site/editorial/gym-operations-team.webp'),
                            asset('images/product/member/feature-network-1024.webp'),
                        ][$loop->index % 3];
                        $facilityNames = $gym->facilities->pluck('name')->merge($gym->branches->flatMap(fn ($branch) => $branch->facilities->pluck('name')))->filter()->unique()->take(3)->values();
                        $trainerCount = $gym->trainerProfiles->merge($gym->branches->flatMap(fn ($branch) => $branch->trainerProfiles))->where('is_active', true)->unique('user_id')->count();
                        $branchCount = $gym->branches->where('is_active', true)->count();
                    @endphp
                    <article class="gym-v3-card">
                        <a href="{{ route('public.gyms.show', $gym->slug) }}" class="gym-v3-card__media" style="background-image:url('{{ $heroImage }}')" aria-label="View {{ $gym->name }}">
                            <div class="gym-v3-card__badges">
                                @if ($gym->is_verified)<span><i class="ti ti-circle-check"></i> Verified</span>@endif
                                @if ($gym->trial_available)<span class="is-green">Trial</span>@endif
                            </div>
                            <span class="gym-v3-open-state {{ $gym->is_open_now ? 'is-open' : '' }}">{{ $gym->is_open_now ? 'Open now' : 'Closed' }}</span>
                        </a>
                        <div class="gym-v3-card__body">
                            <div class="gym-v3-card__title-row"><div><h3><a href="{{ route('public.gyms.show', $gym->slug) }}">{{ $gym->name }}</a></h3><p><i class="ti ti-map-pin"></i> {{ collect([$gym->city, $gym->state])->filter()->implode(', ') }}</p></div></div>
                            <p class="gym-v3-card__description">{{ Str::limit($gym->description ?: 'View facilities, branches, plans and ways to contact this gym.', 96) }}</p>
                            @if ($facilityNames->isNotEmpty())<div class="gym-v3-card__facilities">@foreach($facilityNames as $facility)<span>{{ $facility }}</span>@endforeach</div>@endif
                            <div class="gym-v3-card__facts">
                                <div><span>Starting</span><strong>{{ $gym->show_pricing && $priceSummary ? '₹'.number_format((float) $priceSummary['min_price']) : 'Enquire' }}</strong></div>
                                <div><span>Branches</span><strong>{{ $branchCount }}</strong></div>
                                <div><span>Trainers</span><strong>{{ $trainerCount }}</strong></div>
                                <a href="{{ route('public.gyms.show', $gym->slug) }}" aria-label="Open {{ $gym->name }} profile"><i class="ti ti-arrow-up-right"></i></a>
                            </div>
                        </div>
                    </article>
                @endforeach
            </div>

            @if ($gyms->hasPages())
                <div class="atlas-pagination-wrap gym-v3-pagination">{{ $gyms->links() }}</div>
            @endif

            <div class="public-surface-dark mt-12 grid items-center gap-6 p-7 sm:p-10 lg:grid-cols-[1fr_auto]">
                <div>
                    <p class="text-xs font-bold uppercase tracking-[.18em] text-cyan-300">Own a gym in {{ $cityName }}?</p>
                    <h2 class="mt-2 text-2xl font-bold tracking-tight text-white sm:text-3xl">List your gym on Atlas and run your operations free for ₹0.</h2>
                    <p class="mt-2 max-w-2xl text-sm leading-6 text-slate-300">Get a Web CRM, native iOS &amp; Android Admin app, eSSL/ZKTeco/Hikvision biometrics, WhatsApp Business reminders, and trainer payroll at zero cost.</p>
                </div>
                <div class="flex flex-wrap gap-3">
                    <a href="{{ $crmCity ? route('public.gym-crm-city', $crmCity['slug']) : route('public.free-gym-crm') }}" class="public-button public-button-primary">Free Gym CRM in {{ $cityName }}</a>
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15">Register your gym</a>
                </div>
            </div>
        </section>
    </div>
</x-public.layouts.app>
