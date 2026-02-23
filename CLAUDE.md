# Logitech Driving Force Shifter — USB Adapter

Standalone USB gamepad adapter for the Logitech Driving Force Shifter using an ESP32-S2 Mini.
The shifter connects via its DB9 connector and appears as a USB HID device.
Two modes: **shifter** (7 buttons for gear 1-6 + reverse) or **dedicated handbrake** (single axis).
Compatible with G923, G29, G920 and G Pro Racing Wheel.

**Obsidian note:** `Arduino & ESP/Logitech Driving Force Shifter USB Adapter.md`

## Hardware

- **Board**: LOLIN ESP32-S2 Mini (`lolin_s2_mini`)
- **Custom variant**: `variants/lolin_s2_mini_custom/pins_arduino.h` — sets USB PID to `0x80C3` and device name to "Driving Force Shifter Adapter" (stock variant overrides `-D` build flags)
- **Shifter**: Logitech Driving Force Shifter (DB9 female connector)
- **Framework**: Arduino + PlatformIO
- **USB HID library**: `schnoog/Joystick_ESP32S2@^0.9.4`

## DB9 Wiring (verified working)

| DB9 Pin | Signal       | Wire color | ESP32-S2 Mini |
|---------|--------------|------------|---------------|
| 2       | X-axis (ADC) | Green      | GPIO 7        |
| 3       | VCC (+5V)    | Red        | 5V            |
| 4       | Reverse btn  | Blue       | GPIO 5        |
| 7       | Y-axis (ADC) | Orange     | GPIO 3        |
| 8       | VCC (+5V)    | Red        | 5V (same rail)|
| 9       | GND          | White      | GND           |

Pin 1, 5, 6 not used. Both pin 3 and 8 must be connected to 5V.

**Note:** Axes are swapped in code — DB9 pin 2 (physical X) → GPIO 7 (left/right), DB9 pin 7 (physical Y) → GPIO 3 (up/down).

## Device Modes

| Mode | `HANDBRAKE_MODE` | USB Output | Use case |
|------|-----------------|------------|----------|
| Shifter (default) | `0` | 7 buttons (gear 1-6 + reverse) | H-pattern shifting |
| Handbrake | `1` | 1 axis (0% or 100%) | Dedicated handbrake for rally/drift |

Handbrake mode: push stick down = axis 100%, release = 0%. Tested in Assetto Corsa (via Content Manager).

Each mode gets a different USB PID (shifter = `0x80C3`, handbrake = `0x80C4`) via `set_usb_pid.py` pre-build script. This prevents Windows from caching the wrong HID descriptor when switching modes. The PID is set automatically based on `HANDBRAKE_MODE` in `config.h` — no manual steps needed.

## Current Status — Working (2025-02-23)

- Both modes tested and working
- Shifter mode: all 7 gears detected correctly, tested in Assetto Corsa
- Handbrake mode: axis output confirmed working in Assetto Corsa
- Neutral zone clamping prevents overlap with gear thresholds (50-unit gap)
- Lateral shift protection blocks hand-weight drift (e.g. 3→5)
- 50ms debounce eliminates false gear transitions
- USB CDC serial works alongside HID (composite device) for debugging
- Guided calibration (`calibrate.sh`) with mode selection, live test, auto-apply + flash
- Live monitor (`monitor.sh`) supports both modes

## Architecture

- `src/config.h` — all user-configurable values (thresholds, pins, mode)
- `src/main.cpp` — firmware with compile-time `#if HANDBRAKE_MODE` split
- `calibrate.sh` — guided calibration (mode selection → sampling → live test → apply → flash)
- `monitor.sh` — standalone live monitor using thresholds from config.h
- `variants/lolin_s2_mini_custom/pins_arduino.h` — custom USB VID/name, default PID (`#ifndef` guard)
- `set_usb_pid.py` — PlatformIO pre-build script, sets USB PID based on HANDBRAKE_MODE
- `platformio.ini` — uses `board_build.variants_dir` for custom variant + `extra_scripts` for PID

## Key Design Decisions

- **Compile-time mode selection** (`#if HANDBRAKE_MODE`) — keeps firmware small, no runtime overhead
- **Custom board variant** — only way to change USB PID on ESP32-S2; `-D` build flags are overridden by `pins_arduino.h` (uses `#ifndef` guard so pre-build script can override PID per mode)
- **Axis output for handbrake** — games like Assetto Corsa only accept axis input for handbrake, not buttons
- **Neutral zone clamping** — calibrate.sh ensures neutral zone stays 50 ADC units away from gear thresholds to prevent hand weight from triggering gears
- **Lateral shift protection** — blocks same-row gear changes (e.g. 3→5) when settled for >200ms, prevents hand weight drift

## Build & Upload

```bash
pio run              # build
pio run -t upload    # flash (may need bootloader mode)
pio device monitor   # serial monitor (115200 baud)
```

Bootloader mode: hold 0 → press RST → release 0.
