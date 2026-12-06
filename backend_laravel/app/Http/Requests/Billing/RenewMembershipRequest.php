<?php

namespace App\Http\Requests\Billing;

use App\Enums\DiscountType;
use App\Enums\MembershipStatus;
use App\Enums\PaymentMode;
use App\Models\MemberMembership;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Validator;

class RenewMembershipRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        return [
            'start_date' => ['required', 'date'],
            'due_date' => ['nullable', 'date', 'after_or_equal:start_date'],
            'status' => ['nullable', 'in:'.implode(',', MembershipStatus::values())],
            'custom_fee_enabled' => ['sometimes', 'boolean'],
            'custom_fee_amount' => ['nullable', 'numeric', 'min:0'],
            'discount_type' => ['nullable', 'in:'.implode(',', DiscountType::values())],
            'discount_amount' => ['nullable', 'numeric', 'min:0'],
            'pt_custom_fee' => ['nullable', 'numeric', 'min:0'],
            'custom_fee_reason' => ['nullable', 'string'],
            'amount_paid' => ['nullable', 'numeric', 'min:0'],
            'initial_payment_mode' => ['nullable', 'in:'.implode(',', PaymentMode::values())],
            'paid_at' => ['nullable', 'date'],
            'external_reference' => ['nullable', 'string', 'max:255'],
            'payment_notes' => ['nullable', 'string'],
            'allow_overpayment' => ['nullable', 'boolean'],
            'notes' => ['nullable', 'string'],
        ];
    }

    public function withValidator(Validator $validator): void
    {
        $validator->after(function (Validator $validator): void {
            if (! $this->has('custom_fee_enabled') || ! $this->boolean('custom_fee_enabled')) {
                return;
            }

            $source = $this->route('membership') ?? $this->route('memberMembership');
            $alreadyEnabled = $source instanceof MemberMembership && (bool) $source->custom_fee_enabled;
            $existingReason = $source instanceof MemberMembership ? $source->custom_fee_reason : null;

            if (blank($this->input('custom_fee_reason')) && blank($existingReason) && ! $alreadyEnabled) {
                $validator->errors()->add('custom_fee_reason', 'The custom fee reason field is required when a custom fee is enabled.');
            }
        });
    }
}
