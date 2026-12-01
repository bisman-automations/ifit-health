<p align="center">
  <img src="iFITHealth/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="Treadmill Healthlink" width="128">
</p>

# Treadmill Healthlink

[![CI](https://github.com/bisman-automations/ifit-health/actions/workflows/ci.yml/badge.svg)](https://github.com/bisman-automations/ifit-health/actions/workflows/ci.yml)
[![License](https://img.shields.io/github/license/bisman-automations/ifit-health)](LICENSE)

An iPhone and Apple Watch app (**TreadLink** on the home screen) that saves
workouts from iFIT touchscreen treadmills (ProForm, NordicTrack) to Apple
Health, in two ways:

- **Import:** workouts the [iFIT Treadmill](https://github.com/bisman-automations/ha-ifit)
  Home Assistant integration recorded are copied to Apple Health, with
  distance, speed, elevation gain and estimated calories. No need to have
  the phone with you on the treadmill.
- **Live:** start a workout in the app and it follows the treadmill's speed
  and incline, from Home Assistant or straight from the treadmill over
  Wi-Fi. With an Apple Watch, the workout runs on the watch, so you also get
  heart rate, calories measured by the watch, and your rings.

The treadmill's data comes from
[QZ Companion](https://github.com/cagnulein/QZCompanionNordictrackTreadmill)
running on its console, which broadcasts iFIT's live values on your
network. The app only listens: it never changes the treadmill's speed or
incline, and never starts or stops the belt.

## Requirements

- iPhone with iOS 18 or newer; Apple Watch with watchOS 11 or newer (optional).
- QZ Companion on the treadmill's console (see the
  [iFIT Treadmill README](https://github.com/bisman-automations/ha-ifit#setup)).
- For importing, and for live data from Home Assistant: the iFIT Treadmill
  integration 1.0.0 or newer, and a long-lived access token.
- Xcode 16 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen) to build.

## Building

```sh
brew install xcodegen
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set your team ID
xcodegen generate
open iFITHealth.xcodeproj
```

Run the **iFITHealth** scheme on your iPhone; the watch app is embedded and
installs on the paired Apple Watch.

### Live data straight from the treadmill (optional)

Receiving the console's UDP broadcasts on an iPhone needs Apple's
**multicast networking entitlement**. Request it for the App ID at
<https://developer.apple.com/contact/request/networking-multicast>. Once
Apple grants it, add `com.apple.developer.networking.multicast: true` to the
iPhone target's entitlements in `project.yml` (there is a comment where it
goes) and regenerate. Until then, use Home Assistant as the live data source.

## Setup

1. **Settings → Home Assistant:** your Home Assistant address (for example
   `http://homeassistant.local:8123`) and a long-lived access token (your
   Home Assistant profile → Security → Long-lived access tokens). Use
   **Test connection** to check it.
2. Allow access to Health when asked.
3. **Settings → Live data from:** *Home Assistant* (works anywhere Home
   Assistant does) or *Treadmill Wi-Fi* (needs the entitlement above, and
   the iPhone on the treadmill's network).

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
off). Distance is worked out from the belt speed every second. Tap **End**
on the phone or the watch to save it.

A workout Home Assistant recorded during that time is not imported again.

## How it works

- `Packages/IFitKit`: parses QZ Companion's broadcast lines and listens for
  them over UDP. The parser is tested against
  [ifit-console](https://github.com/bisman-automations/python-ifit-console)
  (`tools/emit_vectors.py` there).
- `iFITHealth/`: the iPhone app. `HomeAssistantClient` calls the
  integration's `ifit.get_sessions` action and follows its entities over
  Home Assistant's WebSocket API.
- `iFITHealthWatch/`: the watch app. The phone starts it with
  `HKHealthStore.startWatchApp`; the watch's workout session is mirrored to
  the phone, which sends it the treadmill's distance.
- `Shared/`: code both apps use (messages between them, Health types,
  calorie estimate).

Every workout the app saves has the metadata key `IFitHealth` (`live` or
`imported`), which is how imports skip time a live workout covers.

## License

[GPL-3.0-or-later](LICENSE). Not affiliated with or endorsed by the QZ
project. ProForm, NordicTrack, Freemotion and iFIT are
trademarks of iFIT Inc.; this project is not affiliated with or endorsed by
them. Apple Health, Apple Watch and HealthKit are trademarks of Apple Inc.
