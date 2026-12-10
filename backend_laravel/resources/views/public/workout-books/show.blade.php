@php
    use Illuminate\Support\Str;

    $canonicalUrl = route('public.workout-books.show', $book->slug);
    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Workout Books', 'item' => route('public.workout-books.index')],
            ['@type' => 'ListItem', 'position' => 3, 'name' => $book->name, 'item' => $canonicalUrl],
        ],
    ];
@endphp

<x-public.layouts.app
    :page-title="$book->name.' — Free Workout Program'"
    :page-description="$book->description ?: 'Follow '.$book->name.' free inside the Gym Atlas Member App on iOS and Android.'"
    :canonical="$canonicalUrl"
    :schemas="[$breadcrumbSchema]"
>
    <section class="ops-hero">
        <div class="public-container-wide">
            <nav aria-label="Breadcrumb" class="mb-5 flex flex-wrap items-center gap-2 text-xs font-semibold text-slate-400">
                <a href="{{ route('public.home') }}" class="hover:text-white">Home</a>
                <span>/</span>
                <a href="{{ route('public.workout-books.index') }}" class="hover:text-white">Workout Books</a>
                <span>/</span>
                <span class="text-cyan-300">{{ $book->name }}</span>
            </nav>
            <div class="atlas-pill-bar">
                @if ($book->goal)<span class="atlas-platform-pill is-accent">{{ Str::title(str_replace('_', ' ', $book->goal)) }}</span>@endif
                @if ($book->difficulty)<span class="atlas-platform-pill">{{ Str::title($book->difficulty) }}</span>@endif
                @if ($book->days_per_week)<span class="atlas-platform-pill">{{ $book->days_per_week }} days/week</span>@endif
                @if ($book->duration_weeks)<span class="atlas-platform-pill">{{ $book->duration_weeks }} weeks</span>@endif
            </div>
            <h1 class="ops-title mt-3">{{ $book->name }}</h1>
            @if ($book->description)
                <p class="ops-lede mt-5">{{ $book->description }}</p>
            @endif
            <div class="mt-8 flex flex-wrap gap-3">
                <a href="{{ route('public.workout-tracker-app') }}" class="public-button public-button-primary">Follow this program free on iOS &amp; Android</a>
                <a href="{{ route('public.tools') }}#onerm-calc" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">1RM Calculator</a>
            </div>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container-wide">
            @if ($book->coach_notes)
                <div class="public-surface-premium mb-10 p-6 sm:p-8">
                    <p class="public-kicker">Program notes</p>
                    <p class="mt-3 leading-7 text-slate-700">{{ $book->coach_notes }}</p>
                </div>
            @endif

            @forelse ($book->templates as $template)
                <div class="mb-12">
                    <h2 class="text-2xl font-bold tracking-tight text-slate-950">{{ $template->name }}</h2>
                    @if ($template->notes)
                        <p class="mt-2 text-slate-600">{{ $template->notes }}</p>
                    @endif

                    <div class="mt-6 grid gap-6 lg:grid-cols-2">
                        @foreach ($template->days as $day)
                            <article class="public-surface-premium p-6">
                                <div class="flex items-center justify-between gap-3 border-b border-slate-200 pb-4">
                                    <div>
                                        <span class="text-xs font-bold uppercase tracking-wider text-brand-600">Day {{ $day->day_number }}</span>
                                        <h3 class="mt-1 text-xl font-bold text-slate-950">{{ $day->label }}</h3>
                                    </div>
                                    @if ($day->focus)
                                        <span class="rounded-full bg-slate-100 px-3 py-1 text-xs font-semibold text-slate-700">{{ $day->focus }}</span>
                                    @endif
                                </div>
                                <ul class="mt-4 divide-y divide-slate-100">
                                    @foreach ($day->exercises as $item)
                                        @php
                                            $ex = $item->exercise;
                                            $canLink = $ex && $ex->is_global && $ex->is_active && $ex->status === 'active' && $ex->gym_id === null;
                                        @endphp
                                        <li class="flex items-center justify-between gap-4 py-3 text-sm">
                                            <div>
                                                @if ($canLink)
                                                    <a href="{{ route('public.exercises.show', ['exercise' => $ex->id, 'slug' => Str::slug($ex->name) ?: 'exercise']) }}" class="font-bold text-slate-950 hover:text-brand-600">{{ $ex->name }}</a>
                                                @else
                                                    <span class="font-bold text-slate-950">{{ $ex?->name ?? 'Exercise' }}</span>
                                                @endif
                                                @if ($item->rest_seconds)
                                                    <span class="block text-xs text-slate-500">Rest {{ $item->rest_seconds }}s</span>
                                                @endif
                                            </div>
                                            <span class="rounded-lg bg-brand-50 px-3 py-1 font-bold text-brand-700">
                                                {{ $item->sets ?: 3 }} × {{ $item->reps ?: '8-12' }}
                                            </span>
                                        </li>
                                    @endforeach
                                </ul>
                            </article>
                        @endforeach
                    </div>
                </div>
            @empty
                <div class="public-surface-premium p-8 text-center">
                    <p class="text-slate-600">Open this Workout Book inside the Gym Atlas Member App on iOS or Android to start tracking.</p>
                </div>
            @endforelse
        </div>
    </section>

    @if ($relatedBooks->isNotEmpty())
        <section class="ops-section bg-slate-50">
            <div class="public-container-wide">
                <h2 class="text-2xl font-bold text-slate-950">More free Workout Books</h2>
                <div class="mt-6 grid gap-5 md:grid-cols-3">
                    @foreach ($relatedBooks as $rel)
                        <a href="{{ route('public.workout-books.show', $rel->slug) }}" class="public-surface-premium p-5 hover:-translate-y-0.5 transition">
                            <span class="text-xs font-bold uppercase tracking-wider text-brand-600">{{ $rel->days_per_week }} days/week</span>
                            <h3 class="mt-2 text-lg font-bold text-slate-950">{{ $rel->name }}</h3>
                        </a>
                    @endforeach
                </div>
            </div>
        </section>
    @endif
</x-public.layouts.app>
