<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class GymClosure extends Model
{
    protected $fillable = ['gym_id', 'branch_id', 'closed_on', 'reason', 'created_by_user_id'];

    protected function casts(): array
    {
        return ['closed_on' => 'date'];
    }
}
