# Newer kernel: study of 2026-12-30

Research only. Nothing was built or tried on the camera.

**Conclusion: keep 2.6.35.12.** A newer kernel could probably reach a shell and Wi-Fi, but not video: the drivers for the
image processor, AR0130 sensor, H.264 encoder and audio exist only as binaries tied to 2.6.35.12.

## Found

- No SN986xx support in mainline Linux, OpenWrt or OpenIPC. No Sonix kernel newer than 2.6.35.12 was found.
- Source of the 2.6.35.12 kernel, with SN98601 configurations: https://github.com/RiRomain/XN986
- More SDK parts: https://github.com/GrumpyMeow/XiaomiXiaofangFirmware
- Timer, interrupts and GPIO look close to Faraday drivers that mainline has. Clock, UART, SPI, flash, I2C, DMA and the USB
  glue have source but would need porting. The SD driver is a binary; a related one has source.
- Wi-Fi: mainline `brcmfmac` supports the BCM43143 over USB since 3.7 (firmware `brcm/brcmfmac43143.bin`, 397 KB).
  The source of `bcmdhd` 1.88.56.3 is in XN986 too.
- Whether a current kernel fits in the 3 MB partition was not measured.

## The practical way: an older toolchain

The toolchain in use (Bootlin `armv5-eabi--uclibc--stable-2026.08-1`) uses 64-bit time calls that 2.6.35 does not have.
`armv5-eabi--uclibc--stable-2024.02-1` (GCC 12.3, uClibc-ng 1.0.45) still has 32-bit time; the change came with 2024.05-1.
Not tried. Other calls newer than 2.6.35 can still fail.

## If a kernel is ever tried

- Load it into memory from U-Boot and start it there, with nothing written to flash. Whether this U-Boot can load from SD
  or serial is not confirmed.
- Never use `saveenv` or flash writes, and never put `FIRMWARE.bin` or `FIRMWARE_F.bin` on the card.
- The microcontroller resets a board that does not feed it, and may do so at the U-Boot prompt too.
- A patched 2.6.35.12 may accept the binary drivers, if its configuration matches the camera's. That is not known.
