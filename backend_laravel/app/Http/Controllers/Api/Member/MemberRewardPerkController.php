<?php

namespace App\Http\Controllers\Api\Member;

use App\Http\Controllers\Controller;
use App\Services\Rewards\GymRewardPerkService;
use Illuminate\Http\Request;

class MemberRewardPerkController extends Controller
{
    public function claim(Request $request, int $perk, GymRewardPerkService $perks)
    {
        $perks->claim($request->user(), $perk);

        return $this->success(['claimed' => true], 'Perk claim sent to your gym.');
    }
}
