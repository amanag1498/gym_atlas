@php
    use Illuminate\Support\Str;

    $steps = collect(preg_split('/\r\n|\r|\n/', (string) $exercise->instructions))
        ->map(fn ($line) => trim(preg_replace('/^\d+[\).\-\s]+/', '', trim((string) $line))))
        ->filter()
        ->values();

    $canonicalUrl = route('public.exercises.show', ['exercise' => $exercise->id, 'slug' => $slug ?: Str::slug($exercise->name)]);

    $breadcrumbSchema = [
        '@context' => 'https://schema.org',
        '@type' => 'BreadcrumbList',
        'itemListElement' => [
            ['@type' => 'ListItem', 'position' => 1, 'name' => 'Home', 'item' => route('public.home')],
            ['@type' => 'ListItem', 'position' => 2, 'name' => 'Exercises', 'item' => route('public.exercises.index')],
            ['@type' => 'ListItem', 'position' => 3, 'name' => $exercise->name, 'item' => $canonicalUrl],
        ],
    ];

    $schemas = [$breadcrumbSchema];
    if ($steps->isNotEmpty()) {
        $schemas[] = [
            '@context' => 'https://schema.org',
            '@type' => 'HowTo',
            'name' => 'How to perform '.$exercise->name,
            'description' => Str::limit(strip_tags((string) $exercise->instructions), 220),
            'step' => $steps->map(fn (string $text, int $idx): array => [
                '@type' => 'HowToStep',
                'position' => $idx + 1,
                'text' => $text,
            ])->all(),
        ];
    }

    $targetLabel = Str::title($exercise->target_muscle ?: $exercise->muscle_group ?: $exercise->body_part ?: 'Strength');
@endphp

<x-public.layouts.app
    :page-title="$exercise->name.' — Muscles Worked, Equipment & Form Guide'"
    :page-description="'Learn how to do '.$exercise->name.'. Target muscle: '.$targetLabel.'. Equipment: '.($exercise->equipment ? Str::title($exercise->equipment) : 'Gym').'. Track sets and PRs free in Gym Atlas.'"
    :canonical="$canonicalUrl"
    :schemas="$schemas"
>
    <section class="ops-hero">
        <div class="public-container-wide">
            <nav aria-label="Breadcrumb" class="mb-5 flex flex-wrap items-center gap-2 text-xs font-semibold text-slate-400">
                <a href="{{ route('public.home') }}" class="hover:text-white">Home</a>
                <span>/</span>
                <a href="{{ route('public.exercises.index') }}" class="hover:text-white">Exercises</a>
                <span>/</span>
                <span class="text-cyan-300">{{ $exercise->name }}</span>
            </nav>
            <div class="atlas-pill-bar">
                @if ($exercise->target_muscle || $exercise->muscle_group)
                    <span class="atlas-platform-pill is-accent">{{ Str::title($exercise->target_muscle ?: $exercise->muscle_group) }}</span>
                @endif
                @if ($exercise->equipment)
                    <span class="atlas-platform-pill">{{ Str::title($exercise->equipment) }}</span>
                @endif
                @if ($exercise->difficulty)
                    <span class="atlas-platform-pill">{{ Str::title($exercise->difficulty) }}</span>
                @endif
            </div>
            <h1 class="ops-title mt-3">{{ $exercise->name }}</h1>
            <p class="ops-lede mt-5">Add {{ $exercise->name }} to unlimited custom workout splits, log sets and weights, and track your Personal Records for ₹0 inside the Gym Atlas Member App on iOS and Android.</p>
            <div class="mt-8 flex flex-wrap gap-3">
                <a href="{{ route('public.workout-tracker-app') }}" class="public-button public-button-primary">Track this exercise free</a>
                <a href="{{ route('public.tools') }}#onerm-calc" class="public-button border border-white/20 bg-white/10 text-white hover:bg-white/15 hover:text-white">Estimate 1RM working sets</a>
            </div>
        </div>
    </section>

    <section class="ops-section bg-white">
        <div class="public-container-wide grid gap-10 lg:grid-cols-[1.15fr_.85fr]">
            <div>
                <p class="public-kicker">Step-by-step execution</p>
                <h2 class="mt-3 text-3xl font-semibold tracking-[-.035em] text-slate-950">How to perform {{ $exercise->name }}</h2>

                @if ($steps->isNotEmpty())
                    <ol class="mt-7 space-y-4">
                        @foreach ($steps as $step)
                            <li class="public-surface-premium flex gap-4 p-5">
                                <span class="inline-flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-brand-50 text-sm font-bold text-brand-700">{{ $loop->iteration }}</span>
                                <p class="leading-7 text-slate-700">{{ $step }}</p>
                            </li>
                        @endforeach
                    </ol>
                @else
                    <p class="mt-5 leading-8 text-slate-600">Perform controlled reps through a comfortable range of motion, keep tension on the target muscle, and log your sets and weights consistently to track progression.</p>
                @endif
            </div>

            <aside class="space-y-5">
                <div class="public-surface-premium p-6">
                    <p class="public-kicker">Exercise profile</p>
                    <dl class="mt-4 divide-y divide-slate-200 text-sm">
                        @if ($exercise->body_part)
                            <div class="flex justify-between py-3"><dt class="font-semibold text-slate-600">Body part</dt><dd class="font-bold text-slate-950">{{ Str::title($exercise->body_part) }}</dd></div>
                        @endif
                        @if ($exercise->muscle_group)
                            <div class="flex justify-between py-3"><dt class="font-semibold text-slate-600">Muscle group</dt><dd class="font-bold text-slate-950">{{ Str::title($exercise->muscle_group) }}</dd></div>
                        @endif
                        @if ($exercise->target_muscle)
                            <div class="flex justify-between py-3"><dt class="font-semibold text-slate-600">Target muscle</dt><dd class="font-bold text-slate-950">{{ Str::title($exercise->target_muscle) }}</dd></div>
                        @endif
                        @if (! empty($exercise->secondary_muscles))
                            <div class="flex justify-between gap-4 py-3"><dt class="font-semibold text-slate-600">Secondary muscles</dt><dd class="text-right font-bold text-slate-950">{{ collect($exercise->secondary_muscles)->map(fn ($m) => Str::title((string) $m))->implode(', ') }}</dd></div>
                        @endif
                        @if ($exercise->equipment)
                            <div class="flex justify-between py-3"><dt class="font-semibold text-slate-600">Equipment</dt><dd class="font-bold text-slate-950">{{ Str::title($exercise->equipment) }}</dd></div>
                        @endif
                        @if ($exercise->movement_pattern)
                            <div class="flex justify-between py-3"><dt class="font-semibold text-slate-600">Movement pattern</dt><dd class="font-bold text-slate-950">{{ Str::title($exercise->movement_pattern) }}</dd></div>
                        @endif
                        @if ($exercise->aliases->isNotEmpty())
                            <div class="flex justify-between gap-4 py-3"><dt class="font-semibold text-slate-600">Also known as</dt><dd class="text-right font-medium text-slate-700">{{ $exercise->aliases->pluck('alias')->implode(', ') }}</dd></div>
                        @endif
                    </dl>
                </div>
            </aside>
        </div>
    </section>

    @if ($relatedExercises->isNotEmpty())
        <section class="ops-section bg-slate-50" aria-labelledby="related-ex-heading">
            <div class="public-container-wide">
                <h2 id="related-ex-heading" class="text-2xl font-bold text-slate-950">Related exercises for {{ $targetLabel }}</h2>
                <div class="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
                    @foreach ($relatedExercises as $rel)
                        <a href="{{ route('public.exercises.show', ['exercise' => $rel->id, 'slug' => Str::slug($rel->name) ?: 'exercise']) }}" class="public-surface-premium p-5 hover:-translate-y-0.5 transition">
                            <span class="text-xs font-bold uppercase tracking-wider text-brand-600">{{ Str::title($rel->equipment ?: 'Exercise') }}</span>
                            <h3 class="mt-2 text-lg font-bold text-slate-950">{{ $rel->name }}</h3>
                        </a>
                    @endforeach
                </div>
            </div>
        </section>
    @endif
</x-public.layouts.app>
