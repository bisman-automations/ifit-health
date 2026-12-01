# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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

[0.1.1]: https://github.com/bisman-automations/ifit-health/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/bisman-automations/ifit-health/releases/tag/v0.1.0
