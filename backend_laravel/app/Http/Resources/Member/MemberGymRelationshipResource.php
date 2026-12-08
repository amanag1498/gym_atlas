<?php

namespace App\Http\Resources\Member;

use App\Services\Gym\GymOperatingStatusService;
use App\Support\Profiles\TrainerProfilePresenter;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

class MemberGymRelationshipResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $membership = $this->resource->getRelation('activeMembership');
        $effectiveBranch = $this->branch ?? $membership?->branch;
        $trainer = $this->assignedTrainer;
        $statusSummary = $this->gym
            ? app(GymOperatingStatusService::class)->summaryForRelationship($this->gym, $effectiveBranch)
            : null;

        return [
            'gym_id' => $this->gym_id,
            'branch_id' => $this->branch_id ?? $effectiveBranch?->id,
            'profile_id' => $this->id,
            'gym' => $this->gym ? [
                'id' => $this->gym->id,
                'name' => $this->gym->name,
                'slug' => $this->gym->slug,
                'logo_url' => $this->gym->logo_url,
                'contact_number' => $this->gym->contact_number,
            ] : null,
            'branch' => $effectiveBranch ? [
                'id' => $effectiveBranch->id,
                'name' => $effectiveBranch->name,
                'slug' => $effectiveBranch->slug,
                'address_line' => $effectiveBranch->address_line,
                'city' => $effectiveBranch->city,
            ] : null,
            'operating_status' => $statusSummary['operating_status'] ?? null,
            'live_occupancy' => $statusSummary['live_occupancy'] ?? null,
            'upcoming_closure' => $statusSummary['upcoming_closure'] ?? null,
            'membership' => $membership ? [
                'id' => $membership->id,
                'status' => $membership->status,
                'start_date' => $membership->start_date?->toDateString(),
                'expiry_date' => $membership->expiry_date?->toDateString(),
                'payment_status' => $membership->payment_status,
                'due_amount' => (float) $membership->due_amount,
                'plan' => $membership->membershipPlan ? [
                    'id' => $membership->membershipPlan->id,
                    'name' => $membership->membershipPlan->name,
                ] : null,
            ] : null,
            'assigned_trainer' => $trainer
                ? TrainerProfilePresenter::present(
                    $trainer->managedTrainerProfile,
                    $trainer,
                    [
                        'include_client_count' => false,
                        'contact_enabled' => true,
                        'contact_mode' => 'chat',
                        'contact_label' => 'Message Trainer',
                    ],
                )
                : null,
            'is_selected' => (bool) $this->resource->getAttribute('is_selected'),
        ];
    }
}
