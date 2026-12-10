@php
    $faqSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'FAQPage',
        'mainEntity' => collect($alt['faqs'])->map(fn (array $faq): array => [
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
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Compare', 'item' => route('public.compare')],
            ['@type' => 'ListItem', 'position' => 3, 'name' => $alt['title'], 'item' => route('public.alternatives.show', $alt['slug'])],
        ],
    ];
@endphp

<x-public.layouts.app
    :page-title="$alt['title']"
    :page-description="$alt['description']"
    :schemas="[$faqSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide">
            <div class="max-w-4xl">
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">₹0 Free Alternative</span>
                    <span class="atlas-platform-pill">0% Collection Cut</span>
                    <span class="atlas-platform-pill">Web + iOS &amp; Android</span>
                </div>
                <p class="public-eyebrow">{{ $alt['eyebrow'] }}</p>
                <h1 class="ops-title mt-5">{{ $alt['h1'] }}</h1>
                <p class="ops-lede mt-6">{{ $alt['intro'] }}</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="{{ route('public.for-gyms') }}#lead-form" class="public-button public-button-primary">Get started free (₹0)</a>
                    <a href="{{ route('public.compare') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Full Comparison Matrix</a>
                </div>
            </div>
        </div>
    </section>

    <section class="ops-section bg-slate-50">
        <div class="public-container-wide">
            <p class="public-kicker">Why teams &amp; lifters move</p>
            <h2 class="mt-3 text-3xl font-semibold tracking-[-.035em] text-slate-950 sm:text-4xl">Four bottlenecks you leave behind.</h2>
            <div class="atlas-scenario-grid mt-8">
                @foreach ($alt['pain_points'] as $point)
                    <article class="atlas-scenario-card">
                        <span class="atlas-scenario-tag">0{{ $loop->iteration }} · Pain point solved</span>
                        <h3>{{ $point[0] }}</h3>
                        <p>{{ $point[1] }}</p>
                    </article>
                @endforeach
            </div>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container-wide">
            <h2 class="text-3xl font-semibold tracking-[-.035em] text-slate-950 sm:text-4xl">Gym Atlas vs {{ $alt['other_label'] }}</h2>
            <div class="atlas-compare-wrap mt-8">
                <table class="atlas-compare-table">
                    <thead>
                        <tr><th>Feature</th><th class="is-atlas">Gym Atlas</th><th>{{ $alt['other_label'] }}</th></tr>
                    </thead>
                    <tbody>
                        @foreach ($alt['comparison_rows'] as $row)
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

    <section class="ops-section bg-slate-50">
        <div class="public-container-wide">
            <p class="public-kicker">Simple switch</p>
            <h2 class="mt-3 text-3xl font-semibold tracking-[-.035em] text-slate-950 sm:text-4xl">How to switch in three steps.</h2>
            <ol class="ops-timeline">
                @foreach ($alt['migration_steps'] as $step)
                    <li class="ops-timeline-step"><span class="ops-timeline-dot">0{{ $loop->iteration }}</span><div><h3>{{ $step[0] }}</h3><p>{{ $step[1] }}</p></div></li>
                @endforeach
            </ol>
            <div class="public-surface-premium mt-10 p-6 sm:p-8">
                <p class="public-kicker">Honest scope note</p>
                <p class="mt-2 leading-7 text-slate-700">{{ $alt['honest_note'] }}</p>
            </div>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container">
            <h2 class="text-3xl font-semibold tracking-[-.035em] text-slate-950 sm:text-4xl">Questions before switching</h2>
            <div class="atlas-faq-ledger mt-8 rounded-[1.5rem] border border-slate-200 bg-white px-5 shadow-[0_20px_60px_rgba(15,23,42,.06)] sm:px-8">
                @foreach ($alt['faqs'] as $faq)
                    <details>
                        <summary><span>{{ $faq['question'] }}</span></summary>
                        <p class="atlas-faq-answer">{{ $faq['answer'] }}</p>
                    </details>
                @endforeach
            </div>

            <div class="mt-12">
                <p class="public-kicker">More alternative guides</p>
                <div class="atlas-spoke-grid mt-5" style="grid-template-columns: repeat(auto-fit, minmax(15rem, 1fr));">
                    @foreach ($otherAlternatives as $other)
                        <a href="{{ route('public.alternatives.show', $other['slug']) }}" class="atlas-spoke-card">
                            <h3>{{ $other['eyebrow'] }}</h3>
                            <p>{{ $other['title'] }}</p>
                            <span class="atlas-spoke-cta">Read guide →</span>
                        </a>
                    @endforeach
                </div>
            </div>
        </div>
    </section>
</x-public.layouts.app>
