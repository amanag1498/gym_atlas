<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('member_memberships', function (Blueprint $table): void {
            $table->foreignId('renewed_by_membership_id')
                ->nullable()
                ->after('status')
                ->constrained('member_memberships')
                ->nullOnDelete();
            $table->index('renewed_by_membership_id');
        });

        $today = now()->toDateString();

        DB::table('member_memberships')
            ->where(function ($query) use ($today): void {
                $query->where('status', 'expired')
                    ->orWhere(function ($nested) use ($today): void {
                        $nested->where('status', 'active')
                            ->whereDate('expiry_date', '<', $today);
                    });
            })
            ->whereNull('renewed_by_membership_id')
            ->orderBy('id')
            ->chunkById(100, function ($rows): void {
                foreach ($rows as $row) {
                    $nextId = DB::table('member_memberships')
                        ->where('gym_id', $row->gym_id)
                        ->where('member_id', $row->member_id)
                        ->where('id', '>', $row->id)
                        ->where('status', '!=', 'cancelled')
                        ->orderBy('id')
                        ->value('id');

                    if ($nextId !== null) {
                        DB::table('member_memberships')
                            ->where('id', $row->id)
                            ->update(['renewed_by_membership_id' => $nextId]);
                    }
                }
            });
    }

    public function down(): void
    {
        Schema::table('member_memberships', function (Blueprint $table): void {
            $table->dropForeign(['renewed_by_membership_id']);
            $table->dropIndex(['renewed_by_membership_id']);
            $table->dropColumn('renewed_by_membership_id');
        });
    }
};
