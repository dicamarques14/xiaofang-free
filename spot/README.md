# xiaofang-free on the iSmartAlarm Spot (iSC5)

Runs xiaofang-free 1.4.7 on the iSmartAlarm Spot, a close relative of the first XiaoFang. It works from a card, or from the
camera's own flash without a card.

**Tried on one camera only, with stock firmware 2.4.9.6. Other versions are refused by the flash installer. Never flash
XiaoFang or Wyze firmware on a Spot: the images examined have no driver for its Wi-Fi chip.**

| | |
|---|---|
| Chip | Sonix SN98601, 64 MB RAM, 16 MB flash, kernel 2.6.35.12 |
| Sensor | AR0130, 1280x720 |
| Wi-Fi | Broadcom BCM43143 behind a USB hub (`bcmdhd`) |
| Microcontroller | on `/dev/ttyS1`: watchdog and light sensor, see [MCU.md](MCU.md) |

## What is different from the XiaoFang

- `src/video.c`: 1280x720 and 640x360, and the standard 68-byte `v4l2_buffer`.
- `src/mcu.c`: does the microcontroller's key exchange, feeds its watchdog and reads the light sensor. Without it the camera
  restarts about every 5 minutes. The key is read from the camera's own copy of the stock app and is not in this repository.
- `src/play.c`: plays sounds on the speaker.
- `setup-ap.sh`: open network `spot-setup` to choose the Wi-Fi at `http://192.168.4.1`. It opens from the page, or by itself
  when no Wi-Fi is set or none is joined in 3.5 minutes. **What is typed there travels unencrypted**, and while the camera has
  no user, the first person to open the page creates it.
- Reset button: hold 5 to 15 s to open the setup network, 17 to 30 s to erase the settings. See [BUTTON.md](BUTTON.md).
- Night vision follows the light sensor, and the image when the sensor gives no report.
- From flash the page is plain HTTP: there is no room for the HTTPS program.

| GPIO | Use |
|---|---|
| 2 | reset button, 0 = pressed |
| 3 / 6 | red / green light |
| 5 | speaker amplifier |
| 10 | motion sensor (PIR), 1 = motion |
| 11 | IR LEDs and IR-cut filter together, 1 = night |

Light: steady green = connected, blinking green = connecting, blinking red = starting, steady red = no Wi-Fi, red and green
in turn, 1 s each = setup network open, the same but very fast = the Wi-Fi chip did not start: unplug the camera for
30 seconds.

## Build

The programs are not in the repository. On Linux:

1. Copy `dropbearmulti`, `settz` and `tlsd` from `xiaofang/bin/` of a xiaofang-free 1.4.7 release to `card/xiaofang/bin/`.
2. Run `bash build-video.sh` first (it downloads the toolchain, 82 MB), then `bash build-mcu.sh` and `bash build-play.sh`.

## Install

**In flash there is a risk of losing the camera. Make a copy of the whole flash first and keep a serial cable at hand.**

1. Copy the contents of `card/` to a FAT32 card, with the `wifi.txt` of the xiaofang-free release. Start the camera with it,
   create the user and switch SSH on.
2. To run without the card: `bash flash/check.sh ADDRESS`, then `bash flash/install.sh ADDRESS`. Only `/etc` is written.
   The first run reads the stock boot script from the camera and stops if it is not the expected one.
3. Later updates: `bash flash/update.sh ADDRESS`. If the camera cannot be reached, `bash flash/make-card.sh` prepares a card
   that updates it.

After three starts in a row shorter than 3 minutes the camera runs the stock app once.

## Tests on the PC

`test-boot.sh`, `test-setup-ap.sh`, `test-night.sh`, `test-button-sim.sh`, `flash/test-install.sh`, `flash/test-update.sh`. `build-mcu.sh` runs
`test-mcu.py`. `flash/test-install.sh` needs the stock boot script read by `install.sh`.

## Known gaps

- Sometimes the Wi-Fi chip does not start at power on, mostly with a serial adapter connected. Unplug the camera and the
  adapter for 30 seconds, then start without the adapter.
- Choosing a Wi-Fi through the setup network, and its opening by itself, were only simulated.
- The fast light for a missing Wi-Fi chip was only simulated.
- Erasing the settings with the button was only simulated. Opening the setup network with it was tried on the camera.
- Address about 33 s after a restart. A start from power off was not measured.
- The date on the video is off. HTTPS works only from the card.
- The toolchain's time functions fail silently on this kernel. Use the workarounds in `mcu.c` and `video.c`.

Based on xiaofang-free by Eris Fernandes, MIT licence. Made with the help of an AI assistant (Claude) and tested on a real camera.
