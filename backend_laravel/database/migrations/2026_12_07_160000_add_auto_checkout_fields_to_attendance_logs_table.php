<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('attendance_logs', function (Blueprint $table): void {
            $table->string('checkout_source', 32)->nullable()->after('checked_out_at');
            $table->foreignId('checked_out_by')
                ->nullable()
                ->after('checkout_source')
                ->constrained('users')
                ->nullOnDelete();
            $table->index(['checked_out_at', 'attendance_window_ends_at'], 'attendance_auto_checkout_idx');
        });

        $now = now();

        DB::table('attendance_logs')
            ->where(function ($query): void {
                $query->whereNull('attendance_window_ends_at')
                    ->orWhereNull('checked_out_at');
            })
            ->orderBy('id')
            ->chunkById(200, function ($logs) use ($now): void {
                foreach ($logs as $log) {
                    if ($log->checked_in_at === null) {
                        continue;
                    }

                    $checkedInAt = Carbon::parse($log->checked_in_at);
                    $maxWindowEnd = $checkedInAt->copy()->addHours(2);
                    $existingWindowEnd = $log->attendance_window_ends_at !== null
                        ? Carbon::parse($log->attendance_window_ends_at)
                        : null;

                    $updates = [];
                    $resolvedWindowEnd = $existingWindowEnd;

                    if ($existingWindowEnd === null || ($log->checked_out_at === null && $existingWindowEnd->gt($maxWindowEnd))) {
                        $updates['attendance_window_ends_at'] = $maxWindowEnd;
                        $resolvedWindowEnd = $maxWindowEnd;
                    }

                    if ($log->checked_out_at === null && $resolvedWindowEnd !== null && $resolvedWindowEnd->lte($now)) {
                        $updates['checked_out_at'] = $resolvedWindowEnd;
                        $updates['checkout_source'] = 'system_auto';
                    }

                    if ($updates !== []) {
                        DB::table('attendance_logs')
                            ->where('id', $log->id)
                            ->update($updates);
                    }
                }
            });
    }

    public function down(): void
    {
        Schema::table('attendance_logs', function (Blueprint $table): void {
            $table->dropIndex('attendance_auto_checkout_idx');
            $table->dropConstrainedForeignId('checked_out_by');
            $table->dropColumn('checkout_source');
        });
    }
};
