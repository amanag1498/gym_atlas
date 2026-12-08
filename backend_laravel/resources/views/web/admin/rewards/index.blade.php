@extends('layouts.panel')

@php $panelFullWidth = true; @endphp

@section('content')
<div class="space-y-6">
    <header class="flex flex-col gap-4 border-b border-slate-200 pb-5 sm:flex-row sm:items-end sm:justify-between dark:border-slate-800">
        <div>
            <h2 class="text-2xl font-semibold tracking-tight text-slate-950 dark:text-white">Member rewards</h2>
            <p class="mt-1 text-sm text-slate-600 dark:text-slate-400">Monitor rewards across gyms and control each gym's participation.</p>
        </div>
        <x-action-button as="a" variant="secondary" href="{{ route('web.admin.audit-logs.index') }}">View audit history</x-action-button>
    </header>

    <x-premium-card class="p-5">
        <div class="flex flex-wrap items-center gap-3">
            <h3 class="panel-section-title">Platform launch</h3>
            <x-status-badge :label="$globalEnabled ? 'Live' : ($configuredEnabled ? 'Scheduled' : 'Off')" :tone="$globalEnabled ? 'success' : 'warning'" />
        </div>
        <p class="panel-section-copy">The server controls the global launch through MEMBER_REWARDS_ENABLED and MEMBER_REWARDS_LAUNCH_AT. Gym switches can be prepared here before launch.</p>
        @if($launchAt)<p class="mt-2 text-sm text-slate-500 dark:text-slate-400">Launch time: {{ $launchAt }} IST</p>@endif
    </x-premium-card>

    <div class="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <x-stat-card label="Gyms" :value="number_format($totals['gyms'])" hint="On the platform" tone="sky" />
        <x-stat-card label="Participating gyms" :value="number_format($totals['enabled_gyms'])" hint="Gym setting enabled" tone="sky" />
        <x-stat-card label="Active point awards" :value="number_format($totals['awards'])" hint="Global awards after reversals" tone="sky" />
        <x-stat-card label="Pending perk claims" :value="number_format($totals['pending_claims'])" hint="Awaiting gym fulfillment" tone="sky" />
    </div>

    <x-premium-card class="p-5">
        <form method="GET" action="{{ route('web.admin.rewards.index') }}" class="flex flex-wrap gap-2">
            <label for="reward_gym_search" class="sr-only">Search gyms</label>
            <input id="reward_gym_search" name="search" value="{{ $search }}" placeholder="Search gyms by name" class="panel-input min-w-0 flex-1" />
            <x-action-button type="submit" variant="secondary">Search</x-action-button>
            @if($search !== '')<x-action-button as="a" variant="secondary" href="{{ route('web.admin.rewards.index') }}">Clear</x-action-button>@endif
        </form>
    </x-premium-card>

    <x-premium-card class="p-5">
        <div class="flex flex-wrap items-center justify-between gap-3">
            <div>
                <h3 class="panel-section-title">Global reward goals</h3>
                <p class="panel-section-copy">Set platform-wide goals that award Global points across all members.</p>
            </div>
        </div>
        <form method="POST" action="{{ route('web.admin.rewards.goals.store') }}" class="mt-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            @csrf
            <div class="sm:col-span-2 lg:col-span-1"><label for="global_goal_title" class="panel-label">Goal title</label><input id="global_goal_title" name="title" maxlength="100" required placeholder="e.g. 50k Weekly Step Sprint" class="panel-input w-full"></div>
            <div><label for="global_goal_metric" class="panel-label">Metric</label><select id="global_goal_metric" name="metric_type" class="panel-input w-full"><option value="daily_steps">Daily steps</option><option value="total_steps">Total steps</option><option value="gym_visits">Gym visits</option><option value="in_gym_workouts">In-gym workouts</option></select></div>
            <div><label for="global_goal_cadence" class="panel-label">Cadence</label><select id="global_goal_cadence" name="cadence" class="panel-input w-full"><option value="weekly">Weekly</option><option value="monthly">Monthly</option><option value="daily">Daily</option><option value="date_range">Date range</option></select></div>
            <div><label for="global_goal_target" class="panel-label">Target value</label><input id="global_goal_target" type="number" name="target_value" min="1" max="1000000" required placeholder="50000" class="panel-input w-full"></div>
            <div><label for="global_goal_points" class="panel-label">Global points reward</label><input id="global_goal_points" type="number" name="points" min="1" max="200" required value="25" class="panel-input w-full"></div>
            <div><label for="global_goal_description" class="panel-label">Description (optional)</label><input id="global_goal_description" name="description" maxlength="255" placeholder="Shown on member card" class="panel-input w-full"></div>
            <div><label for="global_goal_starts_on" class="panel-label">Starts on (for date range)</label><input id="global_goal_starts_on" type="date" name="starts_on" class="panel-input w-full"></div>
            <div><label for="global_goal_ends_on" class="panel-label">Ends on (for date range)</label><input id="global_goal_ends_on" type="date" name="ends_on" class="panel-input w-full"></div>
            <div class="flex items-end"><x-action-button type="submit">Add global goal</x-action-button></div>
        </form>
        <div class="mt-5 space-y-2">
            @forelse($goals as $goal)
                <div class="panel-card-muted flex flex-wrap items-center justify-between gap-3 p-3">
                    <div class="min-w-0">
                        <div class="font-semibold text-slate-950 dark:text-white">{{ $goal['title'] }} <x-status-badge :label="$goal['is_active'] ? 'Active' : 'Paused'" :tone="$goal['is_active'] ? 'success' : 'neutral'" /></div>
                        <div class="text-sm text-slate-500">{{ str($goal['metric_type'])->replace('_', ' ')->title() }} · Target {{ number_format($goal['target_value']) }} ({{ str($goal['cadence'])->replace('_', ' ') }}) · +{{ $goal['global_points'] }} global pts · {{ number_format($goal['completions_count']) }} completed</div>
                        @if(!empty($goal['description']))<div class="text-xs text-slate-500">{{ $goal['description'] }}</div>@endif
                    </div>
                    <div class="flex flex-wrap items-center gap-2">
                        <form method="POST" action="{{ route('web.admin.rewards.goals.toggle', $goal['id']) }}">@csrf<x-action-button type="submit" variant="secondary">{{ $goal['is_active'] ? 'Pause' : 'Resume' }}</x-action-button></form>
                        <form method="POST" action="{{ route('web.admin.rewards.goals.destroy', $goal['id']) }}" onsubmit="return confirm('Remove this global goal?')">@csrf @method('DELETE')<x-action-button type="submit" variant="danger">Remove</x-action-button></form>
                    </div>
                </div>
            @empty
                <p class="text-sm text-slate-500">No custom global goals created yet.</p>
            @endforelse
        </div>
    </x-premium-card>

    <x-table-wrapper class="overflow-hidden p-0">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800">
            <h3 class="panel-section-title">Gym participation</h3>
            <p class="panel-section-copy">Points shown are active gym points across history. Member rankings use a rolling 30-day window.</p>
        </div>
        @if($gyms->count())
            <div class="overflow-x-auto">
                <table class="panel-table min-w-[800px]">
                    <thead><tr><th>Gym</th><th>Owner</th><th>Gym points</th><th>Point awards</th><th>Pending claims</th><th>Rewards</th></tr></thead>
                    <tbody>
                    @foreach($gyms as $gym)
                        @php $enabled = in_array($gym->id, $enabledIds); @endphp
                        <tr>
                            <td><a class="font-semibold text-teal-700 hover:underline dark:text-teal-300" href="{{ route('web.admin.rewards.gyms.show', $gym) }}">{{ $gym->name }}</a></td>
                            <td>{{ $gym->owner?->name ?? 'Unassigned' }}</td>
                            <td>{{ number_format((int) ($points[$gym->id]->points ?? 0)) }}</td>
                            <td>{{ number_format((int) ($points[$gym->id]->awards ?? 0)) }}</td>
                            <td>{{ number_format((int) ($claims[$gym->id] ?? 0)) }}</td>
                            <td>
                                <form method="POST" action="{{ route('web.admin.rewards.gyms.update', $gym) }}" class="flex items-center gap-2">
                                    @csrf @method('PUT')
                                    <label for="gym_rewards_{{ $gym->id }}" class="sr-only">Rewards for {{ $gym->name }}</label>
                                    <select id="gym_rewards_{{ $gym->id }}" name="gym_enabled" class="panel-input min-w-[105px]"><option value="1" @selected($enabled)>Enabled</option><option value="0" @selected(!$enabled)>Disabled</option></select>
                                    <x-action-button type="submit" variant="secondary">Save</x-action-button>
                                </form>
                            </td>
                        </tr>
                    @endforeach
                    </tbody>
                </table>
            </div>
            <div class="border-t border-slate-200 px-5 py-4 dark:border-slate-800">{{ $gyms->links() }}</div>
        @else
            <div class="p-5"><x-empty-state title="No gyms found" message="Try another gym name or clear the search." /></div>
        @endif
    </x-table-wrapper>

    <x-table-wrapper class="overflow-hidden p-0">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800">
            <h3 class="panel-section-title">Recent gym point activity</h3>
            <p class="panel-section-copy">A cross-gym view of recent awards. Personal reward details stay in the gym workspace.</p>
        </div>
        @if($recent->isNotEmpty())
            <div class="overflow-x-auto"><table class="panel-table min-w-[600px]"><thead><tr><th>Gym</th><th>Event</th><th>Gym points</th><th>When</th></tr></thead><tbody>
                @foreach($recent as $event)
                    <tr><td><a class="font-medium text-teal-700 hover:underline dark:text-teal-300" href="{{ route('web.admin.rewards.gyms.show', $event->gym_id) }}">{{ $recentGymNames[$event->gym_id] ?? 'Gym #'.$event->gym_id }}</a></td><td>{{ str_replace('_', ' ', ucfirst($event->type)) }}</td><td>+{{ $event->gym_points }}</td><td>{{ $event->earned_at?->timezone('Asia/Kolkata')->format('d M Y, g:i A') }}</td></tr>
                @endforeach
            </tbody></table></div>
        @else
            <div class="p-5"><x-empty-state title="No gym points yet" message="Gym point awards will appear after rewards are launched and earned." /></div>
        @endif
    </x-table-wrapper>
</div>
@endsection
