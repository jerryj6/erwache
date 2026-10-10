<div align="center">
  <h1>erwache</h1>
  <p><strong>Lightweight macOS keep-awake CLI, closed-lid anti-sleep controller, and hardware Lid Angle Sensor dimming sentinel.</strong></p>

  <p>
    <img src="https://img.shields.io/github/actions/workflow/status/jerryj6/erwache/ci.yml?style=flat-square&label=CI" alt="CI">
    <img src="https://img.shields.io/badge/macOS-Apple%20Silicon-111114?style=flat-square" alt="macOS Apple Silicon">
    <img src="https://img.shields.io/badge/Swift-IOKit-F05138?style=flat-square" alt="Swift">
    <img src="https://img.shields.io/badge/License-MIT-0F7A51?style=flat-square" alt="License: MIT">
  </p>

  <p>
    <a href="#quick-start">Quick start</a> ·
    <a href="#modes--options">Modes & options</a> ·
    <a href="#how-it-works">How it works</a> ·
    <a href="#requirements">Requirements</a> ·
    <a href="CHANGELOG.md">Changelog</a>
  </p>
</div>

## What it does

`erwache` replaces GUI keep-awake utilities with a single terminal command that saves your exact `pmset` power settings, keeps your Mac awake with the lid closed, and restores everything cleanly on `Ctrl+C`.

It pairs with `erwache-lid-sentinel`, a tiny Swift daemon that polls the MacBook **Lid Angle Sensor (LAS)** and **clamshell state** at 100 Hz so the display and keyboard backlight smoothly fade to zero as you close the lid—keeping the screen and GPU attached while cutting heat and power draw.

| Feature | Details |
| --- | --- |
| **Normal mode** | Runs `pmset -a disablesleep 1 sleep 0 displaysleep 0` and `caffeinate -disu`. |
| **Max mode** | Adds `disksleep 0` and `lowpowermode 0` for full sustained CPU/GPU throughput. |
| **Smart lid dimming** | Reads HID Lid Angle Sensor (`0x05AC:0x8104`, usage `0x0020:0x008A`). Untouched above `45°`, linear analog fade down to `0.0` at `5°`, smooth restore on reopen. |
| **Safe restore** | Snapshots battery and AC `pmset` values to `~/.local/state/erwache/state.json` before applying changes, cleans up on `SIGINT`/`SIGTERM`/`SIGHUP`/`EXIT`, and supports `--restore` after a crash. |

## Quick start

```sh
git clone https://github.com/jerryj6/erwache.git
cd erwache
./install.sh
```

`install.sh` installs `erwache` and compiles `erwache-lid-sentinel` into `~/.local/bin` (override with `PREFIX=/path/to/bin ./install.sh`). Make sure `~/.local/bin` is on your `PATH`.

## Modes & options

```sh
erwache            # Normal keep-awake until Ctrl+C
erwache max        # Maximum performance keep-awake until Ctrl+C
erwache 45m        # Normal mode for 45 minutes (supports s, m, h, or bare minutes)
erwache max 2h     # Max mode for 2 hours
erwache --status   # Show current pmset values and active session PID
erwache --restore  # Emergency reset to saved or safe default power settings
erwache --help     # Show CLI help
```

## How it works

```text
erwache (bash)
  ├── snapshots pmset (-g / -g custom) -> ~/.local/state/erwache/state.json
  ├── spawns erwache-lid-sentinel (Swift, 100 Hz)
  │     ├── IOKit HID: Apple Silicon LAS (0x05AC:0x8104)
  │     ├── IOPMrootDomain: AppleClamshellState
  │     ├── DisplayServices: smooth display brightness (45° -> 5°)
  │     └── CoreBrightness: DisplayBrightnessFactor + keyboard backlight
  ├── applies sudo pmset profile + caffeinate -disu
  └── on Ctrl+C / exit / timeout: stops sentinel & caffeinate, restores exact pmset state
```

While the lid is open (`≥ 45°`), `erwache-lid-sentinel` stays passive and tracks any manual brightness adjustments made with F1/F2 so it restores the level you actually chose.

## Requirements

- **macOS** (Apple Silicon MacBook with Lid Angle Sensor for hardware dimming; falls back to `AppleClamshellState` if unavailable)
- **Xcode Command Line Tools** (`swiftc`) to compile `erwache-lid-sentinel`
- **`sudo` access** for `pmset` power-policy changes
