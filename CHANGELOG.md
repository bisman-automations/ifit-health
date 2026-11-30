# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-11-30

### Added

- Import: saves workouts recorded by the iFIT Treadmill Home Assistant integration to Apple Health, with distance, speed, elevation gain and estimated calories. From the Workouts tab, in the background, or with the Import Treadmill Workouts shortcut.
- Live workouts: the iPhone connects to the treadmill over Bluetooth (Home Assistant lets go of it for the duration) and records the workout, on the Apple Watch for heart rate and calories when one is paired.
- Workouts covered by a live workout are not imported again.
- 60 treadmill models, from the same profiles as ifit-ble.

[0.1.0]: https://github.com/bisman-automations/ifit-health/releases/tag/v0.1.0
