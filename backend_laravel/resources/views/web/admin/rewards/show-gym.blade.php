@extends('layouts.panel')

@php $panelFullWidth = true; @endphp

@section('content')
<div class="space-y-6">
    <header class="flex flex-col gap-4 border-b border-slate-200 pb-5 sm:flex-row sm:items-end sm:justify-between dark:border-slate-800">
        <div>
            <a class="text-sm font-medium text-teal-700 hover:underline dark:text-teal-300" href="{{ route('web.admin.rewards.index') }}">← All gym rewards</a>
            <h2 class="mt-2 text-2xl font-semibold tracking-tight text-slate-950 dark:text-white">{{ $gym->name }} rewards</h2>
            <p class="mt-1 text-sm text-slate-600 dark:text-slate-400">Owner: {{ $gym->owner?->name ?? 'Unassigned' }} · Review this gym's points and pending claims.</p>
        </div>
        <x-action-button as="a" variant="secondary" href="{{ route('web.admin.gyms.show', $gym) }}">View gym profile</x-action-button>
    </header>

    <x-premium-card class="p-5">
        <div class="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
            <div>
                <div class="flex items-center gap-2"><h3 class="panel-section-title">Gym participation</h3><x-status-badge :label="$globalEnabled && $gymEnabled ? 'Live' : 'Paused'" :tone="$globalEnabled && $gymEnabled ? 'success' : 'warning'" /></div>
                <p class="panel-section-copy">The server launch gate must also be live for members to earn points. Changing this gym setting is recorded in the audit log.</p>
            </div>
            <form method="POST" action="{{ route('web.admin.rewards.gyms.update', $gym) }}" class="flex flex-wrap items-center gap-2">
                @csrf @method('PUT')
                <label for="gym_enabled" class="sr-only">Rewards for {{ $gym->name }}</label>
                <select id="gym_enabled" name="gym_enabled" class="panel-input min-w-[130px]"><option value="1" @selected($gymEnabled)>Enabled</option><option value="0" @selected(!$gymEnabled)>Disabled</option></select>
                <x-action-button type="submit">Save setting</x-action-button>
            </form>
        </div>
    </x-premium-card>

    <div class="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <x-stat-card label="Active members" :value="number_format($summary['active_members'])" hint="Current gym memberships" tone="sky" />
        <x-stat-card label="Lifetime gym points" :value="number_format($summary['lifetime_points'])" hint="Active awards after reversals" tone="sky" />
        <x-stat-card label="Last 30 days" :value="number_format($summary['rolling_points'])" hint="Active gym points earned" tone="sky" />
        <x-stat-card label="Pending claims" :value="number_format($summary['pending_claims'])" hint="Gym owner to fulfill" tone="sky" />
    </div>

    <x-premium-card class="p-5">
        <div><h3 class="panel-section-title">Filter point history</h3><p class="panel-section-copy">Find a member or review one reward source. Reversals remain visible as separate entries.</p></div>
        <form method="GET" action="{{ route('web.admin.rewards.gyms.show', $gym) }}" class="mt-4 flex flex-wrap items-end gap-3">
            <div class="min-w-[220px] flex-1"><label for="reward_member_search" class="panel-label">Member name or email</label><input id="reward_member_search" name="member" value="{{ $memberSearch }}" class="panel-input w-full" /></div>
            <div class="min-w-[200px]"><label for="reward_source" class="panel-label">Point source</label><select id="reward_source" name="type" class="panel-input w-full"><option value="">All sources</option>@foreach($types as $source)<option value="{{ $source }}" @selected($type === $source)>{{ str($source)->replace('_', ' ')->title() }}</option>@endforeach</select></div>
            <x-action-button type="submit">Apply filters</x-action-button>
            @if($memberSearch !== '' || $type !== '')<x-action-button as="a" variant="secondary" href="{{ route('web.admin.rewards.gyms.show', $gym) }}">Clear</x-action-button>@endif
        </form>
    </x-premium-card>

    <x-table-wrapper class="overflow-hidden p-0">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800"><h3 class="panel-section-title">Point history</h3><p class="panel-section-copy">Gym points are shown alongside the global points recorded for the same event.</p></div>
        @if($events->count())
            <div class="overflow-x-auto"><table class="panel-table min-w-[900px]"><thead><tr><th>Member</th><th>Source</th><th>Gym</th><th>Global</th><th>Recorded</th><th>Status</th></tr></thead><tbody>
                @foreach($events as $event)
                    <tr>
                        <td>{{ $event->member?->name ?? 'Member' }}<div class="text-xs text-slate-500">{{ $event->member?->email }}</div></td>
                        <td>{{ str($event->type)->replace('_', ' ')->title() }}@if($event->description)<div class="max-w-[300px] break-words text-xs text-slate-500">{{ $event->description }}</div>@endif</td>
                        <td class="font-semibold">{{ $event->gym_points > 0 ? '+' : '' }}{{ $event->gym_points }}</td>
                        <td>{{ $event->global_points > 0 ? '+' : '' }}{{ $event->global_points }}</td>
                        <td>{{ $event->created_at?->timezone('Asia/Kolkata')->format('d M Y, g:i A') }}</td>
                        <td>
                            @if($event->reversal_of_event_id)
                                <x-status-badge label="Reversal" tone="warning" />
                            @elseif(in_array($event->id, $reversedIds, true))
                                <x-status-badge label="Reversed" tone="neutral" />
                            @else
                                <x-status-badge label="Active" tone="success" />
                            @endif
                            @if($event->actor)<div class="mt-1 text-xs text-slate-500">By {{ $event->actor->name }}</div>@endif
                        </td>
                    </tr>
                @endforeach
            </tbody></table></div>
            <div class="border-t border-slate-200 px-5 py-4 dark:border-slate-800">{{ $events->links() }}</div>
        @else<div class="p-5"><x-empty-state title="No point events found" message="Try a different member or source filter. New awards will appear here when earned." /></div>@endif
    </x-table-wrapper>

    <x-table-wrapper class="overflow-hidden p-0">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800"><h3 class="panel-section-title">Pending perk claims</h3><p class="panel-section-copy">The gym owner fulfills these claims in the gym rewards workspace.</p></div>
        @if($claims->count())
            <div class="overflow-x-auto"><table class="panel-table min-w-[540px]"><thead><tr><th>Member</th><th>Perk</th><th>Claimed</th></tr></thead><tbody>
                @foreach($claims as $claim)<tr><td>{{ $claim->member_name }}</td><td>{{ $claim->perk_title }}</td><td>{{ \Carbon\Carbon::parse($claim->created_at)->timezone('Asia/Kolkata')->format('d M Y, g:i A') }}</td></tr>@endforeach
            </tbody></table></div>
            <div class="border-t border-slate-200 px-5 py-4 dark:border-slate-800">{{ $claims->links() }}</div>
        @else<div class="p-5"><x-empty-state title="No pending claims" message="New member perk claims will appear here until the gym owner fulfills them." /></div>@endif
    </x-table-wrapper>
</div>
@endsection
