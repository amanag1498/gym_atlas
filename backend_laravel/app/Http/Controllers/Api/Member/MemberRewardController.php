<?php

namespace App\Http\Controllers\Api\Member;

use App\Http\Controllers\Controller;
use App\Models\MemberRewardProfile;
use App\Services\Rewards\MemberRewardReadService;
use Illuminate\Http\Request;

class MemberRewardController extends Controller
{
    public function show(Request $request, MemberRewardReadService $rewards)
    {
        return $this->success($rewards->summary($request->user()));
    }

    public function updateProfile(Request $request)
    {
        $data = $request->validate([
            'leaderboard_visible' => ['required', 'boolean'],
            'display_name' => ['nullable', 'string', 'min:2', 'max:50'],
        ]);
        $profile = MemberRewardProfile::query()->updateOrCreate(
            ['member_id' => $request->user()->id],
            $data,
        );

        return $this->success([
            'leaderboard_visible' => $profile->leaderboard_visible,
            'display_name' => $profile->display_name,
        ], 'Leaderboard preference saved.');
    }
}
