#!/usr/bin/env bash
#
# Calibration script for Driving Force Shifter USB Adapter
#
# Guides you through each gear position, reads ADC values from the serial
# [CAL] output, and calculates recommended thresholds for config.h.
#
# Usage: ./calibrate.sh [/dev/ttyACMx]

set -euo pipefail

BAUD=115200
SAMPLES=10

# --- timeout helper (macOS ships without GNU timeout) ---
if command -v timeout &>/dev/null; then
    TIMEOUT_CMD="timeout"
elif command -v gtimeout &>/dev/null; then
    TIMEOUT_CMD="gtimeout"
else
    echo "Error: 'timeout' command not found."
    echo "On macOS, install it with: brew install coreutils"
    exit 1
fi

# --- Color helpers ---
bold() { printf '\033[1m%s\033[0m' "$*"; }
green() { printf '\033[1;32m%s\033[0m' "$*"; }
yellow() { printf '\033[1;33m%s\033[0m' "$*"; }
red() { printf '\033[1;31m%s\033[0m' "$*"; }

# --- Detect serial port ---
# Linux: /dev/ttyACM*  macOS: /dev/cu.usbmodem* (not /dev/tty.* — tty blocks on carrier detect)
detect_port() {
    local ports=()
    if [[ "$(uname)" == "Darwin" ]]; then
        for p in /dev/cu.usbmodem*; do
            [[ -e "$p" ]] && ports+=("$p")
        done
    else
        for p in /dev/ttyACM*; do
            [[ -e "$p" ]] && ports+=("$p")
        done
    fi
    if [[ ${#ports[@]} -eq 0 ]]; then
        echo "$(red "Error:") No serial device found."
        echo "  Linux: expected /dev/ttyACM*"
        echo "  macOS: expected /dev/cu.usbmodem*"
        echo "Make sure the ESP32-S2 is connected and the firmware is running."
        exit 1
    fi
    if [[ ${#ports[@]} -gt 1 ]]; then
        echo "$(yellow "Multiple serial ports found:")"
        printf '  %s\n' "${ports[@]}"
        echo "Pass the correct port as argument: $0 <port>"
        exit 1
    fi
    echo "${ports[0]}"
}

PORT="${1:-$(detect_port)}"

if [[ ! -e "$PORT" ]]; then
    echo "$(red "Error:") Port $PORT does not exist."
    exit 1
fi

echo "Using serial port: $(bold "$PORT")"

# --- Configure serial port (Linux: -F, macOS: -f) ---
if [[ "$(uname)" == "Darwin" ]]; then
    stty -f "$PORT" "$BAUD" raw -echo -hupcl
else
    stty -F "$PORT" "$BAUD" raw -echo -hupcl
fi

# --- Connection check ---
echo -n "Checking connection to adapter... "
connected=false
for _ in $(seq 1 10); do
    line=$($TIMEOUT_CMD 2 head -n 1 "$PORT" 2>/dev/null) || true
    if [[ "$line" =~ \[CAL\] ]]; then
        connected=true
        break
    fi
done
if $connected; then
    echo "$(green "OK") -- receiving [CAL] data"
else
    echo "$(red "FAILED")"
    echo ""
    echo "No [CAL] data received from $PORT."
    echo "Make sure the Driving Force Shifter firmware is flashed and running."
    echo "Try: pio device monitor  -- do you see [CAL] lines?"
    exit 1
fi

# --- Read CAL samples ---
# Reads $SAMPLES [CAL] lines and outputs "X Y" pairs, one per line.
# Prints progress to stderr so the caller sees the countdown.
read_samples() {
    local count=0
    # Drain any stale data first
    $TIMEOUT_CMD 0.5 cat "$PORT" > /dev/null 2>&1 || true

    while [[ $count -lt $SAMPLES ]]; do
        local line
        if ! line=$($TIMEOUT_CMD 5 head -n 1 "$PORT" 2>/dev/null); then
            echo "$(red "Error:") Timeout reading from $PORT" >&2
            exit 1
        fi
        # Match [CAL] lines and extract X and Y values
        if [[ "$line" =~ \[CAL\].*X:\ *([0-9]+).*Y:\ *([0-9]+) ]]; then
            echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
            ((count++))
            printf '\r  Reading: [%d/%d]' "$count" "$SAMPLES" >&2
        fi
    done
    echo "" >&2
}

# --- Compute min/max from samples ---
# Input: lines of "X Y" on stdin
# Output: sets variables ${prefix}_X_MIN, ${prefix}_X_MAX, etc.
compute_stats() {
    local prefix=$1
    local x_min=99999 x_max=0 y_min=99999 y_max=0

    while read -r x y; do
        (( x < x_min )) && x_min=$x
        (( x > x_max )) && x_max=$x
        (( y < y_min )) && y_min=$y
        (( y > y_max )) && y_max=$y
    done

    eval "${prefix}_X_MIN=$x_min"
    eval "${prefix}_X_MAX=$x_max"
    eval "${prefix}_Y_MIN=$y_min"
    eval "${prefix}_Y_MAX=$y_max"
}

# --- Sample a gear position ---
sample_position() {
    local name=$1
    local prefix=$2

    echo ""
    echo "$(bold ">>> Hold the stick in $name") and press Enter..."
    read -r

    local samples
    samples=$(read_samples)

    compute_stats "$prefix" <<< "$samples"

    local xmin xmax ymin ymax
    eval "xmin=\$${prefix}_X_MIN; xmax=\$${prefix}_X_MAX; ymin=\$${prefix}_Y_MIN; ymax=\$${prefix}_Y_MAX"
    echo "  $(green "Done:") X: $xmin-$xmax  Y: $ymin-$ymax"
}

midpoint() {
    echo $(( ($1 + $2) / 2 ))
}

# =============================================================================
# Main
# =============================================================================

echo ""
echo "$(bold "Driving Force Shifter Calibration")"
echo "========================"
echo ""
echo "Make sure the serial monitor is NOT open in another terminal."
echo ""

# =============================================================================
# Device mode (asked first -- determines which positions to sample)
# =============================================================================

echo "$(bold "Device mode:")"
echo "  $(bold "S") = Shifter -- H-pattern with 6 gears + reverse (default)"
echo "  $(bold "H") = Handbrake -- dedicated handbrake only (push down = on, release = off)"
echo ""
echo -n "$(bold "Choose mode") [S/h] "
read -r mode_answer
if [[ "$mode_answer" =~ ^[Hh]$ ]]; then
    HANDBRAKE_MODE=1
    echo "  $(green "Handbrake mode") -- only 2 positions to sample"
else
    HANDBRAKE_MODE=0
    echo "  $(green "Shifter mode") -- 8 positions to sample"
fi

echo ""
echo "Keep the stick firmly in each position until sampling is complete."
echo ""
echo "Press Enter to start..."
read -r

# =============================================================================
# Sample positions
# =============================================================================

if (( HANDBRAKE_MODE )); then
    # Handbrake: only need down + neutral to calculate Y_LOW
    sample_position "Down (push the stick down)" "DOWN"
    sample_position "Neutral (release the stick)" "NEU"

    # Calculate Y_LOW threshold
    Y_LOW=$(midpoint "$DOWN_Y_MAX" "$NEU_Y_MIN")

    # Set dummy values for unused thresholds (keep config.h valid)
    X_LOW=2048
    X_HIGH=2048
    Y_HIGH=2048
    NEU_X_MIN_TH=0
    NEU_X_MAX_TH=4095
    NEU_Y_MIN_TH=0
    NEU_Y_MAX_TH=4095

    echo ""
    echo "$(bold "=========================================")"
    echo "$(bold "          Calibration Results")"
    echo "$(bold "=========================================")"
    echo ""
    printf "%-12s  %-16s\n" "Position" "Y range"
    printf "%-12s  %-16s\n" "--------" "-------"
    printf "%-12s  %-16s\n" "Down" "$DOWN_Y_MIN-$DOWN_Y_MAX"
    printf "%-12s  %-16s\n" "Neutral" "$NEU_Y_MIN-$NEU_Y_MAX"
    echo ""
    echo "$(bold "Calculated threshold:")"
    echo "  Y_LOW = $Y_LOW  (down max: $DOWN_Y_MAX, neutral min: $NEU_Y_MIN)"

else
    # Shifter: full calibration of all positions
    # Left column (gears 1, 2)
    sample_position "Gear 1 (top-left)" "G1"
    sample_position "Gear 2 (bottom-left)" "G2"

    # Center column (gears 3, 4)
    sample_position "Gear 3 (top-center)" "G3"
    sample_position "Gear 4 (bottom-center)" "G4"

    # Right column (gears 5, 6)
    sample_position "Gear 5 (top-right)" "G5"
    sample_position "Gear 6 (bottom-right)" "G6"

    # Reverse
    sample_position "Reverse (push down + bottom-right)" "REV"

    # Neutral
    sample_position "Neutral (release the stick)" "NEU"

    # Calculate thresholds
    left_x_max=$(( G1_X_MAX > G2_X_MAX ? G1_X_MAX : G2_X_MAX ))

    center_x_min=$G3_X_MIN
    (( G4_X_MIN < center_x_min )) && center_x_min=$G4_X_MIN
    (( NEU_X_MIN < center_x_min )) && center_x_min=$NEU_X_MIN

    center_x_max=$G3_X_MAX
    (( G4_X_MAX > center_x_max )) && center_x_max=$G4_X_MAX
    (( NEU_X_MAX > center_x_max )) && center_x_max=$NEU_X_MAX

    right_x_min=$G5_X_MIN
    (( G6_X_MIN < right_x_min )) && right_x_min=$G6_X_MIN
    (( REV_X_MIN < right_x_min )) && right_x_min=$REV_X_MIN

    up_y_min=$G1_Y_MIN
    (( G3_Y_MIN < up_y_min )) && up_y_min=$G3_Y_MIN
    (( G5_Y_MIN < up_y_min )) && up_y_min=$G5_Y_MIN

    down_y_max=$G2_Y_MAX
    (( G4_Y_MAX > down_y_max )) && down_y_max=$G4_Y_MAX
    (( G6_Y_MAX > down_y_max )) && down_y_max=$G6_Y_MAX

    X_LOW=$(midpoint "$left_x_max" "$center_x_min")
    X_HIGH=$(midpoint "$center_x_max" "$right_x_min")
    Y_LOW=$(midpoint "$down_y_max" "$NEU_Y_MIN")
    Y_HIGH=$(midpoint "$NEU_Y_MAX" "$up_y_min")

    MARGIN=100
    NEU_X_MIN_TH=$(( NEU_X_MIN - MARGIN ))
    NEU_X_MAX_TH=$(( NEU_X_MAX + MARGIN ))
    NEU_Y_MIN_TH=$(( NEU_Y_MIN - MARGIN ))
    NEU_Y_MAX_TH=$(( NEU_Y_MAX + MARGIN ))

    # Clamp to valid ADC range
    (( NEU_X_MIN_TH < 0 )) && NEU_X_MIN_TH=0
    (( NEU_X_MAX_TH > 4095 )) && NEU_X_MAX_TH=4095
    (( NEU_Y_MIN_TH < 0 )) && NEU_Y_MIN_TH=0
    (( NEU_Y_MAX_TH > 4095 )) && NEU_Y_MAX_TH=4095

    # Clamp neutral zone to stay well within gear boundaries -- prevents
    # the neutral box from swallowing adjacent gear positions, and
    # leaves a dead zone buffer for hand weight on the stick
    NEUTRAL_GAP=50
    (( NEU_X_MIN_TH < X_LOW + NEUTRAL_GAP )) && NEU_X_MIN_TH=$(( X_LOW + NEUTRAL_GAP ))
    (( NEU_X_MAX_TH > X_HIGH - NEUTRAL_GAP )) && NEU_X_MAX_TH=$(( X_HIGH - NEUTRAL_GAP ))
    (( NEU_Y_MIN_TH < Y_LOW + NEUTRAL_GAP )) && NEU_Y_MIN_TH=$(( Y_LOW + NEUTRAL_GAP ))
    (( NEU_Y_MAX_TH > Y_HIGH - NEUTRAL_GAP )) && NEU_Y_MAX_TH=$(( Y_HIGH - NEUTRAL_GAP ))

    echo ""
    echo "$(bold "=========================================")"
    echo "$(bold "          Calibration Results")"
    echo "$(bold "=========================================")"
    echo ""

    printf "%-12s  %-16s  %-16s\n" "Position" "X range" "Y range"
    printf "%-12s  %-16s  %-16s\n" "--------" "-------" "-------"
    printf "%-12s  %-16s  %-16s\n" "Gear 1" "$G1_X_MIN-$G1_X_MAX" "$G1_Y_MIN-$G1_Y_MAX"
    printf "%-12s  %-16s  %-16s\n" "Gear 2" "$G2_X_MIN-$G2_X_MAX" "$G2_Y_MIN-$G2_Y_MAX"
    printf "%-12s  %-16s  %-16s\n" "Gear 3" "$G3_X_MIN-$G3_X_MAX" "$G3_Y_MIN-$G3_Y_MAX"
    printf "%-12s  %-16s  %-16s\n" "Gear 4" "$G4_X_MIN-$G4_X_MAX" "$G4_Y_MIN-$G4_Y_MAX"
    printf "%-12s  %-16s  %-16s\n" "Gear 5" "$G5_X_MIN-$G5_X_MAX" "$G5_Y_MIN-$G5_Y_MAX"
    printf "%-12s  %-16s  %-16s\n" "Gear 6" "$G6_X_MIN-$G6_X_MAX" "$G6_Y_MIN-$G6_Y_MAX"
    printf "%-12s  %-16s  %-16s\n" "Reverse" "$REV_X_MIN-$REV_X_MAX" "$REV_Y_MIN-$REV_Y_MAX"
    printf "%-12s  %-16s  %-16s\n" "Neutral" "$NEU_X_MIN-$NEU_X_MAX" "$NEU_Y_MIN-$NEU_Y_MAX"

    echo ""
    echo "$(bold "Calculated thresholds:")"
    echo "  X_LOW  = $X_LOW  (left/center boundary -- left max: $left_x_max, center min: $center_x_min)"
    echo "  X_HIGH = $X_HIGH  (center/right boundary -- center max: $center_x_max, right min: $right_x_min)"
    echo "  Y_LOW  = $Y_LOW  (down/neutral boundary -- down max: $down_y_max, neutral min: $NEU_Y_MIN)"
    echo "  Y_HIGH = $Y_HIGH  (neutral/up boundary -- neutral max: $NEU_Y_MAX, up min: $up_y_min)"
    echo ""
    echo "$(bold "Neutral zone (with +/-${MARGIN} margin):")"
    echo "  NEUTRAL_X_MIN = $NEU_X_MIN_TH"
    echo "  NEUTRAL_X_MAX = $NEU_X_MAX_TH"
    echo "  NEUTRAL_Y_MIN = $NEU_Y_MIN_TH"
    echo "  NEUTRAL_Y_MAX = $NEU_Y_MAX_TH"
fi

# --- Apply thresholds to config.h ---
SCRIPT_DIR="$(dirname "$0")"
CONFIG_FILE="$SCRIPT_DIR/src/config.h"

print_new_values() {
    echo "$(bold "New config.h values:")"
    echo "$(green "─────────────────────────────────────────")"
    cat << NEWVALS
#define X_LOW   $X_LOW
#define X_HIGH  $X_HIGH
#define Y_LOW   $Y_LOW
#define Y_HIGH  $Y_HIGH

#define NEUTRAL_X_MIN  $NEU_X_MIN_TH
#define NEUTRAL_X_MAX  $NEU_X_MAX_TH
#define NEUTRAL_Y_MIN  $NEU_Y_MIN_TH
#define NEUTRAL_Y_MAX  $NEU_Y_MAX_TH

#define HANDBRAKE_MODE  $HANDBRAKE_MODE
NEWVALS
    echo "$(green "─────────────────────────────────────────")"
}

show_diff() {
    local defines=(X_LOW X_HIGH Y_LOW Y_HIGH NEUTRAL_X_MIN NEUTRAL_X_MAX NEUTRAL_Y_MIN NEUTRAL_Y_MAX HANDBRAKE_MODE)
    local new_vals=("$X_LOW" "$X_HIGH" "$Y_LOW" "$Y_HIGH" "$NEU_X_MIN_TH" "$NEU_X_MAX_TH" "$NEU_Y_MIN_TH" "$NEU_Y_MAX_TH" "$HANDBRAKE_MODE")
    local has_diff=false

    for i in "${!defines[@]}"; do
        local name="${defines[$i]}"
        local new="${new_vals[$i]}"
        local old
        old=$(grep -E "^#define\s+${name}\s+" "$CONFIG_FILE" | awk '{print $3}')
        if [[ "$old" != "$new" ]]; then
            if ! $has_diff; then
                echo ""
                echo "$(bold "Changes:")"
                has_diff=true
            fi
            printf "  %-18s  $(red "%s") -> $(green "%s")\n" "$name" "$old" "$new"
        fi
    done

    if ! $has_diff; then
        echo ""
        echo "$(green "No changes") -- config.h already has these values."
        return 1
    fi
    return 0
}

apply_config() {
    local defines=(X_LOW X_HIGH Y_LOW Y_HIGH NEUTRAL_X_MIN NEUTRAL_X_MAX NEUTRAL_Y_MIN NEUTRAL_Y_MAX HANDBRAKE_MODE)
    local new_vals=("$X_LOW" "$X_HIGH" "$Y_LOW" "$Y_HIGH" "$NEU_X_MIN_TH" "$NEU_X_MAX_TH" "$NEU_Y_MIN_TH" "$NEU_Y_MAX_TH" "$HANDBRAKE_MODE")

    # BSD sed (macOS) requires -i '' while GNU sed uses -i
    local sed_inplace=(sed -i)
    if sed --version 2>/dev/null | grep -q GNU; then
        sed_inplace=(sed -i)
    else
        sed_inplace=(sed -i '')
    fi

    for i in "${!defines[@]}"; do
        local name="${defines[$i]}"
        local new="${new_vals[$i]}"
        "${sed_inplace[@]}" "s/^#define  *${name}  .*/#define ${name}  ${new}/" "$CONFIG_FILE"
    done
}

offer_apply() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        echo ""
        print_new_values
        echo ""
        echo "$(yellow "Warning:") $CONFIG_FILE not found -- cannot apply automatically."
        return
    fi

    echo ""
    print_new_values

    if ! show_diff; then
        return
    fi

    echo ""
    echo -n "$(bold "Apply these values to config.h?") [y/N] "
    read -r apply_answer
    if [[ "$apply_answer" =~ ^[Yy]$ ]]; then
        apply_config
        echo "$(green "Done") -- values written to $CONFIG_FILE"

        echo ""
        echo -n "$(bold "Build and flash firmware now?") [Y/n] "
        read -r flash_answer
        if [[ ! "$flash_answer" =~ ^[Nn]$ ]]; then
            echo ""
            pio run -t upload
        else
            echo "Run manually: pio run -t upload"
        fi
    else
        echo "Not applied. You can copy the values manually."
    fi
}

# =============================================================================
# Live test
# =============================================================================

echo ""
print_new_values

echo ""
echo -n "$(bold "Test these thresholds live?") Move the stick and see gear detection in real-time. [y/N] "
read -r answer
if [[ ! "$answer" =~ ^[Yy]$ ]]; then
    offer_apply
    exit 0
fi

# --- Gear detection using the just-calculated thresholds ---
# Mirrors firmware detectGear() from main.cpp
detect_gear() {
    local x=$1 y=$2 rev=$3

    if (( HANDBRAKE_MODE )); then
        # Handbrake mode: only detect down position
        if (( y <= Y_LOW )); then echo "HB"; else echo "N"; fi
        return
    fi

    if (( rev == 1 )); then
        if (( x >= X_HIGH && y <= Y_LOW )); then echo "R"; return; fi
        echo "N"; return
    fi

    if (( x >= NEU_X_MIN_TH && x <= NEU_X_MAX_TH &&
          y >= NEU_Y_MIN_TH && y <= NEU_Y_MAX_TH )); then
        echo "N"; return
    fi

    local up=0 down=0
    (( y >= Y_HIGH )) && up=1
    (( y <= Y_LOW )) && down=1

    if (( !up && !down )); then echo "N"; return; fi

    if (( up )); then
        if (( x <= X_LOW )); then echo "1"; return; fi
        if (( x >= X_HIGH )); then echo "5"; return; fi
        echo "3"; return
    fi

    if (( down )); then
        if (( x <= X_LOW )); then echo "2"; return; fi
        if (( x >= X_HIGH )); then echo "6"; return; fi
        echo "4"; return
    fi

    echo "N"
}

# --- Rendering ---
ANSI_BOLD='\033[1m'
ANSI_GREEN='\033[1;32m'
ANSI_RESET='\033[0m'

gear_cell() {
    local label=$1 current=$2
    if [[ "$label" == "$current" ]]; then
        printf "${ANSI_GREEN}${ANSI_BOLD}[ %s ]${ANSI_RESET}" "$label"
    else
        printf "  %s  " "$label"
    fi
}

# Bottom-right cell shows 6 or R depending on reverse button
gear_cell_6r() {
    local current=$1
    if [[ "$current" == "6" ]]; then
        printf "${ANSI_GREEN}${ANSI_BOLD}[ 6 ]${ANSI_RESET}"
    elif [[ "$current" == "R" ]]; then
        printf "${ANSI_GREEN}${ANSI_BOLD}[ R ]${ANSI_RESET}"
    else
        printf " 6/R "
    fi
}

draw_monitor() {
    local x=$1 y=$2 rev=$3 gear=$4

    printf '\033[H'

    if (( HANDBRAKE_MODE )); then
        printf "${ANSI_BOLD}Driving Force Shifter -- Live Test (HANDBRAKE)${ANSI_RESET}    Y: %-4s\n" "$y"
        printf "\n"
        if [[ "$gear" == "HB" ]]; then
            printf "    ┌───────────────────────┐\n"
            printf "    │                       │\n"
            printf "    │   ${ANSI_GREEN}${ANSI_BOLD}[ HANDBRAKE ON ]${ANSI_RESET}    │\n"
            printf "    │                       │\n"
            printf "    └───────────────────────┘\n"
        else
            printf "    ┌───────────────────────┐\n"
            printf "    │                       │\n"
            printf "    │     handbrake off     │\n"
            printf "    │                       │\n"
            printf "    └───────────────────────┘\n"
        fi
        printf "\n"
        printf "    Push stick down to activate\n"
        printf "    Y_LOW threshold: %s\n" "$Y_LOW"
        printf "    Press Ctrl+C to quit\n"
        return
    fi

    printf "${ANSI_BOLD}Driving Force Shifter -- Live Test${ANSI_RESET}             X: %-4s  Y: %-4s  Rev: %s\n" "$x" "$y" "$rev"
    printf "\n"

    local g1 g2 g3 g4 g5 gN g6r
    g1=$(gear_cell "1" "$gear")
    g2=$(gear_cell "2" "$gear")
    g3=$(gear_cell "3" "$gear")
    g4=$(gear_cell "4" "$gear")
    g5=$(gear_cell "5" "$gear")
    gN=$(gear_cell "N" "$gear")
    g6r=$(gear_cell_6r "$gear")

    printf "    ┌─────────┬─────────┬─────────┐\n"
    printf "    │         │         │         │\n"
    printf "    │  %b  │  %b  │  %b  │  UP\n" "$g1" "$g3" "$g5"
    printf "    │         │         │         │\n"
    printf "    ├─────────┼─────────┼─────────┤\n"
    printf "    │         │         │         │\n"
    printf "    │         │  %b  │         │\n" "$gN"
    printf "    │         │         │         │\n"
    printf "    ├─────────┼─────────┼─────────┤\n"
    printf "    │         │         │         │\n"
    printf "    │  %b  │  %b  │  %b  │  DOWN\n" "$g2" "$g4" "$g6r"
    printf "    │         │         │         │\n"
    printf "    └─────────┴─────────┴─────────┘\n"
    printf "      LEFT      CENTER    RIGHT\n"
    printf "\n"

    local gear_label="Neutral"
    case "$gear" in
        [1-6]) gear_label="Gear $gear" ;;
        R)     gear_label="Reverse" ;;
    esac
    printf "    Current gear: ${ANSI_GREEN}${ANSI_BOLD}%s${ANSI_RESET}        \n" "$gear_label"
    printf "\n"
    printf "    Thresholds: X_LOW=%s X_HIGH=%s Y_LOW=%s Y_HIGH=%s\n" "$X_LOW" "$X_HIGH" "$Y_LOW" "$Y_HIGH"
    printf "    Press Ctrl+C to quit\n"
}

# --- Ctrl+C handling ---
# Trap INT to break the read loop cleanly, then run offer_apply without
# leftover signal interference.
monitor_stopped=false
stop_monitor() {
    monitor_stopped=true
}
trap stop_monitor INT

restore_terminal() {
    printf '\033[?25h'
    tput sgr0 2>/dev/null || true
    clear
}

printf '\033[?25l'
clear
draw_monitor "----" "----" "-" "N"

while ! $monitor_stopped && IFS= read -r line; do
    if [[ "$line" =~ \[CAL\].*X:\ *([0-9-]+).*Y:\ *([0-9]+).*Rev:\ *([0-9-]+) ]]; then
        x="${BASH_REMATCH[1]}"
        y="${BASH_REMATCH[2]}"
        rev="${BASH_REMATCH[3]}"
        gear=$(detect_gear "$x" "$y" "$rev")
        draw_monitor "$x" "$y" "$rev" "$gear"
    fi
done < "$PORT"

# Reset trap so offer_apply's read works normally
trap - INT
restore_terminal
offer_apply
