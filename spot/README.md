# xiaofang-free on the iSmartAlarm Spot (iSC5)

Local software for the iSmartAlarm Spot: video over RTSP, its own settings page, night vision, motion and sound, without the
cloud. It is xiaofang-free 1.4.7 adapted to this camera, a close relative of the first XiaoFang.

**[Download the card package](https://github.com/dicamarques14/xiaofang-free/releases/tag/spot-1.4.7-5)** (`xiaofang-free-1.4.7-spot5.zip`)

**Tried on one camera only, with stock firmware 2.4.9.6. This exact card package has not been started on a camera
yet, only simulated on a PC: earlier versions of it were.**

## First time, from a camera as it came

The camera runs from the card. Nothing in its memory changes: without the card it is a stock camera again.

You need a microSD card up to 32 GB, a wall charger (a computer's USB port can be too weak for the IR LEDs) and a 2.4 GHz
Wi-Fi network.

1. **Prepare the card.** Format it as FAT32 with one partition. Unpack the zip and copy its contents to the card. The card must
   show `snx_autorun.sh`, `wifi.txt` and the `xiaofang` folder at the top, not inside another folder.
2. **Write your Wi-Fi in `wifi.txt`** with a text editor: the name after `SSID=` and the password after `PASSWORD=`. `IP=` is
   optional, for a fixed address such as `192.168.1.50`. Or leave the file as it is and choose the Wi-Fi in step 5.
3. **Start the camera.** With the power off, put the card in, then plug it in. The change takes about 2 to 3 minutes. Leave it alone meanwhile.
4. **Look at the light.**

   | Light | Meaning |
   |---|---|
   | green, steady | connected: go on with step 6 |
   | green, blinking | connecting |
   | red, blinking | starting |
   | red and green in turn, 1 s each | setup network open: step 5 |
   | red, steady | not connected: name or password wrong, or no 2.4 GHz network |
   | red and green, very fast | the Wi-Fi chip did not start: unplug the camera for 30 seconds |

5. **Only without `wifi.txt`:** on the phone, join the network `spot-setup` (no password) and open `http://192.168.4.1`. Create the
   user, then choose your Wi-Fi. The camera restarts and joins it. **This network is open and not encrypted:** do it right
   away and use a password that you use nowhere else.
6. **Open the page.** Find the camera's address in your router, or in the file `endereco.txt` on the card, and open `http://ADDRESS`.
   Create the user and password at once: until then, anyone on your network can. The browser may warn about the camera's own certificate.
7. **Watch the video**, for example in VLC: `rtsp://USER:PASSWORD@ADDRESS/high` (1280x720) or `/low` (640x360).

Then block the camera's internet access in the router and never open a port to it from outside: its Linux is old and
cannot be updated. The card holds your Wi-Fi password, so treat it accordingly.

### If it does not work

- **The stock app keeps running:** check that the files are at the top of the card and that it is FAT32 with one partition. Some
  newer cameras (firmware 4.0.4.9, iSC5P) do not run software from a card and have another Wi-Fi chip. They do not work with this.
- **It does not connect:** `xiaofang/boot.log` on the card says how far it got. It contains your network's name, so remove
  that before sharing it. Put a corrected `wifi.txt` on the card to try again.
- **Forgotten password:** hold the reset button for 17 to 30 seconds, until the light has been fast red for a moment, and let go. Two chimes: the
  settings are erased and the setup network opens. See [BUTTON.md](BUTTON.md).
- **Back to stock:** unplug the camera and take the card out.

**Never flash XiaoFang or Wyze firmware on a Spot:** the images examined have no driver for its Wi-Fi chip.

## Optional: without a card

The software can also live in the camera's own memory. This needs a Linux computer, and only stock firmware 2.4.9.6 is accepted.

**There is a risk of losing the camera. Make a copy of the whole flash first and keep a serial cable at hand.**

1. Set the camera up from the card as above and switch SSH on in the page.
2. On the computer, get the sources and put the card package's files in them:

   ```
   git clone -b ismartalarm-spot https://github.com/dicamarques14/xiaofang-free.git
   cd xiaofang-free/spot
   unzip -o PATH/TO/xiaofang-free-1.4.7-spot5.zip -d card
   ```

3. `bash flash/check.sh ADDRESS`, then `bash flash/install.sh ADDRESS`. Only `/etc` is written. The first run reads the stock boot
   script from the camera and stops if it is not the expected one.
4. When it says `INSTALLED`, unplug the camera, take the card out and start it again.

Later updates: `bash flash/update.sh ADDRESS`. If the camera cannot be reached, `bash flash/make-card.sh` prepares a card that
updates it. After three starts in a row shorter than 3 minutes the camera runs the stock app once.

## The camera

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

## Build

The programs are not in the repository. On Linux:

1. Copy `dropbearmulti`, `settz`, `tlsd` and `video` from `xiaofang/bin/` of a xiaofang-free 1.4.7 release to `card/xiaofang/bin/`.
2. Run `bash build-video.sh` first (it downloads the toolchain, 82 MB), then `bash build-mcu.sh` and `bash build-play.sh`.
3. `bash make-release.sh` makes the card package in `dist/`.

## Tests on the PC

`test-boot.sh`, `test-setup-ap.sh`, `test-night.sh`, `test-button-sim.sh`, `flash/test-install.sh`, `flash/test-update.sh`. `build-mcu.sh` runs
`test-mcu.py`. `flash/test-install.sh` needs the stock boot script read by `install.sh`.

## Known gaps

- Sometimes the Wi-Fi chip does not start at power on, mostly with a serial adapter connected. Unplug the camera and the
  adapter for 30 seconds, then start without the adapter.
- The setup network opening by itself because the router is away was only simulated.
- The fast light for a missing Wi-Fi chip was only simulated.
- Address about 33 s after a restart. A start from power off was not measured.
- The date on the video is off. HTTPS works only from the card.
- The toolchain's time functions fail silently on this kernel. Use the workarounds in `mcu.c` and `video.c`.

Based on xiaofang-free by Eris Fernandes, MIT licence. Made with the help of an AI assistant (Claude) and tested on a real camera.
