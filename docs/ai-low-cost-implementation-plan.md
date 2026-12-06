# Gym Atlas — End-to-End Low-Cost AI Plan & Roadmap

Status: **Planned for future rollout (post-core app completion).** Zero AI dependencies are currently installed in the codebase so core operations remain deterministic and cost-free until enabled.

---

## 1. Plain-English Product Features (What Users Actually Get)

### Feature 1: 24/7 WhatsApp AI Receptionist *(For Gym Owners — Lead Conversion)*
* **Where it lives:** Gym's connected WhatsApp Business number (`ProcessWhatsAppWebhook`) + Gym Web/Admin Panel.
* **Problem solved:** Prospective members message gyms late at night asking about fees, ladies' timings, holiday closures, or trial sessions. Currently, inbound WhatsApp messages are stored in `WhatsAppConversation`, and leads go cold waiting for a human reply.
* **How it works end-to-end:**
  1. Inbound WhatsApp message triggers an async queued job (when enabled by the gym).
  2. Backend pulls **only that gym's verified database records**: branch timings (`GymDiscoveryService`), dated closures (`GymClosure`), active `MembershipPlan` prices (respecting `show_pricing`), facilities, and `GymSelfEnrollmentLink` / public trial URL.
  3. AI replies within seconds inside Meta's **free 24-hour customer service window** (zero WhatsApp template fee) and shares the trial/enrollment link.
  4. Any billing dispute, refund request, or custom discount negotiation automatically pauses AI and flags gym staff to take over.
* **Estimated Cost:** ~₹10–₹15/month per gym (capped at 8 AI turns per phone number per 24h).

### Feature 2: 10-Second Workout & Diet Plan Copilot *(For Trainers — Time Saver)*
* **Where it lives:** `flutter_trainer_app` & Gym Web Panel (`WorkoutPlanService`, `DietPlanService`, `diet_plan_meals_editor.dart`).
* **Problem solved:** Trainers spend 15–30 minutes manually assembling multi-day workout plans and meal-by-meal diet plans for each client.
* **How it works end-to-end:**
  1. Trainer types or speaks a one-line brief (e.g., *"4-day upper/lower fat-loss, bad knees, dumbbells + cables only"* or *"1,850 kcal Indian vegetarian diet, 125g protein, lactose-free"*).
  2. Backend pre-filters `Exercise` (by `MemberEquipmentProfile`) and `FoodCatalogItem` (by `dietary_tags` and `allergens`) in SQL **before** calling AI.
  3. AI outputs strict JSON referencing real catalog IDs (`exercise_id` / `food_catalog_item_id`); PHP deterministically computes exact calories and macros.
  4. Populates the existing plan builder UI as an **editable draft**; trainer reviews and taps **Assign**.
* **Estimated Cost:** ~₹0.04 per plan (generated once every 4–8 weeks per client).

### Feature 3: "Members About to Quit" Churn Radar + 1-Click Win-Back *(For Gym Owners — Retention)*
* **Where it lives:** Gym Web Dashboard, `GymReportService`, `flutter_admin_app`, and `CommunicationCampaignService`.
* **Problem solved:** Owners must manually cross-check attendance, pending dues, and expiring memberships to spot members dropping off.
* **How it works end-to-end:**
  1. **Nightly SQL Risk Score (₹0 AI cost):** Scheduled command scores active memberships (`0–100`) using attendance drop-off (`AttendanceLog` last 14d vs prior 30d), broken streaks (`MemberRewardProfile`), workout log inactivity, days until expiry, and overdue `Payment` status.
  2. **Weekly Monday Briefing (1 AI call/gym/week):** Summarizes key gym metrics + revenue at risk and pre-creates draft WhatsApp/In-App retention campaigns (`CommunicationCampaign` with `status = 'draft'`) for 1-click owner approval.
* **Estimated Cost:** < ₹1/month per gym.

### Feature 4: "Speak or Type What You Ate" Indian Meal Tracker *(For Members — Daily Adherence)*
* **Where it lives:** `flutter_member_app` (`member_diet_plan_screen.dart` & `DietMealLog`).
* **Problem solved:** `DietMealLog` currently tracks meal completion and plain-text `notes`. Off-plan Indian/home meals (*"2 paneer parathas + curd + whey scoop"*) lose macro tracking.
* **How it works end-to-end:**
  1. Member speaks (using **free on-device iOS/Android speech-to-text**—zero Whisper/audio API cost) or types what they ate.
  2. Backend matches `FoodCatalogItem` / Redis cache first; unresolved items use a tiny structured text prompt to estimate grams & macros and show daily calorie/protein variance against their assigned `DietPlanMeal`.
  3. *(Optional later Pro add-on)* Meal photo estimation strictly gated to paid tiers, resized client-side to `512x512` JPEG before upload.
* **Estimated Cost:** ~₹0.40 per active logging member/month.

### Feature 5: Mid-Workout "Machine Busy / Pain" Smart Exercise Swap *(For Members)*
* **Where it lives:** `flutter_member_app` active workout session (`ExerciseCatalogExperienceService::curatedSubstitutions`).
* **Problem solved:** When gym equipment is crowded or a joint feels tight mid-workout, members need a safe substitute available at their gym plus an appropriate starting weight.
* **How it works end-to-end:** SQL pulls approved `ExerciseSubstitution` candidates matching the member's `MemberEquipmentProfile`, deterministic strength ratios suggest target weight from past `WorkoutSet` / `PersonalRecord` logs, and cached AI guidance ranks options when pain/injury notes are entered.
* **Estimated Cost:** Near ₹0 (heavily cached by `(exercise_id, equipment_preset, constraint)`).

### Feature 6: Self-Learning Excel & Workout History Importer *(For Onboarding)*
* **Where it lives:** `GymMemberImportService` (Web CSV member import) & `WorkoutPortabilityService` (Strong/Hevy/CSV workout import).
* **Problem solved:** Messy legacy gym CSV headers (`"Mob No"`, `"Pkg"`, `"DOJ"`) and non-exact exercise names (`"Inc DB Bench"`) fail conservative exact matching.
* **How it works end-to-end:**
  1. Precompute embeddings once for canonical `Exercise` rows (< \$0.01 one-time).
  2. Batch only distinct unmatched exercise names or CSV header rows + 3 sample rows.
  3. Confirmed matches write permanently to `ExerciseAlias` so **the same term never triggers an AI call twice**.
* **Estimated Cost:** < ₹1 per gym onboarding.

### Feature 7: Platform Admin Trust & Safety Triage *(For Super-Admin)*
* **Trainer Verification OCR Pre-Check:** Extracts issuer, certificate title, expiry, and name match on uploaded trainer certificates before human review in `IndependentTrainerVerificationService`.
* **Reported-Only Chat Safety Summary:** Summarizes the last 20 messages **only** when a `ChatSafetyAction` report is filed (never scanning every live Socket.IO message).

---

## 2. Core Cost-Control Architecture ("Rules First, Embeddings Second, Flash-Lite Last")

### Explicit Anti-Patterns (Where NOT to Use AI)
1. **Never use LLMs in `MemberRewardService`, `WorkoutProgressionService` load math, `CommissionService`, or Billing/Payroll ledgers.** All points, money, and progression rules remain 100% deterministic PHP.
2. **Never scan every live chat message in `realtime_server` or BLE ping in `atlas_smart_hub_android`.**
3. **Never allow LLM-generated raw SQL.** Always pass pre-aggregated arrays from `GymReportService`.
4. **Never pay for server-side Speech-to-Text.** Use native Flutter on-device speech recognition.
5. **Never upload raw 12MP camera images to Vision models.** Downscale client-side to max `512x512` JPEG (quality 70).

### 7-Layer Backend Guardrails (`App\Services\Ai\AiGatewayService`)
1. **Tiered Model Routing (`config/ai.php`):**
   * `fast_text` (95% of traffic): Gemini 2.5 Flash-Lite / `gpt-4o-mini` class (~\$0.075–\$0.10 / 1M input tokens, \$0.30–\$0.40 / 1M output tokens).
   * `embeddings`: `text-embedding-004` / `text-embedding-3-small`.
   * `vision_doc` (5% of traffic): Gemini 2.5 Flash with strict `max_output_tokens`.
2. **Append-Only `ai_usage_ledgers` Table:**
   * Tracks `gym_id`, `user_id`, `feature_key`, `provider`, `model`, `prompt_tokens`, `completion_tokens`, `cache_hit`, and `estimated_cost_micros` (with explicit MySQL index names `<= 64` chars).
3. **SaaS Plan Entitlements (`PlatformSubscriptionPlan::included_services`):**
   * Tie monthly gym AI quotas directly to SaaS subscription tiers so AI drives B2B plan upgrades.
4. **3-Tier Rate Limits & Circuit Breakers:**
   * Per-user daily caps + per-gym monthly token caps + global `PlatformSetting` monthly budget ceiling that gracefully falls back to deterministic UI instead of failing requests.
5. **Redis Canonical Caching + Permanent Alias Promotion:**
   * Cache normalized prompt hashes in Redis (`predis/predis`) and promote confirmed mappings to `ExerciseAlias` / `FoodCatalogItem`.
6. **ID-Only Structured JSON Outputs:**
   * Require short JSON keys and database IDs instead of prose descriptions, cutting expensive output tokens by 60–75%.
7. **Off-Peak Queue Batching:**
   * Run weekly gym digests and Sunday trainer client briefs asynchronously via Laravel Queues / Batch APIs (50% cost discount) in `Asia/Kolkata` off-peak hours.

---

## 3. Unit Economics Summary

| Scale | Monthly Active Members | Estimated Monthly AI Spend (All Features Combined) | Cost per Active Member / Month |
| :--- | ---: | ---: | ---: |
| **10 Gyms** | 2,000 members / 60 trainers | **~\$5.40 – \$15.00 (~₹460 – ₹1,300)** | **< ₹0.65 / member / mo** |
| **100 Gyms** | 20,000 members / 600 trainers | **~\$53.50 – \$140.00 (~₹4,550 – ₹12,000)** | **< ₹0.60 / member / mo** |

---

## 4. Recommended Rollout Sequence (When Ready)

1. **Phase 1 — Gateway & Owner Retention:** `AiGatewayService`, `ai_usage_ledgers`, SaaS quota middleware, SQL Churn Radar + Weekly Digest/Campaign Drafter, and Self-Learning CSV/Exercise Importers.
2. **Phase 2 — Trainer Copilot:** Catalog-grounded Diet & Workout Plan Generator + Progression Stall Client Briefs (`flutter_trainer_app` + Web).
3. **Phase 3 — WhatsApp AI Receptionist:** Inbound WhatsApp FAQ & Trial Closer (`ProcessWhatsAppWebhook` -> `TrialRequest` / `GymSelfEnrollmentLink`) with human handoff.
4. **Phase 4 — Member Daily Companion & Admin Trust:** On-device voice/text Indian meal deviation logger, smart mid-workout exercise swap, trainer certificate OCR pre-check, and reported-chat triage.
