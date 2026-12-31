#ifndef NICK_EDGE_H
#define NICK_EDGE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum {
    KindKeyDown = 1,
    KindKeyUp = 2,
    KindCaptured = 3,
    KindCaptureFailed = 4,
    KindPageRead = 5,
    KindObjectsFound = 6,
    KindClicked = 7,
    KindPulled = 8,
    KindDragEnded = 9,
    KindInterrupted = 10,
    KindChecked = 11,
    KindTicked = 12,
    KindReady = 13,
    KindCooled = 14,
    KindPageFound = 15,
    KindEscaped = 16,
    KindSized = 17,
    KindTreeRead = 18,
    KindUnapproved = 19,
} Kind;

typedef enum {
    RoleGroup = 0,
    RoleList = 1,
    RoleRow = 2,
    RoleCell = 3,
    RoleControl = 4,
    RoleLink = 5,
    RolePicture = 6,
    RoleText = 7,
    RoleSecret = 8,
} Role;

typedef struct Happening {
    uint32_t kind;
    uint32_t display;
    uint64_t turn;
    double x;
    double y;
    double ms;
    uint32_t key;
    uint32_t button;
} Happening;
_Static_assert(sizeof(Happening) == 48, "Happening: size");
_Static_assert(_Alignof(Happening) == 8, "Happening: align");
_Static_assert(offsetof(Happening, kind) == 0, "Happening.kind: offset");
_Static_assert(offsetof(Happening, display) == 4, "Happening.display: offset");
_Static_assert(offsetof(Happening, turn) == 8, "Happening.turn: offset");
_Static_assert(offsetof(Happening, x) == 16, "Happening.x: offset");
_Static_assert(offsetof(Happening, y) == 24, "Happening.y: offset");
_Static_assert(offsetof(Happening, ms) == 32, "Happening.ms: offset");
_Static_assert(offsetof(Happening, key) == 40, "Happening.key: offset");
_Static_assert(offsetof(Happening, button) == 44, "Happening.button: offset");

typedef struct Place {
    uint32_t id;
    uint32_t padding;
    double x;
    double y;
    double width;
    double height;
    double scale;
} Place;
_Static_assert(sizeof(Place) == 48, "Place: size");
_Static_assert(_Alignof(Place) == 8, "Place: align");
_Static_assert(offsetof(Place, id) == 0, "Place.id: offset");
_Static_assert(offsetof(Place, padding) == 4, "Place.padding: offset");
_Static_assert(offsetof(Place, x) == 8, "Place.x: offset");
_Static_assert(offsetof(Place, y) == 16, "Place.y: offset");
_Static_assert(offsetof(Place, width) == 24, "Place.width: offset");
_Static_assert(offsetof(Place, height) == 32, "Place.height: offset");
_Static_assert(offsetof(Place, scale) == 40, "Place.scale: offset");

typedef struct Scene {
    float frame;
    float veil;
    float hole;
    float grain;
    float home_x;
    float home_y;
    float home_w;
    float home_h;
    float pull_x;
    float pull_y;
    float grab_x;
    float grab_y;
    float scale;
    float lift;
    float fade;
    float wobble;
    float pulse;
    float time;
    float pointer_x;
    float pointer_y;
} Scene;
_Static_assert(sizeof(Scene) == 80, "Scene: size");
_Static_assert(_Alignof(Scene) == 4, "Scene: align");
_Static_assert(offsetof(Scene, frame) == 0, "Scene.frame: offset");
_Static_assert(offsetof(Scene, veil) == 4, "Scene.veil: offset");
_Static_assert(offsetof(Scene, hole) == 8, "Scene.hole: offset");
_Static_assert(offsetof(Scene, grain) == 12, "Scene.grain: offset");
_Static_assert(offsetof(Scene, home_x) == 16, "Scene.home_x: offset");
_Static_assert(offsetof(Scene, home_y) == 20, "Scene.home_y: offset");
_Static_assert(offsetof(Scene, home_w) == 24, "Scene.home_w: offset");
_Static_assert(offsetof(Scene, home_h) == 28, "Scene.home_h: offset");
_Static_assert(offsetof(Scene, pull_x) == 32, "Scene.pull_x: offset");
_Static_assert(offsetof(Scene, pull_y) == 36, "Scene.pull_y: offset");
_Static_assert(offsetof(Scene, grab_x) == 40, "Scene.grab_x: offset");
_Static_assert(offsetof(Scene, grab_y) == 44, "Scene.grab_y: offset");
_Static_assert(offsetof(Scene, scale) == 48, "Scene.scale: offset");
_Static_assert(offsetof(Scene, lift) == 52, "Scene.lift: offset");
_Static_assert(offsetof(Scene, fade) == 56, "Scene.fade: offset");
_Static_assert(offsetof(Scene, wobble) == 60, "Scene.wobble: offset");
_Static_assert(offsetof(Scene, pulse) == 64, "Scene.pulse: offset");
_Static_assert(offsetof(Scene, time) == 68, "Scene.time: offset");
_Static_assert(offsetof(Scene, pointer_x) == 72, "Scene.pointer_x: offset");
_Static_assert(offsetof(Scene, pointer_y) == 76, "Scene.pointer_y: offset");

extern void nick_start(void);
extern void nick_run(void);
extern void nick_quit(void);
extern bool nick_settle(void);
extern bool nick_open_still(const char *path, double scale);
extern void nick_next(struct Happening *out);
extern uint64_t nick_displays(Place *out_ptr, size_t out_len);
extern void nick_cover(void);
extern void nick_uncover(void);
extern void nick_found(uint64_t turn, uint32_t display);
extern void nick_capture(uint64_t turn, uint32_t first);
extern void nick_show(uint64_t turn);
extern void nick_forget(uint64_t turn);
extern void nick_let_go(void);
extern uint64_t nick_marks(uint32_t display, int32_t *out_ptr, size_t out_len);
extern uint64_t nick_letters(uint32_t display, uint8_t *out_ptr, size_t out_len);
extern uint64_t nick_nodes(uint32_t display, int32_t *out_ptr, size_t out_len);
extern uint64_t nick_object(uint32_t display, uint64_t index, int32_t *area_ptr, size_t area_len, uint8_t *alpha_ptr, size_t alpha_len);
extern bool nick_read_pixels(uint32_t display, int64_t x, int64_t y, int64_t width, int64_t height, uint8_t *rgba_ptr, size_t rgba_len);
extern bool nick_read_grown(uint32_t display, int64_t x, int64_t y, int64_t width, int64_t height, uint8_t *rgba_ptr, size_t rgba_len);
extern uint64_t nick_read_part(int64_t width, int64_t height, const uint8_t *rgba_ptr, size_t rgba_len, int32_t *marks_ptr, size_t marks_len, uint8_t *letters_ptr, size_t letters_len);
extern bool nick_write_pixels(uint32_t display, int64_t x, int64_t y, int64_t width, int64_t height, const uint8_t *rgba_ptr, size_t rgba_len);
extern void nick_to_srgb(uint32_t display, uint64_t width, uint64_t height, uint8_t *rgba_ptr, size_t rgba_len);
extern void nick_set_piece(uint64_t width, uint64_t height, const uint8_t *rgba_ptr, size_t rgba_len);
extern void nick_draw(const struct Scene *scene, const float *drops_ptr, size_t drops_len);
extern uint64_t nick_film(uint8_t *bgra_ptr, size_t bgra_len);
extern double nick_slowest_gpu_ms(void);
extern void nick_offer(const char *kind, const uint8_t *bytes_ptr, size_t bytes_len);
extern bool nick_copy(void);
extern bool nick_lift(void);
extern uint64_t nick_wall_ms(void);
extern bool nick_may_look(void);
extern bool nick_may_look_afresh(void);
extern bool nick_is_same_nick(void);
extern bool nick_is_on_its_own(void);
extern bool nick_was_reopened(void);
extern void nick_clear_approval(void);
extern void nick_ask_approval(void);
extern void nick_open_again(void);
extern uint32_t nick_choice(uint32_t which);
extern void nick_hint(const char *line, double x, double y, double seconds, bool asks_permission);
extern uint32_t nick_held(void);
extern void nick_outline(const float *spots_ptr, size_t spots_len);
extern void nick_say(const char *line);

#endif
