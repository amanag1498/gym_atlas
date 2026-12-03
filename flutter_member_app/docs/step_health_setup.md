# Member Step Health Setup

This repo's member app is Flutter, not React Native. The step tracker was added in the real Flutter structure:

- `lib/src/features/member/health/step_health_service.dart`
- `lib/src/features/member/services/step_sync_service.dart`

## Package install

```bash
cd /Users/amanagarwal/Desktop/gym_ecosystem/flutter_member_app
/Users/amanagarwal/Desktop/flutter/bin/flutter pub get
```

If CocoaPods needs refresh:

```bash
cd /Users/amanagarwal/Desktop/gym_ecosystem/flutter_member_app/ios
pod install
```

## AndroidManifest

Required manifest permissions for this implementation:

- `android.permission.ACTIVITY_RECOGNITION`
- `android.permission.health.READ_STEPS`
- `android.permission.health.READ_DISTANCE`
- `android.permission.health.READ_ACTIVE_CALORIES_BURNED`
- `android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND`

Health Connect package visibility was also added under `<queries>`.
The Android app now also:

- uses `FlutterFragmentActivity` for Health Connect permission flows
- sets `minSdk` to at least `26`
- exposes the Health Connect permission rationale intent
- includes `ViewPermissionUsageActivity` for the Health permissions privacy-policy flow
- falls back to the native Android step counter sensor when Health Connect is unavailable

### Android fallback behavior

If Health Connect is missing on Android, the member app now falls back to the
device step counter sensor through the app's native Android activity.

- source sent to backend: `android_sensor`
- steps come from `Sensor.TYPE_STEP_COUNTER`
- distance and calories are estimated locally from the step count

Important limitation:

- if the phone has been running since before midnight and the app has never
  captured a baseline for the current day, Android's step counter sensor cannot
  reconstruct exact today's steps from history on its own
- in that case, the first fallback read seeds today's baseline and later reads
  track the day's movement from that point onward until a more complete source
  like Health Connect is available

You should make sure the app has a privacy policy route that `MainActivity` can open if Google review requires it.

## iOS setup

`Info.plist` now includes:

- `NSHealthShareUsageDescription`
- `NSHealthUpdateUsageDescription`

You still need to enable the `HealthKit` capability in Xcode:

1. Open `ios/Runner.xcworkspace`
2. Select the `Runner` target
3. Go to `Signing & Capabilities`
4. Add `HealthKit`

`Runner.entitlements` is now included and wired into the Xcode target, but you should still open Xcode once and confirm the capability is visible under `Signing & Capabilities`.
The target also requests HealthKit Background Delivery. Refresh the provisioning profile for signed builds if the profile predates that capability.

## Runtime sync rules

- The first eligible foreground read enrolls the signed-in member in background sync. Health and fitness consent is required. Android requests Health Connect's separate background-read permission once on supported devices. Members can change that permission in Health Connect settings.
- iOS registers a HealthKit observer when the app launches and requests hourly background delivery. Android uses network-constrained WorkManager jobs with a 30-minute periodic interval. Both schedules are managed by the operating system.
- Native sync reads today's and yesterday's totals, starting from the date background sync was enabled for the current session. Android retries temporary network errors. iOS reads the totals again on the next HealthKit delivery or foreground sync.
- Foreground sync runs when Home opens or resumes. It is throttled to 15 minutes within the same day. Manual refresh bypasses the throttle.
- Signing out or withdrawing health consent removes the saved background credential and stops background sync.

## Scope

- The Android sensor fallback still runs in the foreground on devices without supported Health Connect background reads.
- Background uploads update step totals and rewards. Foreground reads also sync distance and calories.

## Device verification

1. Deploy the updated step API to the test environment, then install the matching app build on physical Android and iOS phones.
2. Sign in and grant health access. On Android, allow background access when Health Connect asks. Record the initial total and the latest sync time.
3. Send the app to the background using the Home gesture. Walk with the phone and confirm counts reach HealthKit or Health Connect. Leave the app in the background until the OS delivers an update.
4. From a separate authenticated session for the same test account, read `GET /api/member/steps/today` and `GET /api/member/rewards`. Verify steps and rewards increased before reopening the original app.
5. Repeat across midnight and after temporarily losing connectivity. Verify duplicate reads do not increase points, and sign-out or consent withdrawal stops uploads. Force-stopping the app can suspend OS background delivery until the app opens again.
