<?php

namespace App\Http\Resources\Notification;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

class ScheduledReminderResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'user_id' => $this->user_id,
            'gym_id' => $this->gym_id,
            'branch_id' => $this->branch_id,
            'member_membership_id' => $this->member_membership_id,
            'type' => $this->type,
            'title' => $this->title,
            'body' => $this->body,
            'payload' => $this->payload,
            'scheduled_for' => $this->scheduled_for?->toIso8601String(),
            'sent_at' => $this->sent_at?->toIso8601String(),
            'status' => $this->status,
            'user' => $this->whenLoaded('user', fn () => $this->user ? [
                'id' => $this->user->id,
                'name' => $this->user->name,
                'email' => $this->user->email,
            ] : null),
            'branch' => $this->whenLoaded('branch', fn () => $this->branch ? [
                'id' => $this->branch->id,
                'name' => $this->branch->name,
            ] : null),
            'membership' => $this->whenLoaded('membership', fn () => $this->membership ? [
                'id' => $this->membership->id,
                'membership_plan_id' => $this->membership->membership_plan_id,
                'membership_plan' => $this->membership->relationLoaded('membershipPlan') && $this->membership->membershipPlan ? [
                    'id' => $this->membership->membershipPlan->id,
                    'name' => $this->membership->membershipPlan->name,
                ] : null,
            ] : null),
        ];
    }
}
