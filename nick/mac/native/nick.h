#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum {
  NickKeyDown = 1,
  NickKeyUp,
  NickCaptured,
  NickCaptureFailed,
  NickPageRead,
  NickObjectsFound,
  NickClicked,
  NickPulled,
  NickDragEnded,
  NickInterrupted,
  NickChecked,
  NickTicked,
  NickReady,
  NickCooled,
  NickPageFound,
  NickEscaped,
  NickSized,
  NickTreeRead,
  NickUnapproved,
} NickEventKind;

typedef struct {
  uint32_t kind;
  uint32_t display;
  uint64_t turn;
  double x, y;
  double ms;
  uint32_t key;
  uint32_t button;
} NickEvent;

typedef struct {
  uint32_t id;
  uint32_t padding;
  double x, y;
  double width, height;
  double scale;
} NickDisplay;

typedef struct {
  float frame, veil, hole, grain;
  float home_x, home_y, home_w, home_h;
  float pull_x, pull_y, grab_x, grab_y;
  float scale, lift, fade, wobble;
  float pulse, time;
  float pointer_x, pointer_y;
} NickScene;
