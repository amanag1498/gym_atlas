<?php

namespace App\Http\Controllers\Api\Gym\Admin;

use App\Http\Controllers\Controller;
use App\Services\Audit\AuditLogService;
use App\Services\Authorization\ScopeResolver;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class GymRewardPerkController extends Controller
{
    public function __construct(
        private readonly ScopeResolver $scopeResolver,
        private readonly AuditLogService $auditLogService,
    ) {}

    public function index(Request $request)
    {
        $gym = $this->gym($request);
        $rawPerks = DB::table('gym_reward_perks')->where('gym_id', $gym->id)->orderByDesc('created_at')->get();
        $claimStats = $rawPerks->isEmpty()
            ? collect()
            : DB::table('member_reward_perk_claims')
                ->whereIn('perk_id', $rawPerks->pluck('id'))
                ->selectRaw("perk_id, COUNT(*) as claims_count, SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END) as pending_claims_count")
                ->groupBy('perk_id')
                ->get()
                ->keyBy('perk_id');
        $perks = $rawPerks->map(function ($perk) use ($claimStats): array {
            $stats = $claimStats->get($perk->id);

            return [
                ...((array) $perk),
                'claims_count' => (int) ($stats->claims_count ?? 0),
                'pending_claims_count' => (int) ($stats->pending_claims_count ?? 0),
            ];
        })->values();
        $claims = DB::table('member_reward_perk_claims as claims')
            ->join('gym_reward_perks as perks', 'perks.id', '=', 'claims.perk_id')
            ->join('users', 'users.id', '=', 'claims.member_id')
            ->where('perks.gym_id', $gym->id)->orderByDesc('claims.created_at')
            ->limit(100)->get(['claims.id', 'claims.status', 'claims.created_at', 'claims.fulfilled_at',
                'perks.title as perk_title', 'users.name as member_name', 'users.email as member_email']);
        $pendingClaimsCount = DB::table('member_reward_perk_claims as claims')
            ->join('gym_reward_perks as perks', 'perks.id', '=', 'claims.perk_id')
            ->where('perks.gym_id', $gym->id)
            ->where('claims.status', 'pending')
            ->count();

        return $this->success([
            'perks' => $perks,
            'claims' => $claims,
            'pending_claims_count' => $pendingClaimsCount,
        ]);
    }

    public function store(Request $request)
    {
        $gym = $this->gym($request);
        $data = $request->validate([
            'title' => ['required', 'string', 'max:80'],
            'description' => ['required', 'string', 'max:300'],
            'required_points' => ['required', 'integer', 'min:1', 'max:100000'],
            'claim_limit' => ['nullable', 'integer', 'min:1', 'max:100000'],
        ]);
        $id = DB::transaction(function () use ($data, $gym, $request): int {
            $id = DB::table('gym_reward_perks')->insertGetId([
                ...$data, 'gym_id' => $gym->id, 'created_by_user_id' => $request->user()->id,
                'is_active' => true, 'created_at' => now(), 'updated_at' => now(),
            ]);
            $this->auditLogService->log('gym.rewards.perk.created', 'create', $request, $gym, $gym,
                null, null, $data, ['perk_id' => $id]);

            return $id;
        });

        return $this->success(['id' => $id], 'Perk created.');
    }

    public function disable(Request $request, int $perk)
    {
        $gym = $this->gym($request);
        DB::transaction(function () use ($gym, $perk, $request): void {
            $record = DB::table('gym_reward_perks')->where('id', $perk)->where('gym_id', $gym->id)
                ->lockForUpdate()->first();
            abort_unless($record, 404);
            if ($record->is_active) {
                DB::table('gym_reward_perks')->where('id', $perk)->update(['is_active' => false, 'updated_at' => now()]);
                $this->auditLogService->log('gym.rewards.perk.disabled', 'update', $request, $gym, $gym,
                    null, ['is_active' => true], ['is_active' => false], ['perk_id' => $perk]);
            }
        });

        return $this->success(['disabled' => true], 'Perk disabled. Existing claims remain visible.');
    }

    public function fulfill(Request $request, int $claim)
    {
        $gym = $this->gym($request);
        DB::transaction(function () use ($gym, $claim, $request): void {
            $record = DB::table('member_reward_perk_claims')->where('id', $claim)
                ->whereIn('perk_id', DB::table('gym_reward_perks')->where('gym_id', $gym->id)->select('id'))
                ->lockForUpdate()->first();
            if (! $record || $record->status !== 'pending') {
                throw ValidationException::withMessages(['claim' => ['Claim not found or already fulfilled.']]);
            }
            DB::table('member_reward_perk_claims')->where('id', $claim)
                ->update(['status' => 'fulfilled', 'fulfilled_by_user_id' => $request->user()->id,
                    'fulfilled_at' => now(), 'updated_at' => now()]);
            $this->auditLogService->log('gym.rewards.perk_claim.fulfilled', 'update', $request, $gym, $gym,
                null, ['status' => 'pending'], ['status' => 'fulfilled'],
                ['claim_id' => $claim, 'perk_id' => $record->perk_id, 'member_id' => $record->member_id]);
        });

        return $this->success(['fulfilled' => true], 'Perk marked fulfilled.');
    }

    private function gym(Request $request)
    {
        $gym = $this->scopeResolver->resolveGym($request, true);
        abort_unless((int) $request->user()->id === (int) $gym->owner_user_id, 403);

        return $gym;
    }
}
