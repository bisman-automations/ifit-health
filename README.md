<p align="center">
  <img src="TreadmillHealthlink/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="Treadmill Healthlink" width="128">
</p>

# Treadmill Healthlink

[![CI](https://github.com/bisman-automations/treadmill-healthlink/actions/workflows/ci.yml/badge.svg)](https://github.com/bisman-automations/treadmill-healthlink/actions/workflows/ci.yml)
[![License](https://img.shields.io/github/license/bisman-automations/treadmill-healthlink)](LICENSE)

An iPhone and Apple Watch app (**TreadLink** on the home screen) that saves
workouts from touchscreen treadmills to Apple Health, in two ways:

- **Import:** workouts the [Treadmill Mgmt](https://github.com/bisman-automations/ha-treadmill-mgmt)
  Home Assistant integration recorded are copied to Apple Health, with
  distance, speed, elevation gain and estimated calories. No need to have
  the phone with you on the treadmill.
- **Live:** start a workout in the app and it follows the treadmill's speed
  and incline through Home Assistant. With an Apple Watch, the workout runs on the watch, so you also get
  heart rate, calories measured by the watch, and your rings.

The treadmill's data comes from
[TreadLink Console](https://github.com/bisman-automations/treadlink-console),
an app on the treadmill's console that sends its live values to Home
Assistant. This app only reads them: it never changes the treadmill's speed
or incline, and never starts or stops the belt.

## Requirements

- iPhone with iOS 18 or newer; Apple Watch with watchOS 11 or newer (optional).
- The [Treadmill Mgmt](https://github.com/bisman-automations/ha-treadmill-mgmt)
  integration 3.0.0 or newer in Home Assistant, with TreadLink Console on
  the treadmill (see the [integration's setup](https://github.com/bisman-automations/ha-treadmill-mgmt#setup)),
  and an account on it to sign in with.
- Xcode 27 or newer (App Store Connect requires it for uploads from April 2027) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) to build.

## Building

```sh
brew install xcodegen
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set your team ID
xcodegen generate
open TreadmillHealthlink.xcodeproj
```

Run the **TreadmillHealthlink** scheme on your iPhone; the watch app is embedded and
installs on the paired Apple Watch.

## Setup

1. **Settings → Home Assistant:** tap your Home Assistant in the list (the
   app finds it on your home network), or type its address, then tap
   **Sign in with Home Assistant** and log in on your Home Assistant's own
   login page. The app then checks the connection and lists your treadmills.
2. Allow access to Health when asked.

The app keeps itself signed in. To end its access, tap **Sign out**, or
remove "Treadmill Healthlink" under Refresh tokens on your Home Assistant
profile's Security tab. If you'd rather use a long-lived access token,
open **Use an access token instead**.

Sign-in uses Home Assistant's standard login for apps: the page at
<https://bisman-automations.github.io/treadmill-healthlink/>
(`docs/index.html`) tells Home Assistant it may return the login to the
app. Your Home Assistant has to reach that page once, when you sign in.

## Using it

### Import

Every time you open the app (and from **Workouts → Sync with Apple
Health**), it compares all the workouts the integration has recorded with
what is in Apple Health, and saves the missing ones, oldest first. That
includes workouts from before you installed the app, and any you deleted
from Health. iOS also runs the sync in the background now and then; to make
it predictable, add a Shortcuts automation (for example every evening) that
runs **Import Treadmill Workouts**.

The integration keeps the last 100 workouts, so that is how far back the
first sync can reach. A workout that a live workout already covers is not
imported again.

Workout type is a walk below 6.5 km/h on average and a run above.
Calories are estimated from speed, incline and your weight in Health (the
ACSM treadmill equations); without a weight in Health, no calories are added.

### Live

Switch the treadmill on, choose **Walk** or **Run**, and tap **Start**. The
app waits for the treadmill's speed, then starts the workout on your Apple
Watch (or on the iPhone if there's no watch, or **Use Apple Watch** is
off). Distance is worked out from the belt speed every second, in
whichever unit the integration's Speed sensor uses. Tap **End**
on the phone or the watch to save it.

A workout Home Assistant recorded during that time is not imported again.

While it runs, a **Live Activity** shows distance, speed, incline, heart
rate and time on the Lock Screen and in the Dynamic Island.

### Widget

Add **Treadmill this week** to the Home Screen or Lock Screen for this
week's distance, number of workouts and time. It updates after every sync
and starts again each week.

## How it works

- `TreadmillHealthlink/`: the iPhone app. `HomeAssistantClient` calls the
  integration's `treadmill_mgmt.get_sessions` action and follows its entities over
  Home Assistant's WebSocket API.
- `TreadmillHealthlinkWatch/`: the watch app. The phone starts it with
  `HKHealthStore.startWatchApp`; the watch's workout session is mirrored to
  the phone, which sends it the treadmill's distance.
- `Shared/`: code both apps use (messages between them, Health types,
  calorie estimate).

Every workout the app saves has the metadata key `TreadmillHealthlink` (`live` or
`imported`), which is how imports skip time a live workout covers.

## Demo mode

**Settings → Try the demo** shows a sample treadmill and workouts and a
simulated live workout, for App Review and for trying the app without Home
Assistant. Nothing from demo mode is saved to Apple Health. The App Store
screenshots come from it: run **Screenshots** from the Actions tab and
download the `app-store-screenshots` artifact (6.9-inch iPhone and Apple
Watch).

The privacy policy and support pages are `docs/privacy.html` and
`docs/support.html`, served by GitHub Pages.

## Releases

1. Every push to `main` refreshes a draft GitHub release for the version
   in `project.yml` (`MARKETING_VERSION`), with that version's CHANGELOG
   section as the notes.
2. Publishing the draft runs **TestFlight**: a macOS runner archives the
   app (with the watch app), signs it with Apple's cloud signing and uploads
   it to App Store Connect. It appears in TestFlight a few minutes later.
   Build numbers are set automatically.

One-time setup:

- In App Store Connect, create the app for `com.bismanautomations.treadmillhealthlink`
  (build and run it once from Xcode first, so both bundle IDs and the
  HealthKit capability are registered).
- Create an App Store Connect API key (Users and Access → Integrations,
  App Manager role) and download the `.p8` file.
- Add these repository secrets:
  - `ASC_KEY_P8_BASE64`: `base64 -i AuthKey_<KEY ID>.p8`
  - `ASC_KEY_ID`: the key's ID
  - `ASC_ISSUER_ID`: the issuer ID shown above the keys
  - `APPLE_TEAM_ID`: your team ID

To upload a build without a new release, run **TestFlight** by hand from
the Actions tab.

## License

[GPL-3.0-or-later](LICENSE). Not affiliated with or endorsed by any
treadmill maker. Apple Health, Apple Watch and HealthKit are trademarks of Apple Inc.
