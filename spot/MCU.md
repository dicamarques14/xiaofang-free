# The Spot's microcontroller

Read from the stock app (`iSC3S`, firmware 2.4.9.6) and from serial logs of one camera, 2026-12-30. "Seen" means it appears in
those logs (not published). "Code only" means it was read in the program and never tried on this camera.

## Link

`/dev/ttyS1`, 57600 8N1. A frame is: start byte, data length, command, data, sum of all bytes before it (low 8 bits).
The start byte is `FE` towards the microcontroller and `EF` from it.

## Commands to the microcontroller

| Command | Data | Meaning | Status |
|---|---|---|---|
| `01`, `0E`, `0A`, `08`, `0B` | see `src/mcu.c` | key exchange; needed after each start | in use |
| `2A` | 2 bytes, high byte first | watchdog feed. The stock app sends 3000 (its "1500" times 2) every 15 s | in use |
| `2A` | `00 01` | restart the board; the stock app uses it for every restart | code only |
| `2A` | `00 00` | set while the stock app downloads and writes new firmware, so most likely watchdog off | code only |
| `2C` | none | asks for an identification number, not for the light. The stock app prints the answer as `get abcd 1` or `2` | seen |
| `0F` | `01 16 5A` | set the light threshold, once per start. The answer is the light now: `0F` or `1F` | in use |
| `0F` | `00 00 00` | labelled "get photosensitive value"; the answer should be `0F` or `1F` with one byte | code only; the factory test program (`singleBoadTest`) uses it |
| `0F` | `01 01 01 01 02` | labelled "set light sensor threshold", five-byte form | code only, not called |
| `0F` | `00 00` or five zeros | other light queries, purpose unclear | code only, not called |
| `0C` | none | sent just before one kind of restart; purpose unclear | code only |
| `10`, `11` | none | battery voltage, battery charging | code only, not called; the Spot has no battery |
| `02`, `04`, `05`, `06`, `07` | various | motor: move, sweep, speed, position, calibrate | `02` and `05` seen; the Spot has no motor, other models do |

## Messages from the microcontroller

| Message | Meaning |
|---|---|
| `EF 00 0F FE` | it is light (the stock app closes the IR-cut filter: day) |
| `EF 00 1F 0E` | it is dark (the stock app opens the filter: night) |
| `0F` or `1F` with 1 byte | light sensor value |
| `EF 00 22 11` | key exchange missing: the stock app then marks the link as not confirmed |
| `EF 00 2B 1A` | feed accepted |
| `02`, `05` and others | motor answers |

`0F` appears in a daytime start and `1F` in the evening starts of 2026-12-25, which fits.

## What it means for us

- Light sensor: `0F` or `1F` comes once after the threshold command and then only when the light changes, so silence means
  no change. `mcu` keeps the last report in `/tmp/xf/light` and `ir-led.sh` follows it. The image method decides when there
  is no report, or when the sensor says day but the picture is dark. Works on the camera since 2026-12-30 13:45 (`light: night` when covered, `light: day` after).
- Restart: `restart.sh` closes the files, then has `mcu` send `2A 00 01`, with `reboot` as the way out. After the updates of
  2026-12-30 (12:50 and about 13:40) the log shows only a normal `reboot`, which worked without `System halted`, and no
  `restarting the board` from `mcu`. So `2A 00 01` is still untried on the camera, and why `mcu` was not asked is not known.
- `mcu` repeats the key exchange at once on `22`. On the camera, but `22` has not come since.
- The toolchain's time functions fail on kernel 2.6.35 without a word. Until 12:50 on 2026-12-30 this left `mcu` without a clock:
  late answers, endless waits and restarts. It now uses the raw 32-bit call, and `build-mcu.sh` refuses the others.
- The motion sensor, speaker amplifier, lights and IR LEDs are on the main chip's pins, not here.
- No command to update the microcontroller's own firmware was found in the stock app.
- Do not try unknown command numbers: a wrong one could change stored settings, and there is no way to restore them.
