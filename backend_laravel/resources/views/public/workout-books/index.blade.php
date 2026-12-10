@php
    use Illuminate\Support\Str;

    $collectionSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'CollectionPage',
        'name' => 'Gym Atlas Free Workout Books & Splits',
        'url' => route('public.workout-books.index'),
        'description' => 'Browse structured multi-day Workout Books for strength, fat loss, muscle gain, and beginner gym training—free inside Gym Atlas on iOS and Android.',
    ];

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Workout Books', 'item' => route('public.workout-books.index')],
        ],
    ];
@endphp

<x-public.layouts.app
    page-title="Free Workout Books & Gym Routine Splits (Strength, Fat Loss, Hypertrophy)"
    page-description="Browse structured multi-day Workout Books and gym training splits by goal and experience level. Follow them free in the Gym Atlas Member App on iOS & Android."
    :schemas="[$collectionSchema, $breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide">
            <div class="max-w-4xl">
                <div class="atlas-pill-bar">
                    <span class="atlas-platform-pill is-accent">₹0 Curated Programs</span>
                    <span class="atlas-platform-pill">Full Day-by-Day Splits</span>
                    <span class="atlas-platform-pill">iOS &amp; Android Ready</span>
                </div>
                <p class="public-eyebrow">Workout Books</p>
                <h1 class="ops-title mt-5">Structured training splits ready to run at ₹0.</h1>
                <p class="ops-lede mt-6">Pick a complete 3-, 4-, 5-, or 6-day program built around real gym or dumbbell equipment, inspect every training day right here, and log your sets inside Gym Atlas.</p>
            </div>
        </div>
    </section>

    <section class="bg-slate-50 py-10 border-b border-slate-200">
        <div class="public-container-wide">
            <form method="GET" action="{{ route('public.workout-books.index') }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 shadow-sm sm:grid-cols-2 lg:grid-cols-4" aria-label="Filter workout books">
                <input type="search" name="search" value="{{ $filters['search'] }}" placeholder="Search Push Pull Legs, fat loss..." class="form-control">
                <select name="goal" class="form-control">
                    <option value="">All training goals</option>
                    @foreach ($goals as $g)
                        <option value="{{ $g }}" @selected($filters['goal'] === $g)>{{ Str::title(str_replace('_', ' ', $g)) }}</option>
                    @endforeach
                </select>
                <select name="difficulty" class="form-control">
                    <option value="">All experience levels</option>
                    @foreach ($difficulties as $diff)
                        <option value="{{ $diff }}" @selected($filters['difficulty'] === $diff)>{{ Str::title($diff) }}</option>
                    @endforeach
                </select>
                <div class="flex gap-2">
                    <button type="submit" class="public-button public-button-primary flex-1 justify-center">Filter</button>
                    @if ($filters['search'] !== '' || $filters['goal'] !== '' || $filters['difficulty'] !== '')
                        <a href="{{ route('public.workout-books.index') }}" class="public-button public-button-secondary">Reset</a>
                    @endif
                </div>
            </form>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container-wide">
            <div class="flex flex-wrap items-center justify-between gap-4">
                <h2 class="text-2xl font-bold tracking-tight text-slate-950">
                    {{ method_exists($books, 'total') ? number_format($books->total()) : $books->count() }} Workout Books
                </h2>
                <div class="flex flex-wrap gap-3 text-sm font-semibold">
                    <a href="{{ route('public.exercises.index') }}" class="text-brand-600 hover:text-brand-700">Browse Exercise Library →</a>
                    <a href="{{ route('public.foods.index') }}" class="text-brand-600 hover:text-brand-700">Browse Food Macros →</a>
                </div>
            </div>

            @if ($books->isNotEmpty())
                <div class="mt-8 grid gap-6 md:grid-cols-2 lg:grid-cols-3">
                    @foreach ($books as $book)
                        <a href="{{ route('public.workout-books.show', $book->slug) }}" class="public-surface-premium flex flex-col p-6 hover:-translate-y-0.5 transition">
                            <div class="flex flex-wrap gap-2 text-xs font-bold uppercase tracking-wider">
                                @if ($book->goal)
                                    <span class="rounded-full bg-brand-50 px-3 py-1 text-brand-700">{{ Str::title(str_replace('_', ' ', $book->goal)) }}</span>
                                @endif
                                @if ($book->difficulty)
                                    <span class="rounded-full bg-slate-100 px-3 py-1 text-slate-700">{{ Str::title($book->difficulty) }}</span>
                                @endif
                            </div>
                            <h3 class="mt-4 text-2xl font-bold text-slate-950">{{ $book->name }}</h3>
                            @if ($book->description)
                                <p class="mt-2 text-sm leading-6 text-slate-600">{{ Str::limit($book->description, 125) }}</p>
                            @endif
                            <div class="mt-5 flex flex-wrap gap-3 text-xs font-semibold text-slate-500">
                                @if ($book->days_per_week)<span>{{ $book->days_per_week }} days/week</span>@endif
                                @if ($book->duration_weeks)<span>{{ $book->duration_weeks }} weeks</span>@endif
                                @if ($book->estimated_session_minutes)<span>~{{ $book->estimated_session_minutes }} min</span>@endif
                            </div>
                            <span class="mt-auto pt-5 text-sm font-bold text-brand-600">View full routine →</span>
                        </a>
                    @endforeach
                </div>

                @if (method_exists($books, 'hasPages') && $books->hasPages())
                    <div class="mt-10">{{ $books->links() }}</div>
                @endif
            @else
                <div class="public-surface-premium mt-8 p-10 text-center">
                    <h3 class="text-xl font-bold text-slate-950">No Workout Books match these filters</h3>
                    <p class="mt-2 text-slate-600">Reset filters or build unlimited custom routines free inside the Gym Atlas Member App on iOS and Android.</p>
                    <div class="mt-6 flex flex-wrap justify-center gap-3">
                        <a href="{{ route('public.workout-books.index') }}" class="public-button public-button-secondary">Reset filters</a>
                        <a href="{{ route('public.workout-tracker-app') }}" class="public-button public-button-primary">Explore Workout Tracker</a>
                    </div>
                </div>
            @endif
        </div>
    </section>
</x-public.layouts.app>
