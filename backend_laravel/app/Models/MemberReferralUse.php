<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class MemberReferralUse extends Model
{
    protected $fillable = [
        'referrer_id', 'referee_id', 'app_eligible',
        'app_referral_awarded_at',
    ];

    protected function casts(): array
    {
        return [
            'app_referral_awarded_at' => 'datetime',
            'app_eligible' => 'boolean',
        ];
    }
}
