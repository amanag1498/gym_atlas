<?php

namespace App\Services\Gym;

use App\Models\AttendanceLog;
use App\Models\Branch;
use App\Models\Gym;
use App\Models\GymClosure;
use App\Support\Scheduling\OperatingHours;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;

class GymOperatingStatusService
{
    /**
     * @return array{
     *     timings: array<string, list<array{open: string, close: string}>>,
     *     weekly_off: list<string>,
     *     opening_time: string|null,
     *     closing_time: string|null,
     *     timezone: string,
     *     source: string
     * }
     */
    public function resolveEffectiveSchedule(Gym $gym, ?Branch $branch = null): array
    {
        $branchSchedule = $branch
            ? OperatingHours::resolveSchedule(
                $branch->timings,
                $branch->weekly_off ?? [],
                $branch->opening_time,
                $branch->closing_time,
            )
            : [];

        $branchHasSlots = $branch !== null && collect($branchSchedule)->flatten(1)->isNotEmpty();

        if ($branchHasSlots) {
            $summary = OperatingHours::summarize($branchSchedule);

            return [
                'timings' => $branchSchedule,
                'weekly_off' => OperatingHours::weeklyOffFromTimings($branchSchedule),
                'opening_time' => $summary['opening_time'] ?? $branch->opening_time,
                'closing_time' => $summary['closing_time'] ?? $branch->closing_time,
                'timezone' => $this->timezoneFor($gym, $branch),
                'source' => 'branch',
            ];
        }

        $gymSchedule = OperatingHours::resolveSchedule(
            $gym->timings,
            $gym->weekly_off ?? [],
            $gym->opening_time,
            $gym->closing_time,
        );
        $summary = OperatingHours::summarize($gymSchedule);

        return [
            'timings' => $gymSchedule,
            'weekly_off' => collect($gym->weekly_off ?? [])
                ->map(fn (mixed $day): string => strtolower(trim((string) $day)))
                ->filter()
                ->values()
                ->all(),
            'opening_time' => $summary['opening_time'] ?? $gym->opening_time,
            'closing_time' => $summary['closing_time'] ?? $gym->closing_time,
            'timezone' => $this->timezoneFor($gym, $branch),
            'source' => 'gym',
        ];
    }

    /**
     * @return Collection<int, GymClosure>
     */
    public function upcomingClosuresFor(
        Gym $gym,
        ?Branch $branch = null,
        int $daysAhead = 30,
        ?Carbon $now = null,
        int $daysBack = 0,
    ): Collection {
        $timezone = $this->timezoneFor($gym, $branch);
        $current = ($now ? $now->copy() : Carbon::now($timezone))->setTimezone($timezone);
        $startDate = $current->copy()->subDays($daysBack)->toDateString();
        $endDate = $current->copy()->addDays($daysAhead)->toDateString();

        return GymClosure::query()
            ->where('gym_id', $gym->id)
            ->where(function ($query) use ($branch): void {
                $query->whereNull('branch_id');
                if ($branch !== null) {
                    $query->orWhere('branch_id', $branch->id);
                }
            })
            ->whereDate('closed_on', '>=', $startDate)
            ->whereDate('closed_on', '<=', $endDate)
            ->orderBy('closed_on')
            ->orderBy('id')
            ->get();
    }

    /**
     * @return array{
     *     operating_status: array<string, mixed>,
     *     weekly_schedule: list<array<string, mixed>>,
     *     upcoming_closures: list<array<string, mixed>>,
     *     schedule_source: string
     * }
     */
    public function statusFor(Gym $gym, ?Branch $branch = null, ?Carbon $now = null): array
    {
        $resolved = $this->resolveEffectiveSchedule($gym, $branch);
        $timezone = $resolved['timezone'];
        $current = ($now ? $now->copy() : Carbon::now($timezone))->setTimezone($timezone);
        $closures = $this->upcomingClosuresFor($gym, $branch, 30, $current, daysBack: 1);

        $closuresByDate = [];
        foreach ($closures as $closure) {
            $dateStr = $closure->closed_on->toDateString();
            // Prefer branch-specific closure reason over gym-wide if both exist on same day.
            if (! isset($closuresByDate[$dateStr]) || $closure->branch_id !== null) {
                $closuresByDate[$dateStr] = $closure->reason ?: 'Holiday';
            }
        }

        $operatingStatus = OperatingHours::statusNow(
            timings: $resolved['timings'],
            weeklyOff: $resolved['weekly_off'],
            openingTime: $resolved['opening_time'],
            closingTime: $resolved['closing_time'],
            timezone: $timezone,
            closuresByDate: $closuresByDate,
            now: $current,
        );

        $hasConfiguredHours = collect($resolved['timings'])->flatten(1)->isNotEmpty();

        $weeklySchedule = $hasConfiguredHours
            ? OperatingHours::weeklySchedule(
                schedule: $resolved['timings'],
                weeklyOff: $resolved['weekly_off'],
                timezone: $timezone,
                now: $current,
            )
            : [];

        $upcomingClosures = $closures
            ->filter(fn (GymClosure $closure): bool => $closure->closed_on->toDateString() >= $current->toDateString())
            ->map(function (GymClosure $closure) use ($current): array {
                $closedOn = $closure->closed_on->toDateString();
                $daysAway = (int) $current->copy()->startOfDay()->diffInDays(
                    Carbon::parse($closedOn, $current->timezone)->startOfDay(),
                    false,
                );

                return [
                    'id' => $closure->id,
                    'closed_on' => $closedOn,
                    'reason' => $closure->reason,
                    'scope' => $closure->branch_id === null ? 'gym' : 'branch',
                    'branch_id' => $closure->branch_id,
                    'is_today' => $daysAway === 0,
                    'days_away' => $daysAway,
                ];
            })->values()->all();

        return [
            'operating_status' => $operatingStatus,
            'weekly_schedule' => $weeklySchedule,
            'upcoming_closures' => $upcomingClosures,
            'schedule_source' => $resolved['source'],
        ];
    }

    /**
     * @return array{
     *     members_in_gym_count: int,
     *     busyness_level: string,
     *     busyness_label: string,
     *     updated_at: string
     * }
     */
    public function liveOccupancyFor(Gym $gym, ?Branch $branch = null, ?Carbon $now = null): array
    {
        $timezone = $this->timezoneFor($gym, $branch);
        $current = ($now ? $now->copy() : Carbon::now($timezone))->setTimezone($timezone);
        $appNow = $current->copy()->setTimezone(config('app.timezone'));

        $count = AttendanceLog::query()
            ->where('gym_id', $gym->id)
            ->when($branch !== null, fn ($query) => $query->where('branch_id', $branch->id))
            ->currentlyInGym($appNow)
            ->distinct('member_id')
            ->count('member_id');

        $peakReference = $this->recentDailyPeakFor($gym, $branch, $current);
        [$level, $label] = $this->classifyBusyness($count, $peakReference);

        return [
            'members_in_gym_count' => $count,
            'busyness_level' => $level,
            'busyness_label' => $label,
            'updated_at' => $current->toIso8601String(),
        ];
    }

    /**
     * @return array{
     *     operating_status: array<string, mixed>,
     *     live_occupancy: array<string, mixed>,
     *     upcoming_closure: array<string, mixed>|null
     * }
     */
    public function summaryForRelationship(Gym $gym, ?Branch $branch = null, ?Carbon $now = null): array
    {
        $statusBundle = $this->statusFor($gym, $branch, $now);
        $occupancy = $this->liveOccupancyFor($gym, $branch, $now);

        $soonClosure = collect($statusBundle['upcoming_closures'])
            ->first(fn (array $closure): bool => $closure['days_away'] >= 0 && $closure['days_away'] <= 3);

        return [
            'operating_status' => $statusBundle['operating_status'],
            'live_occupancy' => $occupancy,
            'upcoming_closure' => $soonClosure,
        ];
    }

    private function timezoneFor(Gym $gym, ?Branch $branch): string
    {
        $timezone = $branch?->timezone ?: ($gym->timezone ?: config('app.timezone'));
        $country = strtolower(trim((string) ($branch?->country ?: $gym->country)));

        // Older Indian branches may still carry the previous UTC default.
        if (in_array($country, ['india', 'in', 'ind'], true)
            && in_array($timezone, ['UTC', 'Etc/UTC', 'GMT', 'Etc/GMT'], true)) {
            return 'Asia/Kolkata';
        }

        return $timezone;
    }

    private function recentDailyPeakFor(Gym $gym, ?Branch $branch, Carbon $current): int
    {
        $since = $current->copy()->startOfDay()->subDays(30)->setTimezone(config('app.timezone'));
        $row = AttendanceLog::query()
            ->selectRaw('DATE(checked_in_at) as visit_date, COUNT(DISTINCT member_id) as members_count')
            ->where('gym_id', $gym->id)
            ->when($branch !== null, fn ($query) => $query->where('branch_id', $branch->id))
            ->where('checked_in_at', '>=', $since)
            ->groupByRaw('DATE(checked_in_at)')
            ->orderByDesc('members_count')
            ->first();

        return (int) ($row?->members_count ?? 0);
    }

    /**
     * @return array{0: string, 1: string}
     */
    private function classifyBusyness(int $count, int $peakReference): array
    {
        if ($count <= 0) {
            return ['quiet', 'Quiet'];
        }

        if ($peakReference >= 10) {
            $ratio = $count / $peakReference;
            if ($ratio > 0.70) {
                return ['busy', 'Busy'];
            }
            if ($ratio >= 0.35) {
                return ['moderate', 'Moderate'];
            }

            return ['quiet', 'Quiet'];
        }

        if ($count >= 16) {
            return ['busy', 'Busy'];
        }
        if ($count >= 6) {
            return ['moderate', 'Moderate'];
        }

        return ['quiet', 'Quiet'];
    }
}
