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

    public function events(Request $request, MemberRewardReadService $rewards)
    {
        $page = max(1, (int) $request->integer('page', 1));
        $perPage = max(1, min(50, (int) $request->integer('per_page', 20)));

        return $this->success($rewards->events($request->user(), $page, $perPage));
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
