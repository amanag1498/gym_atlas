<?php

namespace App\Services\Rewards;

use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class GymRewardPerkService
{
    public function __construct(
        private readonly MemberRewardService $rewards,
        private readonly MemberRewardRankingService $rankings,
    ) {}

    public function forMember(User $member, int $gymId): array
    {
        if (! $this->rewards->gymEnabled($gymId)) {
            return [];
        }
        $points = $this->rankings->gym($gymId, (int) $member->id)['points'];

        return DB::table('gym_reward_perks as perks')
            ->leftJoin('member_reward_perk_claims as claims', function ($join) use ($member): void {
                $join->on('claims.perk_id', '=', 'perks.id')->where('claims.member_id', '=', $member->id);
            })
            ->where('perks.gym_id', $gymId)->where('perks.is_active', true)
            ->orderBy('perks.required_points')->get(['perks.id', 'perks.title', 'perks.description',
                'perks.required_points', 'claims.status as claim_status'])
            ->map(fn ($perk) => [
                'id' => $perk->id, 'title' => $perk->title, 'description' => $perk->description,
                'required_points' => $perk->required_points, 'current_points' => $points,
                'unlocked' => $points >= $perk->required_points, 'claim_status' => $perk->claim_status,
            ])->all();
    }

    public function claim(User $member, int $perkId): void
    {
        DB::transaction(function () use ($member, $perkId): void {
            $perk = DB::table('gym_reward_perks')->where('id', $perkId)->lockForUpdate()->first();
            if (! $perk || ! $perk->is_active || ! $this->rewards->gymEnabled((int) $perk->gym_id)) {
                throw ValidationException::withMessages(['perk' => ['This perk is unavailable.']]);
            }
            $today = now(config('rewards.timezone'))->toDateString();
            $enrolled = DB::table('member_memberships')->where('member_id', $member->id)
                ->where('gym_id', $perk->gym_id)->where('status', 'active')
                ->whereDate('start_date', '<=', $today)->whereDate('expiry_date', '>=', $today)->exists();
            if (! $enrolled || $this->rankings->gym((int) $perk->gym_id, (int) $member->id)['points'] < $perk->required_points) {
                throw ValidationException::withMessages(['perk' => ['This perk is not unlocked.']]);
            }
            if (DB::table('member_reward_perk_claims')->where('perk_id', $perkId)->where('member_id', $member->id)->exists()) {
                throw ValidationException::withMessages(['perk' => ['You already claimed this perk.']]);
            }
            if ($perk->claim_limit !== null && DB::table('member_reward_perk_claims')->where('perk_id', $perkId)->count() >= $perk->claim_limit) {
                throw ValidationException::withMessages(['perk' => ['This perk has reached its claim limit.']]);
            }
            DB::table('member_reward_perk_claims')->insert([
                'perk_id' => $perkId, 'member_id' => $member->id, 'status' => 'pending',
                'created_at' => now(), 'updated_at' => now(),
            ]);
        });
    }
}
