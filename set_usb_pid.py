# PlatformIO pre-build script
# Reads HANDBRAKE_MODE from config.h and sets USB_PID accordingly.
# Shifter mode (0) = 0x80C3, Handbrake mode (1) = 0x80C4.
# Different PIDs prevent Windows from caching the wrong HID descriptor
# when switching between modes.

Import("env")

with open("src/config.h") as f:
    for line in f:
        parts = line.split()
        if len(parts) >= 3 and parts[0] == "#define" and parts[1] == "HANDBRAKE_MODE":
            if parts[2] == "1":
                env.Append(CPPDEFINES=[("USB_PID", "0x80C4")])
            break
