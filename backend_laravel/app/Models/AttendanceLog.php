<?php

namespace App\Models;

use App\Services\Attendance\AttendanceService;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Support\Carbon;

class AttendanceLog extends Model
{
    use HasFactory;

    protected $fillable = [
        'gym_id',
        'branch_id',
        'member_id',
        'checked_in_by',
        'check_in_method',
        'checked_in_at',
        'last_presence_at',
        'checked_out_at',
        'checkout_source',
        'checked_out_by',
        'attendance_window_ends_at',
        'notes',
        'source_device',
        'scan_reference_hash',
        'biometric_device_id',
        'biometric_device_event_id',
        'smart_attendance_hub_id',
        'smart_attendance_detection',
        'smart_attendance_exit_managed',
        'occurred_at_device',
        'received_at',
    ];

    protected function casts(): array
    {
        return [
            'checked_in_at' => 'datetime',
            'last_presence_at' => 'datetime',
            'checked_out_at' => 'datetime',
            'attendance_window_ends_at' => 'datetime',
            'occurred_at_device' => 'datetime',
            'received_at' => 'datetime',
            'smart_attendance_detection' => 'array',
            'smart_attendance_exit_managed' => 'boolean',
        ];
    }

    public function biometricDevice(): BelongsTo
    {
        return $this->belongsTo(BiometricDevice::class);
    }

    public function biometricDeviceEvent(): BelongsTo
    {
        return $this->belongsTo(BiometricDeviceEvent::class);
    }

    public function smartAttendanceHub(): BelongsTo
    {
        return $this->belongsTo(SmartAttendanceHub::class);
    }

    public function gym(): BelongsTo
    {
        return $this->belongsTo(Gym::class);
    }

    public function branch(): BelongsTo
    {
        return $this->belongsTo(Branch::class);
    }

    public function member(): BelongsTo
    {
        return $this->belongsTo(User::class, 'member_id');
    }

    public function memberProfile(): BelongsTo
    {
        return $this->belongsTo(MemberProfile::class, 'member_id', 'user_id');
    }

    public function memberMemberships(): HasMany
    {
        return $this->hasMany(MemberMembership::class, 'member_id', 'member_id');
    }

    public function checkedInByUser(): BelongsTo
    {
        return $this->belongsTo(User::class, 'checked_in_by');
    }

    public function checkedOutByUser(): BelongsTo
    {
        return $this->belongsTo(User::class, 'checked_out_by');
    }

    public function scopeCurrentlyInGym(Builder $query, ?Carbon $at = null): Builder
    {
        $now = ($at ?? now())->copy();
        $cutoff = $now->copy()->subHours(AttendanceService::MAX_VISIT_DURATION_HOURS);

        return $query
            ->whereNull('checked_out_at')
            ->where('checked_in_at', '>', $cutoff)
            ->where(function (Builder $window) use ($now): void {
                $window->whereNull('attendance_window_ends_at')
                    ->orWhere('attendance_window_ends_at', '>', $now);
            });
    }

    public function isOpenVisit(?Carbon $at = null): bool
    {
        $now = ($at ?? now())->copy();
        $cutoff = $now->copy()->subHours(AttendanceService::MAX_VISIT_DURATION_HOURS);

        return $this->checked_out_at === null
            && $this->checked_in_at !== null
            && $this->checked_in_at->gt($cutoff)
            && ($this->attendance_window_ends_at === null || $this->attendance_window_ends_at->gt($now));
    }
}
