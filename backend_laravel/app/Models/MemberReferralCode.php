<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class MemberReferralCode extends Model
{
    protected $fillable = ['member_id', 'code'];
}
