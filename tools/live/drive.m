#import <Cocoa/Cocoa.h>

static CGPoint ORIGIN = {180, 60}, CODE = {920, 480}, SHOE = {400, 285}, DROP = {780, 780};
static const int RIGHT_OPTION = 61, ESCAPE = 53, LETTER = 7;
static CGPoint last;
static bool held;

static void rest(int ms) { usleep(ms * 1000); }

static CGEventFlags flags(void) { return held ? kCGEventFlagMaskAlternate | 0x40 : 0; }

static void press(int code, bool down) {
  if (code == RIGHT_OPTION) held = down;
  CGEventRef event = CGEventCreateKeyboardEvent(NULL, code, down);
  CGEventSetFlags(event, flags());
  CGEventPost(kCGHIDEventTap, event);
  CFRelease(event);
}

static void tap(int code) {
  press(code, true);
  rest(60);
  press(code, false);
}

static void post(CGEventType type, CGPoint at) {
  CGEventRef event = CGEventCreateMouseEvent(NULL, type, at, kCGMouseButtonLeft);
  CGEventSetFlags(event, flags());
  if (type != kCGEventMouseMoved) CGEventSetIntegerValueField(event, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, event);
  CFRelease(event);
  last = at;
}

static void let_go(void) {
  press(RIGHT_OPTION, false);
  rest(20);
}

static void mouse(CGEventType type, CGPoint at) {
  CGEventRef event = CGEventCreate(NULL);
  CGPoint now = CGEventGetLocation(event);
  CFRelease(event);
  if (hypot(now.x - last.x, now.y - last.y) > 3) {
    post(kCGEventLeftMouseUp, last);
    let_go();
    tap(ESCAPE);
    puts("stopped, someone moved the pointer");
    exit(8);
  }
  post(type, at);
  rest(9);
}

static void stay(int ms) {
  for (int i = 0; i < ms / 30; i++) {
    mouse(kCGEventMouseMoved, last);
    rest(21);
  }
}

static void glide(CGPoint to, CGEventType type, int steps) {
  CGPoint from = last;
  for (int i = 1; i <= steps; i++) {
    double t = i / (double)steps, ease = t * t * (3 - 2 * t);
    mouse(type, CGPointMake(from.x + (to.x - from.x) * ease, from.y + (to.y - from.y) * ease));
    rest(7);
  }
}

static void click(CGPoint at) {
  mouse(kCGEventLeftMouseDown, at);
  rest(20);
  mouse(kCGEventLeftMouseUp, at);
}

static void expect_page_on_top(CGPoint at) {
  NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
  for (NSDictionary *window in all) {
    CGRect frame;
    int layer = [window[(id)kCGWindowLayer] intValue];
    if (layer < 0 || layer >= kCGDockWindowLevel || [window[(id)kCGWindowAlpha] doubleValue] < 0.1) continue;
    if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame) || !CGRectContainsPoint(frame, at)) continue;
    if ([window[(id)kCGWindowOwnerName] isEqual:@"target"]) return;
    printf("stopped, a window on layer %d covers the test page\n", layer);
    exit(8);
  }
  puts("stopped, the test page is not on the screen");
  exit(8);
}

static CGPoint elsewhere(void) {
  CGDirectDisplayID here = 0, all[16];
  uint32_t found = 0;
  CGGetDisplaysWithPoint(ORIGIN, 1, &here, &found);
  CGGetActiveDisplayList(16, all, &found);
  for (uint32_t i = 0; i < found; i++)
    if (all[i] != here) return CGPointMake(CGRectGetMidX(CGDisplayBounds(all[i])), CGRectGetMidY(CGDisplayBounds(all[i])));
  return last;
}

int main(int count, char **words) {
  if (count > 1 && !atoi(words[1])) {
    let_go();
    return CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) & 0x40 ? 1 : 0;
  }
  if (count > 3) {
    CGPoint *places[] = {&ORIGIN, &CODE, &SHOE, &DROP};
    for (int i = 0; i < 4; i++) *places[i] = CGPointMake(places[i]->x + atof(words[2]), places[i]->y + atof(words[3]));
  }
  CGEventRef event = CGEventCreate(NULL);
  CGPoint home = CGEventGetLocation(event);
  CFRelease(event);
  post(kCGEventMouseMoved, CGPointMake(ORIGIN.x + 480, ORIGIN.y + 300));
  rest(60);
  tap(LETTER);
  stay(200);
  for (int i = 0; i < 10; i++) {
    tap(RIGHT_OPTION);
    stay(600);
    if (i < 3) tap(LETTER);
    tap(i % 2 ? RIGHT_OPTION : ESCAPE);
    stay(350);
    if (i < 3) tap(LETTER);
    stay(60);
  }
  for (int i = 0; i < 8; i++) {
    tap(RIGHT_OPTION);
    rest(30 + 10 * i);
    click(last);
    stay(200);
    tap(ESCAPE);
    stay(200);
  }
  for (int i = 0; i < 6; i++) {
    tap(RIGHT_OPTION);
    rest(1 + 12 * i);
    tap(ESCAPE);
    stay(300);
  }
  press(RIGHT_OPTION, true);
  rest(200);
  tap(LETTER);
  rest(100);
  press(RIGHT_OPTION, false);
  stay(400);
  glide(CODE, kCGEventMouseMoved, 20);
  for (int i = 0; i < 4 && count > 1; i++) {
    kill(atoi(words[1]), SIGSTOP);
    tap(RIGHT_OPTION);
    rest(60);
    kill(atoi(words[1]), SIGCONT);
    stay(500);
  }
  expect_page_on_top(CODE);
  tap(RIGHT_OPTION);
  rest(60);
  click(CODE);
  stay(2500);
  click(CODE);
  stay(400);
  tap(ESCAPE);
  stay(300);
  post(kCGEventMouseMoved, elsewhere());
  rest(60);
  tap(RIGHT_OPTION);
  stay(250);
  mouse(kCGEventMouseMoved, SHOE);
  stay(900);
  mouse(kCGEventLeftMouseDown, SHOE);
  rest(60);
  glide(DROP, kCGEventLeftMouseDragged, 55);
  rest(300);
  mouse(kCGEventLeftMouseUp, DROP);
  stay(700);
  let_go();
  CGWarpMouseCursorPosition(home);
  puts("done");
}
