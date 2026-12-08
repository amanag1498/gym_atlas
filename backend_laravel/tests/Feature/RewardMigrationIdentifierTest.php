<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class RewardMigrationIdentifierTest extends TestCase
{
    use RefreshDatabase;

    public function test_all_reward_indexes_fit_mysql_identifier_limit(): void
    {
        $tables = [
            'gym_closures',
            'branch_reward_schedules',
            'member_reward_events',
            'member_reward_profiles',
            'member_reward_pauses',
            'member_reward_exits',
            'member_referral_codes',
            'member_referral_uses',
            'member_gym_referral_conversions',
            'gym_reward_perks',
            'member_reward_perk_claims',
            'reward_goals',
        ];

        foreach ($tables as $table) {
            $this->assertTrue(Schema::hasTable($table), "Missing {$table} table");
            foreach (Schema::getIndexes($table) as $index) {
                $this->assertLessThanOrEqual(64, strlen($index['name']), "{$table} index {$index['name']} exceeds MySQL's identifier limit");
            }
        }
    }
}
