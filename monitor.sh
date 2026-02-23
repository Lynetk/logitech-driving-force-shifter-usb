#!/usr/bin/env bash
#
# Live gear monitor for Driving Force Shifter USB Adapter
#
# Reads [CAL] serial output and displays a real-time ASCII H-pattern gate
# with the current gear highlighted. Gear detection logic mirrors the
# firmware's detectGear() in main.cpp using thresholds from config.h.
#
# Usage: ./monitor.sh [/dev/ttyACMx]

set -euo pipefail

BAUD=115200
CONFIG_FILE="$(dirname "$0")/src/config.h"

# --- Color helpers ---
bold() { printf '\033[1m%s\033[0m' "$*"; }
green() { printf '\033[1;32m%s\033[0m' "$*"; }
yellow() { printf '\033[1;33m%s\033[0m' "$*"; }
red() { printf '\033[1;31m%s\033[0m' "$*"; }

# --- Parse thresholds from config.h ---
read_define() {
    local name=$1
    local val
    val=$(grep -E "^#define\s+${name}\s+" "$CONFIG_FILE" | awk '{print $3}')
    if [[ -z "$val" ]]; then
        echo "$(red "Error:") Could not read #define $name from $CONFIG_FILE" >&2
        exit 1
    fi
    echo "$val"
}

if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "$(red "Error:") Config file not found: $CONFIG_FILE"
    exit 1
fi

X_LOW=$(read_define X_LOW)
X_HIGH=$(read_define X_HIGH)
Y_LOW=$(read_define Y_LOW)
Y_HIGH=$(read_define Y_HIGH)
NEUTRAL_X_MIN=$(read_define NEUTRAL_X_MIN)
NEUTRAL_X_MAX=$(read_define NEUTRAL_X_MAX)
NEUTRAL_Y_MIN=$(read_define NEUTRAL_Y_MIN)
NEUTRAL_Y_MAX=$(read_define NEUTRAL_Y_MAX)

# --- Detect serial port ---
# Linux: /dev/ttyACM*  macOS: /dev/tty.usbmodem*
detect_port() {
    local ports=()
    for p in /dev/ttyACM* /dev/tty.usbmodem*; do
        [[ -e "$p" ]] && ports+=("$p")
    done
    if [[ ${#ports[@]} -eq 0 ]]; then
        echo "$(red "Error:") No serial device found (/dev/ttyACM* or /dev/tty.usbmodem*)."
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
    line=$(timeout 2 head -n 1 "$PORT" 2>/dev/null) || true
    if [[ "$line" =~ \[CAL\] ]]; then
        connected=true
        break
    fi
done
if $connected; then
    echo "$(green "OK") — receiving [CAL] data"
else
    echo "$(red "FAILED")"
    echo ""
    echo "No [CAL] data received from $PORT."
    echo "Make sure the Driving Force Shifter firmware is flashed and running."
    echo "Try: pio device monitor  — do you see [CAL] lines?"
    exit 1
fi

# --- Gear detection (mirrors firmware detectGear()) ---
# Includes same-row lateral shift protection (must pass through neutral
# before shifting e.g. 1→3→5 or 2→4→6).
current_gear="N"
passed_through_neutral=true

detect_gear() {
    local x=$1 y=$2 rev=$3

    # When reverse button is pressed, only allow reverse or neutral
    if (( rev == 1 )); then
        if (( x >= X_HIGH && y <= Y_LOW )); then echo "R"; else echo "N"; fi
        return
    fi

    # Check neutral rest zone first
    if (( x >= NEUTRAL_X_MIN && x <= NEUTRAL_X_MAX &&
          y >= NEUTRAL_Y_MIN && y <= NEUTRAL_Y_MAX )); then
        echo "N"; return
    fi

    local up=0 down=0
    (( y >= Y_HIGH )) && up=1
    (( y <= Y_LOW )) && down=1

    # Dead zone between Y_LOW and Y_HIGH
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

detect_gear_with_protection() {
    local raw_gear
    raw_gear=$(detect_gear "$1" "$2" "$3")

    if [[ "$raw_gear" == "N" ]]; then
        passed_through_neutral=true
    fi

    if [[ "$raw_gear" != "$current_gear" && "$raw_gear" != "N" && "$current_gear" != "N" ]] && ! $passed_through_neutral; then
        if [[ "$raw_gear" != "R" ]]; then
            local raw_num cur_num
            raw_num=$raw_gear
            cur_num=$current_gear
            if [[ "$cur_num" =~ ^[0-9]+$ && "$raw_num" =~ ^[0-9]+$ ]]; then
                if (( raw_num % 2 == cur_num % 2 )); then
                    raw_gear="$current_gear"
                fi
            fi
        fi
    fi

    if [[ "$raw_gear" != "$current_gear" ]]; then
        current_gear="$raw_gear"
        [[ "$current_gear" != "N" ]] && passed_through_neutral=false
    fi

    echo "$current_gear"
}

# --- Rendering ---
BOLD='\033[1m'
GREEN='\033[1;32m'
RESET='\033[0m'

gear_cell() {
    local label=$1 current=$2
    if [[ "$label" == "$current" ]]; then
        printf "${GREEN}${BOLD}[ %s ]${RESET}" "$label"
    else
        printf "  %s  " "$label"
    fi
}

# Bottom-right cell shows 6 or R depending on reverse button
gear_cell_6r() {
    local current=$1
    if [[ "$current" == "6" ]]; then
        printf "${GREEN}${BOLD}[ 6 ]${RESET}"
    elif [[ "$current" == "R" ]]; then
        printf "${GREEN}${BOLD}[ R ]${RESET}"
    else
        printf " 6/R "
    fi
}

draw_display() {
    local x=$1 y=$2 rev=$3 gear=$4

    # Cursor home — redraws in place without flicker
    printf '\033[H'

    # Header
    printf "${BOLD}Driving Force Shifter — Live Monitor${RESET}          X: %-4s  Y: %-4s  Rev: %s\n" "$x" "$y" "$rev"
    printf "\n"

    # Build gear cells
    local g1 g2 g3 g4 g5 gN g6r
    g1=$(gear_cell "1" "$gear")
    g2=$(gear_cell "2" "$gear")
    g3=$(gear_cell "3" "$gear")
    g4=$(gear_cell "4" "$gear")
    g5=$(gear_cell "5" "$gear")
    gN=$(gear_cell "N" "$gear")
    g6r=$(gear_cell_6r "$gear")

    # H-pattern grid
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

    # Current gear label
    local gear_label="Neutral"
    case "$gear" in
        [1-6]) gear_label="Gear $gear" ;;
        R)     gear_label="Reverse" ;;
    esac
    printf "    Current gear: ${GREEN}${BOLD}%s${RESET}        \n" "$gear_label"
    printf "\n"
    printf "    Thresholds: X_LOW=%s X_HIGH=%s Y_LOW=%s Y_HIGH=%s\n" "$X_LOW" "$X_HIGH" "$Y_LOW" "$Y_HIGH"
    printf "    Press Ctrl+C to quit\n"
}

# --- Cleanup ---
cleanup() {
    # Show cursor, reset terminal
    printf '\033[?25h'
    tput sgr0 2>/dev/null || true
    clear
    echo "Monitor stopped."
}
trap cleanup EXIT

# --- Main loop ---
# Hide cursor and clear screen
printf '\033[?25l'
clear

# Initial draw with placeholder values
draw_display "----" "----" "-" "N"

# Read serial and update display
while IFS= read -r line; do
    if [[ "$line" =~ \[CAL\].*X:\ *([0-9]+).*Y:\ *([0-9]+).*Rev:\ *([0-9]+) ]]; then
        x="${BASH_REMATCH[1]}"
        y="${BASH_REMATCH[2]}"
        rev="${BASH_REMATCH[3]}"
        gear=$(detect_gear_with_protection "$x" "$y" "$rev")
        draw_display "$x" "$y" "$rev" "$gear"
    fi
done < "$PORT"
