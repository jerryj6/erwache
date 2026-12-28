# Changelog

All notable changes to **erwache** are documented in this file.

## [2.1.0] - 2026-12-28

### Added
- **Lid-Transition Hooks:** Added optional `ON_LID_CLOSE_CMD` and `ON_LID_OPEN_CMD` config hooks that fire once on clamshell edge transitions (`open → closed` / `closed → open`).

## [2.0.0] - 2026-12-27

### Added
- **Adaptive Power Governor:** New default `smart` profile alongside `smart-bat`, `compute`, `eco`, `max` (maximum power savings), `boost` (unthrottled performance), and `normal`. Monitors `HIDIdleTime`, `AppleClamshellState`, AC/battery source, and CPU load to dynamically toggle `lowpowermode` without choking heavy foreground workloads.
- **Non-Destructive E-Core QoS Pinning & Slowdown:** Uses Darwin `taskpolicy -b` / `-B` to steer background daemons onto Efficiency cores (plus `renice +20` in `max` mode, keeping every process alive) and tracks touched PIDs in `pinned.pids` / `reniced.pids` so exit and `--restore` reverse every change.
- **Customizable User Config (`~/.config/erwache/config.env`):** Added `--init-config`, `--config PATH`, and [examples/config.env](examples/config.env) for tuning `ALLOWLIST`, `THROTTLE_DENYLIST`, `IDLE_THRESHOLD`, `GOVERNOR_INTERVAL`, `CPU_BOOST_THRESHOLD`, and lid hinge angles.
- **Dry-Run Preview (`--dry-run`):** Inspects current sensor state, target Low Power Mode decision, and matched background PIDs without modifying system policy.
- **Tunable Lid Sentinel CLI:** `erwache-lid-sentinel` now accepts `--open-deg`, `--closed-deg`, and `--rate` flags for custom hinge calibration.

## [1.0.0] - 2026-10-10

### Added
- **`erwache` CLI (`bin/erwache`):** Lightweight bash controller for macOS `pmset` anti-sleep and `caffeinate -disu`, with `normal` and `max` modes, optional duration timers (`s`, `m`, `h`, or bare minutes), `--status`, `--restore`, and crash-safe state snapshotting under `~/.local/state/erwache/state.json`.
- **Smart Lid Dimming Sentinel (`src/erwache-lid-sentinel.swift`):** 100 Hz Swift helper using IOKit HID Lid Angle Sensor (`0x05AC:0x8104`), `AppleClamshellState`, `DisplayServices`, and `CoreBrightness` to smoothly dim display and keyboard backlight to true zero without disconnecting the display or GPU.
- **Passive Baseline Tracking:** Detects manual F1/F2 brightness changes while open and restores the updated level on exit or lid reopen.
- **Installer & CI:** Added `install.sh` and macOS GitHub Actions syntax/build checks.
