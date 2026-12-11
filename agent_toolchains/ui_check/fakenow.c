// LD_PRELOAD shim: inside flutter_tester only, the wall clock reads
// UI_CHECK_NOW (unix seconds) and ticks on from there, so renders do not drift with
// the date. Monotonic clocks are untouched. Built by ui_check.py.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static long fixed = -1, shift;

__attribute__((constructor)) static void init(void) {
  char exe[256] = {0};
  ssize_t n = readlink("/proc/self/exe", exe, sizeof exe - 1);
  const char *e = getenv("UI_CHECK_NOW");
  if (n > 0 && e && strstr(exe, "flutter_tester")) {
    fixed = atol(e);
    shift = fixed - time(NULL);
  }
}

int clock_gettime(clockid_t c, struct timespec *t) {
  static int (*real)(clockid_t, struct timespec *);
  if (!real) real = dlsym(RTLD_NEXT, "clock_gettime");
  int r = real(c, t);
  if (fixed >= 0 && c == CLOCK_REALTIME) { t->tv_sec += shift; }
  return r;
}

int gettimeofday(struct timeval *t, void *z) {
  static int (*real)(struct timeval *, void *);
  if (!real) real = dlsym(RTLD_NEXT, "gettimeofday");
  int r = real(t, z);
  if (fixed >= 0 && t) { t->tv_sec += shift; }
  return r;
}

time_t time(time_t *o) {
  struct timespec t;
  clock_gettime(CLOCK_REALTIME, &t);
  if (o) *o = t.tv_sec;
  return t.tv_sec;
}
