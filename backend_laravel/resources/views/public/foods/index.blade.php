@php
    use Illuminate\Support\Str;

    $datasetSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'Dataset',
        'name' => 'Gym Atlas Indian & Everyday Food Calories and Macro Catalog',
        'url' => route('public.foods.index'),
        'description' => 'Searchable Indian and everyday food nutrition database with calories, protein, carbs, fats, and fiber per serving—included free in the Gym Atlas Member App.',
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Food Calories & Macros', 'item' => route('public.foods.index')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Indian & Everyday Food Calories and Protein Macro Database"
    page-description="Look up calories, protein, carbs, fats, and fiber for Indian and everyday foods. Track daily meals free inside the Gym Atlas Member App on iOS & Android."
    :schemas="[$datasetSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide">
            <div class="max-w-4xl">
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">Indian &amp; Global Foods</span>
                    <span class="atlas-platform-pill">Calories, Protein, Carbs &amp; Fats</span>
                    <span class="atlas-platform-pill">₹0 in Member App</span>
                </div>
                <p class="public-eyebrow">Food &amp; Macro Catalog</p>
                <h1 class="ops-title mt-5">Check calories and protein for Indian and everyday meals.</h1>
                <p class="ops-lede mt-6">Search real serving macros across Indian staples, high-protein foods, dairy, grains, and everyday gym meals, then build your daily meal plan inside Gym Atlas at ₹0.</p>
                <div class="mt-8 flex flex-wrap gap-3">
                    <a href="{{ route('public.tools') }}#macro-calc" class="public-button public-button-primary">Calculate your daily macros</a>
                    <a href="{{ route('public.workout-tracker-app') }}" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Explore Member App</a>
                </div>
            </div>
        </div>
    </section>

    <section class="bg-slate-50 py-10 border-b border-slate-200">
        <div class="public-container-wide">
            <form method="GET" action="{{ route('public.foods.index') }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 shadow-sm sm:grid-cols-3" aria-label="Filter food catalog">
                <input type="search" name="search" value="{{ $filters['search'] }}" placeholder="Search paneer, roti, dal, egg, chicken, whey..." class="form-control">
                <select name="category" class="form-control">
                    <option value="">All food categories</option>
                    @foreach ($categories as $cat)
                        <option value="{{ $cat }}" @selected($filters['category'] === $cat)>{{ Str::title(str_replace('_', ' ', $cat)) }}</option>
                    @endforeach
                </select>
                <div class="flex gap-2">
                    <button type="submit" class="public-button public-button-primary flex-1 justify-center">Search foods</button>
                    @if ($filters['search'] !== '' || $filters['category'] !== '')
                        <a href="{{ route('public.foods.index') }}" class="public-button public-button-secondary">Reset</a>
                    @endif
                </div>
            </form>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container-wide">
            <div class="flex flex-wrap items-center justify-between gap-4">
                <h2 class="text-2xl font-bold tracking-tight text-slate-950">
                    {{ method_exists($foods, 'total') ? number_format($foods->total()) : $foods->count() }} foods
                </h2>
                <div class="flex flex-wrap gap-3 text-sm font-semibold">
                    <a href="{{ route('public.exercises.index') }}" class="text-brand-600 hover:text-brand-700">Browse Exercise Library →</a>
                    <a href="{{ route('public.workout-books.index') }}" class="text-brand-600 hover:text-brand-700">Browse Workout Books →</a>
                </div>
            </div>

            @if ($foods->isNotEmpty())
                <div class="atlas-compare-wrap mt-8">
                    <table class="atlas-compare-table">
                        <thead>
                            <tr>
                                <th>Food Item</th>
                                <th>Serving</th>
                                <th class="is-atlas">Calories</th>
                                <th>Protein</th>
                                <th>Carbs</th>
                                <th>Fats</th>
                                <th>Fiber</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($foods as $food)
                                <tr>
                                    <td>
                                        {{ $food->name }}
                                        @if ($food->category)
                                            <span class="mt-0.5 block text-xs font-medium text-slate-500">{{ Str::title(str_replace('_', ' ', $food->category)) }}</span>
                                        @endif
                                    </td>
                                    <td>{{ $food->default_quantity ?: ($food->serving_size_g ? number_format((float) $food->serving_size_g, 0).' g' : '1 serving') }}</td>
                                    <td class="is-atlas">{{ $food->calories }} kcal</td>
                                    <td><strong>{{ number_format((float) $food->protein_g, 1) }} g</strong></td>
                                    <td>{{ number_format((float) $food->carbs_g, 1) }} g</td>
                                    <td>{{ number_format((float) $food->fats_g, 1) }} g</td>
                                    <td>{{ $food->fiber_g !== null ? number_format((float) $food->fiber_g, 1).' g' : '—' }}</td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>

                @if (method_exists($foods, 'hasPages') && $foods->hasPages())
                    <div class="mt-10">{{ $foods->links() }}</div>
                @endif
            @else
                <div class="public-surface-premium mt-8 p-10 text-center">
                    <h3 class="text-xl font-bold text-slate-950">No foods match these filters</h3>
                    <p class="mt-2 mx-auto max-w-[65ch] text-slate-600">Try another food name, calculate your daily Indian macro target, or build meal plans free inside Gym Atlas.</p>
                    <div class="mt-6 flex flex-wrap justify-center gap-3">
                        <a href="{{ route('public.foods.index') }}" class="public-button public-button-secondary">Reset filters</a>
                        <a href="{{ route('public.tools') }}#macro-calc" class="public-button public-button-primary">Open Indian Macro Calculator</a>
                    </div>
                </div>
            @endif
        </div>
    </section>
</x-public.layouts.app>
