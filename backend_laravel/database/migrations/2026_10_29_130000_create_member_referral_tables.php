<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('member_referral_codes', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('member_id')->unique()->constrained('users')->cascadeOnDelete();
            $table->string('code', 12)->unique();
            $table->timestamps();
        });

        Schema::create('member_referral_uses', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('referrer_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('referee_id')->unique()->constrained('users')->cascadeOnDelete();
            $table->boolean('app_eligible')->default(false);
            $table->timestamp('app_referral_awarded_at')->nullable();
            $table->timestamps();
        });

        Schema::create('member_gym_referral_conversions', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('referral_use_id')->constrained('member_referral_uses')->cascadeOnDelete();
            $table->foreignId('gym_id')->constrained('gyms')->cascadeOnDelete();
            $table->foreignId('attendance_id')->nullable()->constrained('attendance_logs')->nullOnDelete();
            $table->timestamp('awarded_at');
            $table->timestamps();
            $table->unique(['referral_use_id', 'gym_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('member_gym_referral_conversions');
        Schema::dropIfExists('member_referral_uses');
        Schema::dropIfExists('member_referral_codes');
    }
};
