<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('gym_closures', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('gym_id')->constrained()->cascadeOnDelete();
            $table->foreignId('branch_id')->nullable()->constrained()->cascadeOnDelete();
            $table->date('closed_on');
            $table->string('reason', 200);
            $table->foreignId('created_by_user_id')->constrained('users')->cascadeOnDelete();
            $table->timestamps();
            $table->unique(['branch_id', 'closed_on']);
        });

        Schema::create('branch_reward_schedules', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('branch_id')->constrained()->cascadeOnDelete();
            $table->date('effective_on');
            $table->json('weekly_off');
            $table->json('timings')->nullable();
            $table->timestamps();
            $table->unique(['branch_id', 'effective_on']);
        });

        Schema::create('member_reward_events', function (Blueprint $table): void {
            $table->id();
            $table->string('event_key', 190)->unique();
            $table->foreignId('member_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('gym_id')->nullable()->constrained()->nullOnDelete();
            $table->foreignId('branch_id')->nullable()->constrained()->nullOnDelete();
            $table->foreignId('member_membership_id')->nullable()->constrained('member_memberships')->nullOnDelete();
            $table->foreignId('actor_user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->string('type', 40);
            $table->unsignedSmallInteger('rule_version')->default(1);
            $table->string('source_type', 50);
            $table->unsignedBigInteger('source_id')->nullable();
            $table->foreignId('reversal_of_event_id')->nullable()->unique()
                ->constrained('member_reward_events')->nullOnDelete();
            $table->integer('global_points')->default(0);
            $table->integer('gym_points')->default(0);
            $table->date('local_date');
            $table->timestamp('earned_at');
            $table->string('description', 200);
            $table->json('metadata')->nullable();
            $table->timestamps();
            $table->index(['member_id', 'local_date']);
            $table->index(['gym_id', 'member_membership_id', 'local_date'], 'reward_events_gym_membership_date_idx');
            $table->index(['type', 'source_type', 'source_id']);
        });

        Schema::create('member_reward_profiles', function (Blueprint $table): void {
            $table->foreignId('member_id')->primary()->constrained('users')->cascadeOnDelete();
            $table->boolean('leaderboard_visible')->default(false);
            $table->string('display_name', 50)->nullable();
            $table->timestamps();
        });

        Schema::create('member_reward_pauses', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('member_membership_id')->constrained('member_memberships')->cascadeOnDelete();
            $table->date('started_on');
            $table->date('ended_on')->nullable();
            $table->timestamps();
            $table->index(['member_membership_id', 'started_on', 'ended_on'], 'reward_pauses_membership_dates_idx');
        });

        Schema::create('member_reward_exits', function (Blueprint $table): void {
            $table->foreignId('member_membership_id')->primary()
                ->constrained('member_memberships')->cascadeOnDelete();
            $table->date('ended_on');
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('member_reward_exits');
        Schema::dropIfExists('member_reward_pauses');
        Schema::dropIfExists('member_reward_profiles');
        Schema::dropIfExists('member_reward_events');
        Schema::dropIfExists('gym_closures');
        Schema::dropIfExists('branch_reward_schedules');
    }
};
