# Logitech Driving Force Shifter — USB Adapter

Standalone USB gamepad adapter for the Logitech Driving Force Shifter using an ESP32-S2 Mini.
The shifter connects via its DB9 connector and appears as a USB HID gamepad with 7 buttons (gear 1-6 + reverse).
Compatible with G923, G29, G920 and G Pro Racing Wheel.

**Obsidian note:** `Arduino & ESP/Logitech Driving Force Shifter USB Adapter.md`

## Hardware

- **Board**: LOLIN ESP32-S2 Mini (`lolin_s2_mini`)
- **Shifter**: Logitech Driving Force Shifter (DB9 female connector)
- **Framework**: Arduino + PlatformIO
- **USB HID library**: `schnoog/Joystick_ESP32S2@^0.9.4`

## DB9 Wiring (verified working)

```
DB9 female connector (front view)
  1  2  3  4  5
   . . . . .
    . . . .
   6  7  8  9
```

| DB9 Pin | Signal       | Wire color | ESP32-S2 Mini |
|---------|--------------|------------|---------------|
| 2       | X-akse (ADC) | Green      | GPIO 7        |
| 3       | VCC (+5V)    | Red        | 5V            |
| 4       | Reverse btn  | Blue       | GPIO 5        |
| 7       | Y-akse (ADC) | Orange     | GPIO 3        |
| 8       | VCC (+5V)    | Red        | 5V (same rail)|
| 9       | GND          | White      | GND           |

Pin 1, 5, 6 not used. Both pin 3 and 8 must be connected to 5V for both potentiometers to work.

**Note:** The axes are swapped in code — DB9 pin 2 (physical X) is read on GPIO 7 as the
left/right axis, and DB9 pin 7 (physical Y) is read on GPIO 3 as the up/down axis.

## Current Status — Working (tested in Assetto Corsa 2025-02-18)

- All 7 gears detected correctly (1-6 + reverse)
- Tested and working in Assetto Corsa as standalone H-pattern shifter
- Stable neutral zone — no false triggers when resting hand on stick
- Reverse movement no longer causes false gear 3/5 triggers
- 50ms debounce eliminates false gear transitions
- USB HID gamepad appears on host PC
- USB CDC serial works alongside HID (composite device) for debugging
- Calibration output via serial (`[CAL] X: ... Y: ... Rev: ... Gear: ...`)

## Calibrated ADC Ranges

| Gear | X (left/right) | Y (up/down) |
|------|----------------|-------------|
| 1    | ~1288-1726     | ~4095       |
| 2    | ~1304-1898     | ~528-1786   |
| 3    | ~2958-3438     | ~4078-4095  |
| 4    | ~2962-3306     | ~498-622    |
| 5    | ~4095          | ~4095       |
| 6    | ~4095          | ~528-794    |
| R    | ~4095          | ~550-878    |
| N    | ~3006-3264     | ~3708-3904  |

## Thresholds

All boundary comparisons use inclusive (`>=`/`<=`) to ensure edge values (e.g. ADC max 4095) are matched.

- X_LOW = 2400 (left column boundary, `x <= X_LOW`)
- X_HIGH = 3950 (right column boundary, `x >= X_HIGH`)
- Y_LOW = 2000 (down position boundary, `y <= Y_LOW`)
- Y_HIGH = 4090 (up position boundary, `y >= Y_HIGH`)
- Neutral zone: X 2700-3700, Y 3300-4090
- Reverse: `digitalRead == HIGH` (active high) — when reverse button is pressed, all other gears are suppressed to prevent false gear 3/5 during stick movement toward reverse position

## Build & Upload

```bash
pio run              # build
pio run -t upload    # flash (may need bootloader mode)
pio device monitor   # serial monitor (115200 baud)
```

To enter bootloader mode (needed when USB HID firmware is running):
hold 0 button → press RST → release 0.
