<?php

namespace App\Http\Controllers\Api\Member;

use App\Http\Controllers\Controller;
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

        return $this->success(['accepted' => $accepted], $accepted ? 'Referral code applied.' : 'Code invalid or already used.');
    }
}
