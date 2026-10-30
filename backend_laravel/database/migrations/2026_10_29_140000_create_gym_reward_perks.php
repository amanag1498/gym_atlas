<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('gym_reward_perks', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('gym_id')->constrained('gyms')->cascadeOnDelete();
            $table->foreignId('created_by_user_id')->constrained('users');
            $table->string('title', 80);
            $table->string('description', 300);
            $table->unsignedInteger('required_points');
            $table->unsignedInteger('claim_limit')->nullable();
            $table->boolean('is_active')->default(true);
            $table->timestamps();
        });
        Schema::create('member_reward_perk_claims', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('perk_id')->constrained('gym_reward_perks')->cascadeOnDelete();
            $table->foreignId('member_id')->constrained('users')->cascadeOnDelete();
            $table->string('status', 20)->default('pending');
            $table->foreignId('fulfilled_by_user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('fulfilled_at')->nullable();
            $table->timestamps();
            $table->unique(['perk_id', 'member_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('member_reward_perk_claims');
        Schema::dropIfExists('gym_reward_perks');
    }
};
