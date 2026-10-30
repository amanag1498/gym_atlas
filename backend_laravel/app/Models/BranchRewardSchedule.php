<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class BranchRewardSchedule extends Model
{
    protected $fillable = ['branch_id', 'effective_on', 'weekly_off', 'timings'];

    protected function casts(): array
    {
        return ['effective_on' => 'date', 'weekly_off' => 'array', 'timings' => 'array'];
    }
}
