@props([
    'app' => 'member',
    'tone' => 'dark',
    'compact' => false,
])

@php
    $urls = app(\App\Services\Platform\PlatformSettingService::class)->publicStoreUrls()[$app] ?? ['android' => null, 'ios' => null];
    $toneClass = $tone === 'light' ? 'is-light' : 'is-dark';
    $sizeClass = $compact ? 'is-compact' : '';
@endphp

@if (filled($urls['android']) || filled($urls['ios']))
    <div {{ $attributes->class(['atlas-store-bar', $sizeClass]) }}>
        @if (filled($urls['android']))
            <a
                href="{{ $urls['android'] }}"
                target="_blank"
                rel="noopener noreferrer"
                class="atlas-store-btn {{ $toneClass }} {{ $sizeClass }}"
            >
                <i class="ti ti-brand-google-play" aria-hidden="true"></i>
                <span>Google Play (Android)</span>
            </a>
        @endif

        @if (filled($urls['ios']))
            <a
                href="{{ $urls['ios'] }}"
                target="_blank"
                rel="noopener noreferrer"
                class="atlas-store-btn {{ $toneClass }} {{ $sizeClass }}"
            >
                <i class="ti ti-brand-apple" aria-hidden="true"></i>
                <span>App Store (iOS)</span>
            </a>
        @endif
    </div>
@endif
