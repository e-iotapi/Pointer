// Preloaded shim (LD_PRELOAD; DYLD_INSERT_LIBRARIES on macOS): inside flutter_tester only, the
// wall clock reads UI_CHECK_NOW (unix seconds) and stays there (frozen from the start), so renders do
// not drift with the date or with the length of the run. Monotonic clocks are untouched. Built by ui_check.py.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static long fixed = -1, shift;
static int frozen = 1;

// A test calls this (dart:ffi, see test/helpers/freeze_clock.dart) to stop (1) or
// release (0) the clock at UI_CHECK_NOW; it starts stopped, so no card's relative
// times ("edited ... ago") or time-of-day marks drift on a slow run. Seeds stamped after UI_CHECK_NOW read as the future, which
// "ago" shows as "just now".
void ui_check_freeze(int on) { frozen = on; }

static int in_tester(void) {
#ifdef __APPLE__
  return strstr(getprogname(), "flutter_tester") != NULL;
#else
  char exe[256] = {0};
  return readlink("/proc/self/exe", exe, sizeof exe - 1) > 0 && strstr(exe, "flutter_tester");
#endif
}

__attribute__((constructor)) static void init(void) {
  const char *e = getenv("UI_CHECK_NOW");
  if (e && in_tester()) {
    // The real time first: once fixed is set, time() returns it and the shift
    // would be 0.
    long real_now = time(NULL);
    fixed = atol(e);
    shift = fixed - real_now;
  }
}

static void set_ts(clockid_t c, struct timespec *t) {
  if (fixed >= 0 && c == CLOCK_REALTIME) { t->tv_sec = frozen ? fixed : t->tv_sec + shift; if (frozen) t->tv_nsec = 0; }
}
static void set_tv(struct timeval *t) {
  if (fixed >= 0 && t) { t->tv_sec = frozen ? fixed : t->tv_sec + shift; if (frozen) t->tv_usec = 0; }
}

#ifdef __APPLE__
// dyld swaps these in for every image but this one, so the calls below reach the real clock.
static int fake_clock_gettime(clockid_t c, struct timespec *t) { int r = clock_gettime(c, t); set_ts(c, t); return r; }
static int fake_gettimeofday(struct timeval *t, void *z) { int r = gettimeofday(t, z); set_tv(t); return r; }
static time_t fake_time(time_t *o) {
  struct timespec t;
  fake_clock_gettime(CLOCK_REALTIME, &t);
  if (o) *o = t.tv_sec;
  return t.tv_sec;
}
#define INTERPOSE(real) \
  __attribute__((used, section("__DATA,__interpose"))) static const void *swap_##real[2] = {(const void *)fake_##real, (const void *)real}
INTERPOSE(clock_gettime);
INTERPOSE(gettimeofday);
INTERPOSE(time);
#else
int clock_gettime(clockid_t c, struct timespec *t) {
  static int (*real)(clockid_t, struct timespec *);
  if (!real) real = dlsym(RTLD_NEXT, "clock_gettime");
  int r = real(c, t);
  set_ts(c, t);
  return r;
}

int gettimeofday(struct timeval *t, void *z) {
  static int (*real)(struct timeval *, void *);
  if (!real) real = dlsym(RTLD_NEXT, "gettimeofday");
  int r = real(t, z);
  set_tv(t);
  return r;
}

time_t time(time_t *o) {
  struct timespec t;
  clock_gettime(CLOCK_REALTIME, &t);
  if (o) *o = t.tv_sec;
  return t.tv_sec;
}
#endif
