/* Plays a 16-bit mono 8000 Hz WAV on the iSmartAlarm Spot speaker, without alsa-lib.
   Usage: play file.wav [volume 0-31]
   The mixer values are the ones the stock app (firmware 2.4.9.6) writes: mute 0, gain switch 1, gain = highest - 14.
   A larger volume gives a smaller gain number. The amplifier pin (GPIO 5) is switched by the caller. */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <sound/asound.h>

static void hw_mask(struct snd_pcm_hw_params *p, int var, unsigned val) {
  struct snd_mask *m = &p->masks[var - SNDRV_PCM_HW_PARAM_FIRST_MASK];
  memset(m, 0, sizeof *m); m->bits[val >> 5] = 1u << (val & 31);
}
static void hw_int(struct snd_pcm_hw_params *p, int var, unsigned val) {
  struct snd_interval *i = &p->intervals[var - SNDRV_PCM_HW_PARAM_FIRST_INTERVAL];
  memset(i, 0, sizeof *i); i->min = i->max = val; i->integer = 1;
}

/* below_top: value counted down from the highest one, otherwise the value itself */
static void ctl_set(int fd, const char *name, long val, int below_top) {
  struct snd_ctl_elem_info in; memset(&in, 0, sizeof in);
  in.id.iface = SNDRV_CTL_ELEM_IFACE_MIXER; snprintf((char *)in.id.name, sizeof in.id.name, "%s", name);
  if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_INFO, &in) < 0) { printf("%s: %s\n", name, strerror(errno)); return; }
  int list = in.type == SNDRV_CTL_ELEM_TYPE_ENUMERATED;
  long lo = 0, hi = 1;
  if (list) hi = (long)in.value.enumerated.items - 1;
  else if (in.type == SNDRV_CTL_ELEM_TYPE_INTEGER) { lo = in.value.integer.min; hi = in.value.integer.max; }
  if (below_top) val = hi - val;
  if (val < lo) val = lo;
  if (val > hi) val = hi;
  struct snd_ctl_elem_value v; memset(&v, 0, sizeof v); v.id = in.id;
  for (unsigned i = 0; i < in.count && i < 128; i++) {
    if (list) v.value.enumerated.item[i] = val; else v.value.integer.value[i] = val;
  }
  if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_WRITE, &v) < 0) printf("%s: %s\n", name, strerror(errno));
  else printf("%s = %ld (range %ld..%ld)\n", name, val, lo, hi);
}

int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "usage: play file.wav [volume 0-31]\n"); return 2; }
  int vol = argc > 2 ? atoi(argv[2]) : 14;
  setvbuf(stdout, 0, _IONBF, 0);
  alarm(30);   /* never hang on a driver that does not consume */

  FILE *f = fopen(argv[1], "rb");
  if (!f) { perror(argv[1]); return 1; }
  unsigned char h[12], c[8], fmt[16]; int have = 0;
  if (fread(h, 1, 12, f) != 12 || memcmp(h, "RIFF", 4) || memcmp(h + 8, "WAVE", 4)) { fprintf(stderr, "not a WAV file\n"); return 1; }
  long left = 0;
  for (;;) {
    if (fread(c, 1, 8, f) != 8) { fprintf(stderr, "no sound data\n"); return 1; }
    unsigned long n = c[4] | c[5] << 8 | c[6] << 16 | (unsigned long)c[7] << 24;
    if (!memcmp(c, "data", 4)) { left = n; break; }
    long skip = n + (n & 1);
    if (!memcmp(c, "fmt ", 4) && n >= 16) { if (fread(fmt, 1, 16, f) != 16) return 1; have = 1; skip -= 16; }
    if (fseek(f, skip, SEEK_CUR)) return 1;
  }
  if (!have || fmt[0] != 1 || fmt[2] != 1 || (fmt[4] | fmt[5] << 8) != 8000 || fmt[14] != 16) {
    fprintf(stderr, "only 16-bit mono 8000 Hz\n"); return 1;
  }

  int fd = open("/dev/snd/pcmC0D0p", O_WRONLY | O_NONBLOCK);   /* do not wait if something else holds it */
  if (fd < 0) { perror("/dev/snd/pcmC0D0p"); return 1; }
  fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK);
  int m = open("/dev/snd/controlC0", O_RDWR);
  if (m < 0) perror("/dev/snd/controlC0");
  else {
    ctl_set(m, "PCM Playback Mute-Switch", 0, 0);
    ctl_set(m, "PCM Playback Gain-Switch", 1, 0);
    ctl_set(m, "PCM Playback Gain", vol, 1);
    close(m);
  }

  struct snd_pcm_hw_params p; memset(&p, 0, sizeof p);
  for (int i = 0; i <= SNDRV_PCM_HW_PARAM_LAST_MASK - SNDRV_PCM_HW_PARAM_FIRST_MASK; i++) memset(&p.masks[i], 0xff, sizeof p.masks[i]);
  for (int i = 0; i <= SNDRV_PCM_HW_PARAM_LAST_INTERVAL - SNDRV_PCM_HW_PARAM_FIRST_INTERVAL; i++) p.intervals[i].max = ~0u;
  p.rmask = ~0u;
  hw_mask(&p, SNDRV_PCM_HW_PARAM_ACCESS, SNDRV_PCM_ACCESS_RW_INTERLEAVED);
  hw_mask(&p, SNDRV_PCM_HW_PARAM_FORMAT, SNDRV_PCM_FORMAT_S16_LE);
  hw_int(&p, SNDRV_PCM_HW_PARAM_CHANNELS, 1);
  hw_int(&p, SNDRV_PCM_HW_PARAM_RATE, 8000);
  if (ioctl(fd, SNDRV_PCM_IOCTL_HW_PARAMS, &p) < 0) { perror("sound format"); return 1; }
  if (ioctl(fd, SNDRV_PCM_IOCTL_PREPARE) < 0) { perror("prepare"); return 1; }

  short buf[512]; long sent = 0; int fails = 0;
  while (left > 1) {
    size_t want = left < (long)sizeof buf ? (size_t)left / 2 : sizeof buf / 2;
    size_t got = fread(buf, 2, want, f);
    if (!got) break;
    left -= got * 2;
    size_t done = 0;
    while (done < got) {
      struct snd_xferi x = { .buf = buf + done, .frames = got - done };
      if (ioctl(fd, SNDRV_PCM_IOCTL_WRITEI_FRAMES, &x) < 0) {
        if (errno == EPIPE && fails++ < 20 && ioctl(fd, SNDRV_PCM_IOCTL_PREPARE) == 0) continue;   /* ran dry */
        perror("write"); return 1;
      }
      done += x.result; sent += x.result;
    }
  }
  if (ioctl(fd, SNDRV_PCM_IOCTL_DRAIN) < 0) perror("drain");
  printf("played %ld samples (%ld.%ld s)\n", sent, sent / 8000, sent % 8000 / 800);
  return 0;
}
