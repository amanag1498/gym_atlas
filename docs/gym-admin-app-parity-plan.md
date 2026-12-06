# Gym Admin Web Panel vs. `flutter_admin_app` — End-to-End Parity Audit & Implementation Plan

Status (4 December 2026): **All Backend, Mobile UI/UX, Runtime Shell, Privacy & Deletion, Media Upload, Dashboard & Reports Trend Charts, Release Signing, Store Asset, and Native APK Build tasks are implemented and verified end-to-end.**
- **Backend (`backend_laravel`):** 205 `/api/gym/*` routes registered and verified; `GymAdminApiParityTest` (`9/9` tests, `299` assertions) and full PHPUnit suite (`600/600` tests, `5,648` assertions) pass with zero failures.
- **Mobile (`flutter_admin_app` & `gym_flutter_core`):** `flutter analyze` reports `No issues found!`, `flutter test` passes (`15/15` Admin tests + `44/44` `gym_flutter_core` tests on a `360x800` phone viewport), and `flutter build apk --debug` builds `app-debug.apk` cleanly.
- **Cross-App Runtime, Privacy, Media, Charts & Store Readiness:** Shared `BrandedStartupSplash` / `BrandedStartupLoader(audience: 'Admin')` / `AppRuntimeGate(audience: 'Admin')`, `AtlasIcons` (`TablerIcons`), `PrivacyConsentDialog` & `PrivacyRequestsDialog` (data export & account deletion), `DisposableControllerScope` across all modal bottom sheets/dialogs, multipart photo uploads (`GymMediaManager`, `BranchMediaManager`, `AdminProfilePhotoField`, event cover uploads), sample CSV export in Member CSV Import, interactive `MetricTrendChart`s on both Dashboard and Reports, Android `key.properties` release signing config (`android/key.properties.example`), iOS camera/photo usage descriptions, and Play Store / App Store listing assets (`play_store_assets/admin/`, `app_store_assets/admin/`) are complete.

### New & Major Upgraded Admin App Files
- `lib/features/admin/compensation_workspace.dart`: Salary & Commission workspace, `CommissionAllocationsEditor`, and the Edit Commissions sheet.
- `lib/features/admin/self_enrollment_workspace.dart`: Self-Enrollment QR links, posters, rotation, and submissions.
- `lib/features/admin/member_import_sheet.dart`: CSV member import preview and confirm.
- `lib/features/admin/attendance_corrections_sheet.dart`: Attendance correction requests, approvals, and rejections.
- `lib/features/admin/gym_media_manager.dart`: `AdminPhotoPicker`, `GymMediaManager`, `BranchMediaManager`, and `AdminProfilePhotoField`.
- `lib/features/admin/admin_shell_screen.dart`, `gym_rewards_workspace.dart`, `diet_plans_workspace.dart`, `gym_operations_workspace.dart`, `communications_workspace.dart`: Full API contract alignment, 30-day trend charts, date/time pickers, and 360px narrow-phone responsive layouts.

### Remaining Manual Release Steps (External / Device Only)
- Supply production Android keystore credentials in `flutter_admin_app/android/key.properties` (never committed to git) before building a production Play Store AAB.
- Capture real-device store screenshots during physical-device QA before Play Console / App Store Connect submission.

---
## 1. Executive Summary

Every route, controller action, form field, filter, and export in the Laravel Web Gym Panel (`routes/web.php` + `App\Http\Controllers\Web\Gym\*` + `Web\CommunicationController`) was cross-checked line-by-line against `/api/gym/*` (`routes/api.php`) and `flutter_admin_app` (`lib/features/admin/*`).

### Key Findings Grouped by Category

1. **4 Entirely Missing Functional Modules (0% in `/api/gym/*` & `flutter_admin_app`):**
   - **Salary, Commissions & Payroll (`CompensationController`):** Fixed monthly salary profiles, membership PT/sales commission split allocations, commission earnings ledger, monthly payroll statement generation, and statement payouts linked to the Finance Ledger.
   - **Self-Enrollment QR Links & Submissions (`SelfEnrollmentController`):** Gym/branch public enrollment links, enable/disable toggle, token rotation, inline QR & downloadable poster SVG, and recent self-enrollment submissions feed.
   - **CSV Member Bulk Import & Directory CSV Export (`MemberController`):** Previewing messy/standard member CSVs (`GymMemberImportService`), confirming bulk member + membership creation, and exporting filtered member rosters.
   - **Attendance Corrections, Manual Checkout, Live Occupancy & Biometric Event Resolution:** Submitting/approving/rejecting `AttendanceCorrectionRequest` items, checking out open visits, viewing live members currently inside the gym, and mapping unmatched `BiometricDeviceEvent` scans to members.

2. **2 Live 500 Server Crashes in Existing `/api/gym/*` Routes:**
   - `DELETE /api/gym/staff/{staff}` calls missing `Api\Gym\Admin\StaffController@destroy` (`BadMethodCallException`).
   - `GET /api/gym/payments/ledger-entries` eager-loads non-existent `createdBy` relation instead of `creator` (`RelationNotFoundException`).

3. **Silent Data-Loss & Validation Bugs in `/api/gym/*`:**
   - `Api\Gym\Billing\MemberMembershipController` validates `commissions[]` via `StoreMemberMembershipRequest` but **never calls `CommissionService::configure()`**, silently dropping commission allocations.
   - `POST /api/gym/member-memberships/{id}/renew` silently drops `initial_payment_mode`, `paid_at`, `external_reference`, `payment_notes`, and `allow_overpayment`.
   - `PUT /api/gym/branches/{branch}` does not pass `$request` into `BranchManagementService::update()`, skipping branch photo management and reward schedule audit hooks.
   - `Api\Gym\Admin\StaffController` drops `phone`, `avatar`, `status`, and `defaultCustomPermissions()` on staff create/update.
   - `Api\Gym\Admin\MemberController` drops `biometric_identifier` and `biometric_enabled` in `normalizedPayload()`.
   - `PUT /api/gym/rewards/branches/{branch}/weekly-off` rejects empty `weekly_off: []` (7-day open branch) with HTTP 422.

4. **Missing Sub-Features & UI Bugs Inside Existing `flutter_admin_app` Workspaces:**
   - **Global Gym & Branch Scope Switcher:** `GET /api/gym/context` exists in `AdminRepository` but was never wired; `ApiClient` did not send `X-Gym-Id` / `X-Branch-Id` scope headers.
   - **Master Catalogs (`Facilities` & `Cities`):** Gym Profile & Branch forms only listed facilities *already attached* to the gym (`gym['facilities']`), making it impossible to add new facilities from the app.
   - **Member Rewards Parity:** App lacked the **Gym Top-10 Leaderboard**, **Referral Conversions table**, **Full Gym Points Activity Ledger**, and **Rewards Summary KPIs** present on the Web Rewards page.
   - **Reports Parity:** API & App lacked the **Inactive Members** and **Branch Comparison** report tabs and `filter_options`.
   - **Diet Plans Parity:** `DietPlansWorkspace` did not wire `/api/gym/food-catalog` search into `DietPlanMealsEditor`, hid the branch filter for single-gym multi-branch owners, lacked `status` filtering, and restricted assignment to a single member instead of `member_ids[]`.
   - **Events Parity:** `GymOperationsWorkspace` hardcoded `price_amount = 0` even for `pay_at_venue` events, hardcoded `app_visibility = 'hosting_gym'`, lacked trainer `host_user_id` selection, and lacked public event link / QR poster sharing.
   - **WhatsApp Communications Parity:** Campaigns hardcoded `audience_type = 'gym'` (missing branch / selected-members targeting), Inbox capped conversations at 10, and Inbox template replies sent empty `template_parameters`.
   - **Eligible User Lookup & Member 360° Workouts:** Creating existing-user Members/Trainers/Staff required typing a raw numeric `existing_user_id` instead of email/phone lookup; Member 360° Detail lacked real `workout_summary` & `recent_workout_sessions`.
   - **Navigation & Calculation Bugs:** Dashboard *"Pending trial requests"* CTA opened `Announcements`; onboarding step jumps used stale hardcoded indices; Assign Membership subtracted percentage discounts as flat rupees; `Finance Ledger` lacked filters/summary; `gym_staff` permission checks missed newer dot-permissions and blocked `Dues`.

---

## 2. Complete Module-by-Module Cross-Check & Target Specification

### Phase A — Backend API Parity & Bug Fixes (`backend_laravel`)

#### A1. Compensation, Commissions & Payroll (`Api\Gym\Billing\CompensationController` — NEW)
* `GET /api/gym/compensation` — Query params: `month` (`YYYY-MM`), `branch_id`. Returns `overview` KPIs, `profiles` (`CompensationProfile`), `statements` (`PayrollStatement`), `earnings` (`CommissionEarning`), and `team_members` (`CompensationTeamService::eligibleRecipients`).
* `POST /api/gym/compensation/profiles` — Upserts trainer/staff `CompensationProfile` (`user_id`, `branch_id`, `worker_type`, `monthly_salary`, `payout_day`, `effective_from`, `effective_until`, `is_active`).
* `POST /api/gym/compensation/generate` — Generates/refreshes draft monthly `PayrollStatement` records (`month`).
* `GET /api/gym/compensation/statements/{statement}` — Returns statement detail, `payments` (with linked `ledgerEntry`), and `earnings` breakdown.
* `POST /api/gym/compensation/statements/{statement}/pay` — Records full/partial payout (`amount`, `payment_mode`, `reference`, `paid_at`, `notes`) and posts linked `payroll` outflow to `GymLedgerEntry`.
* `GET /api/gym/compensation/recipients` — Lists eligible trainer/staff commission recipients for membership forms.
* `PUT /api/gym/member-memberships/{memberMembership}/commissions` — Updates commission allocations (`commissions[]`) on an existing membership.
* **Fix `Api\Gym\Billing\MemberMembershipController`:**
  - Call `CommissionService::configure()` inside `createMembershipFromPayload()`.
  - Include `commissionAllocations.recipient` and `branch` on `show()`.
  - Forward `initial_payment_mode`, `paid_at`, `external_reference`, `payment_notes`, and `allow_overpayment` in `renew()`.

#### A2. Finance Ledger & Payments Fixes (`Api\Gym\Billing\PaymentController`)
* Fix `createdBy` -> `creator` 500 crash in `ledgerEntries()`.
* Support filters on `GET /api/gym/payments/ledger-entries`: `branch_id`, `search` / `ledger_search`, `direction` / `ledger_direction`, `status` / `ledger_status`, `entry_type` / `ledger_entry_type`, `start_date`, `end_date`, plus return `summary` (`inflow`, `outflow`, `net`) inside `meta`.
* Add `GET /api/gym/payments/ledger-entries/export` CSV stream.

#### A3. Self-Enrollment QR (`Api\Gym\Admin\SelfEnrollmentController` — NEW)
* `GET /api/gym/self-enrollment` — Ensures default gym/branch `GymSelfEnrollmentLink` records exist (`GymSelfEnrollmentService`), returns `links` (with `public_url`, `qr_svg_url`, `poster_svg_url`, `branch`, `submissions_count`) and recent 30 `submissions`.
* `POST /api/gym/self-enrollment/{link}/toggle` — Enables/disables link + writes audit log.
* `POST /api/gym/self-enrollment/{link}/rotate` — Rotates link token + writes audit log.
* `GET /api/gym/self-enrollment/{link}/qr.svg` — Returns inline QR SVG or branded downloadable poster SVG (`?download=1`).

#### A4. Master Catalogs, Gym Profile & Branches (`Api\Gym\Admin\GymCatalogController` — NEW, `BranchController`, `GymProfileController`)
* `GET /api/gym/facilities` — Active platform `Facility` catalog for Gym Profile & Branch editors.
* `GET /api/gym/cities` — Active `City` catalog.
* Fix `Api\Gym\Admin\BranchController@update` to pass `$request` and support `gallery_images[]` / `remove_photo_indexes[]` in `StoreBranchRequest` / `UpdateBranchRequest`.
* Expose `women_friendly` and `women_only` in `UpdateGymProfileRequest` & `GymResource`.

#### A5. Staff, Trainers & Members Parity (`StaffController`, `TrainerController`, `MemberController`)
* **Staff:** Implement `Api\Gym\Admin\StaffController@destroy`, fix `normalizedPayload()` (`phone`, `avatar`, `status`, `defaultCustomPermissions`), and add `GET /api/gym/staff/eligible-users?q=...`.
* **Trainers:** Add `GET /api/gym/trainers/eligible-users?q=...` and enrich `GET /api/gym/trainers/{trainer}` with `performance_snapshot` (`monthly_attendance_count`, `members_with_attendance`, `recent_activity_count`) and `activity_timeline`.
* **Members:**
  - Fix `normalizedPayload()` to preserve `biometric_identifier`, `biometric_enabled`, and `profile_photo` + validate commission recipients scope.
  - Add `GET /api/gym/members/eligible-users?q=...`.
  - Add `POST /api/gym/members/import/preview` (supports uploaded `members_csv` file or `csv_text` string) and `POST /api/gym/members/import` (`preview_token` or `rows` confirmation via `GymMemberImportService`).
  - Add `GET /api/gym/members/export` CSV export for filtered member directory.
  - Enrich `GET /api/gym/members/{member}` with `workout_summary` and `recent_workout_sessions`.

#### A6. Attendance, Corrections & Biometric Event Resolution (`AttendanceController`, `BiometricDeviceController`)
* Enrich `GET /api/gym/attendance/today` `meta` with `current_presence` (active open visits in gym) and `pending_corrections_count`.
* Add `POST /api/gym/attendance/{attendanceLog}/checkout` for manual visit checkout.
* Add `GET /api/gym/attendance/corrections`, `POST /api/gym/attendance/corrections`, `POST /api/gym/attendance/corrections/{correction}/approve`, and `POST /api/gym/attendance/corrections/{correction}/reject` using `AttendanceCorrectionService`.
* Enrich `GET /api/gym/biometric-devices` with `recent_events` and `device_instructions`, and add `POST /api/gym/biometric-events/{event}/resolve` (`member_id`).

#### A7. Rewards, Reports, Diet Plans, Events & Communications Parity
* **Rewards (`Api\Gym\Admin\GymRewardController`):**
  - Enrich `GET /api/gym/rewards/overview` with `launch_at`, `summary` (`active_members`, `gym_points`, `owner_awards`, `referrals`), `leaderboard` (rolling 30-day Top 10), `conversions` (recent gym referral conversions), and paginated `GET /api/gym/rewards/ledger` (all gym point events).
  - Fix `PUT /api/gym/rewards/branches/{branch}/weekly-off` validation (`present|array` instead of `required|array` so `[]` succeeds).
* **Reports (`Api\Gym\Admin\ReportController`):**
  - Add `GET /api/gym/reports/inactive-members` and `GET /api/gym/reports/branch-comparison`, honor `?report=` on `index`, and include `filter_options` (`branches`, `trainers`, `plans`, `statuses`) in report responses.
* **Diet Plans (`Api\Gym\Admin\DietPlanController`):**
  - Support `?status=` filter on `GET /api/gym/diet-plans`.
* **Events (`Api\Gym\Admin\EventController`):**
  - Include `summary` and active `hosts` (gym trainers) in `GET /api/gym/events` `meta`, add `GET /api/gym/events/{event}`, and add `GET /api/gym/events/{event}/qr.svg` (`?download=1` poster support).
* **Communications & Reminders (`WhatsAppInboxController`, `ReminderController`):**
  - Support placeholder string array `template_parameters` resolution via `WhatsAppTemplateParameterService` in `WhatsAppInboxController@reply` (alongside raw Meta components).
  - Add `status` & `type` filters + `summary` counts & eager-loads (`user`, `branch`, `membership.membershipPlan`) to `GET /api/gym/scheduled-reminders`.

---

### Phase B — `flutter_admin_app` Modular Workspaces & End-to-End Parity

1. **Global Gym & Branch Context Switcher (`api_client.dart` + `admin_shell_screen.dart`):**
   - Load `GET /gym/context`, persist selected `gym_id` & optional `branch_id`, attach `X-Gym-Id` and `X-Branch-Id` headers on `ApiClient`, and show a clean Gym / Branch selector pill in the header so switching gyms/branches refreshes the active workspace immediately.
2. **New `Salary & Commission` Workspace (`lib/features/admin/compensation_workspace.dart`):**
   - Overview KPI cards, Month & Branch filters, **Salary Profiles** tab (create/edit trainer & staff fixed salary profiles), **Payroll Statements** tab (`Generate Month`, view statement breakdown, `Record Payout` modal), and **Commission Earnings** tab.
   - Reusable `CommissionAllocationsEditor` integrated into **Assign Membership** and **Membership Detail** (`Edit Commissions`).
3. **New `Self-Enrollment QR` Workspace (`lib/features/admin/self_enrollment_workspace.dart`):**
   - Lists Gym & Branch enrollment links, toggle active/inactive, rotate token with confirmation, copy public enrollment URL, download/share branded QR poster SVG via `share_plus`, and inspect recent member self-enrollment submissions.
4. **Attendance & Biometric Parity (`lib/features/admin/attendance_corrections_sheet.dart` + `admin_shell_screen.dart` + `gym_operations_workspace.dart`):**
   - Add **Live In-Gym Occupancy** + `Check out` button on open check-ins, **Correction Requests** tab in Attendance Control Room (create, approve, reject with notes), `smart_hub` method filter, and **Unmatched Biometric Events** resolution in Biometric Devices.
5. **Members, Trainers & Staff Parity (`lib/features/admin/member_import_sheet.dart` + `admin_shell_screen.dart`):**
   - **CSV Member Bulk Import** modal (paste CSV or pick `.csv` file -> preview ready/duplicate/error rows -> confirm import) + **Export Members CSV** button.
   - **Eligible User Email/Phone Lookup** when adding existing Member/Trainer/Staff (replacing raw numeric `existing_user_id`), clear Invitation badges/copy for Member & Trainer creation, `Delete Trainer` action, real **Member 360° Workout Summary & Recent Sessions** card, and fixed Member quick-actions (`Assign Trainer`, `Audit Log` navigation, prefilled `Manual Check-in`).
6. **Rewards, Diet Plans, Events, Reports, Profile & Communications Upgrades:**
   - `gym_rewards_workspace.dart`: Add **Leaderboard**, **Referrals**, and **Points Ledger** tabs + summary KPI cards.
   - `diet_plans_workspace.dart`: Wire `/gym/food-catalog` search into `DietPlanMealsEditor`, support multi-member assignment, show Branch & Status filters for all gyms.
   - `gym_operations_workspace.dart` (Events): Add `price_amount` input when `pay_at_venue`, `app_visibility` & `host_user_id` selectors, and `Share Event QR / Link` action.
   - `communications_workspace.dart`: Add Campaign audience targeting (`All gym members`, `Branch`, `Selected members`), template parameter inputs on WhatsApp Inbox replies, and full inbox list.
   - `admin_shell_screen.dart`: Load `/gym/facilities` for Gym Profile & Branch editors, add `contact_number`, `instagram_profile`, `women_friendly`/`women_only`, and gallery photo URLs/removals to Gym Profile, add Finance Ledger filters/summary/CSV export, fix Dashboard Trial CTA, onboarding navigation, percentage discount math, and staff permission options.
