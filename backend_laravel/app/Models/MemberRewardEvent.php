<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class MemberRewardEvent extends Model
{
    protected $fillable = [
        'event_key', 'member_id', 'gym_id', 'branch_id', 'member_membership_id',
        'actor_user_id', 'type', 'rule_version', 'source_type', 'source_id',
        'reversal_of_event_id', 'global_points',
        'gym_points', 'local_date', 'earned_at', 'description', 'metadata',
    ];

    protected function casts(): array
    {
        return [
            'local_date' => 'date',
            'earned_at' => 'datetime',
            'global_points' => 'integer',
            'gym_points' => 'integer',
            'rule_version' => 'integer',
            'metadata' => 'array',
        ];
    }
}
