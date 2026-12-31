#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

static CGPoint ORIGIN = {180, 60}, CODE = {920, 480}, SHOE = {400, 285}, DROP = {780, 780};
static const int RIGHT_OPTION = 61, ESCAPE = 53, LETTER = 7, ARROW_DOWN = 125;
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

static void drag(CGPoint from, CGPoint to, int hold, int plug) {
  mouse(kCGEventLeftMouseDown, from);
  rest(60);
  glide(to, kCGEventLeftMouseDragged, 55);
  if (plug) kill(plug, SIGUSR1);
  rest(hold);
  mouse(kCGEventLeftMouseUp, to);
  stay(700);
}

static int times(NSString *log, NSString *what) { return (int)[[NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:what].count - 1; }

static bool is_covered(NSString *log) { return times(log, @"\ncovered at") > times(log, @"\nuncovered at"); }

static int plug_in_and_out(int nick, int screens, NSString *log) {
  int stuck = 0, dead = 0, rounds = 0;
  int waits[] = {0, 30, 60, 90, 120, 250, 600, 1500};
  for (int i = 0; i < 17; i++, rounds++) {
    bool is_drag = i == 16;
    if (is_drag) glide(SHOE, kCGEventMouseMoved, 20);
    tap(RIGHT_OPTION);
    if (is_drag) {
      stay(1800);
      drag(SHOE, DROP, 1200, screens);
    } else {
      rest(waits[i / 2]);
      kill(screens, SIGUSR1);
      stay(1400);
    }
    if (is_covered(log)) {
      stuck++;
      tap(ESCAPE);
      stay(300);
    }
    int before = times(log, @"key to pointer screen drawn") + times(log, @"key to glass");
    tap(RIGHT_OPTION);
    stay(600);
    if (kill(nick, 0) || !is_covered(log) || times(log, @"key to pointer screen drawn") + times(log, @"key to glass") == before) dead++;
    tap(ESCAPE);
    stay(300);
  }
  printf("%s freezes that outlived a change of screens %d of %d\n", stuck ? "FAIL" : "ok  ", stuck, rounds);
  printf("%s freezes that did not work after a change of screens %d of %d\n", dead ? "FAIL" : "ok  ", dead, rounds);
  printf("%s changes of screens that Nick heard of %d\n", times(log, @"and they did") < rounds ? "FAIL" : "ok  ", times(log, @"and they did"));
  return stuck || dead || times(log, @"and they did") < rounds;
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
  if (count > 5) {
    int failed = plug_in_and_out(atoi(words[1]), atoi(words[4]), @(words[5]));
    let_go();
    CGWarpMouseCursorPosition(home);
    return failed;
  }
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
  drag(SHOE, DROP, 300, 0);
  glide(SHOE, kCGEventMouseMoved, 20);
  tap(RIGHT_OPTION);
  rest(40);
  drag(SHOE, DROP, 1800, 0);
  glide(CODE, kCGEventMouseMoved, 20);
  press(RIGHT_OPTION, true);
  stay(600);
  double from = CACurrentMediaTime();
  tap(ARROW_DOWN);
  stay(500);
  printf("arrow from %.3f to %.3f\n", from, CACurrentMediaTime());
  press(RIGHT_OPTION, false);
  stay(200);
  tap(ESCAPE);
  stay(300);
  let_go();
  CGWarpMouseCursorPosition(home);
  puts("done");
}
