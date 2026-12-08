<?php

namespace App\Support\Scheduling;

use Illuminate\Support\Carbon;

class OperatingHours
{
    /**
     * @var list<string>
     */
    public const DAYS = [
        'monday',
        'tuesday',
        'wednesday',
        'thursday',
        'friday',
        'saturday',
        'sunday',
    ];

    /**
     * @param  array<string, mixed>|null  $timings
     * @param  list<string>  $weeklyOff
     * @return array<string, list<array{open: string, close: string}>>
     */
    public static function normalize(?array $timings, array $weeklyOff = []): array
    {
        $normalized = [];
        $closedDays = collect($weeklyOff)
            ->map(fn (mixed $day): string => strtolower(trim((string) $day)))
            ->filter(fn (string $day): bool => in_array($day, self::DAYS, true))
            ->values()
            ->all();

        foreach (self::DAYS as $day) {
            if (in_array($day, $closedDays, true)) {
                $normalized[$day] = [];

                continue;
            }

            $slots = self::normalizeDaySlots($timings[$day] ?? null);
            $normalized[$day] = $slots;
        }

        return $normalized;
    }

    /**
     * @param  array<string, list<array{open: string, close: string}>>  $timings
     * @return list<string>
     */
    public static function weeklyOffFromTimings(array $timings): array
    {
        return collect(self::DAYS)
            ->filter(fn (string $day): bool => empty($timings[$day] ?? []))
            ->values()
            ->all();
    }

    /**
     * @return array{opening_time: string|null, closing_time: string|null}
     */
    public static function summarize(array $timings): array
    {
        $windows = collect($timings)
            ->flatMap(fn (mixed $daySlots) => is_array($daySlots) ? $daySlots : [])
            ->filter(fn (mixed $slot): bool => is_array($slot) && filled($slot['open'] ?? null) && filled($slot['close'] ?? null))
            ->values();

        if ($windows->isEmpty()) {
            return ['opening_time' => null, 'closing_time' => null];
        }

        return [
            'opening_time' => $windows->min('open'),
            'closing_time' => $windows->max('close'),
        ];
    }

    /**
     * @param  list<string>  $weeklyOff
     * @return array<string, list<array{open: string, close: string}>>
     */
    public static function buildFromFlat(?string $openingTime, ?string $closingTime, array $weeklyOff = []): array
    {
        $open = self::normalizeTime($openingTime);
        $close = self::normalizeTime($closingTime);
        if ($open === null || $close === null) {
            return self::normalize([], $weeklyOff);
        }

        $slots = [['open' => $open, 'close' => $close]];
        $timings = [];

        foreach (self::DAYS as $day) {
            $timings[$day] = in_array($day, $weeklyOff, true) ? [] : $slots;
        }

        return $timings;
    }

    /**
     * @param  list<string>  $weeklyOff
     * @return array<string, list<array{open: string, close: string}>>
     */
    public static function resolveSchedule(
        ?array $timings,
        array $weeklyOff = [],
        ?string $openingTime = null,
        ?string $closingTime = null,
    ): array {
        $schedule = self::normalize($timings, $weeklyOff);
        if (collect($schedule)->flatten(1)->isEmpty()) {
            $fallback = self::buildFromFlat($openingTime, $closingTime, $weeklyOff);
            if (collect($fallback)->flatten(1)->isNotEmpty()) {
                return $fallback;
            }
        }

        return $schedule;
    }

    /**
     * @param  list<string>  $weeklyOff
     * @param  array<string, string>  $closuresByDate  Map of Y-m-d => closure reason
     * @return array{
     *     state: string,
     *     is_open_now: bool,
     *     label: string,
     *     detail: string,
     *     closure_reason: string|null,
     *     today_slots: list<array{open: string, close: string}>,
     *     today_hours_label: string,
     *     closes_at: string|null,
     *     next_open_at: string|null,
     *     timezone: string
     * }
     */
    public static function statusNow(
        ?array $timings,
        array $weeklyOff = [],
        ?string $openingTime = null,
        ?string $closingTime = null,
        ?string $timezone = null,
        array $closuresByDate = [],
        ?Carbon $now = null,
        int $closingSoonMinutes = 45,
    ): array {
        $resolvedTimezone = $timezone ?: config('app.timezone');
        $current = ($now ? $now->copy() : Carbon::now($resolvedTimezone))->setTimezone($resolvedTimezone);
        $todayDate = $current->toDateString();
        $todayDay = strtolower($current->englishDayOfWeek);

        $normalizedOff = collect($weeklyOff)
            ->map(fn (mixed $day): string => strtolower(trim((string) $day)))
            ->filter(fn (string $day): bool => in_array($day, self::DAYS, true))
            ->values()
            ->all();

        $schedule = self::resolveSchedule($timings, $normalizedOff, $openingTime, $closingTime);
        $hasAnyConfiguredHours = collect($schedule)->flatten(1)->isNotEmpty();

        $todayClosureReason = $closuresByDate[$todayDate] ?? null;
        if ($todayClosureReason !== null) {
            $reason = trim($todayClosureReason) !== '' ? trim($todayClosureReason) : 'Holiday';
            $nextOpen = $hasAnyConfiguredHours
                ? self::findNextOpenFromTomorrow($current, $schedule, $resolvedTimezone, $closuresByDate)
                : null;

            return [
                'state' => 'holiday',
                'is_open_now' => false,
                'label' => 'Closed · Holiday',
                'detail' => $nextOpen !== null
                    ? $reason.' · '.self::formatNextOpenDetail($current, $nextOpen)
                    : $reason,
                'closure_reason' => $reason,
                'today_slots' => [],
                'today_hours_label' => 'Closed · '.$reason,
                'closes_at' => null,
                'next_open_at' => $nextOpen?->toIso8601String(),
                'timezone' => $resolvedTimezone,
            ];
        }

        if (! $hasAnyConfiguredHours) {
            return [
                'state' => 'unconfigured',
                'is_open_now' => false,
                'label' => 'Hours not set',
                'detail' => 'Contact gym for timings',
                'closure_reason' => null,
                'today_slots' => [],
                'today_hours_label' => 'Hours not set',
                'closes_at' => null,
                'next_open_at' => null,
                'timezone' => $resolvedTimezone,
            ];
        }

        $todaySlots = $schedule[$todayDay] ?? [];
        $todayHoursLabel = $todaySlots === []
            ? (in_array($todayDay, $normalizedOff, true) ? 'Weekly off' : 'Closed')
            : self::formatDaySlots12h($todaySlots);

        $previousDate = $current->copy()->subDay();
        $previousDay = strtolower($previousDate->englishDayOfWeek);
        $previousClosedByHoliday = isset($closuresByDate[$previousDate->toDateString()]);

        $activeClose = null;
        if (! $previousClosedByHoliday) {
            foreach ($schedule[$previousDay] ?? [] as $slot) {
                $open = Carbon::createFromFormat('Y-m-d H:i', $previousDate->toDateString().' '.$slot['open'], $resolvedTimezone);
                $close = Carbon::createFromFormat('Y-m-d H:i', $previousDate->toDateString().' '.$slot['close'], $resolvedTimezone);
                if ($close->lessThanOrEqualTo($open)) {
                    $close->addDay();
                    if ($current->betweenIncluded($open, $close)) {
                        $activeClose = $activeClose && $activeClose->greaterThan($close) ? $activeClose : $close;
                    }
                }
            }
        }

        $laterTodayOpen = null;
        $hadEarlierTodaySlot = false;
        foreach ($todaySlots as $slot) {
            $open = Carbon::createFromFormat('Y-m-d H:i', $todayDate.' '.$slot['open'], $resolvedTimezone);
            $close = Carbon::createFromFormat('Y-m-d H:i', $todayDate.' '.$slot['close'], $resolvedTimezone);
            if ($close->lessThanOrEqualTo($open)) {
                $close->addDay();
            }

            if ($current->betweenIncluded($open, $close)) {
                $activeClose = $activeClose && $activeClose->greaterThan($close) ? $activeClose : $close;
            } elseif ($open->greaterThan($current)) {
                if ($laterTodayOpen === null || $open->lessThan($laterTodayOpen)) {
                    $laterTodayOpen = $open;
                }
            } elseif ($close->lessThanOrEqualTo($current)) {
                $hadEarlierTodaySlot = true;
            }
        }

        if ($activeClose !== null) {
            $minutesRemaining = $current->diffInMinutes($activeClose, false);
            $closingSoon = $minutesRemaining >= 0 && $minutesRemaining <= $closingSoonMinutes;

            return [
                'state' => $closingSoon ? 'closing_soon' : 'open',
                'is_open_now' => true,
                'label' => $closingSoon ? 'Closing soon' : 'Open now',
                'detail' => 'Closes at '.self::formatCarbonClock($activeClose),
                'closure_reason' => null,
                'today_slots' => $todaySlots,
                'today_hours_label' => $todayHoursLabel,
                'closes_at' => $activeClose->toIso8601String(),
                'next_open_at' => null,
                'timezone' => $resolvedTimezone,
            ];
        }

        if ($laterTodayOpen !== null) {
            $onBreak = $hadEarlierTodaySlot;

            return [
                'state' => $onBreak ? 'break' : 'closed',
                'is_open_now' => false,
                'label' => $onBreak ? 'On break' : 'Closed',
                'detail' => ($onBreak ? 'Reopens at ' : 'Opens at ').self::formatCarbonClock($laterTodayOpen),
                'closure_reason' => null,
                'today_slots' => $todaySlots,
                'today_hours_label' => $todayHoursLabel,
                'closes_at' => null,
                'next_open_at' => $laterTodayOpen->toIso8601String(),
                'timezone' => $resolvedTimezone,
            ];
        }

        $nextOpen = self::findNextOpenFromTomorrow($current, $schedule, $resolvedTimezone, $closuresByDate);
        $isWeeklyOff = $todaySlots === [] || in_array($todayDay, $normalizedOff, true);

        return [
            'state' => $isWeeklyOff ? 'weekly_off' : 'closed',
            'is_open_now' => false,
            'label' => $isWeeklyOff ? 'Weekly off' : 'Closed',
            'detail' => $nextOpen !== null ? self::formatNextOpenDetail($current, $nextOpen) : 'Closed today',
            'closure_reason' => null,
            'today_slots' => $todaySlots,
            'today_hours_label' => $todayHoursLabel,
            'closes_at' => null,
            'next_open_at' => $nextOpen?->toIso8601String(),
            'timezone' => $resolvedTimezone,
        ];
    }

    /**
     * @param  array<string, list<array{open: string, close: string}>>  $schedule
     * @param  list<string>  $weeklyOff
     * @return list<array{
     *     day: string,
     *     label: string,
     *     slots: list<array{open: string, close: string}>,
     *     formatted: string,
     *     is_weekly_off: bool,
     *     is_today: bool
     * }>
     */
    public static function weeklySchedule(
        array $schedule,
        array $weeklyOff,
        string $timezone,
        ?Carbon $now = null,
    ): array {
        $current = ($now ? $now->copy() : Carbon::now($timezone))->setTimezone($timezone);
        $todayDay = strtolower($current->englishDayOfWeek);
        $normalizedOff = collect($weeklyOff)
            ->map(fn (mixed $day): string => strtolower(trim((string) $day)))
            ->all();

        $rows = [];
        foreach (self::DAYS as $day) {
            $slots = $schedule[$day] ?? [];
            $isOff = $slots === [] || in_array($day, $normalizedOff, true);
            $rows[] = [
                'day' => $day,
                'label' => self::dayLabel($day),
                'slots' => $isOff ? [] : $slots,
                'formatted' => $isOff ? 'Weekly off' : self::formatDaySlots12h($slots),
                'is_weekly_off' => $isOff,
                'is_today' => $day === $todayDay,
            ];
        }

        return $rows;
    }

    /**
     * @param  list<array{open: string, close: string}>  $slots
     */
    public static function formatDaySlots12h(array $slots): string
    {
        if ($slots === []) {
            return 'Closed';
        }

        return collect($slots)
            ->map(fn (array $slot): string => self::formatClock12h($slot['open']).' – '.self::formatClock12h($slot['close']))
            ->implode(' • ');
    }

    private static function formatClock12h(string $clock): string
    {
        $normalized = self::normalizeTime($clock);
        if ($normalized === null) {
            return $clock;
        }
        $parsed = Carbon::createFromFormat('H:i', $normalized);

        return $parsed ? $parsed->format('g:i A') : $normalized;
    }

    private static function formatCarbonClock(Carbon $time): string
    {
        return $time->format('g:i A');
    }

    /**
     * @param  array<string, list<array{open: string, close: string}>>  $schedule
     * @param  array<string, string>  $closuresByDate
     */
    private static function findNextOpenFromTomorrow(
        Carbon $current,
        array $schedule,
        string $timezone,
        array $closuresByDate,
    ): ?Carbon {
        for ($offset = 1; $offset <= 14; $offset++) {
            $candidateDate = $current->copy()->addDays($offset)->startOfDay();
            $candidateDateStr = $candidateDate->toDateString();
            if (isset($closuresByDate[$candidateDateStr])) {
                continue;
            }
            $candidateDay = strtolower($candidateDate->englishDayOfWeek);
            $slots = $schedule[$candidateDay] ?? [];
            if ($slots === []) {
                continue;
            }

            return Carbon::createFromFormat('Y-m-d H:i', $candidateDateStr.' '.$slots[0]['open'], $timezone);
        }

        return null;
    }

    private static function formatNextOpenDetail(Carbon $current, Carbon $nextOpen): string
    {
        $tomorrow = $current->copy()->addDay()->toDateString();
        $clock = self::formatCarbonClock($nextOpen);

        if ($nextOpen->toDateString() === $current->toDateString()) {
            return 'Opens at '.$clock;
        }

        if ($nextOpen->toDateString() === $tomorrow) {
            return 'Opens tomorrow at '.$clock;
        }

        return 'Opens '.$nextOpen->format('D').' at '.$clock;
    }

    public static function isOpenNow(?array $timings, ?string $timezone): bool
    {
        if (! is_array($timings) || $timings === []) {
            return false;
        }

        $schedule = self::normalize($timings);
        $resolvedTimezone = $timezone ?: config('app.timezone');
        $now = Carbon::now($resolvedTimezone);
        $dayName = strtolower($now->englishDayOfWeek);

        if (self::isWithinSlots($now, $schedule[$dayName] ?? [], $resolvedTimezone)) {
            return true;
        }

        $previousDay = strtolower($now->copy()->subDay()->englishDayOfWeek);

        return self::isWithinSlots(
            $now,
            $schedule[$previousDay] ?? [],
            $resolvedTimezone,
            startsOnPreviousDay: true,
        );
    }

    /**
     * @param  list<array{open: string, close: string}>  $slots
     */
    private static function isWithinSlots(
        Carbon $now,
        array $slots,
        string $timezone,
        bool $startsOnPreviousDay = false,
    ): bool {
        foreach ($slots as $slot) {
            $open = Carbon::createFromFormat('Y-m-d H:i', sprintf(
                '%s %s',
                $startsOnPreviousDay
                    ? $now->copy()->subDay()->toDateString()
                    : $now->toDateString(),
                $slot['open'],
            ), $timezone);
            $close = Carbon::createFromFormat('Y-m-d H:i', sprintf(
                '%s %s',
                $open->toDateString(),
                $slot['close'],
            ), $timezone);
            $overnight = $close->lessThanOrEqualTo($open);

            if ($overnight) {
                $close->addDay();
            } elseif ($startsOnPreviousDay) {
                continue;
            }

            if ($now->betweenIncluded($open, $close)) {
                return true;
            }
        }

        return false;
    }

    public static function dayLabel(string $day): string
    {
        return str($day)->headline()->toString();
    }

    /**
     * @return list<string>
     */
    public static function validationErrors(mixed $timings): array
    {
        if ($timings === null || $timings === []) {
            return [];
        }

        if (! is_array($timings)) {
            return ['Schedule payload must be an array keyed by weekday.'];
        }

        $errors = [];

        foreach ($timings as $day => $slots) {
            if (! in_array((string) $day, self::DAYS, true)) {
                $errors[] = 'Unsupported day key: '.(string) $day.'.';

                continue;
            }

            if (! is_array($slots)) {
                $errors[] = self::dayLabel((string) $day).' schedule must be a list of time windows.';

                continue;
            }

            $candidateSlots = array_key_exists('open', $slots) || array_key_exists('close', $slots)
                ? [$slots]
                : $slots;

            foreach ($candidateSlots as $index => $slot) {
                if (! is_array($slot)) {
                    $errors[] = self::dayLabel((string) $day).' slot '.((int) $index + 1).' must be an object.';

                    continue;
                }

                $open = $slot['open'] ?? null;
                $close = $slot['close'] ?? null;

                if (! self::isValidTime(is_string($open) ? $open : null)) {
                    $errors[] = self::dayLabel((string) $day).' slot '.((int) $index + 1).' has an invalid opening time.';
                }

                if (! self::isValidTime(is_string($close) ? $close : null)) {
                    $errors[] = self::dayLabel((string) $day).' slot '.((int) $index + 1).' has an invalid closing time.';
                }

                if (self::isValidTime(is_string($open) ? $open : null) && self::isValidTime(is_string($close) ? $close : null) && $open === $close) {
                    $errors[] = self::dayLabel((string) $day).' slot '.((int) $index + 1).' cannot open and close at the same time.';
                }
            }
        }

        return $errors;
    }

    /**
     * @param  list<array{open: string, close: string}>  $slots
     */
    public static function formatDaySlots(array $slots): string
    {
        if ($slots === []) {
            return 'Closed';
        }

        return collect($slots)
            ->map(fn (array $slot): string => $slot['open'].' - '.$slot['close'])
            ->implode(' • ');
    }

    /**
     * @return list<array{open: string, close: string}>
     */
    private static function normalizeDaySlots(mixed $slots): array
    {
        if (! is_array($slots) || $slots === []) {
            return [];
        }

        if (array_key_exists('open', $slots) || array_key_exists('close', $slots)) {
            $slots = [$slots];
        }

        return collect($slots)
            ->map(function (mixed $slot): ?array {
                if (! is_array($slot)) {
                    return null;
                }

                $open = self::normalizeTime($slot['open'] ?? null);
                $close = self::normalizeTime($slot['close'] ?? null);

                if (! self::isValidTime($open) || ! self::isValidTime($close) || $open === $close) {
                    return null;
                }

                return [
                    'open' => $open,
                    'close' => $close,
                ];
            })
            ->filter()
            ->sortBy('open')
            ->values()
            ->all();
    }

    private static function isValidTime(?string $value): bool
    {
        return self::normalizeTime($value) !== null;
    }

    private static function normalizeTime(mixed $value): ?string
    {
        if (! is_string($value)) {
            return null;
        }

        $value = trim($value);
        if (preg_match('/^(?<hour>[01]\d|2[0-3]):(?<minute>[0-5]\d)(?::[0-5]\d)?$/', $value, $matches) !== 1) {
            return null;
        }

        return $matches['hour'].':'.$matches['minute'];
    }
}
