<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class MemberRewardPause extends Model
{
    protected $fillable = ['member_membership_id', 'started_on', 'ended_on'];

    protected function casts(): array
    {
        return ['started_on' => 'date', 'ended_on' => 'date'];
    }
}
