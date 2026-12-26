#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XShm.h>
#include <X11/extensions/XTest.h>
#include <X11/keysym.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ipc.h>
#include <sys/shm.h>
#include <time.h>
#include <unistd.h>
#define BANDS 128
static double now(void) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); return t.tv_sec * 1000.0 + t.tv_nsec / 1e6; }
static void until(double at) { double left; while ((left = at - now()) > 0) usleep(left > 2 ? (left - 1) * 1000 : 100); }
static atomic_int stop;
static atomic_long looks;
static void *watch(void *path) {
  Display *d = XOpenDisplay(NULL);
  int s = DefaultScreen(d), w = DisplayWidth(d, s), h = DisplayHeight(d, s);
  FILE *out = fopen(path, "w");
  XShmSegmentInfo info;
  XImage *image = XShmCreateImage(d, DefaultVisual(d, s), DefaultDepth(d, s), ZPixmap, NULL, &info, w, h);
  size_t stride = image->bytes_per_line, size = stride * h;
  info.shmid = shmget(IPC_PRIVATE, size, IPC_CREAT | 0600);
  info.shmaddr = image->data = shmat(info.shmid, 0, 0);
  info.readOnly = False;
  XShmAttach(d, &info);
  XSync(d, False);
  shmctl(info.shmid, IPC_RMID, 0);
  char *old = calloc(1, size);
  while (!stop) {
    double at = now();
    XShmGetImage(d, RootWindow(d, s), image, 0, 0, AllPlanes);
    looks++;
    char line[8192];
    int n = 0, any = 0;
    for (int b = 0; b < BANDS; b++) {
      int count = 0, left = w, right = -1;
      for (int y = b * h / BANDS; y < (b + 1) * h / BANDS; y++) {
        unsigned char *p = (unsigned char *)image->data + y * stride, *q = (unsigned char *)old + y * stride;
        if (!memcmp(p, q, stride)) continue;
        for (int x = 0; x < w; x++)
          if (abs(p[x * 4] - q[x * 4]) > 24 || abs(p[x * 4 + 1] - q[x * 4 + 1]) > 24 || abs(p[x * 4 + 2] - q[x * 4 + 2]) > 24) {
            count++;
            if (x < left) left = x;
            if (x > right) right = x;
          }
      }
      if (count && n < 7900) {
        n += sprintf(line + n, "%s[%d,%d,%d,%d]", any ? "," : "", b, count, left, right);
        any = 1;
      }
    }
    if (any) fprintf(out, "{\"t\":%.1f,\"b\":[%s]}\n", at, line);
    memcpy(old, image->data, size);
    until(at + 5);
  }
  fclose(out);
  return NULL;
}
static void press(Display *d, KeySym sym, int ctrl, int shift) {
  KeyCode code = XKeysymToKeycode(d, sym), c = XKeysymToKeycode(d, XK_Control_L), s = XKeysymToKeycode(d, XK_Shift_L);
  if (ctrl) XTestFakeKeyEvent(d, c, 1, 0);
  if (shift) XTestFakeKeyEvent(d, s, 1, 0);
  XTestFakeKeyEvent(d, code, 1, 0);
  XTestFakeKeyEvent(d, code, 0, 0);
  if (shift) XTestFakeKeyEvent(d, s, 0, 0);
  if (ctrl) XTestFakeKeyEvent(d, c, 0, 0);
  XFlush(d);
}
int main(int argc, char **argv) {
  if (argc < 5) return 64;
  int loops = atoi(argv[2]);
  double gap = atof(argv[3]), after = atof(argv[4]);
  XInitThreads();
  Display *d = XOpenDisplay(NULL);
  if (!d) return 2;
  XTestFakeMotionEvent(d, DefaultScreen(d), DisplayWidth(d, 0) - 200, DisplayHeight(d, 0) - 120, 0);
  XFlush(d);
  pthread_t t;
  pthread_create(&t, NULL, watch, argv[1]);
  usleep(500000);
  double began = now();
  for (int k = 0; k < loops; k++) {
    char text[128], tail[13], id[8];
    for (int i = 0; i < 12; i++) tail[i] = "wmkgxvqzh"[(i * 5 + k * 7) % 9];
    tail[12] = 0;
    snprintf(id, sizeof id, "%c%d", 'a' + k % 8, 100 + k % 100);
    snprintf(text, sizeof text, "127.0.0.1:8123/%s/%s", id, tail);
    double open = now(), next = open + gap;
    press(d, XK_t, 1, 0);
    printf("{\"id\":\"%s\",\"open\":%.1f,\"letters\":[", id, open);
    for (char *c = text; *c; c++) {
      until(next);
      double at = now();
      press(d, *c == ':' ? XK_semicolon : *c == '.' ? XK_period : *c == '/' ? XK_slash : (KeySym)*c, 0, *c == ':');
      printf("%s%.1f", c == text ? "" : ",", at);
      next = at + gap;
    }
    until(next);
    double enter = now();
    press(d, XK_Return, 0, 0);
    printf("],\"enter\":%.1f}\n", enter);
    fflush(stdout);
    until(enter + after);
  }
  double ended = now();
  long total = looks;
  stop = 1;
  pthread_join(t, NULL);
  fprintf(stderr, "looks per second %.0f\n", total / ((ended - began) / 1000 + 0.5));
  return 0;
}
