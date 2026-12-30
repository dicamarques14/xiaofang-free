# Reset button

State on 2026-12-30: **on the camera since 14:27.** Pin confirmed (GPIO 2, 0 = pressed). Holding it about 8 s opened the setup
network. The 15 to 17 s gap was installed about 14:33. The reset was tried about 14:42: two
chimes, the setup network opened by itself, and the camera joined the Wi-Fi chosen there.

## What the stock app does (read from `iSC3S`, firmware 2.4.9.6)

- It checks the button about every 30 ms.
- Pressed for 10 checks (0.3 s or a little more): plays `dang.wav`, forgets the current Wi-Fi and starts pairing with the phone app.
- Pressed for 250 checks (7.5 s or a little more): deletes `/etc/config` and restarts, which is a factory reset.

## What ours does

The action happens on release, so holding too long by mistake can still be seen on the light. It is the action the
light was showing.

| Hold | Light while holding | Action on release |
|---|---|---|
| under 5 s | unchanged | nothing, so an accidental touch is harmless |
| 5 to 15 s | red and green in turn | open the setup network `spot-setup`, with a chime; nothing if it is already open |
| 15 to 17 s | fast red | nothing: the light needs a moment to show the change |
| 17 to 30 s | fast red | reset our settings, with two chimes, then restart |
| over 30 s | back to normal | nothing: a stuck button must not reset the camera |

Reset our settings means: remove the Wi-Fi details, the page user, the sessions, the SSH password and the SSH login keys.
Everything else goes back to its default. It keeps our software, the camera's SSH host key and its Wi-Fi address. After the
restart no Wi-Fi is set, so the setup network opens by itself and the page asks for a new user.
Until someone creates that user, anyone in range can: do it right after the reset.

It replaces the serial cable as the way back in after a forgotten password. Anyone who can touch the camera can use it,
as with any camera.

## How it works

- `card/xiaofang/button.sh`, started last by `start.sh all`, reads the pin (`PIN` at the top) about once a second, and about
  5 times a second while it is held. It never exports or sets a pin.
- It does nothing if the pin is missing, unreadable or an output, and a pin that is low at the start is ignored until released.
- The light goes through `ir-led.sh`, which reads `ap` or `reset` from `/tmp/xf/button`. It also shows with the light set to off.
- The reset writes `config.txt.reset.new`, checks it and renames it to `config.txt.reset`. Up to there a power cut or an error
  keeps the old settings. Then the sessions and login keys are removed and the file replaces `config.txt`. If the power goes
  in between, `start.sh` finishes the job at the next start, before anything reads the settings.
- The new `config.txt` holds one comment line, because `boot.sh` starts the stock app when the file is empty.
- The old values are deleted, not overwritten: traces can stay in the flash chip until jffs2 reuses the space.

## Tests

- `bash test-button-sim.sh`: PC only, about 10 s.
- `bash test-button.sh <camera address>`: reads the camera's pins for 40 s while you press the button. Changes nothing.

## Careful

- Holding the button while plugging in the power: the bootloader looks at pin 2 at that moment, and may then look for firmware
  on a card or start its rescue mode. Do not do this with a card that holds a `FIRMWARE.bin`.
