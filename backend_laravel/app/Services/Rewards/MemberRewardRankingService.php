<?php

namespace App\Services\Rewards;

use App\Models\MemberMembership;
use App\Models\MemberRewardExit;
use Illuminate\Database\Query\Builder;
use Illuminate\Support\Facades\DB;

class MemberRewardRankingService
{
    public function global(int $memberId): array
    {
        $scores = DB::table('member_reward_events as events')
            ->where('events.global_points', '>', 0)
            ->whereNotExists(fn (Builder $query) => $query->selectRaw('1')
                ->from('member_reward_events as reversals')
                ->whereColumn('reversals.reversal_of_event_id', 'events.id'))
            ->selectRaw('events.member_id, SUM(events.global_points) as points, SUM(CASE WHEN events.type = ? THEN 1 ELSE 0 END) as visit_days, MAX(events.earned_at) as reached_at', ['attendance_global'])
            ->groupBy('events.member_id');

        $count = DB::query()->fromSub($scores, 'scores')->count();

        return $this->result($this->ranked($scores), $memberId, $count, true);
    }

    public function gym(int $gymId, int $memberId, bool $ownerView = false): array
    {
        $today = now(config('rewards.timezone'))->toDateString();
        $active = DB::table('member_memberships as memberships')
            ->where('memberships.gym_id', $gymId)
            ->where('memberships.status', 'active')
            ->whereDate('memberships.start_date', '<=', $today)
            ->whereDate('memberships.expiry_date', '>=', $today)
            ->selectRaw('memberships.id, memberships.member_id, ROW_NUMBER() OVER (PARTITION BY memberships.member_id ORDER BY memberships.start_date DESC, memberships.id DESC) as enrollment_row');
        $current = DB::query()->fromSub($active, 'enrollments')
            ->where('enrollment_row', 1)->select('id', 'member_id');
        $activeEnrollments = (clone $current)->get();
        $history = MemberMembership::query()->where('gym_id', $gymId)
            ->whereIn('member_id', $activeEnrollments->pluck('member_id'))
            ->orderByDesc('start_date')->orderByDesc('id')->get()->groupBy('member_id');
        $exits = MemberRewardExit::query()->whereIn('member_membership_id', $history->flatten()->pluck('id'))
            ->pluck('member_membership_id')->flip();
        $periodMembershipIds = [];
        foreach ($activeEnrollments as $currentEnrollment) {
            $memberships = $history->get($currentEnrollment->member_id, collect());
            $currentMembership = $memberships->firstWhere('id', $currentEnrollment->id);
            if (! $currentMembership) {
                continue;
            }
            $periodMembershipIds[] = $currentMembership->id;
            $periodStart = $currentMembership->start_date;
            foreach ($memberships as $prior) {
                if ($prior->start_date->gte($periodStart)) {
                    continue;
                }
                if ($exits->has($prior->id) || $periodStart->gt($prior->expiry_date->copy()->addDay())) {
                    break;
                }
                $periodMembershipIds[] = $prior->id;
                $periodStart = $prior->start_date;
            }
        }
        $cutoff = now(config('rewards.timezone'))->subDays(30);
        $scores = DB::table('member_reward_events as events')
            ->where('events.gym_id', $gymId)
            ->whereIn('events.member_membership_id', $periodMembershipIds)
            ->where('events.gym_points', '>', 0)
            ->where('events.earned_at', '>=', $cutoff)
            ->whereNotExists(fn (Builder $query) => $query->selectRaw('1')
                ->from('member_reward_events as reversals')
                ->whereColumn('reversals.reversal_of_event_id', 'events.id'))
            ->selectRaw('events.member_id, SUM(events.gym_points) as points, SUM(CASE WHEN events.type = ? THEN 1 ELSE 0 END) as visit_days, MAX(events.earned_at) as reached_at', ['attendance'])
            ->groupBy('events.member_id');
        $candidates = DB::query()->fromSub($current, 'current_memberships')
            ->leftJoinSub($scores, 'scores', 'scores.member_id', '=', 'current_memberships.member_id')
            ->selectRaw('current_memberships.member_id, COALESCE(scores.points, 0) as points, COALESCE(scores.visit_days, 0) as visit_days, scores.reached_at');

        if ($ownerView) {
            return ['top_ten' => DB::query()->fromSub($this->ranked($scores), 'ranked')
                ->join('users', 'users.id', '=', 'ranked.member_id')
                ->orderBy('ranked.score_rank')
                ->limit(10)
                ->get(['users.name', 'users.avatar', 'ranked.points', 'ranked.visit_days', 'ranked.score_rank'])
                ->map(fn ($row): array => [
                    'rank' => (int) $row->score_rank,
                    'display_name' => $row->name,
                    'avatar' => $row->avatar,
                    'points' => (int) $row->points,
                    'visit_days' => (int) $row->visit_days,
                ])->all()];
        }

        return $this->result($this->ranked($candidates), $memberId, (clone $current)->count(), false);
    }

    private function ranked(Builder $scores): Builder
    {
        return DB::query()->fromSub($scores, 'scores')
            ->selectRaw('scores.*, ROW_NUMBER() OVER (ORDER BY scores.points DESC, scores.visit_days DESC, scores.reached_at ASC, scores.member_id ASC) as score_rank');
    }

    private function result(Builder $ranked, int $memberId, int $count, bool $includeSelfWhenEmpty): array
    {
        $self = DB::query()->fromSub($ranked, 'ranked')->where('member_id', $memberId)->first();
        $board = DB::query()->fromSub($ranked, 'ranked')
            ->join('member_reward_profiles as profiles', function ($join): void {
                $join->on('profiles.member_id', '=', 'ranked.member_id')
                    ->where('profiles.leaderboard_visible', true);
            })
            ->join('users', 'users.id', '=', 'ranked.member_id')
            ->orderBy('ranked.score_rank')
            ->limit(10)
            ->get(['ranked.member_id', 'ranked.points', 'profiles.display_name', 'users.name']);

        return [
            'points' => (int) ($self?->points ?? 0),
            'private_rank' => $self ? (int) $self->score_rank : $count + 1,
            'participant_count' => $count + ($self === null && $includeSelfWhenEmpty ? 1 : 0),
            'top_ten' => $board->map(fn ($entry, int $index) => [
                'rank' => $index + 1,
                'display_name' => filled($entry->display_name) ? $entry->display_name : $entry->name,
                'points' => (int) $entry->points,
                'is_current_user' => (int) $entry->member_id === $memberId,
            ])->all(),
        ];
    }
}
