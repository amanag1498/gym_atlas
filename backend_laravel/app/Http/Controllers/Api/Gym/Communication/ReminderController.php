<?php

namespace App\Http\Controllers\Api\Gym\Communication;

use App\Enums\ReminderType;
use App\Http\Controllers\Controller;
use App\Http\Requests\Notification\RunReminderEngineRequest;
use App\Http\Resources\Notification\ScheduledReminderResource;
use App\Models\ScheduledReminder;
use App\Services\Authorization\ScopeResolver;
use App\Services\Notification\ReminderService;
use Illuminate\Http\Request;

class ReminderController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly ReminderService $reminderService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        $branch = $this->scopeResolver->resolveBranch($request);

        $baseScopeQuery = ScheduledReminder::query()
            ->where('gym_id', $gym->id)
            ->when($branch, fn ($builder) => $builder->where('branch_id', $branch->id));

        $search = $request->string('search')->trim()->toString();

        $query = (clone $baseScopeQuery)
            ->with(['user:id,name,email', 'branch:id,name', 'membership.membershipPlan:id,name'])
            ->when($request->filled('status'), fn ($builder) => $builder->where('status', $request->string('status')->trim()->toString()))
            ->when($request->filled('type'), fn ($builder) => $builder->where('type', $request->string('type')->trim()->toString()))
            ->when($search !== '', function ($builder) use ($search): void {
                $like = '%'.$search.'%';
                $builder->where(function ($sub) use ($like): void {
                    $sub->where('title', 'like', $like)
                        ->orWhere('body', 'like', $like)
                        ->orWhere('type', 'like', $like)
                        ->orWhereHas('user', fn ($userQuery) => $userQuery
                            ->where('name', 'like', $like)
                            ->orWhere('email', 'like', $like));
                });
            })
            ->latest('scheduled_for');

        $paginator = $query->paginate((int) $request->integer('per_page', 15));

        $types = collect(ReminderType::cases())
            ->mapWithKeys(fn (ReminderType $type): array => [
                $type->value => str($type->value)->replace('_', ' ')->title()->toString(),
            ])
            ->all();

        return $this->successWithMeta(
            ScheduledReminderResource::collection($paginator->getCollection()),
            [
                'pagination' => [
                    'current_page' => $paginator->currentPage(),
                    'from' => $paginator->firstItem(),
                    'last_page' => $paginator->lastPage(),
                    'path' => $paginator->path(),
                    'per_page' => $paginator->perPage(),
                    'to' => $paginator->lastItem(),
                    'total' => $paginator->total(),
                ],
                'summary' => [
                    'pending_count' => (clone $baseScopeQuery)->where('status', 'pending')->count(),
                    'sent_count' => (clone $baseScopeQuery)->where('status', 'sent')->count(),
                    'types' => $types,
                ],
            ],
            'Scheduled reminders fetched successfully.',
        );
    }

    public function runDue(RunReminderEngineRequest $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, false);
        $branch = $this->scopeResolver->resolveBranch($request, false);

        $processed = $this->reminderService->runDueReminders(
            type: $request->validated('type'),
            gymId: $gym?->id ?? $request->validated('gym_id'),
            branchId: $branch?->id ?? $request->validated('branch_id'),
        );

        return $this->success([
            'processed_count' => $processed->count(),
        ], 'Reminder engine processed due reminders successfully.');
    }
}
