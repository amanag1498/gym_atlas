@extends('layouts.panel')

@php $panelFullWidth = true; $gymRoute = ['gym' => $gym->id]; @endphp

@section('content')
<div class="space-y-6">
    <header class="flex flex-col gap-3 border-b border-slate-200 pb-5 sm:flex-row sm:items-end sm:justify-between dark:border-slate-800">
        <div>
            <h2 class="text-2xl font-semibold tracking-tight text-slate-950 dark:text-white">Member rewards</h2>
            <p class="mt-1 text-sm text-slate-600 dark:text-slate-400">Manage earning days, achievements, and perks for {{ $gym->name }}.</p>
        </div>
        <x-action-button as="a" variant="secondary" href="{{ route('web.gym.audit-logs.index', $gymRoute) }}">View audit history</x-action-button>
    </header>

    <x-premium-card class="p-5">
        <div class="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
            <div>
                <div class="flex items-center gap-2"><h3 class="panel-section-title">Gym rewards</h3><x-status-badge :label="$globalEnabled && $gymEnabled ? 'Live' : 'Paused'" :tone="$globalEnabled && $gymEnabled ? 'success' : 'warning'" /></div>
                <p class="panel-section-copy">{{ $globalEnabled ? 'Members can earn points here when this gym is enabled.' : 'The platform launch gate is off. You can prepare closure days and perks now.' }}</p>
                @if($launchAt)<p class="mt-2 text-xs text-slate-500">Platform launch: {{ $launchAt }} IST</p>@endif
            </div>
            <form method="POST" action="{{ route('web.gym.rewards.settings.update', $gymRoute) }}" class="flex flex-wrap items-center gap-3">
                @csrf @method('PUT')
                <label for="gym_enabled" class="sr-only">Gym rewards setting</label>
                <select id="gym_enabled" name="gym_enabled" class="panel-input min-w-[160px]">
                    <option value="1" @selected($gymEnabled)>Enabled for this gym</option>
                    <option value="0" @selected(!$gymEnabled)>Disabled for this gym</option>
                </select>
                <x-action-button type="submit">Save setting</x-action-button>
            </form>
        </div>
    </x-premium-card>

    <div class="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <x-stat-card label="Active members" :value="number_format($summary['active_members'])" hint="Eligible for gym rewards" tone="sky" />
        <x-stat-card label="Gym points issued" :value="number_format($summary['gym_points'])" hint="Active awards across history" tone="sky" />
        <x-stat-card label="Owner awards" :value="number_format($summary['owner_awards'])" hint="Active achievement awards" tone="sky" />
        <x-stat-card label="Gym referrals" :value="number_format($summary['referrals'])" hint="Completed conversions" tone="sky" />
    </div>

    <div class="grid items-start gap-6 xl:grid-cols-2">
        <x-premium-card class="p-5">
            <h3 class="panel-section-title">Weekly closed days</h3>
            <p class="panel-section-copy">A closed day is skipped when attendance streaks are calculated.</p>
            <div class="mt-4 space-y-4">
                @forelse($branches as $branch)
                    <form method="POST" action="{{ route('web.gym.rewards.branches.weekly-off.update', ['branch' => $branch->id] + $gymRoute) }}" class="panel-card-muted space-y-3 p-4">
                        @csrf @method('PUT')
                        <h4 class="font-semibold text-slate-950 dark:text-white">{{ $branch->name }}</h4>
                        <fieldset>
                            <legend class="sr-only">Closed weekdays for {{ $branch->name }}</legend>
                            <div class="flex flex-wrap gap-3">
                                @foreach(['monday','tuesday','wednesday','thursday','friday','saturday','sunday'] as $day)
                                    <label class="inline-flex items-center gap-2 text-sm text-slate-700 dark:text-slate-300"><input type="checkbox" name="weekly_off[]" value="{{ $day }}" @checked(in_array($day, $branch->weekly_off ?? [], true)) class="rounded border-slate-300 text-teal-600">{{ ucfirst(substr($day, 0, 3)) }}</label>
                                @endforeach
                            </div>
                        </fieldset>
                        <x-action-button type="submit" variant="secondary">Save {{ $branch->name }}</x-action-button>
                    </form>
                @empty
                    <x-empty-state title="No branches yet" message="Add a branch before setting weekly closed days." />
                @endforelse
            </div>
        </x-premium-card>

        <x-premium-card class="p-5">
            <h3 class="panel-section-title">Holiday and one-day closures</h3>
            <p class="panel-section-copy">Mark a full day closed for the whole gym or one branch.</p>
            <form method="POST" action="{{ route('web.gym.rewards.closures.store', $gymRoute) }}" class="mt-4 grid gap-3 sm:grid-cols-2">
                @csrf
                <div><label for="closed_on" class="panel-label">Date</label><input id="closed_on" type="date" name="closed_on" min="{{ now('Asia/Kolkata')->toDateString() }}" value="{{ old('closed_on') }}" required class="panel-input w-full"></div>
                <div><label for="branch_id" class="panel-label">Applies to</label><select id="branch_id" name="branch_id" class="panel-input w-full"><option value="">All branches</option>@foreach($branches as $branch)<option value="{{ $branch->id }}" @selected((string) old('branch_id') === (string) $branch->id)>{{ $branch->name }}</option>@endforeach</select></div>
                <div class="sm:col-span-2"><label for="closure_reason" class="panel-label">Reason</label><input id="closure_reason" name="reason" maxlength="200" value="{{ old('reason') }}" required placeholder="e.g. Diwali holiday" class="panel-input w-full"></div>
                <div class="sm:col-span-2"><x-action-button type="submit">Mark day closed</x-action-button></div>
            </form>
            <div class="mt-5 space-y-2">
                @forelse($closures as $closure)
                    <div class="panel-card-muted flex flex-wrap items-center justify-between gap-3 p-3">
                        <div class="min-w-0"><div class="font-semibold text-slate-950 dark:text-white">{{ $closure->closed_on->format('d M Y') }} · {{ $closure->branch?->name ?? 'All branches' }}</div><div class="text-sm text-slate-500">{{ $closure->reason }}</div></div>
                        <form method="POST" action="{{ route('web.gym.rewards.closures.destroy', ['closure' => $closure->id] + $gymRoute) }}" onsubmit="return confirm('Remove this closed day and recalculate affected rewards?')">@csrf @method('DELETE')<x-action-button type="submit" variant="danger">Remove</x-action-button></form>
                    </div>
                @empty
                    <p class="text-sm text-slate-500">No upcoming closures. Weekly closed days are listed alongside each branch.</p>
                @endforelse
            </div>
            @if($closures->hasPages())<div class="mt-4">{{ $closures->links() }}</div>@endif
        </x-premium-card>
    </div>

    <div class="grid items-start gap-6 xl:grid-cols-[minmax(0,1.2fr)_minmax(0,0.8fr)]">
        <x-premium-card class="p-5">
            <h3 class="panel-section-title">Reward an achievement</h3>
            <p class="panel-section-copy">Award 1–50 points per action, up to 100 per member each month.</p>
            <form method="GET" action="{{ route('web.gym.rewards.index') }}" class="mt-4 flex flex-wrap gap-2">
                <input type="hidden" name="gym" value="{{ $gym->id }}"><label for="member_search" class="sr-only">Find member by name or email</label>
                <input id="member_search" name="member_search" value="{{ $memberSearch }}" placeholder="Search active members" class="panel-input min-w-0 flex-1"><x-action-button type="submit" variant="secondary">Find member</x-action-button>
            </form>
            <form method="POST" action="{{ route('web.gym.rewards.awards.store', $gymRoute) }}" class="mt-4 grid gap-3 sm:grid-cols-2">
                @csrf
                <div class="sm:col-span-2"><label for="reward_member_id" class="panel-label">Member</label><select id="reward_member_id" name="member_id" required class="panel-input w-full"><option value="">Select active member</option>@foreach($members as $member)<option value="{{ $member->id }}" @selected((string) old('member_id') === (string) $member->id)>{{ $member->name }} · {{ $member->email }} · {{ max(0, 100 - (int) ($monthlySpent[$member->id] ?? 0)) }} points left this month</option>@endforeach</select></div>
                <div><label for="reward_points" class="panel-label">Points</label><input id="reward_points" type="number" name="points" min="1" max="50" value="{{ old('points', 10) }}" required class="panel-input w-full"></div>
                <div><label for="achievement_type" class="panel-label">Achievement</label><select id="achievement_type" name="achievement_type" class="panel-input w-full"><option value="challenge">Challenge</option><option value="milestone">Milestone</option><option value="community">Community</option><option value="other">Other</option></select></div>
                <div class="sm:col-span-2"><label for="reward_reason" class="panel-label">Reason</label><input id="reward_reason" name="reason" value="{{ old('reason') }}" minlength="5" maxlength="200" required placeholder="What did the member achieve?" class="panel-input w-full"></div>
                <input type="hidden" name="reference" value="{{ old('reference', (string) \Illuminate\Support\Str::uuid()) }}">
                <div class="sm:col-span-2"><x-action-button type="submit" :disabled="!$globalEnabled || !$gymEnabled || $members->isEmpty()">Award points</x-action-button></div>
            </form>
            @unless($globalEnabled && $gymEnabled)<p class="mt-3 text-sm text-amber-700 dark:text-amber-300">Awards open when the platform launch is active and this gym is enabled.</p>@endunless
        </x-premium-card>

        <x-premium-card class="p-5">
            <h3 class="panel-section-title">Public gym top ten</h3>
            <p class="panel-section-copy">Rolling 30-day gym points. Only members who chose public display appear here.</p>
            <ol class="mt-4 space-y-2">
                @forelse($leaderboard as $entry)
                    <li class="panel-card-muted flex items-center justify-between gap-3 p-3"><span class="min-w-0 truncate text-sm font-medium text-slate-950 dark:text-white">{{ $entry['rank'] }}. {{ $entry['display_name'] }}</span><strong class="text-sm">{{ $entry['points'] }} pts</strong></li>
                @empty
                    <li class="text-sm text-slate-500">No members have opted into this gym's board yet.</li>
                @endforelse
            </ol>
        </x-premium-card>
    </div>

    <x-table-wrapper class="overflow-hidden p-0">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800">
            <h3 class="panel-section-title">Gym point activity</h3>
            <p class="panel-section-copy">Check-ins, workouts, memberships, renewals, referrals, owner awards, and corrections recorded for this gym.</p>
        </div>
        @if($activity->count())
            <div class="overflow-x-auto"><table class="panel-table min-w-[720px]"><thead><tr><th>Member</th><th>Source</th><th>Points</th><th>Recorded</th></tr></thead><tbody>
                @foreach($activity as $event)
                    <tr>
                        <td>{{ $event->member?->name ?? 'Member' }}</td>
                        <td>{{ str($event->type)->replace('_', ' ')->title() }}@if($event->description)<div class="max-w-[350px] break-words text-xs text-slate-500">{{ $event->description }}</div>@endif</td>
                        <td class="font-semibold {{ $event->gym_points < 0 ? 'text-rose-700 dark:text-rose-300' : 'text-teal-700 dark:text-teal-300' }}">{{ $event->gym_points > 0 ? '+' : '' }}{{ $event->gym_points }}</td>
                        <td>{{ $event->created_at?->timezone('Asia/Kolkata')->format('d M Y, g:i A') }}</td>
                    </tr>
                @endforeach
            </tbody></table></div>
            <div class="border-t border-slate-200 px-5 py-4 dark:border-slate-800">{{ $activity->links() }}</div>
        @else<div class="p-5"><x-empty-state title="No gym point activity" message="Point events will appear here after members start earning at this gym." /></div>@endif
    </x-table-wrapper>

    <x-table-wrapper class="overflow-hidden p-0">
        <div class="border-b border-slate-200 px-5 py-4 dark:border-slate-800"><h3 class="panel-section-title">Achievement award history</h3><p class="panel-section-copy">Reversals keep the original award visible for review.</p></div>
        @if($awards->count())
            <div class="overflow-x-auto"><table class="panel-table min-w-[900px]"><thead><tr><th>Member</th><th>Achievement</th><th>Points</th><th>Awarded</th><th>Status / action</th></tr></thead><tbody>
                @foreach($awards as $event)
                    <tr><td>{{ $event->member?->name ?? 'Member' }}</td><td class="max-w-[320px] break-words">{{ $event->description }}<div class="text-xs text-slate-500">{{ ucfirst($event->metadata['achievement_type'] ?? 'Achievement') }}</div></td><td>{{ $event->gym_points }}</td><td>{{ $event->earned_at?->timezone('Asia/Kolkata')->format('d M Y, g:i A') }}<div class="text-xs text-slate-500">By {{ $event->actor?->name ?? 'Owner' }}</div></td><td>
                        @if($reversal = $reversals->get($event->id))<x-status-badge label="Reversed" tone="neutral" /><div class="mt-1 text-xs text-slate-500">{{ $reversal->description }} · {{ $reversal->actor?->name ?? 'Owner' }} · {{ $reversal->created_at?->timezone('Asia/Kolkata')->format('d M Y') }}</div>
                        @else<form method="POST" action="{{ route('web.gym.rewards.awards.reverse', ['event' => $event->id] + $gymRoute) }}" class="flex gap-2">@csrf<input name="reason" required minlength="5" maxlength="200" placeholder="Reason for reversal" aria-label="Reason to reverse award for {{ $event->member?->name ?? 'member' }}" class="panel-input min-w-[170px]"><x-action-button type="submit" variant="danger">Reverse</x-action-button></form>@endif
                    </td></tr>
                @endforeach
            </tbody></table></div><div class="px-5 py-4">{{ $awards->links() }}</div>
        @else<div class="p-5"><x-empty-state title="No achievement awards" message="Owner-issued awards will appear here after rewards are launched." /></div>@endif
    </x-table-wrapper>

    <div class="grid items-start gap-6 xl:grid-cols-2">
        <x-premium-card class="p-5">
            <h3 class="panel-section-title">Gym reward goals</h3>
            <p class="panel-section-copy">Create recurring or campaign goals for your members. Gym goals award gym points only.</p>
            <form method="POST" action="{{ route('web.gym.rewards.goals.store', $gymRoute) }}" class="mt-4 grid gap-3 sm:grid-cols-2">
                @csrf
                <div class="sm:col-span-2"><label for="gym_goal_title" class="panel-label">Goal title</label><input id="gym_goal_title" name="title" maxlength="100" required placeholder="e.g. Monthly 12-Visit Club" class="panel-input w-full"></div>
                <div><label for="gym_goal_metric" class="panel-label">Metric</label><select id="gym_goal_metric" name="metric_type" class="panel-input w-full"><option value="gym_visits">Gym visits</option><option value="in_gym_workouts">In-gym workouts</option><option value="daily_steps">Daily steps</option><option value="total_steps">Total steps</option></select></div>
                <div><label for="gym_goal_cadence" class="panel-label">Cadence</label><select id="gym_goal_cadence" name="cadence" class="panel-input w-full"><option value="weekly">Weekly</option><option value="monthly">Monthly</option><option value="daily">Daily</option><option value="date_range">Date range</option></select></div>
                <div><label for="gym_goal_target" class="panel-label">Target value</label><input id="gym_goal_target" type="number" name="target_value" min="1" max="1000000" required placeholder="12" class="panel-input w-full"></div>
                <div><label for="gym_goal_points" class="panel-label">Gym points reward</label><input id="gym_goal_points" type="number" name="points" min="1" max="200" required value="30" class="panel-input w-full"></div>
                <div><label for="gym_goal_starts_on" class="panel-label">Starts on (optional)</label><input id="gym_goal_starts_on" type="date" name="starts_on" class="panel-input w-full"></div>
                <div><label for="gym_goal_ends_on" class="panel-label">Ends on (optional)</label><input id="gym_goal_ends_on" type="date" name="ends_on" class="panel-input w-full"></div>
                <div class="sm:col-span-2"><label for="gym_goal_description" class="panel-label">Description (optional)</label><input id="gym_goal_description" name="description" maxlength="255" placeholder="Shown on member card" class="panel-input w-full"></div>
                <div class="sm:col-span-2"><x-action-button type="submit">Add gym goal</x-action-button></div>
            </form>
            <div class="mt-5 space-y-2">@forelse($goals as $goal)
                <div class="panel-card-muted flex flex-wrap items-center justify-between gap-3 p-3">
                    <div class="min-w-0">
                        <div class="font-semibold text-slate-950 dark:text-white">{{ $goal['title'] }} <x-status-badge :label="$goal['is_active'] ? 'Active' : 'Paused'" :tone="$goal['is_active'] ? 'success' : 'neutral'" /></div>
                        <div class="text-sm text-slate-500">{{ str($goal['metric_type'])->replace('_', ' ')->title() }} · Target {{ number_format($goal['target_value']) }} ({{ str($goal['cadence'])->replace('_', ' ') }}) · +{{ $goal['gym_points'] }} gym pts · {{ number_format($goal['completions_count']) }} completed</div>
                    </div>
                    <div class="flex flex-wrap items-center gap-2">
                        <form method="POST" action="{{ route('web.gym.rewards.goals.toggle', ['goal' => $goal['id']] + $gymRoute) }}">@csrf<x-action-button type="submit" variant="secondary">{{ $goal['is_active'] ? 'Pause' : 'Resume' }}</x-action-button></form>
                        <form method="POST" action="{{ route('web.gym.rewards.goals.destroy', ['goal' => $goal['id']] + $gymRoute) }}" onsubmit="return confirm('Remove this gym goal?')">@csrf @method('DELETE')<x-action-button type="submit" variant="danger">Remove</x-action-button></form>
                    </div>
                </div>
            @empty<p class="text-sm text-slate-500">No custom gym goals added yet.</p>@endforelse</div>
        </x-premium-card>

        <x-premium-card class="p-5">
            <h3 class="panel-section-title">Active platform goals</h3>
            <p class="panel-section-copy">Managed by platform admins. Members earn Global points from these goals across the platform.</p>
            <div class="mt-4 space-y-2">@forelse($globalGoals as $goal)
                <div class="panel-card-muted p-3">
                    <div class="font-semibold text-slate-950 dark:text-white">{{ $goal['title'] }}</div>
                    <div class="text-sm text-slate-500">{{ str($goal['metric_type'])->replace('_', ' ')->title() }} · Target {{ number_format($goal['target_value']) }} ({{ str($goal['cadence'])->replace('_', ' ') }}) · +{{ $goal['global_points'] }} global pts</div>
                </div>
            @empty<p class="text-sm text-slate-500">No active custom platform goals right now.</p>@endforelse</div>
        </x-premium-card>
    </div>

    <div class="grid items-start gap-6 xl:grid-cols-2">
        <x-premium-card class="p-5">
            <h3 class="panel-section-title">Gym-funded perks</h3><p class="panel-section-copy">Members unlock perks using their rolling 30-day gym points. Claiming does not spend points.</p>
            <form method="POST" action="{{ route('web.gym.rewards.perks.store', $gymRoute) }}" class="mt-4 grid gap-3 sm:grid-cols-2">@csrf
                <div class="sm:col-span-2"><label for="perk_title" class="panel-label">Perk title</label><input id="perk_title" name="title" maxlength="80" required class="panel-input w-full"></div>
                <div class="sm:col-span-2"><label for="perk_description" class="panel-label">What the member receives</label><input id="perk_description" name="description" maxlength="300" required class="panel-input w-full"></div>
                <div><label for="required_points" class="panel-label">Required points</label><input id="required_points" type="number" name="required_points" min="1" max="100000" required class="panel-input w-full"></div>
                <div><label for="claim_limit" class="panel-label">Claim limit (optional)</label><input id="claim_limit" type="number" name="claim_limit" min="1" max="100000" class="panel-input w-full"></div>
                <div class="sm:col-span-2"><x-action-button type="submit">Add perk</x-action-button></div>
            </form>
            <div class="mt-5 space-y-2">@forelse($perks as $perk)
                <div class="panel-card-muted flex flex-wrap items-center justify-between gap-3 p-3"><div class="min-w-0"><div class="font-semibold text-slate-950 dark:text-white">{{ $perk->title }} <x-status-badge :label="$perk->is_active ? 'Active' : 'Disabled'" :tone="$perk->is_active ? 'success' : 'neutral'" /></div><p class="text-sm text-slate-500">{{ $perk->required_points }} points · {{ $perk->description }}</p></div>
                @if($perk->is_active)<form method="POST" action="{{ route('web.gym.rewards.perks.disable', ['perk' => $perk->id] + $gymRoute) }}" onsubmit="return confirm('Disable this perk? Existing claims will remain.')">@csrf<x-action-button type="submit" variant="danger">Disable</x-action-button></form>@endif</div>
            @empty<p class="text-sm text-slate-500">No perks have been added.</p>@endforelse</div>
        </x-premium-card>

        <div class="space-y-6">
            <x-premium-card class="p-5"><h3 class="panel-section-title">Recent perk claims</h3><div class="mt-4 space-y-2">@forelse($claims as $claim)
                <div class="panel-card-muted flex flex-wrap items-center justify-between gap-3 p-3"><div class="text-sm"><strong>{{ $claim->member_name }}</strong> · {{ $claim->perk_title }}<div class="text-slate-500">{{ ucfirst($claim->status) }}</div></div>@if($claim->status === 'pending')<form method="POST" action="{{ route('web.gym.rewards.claims.fulfill', ['claim' => $claim->id] + $gymRoute) }}">@csrf<x-action-button type="submit" variant="secondary">Mark fulfilled</x-action-button></form>@endif</div>
            @empty<p class="text-sm text-slate-500">No perk claims yet.</p>@endforelse</div>@if($claims->hasPages())<div class="mt-4">{{ $claims->links() }}</div>@endif</x-premium-card>
            <x-premium-card class="p-5"><h3 class="panel-section-title">Gym referral conversions</h3><div class="mt-4 space-y-2">@forelse($conversions as $conversion)
                <div class="panel-card-muted p-3 text-sm"><strong>{{ $conversion->inviter_name }}</strong> invited {{ $conversion->invitee_name }}<div class="text-slate-500">{{ \Carbon\Carbon::parse($conversion->awarded_at)->format('d M Y') }}</div></div>
            @empty<p class="text-sm text-slate-500">No completed gym referrals yet.</p>@endforelse</div>@if($conversions->hasPages())<div class="mt-4">{{ $conversions->links() }}</div>@endif</x-premium-card>
        </div>
    </div>
</div>
@endsection
