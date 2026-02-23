# Logitech Driving Force Shifter — USB Adapter

![Adapter inside 3D-printed enclosure](images/adapter.jpeg)

The [Logitech Driving Force Shifter](https://www.logitechg.com/en-us/shop/p/driving-force-shifter.941-000119) normally plugs into a Logitech wheel base (G29, G920, etc.) — it can't connect directly to a PC. This adapter makes it a standalone USB HID gamepad using an ESP32-S2 Mini and a DB9 connector. No drivers needed — just plug and play.

Unlike most similar projects, this adapter lets you choose between two modes: use it as a **7-gear H-pattern shifter** (gear 1–6 + reverse), or repurpose it as a **dedicated handbrake** for rally and drift racing. The handbrake mode outputs a single USB axis, which is what games like Assetto Corsa expect — so if you've moved to paddle shifters but still want a physical handbrake, you can give your Logitech shifter a second life instead of letting it collect dust.

I built this because I switched to a Fanatec setup but wanted to keep using my Logitech shifter. There are other projects out there that do similar things, but I wanted to build my own version using the ESP32-S2 Mini since I already had a few lying around. This project includes a guided calibration script with live testing, which should make it easier to get the thresholds right for your specific shifter.

## Table of Contents

- [Compatible Shifters](#compatible-shifters)
- [Hardware](#hardware)
- [Assembly](#assembly)
- [Wiring](#wiring)
- [Gear Detection](#gear-detection)
- [Build Requirements](#build-requirements)
- [Configuration](#configuration)
  - [Device Modes](#device-modes)
  - [Guided Calibration](#guided-calibration-recommended)
  - [Manual Calibration](#manual-calibration-any-os)
- [Build & Flash](#build--flash)
- [Serial Output](#serial-output)
- [License](#license)

## Compatible Shifters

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
| Enclosure | [3D-printed case](https://makerworld.com/en/models/2438711-logitech-driving-force-shifter-usb) (bottom + top) |
| Wire | AWG28 or similar thin wire |
| Misc | Hot glue, 2x short M3 screws |

## Assembly

> **Tip:** Flash the firmware onto the ESP32 before assembling — the 0 and RST buttons are hard to reach once it's mounted inside the case.

The enclosure consists of two 3D-printed parts: a bottom piece (holds the ESP32 and DB9 connector) and a top lid.

1. **Solder wires to the ESP32** — use thin wire (AWG28 works well) and leave extra length hanging from each pin. See [Wiring](#wiring) for which pins to connect.
2. **Mount the ESP32** — secure the board inside the bottom piece with a small amount of hot glue.
3. **Route wires** — feed the wires out through the opening for the DB9 connector.
4. **Solder the DB9 connector** — trim the wires as short as possible while still leaving enough to solder comfortably onto the DB9 pins.
5. **Mount the DB9 connector** — insert it into the bottom piece and screw it in directly with short M3 screws (they tap into the plastic).
6. **Close it up** — snap or screw the top lid onto the bottom piece.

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
- **Neutral zone** — a defined rest position box where the stick springs back to, preventing false triggers from hand weight on the stick

## Build Requirements

- [PlatformIO](https://platformio.org/) (CLI or IDE plugin)
- Platform: `espressif32`
- Board: `lolin_s2_mini`
- Framework: Arduino

### macOS Setup

PlatformIO and the required tools can be installed via [Homebrew](https://brew.sh/):

```bash
brew install platformio          # PlatformIO CLI
brew install coreutils           # provides 'gtimeout' (needed by calibrate.sh / monitor.sh)
```

After installing PlatformIO, install the ESP32 platform:

```bash
pio platform install espressif32
```

> **Note:** The calibration and monitor scripts auto-detect the serial port as `/dev/cu.usbmodem*` on macOS. If auto-detection picks the wrong port, you can pass it manually: `./calibrate.sh /dev/cu.usbmodemXX`

### Linux Setup

On most Linux distributions, PlatformIO can be installed via pip or your package manager. The `espressif32` platform installs automatically on first build, but you can also install it manually:

```bash
pio platform install espressif32
```

Serial ports show up as `/dev/ttyACM*`. You may need to add your user to the `dialout` group for serial access:

```bash
sudo usermod -a -G dialout $USER   # log out and back in after
```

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
- **Device mode** (`HANDBRAKE_MODE`) — see [Device Modes](#device-modes) below

### Device Modes

The adapter supports two modes, selected during calibration or by setting `HANDBRAKE_MODE` in `config.h`:

| Mode | `HANDBRAKE_MODE` | Output | Calibration |
|------|-----------------|--------|-------------|
| Shifter (default) | `0` | 7 buttons (gear 1–6 + reverse) | 8 positions sampled |
| Handbrake | `1` | 1 axis (0% or 100%) | 2 positions sampled (down + neutral) |

**Handbrake mode** turns the shifter into a dedicated handbrake — push the stick down to activate, release to deactivate. Outputs a single USB axis (0% or 100%), which is how a real rally/drift handbrake works — it's a fully on/off action, not something you modulate like a brake pedal. This is also what most sim racing games expect for handbrake input. No gear detection occurs in this mode.

Each mode uses a different USB Product ID (shifter = `0x80C3`, handbrake = `0x80C4`), so switching between modes just works — no need to manually clear cached USB devices on Windows. This is handled automatically by the build system.

Tested and confirmed working in Assetto Corsa (via Content Manager).

### Guided calibration (recommended)

The calibration scripts auto-detect the serial port and work on Linux, macOS, and Windows (via [Git Bash](https://git-scm.com/downloads/win) — included with Git for Windows, which most PlatformIO users already have).

```bash
./calibrate.sh               # auto-detects serial port
./calibrate.sh /dev/ttyACM0  # Linux: specify port
./calibrate.sh /dev/cu.usbmodem02  # macOS: specify port
```

The script first asks which mode you want (shifter or handbrake), then walks you through the relevant positions. In handbrake mode, only 2 positions are sampled (down + neutral). In shifter mode, all 8 gear positions are sampled. It then offers a live test mode, shows a diff of old vs new values, and can write them directly into `config.h` for you.

> **Tip:** When sampling each gear position, don't just hold the stick still — also rest your hand on it and make small natural movements like you would during driving. This gives the calibration a realistic range and prevents false triggers from hand weight when racing.

**Live monitor (standalone):**

```bash
./monitor.sh               # auto-detects serial port
./monitor.sh /dev/ttyACM0  # Linux: specify port
./monitor.sh /dev/cu.usbmodem02  # macOS: specify port
```

Displays the same real-time H-pattern gate but uses the thresholds already in `config.h`. Useful for verifying after flashing.

### Manual calibration (any OS)

If you don't have bash available, you can calibrate manually using the serial monitor — this works on any OS:

1. Flash the default firmware and open the serial monitor:
   ```bash
   pio run -t upload
   pio device monitor
   ```

2. You'll see `[CAL]` lines updating every 500 ms:
   ```
   [CAL] X: 3102  Y: 3804  Rev: 0  Gear: N
   ```

3. **For shifter mode** — move the stick to each position and note the X/Y values:

   | Position | What to note |
   |----------|-------------|
   | Gear 1 (top-left) | X and Y values |
   | Gear 2 (bottom-left) | X and Y values |
   | Gear 3 (top-center) | X and Y values |
   | Gear 4 (bottom-center) | X and Y values |
   | Gear 5 (top-right) | X and Y values |
   | Gear 6 (bottom-right) | X and Y values |
   | Reverse (push down + bottom-right) | X and Y values |
   | Neutral (release stick) | X and Y values |

   Then set thresholds in `config.h`:
   - `X_LOW` = midpoint between the highest X in the left column and the lowest X in the center column
   - `X_HIGH` = midpoint between the highest X in the center column and the lowest X in the right column
   - `Y_LOW` = midpoint between the highest Y in the down row and the lowest Y in neutral
   - `Y_HIGH` = midpoint between the highest Y in neutral and the lowest Y in the up row
   - `NEUTRAL_X_MIN/MAX` and `NEUTRAL_Y_MIN/MAX` = the neutral position ranges ± 100 margin

4. **For handbrake mode** — only two positions matter:

   | Position | What to note |
   |----------|-------------|
   | Down (push stick down) | Y value |
   | Neutral (release stick) | Y value |

   Set `Y_LOW` to the midpoint between the down Y and the neutral Y. Set `HANDBRAKE_MODE` to `1`. The other thresholds don't matter but can be left at their defaults.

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

## License

This project is free for personal and non-commercial use. You're welcome to build it, modify it, and share it — just don't sell it as a product (assembled units, kits, or 3D prints). See [LICENSE](LICENSE) for details.

Contributions and bug reports are welcome.
