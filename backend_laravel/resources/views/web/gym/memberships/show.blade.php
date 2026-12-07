@extends('layouts.panel')

@section('content')
    @php
        $latestPayment = $membership->payments->where('status', 'recorded')->sortByDesc('paid_at')->first();
        $paymentModes = ['cash' => 'Cash', 'upi' => 'UPI', 'card' => 'Card', 'bank' => 'Bank'];
        $isCancelled = $membership->status === 'cancelled';
        $isFrozen = $membership->status === 'frozen';
        $isExpired = $membership->status === 'expired'
            || ($membership->status === 'active' && $membership->expiry_date && $membership->expiry_date->isPast());
        $isSupersededExpired = $isExpired && (
            $membership->renewed_by_membership_id !== null
            || (bool) $membership->getAttribute('has_newer_operational_cycle')
        );
        $canPause = $membership->status === 'active' && ! $isExpired;
        $hasDue = (float) $membership->due_amount > 0;
        $hasCredit = (float) $membership->due_amount < 0;
        $creditAmount = abs((float) $membership->due_amount);
        $plan = $membership->membershipPlan;
        $focusLifecycle = request('flow') === 'lifecycle';
        $lifecycleAction = request('action');
        $renewalStartDate = optional($membership->expiry_date)->copy()?->addDay() ?? today();
        if ($renewalStartDate->lt(today())) {
            $renewalStartDate = today();
        }
        $renewalProjectedEnd = $renewalStartDate->copy()->addDays((int) ($plan?->duration_days ?? 0));
        $renewDefaultPlanPrice = (float) ($plan?->plan_price ?? $membership->default_plan_price);
        $renewCustomFeeEnabled = (bool) old('custom_fee_enabled', $membership->custom_fee_enabled);
        $renewCustomFeeAmount = old('custom_fee_amount', $membership->custom_fee_enabled ? (float) $membership->custom_fee_amount : $renewDefaultPlanPrice);
        $renewDiscountType = (string) old('discount_type', $membership->discount_type ?? 'none');
        $renewDiscountAmount = old('discount_amount', (float) $membership->discount_amount);
        $renewPtCustomFee = old('pt_custom_fee', (float) $membership->pt_custom_fee);
        $renewCustomFeeReason = old('custom_fee_reason', $membership->custom_fee_reason ?: ($membership->custom_fee_enabled ? 'Carried forward from previous cycle' : ''));
        $renewEffectiveBase = $renewCustomFeeEnabled ? (float) $renewCustomFeeAmount : $renewDefaultPlanPrice;
        $renewDiscountValue = match ($renewDiscountType) {
            'percentage' => round($renewEffectiveBase * ((float) $renewDiscountAmount / 100), 2),
            'fixed' => (float) $renewDiscountAmount,
            default => 0.0,
        };
        $renewPayable = max(0, round(($renewEffectiveBase - $renewDiscountValue) + (float) $renewPtCustomFee, 2));
        $renewAmountPaid = (float) old('amount_paid', 0);
        $renewBalanceDue = round($renewPayable - $renewAmountPaid, 2);
        $recurringCommissionsCount = $commissionAllocations->where('recurrence', 'recurring')->count();
        $hasPreviousCommercialAdjustments = (bool) $membership->custom_fee_enabled
            || (float) $membership->pt_custom_fee > 0
            || (float) $membership->discount_amount > 0
            || $recurringCommissionsCount > 0;
        $openRenewPricingOverrides = $renewCustomFeeEnabled
            || ($renewDiscountType !== 'none' && (float) $renewDiscountAmount > 0)
            || $errors->hasAny(['custom_fee_enabled', 'custom_fee_amount', 'discount_type', 'discount_amount', 'custom_fee_reason']);
        $overviewHref = route('web.gym.memberships.show', ['membership' => $membership->id] + request()->except(['flow', 'action']));
        $workspaceHref = route('web.gym.memberships.show', ['membership' => $membership->id] + request()->except('action') + ['flow' => 'lifecycle']);
        $lifecycleHref = fn (string $action, string $anchor) => route('web.gym.memberships.show', [
            'membership' => $membership->id,
            ...request()->only(['gym', 'branch']),
            'flow' => 'lifecycle',
            'action' => $action,
        ]).'#'.$anchor;
    @endphp

    <div class="space-y-6">
        @if ($focusLifecycle)
            <section class="overflow-hidden rounded-[28px] border border-slate-200 bg-white shadow-sm dark:border-slate-800 dark:bg-slate-950">
                <div class="flex flex-col gap-5 bg-linear-to-br from-slate-950 via-slate-900 to-sky-950 px-5 py-5 text-white sm:px-6 lg:flex-row lg:items-center lg:justify-between">
                    <div class="min-w-0">
                        <a href="{{ $overviewHref }}" class="inline-flex items-center gap-2 text-sm font-semibold text-slate-300 transition hover:text-white"><i class="ti ti-arrow-left" aria-hidden="true"></i>Membership overview</a>
                        <div class="mt-3 flex flex-wrap items-center gap-2">
                            <h1 class="text-2xl font-semibold tracking-tight">{{ $membership->member?->name ?? 'Member' }}</h1>
                            <x-status-badge :label="ucfirst((string) $membership->status)" :tone="$isCancelled ? 'danger' : (($isFrozen || $isExpired) ? 'warning' : 'success')" />
                            <x-status-badge :label="ucfirst((string) $membership->payment_status)" :tone="$hasDue ? 'warning' : 'info'" />
                            @if ($membership->custom_fee_enabled)
                                <x-status-badge :label="'Custom fee ₹'.number_format((float) $membership->custom_fee_amount, 2)" tone="info" />
                            @endif
                            @if ((float) $membership->pt_custom_fee > 0)
                                <x-status-badge :label="'PT ₹'.number_format((float) $membership->pt_custom_fee, 2)" tone="verified" />
                            @endif
                            @if ((float) $membership->discount_amount > 0)
                                <x-status-badge :label="'Discount '.($membership->discount_type === 'percentage' ? number_format((float) $membership->discount_amount, 2).'%' : '₹'.number_format((float) $membership->discount_amount, 2))" tone="warning" />
                            @endif
                        </div>
                        <p class="mt-1 text-sm text-slate-300">{{ $plan?->name ?? 'Membership' }} #{{ $membership->id }} · {{ $membership->branch?->name ?? 'Gym-wide' }}</p>
                    </div>
                    <div class="grid grid-cols-2 gap-x-6 gap-y-3 sm:grid-cols-4">
                        <div><p class="text-[10px] font-semibold uppercase tracking-[.16em] text-slate-400">Cycle</p><p class="mt-1 whitespace-nowrap text-sm font-semibold">{{ optional($membership->start_date)->format('d M') }} – {{ optional($membership->expiry_date)->format('d M Y') }}</p></div>
                        <div><p class="text-[10px] font-semibold uppercase tracking-[.16em] text-slate-400">Paid</p><p class="mt-1 whitespace-nowrap text-sm font-semibold">₹{{ number_format((float) $membership->amount_paid, 2) }}</p></div>
                        <div><p class="text-[10px] font-semibold uppercase tracking-[.16em] text-slate-400">Due</p><p class="mt-1 whitespace-nowrap text-sm font-semibold">₹{{ number_format(max(0, (float) $membership->due_amount), 2) }}</p></div>
                        <div><p class="text-[10px] font-semibold uppercase tracking-[.16em] text-slate-400">Due date</p><p class="mt-1 whitespace-nowrap text-sm font-semibold">{{ optional($membership->due_date)->format('d M Y') ?: 'Not set' }}</p></div>
                    </div>
                </div>

                <div class="flex flex-col gap-3 px-5 py-4 sm:px-6 lg:flex-row lg:items-center lg:justify-between">
                    <div class="flex flex-wrap gap-2">
                        @if ($canCollectPayments && ($hasDue || (float) $membership->amount_paid > 0))
                            <x-action-button as="a" variant="secondary" href="{{ $lifecycleHref('payment', 'payment-actions') }}">Payment</x-action-button>
                        @endif
                        @if ($canManageMemberships && ! $isSupersededExpired)
                            <x-action-button as="a" href="{{ $lifecycleHref('renew', 'renew-membership') }}">Renew</x-action-button>
                            @if ($isFrozen)
                                <x-action-button as="a" variant="secondary" href="{{ $lifecycleHref('reactivate', 'status-control') }}">Resume</x-action-button>
                            @elseif ($canPause)
                                <x-action-button as="a" variant="secondary" href="{{ $lifecycleHref('freeze', 'status-control') }}">Pause</x-action-button>
                            @endif
                            @if (! $isCancelled)
                                <x-action-button as="a" variant="secondary" href="{{ $lifecycleHref('extend', 'status-control') }}">Extend</x-action-button>
                                <x-action-button as="a" variant="danger" href="{{ $lifecycleHref('cancel', 'status-control') }}">Cancel</x-action-button>
                            @endif
                        @endif
                    </div>
                    <div class="flex flex-wrap gap-2 text-sm">
                        @if ($membership->member_id)
                            <a href="{{ route('web.gym.members.show', ['member' => $membership->member_id] + request()->only(['gym', 'branch'])) }}" class="font-semibold text-slate-600 hover:text-slate-950 dark:text-slate-300 dark:hover:text-white">Member profile</a>
                            <span class="text-slate-300 dark:text-slate-700">·</span>
                            <a href="{{ route('web.gym.members.assign-membership', ['member' => $membership->member_id] + request()->only(['gym', 'branch'])) }}" class="font-semibold text-slate-600 hover:text-slate-950 dark:text-slate-300 dark:hover:text-white">Change plan</a>
                        @endif
                        @if ($canEditCustomFee && $membership->member_id)
                            <span class="text-slate-300 dark:text-slate-700">·</span>
                            <a href="{{ route('web.gym.members.custom-fee', ['member' => $membership->member_id, 'member_membership_id' => $membership->id] + request()->only(['gym', 'branch'])) }}" class="font-semibold text-slate-600 hover:text-slate-950 dark:text-slate-300 dark:hover:text-white">Pricing</a>
                        @endif
                    </div>
                </div>
            </section>
        @else
        <section class="overflow-hidden rounded-[30px] border border-slate-200/80 bg-white shadow-[0_30px_90px_-55px_rgba(15,23,42,0.45)] dark:border-slate-800 dark:bg-slate-950">
            <div class="grid gap-6 border-b border-slate-200/80 bg-linear-to-br from-slate-950 via-slate-900 to-sky-950 px-5 py-6 text-white dark:border-slate-800 lg:grid-cols-[minmax(0,1.15fr)_360px] lg:px-6">
                <div>
                    <div class="inline-flex items-center gap-2 rounded-full border border-white/10 bg-white/10 px-3 py-1 text-[11px] font-semibold uppercase tracking-[0.18em] text-sky-100">
                        {{ $focusLifecycle ? 'Membership Action Workspace' : 'Membership Detail Record' }}
                    </div>
                    <h1 class="mt-4 text-3xl font-semibold tracking-tight">{{ $plan?->name ?? 'Membership' }} #{{ $membership->id }}</h1>
                    <p class="mt-2 max-w-2xl text-sm leading-6 text-slate-300">
                        {{ $membership->member?->name ?? 'Member' }} · {{ $membership->branch?->name ?? 'Gym-wide' }} ·
                        @if ($isCancelled)
                            archived cycle with history preserved
                        @elseif ($isFrozen)
                            paused cycle awaiting reactivation
                        @elseif ($isSupersededExpired)
                            past cycle already renewed into a newer membership
                        @elseif ($isExpired)
                            expired cycle ready for renewal
                        @elseif ($hasDue)
                            active cycle with outstanding due
                        @elseif ($hasCredit)
                            active cycle with member credit on account
                        @else
                            active cycle with billing aligned
                        @endif
                    </p>
                    <div class="mt-5 flex flex-wrap gap-3">
                        @if ($isSupersededExpired)
                            <x-status-badge label="Renewed" tone="info" />
                            <x-status-badge label="Past cycle" tone="neutral" />
                        @else
                            <x-status-badge :label="ucfirst((string) $membership->status)" :tone="$isCancelled ? 'danger' : (($isFrozen || $isExpired) ? 'warning' : 'success')" />
                        @endif
                        <x-status-badge :label="ucfirst((string) $membership->payment_status)" :tone="$hasDue ? 'warning' : 'info'" />
                        <x-status-badge :label="'Cycle '.optional($membership->start_date)->format('d M').' - '.optional($membership->expiry_date)->format('d M')" tone="neutral" />
                        @if ($membership->joining_fee_waived)
                            <x-status-badge label="Joining waived on this cycle" tone="success" />
                        @endif
                    </div>
                    <div class="mt-5 inline-flex rounded-2xl border border-white/10 bg-slate-950/40 p-1">
                        <a href="{{ $overviewHref }}" class="{{ $focusLifecycle ? 'text-slate-300' : 'bg-white text-slate-950' }} rounded-xl px-3 py-2 text-sm font-medium transition">Overview & Billing</a>
                        <a href="{{ $workspaceHref }}" class="{{ $focusLifecycle ? 'bg-white text-slate-950' : 'text-slate-300' }} rounded-xl px-3 py-2 text-sm font-medium transition">Action Workspace</a>
                    </div>
                </div>
                <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-1">
                    <div class="rounded-[24px] border border-white/10 bg-white/8 p-4 backdrop-blur">
                        <p class="text-[11px] font-semibold uppercase tracking-[0.16em] text-sky-100/80">Billing checkpoint</p>
                        <div class="mt-2 text-2xl font-semibold tracking-tight">{{ optional($membership->due_date)->format('d M Y') ?: 'Not set' }}</div>
                        <p class="mt-1 text-sm text-slate-300">Due date now tracks the cycle end unless you override it.</p>
                    </div>
                    <div class="rounded-[24px] border border-white/10 bg-white/8 p-4 backdrop-blur">
                        <p class="text-[11px] font-semibold uppercase tracking-[0.16em] text-sky-100/80">Collected vs payable</p>
                        <div class="mt-2 text-2xl font-semibold tracking-tight">₹{{ number_format((float) $membership->amount_paid, 2) }} / ₹{{ number_format((float) $membership->final_payable_amount, 2) }}</div>
                        <p class="mt-1 text-sm text-slate-300">
                            @if ($hasCredit)
                                Credit balance ₹{{ number_format($creditAmount, 2) }}
                            @else
                                Outstanding ₹{{ number_format((float) $membership->due_amount, 2) }}
                            @endif
                        </p>
                    </div>
                </div>
            </div>

            <div class="grid gap-3 px-5 py-4 lg:grid-cols-[minmax(0,1fr)_auto] lg:px-6">
                <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
                    <div class="rounded-2xl border border-slate-200 bg-slate-50 px-4 py-3 dark:border-slate-800 dark:bg-slate-900/70">
                        <p class="text-[11px] font-semibold uppercase tracking-[0.16em] text-slate-500 dark:text-slate-400">Start</p>
                        <p class="mt-2 text-base font-semibold text-slate-950 dark:text-white">{{ optional($membership->start_date)->format('d M Y') ?: 'n/a' }}</p>
                    </div>
                    <div class="rounded-2xl border border-slate-200 bg-slate-50 px-4 py-3 dark:border-slate-800 dark:bg-slate-900/70">
                        <p class="text-[11px] font-semibold uppercase tracking-[0.16em] text-slate-500 dark:text-slate-400">End</p>
                        <p class="mt-2 text-base font-semibold text-slate-950 dark:text-white">{{ optional($membership->expiry_date)->format('d M Y') ?: 'n/a' }}</p>
                    </div>
                    <div class="rounded-2xl border border-slate-200 bg-slate-50 px-4 py-3 dark:border-slate-800 dark:bg-slate-900/70">
                        <p class="text-[11px] font-semibold uppercase tracking-[0.16em] text-slate-500 dark:text-slate-400">Due</p>
                        <p class="mt-2 text-base font-semibold text-slate-950 dark:text-white">{{ optional($membership->due_date)->format('d M Y') ?: 'Not set' }}</p>
                    </div>
                    <div class="rounded-2xl border border-slate-200 bg-slate-50 px-4 py-3 dark:border-slate-800 dark:bg-slate-900/70">
                        <p class="text-[11px] font-semibold uppercase tracking-[0.16em] text-slate-500 dark:text-slate-400">Next renewal end</p>
                        <p class="mt-2 text-base font-semibold text-slate-950 dark:text-white">{{ $renewalProjectedEnd->format('d M Y') }}</p>
                    </div>
                </div>
                <div class="flex flex-wrap gap-3 lg:justify-end">
                    <a href="{{ route('web.gym.memberships.index', request()->only(['gym', 'branch'])) }}" class="panel-btn-secondary">Back to Memberships</a>
                    @if ($membership->member_id)
                        <a href="{{ route('web.gym.members.show', ['member' => $membership->member_id] + request()->query()) }}" class="panel-btn-secondary">Member Profile</a>
                    @endif
                    @if ($canEditCustomFee)
                        <a href="{{ route('web.gym.members.custom-fee', ['member' => $membership->member_id, 'member_membership_id' => $membership->id] + request()->query()) }}" class="panel-btn-primary">Custom Fee</a>
                    @endif
                    @if ($canCollectPayments && $hasDue)
                        <a href="{{ route('web.gym.payments.create', ['member_membership_id' => $membership->id] + request()->query()) }}" class="panel-btn-primary">Collect Payment</a>
                    @endif
                </div>
            </div>
        </section>
        @endif

        @if (! $focusLifecycle)
        <div class="flex flex-col gap-3 rounded-2xl border border-sky-200 bg-sky-50/80 px-5 py-4 text-sky-950 dark:border-sky-500/20 dark:bg-sky-500/10 dark:text-sky-100 sm:flex-row sm:items-center sm:justify-between">
            <div>
                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-sky-700 dark:text-sky-300">Recommended next action</p>
                <p class="mt-1 text-sm font-medium">
                    @if ($isCancelled) Renew this closed membership to create a new cycle.
                    @elseif ($isExpired) Renew this expired membership to start the next cycle.
                    @elseif ($isFrozen) Reactivate the membership when the member returns.
                    @elseif ($hasDue) Collect ₹{{ number_format((float) $membership->due_amount, 2) }} before the due checkpoint.
                    @elseif ($hasCredit) Review the ₹{{ number_format($creditAmount, 2) }} member credit before renewal.
                    @else Review the cycle now; use the workspace only when an operational change is needed.
                    @endif
                </p>
            </div>
            @if (! $focusLifecycle)
                <a href="{{ $workspaceHref }}" class="panel-btn-primary whitespace-nowrap">Open Action Workspace</a>
            @endif
        </div>
        @endif

        @if ($isSupersededExpired)
            <section class="rounded-2xl border border-sky-200 bg-sky-50/80 px-5 py-4 dark:border-sky-500/30 dark:bg-sky-500/10">
                <div class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
                    <div>
                        <p class="text-xs font-semibold uppercase tracking-[0.16em] text-sky-800 dark:text-sky-200">Historical cycle</p>
                        <p class="mt-1 text-sm text-slate-700 dark:text-slate-200">This membership cycle has already been renewed into a newer cycle. Manage renewals, extensions, or cancellation on the current active membership.</p>
                    </div>
                    @if ($activeReplacementMembership)
                        <x-action-button as="a" href="{{ route('web.gym.memberships.show', ['membership' => $activeReplacementMembership->id] + request()->only(['gym', 'branch'])) }}">Open current membership</x-action-button>
                    @endif
                </div>
            </section>
        @endif

        @if ($canManageMemberships && ! $focusLifecycle && ! $isSupersededExpired)
            <section class="rounded-2xl border border-slate-200 bg-white px-5 py-4 shadow-sm dark:border-slate-800 dark:bg-slate-950">
                <div class="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
                    <div>
                        <p class="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500 dark:text-slate-400">Membership controls</p>
                        <p class="mt-1 text-sm text-slate-600 dark:text-slate-300">Choose an action to open its form with the current member and membership already selected.</p>
                    </div>
                    <div class="flex flex-wrap gap-2">
                        <x-action-button as="a" href="{{ $lifecycleHref('renew', 'renew-membership') }}">Renew</x-action-button>
                        @if ($isFrozen)
                            <x-action-button as="a" variant="secondary" href="{{ $lifecycleHref('reactivate', 'reactivate-membership') }}">Resume Membership</x-action-button>
                        @elseif ($canPause)
                            <x-action-button as="a" variant="secondary" href="{{ $lifecycleHref('freeze', 'pause-membership') }}">Pause Membership</x-action-button>
                        @endif
                        @if (! $isCancelled)
                            <x-action-button as="a" variant="secondary" href="{{ $lifecycleHref('extend', 'extend-membership') }}">Extend Membership</x-action-button>
                            <x-action-button as="a" variant="danger" href="{{ $lifecycleHref('cancel', 'cancel-membership') }}">Cancel Membership</x-action-button>
                        @endif
                    </div>
                </div>
            </section>
        @endif

        <div class="grid gap-6 {{ $focusLifecycle ? '' : 'xl:grid-cols-[1.05fr_0.95fr]' }}">
            @if (! $focusLifecycle)
            <div class="space-y-6">
                <x-premium-card class="p-6">
                    <h3 class="panel-section-title">Membership Snapshot</h3>
                    <p class="panel-section-copy">{{ $focusLifecycle ? 'Reference summary for the operator while actions are being taken.' : 'Readable cycle, commercial structure, and renewal-safe pricing context.' }}</p>
                    <div class="mt-5 grid gap-4 md:grid-cols-2">
                        <div class="panel-card-muted p-4">
                            <p class="text-xs uppercase tracking-[0.16em] text-slate-500">Member</p>
                            <p class="mt-2 font-semibold text-slate-950 dark:text-white">{{ $membership->member?->name ?? 'Member' }}</p>
                            <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">{{ $membership->member?->email ?? 'No email' }}</p>
                        </div>
                        <div class="panel-card-muted p-4">
                            <p class="text-xs uppercase tracking-[0.16em] text-slate-500">Branch</p>
                            <p class="mt-2 font-semibold text-slate-950 dark:text-white">{{ $membership->branch?->name ?? 'Gym-wide' }}</p>
                            <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Approver: {{ $membership->approver?->name ?? 'System' }}</p>
                        </div>
                        <div class="panel-card-muted p-4">
                            <p class="text-xs uppercase tracking-[0.16em] text-slate-500">Cycle integrity</p>
                            <p class="mt-2 font-semibold text-slate-950 dark:text-white">{{ optional($membership->start_date)->format('d M Y') ?: 'n/a' }} to {{ optional($membership->expiry_date)->format('d M Y') ?: 'n/a' }}</p>
                            <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Due checkpoint {{ optional($membership->due_date)->format('d M Y') ?: 'Not set' }}</p>
                        </div>
                        <div class="panel-card-muted p-4">
                            <p class="text-xs uppercase tracking-[0.16em] text-slate-500">Commercial base</p>
                            <p class="mt-2 font-semibold text-slate-950 dark:text-white">Base ₹{{ number_format((float) $membership->default_plan_price, 2) }}</p>
                            <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">
                                @if ($membership->joining_fee_waived)
                                    Joining fee waived on this cycle
                                @else
                                    Joining ₹{{ number_format((float) $membership->default_joining_fee, 2) }}
                                @endif
                            </p>
                        </div>
                    </div>

                    @if ($membership->custom_fee_enabled || (float) $membership->discount_amount > 0 || (float) $membership->partial_month_fee > 0 || (float) $membership->pt_custom_fee > 0 || $membership->joining_fee_waived)
                        <div class="mt-5 rounded-2xl border border-slate-200 bg-slate-50 p-4 dark:border-slate-800 dark:bg-slate-900/70">
                            <h4 class="text-sm font-semibold text-slate-950 dark:text-white">Custom commercial adjustments</h4>
                            <div class="mt-3 flex flex-wrap gap-2">
                                @if ($membership->custom_fee_enabled)
                                    <x-status-badge :label="'Custom fee ₹'.number_format((float) $membership->custom_fee_amount, 2)" tone="info" />
                                @endif
                                @if ((float) $membership->discount_amount > 0)
                                    <x-status-badge :label="'Discount ₹'.number_format((float) $membership->discount_amount, 2)" tone="warning" />
                                @endif
                                @if ((float) $membership->partial_month_fee > 0)
                                    <x-status-badge :label="'Partial ₹'.number_format((float) $membership->partial_month_fee, 2)" tone="verified" />
                                @endif
                                @if ((float) $membership->pt_custom_fee > 0)
                                    <x-status-badge :label="'PT ₹'.number_format((float) $membership->pt_custom_fee, 2)" tone="featured" />
                                @endif
                                @if ($membership->joining_fee_waived)
                                    <x-status-badge label="Joining fee waived" tone="success" />
                                @endif
                            </div>
                            @if ($membership->custom_fee_reason)
                                <p class="mt-3 text-sm text-slate-600 dark:text-slate-300">{{ $membership->custom_fee_reason }}</p>
                            @endif
                        </div>
                    @endif

                    <div class="mt-5 rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70">
                        <div class="flex flex-wrap items-start justify-between gap-3">
                            <div><h4 class="text-sm font-semibold text-slate-950 dark:text-white">Commission split</h4><p class="mt-1 text-xs text-slate-500 dark:text-slate-400">Calculated only from the ₹{{ number_format((float)$membership->pt_custom_fee, 2) }} commissionable extra and earned as payments are collected.</p></div>
                            <a href="{{ route('web.gym.compensation.index', ['gym' => $gym->id]) }}" class="text-sm font-semibold text-indigo-600 dark:text-indigo-400">Open payouts</a>
                        </div>
                        @php($expectedCommission = (float) $commissionAllocations->sum('expected_commission_amount'))
                        <div class="mt-3 grid gap-3 sm:grid-cols-3">
                            <div class="panel-card-muted px-3 py-3"><p class="text-xs text-slate-500">Expected commission</p><p class="mt-1 font-semibold text-slate-950 dark:text-white">₹{{ number_format($expectedCommission, 2) }}</p></div>
                            <div class="panel-card-muted px-3 py-3"><p class="text-xs text-slate-500">Gym share from extra</p><p class="mt-1 font-semibold text-slate-950 dark:text-white">₹{{ number_format(max(0, (float)$membership->pt_custom_fee - $expectedCommission), 2) }}</p></div>
                            <div class="panel-card-muted px-3 py-3"><p class="text-xs text-slate-500">Frequency</p><p class="mt-1 font-semibold text-slate-950 dark:text-white">{{ $commissionAllocations->where('recurrence', 'recurring')->count() }} recurring</p></div>
                        </div>
                        @if($canCollectPayments)
                            <form method="POST" action="{{ route('web.gym.memberships.commissions.update', ['membership' => $membership->id, 'gym' => $gym->id]) }}" class="mt-4 space-y-3">
                                @csrf @method('PUT')
                                <x-commission-rule-builder :recipients="$commissionRecipients" :rows="$commissionAllocations" />
                                <div class="flex justify-end"><x-action-button type="submit">Save Commission Split</x-action-button></div>
                            </form>
                        @elseif($commissionAllocations->isEmpty())
                            <p class="mt-3 text-sm text-slate-500">No commission has been configured.</p>
                        @else
                            <div class="mt-3 flex flex-wrap gap-2">@foreach($commissionAllocations as $allocation)<x-status-badge :label="$allocation->recipient?->name.' · '.($allocation->calculation_type === 'percentage' ? number_format((float)$allocation->value, 2).'%' : '₹'.number_format((float)$allocation->value, 2)).' · '.str($allocation->recurrence)->replace('_',' ')->title()" tone="info" />@endforeach</div>
                        @endif
                    </div>
                </x-premium-card>

                @if (! $focusLifecycle)
                <x-table-wrapper class="overflow-hidden p-0">
                    <div class="border-b border-slate-200/80 px-5 py-4 dark:border-slate-800">
                        <h3 class="text-lg font-semibold tracking-tight text-slate-950 dark:text-white">Payment Ledger</h3>
                        <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Every payment recorded against this membership, including invoice access and reversal control.</p>
                    </div>
                    <div class="overflow-x-auto">
                        <table class="panel-table min-w-[980px]">
                            <thead>
                                <tr>
                                    <th>Date</th>
                                    <th>Amount</th>
                                    <th>Mode</th>
                                    <th>Collector</th>
                                    <th>Receipt</th>
                                    <th class="text-right">Actions</th>
                                </tr>
                            </thead>
                            <tbody>
                                @forelse ($membership->payments->sortByDesc('paid_at') as $payment)
                                    <tr>
                                        <td>
                                            <div class="font-medium text-slate-950 dark:text-white">{{ optional($payment->paid_at)->format('d M Y, h:i A') ?: 'No payment date' }}</div>
                                            <div class="mt-1 text-xs text-slate-500 dark:text-slate-400">{{ ucfirst((string) $payment->status) }}</div>
                                        </td>
                                        <td>
                                            <div class="font-semibold text-slate-950 dark:text-white">₹{{ number_format((float) $payment->amount, 2) }}</div>
                                            <div class="mt-1 text-xs text-slate-500 dark:text-slate-400">{{ $payment->notes ?: 'No notes' }}</div>
                                        </td>
                                        <td>{{ strtoupper((string) $payment->payment_mode) }}</td>
                                        <td>{{ $payment->collector?->name ?? 'System' }}</td>
                                        <td>{{ $payment->receipt_number ?? $payment->receipt?->receipt_number ?? 'Pending' }}</td>
                                        <td>
                                            <div class="flex justify-end gap-2">
                                                <x-action-button as="a" variant="secondary" href="{{ route('web.gym.payments.show', ['payment' => $payment->id] + request()->query()) }}">View</x-action-button>
                                                <x-action-button as="a" variant="secondary" href="{{ route('web.gym.payments.invoice', ['payment' => $payment->id] + request()->query()) }}">Invoice PDF</x-action-button>
                                            </div>
                                        </td>
                                    </tr>
                                @empty
                                    <tr>
                                        <td colspan="6">
                                            <x-empty-state title="No payment history yet" message="Payments recorded against this membership will appear here." />
                                        </td>
                                    </tr>
                                @endforelse
                            </tbody>
                        </table>
                    </div>
                </x-table-wrapper>
                @endif
            </div>
            @endif

            <div class="space-y-6">
                @if ($focusLifecycle)
                <x-premium-card class="p-5" id="lifecycle-workspace">
                    <div class="space-y-4">
                        @if ($canCollectPayments && in_array($lifecycleAction, [null, 'payment'], true))
                            <details class="group rounded-2xl border border-slate-200/80 bg-slate-50/70 p-4 dark:border-slate-800 dark:bg-slate-900/60" id="payment-actions" @if ($lifecycleAction === 'payment') open @endif>
                                <summary class="flex cursor-pointer list-none items-center justify-between gap-3">
                                    <p class="text-sm font-semibold text-slate-950 dark:text-white">Payment</p>
                                    <span class="text-xs font-medium text-slate-500 transition group-open:rotate-180 dark:text-slate-400">⌄</span>
                                </summary>

                                <div class="mt-4 grid gap-4 xl:grid-cols-2">
                                    @if ($hasDue && ! $isCancelled)
                                        <div class="rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70">
                                            <p class="text-sm font-semibold text-slate-950 dark:text-white">Collect outstanding due</p>
                                            <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Best when you want a complete payment record with receipt, invoice, and collector attribution.</p>
                                            <div class="mt-4 flex flex-wrap gap-2">
                                                <a href="{{ route('web.gym.payments.create', ['member_membership_id' => $membership->id] + request()->query()) }}" class="panel-btn-primary">Open Payment Form</a>
                                            </div>
                                        </div>

                                        <form method="POST" action="{{ route('web.gym.payments.mark-paid', ['memberMembership' => $membership->id] + request()->query()) }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70">
                                            @csrf
                                            <div>
                                                <p class="text-sm font-semibold text-slate-950 dark:text-white">Quick settle without full collection form</p>
                                                <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Use only when you want to mark the remaining due as fully paid immediately.</p>
                                            </div>
                                            <x-form-select name="payment_mode" label="Payment Mode" :options="$paymentModes" />
                                            <x-form-input type="datetime-local" name="paid_at" label="Payment Date" :value="now()->format('Y-m-d\\TH:i')" />
                                            <div>
                                                <label class="panel-label">Notes</label>
                                                <textarea name="notes" class="panel-textarea" placeholder="Optional settlement note"></textarea>
                                            </div>
                                            <x-action-button type="submit">Mark Full Due Paid</x-action-button>
                                        </form>
                                    @endif

                                    @if ((float) $membership->amount_paid > 0)
                                        <form method="POST" action="{{ route('web.gym.payments.mark-unpaid', ['memberMembership' => $membership->id] + request()->query()) }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70">
                                            @csrf
                                            <div>
                                                <p class="text-sm font-semibold text-slate-950 dark:text-white">Reset payment status</p>
                                                <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Use when the membership should move back to unpaid or partial while keeping audit history.</p>
                                            </div>
                                            <div>
                                                <label class="panel-label">Reason</label>
                                                <textarea name="reason" class="panel-textarea" placeholder="Why the membership payment state is being reset"></textarea>
                                            </div>
                                            <x-action-button type="submit" variant="secondary">Mark Unpaid</x-action-button>
                                        </form>
                                    @endif

                                    @if ($latestPayment && $latestPayment->status === 'recorded')
                                        <form method="POST" action="{{ route('web.gym.payments.reverse', ['payment' => $latestPayment->id] + request()->query()) }}" class="grid gap-3 rounded-2xl border border-rose-200/80 bg-rose-50/70 p-4 dark:border-rose-500/20 dark:bg-rose-500/10 xl:col-span-2">
                                            @csrf
                                            <div>
                                                <p class="text-sm font-semibold text-rose-900 dark:text-rose-100">Reverse latest payment entry</p>
                                                <p class="mt-1 text-sm text-rose-700/90 dark:text-rose-200/80">This creates a payment reversal event for the most recent recorded payment.</p>
                                            </div>
                                            <div>
                                                <label class="panel-label !text-rose-900 dark:!text-rose-100">Reason</label>
                                                <textarea name="reason" class="panel-textarea" placeholder="Why this payment entry is being reversed"></textarea>
                                            </div>
                                            <x-action-button type="submit" variant="danger">Reverse Latest Payment</x-action-button>
                                        </form>
                                    @endif
                                </div>
                            </details>
                        @endif

                        @if ($canManageMemberships && ! $isSupersededExpired)
                            @if (in_array($lifecycleAction, [null, 'renew'], true))
                            <details class="group rounded-2xl border border-slate-200/80 bg-slate-50/70 p-4 dark:border-slate-800 dark:bg-slate-900/60" id="renew-membership" @if ($lifecycleAction === 'renew' || ($lifecycleAction === null && ($isExpired || $isCancelled))) open @endif>
                                <summary class="flex cursor-pointer list-none items-center justify-between gap-3">
                                    <p class="text-sm font-semibold text-slate-950 dark:text-white">Renew membership</p>
                                    <span class="text-xs font-medium text-slate-500 transition group-open:rotate-180 dark:text-slate-400">⌄</span>
                                </summary>

                                <form id="renew-membership-form" method="POST" action="{{ route('web.gym.memberships.renew', ['membership' => $membership->id] + request()->query()) }}" data-default-plan-price="{{ $renewDefaultPlanPrice }}" data-can-edit-custom-fee="{{ $canEditCustomFee ? '1' : '0' }}" class="mt-4 grid gap-4 rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70 md:grid-cols-2">
                                    @csrf
                                    <div class="md:col-span-2 rounded-2xl border border-slate-200 bg-slate-50/90 p-4 dark:border-slate-800 dark:bg-slate-900/70">
                                        <div class="flex flex-wrap items-start justify-between gap-3">
                                            <div>
                                                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500 dark:text-slate-400">Previous cycle & renewal window</p>
                                                <p class="mt-1 font-semibold text-slate-950 dark:text-white">{{ $plan?->name ?? 'Membership' }} · {{ $renewalStartDate->format('d M Y') }} – {{ $renewalProjectedEnd->format('d M Y') }} · joining fee waived</p>
                                                <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                                                    Standard plan ₹{{ number_format($renewDefaultPlanPrice, 2) }} · Previous cycle payable ₹{{ number_format((float) $membership->final_payable_amount, 2) }}
                                                </p>
                                            </div>
                                            <div class="flex flex-wrap gap-1.5">
                                                <x-status-badge :label="'Base ₹'.number_format((float) $membership->default_plan_price, 2)" tone="neutral" />
                                                @if ($membership->custom_fee_enabled)
                                                    <x-status-badge :label="'Custom fee ₹'.number_format((float) $membership->custom_fee_amount, 2)" tone="info" />
                                                @endif
                                                @if ((float) $membership->pt_custom_fee > 0)
                                                    <x-status-badge :label="'PT ₹'.number_format((float) $membership->pt_custom_fee, 2)" tone="verified" />
                                                @endif
                                                @if ((float) $membership->discount_amount > 0)
                                                    <x-status-badge :label="'Discount '.($membership->discount_type === 'percentage' ? number_format((float) $membership->discount_amount, 2).'%' : '₹'.number_format((float) $membership->discount_amount, 2))" tone="warning" />
                                                @endif
                                                @if ($recurringCommissionsCount > 0)
                                                    <x-status-badge :label="$recurringCommissionsCount.' recurring commission'.($recurringCommissionsCount === 1 ? '' : 's')" tone="info" />
                                                @endif
                                            </div>
                                        </div>
                                        @if ($hasPreviousCommercialAdjustments && $membership->custom_fee_reason)
                                            <p class="mt-2 text-xs text-slate-600 dark:text-slate-300">Previous pricing note: {{ $membership->custom_fee_reason }}</p>
                                        @endif
                                    </div>

                                    <x-form-input type="date" name="start_date" label="New Cycle Start" :value="old('start_date', $renewalStartDate->format('Y-m-d'))" required />
                                    <x-form-input type="date" name="due_date" label="Due Date" :value="old('due_date', $renewalProjectedEnd->format('Y-m-d'))" />

                                    <div class="md:col-span-2 grid gap-4 rounded-2xl border border-slate-200/90 bg-slate-50/60 p-4 dark:border-slate-800 dark:bg-slate-900/50 lg:grid-cols-[minmax(0,1.25fr)_minmax(260px,0.75fr)]">
                                        <div class="space-y-4">
                                            <div>
                                                <label for="renew_pt_custom_fee" class="panel-label">Personal Training / PT Fee (₹)</label>
                                                <input id="renew_pt_custom_fee" type="number" inputmode="decimal" step="0.01" min="0" name="pt_custom_fee" value="{{ $renewPtCustomFee }}" class="panel-input" @disabled(! $canEditCustomFee)>
                                                <p class="mt-1 text-xs text-slate-500 dark:text-slate-400">
                                                    @if ((float) $membership->pt_custom_fee > 0)
                                                        Carried forward from ₹{{ number_format((float) $membership->pt_custom_fee, 2) }} on the previous cycle. Keep, adjust, or set to 0 for plan-only renewal.
                                                    @else
                                                        Optional PT or commissionable add-on for this renewed cycle.
                                                    @endif
                                                </p>
                                                @error('pt_custom_fee') <p class="mt-1 text-xs text-rose-600">{{ $message }}</p> @enderror
                                            </div>

                                            <details class="rounded-xl border border-slate-200 bg-white px-3.5 py-3 dark:border-slate-800 dark:bg-slate-950/70" @if ($openRenewPricingOverrides) open @endif>
                                                <summary class="flex cursor-pointer list-none items-center justify-between gap-2 text-xs font-semibold text-slate-700 dark:text-slate-200">
                                                    <span>Custom member base price & discount</span>
                                                    <span class="text-slate-400">⌄</span>
                                                </summary>
                                                <div class="mt-3 grid gap-3 sm:grid-cols-2">
                                                    <div class="sm:col-span-2">
                                                        <label class="flex cursor-pointer items-center gap-2.5 text-sm font-medium text-slate-800 dark:text-slate-200">
                                                            <input type="hidden" name="custom_fee_enabled" value="0" @disabled(! $canEditCustomFee)>
                                                            <input id="renew_custom_fee_enabled" type="checkbox" name="custom_fee_enabled" value="1" class="h-4 w-4 rounded border-slate-300 text-brand-600 focus:ring-brand-500" @checked($renewCustomFeeEnabled) @disabled(! $canEditCustomFee)>
                                                            <span>Override base plan price (standard ₹{{ number_format($renewDefaultPlanPrice, 2) }})</span>
                                                        </label>
                                                    </div>
                                                    <div id="renew_custom_amount_group" @class(['sm:col-span-2', 'hidden' => ! $renewCustomFeeEnabled])>
                                                        <label for="renew_custom_fee_amount" class="panel-label">Member Base Price (₹)</label>
                                                        <input id="renew_custom_fee_amount" type="number" inputmode="decimal" step="0.01" min="0" name="custom_fee_amount" value="{{ $renewCustomFeeAmount }}" class="panel-input" @disabled(! $canEditCustomFee)>
                                                        @error('custom_fee_amount') <p class="mt-1 text-xs text-rose-600">{{ $message }}</p> @enderror
                                                    </div>
                                                    <div>
                                                        <label for="renew_discount_type" class="panel-label">Discount Type</label>
                                                        <select id="renew_discount_type" name="discount_type" class="panel-select" @disabled(! $canEditCustomFee)>
                                                            <option value="none" @selected($renewDiscountType === 'none')>No discount</option>
                                                            <option value="fixed" @selected($renewDiscountType === 'fixed')>Fixed (₹)</option>
                                                            <option value="percentage" @selected($renewDiscountType === 'percentage')>Percentage (%)</option>
                                                        </select>
                                                    </div>
                                                    <div id="renew_discount_amount_group" @class(['hidden' => $renewDiscountType === 'none'])>
                                                        <label for="renew_discount_amount" class="panel-label">Discount Amount <span id="renew_discount_unit">{{ $renewDiscountType === 'percentage' ? '(%)' : '(₹)' }}</span></label>
                                                        <input id="renew_discount_amount" type="number" inputmode="decimal" step="0.01" min="0" name="discount_amount" value="{{ $renewDiscountAmount }}" class="panel-input" @disabled(! $canEditCustomFee)>
                                                        @error('discount_amount') <p class="mt-1 text-xs text-rose-600">{{ $message }}</p> @enderror
                                                    </div>
                                                    <div class="sm:col-span-2">
                                                        <label for="renew_custom_fee_reason" class="panel-label">Pricing Reason / Note</label>
                                                        <input id="renew_custom_fee_reason" type="text" name="custom_fee_reason" value="{{ $renewCustomFeeReason }}" class="panel-input" placeholder="Reason for custom fee, PT adjustment, or discount" @disabled(! $canEditCustomFee)>
                                                        @error('custom_fee_reason') <p class="mt-1 text-xs text-rose-600">{{ $message }}</p> @enderror
                                                    </div>
                                                </div>
                                            </details>
                                            @unless ($canEditCustomFee)
                                                <p class="text-xs text-amber-700 dark:text-amber-300">Pricing carries forward as shown. Custom fee edit permission is required to modify PT or custom pricing.</p>
                                            @endunless
                                        </div>

                                        <div class="rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950">
                                            <p class="text-xs font-semibold uppercase tracking-[0.16em] text-slate-500 dark:text-slate-400">New cycle price summary</p>
                                            <dl class="mt-3 space-y-2 text-sm">
                                                <div class="flex justify-between gap-2"><dt class="text-slate-500 dark:text-slate-400">Plan base</dt><dd id="renew_base_preview" class="font-medium text-slate-900 dark:text-white">₹{{ number_format($renewEffectiveBase, 2) }}</dd></div>
                                                <div class="flex justify-between gap-2"><dt class="text-slate-500 dark:text-slate-400">Discount</dt><dd id="renew_discount_preview" class="font-medium text-slate-900 dark:text-white">−₹{{ number_format($renewDiscountValue, 2) }}</dd></div>
                                                <div class="flex justify-between gap-2"><dt class="text-slate-500 dark:text-slate-400">Joining fee</dt><dd class="font-medium text-emerald-600 dark:text-emerald-400">₹0.00 (waived)</dd></div>
                                                <div class="flex justify-between gap-2"><dt class="text-slate-500 dark:text-slate-400">PT / extra</dt><dd id="renew_pt_preview" class="font-medium text-slate-900 dark:text-white">₹{{ number_format((float) $renewPtCustomFee, 2) }}</dd></div>
                                            </dl>
                                            <div class="mt-3 border-t border-slate-200 pt-3 dark:border-slate-800">
                                                <div class="flex items-baseline justify-between gap-2">
                                                    <span class="text-sm font-semibold text-slate-700 dark:text-slate-200">Payable</span>
                                                    <strong id="renew_payable_preview" class="text-lg font-semibold text-slate-950 dark:text-white">₹{{ number_format($renewPayable, 2) }}</strong>
                                                </div>
                                                <div class="mt-1.5 flex items-baseline justify-between gap-2 text-xs">
                                                    <span id="renew_due_label" class="text-slate-500 dark:text-slate-400">{{ $renewBalanceDue < 0 ? 'Credit after payment' : 'Balance due' }}</span>
                                                    <span id="renew_due_preview" class="font-semibold text-slate-700 dark:text-slate-200">₹{{ number_format(abs($renewBalanceDue), 2) }}</span>
                                                </div>
                                            </div>
                                            <p id="renew_pricing_error" class="mt-2 hidden text-xs text-rose-600" role="alert"></p>
                                        </div>
                                    </div>

                                    <div>
                                        <div class="flex items-center justify-between gap-2">
                                            <label for="renew_amount_paid" class="panel-label">Initial Amount Paid</label>
                                            <button type="button" id="renew_fill_full_payable" class="text-xs font-semibold text-indigo-600 hover:text-indigo-700 dark:text-indigo-400">Use full payable</button>
                                        </div>
                                        <input id="renew_amount_paid" type="number" step="0.01" min="0" name="amount_paid" value="{{ old('amount_paid', 0) }}" class="panel-input">
                                        @error('amount_paid') <p class="mt-1 text-xs text-rose-600">{{ $message }}</p> @enderror
                                    </div>
                                    <x-form-select name="initial_payment_mode" label="Initial Payment Mode" :options="$paymentModes" />
                                    <x-form-input type="datetime-local" name="paid_at" label="Payment Date" :value="old('paid_at', now()->format('Y-m-d\\TH:i'))" />
                                    <div>
                                        <label class="panel-label">External Reference</label>
                                        <input type="text" name="external_reference" value="{{ old('external_reference') }}" class="panel-input" placeholder="Txn / receipt reference">
                                    </div>
                                    <div class="md:col-span-2">
                                        <label class="panel-label">Renewal Notes</label>
                                        <textarea name="payment_notes" class="panel-textarea" placeholder="Optional payment or renewal note">{{ old('payment_notes') }}</textarea>
                                    </div>
                                    <div class="md:col-span-2">
                                        <x-action-button type="submit">Renew Membership</x-action-button>
                                    </div>
                                </form>
                            </details>
                            @endif

                            @if (in_array($lifecycleAction, [null, 'freeze', 'reactivate', 'extend', 'cancel'], true))
                            <details class="group rounded-2xl border border-slate-200/80 bg-slate-50/70 p-4 dark:border-slate-800 dark:bg-slate-900/60" id="status-control" @if (in_array($lifecycleAction, ['freeze', 'reactivate', 'extend', 'cancel'], true)) open @endif>
                                <summary class="flex cursor-pointer list-none items-center justify-between gap-3">
                                    <p class="text-sm font-semibold text-slate-950 dark:text-white">Pause, extend or cancel</p>
                                    <span class="text-xs font-medium text-slate-500 transition group-open:rotate-180 dark:text-slate-400">⌄</span>
                                </summary>

                                <div class="mt-4 grid gap-4 xl:grid-cols-2">
                                    @if ($isFrozen && in_array($lifecycleAction, [null, 'reactivate'], true))
                                        <form id="reactivate-membership" method="POST" action="{{ route('web.gym.memberships.reactivate', ['membership' => $membership->id] + request()->query()) }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70">
                                            @csrf
                                            <div>
                                                <p class="text-sm font-semibold text-slate-950 dark:text-white">Reactivate membership</p>
                                                <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Resuming automatically adds every paused calendar day to the expiry and due dates.</p>
                                            </div>
                                            <div class="rounded-xl bg-slate-50 px-3 py-2 text-sm text-slate-600 dark:bg-slate-900 dark:text-slate-300">
                                                Paused since {{ optional($membership->paused_at)->format('d M Y') ?: 'the recorded pause date is unavailable' }}.
                                            </div>
                                            <div>
                                                <label class="panel-label">Reason</label>
                                                <textarea name="notes" class="panel-textarea" placeholder="Why this membership is being reactivated"></textarea>
                                            </div>
                                            <x-action-button type="submit">Resume & Extend Membership</x-action-button>
                                        </form>
                                    @elseif ($canPause && in_array($lifecycleAction, [null, 'freeze'], true))
                                        <form id="pause-membership" method="POST" action="{{ route('web.gym.memberships.freeze', ['membership' => $membership->id] + request()->query()) }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70">
                                            @csrf
                                            <div>
                                                <p class="text-sm font-semibold text-slate-950 dark:text-white">Pause current cycle</p>
                                                <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Check-ins and reminders pause now. Resuming later extends expiry by the paused days.</p>
                                            </div>
                                            <div>
                                                <label class="panel-label">Reason</label>
                                                <textarea name="notes" class="panel-textarea" placeholder="Why this membership is being frozen"></textarea>
                                            </div>
                                            <x-action-button type="submit" variant="secondary">Pause Membership</x-action-button>
                                        </form>
                                    @endif

                                    @if (! $isCancelled && in_array($lifecycleAction, [null, 'extend'], true))
                                        <form id="extend-membership" method="POST" action="{{ route('web.gym.memberships.extend', ['membership' => $membership->id] + request()->query()) }}" class="grid gap-3 rounded-2xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-950/70">
                                            @csrf
                                            <div>
                                                <p class="text-sm font-semibold text-slate-950 dark:text-white">Extend current cycle</p>
                                                <p class="mt-1 text-sm text-slate-500 dark:text-slate-400">Use for goodwill, service recovery, or manual cycle extension without renewal.</p>
                                            </div>
                                            <x-form-input name="extra_days" label="Extra Days" type="number" value="7" min="1" max="365" />
                                            <x-form-input name="due_date" label="Updated Due Date" type="date" :value="optional($membership->due_date)->format('Y-m-d')" />
                                            <div>
                                                <label class="panel-label">Reason</label>
                                                <textarea name="notes" class="panel-textarea" placeholder="Why this cycle is being extended"></textarea>
                                            </div>
                                            <x-action-button type="submit" variant="secondary">Extend Membership</x-action-button>
                                        </form>
                                    @endif

                                    @if (! $isCancelled && in_array($lifecycleAction, [null, 'cancel'], true))
                                        <form id="cancel-membership" method="POST" action="{{ route('web.gym.memberships.cancel', ['membership' => $membership->id] + request()->query()) }}" class="grid gap-3 rounded-2xl border border-rose-200/80 bg-rose-50/70 p-4 dark:border-rose-500/20 dark:bg-rose-500/10 xl:col-span-2">
                                            @csrf
                                            <div>
                                                <p class="text-sm font-semibold text-rose-900 dark:text-rose-100">Cancel membership</p>
                                                <p class="mt-1 text-sm text-rose-700/90 dark:text-rose-200/80">Use only when this cycle should be closed and no longer remain active.</p>
                                            </div>
                                            <div>
                                                <label class="panel-label !text-rose-900 dark:!text-rose-100">Reason</label>
                                                <textarea name="notes" class="panel-textarea" placeholder="Why this membership is being cancelled"></textarea>
                                            </div>
                                            <x-action-button type="submit" variant="danger">Cancel Membership</x-action-button>
                                        </form>
                                    @endif
                                </div>
                            </details>
                            @endif
                        @endif
                    </div>
                </x-premium-card>
                @endif

                @if ($focusLifecycle)
                    <x-premium-card class="overflow-hidden p-0">
                        <details class="group">
                            <summary class="flex cursor-pointer list-none items-center justify-between gap-3 px-5 py-4">
                                <span class="font-semibold text-slate-950 dark:text-white">Recent payments</span>
                                <span class="flex items-center gap-2 text-xs font-medium text-slate-500"><span>{{ $membership->payments->count() }}</span><i class="ti ti-chevron-down transition group-open:rotate-180" aria-hidden="true"></i></span>
                            </summary>
                            <div class="overflow-x-auto border-t border-slate-200 dark:border-slate-800">
                            <table class="panel-table min-w-[920px]">
                                <thead>
                                    <tr>
                                        <th>Date</th>
                                        <th>Amount</th>
                                        <th>Mode</th>
                                        <th>Collector</th>
                                        <th class="text-right">Actions</th>
                                    </tr>
                                </thead>
                                <tbody>
                                    @forelse ($membership->payments->sortByDesc('paid_at')->take(5) as $payment)
                                        <tr>
                                            <td>
                                                <div class="font-medium text-slate-950 dark:text-white">{{ optional($payment->paid_at)->format('d M Y, h:i A') ?: 'No payment date' }}</div>
                                                <div class="mt-1 text-xs text-slate-500 dark:text-slate-400">{{ ucfirst((string) $payment->status) }}</div>
                                            </td>
                                            <td class="font-semibold text-slate-950 dark:text-white">₹{{ number_format((float) $payment->amount, 2) }}</td>
                                            <td>{{ strtoupper((string) $payment->payment_mode) }}</td>
                                            <td>{{ $payment->collector?->name ?? 'System' }}</td>
                                            <td>
                                                <div class="flex justify-end gap-2">
                                                    <x-action-button as="a" variant="secondary" href="{{ route('web.gym.payments.show', ['payment' => $payment->id] + request()->query()) }}">View</x-action-button>
                                                    <x-action-button as="a" variant="secondary" href="{{ route('web.gym.payments.invoice', ['payment' => $payment->id] + request()->query()) }}">Invoice</x-action-button>
                                                </div>
                                            </td>
                                        </tr>
                                    @empty
                                        <tr>
                                            <td colspan="5">
                                                <x-empty-state title="No payment history yet" message="Payments recorded against this membership will appear here." />
                                            </td>
                                        </tr>
                                    @endforelse
                                </tbody>
                            </table>
                            </div>
                        </details>
                    </x-premium-card>
                @endif

                @if ($focusLifecycle)
                    <x-premium-card class="overflow-hidden p-0">
                        <details class="group">
                            <summary class="flex cursor-pointer list-none items-center justify-between gap-3 px-5 py-4">
                                <span class="font-semibold text-slate-950 dark:text-white">Activity history</span>
                                <span class="flex items-center gap-2 text-xs font-medium text-slate-500"><span>{{ collect($activityTimeline)->count() }}</span><i class="ti ti-chevron-down transition group-open:rotate-180" aria-hidden="true"></i></span>
                            </summary>
                            <div class="border-t border-slate-200 p-5 dark:border-slate-800">
                                <x-web.audit-timeline :items="collect($activityTimeline)->take(6)" empty-title="No lifecycle activity yet" empty-message="Membership and payment actions will appear here." />
                            </div>
                        </details>
                    </x-premium-card>
                @else
                    <x-premium-card class="p-6">
                        <h3 class="panel-section-title">Lifecycle Audit</h3>
                        <p class="panel-section-copy">Membership status, renewals, extensions, payments, and reversals in one timeline.</p>
                        <div class="mt-5">
                            <x-web.audit-timeline :items="$activityTimeline" empty-title="No lifecycle activity yet" empty-message="Membership and payment actions will appear here." />
                        </div>
                    </x-premium-card>
                @endif

                @if (! $focusLifecycle)
                <x-premium-card class="p-6">
                    <h3 class="panel-section-title">Custom Fee Audit</h3>
                    <p class="panel-section-copy">Member-specific pricing changes with reason and accountable actor.</p>
                    <div class="mt-5">
                        <x-web.audit-timeline :items="$customFeeTimeline" empty-title="No custom fee audit yet" empty-message="Custom pricing updates will appear here once recorded." />
                    </div>
                </x-premium-card>
                @endif
            </div>
        </div>
    </div>

    <script>
        window.panelOnLoad(() => {
            const form = document.getElementById('renew-membership-form');
            if (!form) return;

            const money = (amount) => `₹${amount.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
            const number = (value) => Number.parseFloat(value || '0') || 0;
            const defaultPlanPrice = Number(form.dataset.defaultPlanPrice || '0');
            const canEditCustomFee = form.dataset.canEditCustomFee === '1';

            const fields = {
                ptCustomFee: document.getElementById('renew_pt_custom_fee'),
                customFeeEnabled: document.getElementById('renew_custom_fee_enabled'),
                customFeeAmount: document.getElementById('renew_custom_fee_amount'),
                customAmountGroup: document.getElementById('renew_custom_amount_group'),
                discountType: document.getElementById('renew_discount_type'),
                discountAmount: document.getElementById('renew_discount_amount'),
                discountAmountGroup: document.getElementById('renew_discount_amount_group'),
                discountUnit: document.getElementById('renew_discount_unit'),
                amountPaid: document.getElementById('renew_amount_paid'),
                fillFullPayable: document.getElementById('renew_fill_full_payable'),
                basePreview: document.getElementById('renew_base_preview'),
                discountPreview: document.getElementById('renew_discount_preview'),
                ptPreview: document.getElementById('renew_pt_preview'),
                payablePreview: document.getElementById('renew_payable_preview'),
                dueLabel: document.getElementById('renew_due_label'),
                duePreview: document.getElementById('renew_due_preview'),
                error: document.getElementById('renew_pricing_error'),
                submit: form.querySelector('button[type="submit"]'),
            };

            let latestPayable = 0;

            const update = () => {
                const customEnabled = Boolean(fields.customFeeEnabled?.checked);
                const discountType = fields.discountType?.value || 'none';
                const basePrice = customEnabled ? number(fields.customFeeAmount?.value) : defaultPlanPrice;
                const discountInput = number(fields.discountAmount?.value);
                const discount = discountType === 'percentage'
                    ? Math.round(basePrice * discountInput) / 100
                    : (discountType === 'fixed' ? discountInput : 0);
                const ptFee = number(fields.ptCustomFee?.value);
                const payable = Math.max(0, Math.round((basePrice - discount + ptFee) * 100) / 100);
                const paid = number(fields.amountPaid?.value);
                const balance = Math.round((payable - paid) * 100) / 100;
                const invalidDiscount = discount > basePrice;

                latestPayable = payable;

                fields.customAmountGroup?.classList.toggle('hidden', !customEnabled);
                if (fields.customFeeAmount) {
                    fields.customFeeAmount.required = customEnabled && canEditCustomFee;
                }
                fields.discountAmountGroup?.classList.toggle('hidden', discountType === 'none');
                if (fields.discountUnit) {
                    fields.discountUnit.textContent = discountType === 'percentage' ? '(%)' : '(₹)';
                }
                if (fields.discountAmount) {
                    fields.discountAmount.max = discountType === 'percentage' ? '100' : '';
                    fields.discountAmount.setCustomValidity(invalidDiscount ? 'Discount exceeds the membership price.' : '');
                }

                if (fields.basePreview) fields.basePreview.textContent = money(basePrice);
                if (fields.discountPreview) fields.discountPreview.textContent = `−${money(discount)}`;
                if (fields.ptPreview) fields.ptPreview.textContent = money(ptFee);
                if (fields.payablePreview) fields.payablePreview.textContent = money(payable);
                if (fields.dueLabel) fields.dueLabel.textContent = balance < 0 ? 'Credit after payment' : 'Balance due';
                if (fields.duePreview) fields.duePreview.textContent = money(Math.abs(balance));
                if (fields.error) {
                    fields.error.textContent = invalidDiscount ? 'The discount cannot exceed the base membership price.' : '';
                    fields.error.classList.toggle('hidden', !invalidDiscount);
                }
                if (fields.submit) {
                    fields.submit.disabled = invalidDiscount;
                }
            };

            fields.fillFullPayable?.addEventListener('click', () => {
                if (!fields.amountPaid) return;
                fields.amountPaid.value = latestPayable.toFixed(2);
                update();
            });

            form.addEventListener('input', update);
            form.addEventListener('change', update);
            update();
        });
    </script>
@endsection
