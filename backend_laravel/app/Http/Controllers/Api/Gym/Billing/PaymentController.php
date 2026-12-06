<?php

namespace App\Http\Controllers\Api\Gym\Billing;

use App\Enums\PaymentRecordStatus;
use App\Enums\PaymentStatus;
use App\Enums\RoleName;
use App\Http\Controllers\Controller;
use App\Http\Requests\Billing\MarkMembershipPaymentStatusRequest;
use App\Http\Requests\Billing\ReversePaymentRequest;
use App\Http\Requests\Billing\StoreGymPaymentRequest;
use App\Http\Requests\Billing\StorePaymentRequest;
use App\Http\Requests\Web\Gym\ReverseGymLedgerEntryRequest;
use App\Http\Requests\Web\Gym\StoreGymLedgerEntryRequest;
use App\Http\Resources\Billing\MemberMembershipResource;
use App\Http\Resources\Billing\PaymentResource;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\GymLedgerEntry;
use App\Models\MemberMembership;
use App\Models\MemberProfile;
use App\Models\Payment;
use App\Models\User;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopedPermissionResolver;
use App\Services\Authorization\ScopeResolver;
use App\Services\Billing\BillingAccessService;
use App\Services\Billing\PaymentInvoicePdfService;
use App\Services\Billing\PaymentService;
use App\Services\Gym\GymLedgerService;
use App\Services\Members\GymMemberAccessService;
use App\Services\Web\CsvStreamService;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpFoundation\StreamedResponse;

class PaymentController extends Controller
{
    public function __construct(
        private readonly BillingAccessService $billingAccessService,
        private readonly PaymentService $paymentService,
        private readonly AuditLogService $auditLogService,
        private readonly ScopeResolver $scopeResolver,
        private readonly ScopedPermissionResolver $scopedPermissionResolver,
        private readonly GymMemberAccessService $gymMemberAccessService,
        private readonly GymLedgerService $gymLedgerService,
        private readonly PaymentInvoicePdfService $paymentInvoicePdfService,
        private readonly CsvStreamService $csvStreamService,
    ) {}

    public function index(Request $request)
    {
        $this->assertBillingViewAccess($request, $this->resolvedGymId($request), $this->resolvedBranchId($request));
        $payments = $this->basePaymentsQuery($request)
            ->latest('paid_at')
            ->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($payments, PaymentResource::collection($payments->getCollection()), 'Payments fetched successfully.');
    }

    public function dues(Request $request)
    {
        $this->assertBillingViewAccess($request, $this->resolvedGymId($request), $this->resolvedBranchId($request));
        $query = $this->baseMembershipsQuery($request)
            ->whereIn('payment_status', [
                PaymentStatus::Unpaid->value,
                PaymentStatus::Partial->value,
                PaymentStatus::Overdue->value,
            ])
            ->orderBy('due_date');

        if ($request->boolean('overdue_only')) {
            $query->where('payment_status', PaymentStatus::Overdue->value);
        } elseif ($request->boolean('exclude_overdue')) {
            $query->where('payment_status', '!=', PaymentStatus::Overdue->value)
                ->where(function (Builder $builder): void {
                    $builder->whereNull('due_date')
                        ->orWhereDate('due_date', '>=', today()->toDateString());
                });
        }

        $memberships = $query->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($memberships, MemberMembershipResource::collection($memberships->getCollection()), 'Pending dues fetched successfully.');
    }

    public function memberPayments(User $member, Request $request)
    {
        $gymId = $this->resolvedGymId($request);
        $branchId = $this->resolvedBranchId($request);
        $profileQuery = MemberProfile::query()
            ->where('user_id', $member->id)
            ->whereIn('gym_id', $this->scopeResolver->gymsQuery($request->user())->pluck('gyms.id'))
            ->when($gymId, fn (Builder $query) => $query->where('gym_id', $gymId));
        $this->gymMemberAccessService->scopeAccessibleProfiles($profileQuery);
        abort_unless($profileQuery->exists(), 404);
        $this->assertBillingViewAccess($request, $gymId, $branchId);
        $payments = $this->basePaymentsQuery($request)
            ->where('member_id', $member->id)
            ->latest('paid_at')
            ->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($payments, PaymentResource::collection($payments->getCollection()), 'Member payment history fetched successfully.');
    }

    public function reports(Request $request)
    {
        $this->assertBillingViewAccess($request, $this->resolvedGymId($request), $this->resolvedBranchId($request));
        $paymentsQuery = $this->basePaymentsQuery($request);
        $duesQuery = $this->baseMembershipsQuery($request);

        $totalCollection = (float) (clone $paymentsQuery)
            ->where('status', PaymentRecordStatus::Recorded->value)
            ->sum('amount');

        $monthlyCollection = (float) (clone $paymentsQuery)
            ->where('status', PaymentRecordStatus::Recorded->value)
            ->whereBetween('paid_at', [now()->startOfMonth(), now()->endOfMonth()])
            ->sum('amount');

        $pendingDues = (float) (clone $duesQuery)
            ->whereIn('payment_status', [PaymentStatus::Unpaid->value, PaymentStatus::Partial->value, PaymentStatus::Overdue->value])
            ->sum('due_amount');

        $overdueDues = (float) (clone $duesQuery)
            ->where('payment_status', PaymentStatus::Overdue->value)
            ->sum('due_amount');

        return $this->success([
            'total_collection' => $totalCollection,
            'monthly_collection' => $monthlyCollection,
            'pending_dues' => $pendingDues,
            'overdue_dues' => $overdueDues,
            'payment_mode_summary' => (clone $paymentsQuery)
                ->selectRaw('payment_mode, SUM(amount) as total_amount, COUNT(*) as payments_count')
                ->groupBy('payment_mode')
                ->get()
                ->map(fn (Payment $payment): array => [
                    'payment_mode' => $payment->payment_mode,
                    'total_amount' => (float) $payment->total_amount,
                    'payments_count' => (int) $payment->payments_count,
                ])
                ->values(),
        ], 'Payment report fetched successfully.');
    }

    public function show(Payment $payment, Request $request)
    {
        $this->billingAccessService->assertGymAccess($request->user(), $payment->gym_id);
        $this->billingAccessService->assertBranchAccess($request->user(), $payment->gym_id, $payment->branch_id);
        $this->assertBillingViewAccess($request, $payment->gym_id, $payment->branch_id);

        return $this->success(
            PaymentResource::make($payment->load(['member', 'membership.membershipPlan', 'branch', 'collector', 'receipt'])),
            'Payment fetched successfully.'
        );
    }

    public function invoice(Payment $payment, Request $request)
    {
        $this->billingAccessService->assertGymAccess($request->user(), $payment->gym_id);
        $this->billingAccessService->assertBranchAccess($request->user(), $payment->gym_id, $payment->branch_id);
        $this->assertBillingViewAccess($request, $payment->gym_id, $payment->branch_id);
        $invoice = $this->paymentInvoicePdfService->generate($payment);

        return response($invoice['content'], 200, [
            'Content-Type' => 'application/pdf',
            'Content-Disposition' => 'attachment; filename="'.$invoice['filename'].'"',
            'Content-Length' => (string) strlen($invoice['content']),
        ]);
    }

    public function reverse(ReversePaymentRequest $request, Payment $payment)
    {
        $gym = $this->billingAccessService->assertGymAccess($request->user(), $payment->gym_id);
        $branch = $this->billingAccessService->assertBranchAccess($request->user(), $payment->gym_id, $payment->branch_id);
        $this->assertCollectPaymentAccess($request, $payment->gym_id, $payment->branch_id);
        $oldValues = $payment->toArray();
        $reversed = $this->paymentService->reversePayment($payment->fresh(['membership.membershipPlan', 'receipt']), $request->validated('reason'));
        $this->auditLogService->log('gym.payment.reversed', 'update', $request, $reversed, $gym, $branch, $oldValues, $reversed->toArray(), context: ['reason' => $request->validated('reason')]);

        return $this->success(PaymentResource::make($reversed), 'Payment reversed successfully.');
    }

    public function ledgerEntries(Request $request)
    {
        [$gym, $branch] = $this->resolveLedgerScope($request);
        $query = $this->filteredLedgerQuery($request, $gym, $branch);

        $postedQuery = (clone $query)->where('status', 'posted');
        $inflow = round((float) (clone $postedQuery)->where('direction', 'inflow')->sum('amount'), 2);
        $outflow = round((float) (clone $postedQuery)->where('direction', 'outflow')->sum('amount'), 2);
        $summary = [
            'inflow' => $inflow,
            'outflow' => $outflow,
            'net' => round($inflow - $outflow, 2),
            'closing_balance' => round($inflow - $outflow, 2),
            'manual_entries' => (clone $query)->where('source_type', 'manual')->count(),
            'reversed_entries' => (clone $query)->where('status', 'reversed')->count(),
        ];

        $entries = (clone $query)
            ->orderByDesc('occurred_at')
            ->orderByDesc('id')
            ->paginate((int) $request->integer('per_page', 20));

        $this->attachLedgerRunningBalances($entries, $query);

        return $this->successWithMeta(
            $entries->getCollection()->map(function (GymLedgerEntry $entry): array {
                $data = $entry->toArray();
                $data['amount'] = (float) $entry->amount;

                return $data;
            })->values()->all(),
            [
                'pagination' => [
                    'current_page' => $entries->currentPage(),
                    'from' => $entries->firstItem(),
                    'last_page' => $entries->lastPage(),
                    'path' => $entries->path(),
                    'per_page' => $entries->perPage(),
                    'to' => $entries->lastItem(),
                    'total' => $entries->total(),
                ],
                'summary' => $summary,
            ],
            'Finance ledger fetched successfully.',
        );
    }

    public function exportLedgerEntries(Request $request): StreamedResponse
    {
        [$gym, $branch] = $this->resolveLedgerScope($request);
        $query = $this->filteredLedgerQuery($request, $gym, $branch);

        return $this->csvStreamService->download(
            'gym-ledger-'.$gym->id.'-'.now()->format('Ymd-His').'.csv',
            ['Date', 'Type', 'Direction', 'Category', 'Title', 'Amount', 'Status', 'Branch', 'Reference', 'Recorded By'],
            $query->orderByDesc('occurred_at')->orderByDesc('id')->get()->map(fn (GymLedgerEntry $entry): array => [
                optional($entry->occurred_at)->format('Y-m-d H:i:s') ?? '',
                (string) $entry->entry_type,
                (string) $entry->direction,
                (string) $entry->category,
                (string) $entry->title,
                number_format((float) $entry->amount, 2, '.', ''),
                (string) $entry->status,
                (string) ($entry->branch?->name ?? 'Gym-wide'),
                (string) ($entry->reference ?? ''),
                (string) ($entry->creator?->name ?? 'System'),
            ]),
        );
    }

    public function storeLedgerEntry(StoreGymLedgerEntryRequest $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $branch = $this->scopeResolver->resolveBranch($request, false);
        $branchId = $request->integer('branch_id') ?: $branch?->id;
        $this->assertCollectPaymentAccess($request, $gym->id, $branchId);
        if ($branchId) {
            abort_unless($this->scopeResolver->canAccessBranch($request->user(), $branchId), 403);
        }
        $entry = $this->gymLedgerService->createManualEntry($gym, $request->user(), [...$request->validated(), 'branch_id' => $branchId]);
        $entry->load(['branch:id,name', 'creator:id,name,email']);
        $this->auditLogService->log('gym.ledger.entry.created', 'create', $request, $entry, $gym, $entry->branch, newValues: $entry->toArray());

        return $this->success($entry, 'Ledger entry recorded successfully.', 201);
    }

    public function reverseLedgerEntry(ReverseGymLedgerEntryRequest $request, GymLedgerEntry $ledgerEntry)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        abort_unless((int) $ledgerEntry->gym_id === (int) $gym->id, 404);
        $this->assertCollectPaymentAccess($request, $gym->id, $ledgerEntry->branch_id);
        if ($ledgerEntry->branch_id) {
            abort_unless($this->scopeResolver->canAccessBranch($request->user(), $ledgerEntry->branch_id), 404);
        }
        $oldValues = $ledgerEntry->toArray();
        $reversed = $this->gymLedgerService->reverseManualEntry($ledgerEntry, $request->user(), $request->validated('reason'));
        $this->auditLogService->log('gym.ledger.entry.reversed', 'update', $request, $reversed, $gym, $reversed->branch, $oldValues, $reversed->toArray(), context: ['reason' => $request->validated('reason')]);

        return $this->success($reversed, 'Ledger entry reversed successfully.');
    }

    public function history(MemberMembership $memberMembership, Request $request)
    {
        $this->authorize('view', $memberMembership);
        $this->billingAccessService->assertMembershipAccess($request->user(), $memberMembership);
        $this->assertBillingViewAccess($request, $memberMembership->gym_id, $memberMembership->branch_id);

        $payments = $memberMembership->payments()
            ->with('receipt')
            ->latest('paid_at')
            ->paginate((int) $request->integer('per_page', 15));

        return $this->paginated($payments, PaymentResource::collection($payments->getCollection()), 'Payment history fetched successfully.');
    }

    public function storeForMembership(StorePaymentRequest $request, MemberMembership $memberMembership)
    {
        $this->authorize('update', $memberMembership);
        $scopedGym = $this->scopeResolver->resolveGym($request, false);
        $scopedBranch = $this->scopeResolver->resolveBranch($request, false);
        abort_if(
            ($scopedGym && (int) $scopedGym->id !== (int) $memberMembership->gym_id)
                || ($scopedBranch && (int) $scopedBranch->id !== (int) $memberMembership->branch_id),
            403,
            'The membership belongs to a different gym or branch.'
        );
        $gym = $this->billingAccessService->assertGymAccess($request->user(), $memberMembership->gym_id);
        $branch = $this->billingAccessService->assertBranchAccess($request->user(), $memberMembership->gym_id, $memberMembership->branch_id);
        $this->assertCollectPaymentAccess($request, $memberMembership->gym_id, $memberMembership->branch_id);

        $payment = $this->paymentService->recordPayment($memberMembership->fresh(['payments', 'membershipPlan']), $request->user(), $request->validated());

        $this->auditLogService->log(
            event: 'payment.recorded',
            action: 'create',
            request: $request,
            subject: $payment,
            gym: $gym,
            branch: $branch,
            newValues: $payment->toArray(),
        );

        return $this->success(PaymentResource::make($payment), 'Payment recorded successfully.', 201);
    }

    public function store(StoreGymPaymentRequest $request)
    {
        $memberMembership = MemberMembership::query()->findOrFail($request->validated('member_membership_id'));
        $memberId = $request->validated('member_id');
        if ($memberId !== null && (int) $memberId !== (int) $memberMembership->member_id) {
            throw ValidationException::withMessages([
                'member_membership_id' => ['Select a membership for the chosen member.'],
            ]);
        }

        return $this->storeForMembership($request, $memberMembership);
    }

    public function markPaid(MarkMembershipPaymentStatusRequest $request, MemberMembership $memberMembership)
    {
        $this->authorize('update', $memberMembership);
        $gym = $this->billingAccessService->assertGymAccess($request->user(), $memberMembership->gym_id);
        $branch = $this->billingAccessService->assertBranchAccess($request->user(), $memberMembership->gym_id, $memberMembership->branch_id);
        $this->assertCollectPaymentAccess($request, $memberMembership->gym_id, $memberMembership->branch_id);

        $payment = $this->paymentService->markPaid(
            $memberMembership->fresh(['payments', 'membershipPlan']),
            $request->user(),
            $request->validated('payment_mode'),
            $request->validated('notes'),
            $request->validated('paid_at'),
        );

        $this->auditLogService->log(
            event: 'payment.marked_paid',
            action: 'update',
            request: $request,
            subject: $payment,
            gym: $gym,
            branch: $branch,
            newValues: $payment->toArray(),
        );

        return $this->success(PaymentResource::make($payment), 'Membership marked paid successfully.');
    }

    public function markUnpaid(MarkMembershipPaymentStatusRequest $request, MemberMembership $memberMembership)
    {
        $this->authorize('update', $memberMembership);
        $gym = $this->billingAccessService->assertGymAccess($request->user(), $memberMembership->gym_id);
        $branch = $this->billingAccessService->assertBranchAccess($request->user(), $memberMembership->gym_id, $memberMembership->branch_id);
        $this->assertCollectPaymentAccess($request, $memberMembership->gym_id, $memberMembership->branch_id);

        $membership = $this->paymentService->markUnpaid(
            $memberMembership->fresh(['payments', 'membershipPlan']),
            $request->validated('reason'),
        );

        $this->auditLogService->log(
            event: 'payment.marked_unpaid',
            action: 'update',
            request: $request,
            subject: $membership,
            gym: $gym,
            branch: $branch,
            newValues: $membership->toArray(),
            context: ['reason' => $request->validated('reason')],
        );

        return $this->success(
            MemberMembershipResource::make($membership->load(['member', 'membershipPlan', 'payments.receipt'])),
            'Membership marked unpaid successfully.'
        );
    }

    private function basePaymentsQuery(Request $request): Builder
    {
        $query = Payment::query()
            ->with(['member', 'membership.membershipPlan', 'branch', 'collector', 'receipt'])
            ->whereIn('gym_id', $this->scopeResolver->gymsQuery($request->user())->pluck('gyms.id'));

        if (! in_array($request->user()->active_role, [RoleName::GymOwner->value, RoleName::PlatformAdmin->value], true)) {
            $query->whereIn('branch_id', $this->scopeResolver->branchesQuery($request->user())->pluck('branches.id'));
        }

        $gymId = $this->resolvedGymId($request);
        if ($gymId) {
            $query->where('gym_id', $gymId);
        }

        $branchId = $this->resolvedBranchId($request);
        if ($branchId) {
            $query->where('branch_id', $branchId);
        }

        if ($request->filled('payment_mode')) {
            $query->where('payment_mode', $request->string('payment_mode')->toString());
        }

        if ($request->filled('payment_status')) {
            $query->whereHas('membership', fn (Builder $builder) => $builder->where('payment_status', $request->string('payment_status')->toString()));
        }

        if ($request->filled('member_search')) {
            $search = '%'.$request->string('member_search')->trim().'%';
            $query->whereHas('member', fn (Builder $builder) => $builder
                ->where('name', 'like', $search)
                ->orWhere('email', 'like', $search)
                ->orWhere('phone', 'like', $search));
        }

        if ($request->filled('start_date')) {
            $query->whereDate('paid_at', '>=', $request->date('start_date')?->toDateString());
        }

        if ($request->filled('end_date')) {
            $query->whereDate('paid_at', '<=', $request->date('end_date')?->toDateString());
        }

        return $query;
    }

    private function baseMembershipsQuery(Request $request): Builder
    {
        $query = MemberMembership::query()
            ->with(['member', 'membershipPlan', 'branch'])
            ->whereIn('gym_id', $this->scopeResolver->gymsQuery($request->user())->pluck('gyms.id'));

        if (! in_array($request->user()->active_role, [RoleName::GymOwner->value, RoleName::PlatformAdmin->value], true)) {
            $query->whereIn('branch_id', $this->scopeResolver->branchesQuery($request->user())->pluck('branches.id'));
        }

        $gymId = $this->resolvedGymId($request);
        if ($gymId) {
            $query->where('gym_id', $gymId);
        }

        $branchId = $this->resolvedBranchId($request);
        if ($branchId) {
            $query->where('branch_id', $branchId);
        }

        if ($request->filled('member_search')) {
            $search = '%'.$request->string('member_search')->trim().'%';
            $query->whereHas('member', fn (Builder $builder) => $builder
                ->where('name', 'like', $search)
                ->orWhere('email', 'like', $search)
                ->orWhere('phone', 'like', $search));
        }

        if ($request->filled('payment_status')) {
            $query->where('payment_status', $request->string('payment_status')->toString());
        }

        return $query;
    }

    /**
     * @return array{0: Gym, 1: Branch|null}
     */
    private function resolveLedgerScope(Request $request): array
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $branch = $this->scopeResolver->resolveBranch($request, false);

        if ($branch && (int) $branch->gym_id !== (int) $gym->id) {
            throw ValidationException::withMessages([
                'branch_id' => ['The selected branch does not belong to the selected gym.'],
            ]);
        }

        $this->assertBillingViewAccess($request, $gym->id, $branch?->id);

        return [$gym, $branch];
    }

    private function filteredLedgerQuery(Request $request, Gym $gym, ?Branch $branch): Builder
    {
        $query = GymLedgerEntry::query()
            ->with(['branch:id,name', 'creator:id,name,email'])
            ->where('gym_id', $gym->id);

        if ($request->filled('branch_id')) {
            $query->where('branch_id', $request->integer('branch_id'));
        } elseif ($branch) {
            $query->where(function (Builder $builder) use ($branch): void {
                $builder->where('branch_id', $branch->id)
                    ->orWhereNull('branch_id');
            });
        } elseif (! in_array($request->user()?->active_role, [RoleName::GymOwner->value, RoleName::PlatformAdmin->value], true)) {
            $accessibleBranchIds = $this->scopeResolver
                ->branchesQuery($request->user())
                ->where('gym_id', $gym->id)
                ->pluck('branches.id');

            $query->where(function (Builder $builder) use ($accessibleBranchIds): void {
                $builder->whereIn('branch_id', $accessibleBranchIds)
                    ->orWhereNull('branch_id');
            });
        }

        $searchInput = trim($request->string('search')->toString() ?: $request->string('ledger_search')->toString());
        if ($searchInput !== '') {
            $search = '%'.$searchInput.'%';
            $query->where(function (Builder $builder) use ($search): void {
                $builder->where('title', 'like', $search)
                    ->orWhere('description', 'like', $search)
                    ->orWhere('reference', 'like', $search)
                    ->orWhere('category', 'like', $search);
            });
        }

        $direction = trim($request->string('direction')->toString() ?: $request->string('ledger_direction')->toString());
        if ($direction !== '') {
            $query->where('direction', $direction);
        }

        $status = trim($request->string('status')->toString() ?: $request->string('ledger_status')->toString());
        if ($status !== '') {
            $query->where('status', $status);
        }

        $entryType = trim($request->string('entry_type')->toString() ?: $request->string('ledger_entry_type')->toString());
        if ($entryType !== '') {
            if ($entryType === 'payroll') {
                $query->where('category', 'payroll');
            } elseif ($entryType === 'membership_payment') {
                $query->whereIn('entry_type', ['membership_collection', 'membership_payment']);
            } else {
                $query->where('entry_type', $entryType);
            }
        }

        if ($request->filled('start_date')) {
            $query->whereDate('occurred_at', '>=', $request->date('start_date')?->toDateString());
        }

        if ($request->filled('end_date')) {
            $query->whereDate('occurred_at', '<=', $request->date('end_date')?->toDateString());
        }

        return $query;
    }

    private function attachLedgerRunningBalances($paginator, Builder $baseQuery): void
    {
        $collection = $paginator->getCollection();
        if ($collection->isEmpty()) {
            return;
        }

        /** @var GymLedgerEntry $oldest */
        $oldest = $collection->last();

        $balanceBeforePage = (float) (clone $baseQuery)
            ->where('status', 'posted')
            ->where(function (Builder $builder) use ($oldest): void {
                $builder->where('occurred_at', '<', $oldest->occurred_at)
                    ->orWhere(function (Builder $nested) use ($oldest): void {
                        $nested->where('occurred_at', $oldest->occurred_at)
                            ->where('id', '<', $oldest->id);
                    });
            })
            ->selectRaw("COALESCE(SUM(CASE WHEN direction = 'inflow' THEN amount ELSE -amount END), 0) as balance")
            ->value('balance');

        $running = $balanceBeforePage;
        $mapped = [];

        $collection
            ->sortBy([
                ['occurred_at', 'asc'],
                ['id', 'asc'],
            ])
            ->each(function (GymLedgerEntry $entry) use (&$running, &$mapped): void {
                $impact = $this->gymLedgerService->signedAmount($entry);
                $running = round($running + $impact, 2);
                $entry->setAttribute('impact_amount', $impact);
                $entry->setAttribute('running_balance', $running);
                $mapped[$entry->id] = $entry;
            });

        $paginator->setCollection($collection->map(fn (GymLedgerEntry $entry) => $mapped[$entry->id] ?? $entry));
    }

    private function resolvedGymId(Request $request): ?int
    {
        $gymId = (int) ($request->integer('gym_id') ?: $request->header('X-Gym-Id'));
        if ($gymId > 0) {
            return $gymId;
        }

        return $this->scopeResolver->resolveGym($request, false)?->id;
    }

    private function resolvedBranchId(Request $request): ?int
    {
        $branchId = (int) ($request->integer('branch_id') ?: $request->header('X-Branch-Id'));

        return $branchId > 0 ? $branchId : null;
    }

    private function assertBillingViewAccess(Request $request, ?int $gymId = null, ?int $branchId = null): void
    {
        $user = $request->user();
        $role = $user?->active_role;

        if (in_array($role, [RoleName::GymOwner->value, RoleName::PlatformAdmin->value], true)) {
            return;
        }

        $user?->loadMissing(['gyms', 'branches']);
        $gymId = $gymId ?: $this->resolvedGymId($request);
        $branchId = $branchId ?: $this->resolvedBranchId($request);

        abort_unless(
            $this->scopedPermissionResolver->hasCustomPermission($user, 'view_billing', $gymId, $branchId),
            403
        );
    }

    private function assertCollectPaymentAccess(Request $request, ?int $gymId = null, ?int $branchId = null): void
    {
        $user = $request->user();
        $role = $user?->active_role;

        if (in_array($role, [RoleName::GymOwner->value, RoleName::PlatformAdmin->value], true)) {
            return;
        }

        $user?->loadMissing(['gyms', 'branches']);
        $gymId = $gymId ?: $this->resolvedGymId($request);
        $branchId = $branchId ?: $this->resolvedBranchId($request);

        abort_unless(
            $this->scopedPermissionResolver->hasCustomPermission($user, 'collect_payment', $gymId, $branchId),
            403
        );
    }
}
