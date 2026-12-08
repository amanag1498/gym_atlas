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
     *     next_change_at: string|null,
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
        $tomorrow = $current->copy()->addDay()->startOfDay();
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
                'next_change_at' => $tomorrow->toIso8601String(),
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
                'next_change_at' => null,
                'timezone' => $resolvedTimezone,
            ];
        }

        $todaySlots = $schedule[$todayDay] ?? [];
        $todayHoursLabel = $todaySlots === []
            ? (in_array($todayDay, $normalizedOff, true) ? 'Weekly off' : 'Closed')
            : self::formatDaySlots12h($todaySlots);

        $activeClose = null;
        $laterTodayOpen = null;
        $hadEarlierTodaySlot = false;
        $todayStart = $current->copy()->startOfDay();
        $windows = self::continuousWindows($todayStart, $schedule, $closuresByDate);
        foreach ($windows as [$open, $close]) {
            if ($open->lessThanOrEqualTo($current) && $current->lessThan($close)) {
                $activeClose = $close;
                break;
            }

            if ($open->greaterThan($current)) {
                $laterTodayOpen = $open->lessThan($tomorrow) ? $open : null;
                break;
            }

            $hadEarlierTodaySlot = $hadEarlierTodaySlot || $close->greaterThan($todayStart);
        }

        if ($activeClose !== null) {
            $closingSoonAt = $activeClose->copy()->subMinutes($closingSoonMinutes);
            $closingSoon = $current->greaterThanOrEqualTo($closingSoonAt);
            $nextChange = $closingSoon ? $activeClose : $closingSoonAt;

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
                'next_change_at' => $nextChange->min($tomorrow)->toIso8601String(),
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
                'next_change_at' => $laterTodayOpen->toIso8601String(),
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
            'next_change_at' => $tomorrow->toIso8601String(),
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

            return Carbon::createFromFormat('!Y-m-d H:i', $candidateDateStr.' '.$slots[0]['open'], $timezone);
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
        return self::statusNow($timings, timezone: $timezone)['is_open_now'];
    }

    /**
     * @param  array<string, list<array{open: string, close: string}>>  $schedule
     * @param  array<string, string>  $closuresByDate
     * @return list<array{Carbon, Carbon}>
     */
    private static function continuousWindows(Carbon $today, array $schedule, array $closuresByDate): array
    {
        $windows = [];
        for ($offset = -1; $offset <= 1; $offset++) {
            $date = $today->copy()->addDays($offset);
            if (isset($closuresByDate[$date->toDateString()])) {
                continue;
            }

            $day = strtolower($date->englishDayOfWeek);
            foreach ($schedule[$day] ?? [] as $slot) {
                $open = Carbon::createFromFormat('!Y-m-d H:i', $date->toDateString().' '.$slot['open'], $date->timezone);
                $close = Carbon::createFromFormat('!Y-m-d H:i', $date->toDateString().' '.$slot['close'], $date->timezone);
                if ($close->lessThan($open)) {
                    $nextDay = $date->copy()->addDay();
                    $close = isset($closuresByDate[$nextDay->toDateString()]) ? $nextDay : $close->addDay();
                }

                if ($close->lessThanOrEqualTo($today)) {
                    continue;
                }

                $last = array_key_last($windows);
                if ($last !== null && $open->lessThanOrEqualTo($windows[$last][1])) {
                    $windows[$last][1] = $close->max($windows[$last][1]);
                } else {
                    $windows[] = [$open, $close];
                }
            }
        }

        return $windows;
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
