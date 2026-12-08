<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('reward_goals', function (Blueprint $table): void {
            $table->id();
            $table->string('scope', 16); // 'global' | 'gym'
            $table->foreignId('gym_id')->nullable()->constrained('gyms')->cascadeOnDelete();
            $table->foreignId('created_by_user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->string('title', 100);
            $table->string('description', 255)->nullable();
            $table->string('metric_type', 32); // gym_visits | in_gym_workouts | daily_steps | total_steps
            $table->string('cadence', 24); // daily | weekly | monthly | date_range
            $table->unsignedInteger('target_value');
            $table->unsignedInteger('global_points')->default(0);
            $table->unsignedInteger('gym_points')->default(0);
            $table->date('starts_on')->nullable();
            $table->date('ends_on')->nullable();
            $table->boolean('is_active')->default(true);
            $table->unsignedSmallInteger('sort_order')->default(0);
            $table->timestamps();

            $table->index(['scope', 'gym_id', 'is_active'], 'reward_goals_scope_gym_active_idx');
            $table->index(['metric_type', 'cadence'], 'reward_goals_metric_cadence_idx');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('reward_goals');
    }
};
