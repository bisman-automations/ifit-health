# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1] - 2026-12-01

### Fixed

- The app, Apple Watch, Live Activity and widgets now show speed, distance and climb in one unit system for your region: mph, miles and feet in the US, km/h, kilometres and metres elsewhere. Before, the live screen could show km/h next to feet, and a short distance switched to feet.
- The screenshot workflow now makes iPhone screenshots at the size App Store Connect asks for.

## [1.0.0] - 2026-12-01

First App Store release.

### Added

- Demo mode: **Try the demo** in Settings shows a sample treadmill and workouts and a simulated live workout, for trying the app without Home Assistant. Nothing from it is saved to Apple Health.
- Privacy policy and support pages (GitHub Pages), and a workflow that makes the App Store screenshots from demo mode.

## [0.4.0] - 2026-12-01

### Added

- Easier setup: the app finds Home Assistant on your network, and **Sign in with Home Assistant** opens your own Home Assistant's login page, like the Home Assistant Companion app. No access token to create or paste; the app renews its login by itself, and **Sign out** ends it in Home Assistant too. A long-lived access token still works under "Use an access token instead".

## [0.3.0] - 2026-12-01

### Changed

- Works with the renamed **Treadmill Mgmt** Home Assistant integration (3.0.0 or newer), through its `treadmill_mgmt.get_sessions` action.
- New app identity: the repository is now `treadmill-healthlink` and the app ships under new bundle IDs (`com.bismanautomations.treadmillhealthlink`, with `.watchkitapp` and `.widgets`) and App Group, as a new App Store Connect app. Install it fresh from TestFlight and enter your Home Assistant address and token again. Workouts already in Apple Health stay there.
- The project, targets and folders are named TreadmillHealthlink, and the text no longer names a treadmill brand.

## [0.2.0] - 2026-12-01

### Added

- Live Activity during live workouts: distance, speed, incline, heart rate and elapsed time on the Lock Screen and in the Dynamic Island.
- Treadmill this week widget (Home Screen and Lock Screen): distance, workouts and time on the treadmill this week, updated after every sync.

## [0.1.3] - 2026-12-01

### Changed

- Built with Xcode 27 and the iOS 27 SDK, which App Store Connect requires for uploads from April 2027.

## [0.1.2] - 2026-12-01

### Fixed

- The app and watch app now carry their real version and build number, rather than 1.0 (1).
- The Import Treadmill Workouts shortcut's description no longer names Apple Health, which App Store Connect rejects in App Intent metadata.

## [0.1.1] - 2026-12-01

### Fixed

- Xcode warnings in the Home Assistant client and the Workouts list.

### Changed

- Each workout in the Workouts list shows which treadmill recorded it, and VoiceOver reads each workout as one item.

## [0.1.0] - 2026-12-01

### Added

- Sync: saves every workout recorded by the iFIT Treadmill Home Assistant integration (2.0.0 or newer, with the TreadLink Console app on the treadmill) that isn't in Apple Health yet, oldest first, with distance, speed, elevation gain and estimated calories. Runs when the app opens, from the Workouts tab, in the background, and with the Import Treadmill Workouts shortcut.
- Live workouts that follow the treadmill's speed and incline through Home Assistant, in whichever unit its Speed sensor uses, recorded on the Apple Watch for heart rate and calories when one is paired.
- Workouts covered by a live workout are not imported again.

[1.0.1]: https://github.com/bisman-automations/treadmill-healthlink/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/bisman-automations/treadmill-healthlink/compare/v0.4.0...v1.0.0
[0.4.0]: https://github.com/bisman-automations/treadmill-healthlink/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/bisman-automations/treadmill-healthlink/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/bisman-automations/treadmill-healthlink/compare/v0.1.3...v0.2.0
[0.1.3]: https://github.com/bisman-automations/treadmill-healthlink/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/bisman-automations/treadmill-healthlink/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/bisman-automations/treadmill-healthlink/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/bisman-automations/treadmill-healthlink/releases/tag/v0.1.0
