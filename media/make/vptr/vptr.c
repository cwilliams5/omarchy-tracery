// vptr: a pointer for the media rig's hidden Omarchy desktop, so a window
// can be dragged there the way a hand drags it. Hyprland implements
// zwlr_virtual_pointer_manager_v1; a move that comes from the pointer is the
// only kind it gives the wobble a grab point for (the bend is anchored where
// the window is held, and the rest of it pulls along behind), which a
// scripted move never shows.
//
//   vptr <width> <height>     the extent the coordinates are in (logical)
//
// Commands on stdin, one a line, until EOF:
//   m <x> <y>   move the pointer to x,y
//   d / u       press / release the left button
//   s <ms>      sleep
//
// It talks only to $WAYLAND_DISPLAY: shoot.sh runs it through rig.sh run,
// which points that at the hidden desktop (and checks it isn't the real
// one). Never uinput, which would move the real pointer.

#include <linux/input-event-codes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wayland-client.h>

#include "wlr-virtual-pointer-unstable-v1-client-protocol.h"

static struct zwlr_virtual_pointer_manager_v1 *manager;
static struct wl_seat *seat;

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
  (void)data;
  (void)version;
  if (strcmp(interface, zwlr_virtual_pointer_manager_v1_interface.name) == 0)
    manager = wl_registry_bind(registry, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
  else if (strcmp(interface, wl_seat_interface.name) == 0 && !seat)
    seat = wl_registry_bind(registry, name, &wl_seat_interface, 1);
}

static void global_remove(void *data, struct wl_registry *registry, uint32_t name) {
  (void)data;
  (void)registry;
  (void)name;
}

static const struct wl_registry_listener listener = {global, global_remove};

static uint32_t now_ms(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (uint32_t)(t.tv_sec * 1000 + t.tv_nsec / 1000000);
}

static void sleep_ms(long ms) {
  struct timespec t = {ms / 1000, (ms % 1000) * 1000000};
  nanosleep(&t, NULL);
}

int main(int argc, char **argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: vptr <width> <height>  (commands on stdin)\n");
    return 2;
  }
  uint32_t width = (uint32_t)strtoul(argv[1], NULL, 10), height = (uint32_t)strtoul(argv[2], NULL, 10);
  if (width == 0 || height == 0) return 2;
  struct wl_display *display = wl_display_connect(NULL);
  if (!display) {
    fprintf(stderr, "vptr: no Wayland display\n");
    return 1;
  }
  struct wl_registry *registry = wl_display_get_registry(display);
  wl_registry_add_listener(registry, &listener, NULL);
  wl_display_roundtrip(display);
  if (!manager || !seat) {
    fprintf(stderr, "vptr: the compositor offers no virtual pointer\n");
    return 1;
  }
  struct zwlr_virtual_pointer_v1 *pointer = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(manager, seat);
  char line[128];
  int pressed = 0;
  while (fgets(line, sizeof line, stdin)) {
    double x, y;
    long ms;
    if (sscanf(line, "m %lf %lf", &x, &y) == 2) {
      if (x < 0 || y < 0 || x > width || y > height) continue;
      zwlr_virtual_pointer_v1_motion_absolute(pointer, now_ms(), (uint32_t)(x + 0.5), (uint32_t)(y + 0.5), width, height);
      zwlr_virtual_pointer_v1_frame(pointer);
    } else if (line[0] == 'd' || line[0] == 'u') {
      pressed = line[0] == 'd';
      zwlr_virtual_pointer_v1_button(pointer, now_ms(), BTN_LEFT, pressed ? WL_POINTER_BUTTON_STATE_PRESSED : WL_POINTER_BUTTON_STATE_RELEASED);
      zwlr_virtual_pointer_v1_frame(pointer);
    } else if (sscanf(line, "s %ld", &ms) == 1 && ms >= 0 && ms <= 60000) {
      wl_display_flush(display);
      sleep_ms(ms);
    }
    wl_display_flush(display);
  }
  // A button left down is let go: a drag never outlives the script.
  if (pressed) {
    zwlr_virtual_pointer_v1_button(pointer, now_ms(), BTN_LEFT, WL_POINTER_BUTTON_STATE_RELEASED);
    zwlr_virtual_pointer_v1_frame(pointer);
  }
  zwlr_virtual_pointer_v1_destroy(pointer);
  wl_display_roundtrip(display);
  wl_display_disconnect(display);
  return 0;
}
