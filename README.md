<div align="center">
  <h1>erwache</h1>
  <p><strong>Adaptive macOS keep-awake governor, non-destructive E-core QoS manager, and hardware Lid Angle Sensor true-zero dimming sentinel.</strong></p>

  <p>
    <img src="https://img.shields.io/github/actions/workflow/status/jerryj6/erwache/ci.yml?style=flat-square&label=CI" alt="CI">
    <img src="https://img.shields.io/badge/macOS-Apple%20Silicon-111114?style=flat-square" alt="macOS Apple Silicon">
    <img src="https://img.shields.io/badge/Swift-IOKit-F05138?style=flat-square" alt="Swift">
    <img src="https://img.shields.io/badge/License-MIT-0F7A51?style=flat-square" alt="License: MIT">
  </p>

  <p>
    <a href="#why-erwache-is-different">Why it's different</a> ·
    <a href="#quick-start">Quick start</a> ·
    <a href="#profiles">Profiles</a> ·
    <a href="#configuration">Configuration</a> ·
    <a href="#architecture">Architecture</a> ·
    <a href="CHANGELOG.md">Changelog</a>
  </p>

  <p>
    <img src="assets/lid-dim-demo.gif" width="880" alt="MacBook Pro closing lid while erwache smoothly dims the display to true zero and stays awake">
  </p>
</div>

## Why it's different

Most keep-awake CLIs just wrap `caffeinate` or leave `pmset` locked at full power until you quit—burning battery and heat while background indexing and sync daemons spin P-cores during idle or closed-lid sessions.

`erwache` combines four macOS mechanisms into one reversible terminal tool:

| Capability | What it does |
| --- | --- |
| **Adaptive power governor** | Polls user idle time (`HIDIdleTime`), lid state (`AppleClamshellState`), AC/battery source, and CPU load. Dynamically flips `lowpowermode` ON when idle or closed, and immediately back OFF when you return or run heavy compute. |
| **Non-destructive E-core QoS pinning** | Uses Darwin's native `taskpolicy -b` to steer background daemons onto Apple Silicon Efficiency cores (instead of `SIGSTOP`-freezing them, which risks deadlocks/XPC timeouts). Tracks every touched PID and restores it with `taskpolicy -B` on exit or `--restore`. |
| **True-zero Lid Angle Sensor dimming** | Polls the Apple Silicon HID Lid Angle Sensor (`0x05AC:0x8104`, usage `0x0020:0x008A`) at 100 Hz. Smoothly fades display and keyboard backlight between configurable angles (default `45° → 5°`), then uses `CoreBrightness` (`DisplayBrightnessFactor = 0.0`) to eliminate residual panel glow while keeping the display & GPU connected. |
| **User-tunable allowlist & denylist** | Everything is configurable in `~/.config/erwache/config.env`: custom `ALLOWLIST`, `THROTTLE_DENYLIST`, idle threshold, CPU boost threshold, polling interval, and hinge calibration angles. |

## Quick start

```sh
git clone https://github.com/jerryj6/erwache.git
cd erwache
./install.sh
erwache --init-config   # optional: create ~/.config/erwache/config.env
```

`install.sh` installs `erwache` and compiles `erwache-lid-sentinel` into `~/.local/bin` (override with `PREFIX=/path/to/bin ./install.sh`). Make sure `~/.local/bin` is on your `PATH`.

## Profiles

| Profile | Low Power Mode | Background E-core QoS | Best for |
| --- | --- | --- | --- |
| **`smart`** *(default)* | ON when idle ≥ `IDLE_THRESHOLD` or lid closed; OFF while active | Enabled | Daily use — zero active throttling, cuts idle daemon drain |
| **`smart-bat`** | Same as `smart`, plus ON on battery below `CPU_BOOST_THRESHOLD` | Enabled | Longer unplugged sessions without choking heavy builds |
| **`compute`** | Always OFF (`disksleep=0`) | Enabled | Sustained foreground CPU/GPU throughput with extra thermal headroom |
| **`eco`** | Always ON | `taskpolicy -b` | Cool, quiet overnight or background server sessions |
| **`max`** | Always ON | `taskpolicy -b` + `renice +20` | Maximum power savings — slows background daemons while keeping everything alive |
| **`boost`** | Always OFF (`disksleep=0`) | Disabled | Unthrottled maximum performance |
| **`normal`** | Unchanged | Disabled | Classic keep-awake (`pmset` + `caffeinate`) |

```sh
erwache                     # Adaptive smart mode until Ctrl+C
erwache smart-bat 4h        # Battery-tuned adaptive mode for 4 hours
erwache compute             # Full foreground speed, background pinned to E-cores
erwache eco                 # Cool/quiet always-LPM + E-core pinning
erwache max                 # Maximum power savings (accepts bg slowdown, keeps alive)
erwache boost 2h            # Unthrottled max performance for 2 hours
erwache --dry-run max       # Preview target LPM state & matched PIDs without changing anything
erwache --status            # Show power source, lid/idle state, CPU %, pinned PIDs, and pmset state
erwache --restore           # Emergency reset: restores saved pmset state and unpins tracked PIDs
```

## Configuration

Run `erwache --init-config` to generate `~/.config/erwache/config.env` (see [examples/config.env](examples/config.env)), or pass `--config /path/to/config.env` for per-workflow profiles.

| Key | Default | Purpose |
| --- | --- | --- |
| `DEFAULT_MODE` | `"smart"` | Profile used when running `erwache` with no arguments |
| `IDLE_THRESHOLD` | `300` | Seconds of user idle before `smart`/`smart-bat` enable Low Power Mode |
| `GOVERNOR_INTERVAL` | `15` | Seconds between adaptive checks |
| `CPU_BOOST_THRESHOLD` | `65` | Total CPU% busy above which `smart-bat` drops Low Power Mode |
| `LID_SENTINEL` | `1` | Enable/disable `erwache-lid-sentinel` (`1`/`0`) |
| `LID_OPEN_DEG` | `45` | Hinge angle where dimming begins |
| `LID_CLOSED_DEG` | `5` | Hinge angle where display & keyboard backlight pin to `0.0` |
| `LID_GLIDE_RATE` | `0.12` | 100 Hz analog interpolation factor (`0.01`–`1.0`) |
| `QOS_PINNING` | `1` | Enable/disable `taskpolicy -b` E-core pinning (`1`/`0`) |
| `ON_LID_CLOSE_CMD` | `""` | Optional shell command run once when the lid transitions open → closed |
| `ON_LID_OPEN_CMD` | `""` | Optional shell command run once when the lid transitions closed → open |
| `ALLOWLIST` | *(generic array)* | Process substrings never throttled (takes precedence over `THROTTLE_DENYLIST`) |
| `THROTTLE_DENYLIST` | *(generic array)* | Background daemon substrings eligible for E-core pinning |

## Architecture

```text
erwache (bash)
  ├── loads ~/.config/erwache/config.env (optional)
  ├── snapshots pmset (-g / -g custom) -> ~/.local/state/erwache/state.json
  ├── spawns erwache-lid-sentinel (Swift, 100 Hz)
  │     ├── IOKit HID: Apple Silicon LAS (0x05AC:0x8104)
  │     ├── IOPMrootDomain: AppleClamshellState
  │     ├── DisplayServices: smooth brightness fade (--open-deg -> --closed-deg)
  │     └── CoreBrightness: DisplayBrightnessFactor=0.0 + keyboard backlight
  ├── applies pmset profile + caffeinate -disu
  ├── governor loop (every GOVERNOR_INTERVAL s)
  │     ├── reads HIDIdleTime, AppleClamshellState, pmset -g batt, CPU busy %
  │     ├── toggles lowpowermode dynamically per active profile
  │     └── pins THROTTLE_DENYLIST (minus ALLOWLIST) via taskpolicy -b -> pinned.pids
  └── on Ctrl+C / exit / timeout: stops sentinel & caffeinate, runs taskpolicy -B, restores pmset
```

While the lid is open (`≥ LID_OPEN_DEG`), `erwache-lid-sentinel` stays passive and tracks manual F1/F2 brightness adjustments so reopening restores the level you actually set.

## Requirements

- **macOS** (Apple Silicon MacBook with Lid Angle Sensor for hardware dimming; falls back to `AppleClamshellState` if unavailable)
- **Xcode Command Line Tools** (`swiftc`) to compile `erwache-lid-sentinel`
- **`sudo` access** for `pmset` and `taskpolicy` changes

## Credits

- README demo animation renders ["MacBook Pro M3 16-inch 2024"](https://sketchfab.com/3d-models/macbook-pro-m3-16-inch-2024-8e34fc2b303144f78490007d91ff57c4) by **jackbaeten** ([CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/)), rigged with hinge pivot via [`william-laverty/rigged-macbook-3d`](https://github.com/william-laverty/rigged-macbook-3d).
