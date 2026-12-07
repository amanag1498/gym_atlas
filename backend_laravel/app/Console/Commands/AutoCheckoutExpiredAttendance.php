<?php

namespace App\Console\Commands;

use App\Services\Attendance\AttendanceService;
use Illuminate\Console\Command;

class AutoCheckoutExpiredAttendance extends Command
{
    protected $signature = 'attendance:auto-checkout';

    protected $description = 'Automatically check out open attendance visits after the 2-hour max limit';

    public function handle(AttendanceService $attendance): int
    {
        $count = $attendance->autoCheckoutExpiredVisits();
        $this->info("Auto-checked out {$count} expired attendance visit(s).");

        return self::SUCCESS;
    }
}
