#include <Arduino.h>
#include <Joystick_ESP32S2.h>
#include "config.h"

// --- Button/axis mapping ---
#if HANDBRAKE_MODE
// Handbrake mode: single axis (X), no buttons
static const int NUM_BUTTONS = 0;
Joystick_ joystick(JOYSTICK_DEFAULT_REPORT_ID, JOYSTICK_TYPE_GAMEPAD,
                   NUM_BUTTONS, 0, true, false, false, false, false, false,
                   false, false, false, false, false);
#else
// Shifter mode: 7 buttons (gears 1-6 + reverse), no axes
static const int BUTTON_GEAR_1 = 0;
static const int BUTTON_GEAR_2 = 1;
static const int BUTTON_GEAR_3 = 2;
static const int BUTTON_GEAR_4 = 3;
static const int BUTTON_GEAR_5 = 4;
static const int BUTTON_GEAR_6 = 5;
static const int BUTTON_REVERSE = 6;
static const int NUM_BUTTONS = 7;
Joystick_ joystick(JOYSTICK_DEFAULT_REPORT_ID, JOYSTICK_TYPE_GAMEPAD,
                   NUM_BUTTONS, 0, false, false, false, false, false, false,
                   false, false, false, false, false);
#endif

static const int LOOP_DELAY_MS = 10;
static const int CALIBRATION_PRINT_INTERVAL = 500;

int currentGear = -1;       // Currently reported gear
int candidateGear = -1;     // Gear being debounced
unsigned long candidateTime = 0;
unsigned long gearEnteredTime = 0; // When currentGear was set (for lateral shift protection)
unsigned long lastCalibrationPrint = 0;

#if HANDBRAKE_MODE

void setup() {
    Serial.begin(115200);
    analogReadResolution(12);
    joystick.setXAxisRange(0, 1023);
    joystick.begin(false);
    joystick.setXAxis(0);
    joystick.sendState();
    Serial.println("Driving Force Shifter USB Adapter initialized (HANDBRAKE MODE)");
}

void loop() {
    int yValue = analogRead(PIN_Y_AXIS);
    unsigned long now = millis();

    bool active = yValue <= Y_LOW;
    int axisValue = active ? 1023 : 0;

    joystick.setXAxis(axisValue);
    joystick.sendState();

    // Calibration output
    if (now - lastCalibrationPrint >= CALIBRATION_PRINT_INTERVAL) {
        lastCalibrationPrint = now;
        Serial.printf("[CAL] X: ----  Y: %4d  Rev: -  Gear: %s\n",
                       yValue, active ? "HB" : "N");
    }

    delay(LOOP_DELAY_MS);
}

#else

int detectGear(int x, int y, bool reversePressed) {
    // When reverse button is pressed, only allow reverse or neutral.
    // This prevents false gear 3/5 triggers while moving to reverse position.
    if (reversePressed) {
        if (x >= X_HIGH && y <= Y_LOW) return BUTTON_REVERSE;
        return -1;
    }

    // Check neutral rest zone first (spring-back position)
    if (x >= NEUTRAL_X_MIN && x <= NEUTRAL_X_MAX &&
        y >= NEUTRAL_Y_MIN && y <= NEUTRAL_Y_MAX) {
        return -1;
    }

    bool up   = y >= Y_HIGH;
    bool down = y <= Y_LOW;

    // Dead zone between Y_LOW and Y_HIGH (neither up nor down)
    if (!up && !down) {
        return -1;
    }

    if (up) {
        if (x <= X_LOW)      return BUTTON_GEAR_1;
        if (x >= X_HIGH)     return BUTTON_GEAR_5;
        return BUTTON_GEAR_3;
    }

    if (down) {
        if (x <= X_LOW)      return BUTTON_GEAR_2;
        if (x >= X_HIGH)     return BUTTON_GEAR_6;
        return BUTTON_GEAR_4;
    }

    return -1;
}

void setup() {
    Serial.begin(115200);

    pinMode(PIN_REVERSE, INPUT_PULLUP);
    analogReadResolution(12);

    joystick.begin(false);

    Serial.println("Driving Force Shifter USB Adapter initialized");
}

void loop() {
    int xValue = analogRead(PIN_X_AXIS);
    int yValue = analogRead(PIN_Y_AXIS);
    bool reversePressed = digitalRead(PIN_REVERSE) == HIGH;

    int gear = detectGear(xValue, yValue, reversePressed);
    unsigned long now = millis();

    // Lateral shift protection: block same-row shifts (e.g. 3→5) when
    // settled in a gear, but allow them during quick transitions.
    if (LATERAL_SHIFT_MS > 0 &&
        gear != currentGear && gear >= 0 && currentGear >= 0 &&
        gear != BUTTON_REVERSE && currentGear != BUTTON_REVERSE &&
        (gear % 2) == (currentGear % 2) &&
        (now - gearEnteredTime) >= LATERAL_SHIFT_MS) {
        gear = currentGear;  // Block — settled too long, likely hand weight
    }

    // Calibration output
    if (now - lastCalibrationPrint >= CALIBRATION_PRINT_INTERVAL) {
        lastCalibrationPrint = now;
        const char* gearNames[] = {"1", "2", "3", "4", "5", "6", "R"};
        Serial.printf("[CAL] X: %4d  Y: %4d  Rev: %d  Gear: %s\n",
                       xValue, yValue, reversePressed,
                       gear >= 0 ? gearNames[gear] : "N");
    }

    // Debounce: only change gear if new reading is stable for DEBOUNCE_MS
    if (gear != currentGear) {
        if (gear != candidateGear) {
            candidateGear = gear;
            candidateTime = now;
        } else if (now - candidateTime >= DEBOUNCE_MS) {
            // Release all buttons
            for (int i = 0; i < NUM_BUTTONS; i++) {
                joystick.setButton(i, 0);
            }

            if (gear >= 0) {
                joystick.setButton(gear, 1);
            }

            joystick.sendState();
            currentGear = gear;
            gearEnteredTime = now;

            const char* gn[] = {"1", "2", "3", "4", "5", "6", "R"};
            Serial.printf("-> %s X:%d Y:%d R:%d\n",
                           gear >= 0 ? gn[gear] : "N", xValue, yValue, reversePressed);
        }
    } else {
        candidateGear = -2;  // Reset candidate when reading matches current
    }

    delay(LOOP_DELAY_MS);
}

#endif
