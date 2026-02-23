#pragma once

// =============================================================================
// G29 Shifter USB Adapter — User Configuration
//
// Adjust these values to match your specific shifter. Use the serial monitor
// (115200 baud) to see [CAL] output with live X/Y ADC readings for each gear
// position, then set thresholds accordingly.
// =============================================================================

// --- Pin assignments ---
// Change these if you wire the DB9 connector to different GPIOs.
#define PIN_X_AXIS   7   // ADC input — X potentiometer (left/right)
#define PIN_Y_AXIS   3   // ADC input — Y potentiometer (up/down)
#define PIN_REVERSE  5   // Digital input — Reverse button (active HIGH)

// --- Gear detection thresholds ---
// ADC range is 0–4095 (12-bit). Move the stick to each position and note the
// X/Y values from the [CAL] serial output, then set boundaries below.
//
//         X <= X_LOW      X_LOW < X < X_HIGH      X >= X_HIGH
//         ┌──────────┬──────────────────────┬──────────────┐
// Y>=Y_HIGH  Gear 1  │       Gear 3         │   Gear 5     │  UP
//         ├──────────┼──────────────────────┼──────────────┤
//         │          │      NEUTRAL          │              │
// Y<=Y_LOW│  Gear 2  │       Gear 4         │  Gear 6 / R  │  DOWN
//         └──────────┴──────────────────────┴──────────────┘
//           LEFT              CENTER              RIGHT

#define X_LOW  2391
#define X_HIGH  4095
#define Y_LOW  2305
#define Y_HIGH  4048

// --- Neutral rest zone ---
// The spring-back position when the stick is released. Readings inside this
// box are always reported as neutral, preventing false triggers at rest.
#define NEUTRAL_X_MIN  2888
#define NEUTRAL_X_MAX  3474
#define NEUTRAL_Y_MIN  3584
#define NEUTRAL_Y_MAX  3998

// --- Debounce ---
// Gear must be stable for this many milliseconds before registering.
// Increase if you get ghost shifts, decrease if shifts feel laggy.
#define DEBOUNCE_MS  50

// --- Lateral shift protection ---
// When settled in a gear for longer than this, block same-row lateral
// shifts (e.g. 3→5 from hand weight). Quick shifts (under this time)
// are allowed through. Set to 0 to disable.
#define LATERAL_SHIFT_MS  200

// --- [EXPERIMENTAL] Device mode ---
// 0 = Shifter (default): H-pattern with 6 gears + reverse (7 buttons)
// 1 = Handbrake: dedicated handbrake only — push stick down (gear 4
//     position) to activate, release to deactivate. Single button output,
//     no gear detection. Useful for drifting/rally with paddle shifters.
#define HANDBRAKE_MODE  0
