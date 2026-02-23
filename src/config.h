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

#define X_LOW   2400   // At or below = left column (gear 1/2)
#define X_HIGH  3950   // At or above = right column (gear 5/6/R)
#define Y_LOW   2000   // At or below = down position (even gears)
#define Y_HIGH  4090   // At or above = up position (odd gears)

// --- Neutral rest zone ---
// The spring-back position when the stick is released. Readings inside this
// box are always reported as neutral, preventing false triggers at rest.
#define NEUTRAL_X_MIN  2700
#define NEUTRAL_X_MAX  3700
#define NEUTRAL_Y_MIN  3300
#define NEUTRAL_Y_MAX  4090

// --- Debounce ---
// Gear must be stable for this many milliseconds before registering.
// Increase if you get ghost shifts, decrease if shifts feel laggy.
#define DEBOUNCE_MS  50
