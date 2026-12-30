/* iSmartAlarm Spot: keeps the microcontroller on /dev/ttyS1 from resetting the camera.
 *
 * Usage: mcu [port] [stock app] [folder]     runs for ever, messages on stderr
 *   <folder>/light     day or night, from the light sensor; absent while the microcontroller does not tell
 *   <folder>/mcu.pid   SIGUSR1 to it restarts the board at once (see restart.sh)
 *
 * The microcontroller is the watchdog. The stock app first proves itself (serialport_confirm in iSC3S) and then
 * feeds it. Without that exchange the board was reset every 304 s, fed or not (30/12/2026).
 *
 * Frames, 57600 8N1: FE (to the microcontroller) or EF (from it), data length, command, data, sum of all bytes before.
 *   ->  01            <-  16 bytes: the unit's value. XXTEA with the stock app's key gives the session key.
 *   ->  0E            <-  16 bytes to encrypt with the session key
 *   ->  0A + 16       <-  0B accepted, 0C refused
 *   ->  08 + 16       our own random bytes, encrypted;  <-  the same bytes decrypted
 *   ->  0B            done
 *   ->  2A 0B B8      the feed;  <-  2B.   2A 00 01 restarts the board
 *   ->  0F 01 16 5A   light threshold;  <-  0F light, 1F dark: once as the answer, then only when it changes
 *   <-  22            exchange missing: done again at once
 * The stock app's key is not in this file: it is read from the camera's own copy of the app.
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define KEY_OFFSET 0x113db8              /* firmware 2.4.9.6; the text below comes right before the key */
static const char MARK[] = "serialport_confirm";
#define MARK_OFFSET 0x113da4

static int fd = -1;
static const char *dir = "/tmp/xf";
static volatile sig_atomic_t restart;    /* SIGUSR1 came */
static int denied;                       /* the microcontroller said 22 */
static int light = -1;                   /* 0 dark, 1 light, -1 not known */

static int heard;                        /* bytes since the last frame sent */

static void on_usr1(int s) { (void)s; restart = 1; }

/* Stuck: end, and mcu.sh says so and starts a new one. Nothing else here: the console could block as well. */
static volatile sig_atomic_t where;      /* exit code = 10 + this: 1 write, 2 poll, 3 read, 4 open or close, 5 console, 0 elsewhere */
static void on_alarm(int s) { (void)s; _exit(10 + where); }

static int put_file(const char *name, const char *text)     /* whole or not at all; no text: removed */
{
    char a[128], b[136];
    int f, ok;
    snprintf(a, sizeof a, "%s/%s", dir, name);
    if (!text) { unlink(a); return 0; }
    snprintf(b, sizeof b, "%s.new", a);
    if ((f = open(b, O_WRONLY | O_CREAT | O_TRUNC, 0644)) < 0) return -1;
    ok = write(f, text, strlen(text)) == (ssize_t)strlen(text);
    close(f);
    return ok ? rename(b, a) : -1;
}

static void say(const char *s);

static int wanted = -1;                  /* light as last reported; "light" is what the file says */

static void save_light(void)             /* called every round too: a full /tmp must not leave an old report */
{
    if (wanted != light && put_file("light", wanted < 0 ? 0 : wanted ? "day\n" : "night\n") == 0) light = wanted;
}

static void set_light(int v)
{
    if (v != wanted && v >= 0) say(v ? "light: day" : "light: night");
    wanted = v;
    save_light();
}

static void say(const char *s)
{
    ssize_t r;
    where = 5;
    r = write(2, "XF mcu: ", 8);
    r = write(2, s, strlen(s));
    r = write(2, "\n", 1);
    (void)r;
    where = 0;
}

static void say_failed(const char *s)       /* with the number of bytes that did come: none, or a damaged answer */
{
    char m[80];
    snprintf(m, sizeof m, "%s (%d bytes came)", s, heard);
    say(m);
}

/* The toolchain's libc asks for the 64-bit time calls (clock_gettime64, nanosleep), absent in kernel 2.6.35: they fail and
   say nothing. So the clock is raw call 263 with 32-bit time, as in video.c, and every pause is a poll(). build-mcu.sh checks. */
static uint32_t ms(void)                 /* wraps after 49 days: only compare through left() */
{
#ifdef __arm__
    struct { long s, ns; } t = { 0, 0 };
    if (syscall(263, 1, &t) != 0) _exit(20);        /* never run with a clock that does not */
    return (uint32_t)t.s * 1000u + (uint32_t)(t.ns / 1000000);
#else
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
#ifndef MS_START
#define MS_START 0u                      /* build-mcu.sh tests with a clock about to wrap */
#endif
    static time_t t0;
    if (!t0) t0 = t.tv_sec;
    return MS_START + (uint32_t)(t.tv_sec - t0) * 1000u + (uint32_t)(t.tv_nsec / 1000000);
#endif
}

static long left(uint32_t end) { return (int32_t)(end - ms()); }

static void pause_ms(int n) { poll(0, 0, n); }

static void encrypt(uint32_t v[4], const uint32_t k[4])      /* XXTEA, 4 words, 19 rounds */
{
    uint32_t sum = 0, z = v[3], y, e;
    int r, p;
    for (r = 0; r < 19; r++) {
        sum += 0x9E3779B9u;
        e = (sum >> 2) & 3;
        for (p = 0; p < 4; p++) {
            y = v[(p + 1) & 3];
            v[p] += (((z >> 5) ^ (y << 2)) + ((y >> 3) ^ (z << 4))) ^ ((sum ^ y) + (k[(p & 3) ^ e] ^ z));
            z = v[p];
        }
    }
}

static int put(uint8_t cmd, const void *data, int len)
{
    uint8_t b[40];
    int i, n = len + 4, done = 0;
    uint8_t sum = 0;
    heard = 0;
    b[0] = 0xFE; b[1] = (uint8_t)len; b[2] = cmd;
    if (len) memcpy(b + 3, data, (size_t)len);
    for (i = 0; i < n - 1; i++) sum = (uint8_t)(sum + b[i]);
    b[n - 1] = sum;
    while (done < n) {
        ssize_t w;
        where = 1;
        w = write(fd, b + done, (size_t)(n - done));
        where = 0;
        if (w < 0 && errno == EINTR) continue;
        if (w <= 0) return -1;
        done += (int)w;
    }
    return 0;
}

static int byte_before(uint32_t end)
{
    for (;;) {
        struct pollfd p = { fd, POLLIN, 0 };
        long l = left(end);
        uint8_t c;
        int q;
        if (l <= 0 || restart) return -1;
        /* look again every 20 ms, as the stock app does: it costs little and does not depend on the driver */
        where = 2;
        q = poll(&p, 1, l > 20 ? 20 : (int)l);
        where = 0;
        if (q < 0 && errno == EINTR) continue;
        if (q < 0) return -1;
        if (q == 0) continue;
        where = 3;
        q = (int)read(fd, &c, 1);
        where = 0;
        if (q == 1) { heard++; return c; }
        if (q < 0 && errno != EINTR && errno != EAGAIN) return -1;
        pause_ms(10);                                      /* poll said yes but nothing is there (VMIN 0: read does not wait) */
    }
}

/* Reads one good frame into b (command, data) and returns its data length, or -1 when the time is up. */
static int frame(uint32_t end, uint8_t b[40])
{
    for (;;) {
        uint8_t sum = 0xEF;
        int c, i, n;
        do { if ((c = byte_before(end)) < 0) return -1; } while (c != 0xEF);
        do { if ((n = byte_before(end)) < 0) return -1; } while (n == 0xEF);     /* a stray EF, then the real start */
        if (n > 32) continue;
        sum = (uint8_t)(sum + n);
        for (i = 0; i < n + 2; i++) {               /* command, data, sum */
            if ((c = byte_before(end)) < 0) return -1;
            b[i] = (uint8_t)c;
            if (i < n + 1) sum = (uint8_t)(sum + c);
        }
        if (b[n + 1] != sum) continue;
        if (n < 2 && (b[0] & 0x0F) == 0x0F && b[0] <= 0x1F) set_light(b[0] == 0x0F);
        if (n == 0 && b[0] == 0x22) denied = 1;
        return n;
    }
}

/* Waits for a frame with this data length (and command, unless -1); others are only noted by frame(). */
static int get(int len, int cmd, uint8_t *data, int timeout)
{
    uint32_t end = ms() + (uint32_t)timeout;
    uint8_t b[40];
    int n;
    while ((n = frame(end, b)) >= 0) {
        if (n != len || (cmd >= 0 && b[0] != cmd)) continue;
        if (n) memcpy(data, b + 1, (size_t)n);
        return b[0];
    }
    return -1;
}

static int load_key(const char *app, uint32_t key[4])
{
    char m[sizeof MARK];
    int f = open(app, O_RDONLY), ok;
    if (f < 0) return -1;
    ok = pread(f, m, sizeof m, MARK_OFFSET) == (ssize_t)sizeof m && !memcmp(m, MARK, sizeof m)
      && pread(f, key, 16, KEY_OFFSET) == 16;
    close(f);
    return ok ? 0 : -1;
}

static int random16(uint32_t v[4])
{
    int f = open("/dev/urandom", O_RDONLY), ok;
    if (f < 0) return -1;
    ok = read(f, v, 16) == 16;
    close(f);
    return ok ? 0 : -1;
}

static const char *confirm(const uint32_t key[4])            /* NULL when accepted, else what went wrong */
{
    uint32_t k[4], v[4], mine[4];
    int i, r = -1;
    uint8_t old[40];
    uint32_t end = ms() + 1000;
    tcflush(fd, TCIFLUSH);
    while (frame(ms() + 60, old) >= 0 && left(end) > 0) ;      /* late answers to an earlier try */
    if (put(0x01, 0, 0) || get(16, -1, (uint8_t *)k, 1000) < 0) return "no answer to 01";
    encrypt(k, key);
    pause_ms(20);
    if (put(0x0E, 0, 0) || get(16, -1, (uint8_t *)v, 1000) < 0) return "no answer to 0E";
    encrypt(v, k);
    pause_ms(20);
    if (put(0x0A, v, 16)) return "write failed";
    for (i = 0; i < 4 && r != 0x0B; i++) {
        r = get(0, -1, 0, 1000);
        if (r < 0) return "no answer to 0A";
        if (r == 0x0C) return "refused";
    }
    if (r != 0x0B) return "unexpected answer to 0A";
    if (random16(mine)) return "no random bytes";
    memcpy(v, mine, 16);
    encrypt(v, k);
    if (put(0x08, v, 16) || get(16, -1, (uint8_t *)v, 1000) < 0) return "no answer to 08";
    if (memcmp(v, mine, 16)) return "wrong answer to 08";
    return put(0x0B, 0, 0) ? "write failed" : 0;
}

static int open_port(const char *port)
{
    struct termios t;
    where = 4;
    if (fd >= 0) close(fd);
    if ((fd = open(port, O_RDWR | O_NOCTTY | O_NONBLOCK)) < 0) return -1;
    fcntl(fd, F_SETFL, 0);                          /* open does not wait for a carrier, the rest is as usual */
    if (tcgetattr(fd, &t) == 0) {
        cfmakeraw(&t);
        t.c_cflag &= ~(tcflag_t)(CSTOPB | PARENB);
        t.c_cflag |= CLOCAL | CREAD;
        cfsetispeed(&t, B57600);
        cfsetospeed(&t, B57600);
        t.c_cc[VMIN] = 0;                           /* read must never wait: a stop here ends the feed and the board is reset */
        t.c_cc[VTIME] = 0;
        tcsetattr(fd, TCSAFLUSH, &t);
    }
    where = 0;
    return 0;
}

int main(int argc, char **argv)
{
    const char *port = argc > 1 ? argv[1] : "/dev/ttyS1";
    const char *app = argc > 2 ? argv[2] : "/root/etc_default/iSC3S/iSC3S";
    static const uint8_t feed[2] = { 0x0B, 0xB8 }, now[2] = { 0x00, 0x01 }, threshold[3] = { 0x01, 0x16, 0x5A };
    int tries = 0;
    struct sigaction sa;
    char pid[16], b0[128];
    uint8_t b[40];
    uint32_t end, asked = 0;
    uint32_t key[4];
    int have_key = !load_key(app, key), ok = 0, missed = 0, fed = 0, again;

    if (argc > 3) dir = argv[3];
    mkdir(dir, 0755);
    put_file("light", 0);                             /* left by one that died */
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = on_usr1;
    sigaction(SIGUSR1, &sa, 0);
    sa.sa_handler = on_alarm;
    sigaction(SIGALRM, &sa, 0);
    alarm(30);
    if (open_port(port)) { say("cannot open the port"); return 1; }
    snprintf(b0, sizeof b0, "%s/mcu.pid", dir);
    again = access(b0, F_OK) == 0;
    snprintf(pid, sizeof pid, "%d\n", (int)getpid());
    put_file("mcu.pid", pid);
    if (!have_key) say("stock app not found or another version: feeding only");
    if (again) { put(0x2A, feed, 2); get(0, 0x2B, 0, 1500); }   /* one before ended: feed first, the exchange may be where it stuck */
    for (;;) {
        alarm(ok || !have_key ? 30 : 15);           /* a round takes 12 s at most, or 9 s while not accepted */
        if (have_key && !ok && !restart) {
            const char *e = confirm(key);
            if (!e) {
                alarm(30);
                ok = 1; missed = 0; tries = 0;
                say("confirmed");
                asked = ms();
                put(0x0F, threshold, 3);            /* the light threshold, as the stock app does at each start */
            } else if (!restart) {
                if (tries < 20) say_failed(e);
                if (++tries < 20) pause_ms(300);
                if (tries % 4) continue;            /* four tries in a row, then a feed as well */
                if (open_port(port)) { say("cannot open the port"); return 1; }
            }
        }
        if (restart) {
            say("restarting the board");
            put(0x2A, now, 2);
            tcdrain(fd);
            alarm(60);
            pause_ms(20000);                              /* no feed meanwhile; normally the power is gone by now */
            restart = 0;
            say("the board did not restart");
        }
        denied = 0;
        if (put(0x2A, feed, 2)) { say("write failed"); return 1; }
        if (get(0, 0x2B, 0, 1500) >= 0) {
            if (!fed) { say("feeding, answered"); fed = 1; }
            missed = 0;
        } else if (!restart) {
            if (fed || !missed) say("feed not answered");
            fed = 0;
            if (++missed >= 2) ok = 0;              /* it may have restarted: prove ourselves again */
        }
        end = ms() + (have_key && !ok ? 3000 : 10000);
        while (!(ok && denied) && frame(end, b) >= 0) ;
        if (ok && denied) { ok = 0; say("exchange asked again"); }
        save_light();
        if (ok && ms() - asked > 3600000u) {        /* asked again each hour: a report can get lost */
            asked = ms();
            put(0x0F, threshold, 3);
        }
        if (!ok) set_light(-1);                     /* silence means no change, as long as the feed is answered */
    }
}
