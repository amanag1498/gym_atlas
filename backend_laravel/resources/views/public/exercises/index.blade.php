@php
    use Illuminate\Support\Str;

    $collectionSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'CollectionPage',
        'name' => 'Gym Atlas Free Exercise Library',
        'url' => route('public.exercises.index'),
        'description' => 'Browse gym, dumbbell, barbell, and bodyweight exercises by target muscle, equipment, and difficulty—then log them free in the Gym Atlas Member App.',
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Exercises', 'item' => route('public.exercises.index')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Free Exercise Library & Muscle Guide (Barbell, Dumbbell, Bodyweight)"
    page-description="Search gym exercises by target muscle, equipment, and difficulty. View instructions and log sets, reps, and PRs for ₹0 in the Gym Atlas iOS & Android app."
    :schemas="[$collectionSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide">
            <div class="max-w-4xl">
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">Free Exercise Catalog</span>
                    <span class="atlas-platform-pill">Target Muscles &amp; Form Steps</span>
                    <span class="atlas-platform-pill">Included in iOS &amp; Android App</span>
                </div>
                <p class="public-eyebrow">Exercise Library</p>
                <h1 class="ops-title mt-5">Browse exercises by muscle group, equipment, and skill level.</h1>
                <p class="ops-lede mt-6">Find clear movement breakdowns for compound barbell lifts, dumbbell accessories, machines, and bodyweight drills, then track your sets and Personal Records in Gym Atlas for ₹0.</p>
            </div>
        </div>
    </section>

    <section class="bg-slate-50 py-10 border-b border-slate-200">
        <div class="public-container-wide">
            <form method="GET" action="{{ route('public.exercises.index') }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 shadow-sm sm:grid-cols-2 lg:grid-cols-5" aria-label="Filter exercise catalog">
                <input type="search" name="search" value="{{ $filters['search'] }}" placeholder="Search bench, squat, curl..." class="form-control">
                <select name="muscle" class="form-control">
                    <option value="">All muscle groups</option>
                    @foreach ($muscles as $m)
                        <option value="{{ $m }}" @selected($filters['muscle'] === $m)>{{ Str::title($m) }}</option>
                    @endforeach
                </select>
                <select name="equipment" class="form-control">
                    <option value="">All equipment</option>
                    @foreach ($equipments as $eq)
                        <option value="{{ $eq }}" @selected($filters['equipment'] === $eq)>{{ Str::title($eq) }}</option>
                    @endforeach
                </select>
                <select name="difficulty" class="form-control">
                    <option value="">All difficulties</option>
                    @foreach ($difficulties as $diff)
                        <option value="{{ $diff }}" @selected($filters['difficulty'] === $diff)>{{ Str::title($diff) }}</option>
                    @endforeach
                </select>
                <div class="flex gap-2">
                    <button type="submit" class="public-button public-button-primary flex-1 justify-center">Filter</button>
                    @if ($filters['search'] !== '' || $filters['muscle'] !== '' || $filters['equipment'] !== '' || $filters['difficulty'] !== '')
                        <a href="{{ route('public.exercises.index') }}" class="public-button public-button-secondary">Reset</a>
                    @endif
                </div>
            </form>
        </div>
    </section>

    <section class="ops-section bg-white" aria-labelledby="exercise-results-heading">
        <div class="public-container-wide">
            <div class="flex flex-wrap items-center justify-between gap-4">
                <h2 id="exercise-results-heading" class="text-2xl font-bold tracking-tight text-slate-950">
                    {{ method_exists($exercises, 'total') ? number_format($exercises->total()) : $exercises->count() }} exercises
                </h2>
                <div class="flex flex-wrap gap-3 text-sm font-semibold">
                    <a href="{{ route('public.workout-books.index') }}" class="text-brand-600 hover:text-brand-700">Browse Workout Books →</a>
                    <a href="{{ route('public.foods.index') }}" class="text-brand-600 hover:text-brand-700">Browse Food Macros →</a>
                </div>
            </div>

            @if ($exercises->isNotEmpty())
                <div class="mt-8 grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
                    @foreach ($exercises as $exercise)
                        <a href="{{ route('public.exercises.show', ['exercise' => $exercise->id, 'slug' => Str::slug($exercise->name) ?: 'exercise']) }}" class="public-surface-premium flex flex-col p-6 hover:-translate-y-0.5 transition">
                            <div class="flex flex-wrap gap-2 text-xs font-bold uppercase tracking-wider">
                                @if ($exercise->muscle_group || $exercise->target_muscle)
                                    <span class="rounded-full bg-brand-50 px-3 py-1 text-brand-700">{{ Str::title($exercise->target_muscle ?: $exercise->muscle_group) }}</span>
                                @endif
                                @if ($exercise->equipment)
                                    <span class="rounded-full bg-slate-100 px-3 py-1 text-slate-700">{{ Str::title($exercise->equipment) }}</span>
                                @endif
                                @if ($exercise->difficulty)
                                    <span class="rounded-full bg-emerald-50 px-3 py-1 text-emerald-700">{{ Str::title($exercise->difficulty) }}</span>
                                @endif
                            </div>
                            <h3 class="mt-4 text-xl font-bold text-slate-950">{{ $exercise->name }}</h3>
                            @if ($exercise->instructions)
                                <p class="mt-2 text-sm leading-6 text-slate-600">{{ Str::limit(strip_tags($exercise->instructions), 110) }}</p>
                            @endif
                            <span class="mt-auto pt-4 text-sm font-bold text-brand-600">View form &amp; muscles →</span>
                        </a>
                    @endforeach
                </div>

                @if (method_exists($exercises, 'hasPages') && $exercises->hasPages())
                    <div class="mt-10">{{ $exercises->links() }}</div>
                @endif
            @else
                <div class="public-surface-premium mt-8 p-10 text-center">
                    <h3 class="text-xl font-bold text-slate-950">No exercises match these filters</h3>
                    <p class="mt-2 mx-auto max-w-[65ch] text-slate-600">Clear your filters, explore our Workout Books, or track your own custom lifts free inside the Gym Atlas Member App on iOS and Android.</p>
                    <div class="mt-6 flex flex-wrap justify-center gap-3">
                        <a href="{{ route('public.exercises.index') }}" class="public-button public-button-secondary">Reset filters</a>
                        <a href="{{ route('public.workout-tracker-app') }}" class="public-button public-button-primary">Explore Workout Tracker</a>
                    </div>
                </div>
            @endif
        </div>
    </section>

    <section class="ops-section bg-slate-50">
        <div class="public-container">
            <x-public.cta-section
                eyebrow="Free on iOS & Android"
                title="Log every exercise, set, and PR inside Gym Atlas."
                copy="Build unlimited workout splits with our full Exercise Catalog, Workout Books, and 1RM calculator at ₹0."
                primary-label="Explore Workout Tracker"
                :primary-href="route('public.workout-tracker-app')"
                secondary-label="Open 1RM Calculator"
                :secondary-href="route('public.tools').'#onerm-calc'"
            />
        </div>
    </section>
</x-public.layouts.app>
