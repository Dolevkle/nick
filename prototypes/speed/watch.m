#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>

enum { COLORS = 32, STEP = 8, MOST_LOOKS = 600, STILL_LOOKS = 14, GONE = -1, RIGHT_OPTION = 61 };
static const double PATIENCE = 900, TAP = 50;
static CGImageRef (*picture_of)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);
static _Atomic int live;

static double now(void) { return CACurrentMediaTime() * 1000; }

@interface Clock : NSView
@end

@implementation Clock
- (void)start {
  self.wantsLayer = YES;
  CADisplayLink *link = [self displayLinkWithTarget:self selector:@selector(tick)];
  link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
  [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)tick {
  int k = (live + 1) % COLORS;
  live = k;
  CGColorRef color = CGColorCreate(self.window.colorSpace.CGColorSpace, (CGFloat[]){k * STEP / 255., (255 - k * STEP) / 255., .5, 1});
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  self.layer.backgroundColor = color;
  [CATransaction commit];
  CGColorRelease(color);
}
@end

static int color_at(CGRect spot) {
  CGImageRef image = picture_of(spot, kCGWindowListOptionOnScreenOnly, kCGNullWindowID, kCGWindowImageNominalResolution);
  uint8_t p[4] = {0};
  CGContextRef context = CGBitmapContextCreate(p, 1, 1, 8, 4, CGImageGetColorSpace(image), (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
  CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image);
  CGContextRelease(context);
  CGImageRelease(image);
  int k = (p[0] + STEP / 2) / STEP;
  bool is_ours = abs(p[0] - k * STEP) <= 3 && abs(p[1] - (255 - k * STEP)) <= 3 && abs(p[2] - 128) <= 3;
  return is_ours ? k % COLORS : GONE;
}

static void press(int key, CGEventFlags flags, bool down) {
  CGEventRef event = CGEventCreateKeyboardEvent(NULL, key, down);
  CGEventSetFlags(event, down || key != RIGHT_OPTION ? flags : 0);
  CGEventPost(kCGHIDEventTap, event);
  CFRelease(event);
}

static bool stands_still(const int *seen, int from, int count) {
  if (from + STILL_LOOKS >= count) return false;
  for (int i = 1; i <= STILL_LOOKS; i++)
    if (seen[from + i] != seen[from]) return false;
  return true;
}

static double time_one(CGRect spot, int key, CGEventFlags flags) {
  static double when[MOST_LOOKS];
  static int seen[MOST_LOOKS];
  int count = 0;
  bool is_down = true;
  double start = now();
  press(key, flags, true);
  while (now() - start < PATIENCE && count < MOST_LOOKS) {
    if (is_down && now() - start > TAP) press(key, flags, is_down = false);
    double before = now();
    seen[count] = color_at(spot);
    when[count++] = (before + now()) / 2 - start;
  }
  for (int i = 1; i < count; i++) {
    bool went_back = (seen[i] - seen[i - 1] + COLORS) % COLORS > COLORS / 3;
    if (seen[i] == GONE || went_back || stands_still(seen, i, count)) return when[i];
  }
  return -1;
}

static int by_size(const void *a, const void *b) { return (*(double *)a > *(double *)b) - (*(double *)a < *(double *)b); }

int main(int argc, char **argv) {
  if (argc != 5) {
    puts("watch KEY FLAGS TIMES KEY-THAT-ENDS-IT, such as watch 61 80040 8 53");
    return 1;
  }
  int key = atoi(argv[1]), times = atoi(argv[3]), end = atoi(argv[4]);
  CGEventFlags flags = strtoul(argv[2], NULL, 16);
  picture_of = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
  [NSApplication sharedApplication].activationPolicy = NSApplicationActivationPolicyAccessory;
  NSScreen *screen = NSScreen.screens[0];
  NSWindow *window = [[NSWindow alloc] initWithContentRect:screen.visibleFrame styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  Clock *clock = [Clock new];
  window.contentView = clock;
  [window makeKeyAndOrderFront:nil];
  [NSApp activateIgnoringOtherApps:YES];
  [clock start];
  CGRect spot = CGRectMake(NSWidth(screen.frame) / 2 + 173, NSHeight(screen.frame) / 2 + 91, 1, 1);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
    sleep(1);
    NSMutableData *found = [NSMutableData new];
    for (int i = 0; i < times; i++) {
      double took = time_one(spot, key, flags);
      printf("%.1f\n", took);
      if (took > 0) [found appendBytes:&took length:sizeof took];
      press(end, 0, true);
      usleep(40000);
      press(end, 0, false);
      usleep(1300000);
    }
    size_t count = found.length / sizeof(double);
    double *all = found.mutableBytes;
    qsort(all, count, sizeof *all, by_size);
    if (count) printf("median %.1f ms, %.1f to %.1f, %zu of %d\n", all[count / 2], all[0], all[count - 1], count, times);
    exit(0);
  });
  [NSApp run];
}
