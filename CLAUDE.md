# Treadmill Healthlink: notes for Claude and other coding agents

iOS + watchOS app (repo treadmill-healthlink, bundle IDs below; SwiftUI, HealthKit)
that saves treadmill workouts to Apple Health: imported from the Treadmill
Mgmt Home Assistant integration (bisman-automations/ha-treadmill-mgmt), or
recorded live from the treadmill's speed (Home Assistant's WebSocket API;
the treadmill reaches Home Assistant through the TreadLink Console app,
bisman-automations/treadlink-console), on the Apple Watch when one is paired. Not a Home Assistant
integration, so the org's integration standards check doesn't apply; the
release and commit rules below still do.

## Layout

- `project.yml`: XcodeGen spec (source of truth; the .xcodeproj, generated
  Info.plists and entitlements are not committed). Bundle IDs
  `com.bismanautomations.treadmillhealthlink` and `.watchkitapp`.
- `TreadmillHealthlink/`: iPhone app. `LiveWorkoutController` (live workouts: a feed
  from Home Assistant, distance from speed every second, watch
  mirroring or a local HKWorkoutBuilder), `Importer` + `HealthStore`
  (import), `HomeAssistantClient`, `Settings` (sign-in tokens or a
  long-lived token, in the Keychain), `HomeAssistantAuth` (Home
  Assistant's OAuth login; client ID is the GitHub Pages page
  `docs/index.html`, which must keep its `redirect_uri` link to
  `treadlink://auth-callback`), `HomeAssistantDiscovery` (Bonjour).
- `TreadmillHealthlinkWidgets/`: widget extension (`com.bismanautomations.treadmillhealthlink.widgets`):
  the Treadmill this week widget and the live workout's Live Activity.
- `AppShared/`: code the app and the widget extension share
  (`TreadmillActivityAttributes`, `WeeklySummary` in the App Group
  `group.com.bismanautomations.treadmillhealthlink`). Not compiled for the watch.
- `TreadmillHealthlinkWatch/`: watch app. `WorkoutManager` runs the HKWorkoutSession
  started by the phone, with distance collection off (the treadmill's
  distance arrives from the phone as `LiveMessage.telemetry`).
- `Shared/`: compiled into both apps.

## Checks

- `xcodegen generate` then build the TreadmillHealthlink scheme (CI does both on macOS).
- Nothing here can be compiled on Linux; CI is the compile check.

## Conventions

- Read-only: never send anything to the treadmill or TreadLink Console.
- Demo mode (`AppSettings.isDemo`, `DemoData`) must never write to
  HealthKit: Apple requires Health to hold real data only. Launch
  arguments `-demoMode YES -initialTab live|workouts|settings
  -demoStartLive YES` drive `screenshots.yml`.
- `docs/privacy.html` is the App Store privacy policy; keep it in step
  with what the app actually does with data.
- Home Assistant states are in the user's units: convert the Speed sensor
  with its `unit_of_measurement` (`LiveWorkoutController.kph`).
- The `treadmill_mgmt.get_sessions` response shape is a contract with ha-treadmill-mgmt
  (`HATreadmill`, `HASession` decode it with snake_case conversion).
- Every saved workout carries `HealthTypes.appMetadataKey` ("live" or
  "imported") and a sync identifier (`HealthMetadata` prefixes).
- Swift 5 language mode for now.
- Never commit signing details: the team goes in `Config/Local.xcconfig`.

## Releases and commits

- Version: `MARKETING_VERSION` in `project.yml`, with a matching
  `## [X.Y.Z] - YYYY-MM-DD` section in `CHANGELOG.md` in the same
  `Release X.Y.Z` commit. GitHub release notes are just that section plus a
  Full Changelog link. `draft-release.yml` keeps the draft up to date on
  every push to `main`; publishing it runs `testflight.yml`, which archives
  and uploads to App Store Connect (API key secrets, cloud signing, build
  number from the run number). Never commit keys, certificates or profiles.
- Author commits as `Donavan Becker <donavan.becker@icloud.com>`; credit an
  AI assistant only with a `Co-Authored-By:` trailer.
- Ask Donavan before every push; never force-push, rewrite history, or
  create, move or publish tags and releases.
