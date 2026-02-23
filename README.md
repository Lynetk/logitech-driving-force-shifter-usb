# Logitech Driving Force Shifter — USB Adapter

The [Logitech Driving Force Shifter](https://www.logitechg.com/en-us/shop/p/driving-force-shifter.941-000119) normally plugs into a Logitech wheel base (G29, G920, etc.) — it can't connect directly to a PC. This adapter makes it a standalone USB HID gamepad with 7 buttons (gear 1–6 + reverse) using an ESP32-S2 Mini and a DB9 connector. No drivers needed — just plug and play.

I built this because I switched to a Fanatec setup but wanted to keep using my Logitech shifter. There are other projects out there that do similar things, but I wanted to build my own version using the ESP32-S2 Mini since I already had a few lying around. This project includes a guided calibration script with live testing, which should make it easier to get the thresholds right for your specific shifter.

### Compatible shifters

The Driving Force Shifter ships with (or is sold as an accessory for) these wheels:

- Logitech G923
- Logitech G29
- Logitech G920
- Logitech G Pro Racing Wheel

## Hardware

| Component | Details |
|-----------|---------|
| Board | [LOLIN ESP32-S2 Mini](https://www.amazon.de/-/en/XTVTX-Development-Compatible-MicroPython-CircuitPython/dp/B0CJHWD986/) ([official page](https://www.wemos.cc/en/latest/s2/s2_mini.html)) |
| Shifter | [Logitech Driving Force Shifter](https://www.logitechg.com/en-us/shop/p/driving-force-shifter.941-000119) |
| Connector | [DB9 male+female pack](https://www.amazon.de/dp/B0G6KQQPBL) (solder side) |

## Wiring

### DB9 Connector Pinout

```
DB9 female connector (front view)

  1   2   3   4   5
   .   .   .   .   .
    .   .   .   .
   6   7   8   9
```

### DB9 → ESP32-S2 Mini Connections

| DB9 Pin | Signal | Wire Color | ESP32-S2 Mini Pin |
|---------|--------|------------|-------------------|
| 2 | X axis (ADC) | Green | GPIO 7 |
| 3 | VCC (+5V) | Red | 5V |
| 4 | Reverse button | Blue | GPIO 5 |
| 7 | Y axis (ADC) | Orange | GPIO 3 |
| 8 | VCC (+5V) | Red | 5V (same rail) |
| 9 | GND | White | GND |

DB9 pins 1, 5, and 6 are not connected. Both pin 3 and 8 **must** be connected to 5V for both potentiometers to work.

### ESP32-S2 Mini Pinout

```
                       [USB-C]
                +-----------------------+
                |                       |
DB9 pin 3+8 ->  | VBUS [o] o    o o  14 |
DB9 pin 9   ->  |  GND [o] o    o o 3V3 |
                |   16  o  o    o o  11 |
                |   18  o  o    o o   9 |
                |   33  o  o    o[o]  7 |  <- DB9 pin 2 (X)
                |   35  o  o    o[o]  5 |  <- DB9 pin 4 (Rev)
                |   37  o  o    o[o]  3 |  <- DB9 pin 7 (Y)
                |   39  o  o    o o  EN |
                |                       |
                +-----------------------+
```

Power (VBUS/GND) on the left-side header. Signal pins (GPIO 3, 5, 7) on the right-side header.

> **Note:** The axes are swapped in code — DB9 pin 2 (physical X) is read on GPIO 7 as the left/right axis, and DB9 pin 7 (physical Y) is read on GPIO 3 as the up/down axis.

## Gear Detection

The shifter uses two potentiometers (X/Y axes) and a digital reverse button. Gear positions are determined by ADC thresholds on the 12-bit range (0–4095):

```
        X <= 2400     2400 < X < 3950     X >= 3950
        +----------+------------------+--------------+
Y >= 4090  Gear 1  |     Gear 3       |   Gear 5     |  UP
        +----------+------------------+--------------+
        |          |     NEUTRAL      |              |
        +----------+------------------+--------------+
Y <= 2000  Gear 2  |     Gear 4       | Gear 6 / R   |  DOWN
        +----------+------------------+--------------+
          LEFT            CENTER           RIGHT
```

Reverse is detected when the reverse button is pressed (active HIGH) **and** the stick is in the bottom-right position. While the reverse button is held, all other gears are suppressed to prevent false triggers during stick movement.

Additional protections:

- **Debounce** (50 ms) — gear must be stable before registering, preventing ghost shifts
- **Same-row lateral shift protection** — the stick must pass through neutral before shifting between gears in the same row (e.g. 1→3→5 or 2→4→6), preventing false triggers when leaning the stick sideways
- **Neutral zone** — a defined rest position box where the stick springs back to, preventing false triggers from hand weight on the stick

## Build Requirements

- [PlatformIO](https://platformio.org/) (CLI or IDE plugin)
- Platform: `espressif32`
- Board: `lolin_s2_mini`
- Framework: Arduino

### Dependencies

| Library | Version |
|---------|---------|
| [Joystick_ESP32S2](https://github.com/schnoog/Joystick_ESP32S2) | ^0.9.4 |

Installed automatically by PlatformIO from `platformio.ini`.

## Configuration

All user-configurable values are in [`src/config.h`](src/config.h):

- **Pin assignments** — change if you wire the DB9 connector to different GPIOs
- **Gear detection thresholds** (`X_LOW`, `X_HIGH`, `Y_LOW`, `Y_HIGH`) — adjust to match your shifter
- **Neutral zone** — the spring-back rest position boundaries
- **Debounce** — increase if you get ghost shifts, decrease if shifts feel laggy

Both scripts auto-detect the serial port and work on Linux and macOS. To calibrate, you can either use the guided script or do it manually:

**Guided calibration (recommended):**

```bash
./calibrate.sh            # auto-detects serial port
./calibrate.sh /dev/ttyACM0  # or specify the port
```

The script walks you through each gear position, samples ADC values, and calculates recommended thresholds. It then offers a live test mode — a real-time ASCII H-pattern gate where you can verify the results. Finally, it shows a diff of old vs new values and can write them directly into `config.h` for you.

**Live monitor (standalone):**

```bash
./monitor.sh              # auto-detects serial port
./monitor.sh /dev/ttyACM0 # or specify the port
```

Displays the same real-time H-pattern gate but uses the thresholds already in `config.h`. Useful for verifying after flashing.

**Manual calibration:**

Flash the firmware and open the serial monitor (`pio device monitor`). Move the stick to each gear position and note the X/Y values from the `[CAL]` output, then update the thresholds in `config.h`.

## Build & Flash

```bash
pio run                # Build
pio run -t upload      # Flash to board
pio device monitor     # Serial monitor (115200 baud)
```

### Entering Bootloader Mode

When USB HID firmware is already running, the board may not accept uploads directly. To enter bootloader mode:

1. Hold the **0** button
2. Press **RST**
3. Release **0**

## Serial Output

The adapter outputs calibration data over USB CDC serial at 115200 baud:

```
[CAL] X: 3102  Y: 3804  Rev: 0  Gear: N
[CAL] X: 1504  Y: 4095  Rev: 0  Gear: 1
-> 1 X:1504 Y:4095 R:0
```
