# Changelog

All notable changes to **erwache** are documented in this file.

## [1.0.0] - 2026-10-10

### Added
- **`erwache` CLI (`bin/erwache`):** Lightweight bash controller for macOS `pmset` anti-sleep and `caffeinate -disu`, with `normal` and `max` modes, optional duration timers (`s`, `m`, `h`, or bare minutes), `--status`, `--restore`, and crash-safe state snapshotting under `~/.local/state/erwache/state.json`.
- **Smart Lid Dimming Sentinel (`src/erwache-lid-sentinel.swift`):** 100 Hz Swift helper using IOKit HID Lid Angle Sensor (`0x05AC:0x8104`), `AppleClamshellState`, `DisplayServices`, and `CoreBrightness` to smoothly dim display and keyboard backlight between `45°` and `5°` without disconnecting the display or GPU.
- **Passive Baseline Tracking:** Detects manual F1/F2 brightness changes while open and restores the updated level on exit or lid reopen.
- **Installer & CI:** Added `install.sh` and macOS GitHub Actions syntax/build checks.
