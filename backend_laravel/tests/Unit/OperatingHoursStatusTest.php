<?php

namespace Tests\Unit;

use App\Support\Scheduling\OperatingHours;
use Illuminate\Support\Carbon;
use Tests\TestCase;

class OperatingHoursStatusTest extends TestCase
{
    public function test_exact_boundaries_merge_touching_slots_and_holidays_stop_overnight_hours(): void
    {
        $timings = [
            'monday' => [
                ['open' => '06:00', 'close' => '10:00'],
                ['open' => '10:00', 'close' => '11:00'],
                ['open' => '18:00', 'close' => '03:00'],
            ],
        ];
        $statusAt = fn (string $time, array $closures = []) => OperatingHours::statusNow(
            timings: $timings,
            timezone: 'Asia/Kolkata',
            closuresByDate: $closures,
            now: Carbon::parse($time, 'Asia/Kolkata'),
        );

        $this->assertSame('2026-12-07T11:00:00+05:30', $statusAt('2026-12-07 09:55:42')['closes_at']);
        $this->assertSame('break', $statusAt('2026-12-07 11:00:00')['state']);
        $this->assertSame('2026-12-07T18:00:00+05:30', $statusAt('2026-12-07 11:00:00')['next_change_at']);
        $this->assertSame('open', $statusAt('2026-12-07 18:00:00')['state']);
        $this->assertSame(
            '2026-12-08T00:00:00+05:30',
            $statusAt('2026-12-07 23:40', ['2026-12-08' => 'Holiday'])['closes_at'],
        );
        $this->assertFalse($statusAt('2026-12-08 01:00', ['2026-12-07' => 'Holiday'])['is_open_now']);
    }

    public function test_open_and_closing_soon_states(): void
    {
        $timings = [
            'monday' => [
                ['open' => '06:00', 'close' => '11:00'],
                ['open' => '16:00', 'close' => '22:00'],
            ],
        ];

        $openNow = OperatingHours::statusNow(
            timings: $timings,
            timezone: 'Asia/Kolkata',
            now: Carbon::create(2026, 12, 7, 9, 0, 0, 'Asia/Kolkata'),
        );
        $this->assertSame('open', $openNow['state']);
        $this->assertTrue($openNow['is_open_now']);
        $this->assertSame('Open now', $openNow['label']);
        $this->assertSame('Closes at 11:00 AM', $openNow['detail']);

        $closingSoon = OperatingHours::statusNow(
            timings: $timings,
            timezone: 'Asia/Kolkata',
            now: Carbon::create(2026, 12, 7, 21, 30, 0, 'Asia/Kolkata'),
        );
        $this->assertSame('closing_soon', $closingSoon['state']);
        $this->assertTrue($closingSoon['is_open_now']);
        $this->assertSame('Closing soon', $closingSoon['label']);
        $this->assertSame('Closes at 10:00 PM', $closingSoon['detail']);
    }

    public function test_split_shift_break_and_overnight_windows(): void
    {
        $timings = [
            'monday' => [
                ['open' => '06:00', 'close' => '11:00'],
                ['open' => '16:00', 'close' => '22:00'],
            ],
            'tuesday' => [
                ['open' => '22:00', 'close' => '04:00'],
            ],
        ];

        $onBreak = OperatingHours::statusNow(
            timings: $timings,
            timezone: 'Asia/Kolkata',
            now: Carbon::create(2026, 12, 7, 13, 15, 0, 'Asia/Kolkata'),
        );
        $this->assertSame('break', $onBreak['state']);
        $this->assertFalse($onBreak['is_open_now']);
        $this->assertSame('On break', $onBreak['label']);
        $this->assertSame('Reopens at 4:00 PM', $onBreak['detail']);

        $overnight = OperatingHours::statusNow(
            timings: $timings,
            timezone: 'Asia/Kolkata',
            now: Carbon::create(2026, 12, 9, 1, 30, 0, 'Asia/Kolkata'),
        );
        $this->assertSame('open', $overnight['state']);
        $this->assertTrue($overnight['is_open_now']);
        $this->assertSame('Closes at 4:00 AM', $overnight['detail']);
    }

    public function test_weekly_off_holiday_override_and_unconfigured_hours(): void
    {
        $timings = [
            'monday' => [['open' => '06:00', 'close' => '22:00']],
            'tuesday' => [['open' => '06:00', 'close' => '22:00']],
            'wednesday' => [['open' => '06:00', 'close' => '22:00']],
            'thursday' => [['open' => '06:00', 'close' => '22:00']],
            'friday' => [['open' => '06:00', 'close' => '22:00']],
            'saturday' => [['open' => '06:00', 'close' => '22:00']],
            'sunday' => [],
        ];

        $weeklyOff = OperatingHours::statusNow(
            timings: $timings,
            weeklyOff: ['sunday'],
            timezone: 'Asia/Kolkata',
            now: Carbon::create(2026, 12, 6, 10, 0, 0, 'Asia/Kolkata'),
        );
        $this->assertSame('weekly_off', $weeklyOff['state']);
        $this->assertFalse($weeklyOff['is_open_now']);
        $this->assertSame('Weekly off', $weeklyOff['label']);
        $this->assertSame('Opens tomorrow at 6:00 AM', $weeklyOff['detail']);

        // Consecutive holiday skips closed Monday and reports Tuesday opening.
        $holiday = OperatingHours::statusNow(
            timings: $timings,
            weeklyOff: ['sunday'],
            timezone: 'Asia/Kolkata',
            closuresByDate: [
                '2026-12-07' => 'Annual Maintenance',
                '2026-12-08' => 'Staff Retreat',
            ],
            now: Carbon::create(2026, 12, 7, 10, 0, 0, 'Asia/Kolkata'),
        );
        $this->assertSame('holiday', $holiday['state']);
        $this->assertFalse($holiday['is_open_now']);
        $this->assertSame('Closed · Holiday', $holiday['label']);
        $this->assertSame('Annual Maintenance', $holiday['closure_reason']);
        $this->assertSame('Annual Maintenance · Opens Wed at 6:00 AM', $holiday['detail']);

        $unconfigured = OperatingHours::statusNow(
            timings: null,
            timezone: 'Asia/Kolkata',
            now: Carbon::create(2026, 12, 7, 10, 0, 0, 'Asia/Kolkata'),
        );
        $this->assertSame('unconfigured', $unconfigured['state']);
        $this->assertFalse($unconfigured['is_open_now']);
        $this->assertSame('Hours not set', $unconfigured['label']);
    }
}
