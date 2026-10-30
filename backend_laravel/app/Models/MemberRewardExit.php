<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class MemberRewardExit extends Model
{
    protected $primaryKey = 'member_membership_id';

    public $incrementing = false;

    protected $fillable = ['member_membership_id', 'ended_on'];

    protected function casts(): array
    {
        return ['ended_on' => 'date'];
    }
}
