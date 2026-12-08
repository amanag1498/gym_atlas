<?php

namespace App\Services\Rewards;

use App\Models\MemberDailyStep;
use App\Models\MemberMembership;
use App\Models\MemberRewardEvent;
use App\Models\RewardGoal;
use App\Models\User;
use Carbon\Carbon;
use Carbon\CarbonInterface;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

class RewardGoalService
{
    public function __construct(private readonly MemberRewardService $rewards) {}

    /**
     * @return array<string, mixed>
     */
    public function validateRequest(Request $request, string $scope): array
    {
        $validated = $request->validate([
            'title' => ['required', 'string', 'min:2', 'max:100'],
            'description' => ['nullable', 'string', 'max:255'],
            'metric_type' => ['required', 'string', Rule::in(RewardGoal::METRICS)],
            'cadence' => ['required', 'string', Rule::in(RewardGoal::CADENCES)],
            'target_value' => ['required', 'integer', 'min:1', 'max:1000000'],
            'points' => ['required', 'integer', 'between:1,200'],
            'starts_on' => ['required_if:cadence,date_range', 'nullable', 'date_format:Y-m-d'],
            'ends_on' => ['required_if:cadence,date_range', 'nullable', 'date_format:Y-m-d', 'after_or_equal:starts_on'],
            'is_active' => ['sometimes', 'boolean'],
        ]);

        $points = (int) $validated['points'];

        return [
            'title' => trim($validated['title']),
            'description' => filled($validated['description'] ?? null) ? trim((string) $validated['description']) : null,
            'metric_type' => $validated['metric_type'],
            'cadence' => $validated['cadence'],
            'target_value' => (int) $validated['target_value'],
            'global_points' => $scope === RewardGoal::SCOPE_GLOBAL ? $points : 0,
            'gym_points' => $scope === RewardGoal::SCOPE_GYM ? $points : 0,
            'starts_on' => $validated['starts_on'] ?? null,
            'ends_on' => $validated['ends_on'] ?? null,
            'is_active' => array_key_exists('is_active', $validated) ? (bool) $validated['is_active'] : true,
        ];
    }

    /**
     * @return Collection<int, array<string, mixed>>
     */
    public function listGlobal(): Collection
    {
        $goals = RewardGoal::query()
            ->global()
            ->orderByDesc('is_active')
            ->orderBy('sort_order')
            ->orderByDesc('id')
            ->get();

        return $this->presentAdminList($goals);
    }

    /**
     * @return Collection<int, array<string, mixed>>
     */
    public function listForGym(int $gymId): Collection
    {
        $goals = RewardGoal::query()
            ->forGym($gymId)
            ->orderByDesc('is_active')
            ->orderBy('sort_order')
            ->orderByDesc('id')
            ->get();

        return $this->presentAdminList($goals);
    }

    public function create(string $scope, ?int $gymId, array $data, User $actor): RewardGoal
    {
        return RewardGoal::query()->create([
            ...$data,
            'scope' => $scope,
            'gym_id' => $scope === RewardGoal::SCOPE_GYM ? $gymId : null,
            'created_by_user_id' => $actor->id,
        ]);
    }

    public function update(RewardGoal $goal, array $data): RewardGoal
    {
        $goal->update($data);

        return $goal->fresh();
    }

    public function toggle(RewardGoal $goal): RewardGoal
    {
        $goal->update(['is_active' => ! $goal->is_active]);

        return $goal->fresh();
    }

    public function deleteOrDisable(RewardGoal $goal): string
    {
        $hasCompletions = MemberRewardEvent::query()
            ->where('source_type', 'reward_goal')
            ->where('source_id', $goal->id)
            ->exists();

        if ($hasCompletions) {
            $goal->update(['is_active' => false]);

            return 'disabled';
        }

        $goal->delete();

        return 'deleted';
    }

    /**
     * @param  list<string>  $metrics
     */
    public function evaluateForMember(User $member, ?int $gymId, array $metrics, ?CarbonInterface $at = null): void
    {
        if (! $this->rewards->enabled() || $metrics === []) {
            return;
        }

        $current = $this->resolveCurrentTime($at);
        $today = $current->toDateString();

        $gymRewardsActive = $gymId !== null && $this->rewards->gymEnabled($gymId);
        $membership = $gymRewardsActive
            ? MemberMembership::query()
                ->where('member_id', $member->id)
                ->where('gym_id', $gymId)
                ->where('status', 'active')
                ->whereDate('start_date', '<=', $today)
                ->whereDate('expiry_date', '>=', $today)
                ->latest('start_date')
                ->latest('id')
                ->first()
            : null;

        $goals = RewardGoal::query()
            ->active()
            ->whereIn('metric_type', $metrics)
            ->where(function ($query) use ($membership, $gymId): void {
                $query->where('scope', RewardGoal::SCOPE_GLOBAL);
                if ($membership !== null && $gymId !== null) {
                    $query->orWhere(function ($gymScope) use ($gymId): void {
                        $gymScope->where('scope', RewardGoal::SCOPE_GYM)
                            ->where('gym_id', $gymId);
                    });
                }
            })
            ->orderBy('id')
            ->get();

        foreach ($goals as $goal) {
            $window = $this->periodWindow($goal, $current);
            if ($window === null) {
                continue;
            }

            $progress = $this->progressForGoal($goal, $member, $window, $membership);
            if ($progress < $goal->target_value) {
                continue;
            }

            $eventKey = "goal:{$goal->id}:member:{$member->id}:period:{$window['key']}";
            $points = $goal->scope === RewardGoal::SCOPE_GLOBAL ? $goal->global_points : $goal->gym_points;
            if ($points <= 0) {
                continue;
            }

            DB::transaction(function () use ($goal, $member, $membership, $today, $current, $eventKey, $points, $window): void {
                $already = MemberRewardEvent::query()
                    ->where('event_key', $eventKey)
                    ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                    ->exists();
                if ($already) {
                    return;
                }

                $created = MemberRewardEvent::query()->firstOrCreate(['event_key' => $eventKey], [
                    'member_id' => $member->id,
                    'gym_id' => $goal->scope === RewardGoal::SCOPE_GYM ? $goal->gym_id : null,
                    'branch_id' => $goal->scope === RewardGoal::SCOPE_GYM ? $membership?->branch_id : null,
                    'member_membership_id' => $goal->scope === RewardGoal::SCOPE_GYM ? $membership?->id : null,
                    'type' => 'goal_completed',
                    'source_type' => 'reward_goal',
                    'source_id' => $goal->id,
                    'global_points' => $goal->global_points,
                    'gym_points' => $goal->gym_points,
                    'local_date' => $today,
                    'earned_at' => $current,
                    'description' => "{$goal->title} · +{$points}",
                    'metadata' => [
                        'goal_id' => $goal->id,
                        'scope' => $goal->scope,
                        'metric_type' => $goal->metric_type,
                        'cadence' => $goal->cadence,
                        'period_key' => $window['key'],
                    ],
                ]);

                if ($created->wasRecentlyCreated && $goal->global_points > 0) {
                    $this->rewards->tryAwardCenturionBadge((int) $member->id, $today, $current);
                }
            });
        }
    }

    /**
     * @return list<array<string, mixed>>
     */
    public function snapshotsForMember(User $member, ?MemberMembership $membership, ?CarbonInterface $at = null): array
    {
        if (! $this->rewards->enabled()) {
            return [];
        }

        $current = $this->resolveCurrentTime($at);
        $gymId = $membership && $this->rewards->gymEnabled((int) $membership->gym_id)
            ? (int) $membership->gym_id
            : null;

        $goals = RewardGoal::query()
            ->active()
            ->where(function ($query) use ($gymId): void {
                $query->where('scope', RewardGoal::SCOPE_GLOBAL);
                if ($gymId !== null) {
                    $query->orWhere(function ($gymScope) use ($gymId): void {
                        $gymScope->where('scope', RewardGoal::SCOPE_GYM)
                            ->where('gym_id', $gymId);
                    });
                }
            })
            ->orderByRaw("CASE WHEN scope = 'gym' THEN 0 ELSE 1 END")
            ->orderBy('sort_order')
            ->orderBy('id')
            ->get();

        $snapshots = [];
        foreach ($goals as $goal) {
            $window = $this->periodWindow($goal, $current);
            if ($window === null) {
                continue;
            }

            $currentValue = $this->progressForGoal($goal, $member, $window, $membership);
            $target = max(1, (int) $goal->target_value);

            $snapshots[] = [
                'id' => $goal->id,
                'scope' => $goal->scope,
                'gym_id' => $goal->gym_id,
                'title' => $goal->title,
                'description' => $goal->description,
                'metric_type' => $goal->metric_type,
                'cadence' => $goal->cadence,
                'target_value' => $target,
                'current_value' => $currentValue,
                'progress_ratio' => round(min(1, $currentValue / $target), 3),
                'completed' => $currentValue >= $target,
                'global_points' => (int) $goal->global_points,
                'gym_points' => (int) $goal->gym_points,
                'period_label' => $window['label'],
                'starts_on' => $goal->starts_on?->toDateString(),
                'ends_on' => $goal->ends_on?->toDateString(),
            ];
        }

        return $snapshots;
    }

    /**
     * @param  Collection<int, RewardGoal>  $goals
     * @return Collection<int, array<string, mixed>>
     */
    public function presentAdminList(Collection $goals): Collection
    {
        $completionCounts = $goals->isEmpty()
            ? collect()
            : MemberRewardEvent::query()
                ->where('source_type', 'reward_goal')
                ->whereIn('source_id', $goals->pluck('id'))
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->selectRaw('source_id, COUNT(*) as total')
                ->groupBy('source_id')
                ->pluck('total', 'source_id');

        return $goals->map(fn (RewardGoal $goal): array => $this->presentAdminGoal(
            $goal,
            (int) ($completionCounts[$goal->id] ?? 0),
        ))->values();
    }

    /**
     * @return array<string, mixed>
     */
    public function presentAdminGoal(RewardGoal $goal, int $completionsCount = 0): array
    {
        return [
            'id' => $goal->id,
            'scope' => $goal->scope,
            'gym_id' => $goal->gym_id,
            'title' => $goal->title,
            'description' => $goal->description,
            'metric_type' => $goal->metric_type,
            'cadence' => $goal->cadence,
            'target_value' => (int) $goal->target_value,
            'points' => $goal->scope === RewardGoal::SCOPE_GLOBAL ? (int) $goal->global_points : (int) $goal->gym_points,
            'global_points' => (int) $goal->global_points,
            'gym_points' => (int) $goal->gym_points,
            'starts_on' => $goal->starts_on?->toDateString(),
            'ends_on' => $goal->ends_on?->toDateString(),
            'is_active' => (bool) $goal->is_active,
            'completions_count' => $completionsCount,
            'created_at' => $goal->created_at?->toIso8601String(),
        ];
    }

    /**
     * @return array{key: string, start: string, end: string, label: string}|null
     */
    private function periodWindow(RewardGoal $goal, Carbon $current): ?array
    {
        $today = $current->toDateString();
        $startsOn = $goal->starts_on?->toDateString();
        $endsOn = $goal->ends_on?->toDateString();

        if ($startsOn !== null && $today < $startsOn) {
            return null;
        }
        if ($endsOn !== null && $today > $endsOn) {
            return null;
        }

        return match ($goal->cadence) {
            'daily' => [
                'key' => $today,
                'start' => $today,
                'end' => $today,
                'label' => 'Today',
            ],
            'weekly' => [
                'key' => $current->copy()->startOfWeek()->toDateString(),
                'start' => $current->copy()->startOfWeek()->toDateString(),
                'end' => $current->copy()->endOfWeek()->toDateString(),
                'label' => 'This week',
            ],
            'monthly' => [
                'key' => $current->format('Y-m'),
                'start' => $current->copy()->startOfMonth()->toDateString(),
                'end' => $current->copy()->endOfMonth()->toDateString(),
                'label' => 'This month',
            ],
            'date_range' => ($startsOn !== null && $endsOn !== null)
                ? [
                    'key' => "{$startsOn}_{$endsOn}",
                    'start' => $startsOn,
                    'end' => $endsOn,
                    'label' => 'Ends '.$goal->ends_on->format('d M'),
                ]
                : null,
            default => null,
        };
    }

    /**
     * @param  array{key: string, start: string, end: string, label: string}  $window
     */
    private function progressForGoal(
        RewardGoal $goal,
        User $member,
        array $window,
        ?MemberMembership $membership,
    ): int {
        $start = $window['start'];
        $end = $window['end'];

        if ($goal->metric_type === 'gym_visits' || $goal->metric_type === 'in_gym_workouts') {
            $eventType = match ([$goal->metric_type, $goal->scope]) {
                ['gym_visits', RewardGoal::SCOPE_GYM] => 'attendance',
                ['gym_visits', RewardGoal::SCOPE_GLOBAL] => 'attendance_global',
                ['in_gym_workouts', RewardGoal::SCOPE_GYM] => 'workout',
                default => 'workout_global',
            };

            return MemberRewardEvent::query()
                ->where('member_id', $member->id)
                ->where('type', $eventType)
                ->when($goal->scope === RewardGoal::SCOPE_GYM, fn ($query) => $query->where('gym_id', $goal->gym_id))
                ->whereDate('local_date', '>=', $start)
                ->whereDate('local_date', '<=', $end)
                ->whereNotIn('id', MemberRewardEvent::query()->select('reversal_of_event_id')->whereNotNull('reversal_of_event_id'))
                ->distinct()
                ->count('local_date');
        }

        if ($goal->metric_type === 'daily_steps') {
            return (int) (MemberDailyStep::query()
                ->where('user_id', $member->id)
                ->where('source', '!=', 'manual')
                ->whereDate('step_date', '>=', $start)
                ->whereDate('step_date', '<=', $end)
                ->max('steps') ?? 0);
        }

        if ($goal->metric_type === 'total_steps') {
            return (int) MemberDailyStep::query()
                ->where('user_id', $member->id)
                ->where('source', '!=', 'manual')
                ->whereDate('step_date', '>=', $start)
                ->whereDate('step_date', '<=', $end)
                ->sum('steps');
        }

        return 0;
    }

    private function resolveCurrentTime(?CarbonInterface $at): Carbon
    {
        $timezone = config('rewards.timezone');

        return $at
            ? Carbon::instance($at)->setTimezone($timezone)
            : now($timezone);
    }
}
