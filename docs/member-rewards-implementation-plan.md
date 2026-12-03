# Gym Atlas Rewards implementation plan

Status: Phases 1–4 and the Laravel web admin panels are implemented locally; Phase 5 local validation completed. The first production migration attempt stopped on a MySQL index-name limit and the migration was corrected in code. Current server migration and launch state have not been verified from this workspace.

## Member experience

Keep the existing five Member app destinations. Place a Rewards card on Home, showing lifetime global points and rank, the current gym's rolling 30-day points and rank, and the opted-in top ten. Add global and gym attendance streaks, today's step progress, and the next goal as their backend rules are completed. Open a Rewards detail page for personal position and point history, then add badges, referrals, and challenges in later phases. Let members opt into public ranking with a display name; private points and rank remain visible when they opt out. An independent member sees global rewards and an invitation to join a gym.

## Scoring rules

All thresholds include the named value. Points are whole numbers. Reward days, closure dates, and launch time use **IST (Asia/Kolkata)**. A qualifying event is recorded in a server-side, idempotent ledger with a source identifier, rule version, event time, gym/branch/enrollment context, and optional reversal. Existing records are not backfilled. A member begins earning from the later of rewards launch or account creation.

| Source | Global | Current gym | Limit and condition |
| --- | ---: | ---: | --- |
| Valid gym check-in | 10 plus attendance-streak bonus | 10 plus the same bonus | Once per member per gym per IST date; global check-in credit once per member per date |
| Completed in-gym workout | 15 | 15 | Once per member per date globally and per gym; check-in at same branch must be timestamped from **one hour before workout start through two hours after workout start**, inclusive; no location permission is required |
| Daily steps: 3,000 / 6,000 / 9,000 / 12,000 / 15,000 | 3 / 7 / 10 / 15 / 20 **total for that day** | 0 | One daily award, updated by a delta as step totals rise; 20 maximum; no gym attribution |
| Weekly consistency | 20 | 20 | Three distinct qualifying visit days in an IST week; adjust target down to two when only two eligible open days exist; pause weeks with fewer than two eligible days; at most one global weekly bonus |
| Verified app referral | 20 | 0 | One inviter per new verified account, after the new member completes qualifying activity |
| Gym referral | 50 | 50 | The inviter is actively enrolled at conversion; referee activates membership and makes a first valid visit; one conversion per new member per gym |
| New gym membership | 25 | 25 | One time for the member's first active enrollment in that gym; not for a duplicate record or internal transfer |
| Membership renewal | 10 | 10 | Once per completed, active renewal cycle; no award for a failed or reversed renewal |
| Gym-owner achievement award | Set by authorized owner, capped at 50 per award and 100 per member per month | Same amount | Requires a selected member, reason, achievement type, and audit record; no self-awards or repeated source reference |

Attendance-streak bonus on each visit: streak days 1–2 = 0, days 3–4 = 2, days 5–9 = 5, day 10 onward = 10. A workout must be completed with actual logged work. A gym-linked workout done at home does not qualify; a member-owned plan completed during an eligible gym visit does qualify. Do not trust the workout's gym field alone as physical presence evidence. When a check-in is entered later, reconcile completed workouts whose start time matches its window.

## Streaks, closure, and enrollment

Gym streaks are consecutive eligible open days attended within the current enrollment. Branch weekly closed days and dated full-day closures are skipped without increasing or breaking the streak. Closure calendar entries have a branch/gym scope, timezone, date or range, reason, actor, and audit history. An open day missed breaks the gym streak. A frozen enrollment pauses it; leaving ends that enrollment's streak. Rejoining starts a new gym streak and gym point period; its earlier history remains private.

The global attendance streak counts qualifying attendance across all actively enrolled gyms. A local day is eligible if at least one accessible gym is open; a qualifying visit to any one advances it. With no active enrollment or only frozen enrollments, it pauses. Global lifetime points and best streak remain after leaving; other members may still change a member's numeric rank.

## Rankings

Gym top ten: rolling 30-day gym points for active, opted-in members of that gym's current enrollment, sorted by points, then qualifying visit days, then time the score was reached. Frozen members are hidden and return with their current rolling score upon resumption. On leaving, remove from the active ranking and archive the score. Rejoining creates a fresh gym period.

Global top ten: lifetime global points for opted-in members, using the same tie breaks. Award global attendance and workout points at most once per member per local date even if the member visits multiple gyms. Step points and app referrals affect only global rank.

Example: on a member's third eligible attendance day, a check-in earns 12 points (10 visit + 2 streak), a qualifying completed workout earns 15, and 12,000 verified steps earn 15. That day adds **27 gym points** and **42 global points**. If the same member also activates their first membership at that gym (+25) and receives a 20-point owner achievement award, the combined addition is **72 gym points** and **87 global points**. The gym leaderboard includes only gym points earned in its rolling 30-day window while that enrollment is active; the global total keeps all global points.

## Admin and safety

Gym Admin needs weekly hours, dated closure calendar, Rewards overview, membership/referral conversions, and award review. Only the gym owner or an explicit rewards permission may issue achievement awards. Record the actor and reason. Never edit a ledger award in place; post a reversing entry when attendance, workout, renewal, or manual-award evidence is invalidated. Put awards under a per-gym feature switch until the scoring, review, and UI are ready. No monetary redemption in the initial release.

## Delivery phases

### Phase 1 — Scoring foundation (implemented locally)

Delivered the launch gate, append-only reward ledger and reversals, attendance/workout/step/join/renewal scoring, same-branch workout evidence, weekly and dated closures, global and gym streaks, weekly consistency, correction replay, and membership freeze/exit/rejoin handling. Focused tests cover repeat events, IST cutoff, delayed check-ins, closure days, same-week correction, and membership changes. Owner-facing controls are Phase 3.

### Phase 2 — Member rewards (implemented locally)

Delivered a private rewards summary API, lifetime global rank, rolling 30-day gym rank, top-ten public boards, visibility preference, recent point history, Home card, and detail screen. Private rank includes every eligible participant; public boards display opted-in members only. Focused tests cover zero-point, independent, multi-gym, opt-out, tie, continuous renewal, and exit/rejoin cases. Home hides the card while rewards are disabled.

### Phase 3 — Gym owner operations (implemented locally)

Delivered the Gym Admin Rewards section with a gym selector, per-gym enable switch, weekly closed-day controls, dated closure calendar, active-member achievement form, award history, monthly remaining limit, and reversal reason flow. Owner-only APIs record audit entries for setting changes, closures, awards, and reversals. Weekly schedule changes are versioned so older open days keep their historical meaning. Focused tests cover owner access, wrong-gym access, duplicate submission, award caps, reversals, and audit records.

The Laravel web gym panel also has a Member Rewards page for the gym owner. It includes the gym switch, weekly and dated closures, active-member award limits, achievement awards with actor and reversal history, public top ten, a paginated gym point ledger, perk creation and disablement, paginated claim fulfillment and referral conversions, and audit history. The Laravel platform admin panel has a cross-gym rewards page with launch status, participation switches, active point and pending-claim totals, and recent activity. Each gym links to a read-only platform investigation page with member and reward-source filters, paginated award and reversal history, rolling and lifetime gym totals, and pending claim details. The global launch time and master switch remain server environment settings. Web mutations enforce owner or platform admin scope and write audit entries.

### Phase 4 — Referrals and engagement (implemented locally)

Delivered referral codes with one inviter attribution per verified account. The 20-point app award requires a new account and post-attribution activity. Existing app members can apply a code for a future gym membership without generating an app award. Gym conversion requires a new membership, first valid visit, and an actively enrolled inviter; conversions are unique per referee and gym. A member's chosen inviter receives any later eligible gym conversion awards. Corrections reverse invalid referral points and badges. The member Rewards page shows a weekly visit goal, badge history, and referral code entry and copying. Gym owners can create non-monetary perks unlocked by rolling 30-day gym points, and fulfill member claims. Claims do not spend points or alter rankings. All awards, reversals, badges, and claims retain event or actor records.

### Phase 5 — Local release validation (completed; launch pending)

Verify data migration, job schedule, API, Member UI, Admin UI, privacy, and signed iOS/Android artifacts separately. Enable rewards with `MEMBER_REWARDS_ENABLED=true` and an IST launch timestamp only after the earlier gates pass. No historical backfill and no deployment are part of the current implementation work.

Before release, verify exact workout-window boundaries, check-ins recorded after workout start, late step sync, Sunday/holiday skipping, freeze/resume, exit/rejoin, two gyms on one day, duplicate webhook/retry behavior, and unauthorized owner awards. Release only after API, Member UI, Admin UI, and signed artifacts are checked separately.

## Current implementation state

The backend has a reward ledger, launch gate, join and renewal awards, daily step tiers, attendance and in-gym workout awards, dated closures, versioned weekly schedules, correction replay and reversal entries. `GET /api/member/rewards` and `PUT /api/member/rewards/profile` serve private ranks, opted-in global and gym top tens, recent point history, badges, referrals, quests, and perks. Gym Admin and the Laravel gym web panel have owner-only controls for per-gym opt-in, closures, achievement awards, reversals, and perks. Rewards activate for a gym when its owner opts in and the server has `MEMBER_REWARDS_ENABLED=true` plus an **IST local time** `MEMBER_REWARDS_LAUNCH_AT` that has passed. The daily future-membership reconciliation runs at 00:30 IST.

#### Phase 4 and 5 validation, 29 October 2026

| Gate | Local result |
| --- | --- |
| Data migration, ledger, scoring and API | In-memory SQLite migration and the full Laravel suite passed after the MySQL index-name fix: 589 tests, 5,334 assertions on 30 October 2026. Focused referral tests cover new and verified accounts, post-attribution activity, duplicate conversion, per-gym conversion, existing membership rejection, and deleted-visit reversal. |
| Request-level member journey | A single integration test passes through membership scoring, a real attendance service check-in, member step-sync API, owner perk and achievement APIs, member ranking and claim APIs, and owner reversal. It verifies the resulting global/gym totals and retained claim. |
| Correction and retry review | Historical step reductions reverse unearned tiers and later increases reissue them once. Reissued milestone and badge events stay idempotent on retries. A replacement first visit can rebuild a reversed gym referral conversion. A future launch timestamp keeps the API and awards gated. |
| Attendance and workout edge cases | Reward service tests cover the workout/check-in boundary, delayed check-in, late steps, Sunday/closure skipping, freeze/resume, exit/rejoin, same-day multiple gyms, idempotency, and correction replay. |
| Privacy and owner access | API tests verify opted-in public boards with private personal ranks; owner tests reject another gym's award and perk changes. |
| Perk operations | Owner creation, disablement, and claim fulfillment now write actor and gym scoped audit entries in the same transaction as the change. |
| Scheduled job | `started-membership-rewards` is registered for 00:30 Asia/Kolkata with overlap protection. |
| Member UI | Rewards screens analyzed without issues and the full Member Flutter test suite passed (79 tests). Fresh signed Android AAB and App Store IPA were built locally. The merged Android release manifest and exported IPA Info.plist do not declare Bluetooth permission. Android location permissions remain for the separate gym discovery flow. |
| Admin UI | Rewards screens analyzed without issues and the Admin Flutter test suite passed (2 tests). Android release APK and unsigned iOS release app compiled after Android desugaring and the iOS AppDelegate fix. The Admin Android project still signs release builds with a debug key, and no Admin distribution IPA was created. |
| Laravel web panels | The platform and gym reward pages render, all 30 reward routes register, and web owner/platform controls pass 5 focused tests with 55 assertions, including scoped investigation and access to later closure and claim pages. The production Vite build and Blade view cache complete. |

Member artifacts: `flutter_member_app/build/app/outputs/bundle/release/app-release.aab` (SHA-256 `d0472f7a14d0973190b8546a230cd53e191dca12622c80f136129ed9844b0627`) and `flutter_member_app/build/ios/ipa/Gym Atlas.ipa` (SHA-256 `2f54ac4582a9af9f0ec83ad1d4ff9c23bf76575afcf2c661bf26530329b6d5cc`). Xcode's first IPA export failed because its copy step picked Homebrew rsync; re-exporting the same archive with the system rsync first in `PATH` succeeded. Local `codesign --verify` reports `CSSMERR_TP_NOT_TRUSTED`, so the signing chain should be checked on a trusted release machine before distribution.

Claude Code review, on-device verification, Admin distribution signing if the Admin app is shipped to stores, and production deployment are outstanding release gates. The final local pass found no connected Android device or booted iOS simulator. The Member AAB passes `jarsigner -verify`; the exported IPA still reports `CSSMERR_TP_NOT_TRUSTED` under local `codesign --verify`. No production rewards switch or historical backfill was performed during local validation.

### MySQL migration retry after the first failed production attempt

The first rewards migration initially used two Laravel-generated index names longer than MySQL's 64-character identifier limit. Both indexes now have explicit short names. The three rewards migrations have been audited for index and foreign-key names, and the in-memory migration test checks every created index name.

MySQL can leave tables created before a failed `ALTER TABLE` even when Laravel has not marked the migration complete. Before retrying, back up the production database and inspect `migrate:status`, table existence, and row counts. The first failure at `member_reward_events` can leave `gym_closures`, `branch_reward_schedules`, and `member_reward_events`. Only if all three are empty and the first migration remains pending, drop those three newly created tables in a maintenance window, pull the fixed code, and rerun `php artisan migrate --force`. Do not run `migrate:fresh` or drop any existing application tables.
