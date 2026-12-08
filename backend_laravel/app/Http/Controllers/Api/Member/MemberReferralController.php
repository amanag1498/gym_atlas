<?php

namespace App\Http\Controllers\Api\Member;

use App\Http\Controllers\Controller;
use App\Models\MemberReferralUse;
use App\Services\Rewards\MemberReferralService;
use App\Services\Rewards\MemberRewardService;
use Illuminate\Http\Request;

class MemberReferralController extends Controller
{
    public function __construct(
        private readonly MemberReferralService $referrals,
        private readonly MemberRewardService $rewards,
    ) {}

    public function show(Request $request)
    {
        if (! $this->rewards->enabled()) {
            return $this->success(['enabled' => false]);
        }
        $member = $request->user();
        $code = $this->referrals->codeFor($member);

        return $this->success([
            'enabled' => true,
            'referral_code' => $code,
        ]);
    }

    public function apply(Request $request)
    {
        $data = $request->validate([
            'code' => ['required', 'string', 'size:8'],
        ]);
        if (! $this->rewards->enabled()) {
            return $this->error('Rewards not enabled.', 422);
        }
        $accepted = $this->referrals->applyCode($request->user(), $data['code']);
        $use = $accepted
            ? MemberReferralUse::query()->where('referee_id', $request->user()->id)->first()
            : null;
        $appEligible = (bool) ($use?->app_eligible ?? false);
        $message = ! $accepted
            ? 'Code invalid, belongs to you, or already used.'
            : ($appEligible
                ? 'Code applied. Your friend earns 20 global points after your first eligible activity, plus 50 gym points when you join their gym.'
                : 'Code applied for gym referrals. App signup bonus is only for new members before their first activity.');

        return $this->success([
            'accepted' => $accepted,
            'app_eligible' => $appEligible,
        ], $message);
    }
}
