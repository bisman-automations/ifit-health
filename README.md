<p align="center">
  <img src="iFITHealth/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="Treadmill Healthlink" width="128">
</p>

# Treadmill Healthlink

[![CI](https://github.com/bisman-automations/ifit-health/actions/workflows/ci.yml/badge.svg)](https://github.com/bisman-automations/ifit-health/actions/workflows/ci.yml)
[![License](https://img.shields.io/github/license/bisman-automations/ifit-health)](LICENSE)

An iPhone and Apple Watch app (**TreadLink** on the home screen) that saves workouts from iFIT treadmills
(ProForm, NordicTrack, Freemotion) to Apple Health, in two ways:

- **Import:** workouts the [iFIT Treadmill](https://github.com/bisman-automations/ha-ifit)
  Home Assistant integration recorded are copied to Apple Health, with
  distance, speed, elevation gain and estimated calories. No need to have
  the phone with you on the treadmill.
- **Live:** start a workout in the app and the iPhone connects to the
  treadmill over Bluetooth. With an Apple Watch, the workout runs on the
  watch, so you also get heart rate, calories measured by the watch, and
  your rings. Home Assistant lets go of the treadmill for the duration and
  takes it back afterwards.

Like the integration, the app is **read-only**: it never changes the
treadmill's speed or incline, and never starts or stops the belt.

## Requirements

- iPhone with iOS 18 or newer; Apple Watch with watchOS 11 or newer (optional).
- For importing, and for live workouts to coexist with Home Assistant: the
  [iFIT Treadmill](https://github.com/bisman-automations/ha-ifit) integration
  0.1.0 or newer, and a long-lived access token.
- Xcode 16 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen) to build.

## Building

```sh
brew install xcodegen
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set your team ID
xcodegen generate
open iFITHealth.xcodeproj
```

Run the **iFITHealth** scheme on your iPhone; the watch app is embedded and
installs on the paired Apple Watch. HealthKit needs a real device for live
workouts on the watch.

## Setup

1. **Settings → Home Assistant:** your Home Assistant address (for example
   `http://homeassistant.local:8123`) and a long-lived access token (your
   Home Assistant profile → Security → Long-lived access tokens). Use
   **Test connection** to check it.
2. Allow access to Health when asked.
3. **Treadmill model:** leave it on *From Home Assistant* to use the model
   chosen in the integration, or pick one for live workouts without Home
   Assistant.

## Using it

### Import

**Workouts → Import from Home Assistant** saves every workout the
integration recorded that isn't in Apple Health yet. iOS also runs the
import in the background now and then. To make it predictable, add a
Shortcuts automation (for example every evening) that runs **Import
Treadmill Workouts**.

Workout type is a walk below 6.5 km/h on average and a run above.
Calories are estimated from speed, incline and your weight in Health (the
ACSM treadmill equations); without a weight in Health, no calories are added.

### Live

Switch the treadmill on, choose **Walk** or **Run**, and tap **Start**. The
app turns off the integration's **Hold connection** switch, connects to
the treadmill and starts the workout on your Apple Watch (or on the iPhone
if there's no watch, or **Use Apple Watch** is off). Tap **End** on the
phone or the watch to save it. Home Assistant reconnects afterwards.

A workout Home Assistant recorded during that time is not imported again.

## How it works

- `Packages/IFitKit`: the iFIT Bluetooth protocol in Swift: 60 treadmill
  profiles and the telemetry parser, generated from and tested against
  [ifit-ble](https://github.com/bisman-automations/python-ifit-ble)
  (`tools/emit_swift.py` there), plus a CoreBluetooth client.
- `iFITHealth/`: the iPhone app. `HomeAssistantClient` calls the
  integration's `ifit.get_sessions` action and its Hold connection switch.
- `iFITHealthWatch/`: the watch app. The phone starts it with
  `HKHealthStore.startWatchApp`; the watch's workout session is mirrored to
  the phone, which sends it the treadmill's distance.
- `Shared/`: code both apps use (messages between them, Health types,
  calorie estimate).

Every workout the app saves has the metadata key `IFitHealth` (`live` or
`imported`), which is how imports skip time a live workout covers.

## License

[GPL-3.0-or-later](LICENSE): the protocol data comes from
[qdomyos-zwift](https://github.com/cagnulein/qdomyos-zwift) by Roberto
Viola, which is GPL-3.0. ProForm, NordicTrack, Freemotion and iFIT are
trademarks of iFIT Inc.; this project is not affiliated with or endorsed by
them. Apple Health, Apple Watch and HealthKit are trademarks of Apple Inc.
