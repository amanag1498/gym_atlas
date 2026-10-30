<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class MemberRewardProfile extends Model
{
    protected $primaryKey = 'member_id';

    public $incrementing = false;

    protected $fillable = ['member_id', 'leaderboard_visible', 'display_name'];

    protected function casts(): array
    {
        return ['leaderboard_visible' => 'boolean'];
    }
}
