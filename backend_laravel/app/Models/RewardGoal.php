<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class RewardGoal extends Model
{
    public const SCOPE_GLOBAL = 'global';
    public const SCOPE_GYM = 'gym';

    /**
     * @var list<string>
     */
    public const METRICS = [
        'gym_visits',
        'in_gym_workouts',
        'daily_steps',
        'total_steps',
    ];

    /**
     * @var list<string>
     */
    public const CADENCES = [
        'daily',
        'weekly',
        'monthly',
        'date_range',
    ];

    protected $fillable = [
        'scope',
        'gym_id',
        'created_by_user_id',
        'title',
        'description',
        'metric_type',
        'cadence',
        'target_value',
        'global_points',
        'gym_points',
        'starts_on',
        'ends_on',
        'is_active',
        'sort_order',
    ];

    protected function casts(): array
    {
        return [
            'gym_id' => 'integer',
            'created_by_user_id' => 'integer',
            'target_value' => 'integer',
            'global_points' => 'integer',
            'gym_points' => 'integer',
            'starts_on' => 'date',
            'ends_on' => 'date',
            'is_active' => 'boolean',
            'sort_order' => 'integer',
        ];
    }

    public function gym(): BelongsTo
    {
        return $this->belongsTo(Gym::class);
    }

    public function creator(): BelongsTo
    {
        return $this->belongsTo(User::class, 'created_by_user_id');
    }

    public function scopeGlobal(Builder $query): Builder
    {
        return $query->where('scope', self::SCOPE_GLOBAL)->whereNull('gym_id');
    }

    public function scopeForGym(Builder $query, int $gymId): Builder
    {
        return $query->where('scope', self::SCOPE_GYM)->where('gym_id', $gymId);
    }

    public function scopeActive(Builder $query): Builder
    {
        return $query->where('is_active', true);
    }
}
