<?php

namespace App\Http\Resources\Billing;

use App\Http\Resources\Gym\BranchResource;
use App\Http\Resources\User\UserResource;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

class MemberMembershipResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'gym_id' => $this->gym_id,
            'branch_id' => $this->branch_id,
            'member_id' => $this->member_id,
            'membership_plan_id' => $this->membership_plan_id,
            'start_date' => $this->start_date?->toDateString(),
            'expiry_date' => $this->expiry_date?->toDateString(),
            'status' => $this->status,
            'renewed_by_membership_id' => $this->renewed_by_membership_id,
            'has_newer_operational_cycle' => (bool) $this->getAttribute('has_newer_operational_cycle'),
            'is_renewed' => $this->renewed_by_membership_id !== null || (bool) $this->getAttribute('has_newer_operational_cycle'),
            'paused_at' => $this->paused_at?->toDateString(),
            'current_paused_days' => $this->paused_at?->diffInDays(today()) ?? 0,
            'total_paused_days' => (int) $this->total_paused_days,
            'last_resumed_at' => $this->last_resumed_at?->toDateString(),
            'default_plan_price' => (float) $this->default_plan_price,
            'default_joining_fee' => (float) $this->default_joining_fee,
            'custom_fee_enabled' => $this->custom_fee_enabled,
            'custom_fee_amount' => (float) $this->custom_fee_amount,
            'discount_type' => $this->discount_type,
            'discount_amount' => (float) $this->discount_amount,
            'custom_joining_fee' => (float) $this->custom_joining_fee,
            'joining_fee_waived' => $this->joining_fee_waived,
            'partial_month_fee' => (float) $this->partial_month_fee,
            'pt_custom_fee' => (float) $this->pt_custom_fee,
            'final_payable_amount' => (float) $this->final_payable_amount,
            'amount_paid' => (float) $this->amount_paid,
            'due_amount' => (float) $this->due_amount,
            'due_date' => $this->due_date?->toDateString(),
            'payment_status' => $this->payment_status,
            'custom_fee_reason' => $this->custom_fee_reason,
            'approved_by_admin_id' => $this->approved_by_admin_id,
            'member' => UserResource::make($this->whenLoaded('member')),
            'membership_plan' => MembershipPlanResource::make($this->whenLoaded('membershipPlan')),
            'branch' => BranchResource::make($this->whenLoaded('branch')),
            'approver' => UserResource::make($this->whenLoaded('approver')),
            'payments' => PaymentResource::collection($this->whenLoaded('payments')),
            'custom_fee_audit_logs' => CustomFeeAuditLogResource::collection($this->whenLoaded('customFeeAuditLogs')),
            'latest_custom_fee_audit_log' => $this->whenLoaded(
                'latestCustomFeeAuditLog',
                fn () => $this->latestCustomFeeAuditLog ? [
                    'id' => $this->latestCustomFeeAuditLog->id,
                    'member_id' => $this->latestCustomFeeAuditLog->member_id,
                    'member_membership_id' => $this->latestCustomFeeAuditLog->member_membership_id,
                    'old_values' => $this->latestCustomFeeAuditLog->old_values,
                    'new_values' => $this->latestCustomFeeAuditLog->new_values,
                    'changed_by' => $this->latestCustomFeeAuditLog->changed_by,
                    'changed_by_name' => $this->latestCustomFeeAuditLog->relationLoaded('changer')
                        ? $this->latestCustomFeeAuditLog->changer?->name
                        : null,
                    'changer' => $this->latestCustomFeeAuditLog->relationLoaded('changer') && $this->latestCustomFeeAuditLog->changer ? [
                        'id' => $this->latestCustomFeeAuditLog->changer->id,
                        'name' => $this->latestCustomFeeAuditLog->changer->name,
                    ] : null,
                    'reason' => $this->latestCustomFeeAuditLog->reason,
                    'changed_at' => $this->latestCustomFeeAuditLog->changed_at?->toIso8601String(),
                ] : null,
            ),
            'commission_allocations' => $this->whenLoaded(
                'commissionAllocations',
                fn () => $this->commissionAllocations->map(fn ($allocation): array => [
                    'id' => $allocation->id,
                    'gym_id' => $allocation->gym_id,
                    'branch_id' => $allocation->branch_id,
                    'member_membership_id' => $allocation->member_membership_id,
                    'recipient_user_id' => $allocation->recipient_user_id,
                    'recipient_type' => $allocation->recipient_type,
                    'category' => $allocation->category,
                    'calculation_type' => $allocation->calculation_type,
                    'value' => (float) $allocation->value,
                    'recurrence' => $allocation->recurrence,
                    'commissionable_extra_amount' => (float) $allocation->commissionable_extra_amount,
                    'expected_commission_amount' => (float) $allocation->expected_commission_amount,
                    'status' => $allocation->status,
                    'recipient' => $allocation->relationLoaded('recipient') && $allocation->recipient ? [
                        'id' => $allocation->recipient->id,
                        'name' => $allocation->recipient->name,
                        'email' => $allocation->recipient->email,
                        'phone' => $allocation->recipient->phone,
                        'avatar' => $allocation->recipient->avatar,
                    ] : null,
                ])->values()->all(),
            ),
            'created_at' => $this->created_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
        ];
    }
}
