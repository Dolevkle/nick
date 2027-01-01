#import "stage.h"
#import "tree.h"
#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <Vision/Vision.h>
#import <dlfcn.h>

typedef void (*NickPageDone)(void *context, const int32_t *marks, intptr_t marks_count, const uint8_t *letters, intptr_t letters_count, bool is_last);
extern void nick_stop_reading(void);
extern bool nick_settle_reader(CGImageRef image, intptr_t words);
extern void nick_read_page(CGImageRef image, void *context, NickPageDone done);

static const NSUInteger RIGHT_OPTION = 0x40;
static const double PULL_POINTS = 4, HANG_SECONDS = 3, COOL_SECONDS = 20, SCROLL_POINTS = 24, LONGEST_CAPTURE_SECONDS = 1.5, LONGEST_LISTING_SECONDS = 0.4, KEYS_SECONDS = 0.25, KEY_CLOCK_SECONDS = 0.5, APPROVAL_SECONDS = 2;
static const int64_t SHARP_SCALE = 2;
static const CGFloat MENU_ICON_SIDE = 18;
static const NSUInteger LINE_LENGTHS = 8;
static const NSUInteger OTHER_KEYS = NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagShift;
static const unsigned short ESCAPE = 53, ARROW_DOWN = 125, ARROW_UP = 126, FIRST_MODIFIER = 54, LAST_MODIFIER = 63;

typedef enum { ChoiceReveal, ChoiceSize, ChoiceLog, ChoiceCalm } Choice;
static NSString *const CHOICES[] = {@"reveal", @"whole-only", @"log"};

@interface Thing : NSObject
@property CGRect area;
@property NSData *alpha;
@end
@implementation Thing
@end

@interface Glass : NSView <NSDraggingSource>
@end

@interface KeyPanel : NSPanel
@end
@implementation KeyPanel
- (BOOL)canBecomeKeyWindow {
  return YES;
}
@end

@interface HintView : NSView
@property(copy) NSString *line;
@property BOOL asksPermission;
@end

@interface Pane : NSObject {
@public
  NSScreen *screen;
  CGDirectDisplayID display;
  NSPanel *panel;
  CAMetalLayer *layer;
  CVPixelBufferRef pixels, grown;
  id<MTLTexture> frame;
  NSData *marks, *letters;
  NSArray<Thing *> *things;
  Place place;
  double awaited;
}
@end
@implementation Pane
- (void)forget {
  if (pixels) CVPixelBufferRelease(pixels);
  if (grown) CVPixelBufferRelease(grown);
  pixels = grown = NULL;
  frame = nil;
  marks = letters = nil;
  things = nil;
}
- (void)dealloc {
  [self forget];
}
@end

static void learned(void *context, const int32_t *marks, intptr_t marks_count, const uint8_t *letters, intptr_t letters_count, bool is_last);
@interface Host : NSObject <NSApplicationDelegate> {
@public
  uint32_t first;
  Stage *stage;
  NSMutableArray<Pane *> *panes;
  NSMutableArray<NSValue *> *queue;
  SCShareableContent *content;
  dispatch_queue_t work;
  CADisplayLink *link;
  NSTimer *pulse;
  NSStatusItem *status;
  NSMenuItem *note;
  NSMutableDictionary<NSString *, NSData *> *flavors;
  NSMutableArray<NSString *> *order;
  Glass *source;
  NSEvent *press;
  NSPanel *hintPanel;
  HintView *hintView;
  uint64_t hinted;
  CGPoint hintAt;
  id<MTLTexture> film;
  CVPixelBufferRef still;
  NSArray<NSData *> *trees;
  uint64_t turn;
  dispatch_semaphore_t waiting;
  _Atomic BOOL ticking;
  EventHotKeyRef escapes[2];
  BOOL shown, wet, held, covering, dragging, forgetting, trace, stale;
  double pressed, left, keyAt, downAt, upAt, coveredAt, ticked, frozen, arrowAt;
  _Atomic double alive, beat;
  _Atomic BOOL idle;
}
- (void)check;
@end

static Host *host;

static NSString *identity(void) {
  SecCodeRef running = NULL;
  SecStaticCodeRef code = NULL;
  SecRequirementRef rule = NULL;
  CFStringRef text = NULL;
  if (SecCodeCopySelf(kSecCSDefaultFlags, &running) == errSecSuccess && SecCodeCopyStaticCode(running, kSecCSDefaultFlags, &code) == errSecSuccess && SecCodeCopyDesignatedRequirement(code, kSecCSDefaultFlags, &rule) == errSecSuccess)
    SecRequirementCopyString(rule, kSecCSDefaultFlags, &text);
  if (rule) CFRelease(rule);
  if (code) CFRelease(code);
  if (running) CFRelease(running);
  return text ? CFBridgingRelease(text) : @"";
}

static NSString *asked_as(NSString *service) { return [@"askedAs." stringByAppendingString:service]; }

static BOOL is_known(NSString *service) { return [[NSUserDefaults.standardUserDefaults stringForKey:asked_as(service)] isEqualToString:identity()]; }

static BOOL is_on_its_own(void) {
  NSString *service = NSProcessInfo.processInfo.environment[@"XPC_SERVICE_NAME"];
  return getppid() == 1 && [service hasPrefix:[@"application." stringByAppendingString:NSBundle.mainBundle.bundleIdentifier ?: @"?"]];
}

static void remember(NSString *service) { [NSUserDefaults.standardUserDefaults setObject:identity() forKey:asked_as(service)]; }

static void clear(NSString *service) {
  NSTask *task = [NSTask new];
  task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/tccutil"];
  task.arguments = @[ @"reset", service, NSBundle.mainBundle.bundleIdentifier ];
  if (![task launchAndReturnError:nil]) return;
  [task waitUntilExit];
  if (task.terminationStatus == 0) remember(service);
}
static _Atomic uint64_t wanted;

static double now(void) { return CACurrentMediaTime(); }

static Place place_of(NSScreen *screen) {
  CGDirectDisplayID display = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
  CGRect bounds = CGDisplayBounds(display);
  return (Place){.id = display, .x = bounds.origin.x, .y = bounds.origin.y, .width = bounds.size.width, .height = bounds.size.height, .scale = screen.backingScaleFactor};
}

static double lead_height(void) { return CGDisplayBounds(CGMainDisplayID()).size.height; }

static CGPoint flipped(NSPoint at) { return CGPointMake(at.x, lead_height() - at.y); }

static CGPoint pointer(void) { return flipped(NSEvent.mouseLocation); }

static void wake(void) {
  NSEvent *event = [NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0];
  [NSApp postEvent:event atStart:NO];
}

static void on_main(dispatch_block_t work) {
  if (NSThread.isMainThread) work();
  else dispatch_sync(dispatch_get_main_queue(), work);
}

static void push(Happening event) {
  @synchronized(host->queue) {
    [host->queue addObject:[NSValue valueWithBytes:&event objCType:@encode(Happening)]];
  }
  dispatch_semaphore_signal(host->waiting);
  if (host->still) wake();
}

static void say(Kind kind, uint64_t turn, uint32_t display) {
  CGPoint at = pointer();
  push((Happening){.kind = kind, .turn = turn, .display = display, .x = at.x, .y = at.y});
}

static BOOL key_down(void) { return (CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) & RIGHT_OPTION) != 0; }

static BOOL is_down(CGKeyCode code) { return CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, code); }

static BOOL is_letter_down(void) {
  for (CGKeyCode code = 0; code < 128; code++)
    if (code != ARROW_UP && code != ARROW_DOWN && (code < FIRST_MODIFIER || code > LAST_MODIFIER) && is_down(code)) return YES;
  return NO;
}

static CVPixelBufferRef blank_pixels(size_t width, size_t height) {
  CVPixelBufferRef pixels = NULL;
  NSDictionary *wanted = @{(id)kCVPixelBufferIOSurfacePropertiesKey : @{}, (id)kCVPixelBufferMetalCompatibilityKey : @YES};
  CVPixelBufferCreate(NULL, width, height, kCVPixelFormatType_32BGRA, (__bridge CFDictionaryRef)wanted, &pixels);
  return pixels;
}

static CVPixelBufferRef copy_pixels(CVPixelBufferRef from) {
  CVPixelBufferRef to = blank_pixels(CVPixelBufferGetWidth(from), CVPixelBufferGetHeight(from));
  CVPixelBufferLockBaseAddress(from, kCVPixelBufferLock_ReadOnly);
  CVPixelBufferLockBaseAddress(to, 0);
  size_t a = CVPixelBufferGetBytesPerRow(from), b = CVPixelBufferGetBytesPerRow(to);
  for (size_t y = 0; y < CVPixelBufferGetHeight(from); y++)
    memcpy((uint8_t *)CVPixelBufferGetBaseAddress(to) + y * b, (uint8_t *)CVPixelBufferGetBaseAddress(from) + y * a, MIN(a, b));
  CVPixelBufferUnlockBaseAddress(to, 0);
  CVPixelBufferUnlockBaseAddress(from, kCVPixelBufferLock_ReadOnly);
  return to;
}

static CVPixelBufferRef grown_pixels(CVPixelBufferRef from) {
  static CIContext *painter;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ painter = [CIContext contextWithOptions:@{kCIContextWorkingColorSpace : NSNull.null, kCIContextCacheIntermediates : @NO}]; });
  CVPixelBufferRef to = blank_pixels(CVPixelBufferGetWidth(from) * SHARP_SCALE, CVPixelBufferGetHeight(from) * SHARP_SCALE);
  if (!to) return NULL;
  CIImage *plain = [CIImage imageWithCVPixelBuffer:from options:@{kCIImageColorSpace : NSNull.null}];
  CIImage *large = [plain.imageByClampingToExtent imageByApplyingFilter:@"CILanczosScaleTransform" withInputParameters:@{kCIInputScaleKey : @(SHARP_SCALE)}];
  CIRenderDestination *paper = [[CIRenderDestination alloc] initWithPixelBuffer:to];
  paper.colorSpace = nil;
  if ([[painter startTaskToRender:large toDestination:paper error:nil] waitUntilCompletedAndReturnError:nil]) return to;
  CVPixelBufferRelease(to);
  return NULL;
}

static CGImageRef image_of(CVPixelBufferRef pixels) CF_RETURNS_RETAINED {
  CVPixelBufferLockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pixels), CVPixelBufferGetWidth(pixels), CVPixelBufferGetHeight(pixels), 8, CVPixelBufferGetBytesPerRow(pixels), space, (CGBitmapInfo)kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
  CGImageRef image = CGBitmapContextCreateImage(context);
  CGContextRelease(context);
  CGColorSpaceRelease(space);
  CVPixelBufferUnlockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
  return image;
}

static Pane *pane_at(uint32_t index) { return index < host->panes.count ? host->panes[index] : nil; }

static CVPixelBufferRef pixels_at(uint32_t index) {
  Pane *pane = pane_at(index);
  return pane ? pane->pixels : NULL;
}

static CVPixelBufferRef grown_at(uint32_t index) {
  Pane *pane = pane_at(index);
  return pane ? pane->grown : NULL;
}

static void leave_now(Kind kind) {
  host->left = now();
  say(kind, host->turn, 0);
}

static void resize(uint32_t way) {
  CGPoint at = pointer();
  if (host->trace) fprintf(stderr, "sized at %.3f\n", now());
  push((Happening){.kind = KindSized, .turn = host->turn, .x = at.x, .y = at.y, .button = way});
}

@implementation Glass {
  NSPoint start;
  BOOL moved;
  double scrolled;
}
- (BOOL)acceptsFirstResponder {
  return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
  if (!host->covering) return NO;
  [self keyDown:event];
  return YES;
}
- (void)keyDown:(NSEvent *)event {
  if (!host->covering) return;
  host->arrowAt = event.keyCode == ARROW_DOWN || event.keyCode == ARROW_UP ? event.timestamp : 0;
  if (event.keyCode == ESCAPE) leave_now(KindEscaped);
  else if (host->held) [host check];
  if (event.keyCode == ARROW_DOWN) resize(1);
  if (event.keyCode == ARROW_UP) resize(2);
}
- (void)scrollWheel:(NSEvent *)event {
  if (!host->covering || event.momentumPhase != NSEventPhaseNone) return;
  if (event.phase == NSEventPhaseBegan) scrolled = 0;
  double way = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY;
  scrolled += event.hasPreciseScrollingDeltas ? way : way * SCROLL_POINTS;
  if (fabs(scrolled) < SCROLL_POINTS) return;
  resize(scrolled < 0 ? 1 : 2);
  scrolled = 0;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  return YES;
}
- (void)mouseDown:(NSEvent *)event {
  start = NSEvent.mouseLocation;
  moved = NO;
  host->press = event;
  host->source = self;
}
- (void)rightMouseDown:(NSEvent *)event {
}
- (void)mouseDragged:(NSEvent *)event {
  NSPoint at = NSEvent.mouseLocation;
  if (moved || hypot(at.x - start.x, at.y - start.y) < PULL_POINTS) return;
  moved = YES;
  host->press = event;
  CGPoint from = flipped(start);
  push((Happening){.kind = KindPulled, .turn = host->turn, .x = from.x, .y = from.y});
}
- (void)mouseUp:(NSEvent *)event {
  CGPoint at = flipped(start);
  if (moved) {
    if (!host->dragging) push((Happening){.kind = KindDragEnded, .turn = host->turn, .x = at.x, .y = at.y});
    return;
  }
  push((Happening){.kind = KindClicked, .turn = host->turn, .x = at.x, .y = at.y});
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
  return NSDragOperationCopy;
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)at operation:(NSDragOperation)operation {
  CGPoint to = flipped(at);
  push((Happening){.kind = KindDragEnded, .turn = host->turn, .x = to.x, .y = to.y, .button = operation != NSDragOperationNone});
}
@end

@implementation Host
- (instancetype)init {
  self = [super init];
  panes = [NSMutableArray new];
  queue = [NSMutableArray new];
  waiting = dispatch_semaphore_create(0);
  flavors = [NSMutableDictionary new];
  order = [NSMutableArray new];
  work = dispatch_queue_create("nick.read", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_USER_INTERACTIVE, 0));
  stage = [Stage new];
  trace = getenv("NICK_TRACE") != NULL;
  return self;
}

- (Pane *)paneOn:(NSScreen *)screen {
  Pane *pane = [Pane new];
  pane->screen = screen;
  pane->display = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
  pane->place = place_of(screen);
  NSPanel *panel = [[KeyPanel alloc] initWithContentRect:screen.frame styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
  panel.level = NSScreenSaverWindowLevel;
  panel.opaque = NO;
  panel.backgroundColor = NSColor.clearColor;
  panel.hasShadow = NO;
  panel.animationBehavior = NSWindowAnimationBehaviorNone;
  panel.releasedWhenClosed = NO;
  panel.hidesOnDeactivate = NO;
  panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;
  CAMetalLayer *layer = [CAMetalLayer layer];
  layer.device = stage.device;
  layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
  layer.opaque = NO;
  layer.contentsScale = screen.backingScaleFactor;
  layer.drawableSize = CGSizeMake(pane->place.width * pane->place.scale, pane->place.height * pane->place.scale);
  layer.colorspace = screen.colorSpace.CGColorSpace;
  Glass *glass = [Glass new];
  glass.layer = layer;
  glass.wantsLayer = YES;
  panel.contentView = glass;
  panel.initialFirstResponder = glass;
  pane->panel = panel;
  pane->layer = layer;
  return pane;
}

- (void)buildPanes {
  stale = NO;
  [link invalidate];
  for (Pane *pane in panes) [pane->panel orderOut:nil];
  [panes removeAllObjects];
  for (NSScreen *screen in NSScreen.screens) [panes addObject:[self paneOn:screen]];
  if (panes.count == 0) return;
  link = [panes[0]->panel.contentView displayLinkWithTarget:self selector:@selector(tick:)];
  link.paused = YES;
  [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
  [self learnDisplays];
}

- (void)awaitApproval {
  say(KindUnapproved, 0, 0);
  [NSTimer scheduledTimerWithTimeInterval:APPROVAL_SECONDS repeats:YES block:^(NSTimer *timer) {
    if (!CGPreflightScreenCaptureAccess()) {
      say(KindUnapproved, 0, 0);
      return;
    }
    [timer invalidate];
    [self learnDisplays];
  }];
}

- (void)learnDisplays {
  if (!CGPreflightScreenCaptureAccess()) return;
  [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES completionHandler:^(SCShareableContent *found, NSError *error) {
    dispatch_async(dispatch_get_main_queue(), ^{ self->content = found; });
  }];
}

static OSStatus escaped(EventHandlerCallRef next, EventRef event, void *context) {
  if (host->covering) leave_now(KindEscaped);
  return noErr;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
  InstallEventHandler(GetEventDispatcherTarget(), escaped, 1, &(EventTypeSpec){kEventClassKeyboard, kEventHotKeyPressed}, NULL, NULL);
  [self buildPanes];
  [self buildMenu];
  if (!CGPreflightScreenCaptureAccess()) [self awaitApproval];
  else if (is_on_its_own()) remember(@"ScreenCapture");
  [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged handler:^(NSEvent *event) { [self hearKey:event]; }];
  [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged handler:^(NSEvent *event) {
    [self hearKey:event];
    return event;
  }];
  NSNotificationCenter *spaces = NSWorkspace.sharedWorkspace.notificationCenter;
  for (NSNotificationName name in @[ NSWorkspaceWillSleepNotification, NSWorkspaceScreensDidSleepNotification, NSWorkspaceSessionDidResignActiveNotification ])
    [spaces addObserver:self selector:@selector(interrupted) name:name object:nil];
  [spaces addObserver:self selector:@selector(appChanged:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(displaysChanged) name:NSApplicationDidChangeScreenParametersNotification object:nil];
  [self guardAgainstHang];
  for (Pane *pane in panes) {
    pane->panel.ignoresMouseEvents = YES;
    [pane->panel orderFrontRegardless];
  }
  [self hide];
  [self warm];
}

- (void)guardAgainstHang {
  dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
  dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC, NSEC_PER_SEC / 4);
  dispatch_source_set_event_handler(timer, ^{
    if (self->covering && (now() - self->beat > HANG_SECONDS || (!self->idle && now() - self->alive > HANG_SECONDS))) _exit(3);
    (void)timer;
  });
  dispatch_resume(timer);
}

- (CVPixelBufferRef)practiceScreen {
  Pane *pane = panes.firstObject;
  size_t width = pane ? pane->place.width * pane->place.scale : 2560, height = pane ? pane->place.height * pane->place.scale : 1600;
  CVPixelBufferRef pixels = blank_pixels(width, height);
  CVPixelBufferLockBaseAddress(pixels, 0);
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pixels), width, height, 8, CVPixelBufferGetBytesPerRow(pixels), space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
  CGContextSetRGBFillColor(context, 1, 1, 1, 1);
  CGContextFillRect(context, CGRectMake(0, 0, width, height));
  CGContextSetRGBFillColor(context, 0.8, 0.1, 0.1, 1);
  CGContextFillEllipseInRect(context, CGRectMake(width * 0.6, height * 0.2, height * 0.3, height * 0.3));
  NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:NO];
  NSDictionary *plain = @{NSFontAttributeName : [NSFont fontWithName:@"Times New Roman" size:28]}, *code = @{NSFontAttributeName : [NSFont fontWithName:@"Menlo" size:26]};
  NSArray *cells = @[ @"Item", @"Qty", @"Price", @"Total", @"Head lamp", @"19", @"86.06", @"1,635.14", @"Wool sock", @"17", @"32.21", @"547.57", @"Rain shell", @"8", @"191.63", @"1,533.04", @"First aid", @"3", @"18.12", @"54.36" ];
  [NSColor.lightGrayColor setStroke];
  for (NSUInteger i = 0; i < cells.count; i++) {
    NSRect cell = NSMakeRect(80 + (i % 4) * 160, height - 140 - (i / 4) * 62, 160, 62);
    [NSBezierPath strokeRect:cell];
    [cells[i] drawAtPoint:NSMakePoint(cell.origin.x + 24, cell.origin.y + 14) withAttributes:plain];
  }
  for (int row = 0; row < 9; row++) [@"while left and right: out.append(side.pop(0))" drawAtPoint:NSMakePoint(80, height - 640 - row * 42) withAttributes:code];
  NSGraphicsContext.currentContext = nil;
  CGContextRelease(context);
  CGColorSpaceRelease(space);
  CVPixelBufferUnlockBaseAddress(pixels, 0);
  return pixels;
}

- (CGImageRef)pageSaying:(NSString *)text words:(NSUInteger *)drawn CF_RETURNS_RETAINED {
  size_t width = 2560, height = 1600;
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGContextSetRGBFillColor(context, 0.1, 0.1, 0.1, 1);
  CGContextFillRect(context, CGRectMake(0, 0, width, height));
  NSArray *words = [text componentsSeparatedByString:@" "];
  NSDictionary *look = @{NSFontAttributeName : [NSFont systemFontOfSize:32], NSForegroundColorAttributeName : NSColor.whiteColor};
  [NSGraphicsContext saveGraphicsState];
  NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:NO];
  NSUInteger row = 0;
  for (CGFloat y = height - 80; y > 10; y -= 80) {
    CGFloat longest = (width - 80) * (row++ % LINE_LENGTHS + 1) / LINE_LENGTHS;
    NSString *line = words[(*drawn)++ % words.count];
    while (true) {
      NSString *longer = [NSString stringWithFormat:@"%@ %@", line, words[*drawn % words.count]];
      if ([longer sizeWithAttributes:look].width > longest) break;
      line = longer;
      (*drawn)++;
    }
    [line drawAtPoint:NSMakePoint(30, y) withAttributes:look];
  }
  [NSGraphicsContext restoreGraphicsState];
  CGImageRef image = CGBitmapContextCreateImage(context);
  CGContextRelease(context);
  CGColorSpaceRelease(space);
  return image;
}

- (bool)settleReader {
  NSUInteger drawn = 0;
  CGImageRef image = [self pageSaying:@"blood never stains the paper while a quiet river carries seven lanterns past our winter garden and nobody counts them before morning" words:&drawn];
  bool is_sound = nick_settle_reader(image, drawn);
  CGImageRelease(image);
  return is_sound;
}

- (void)learnOtherAlphabets {
  NSUInteger drawn = 0;
  CGImageRef image = [self pageSaying:@"النهر الهادئ يحمل المصابيح في الليل" words:&drawn];
  nick_read_page(image, NULL, learned);
  CGImageRelease(image);
}

- (void)practiceDrawing:(CVPixelBufferRef)pixels {
  MTLTextureDescriptor *wanted = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:512 height:512 mipmapped:NO];
  wanted.usage = MTLTextureUsageRenderTarget;
  Scene scene = {.frame = 1, .grain = 2, .scale = 1};
  const float drops[] = {60, 60, 1, 64, 60, 1, 68, 60, 1};
  id<MTLCommandBuffer> buffer = [stage commandBuffer];
  [stage poolDrops:drops count:3 scene:scene into:buffer];
  [stage drawScene:scene frame:[stage textureOfPixels:pixels] origin:simd_make_float2(0, 0) size:simd_make_float2(256, 256) scale:2 to:[stage.device newTextureWithDescriptor:wanted] into:buffer];
  [stage poolDrops:NULL count:0 scene:scene into:buffer];
  [buffer commit];
}

- (void)warm {
  CVPixelBufferRef pixels = [self practiceScreen];
  [self practiceDrawing:pixels];
  CGImageRef image = image_of(pixels);
  CVPixelBufferRelease(pixels);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    bool is_sound = [self settleReader];
    if (self->trace) fprintf(stderr, "reader is %s at %.3f\n", is_sound ? "sound" : "missing words", now());
    dispatch_async(self->work, ^{
      [self thingsIn:image];
      nick_read_page(image, NULL, warmed);
      CGImageRelease(image);
    });
  });
}
static void learned(void *context, const int32_t *marks, intptr_t marks_count, const uint8_t *letters, intptr_t letters_count, bool is_last) {
  if (is_last && host->trace) fprintf(stderr, "other alphabets ready at %.3f\n", now());
}

static void warmed(void *context, const int32_t *marks, intptr_t marks_count, const uint8_t *letters, intptr_t letters_count, bool is_last) {
  if (is_last) {
    dispatch_async(host->work, ^{ [host learnOtherAlphabets]; });
    return;
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    if (host->trace) fprintf(stderr, "ready at %.3f\n", now());
    say(KindReady, 0, 0);
    [host wakeApp:NSWorkspace.sharedWorkspace.frontmostApplication];
  });
}

- (void)buildMenu {
  status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
  status.button.title = @"⏳";
  NSMenu *menu = [NSMenu new];
  [menu addItemWithTitle:@"Tap right ⌥ Option to freeze the screen" action:nil keyEquivalent:@""];
  [menu addItemWithTitle:@"Click to copy. Drag to take it with you. Esc to leave." action:nil keyEquivalent:@""];
  note = [menu addItemWithTitle:@"Getting ready. The first start can take a minute." action:nil keyEquivalent:@""];
  if (!CGPreflightScreenCaptureAccess()) {
    NSMenuItem *allow = [menu addItemWithTitle:@"Allow Screen Recording…" action:@selector(openSettings) keyEquivalent:@""];
    allow.target = self;
  }
  [menu addItemWithTitle:@"Let Nick ask apps where things are…" action:@selector(askApps:) keyEquivalent:@""].target = self;
  [menu addItem:NSMenuItem.separatorItem];
  NSMenu *reveal = [NSMenu new];
  [self offer:@"Only what I point at" for:ChoiceReveal value:0 in:reveal];
  [self offer:@"A ripple of blood over everything" for:ChoiceReveal value:1 in:reveal];
  [self offer:@"Faint outlines that stay" for:ChoiceReveal value:2 in:reveal];
  [menu addItemWithTitle:@"Show what I can grab" action:nil keyEquivalent:@""].submenu = reveal;
  NSMenu *size = [NSMenu new];
  [self offer:@"Scroll to pick a line, a word or a cell" for:ChoiceSize value:0 in:size];
  [self offer:@"Always the whole piece" for:ChoiceSize value:1 in:size];
  [menu addItemWithTitle:@"How much I grab" action:nil keyEquivalent:@""].submenu = size;
  NSMenu *log = [NSMenu new];
  [self offer:@"Off" for:ChoiceLog value:0 in:log];
  [self offer:@"On. Times and events only, never what is on the screen" for:ChoiceLog value:1 in:log];
  [log addItemWithTitle:@"Show the log in Finder" action:@selector(showLog) keyEquivalent:@""].target = self;
  [menu addItemWithTitle:@"Timing log" action:nil keyEquivalent:@""].submenu = log;
  [menu addItem:NSMenuItem.separatorItem];
  [menu addItemWithTitle:@"Quit Nick" action:@selector(terminate:) keyEquivalent:@"q"];
  status.menu = menu;
}

- (void)offer:(NSString *)title for:(Choice)choice value:(NSInteger)value in:(NSMenu *)menu {
  NSMenuItem *item = [menu addItemWithTitle:title action:@selector(choose:) keyEquivalent:@""];
  item.target = self;
  item.tag = choice * 10 + value;
}

- (void)choose:(NSMenuItem *)item {
  [NSUserDefaults.standardUserDefaults setInteger:item.tag % 10 forKey:CHOICES[item.tag / 10]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
  if (item.action == @selector(askApps:)) item.state = AXIsProcessTrusted();
  if (item.action == @selector(choose:)) item.state = [NSUserDefaults.standardUserDefaults integerForKey:CHOICES[item.tag / 10]] == item.tag % 10;
  return YES;
}

- (void)askApps:(NSMenuItem *)item {
  if (!AXIsProcessTrusted() && is_on_its_own() && !is_known(@"Accessibility")) clear(@"Accessibility");
  AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge id)kAXTrustedCheckOptionPrompt : @YES});
}

- (void)showLog {
  [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/Nick"]]];
}

- (void)openSettings {
  [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"]];
}

- (void)appChanged:(NSNotification *)notification {
  NSRunningApplication *app = notification.userInfo[NSWorkspaceApplicationKey];
  if (covering && app.processIdentifier != getpid()) {
    if (trace) fprintf(stderr, "another app came to the front at %.3f\n", now());
    [self interrupted];
  }
  [self wakeApp:app];
}

- (void)wakeApp:(NSRunningApplication *)app {
  if (app && app.processIdentifier != getpid()) dispatch_async(work, ^{ nick_wake_app(app); });
}

- (void)interrupted {
  say(KindInterrupted, turn, 0);
}

- (BOOL)hasSameScreens {
  NSArray<NSScreen *> *screens = NSScreen.screens;
  if (screens.count != panes.count) return NO;
  for (NSUInteger i = 0; i < panes.count; i++) {
    Place now = place_of(screens[i]), was = panes[i]->place;
    if (now.id != was.id || now.x != was.x || now.y != was.y || now.width != was.width || now.height != was.height || now.scale != was.scale) return NO;
  }
  return YES;
}

- (void)displaysChanged {
  BOOL is_same = [self hasSameScreens];
  if (trace) fprintf(stderr, "macOS said the screens changed at %.3f, %s\n", now(), is_same ? "but they did not" : "and they did");
  stale = YES;
  if (!is_same) [self interrupted];
  dispatch_async(dispatch_get_main_queue(), ^{
    if (!self->covering && !self->dragging) [self buildPanes];
  });
}

- (BOOL)hasKeys {
  for (Pane *pane in panes)
    if (pane->panel.isKeyWindow) return YES;
  return NO;
}

- (BOOL)isArrow:(double)typed {
  return covering && [self hasKeys] && (is_down(ARROW_UP) || is_down(ARROW_DOWN) || (typed <= arrowAt && arrowAt - typed < KEY_CLOCK_SECONDS));
}

- (BOOL)isTyping {
  double typed = now() - CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventKeyDown);
  if ([self isArrow:typed]) return held && is_letter_down();
  return (held && is_letter_down()) || (downAt > 0 && typed > downAt && (held || typed < upAt));
}

- (void)hearKey:(NSEvent *)event {
  if (event.timestamp > keyAt) [self key:(event.modifierFlags & RIGHT_OPTION) != 0 at:event.timestamp];
}

- (void)readKey { [self key:key_down() at:now()]; }

- (void)key:(BOOL)down at:(double)at {
  if (down == held) return;
  keyAt = at;
  if (!down) {
    [self check];
    held = NO;
    upAt = now();
    say(KindKeyUp, turn, 0);
    return;
  }
  held = YES;
  downAt = now();
  if (CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) & OTHER_KEYS) return;
  if (covering) left = downAt;
  else pressed = downAt;
  say(KindKeyDown, turn, 0);
}

- (void)check {
  CGPoint at = pointer();
  double still = MIN(now() - coveredAt, CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType));
  push((Happening){.kind = KindChecked, .turn = turn, .x = at.x, .y = at.y, .ms = still * 1000, .key = [self isTyping], .button = (NSEvent.pressedMouseButtons & 1) != 0});
}

- (void)startPulse {
  if (pulse || still) return;
  pulse = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
    self->beat = now();
    [self readKey];
    [self check];
    if (self->covering && now() - self->coveredAt > KEYS_SECONDS) [self takeKeys];
    if (!self->held && !self->covering && !self->dragging) {
      [timer invalidate];
      self->pulse = nil;
    }
  }];
  [NSRunLoop.mainRunLoop addTimer:pulse forMode:NSRunLoopCommonModes];
}

- (void)catchEscape {
  if (still) return;
  for (UInt32 i = 0; i < 2; i++)
    if (!escapes[i]) RegisterEventHotKey(ESCAPE, i ? optionKey : 0, (EventHotKeyID){'NICK', i}, GetEventDispatcherTarget(), 0, &escapes[i]);
}

- (void)releaseEscape {
  for (int i = 0; i < 2; i++) {
    if (escapes[i]) UnregisterEventHotKey(escapes[i]);
    escapes[i] = NULL;
  }
}

- (void)takeKeys {
  if ([self hasKeys]) return;
  [panes.firstObject->panel makeKeyWindow];
}

- (void)tick:(CADisplayLink *)sender {
  double at = now(), ms = MIN(50, (at - ticked) * 1000);
  if (trace && ticked > 0 && (at - ticked) > sender.duration * 1.6) fprintf(stderr, "late frame %.1f ms\n", (at - ticked) * 1000);
  if (ticking) return;
  ticked = at;
  ticking = YES;
  CGPoint p = pointer();
  push((Happening){.kind = KindTicked, .turn = turn, .x = p.x, .y = p.y, .ms = ms});
}

- (NSArray<Thing *> *)thingsIn:(CGImageRef)image {
  VNGenerateForegroundInstanceMaskRequest *request = [VNGenerateForegroundInstanceMaskRequest new];
  VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
  [handler performRequests:@[ request ] error:nil];
  VNInstanceMaskObservation *seen = request.results.firstObject;
  NSMutableArray<Thing *> *found = [NSMutableArray new];
  [seen.allInstances enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
    CVPixelBufferRef mask = [seen generateScaledMaskForImageForInstances:[NSIndexSet indexSetWithIndex:index] fromRequestHandler:handler error:nil];
    if (!mask) return;
    CVPixelBufferLockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
    size_t width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask), stride = CVPixelBufferGetBytesPerRow(mask) / 4;
    const float *alpha = CVPixelBufferGetBaseAddress(mask);
    size_t left = width, right = 0, top = height, bottom = 0;
    for (size_t y = 0; y < height; y++)
      for (size_t x = 0; x < width; x++)
        if (alpha[y * stride + x] > 0.02) {
          left = MIN(left, x);
          right = MAX(right, x + 1);
          top = MIN(top, y);
          bottom = MAX(bottom, y + 1);
        }
    if (right > left + 24 && bottom > top + 24) {
      Thing *thing = [Thing new];
      thing.area = CGRectMake(left, top, right - left, bottom - top);
      NSMutableData *bytes = [NSMutableData dataWithLength:(right - left) * (bottom - top)];
      uint8_t *out = bytes.mutableBytes;
      for (size_t y = top; y < bottom; y++)
        for (size_t x = left; x < right; x++) *out++ = (uint8_t)(MAX(0, MIN(1, alpha[y * stride + x])) * 255 + 0.5);
      thing.alpha = bytes;
      [found addObject:thing];
    }
    CVPixelBufferUnlockBaseAddress(mask, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferRelease(mask);
  }];
  return found;
}

- (id<CAMetalDrawable>)nextOn:(Pane *)pane {
  return pane->layer ? [pane->layer nextDrawable] : nil;
}

- (void)blankPanes {
  wet = NO;
  for (Pane *pane in panes) {
    id<CAMetalDrawable> drawable = [self nextOn:pane];
    if (!drawable) continue;
    id<MTLCommandBuffer> buffer = [stage commandBuffer];
    [stage blank:drawable.texture into:buffer];
    [buffer presentDrawable:drawable];
    [buffer commit];
  }
}

- (void)hide {
  shown = NO;
  link.paused = YES;
  ticking = NO;
  for (Pane *pane in panes) [pane->panel orderOut:nil];
  if (left > 0) {
    if (trace) fprintf(stderr, "leave to normal %.1f ms\n", (now() - left) * 1000);
    left = 0;
  }
  [self blankPanes];
  if (stale) [self buildPanes];
}
@end

void nick_start(void) {
  [NSApplication sharedApplication];
  NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
  host = [Host new];
  NSApp.delegate = host;
}

bool nick_open_still(const char *path, double scale) {
  [NSApplication sharedApplication];
  host = [Host new];
  CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:@(path)], NULL);
  if (!source) return false;
  CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
  CFRelease(source);
  if (!image) return false;
  size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
  host->still = blank_pixels(width, height);
  CVPixelBufferLockBaseAddress(host->still, 0);
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(host->still), width, height, 8, CVPixelBufferGetBytesPerRow(host->still), space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
  CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
  CGContextRelease(context);
  CGColorSpaceRelease(space);
  CGImageRelease(image);
  CVPixelBufferUnlockBaseAddress(host->still, 0);
  Pane *pane = [Pane new];
  pane->place = (Place){.id = 1, .width = width / scale, .height = height / scale, .scale = scale};
  [host->panes addObject:pane];
  return true;
}

bool nick_settle(void) { return [[Host new] settleReader]; }

void nick_run(void) { [NSApp run]; }

void nick_quit(void) { exit(1); }

void nick_next(Happening *out) {
  @autoreleasepool {
    double spent = (now() - host->alive) * 1000;
    if (host->trace && host->alive > 0 && spent > 20) fprintf(stderr, "event %d took %.1f ms\n", out->kind, spent);
    host->idle = YES;
    while (dispatch_semaphore_wait(host->waiting, NSThread.isMainThread ? DISPATCH_TIME_NOW : DISPATCH_TIME_FOREVER) != 0) {
      NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture inMode:NSDefaultRunLoopMode dequeue:YES];
      if (event) [NSApp sendEvent:event];
    }
    host->alive = now();
    host->idle = NO;
    @synchronized(host->queue) {
      [host->queue[0] getValue:out size:sizeof *out];
      [host->queue removeObjectAtIndex:0];
    }
    if (out->kind == KindTicked) host->ticking = NO;
  }
}

static size_t nick_displays_now(Place *out, size_t room) {
  for (size_t i = 0; i < MIN(room, host->panes.count); i++) out[i] = host->panes[i]->place;
  return host->panes.count;
}

uint64_t nick_displays(Place *out, size_t room) {
  __block size_t answer;
  on_main(^{ answer = nick_displays_now(out, room); });
  return answer;
}

static void nick_let_go_now(void);

static void nick_cover_now(void) {
  if (host->trace) fprintf(stderr, "covered at %.3f\n", now());
  host->beat = host->coveredAt = now();
  host->covering = YES;
  host->shown = YES;
  if (host->dragging) {
    nick_let_go_now();
    [host blankPanes];
  }
  for (Pane *pane in host->panes) {
    pane->panel.ignoresMouseEvents = NO;
    [pane->panel orderFrontRegardless];
  }
  [host startPulse];
  [host catchEscape];
}

void nick_cover(void) {
  on_main(^{ nick_cover_now(); });
}

static void read_trees(uint64_t turn) {
  NSMutableData *places = [NSMutableData new];
  for (Pane *pane in host->panes) [places appendBytes:&pane->place length:sizeof(Place)];
  dispatch_async(host->work, ^{
    double began = now();
    NSArray<NSData *> *trees = nick_read_trees(places.bytes, places.length / sizeof(Place), getpid());
    dispatch_async(dispatch_get_main_queue(), ^{
      if (turn != host->turn || !host->covering) return;
      host->trees = trees;
      if (host->trace) fprintf(stderr, "apps answered after %.0f ms\n", (now() - began) * 1000);
      say(KindTreeRead, turn, 0);
    });
  });
}

static void read_pane(uint64_t turn, uint32_t index);

static BOOL has_every_picture(void) {
  for (Pane *pane in host->panes)
    if (!pane->pixels) return NO;
  return YES;
}

static void read_first(uint64_t turn) {
  Pane *first = pane_at(host->first);
  if (first && first->pixels && (first->place.scale >= SHARP_SCALE || has_every_picture())) read_pane(turn, host->first);
}

static void give_up(uint64_t turn) {
  if (turn != host->turn || !host->covering || has_every_picture()) return;
  BOOL is_frozen = NO;
  for (Pane *pane in host->panes) is_frozen |= pane->pixels != NULL;
  say(is_frozen ? KindInterrupted : KindCaptureFailed, turn, 0);
}

static void captured(uint64_t turn, uint32_t index, CVPixelBufferRef pixels) {
  Pane *pane = pane_at(index);
  if (!pane) return;
  BOOL is_first = YES;
  for (Pane *other in host->panes) is_first &= other->pixels == NULL;
  [pane forget];
  pane->pixels = CVPixelBufferRetain(pixels);
  pane->frame = [host->stage textureOfPixels:pixels];
  if (is_first) say(KindCaptured, turn, 0);
  else if (wanted == turn) {
    Pane *first = pane_at(host->first);
    if (first && first->marks) read_pane(turn, index);
    else if (first && first->place.scale < SHARP_SCALE && has_every_picture()) read_first(turn);
  }
}

static CVPixelBufferRef listed_picture(CGDirectDisplayID display, size_t width, size_t height, bool is_sharp, NSSet<NSNumber *> *own) {
  typedef CGImageRef (*Lister)(CGRect, CFArrayRef, CGWindowImageOption);
  static Lister picture_of;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ picture_of = (Lister)dlsym(RTLD_DEFAULT, "CGWindowListCreateImageFromArray"); });
  CFArrayRef all = picture_of ? CGWindowListCreate(kCGWindowListOptionOnScreenOnly, kCGNullWindowID) : NULL;
  if (!all) return NULL;
  CFMutableArrayRef others = CFArrayCreateMutable(NULL, 0, NULL);
  for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
    const void *window = CFArrayGetValueAtIndex(all, i);
    if (![own containsObject:@((uintptr_t)window)]) CFArrayAppendValue(others, window);
  }
  CGImageRef image = picture_of(CGDisplayBounds(display), others, is_sharp ? kCGWindowImageBestResolution : kCGWindowImageNominalResolution);
  CFRelease(others);
  CFRelease(all);
  CVPixelBufferRef pixels = image && CGImageGetWidth(image) == width && CGImageGetHeight(image) == height ? blank_pixels(width, height) : NULL;
  if (pixels) {
    CVPixelBufferLockBaseAddress(pixels, 0);
    CGContextRef context = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pixels), width, height, 8, CVPixelBufferGetBytesPerRow(pixels), CGImageGetColorSpace(image), (CGBitmapInfo)kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    CGContextRelease(context);
    CVPixelBufferUnlockBaseAddress(pixels, 0);
  }
  CGImageRelease(image);
  return pixels;
}

static void take(uint64_t turn, NSArray<NSNumber *> *order);

static void landed(uint64_t turn, NSArray<NSNumber *> *order, CVPixelBufferRef pixels) {
  if (turn == host->turn && host->covering) {
    captured(turn, order[0].unsignedIntValue, pixels);
    take(turn, [order subarrayWithRange:NSMakeRange(1, order.count - 1)]);
  }
  CVPixelBufferRelease(pixels);
}

static void take_slowly(uint64_t turn, NSArray<NSNumber *> *order) {
  Pane *pane = pane_at(order[0].unsignedIntValue);
  if (turn != host->turn || !host->covering || !pane) return;
  SCDisplay *display = nil;
  for (SCDisplay *known in host->content.displays)
    if (known.displayID == pane->display) display = known;
  if (!display) {
    give_up(turn);
    return;
  }
  NSMutableArray<SCRunningApplication *> *own = [NSMutableArray new];
  for (SCRunningApplication *app in host->content.applications)
    if (app.processID == getpid()) [own addObject:app];
  SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingApplications:own exceptingWindows:@[]];
  SCStreamConfiguration *shape = [SCStreamConfiguration new];
  shape.width = pane->place.width * pane->place.scale;
  shape.height = pane->place.height * pane->place.scale;
  shape.showsCursor = NO;
  shape.pixelFormat = kCVPixelFormatType_32BGRA;
  shape.captureResolution = SCCaptureResolutionBest;
  [SCScreenshotManager captureSampleBufferWithFilter:filter configuration:shape completionHandler:^(CMSampleBufferRef sample, NSError *error) {
    CVPixelBufferRef pixels = sample ? CVPixelBufferRetain(CMSampleBufferGetImageBuffer(sample)) : NULL;
    if (!pixels) fprintf(stderr, "nick: capture failed: %s\n", error.localizedDescription.UTF8String);
    dispatch_async(dispatch_get_main_queue(), ^{
      if (pixels) landed(turn, order, pixels);
      else give_up(turn);
    });
  }];
}

static void take(uint64_t turn, NSArray<NSNumber *> *order) {
  Pane *pane = order.count > 0 ? pane_at(order[0].unsignedIntValue) : nil;
  if (turn != host->turn || !host->covering || !pane) return;
  CGDirectDisplayID display = pane->display;
  Place place = pane->place;
  NSMutableSet<NSNumber *> *own = [NSMutableSet new];
  for (NSWindow *window in NSApp.windows) [own addObject:@(window.windowNumber)];
  __block BOOL is_settled = NO;
  void (^settle)(CVPixelBufferRef) = ^(CVPixelBufferRef pixels) {
    if (is_settled) CVPixelBufferRelease(pixels);
    else if (pixels) landed(turn, order, pixels);
    else take_slowly(turn, order);
    is_settled = YES;
  };
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
    CVPixelBufferRef pixels = listed_picture(display, place.width * place.scale, place.height * place.scale, place.scale >= SHARP_SCALE, own);
    dispatch_async(dispatch_get_main_queue(), ^{ settle(pixels); });
  });
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LONGEST_LISTING_SECONDS * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ settle(NULL); });
}

static void nick_capture_now(uint64_t turn, uint32_t first) {
  host->turn = turn;
  host->trees = nil;
  host->frozen = host->pressed;
  host->first = first < host->panes.count ? first : 0;
  for (Pane *pane in host->panes) [pane forget];
  if (host->still) {
    CVPixelBufferRef copy = copy_pixels(host->still);
    captured(turn, 0, copy);
    CVPixelBufferRelease(copy);
    return;
  }
  if (!host->content || host->panes.count == 0) {
    [host learnDisplays];
    say(KindCaptureFailed, turn, 0);
    return;
  }
  NSMutableArray<NSNumber *> *order = [NSMutableArray new];
  for (uint32_t i = 0; i < host->panes.count; i++) {
    host->panes[i]->awaited = host->pressed;
    if (i == first) [order insertObject:@(i) atIndex:0];
    else [order addObject:@(i)];
  }
  take(turn, order);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LONGEST_CAPTURE_SECONDS * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ give_up(turn); });
}

void nick_capture(uint64_t turn, uint32_t first) {
  on_main(^{ nick_capture_now(turn, first); });
}

typedef struct {
  uint64_t turn;
  uint32_t index;
} Reading;

static void page_read(void *context, const int32_t *marks, intptr_t marks_count, const uint8_t *letters, intptr_t letters_count, bool is_last) {
  Reading reading = *(Reading *)context;
  if (is_last) free(context);
  NSData *kept = [NSData dataWithBytes:marks length:marks_count * 4], *text = [NSData dataWithBytes:letters length:letters_count];
  dispatch_async(dispatch_get_main_queue(), ^{
    Pane *pane = pane_at(reading.index);
    if (reading.turn != host->turn || !pane || !pane->pixels) return;
    BOOL is_turn_of_others = reading.index == host->first && !pane->marks;
    pane->marks = kept;
    pane->letters = text;
    for (uint32_t i = 0; is_turn_of_others && i < host->panes.count; i++)
      if (i != host->first && host->panes[i]->pixels) read_pane(reading.turn, i);
    if (host->trace) fprintf(stderr, "%s%s read after %.0f ms\n", reading.index == host->first ? "" : "other ", is_last ? "tables" : "text", (now() - host->frozen) * 1000);
    say(KindPageRead, reading.turn, reading.index);
  });
}

static void read_pane(uint64_t turn, uint32_t index) {
  CVPixelBufferRef pixels = CVPixelBufferRetain(host->panes[index]->pixels);
  double scale = host->panes[index]->place.scale;
  dispatch_async(host->work, ^{
    CVPixelBufferRef grown = scale < SHARP_SCALE ? grown_pixels(pixels) : NULL;
    CGImageRef image = image_of(pixels), large = grown ? image_of(grown) : CGImageRetain(image);
    if (grown) dispatch_async(dispatch_get_main_queue(), ^{
        Pane *pane = pane_at(index);
        if (turn == host->turn && pane && pane->pixels && !pane->grown) pane->grown = CVPixelBufferRetain(grown);
        CVPixelBufferRelease(grown);
      });
    CVPixelBufferRelease(pixels);
    Reading *reading = malloc(sizeof *reading);
    *reading = (Reading){turn, index};
    nick_read_page(large, reading, page_read);
    CGImageRelease(large);
    NSArray<Thing *> *found = wanted == turn ? [host thingsIn:image] : nil;
    CGImageRelease(image);
    dispatch_async(dispatch_get_main_queue(), ^{
      Pane *pane = pane_at(index);
      if (turn != host->turn || !pane || !pane->pixels) return;
      pane->things = found;
      if (host->trace) fprintf(stderr, "%sobjects read after %.0f ms\n", index == host->first ? "" : "other ", (now() - host->frozen) * 1000);
      say(KindObjectsFound, turn, index);
    });
  });
}

static void nick_show_now(uint64_t turn) {
  wanted = turn;
  host->ticked = now();
  host->link.paused = NO;
  read_first(turn);
}

void nick_show(uint64_t turn) {
  on_main(^{ nick_show_now(turn); });
}

static void forget_frames(void) {
  wanted = 0;
  nick_stop_reading();
  host->forgetting = NO;
  host->trees = nil;
  for (Pane *pane in host->panes) [pane forget];
  [host->stage setOutlines:NULL count:0];
}

void nick_found(uint64_t turn, uint32_t display) {
  on_main(^{
    if (host->trace) fprintf(stderr, "work %llu done after %.0f ms\n", turn, (now() - host->frozen) * 1000);
    say(KindPageFound, turn, display);
  });
}

static void nick_uncover_now(void) {
  if (host->trace) fprintf(stderr, "uncovered at %.3f\n", now());
  host->covering = NO;
  [host releaseEscape];
  for (Pane *pane in host->panes) pane->panel.ignoresMouseEvents = YES;
  if (!host->dragging) [host hide];
}

void nick_uncover(void) {
  on_main(^{ nick_uncover_now(); });
}

uint32_t nick_held(void) {
  __block uint32_t answer;
  on_main(^{
    BOOL has_picture = NO;
    for (Pane *pane in host->panes) has_picture |= pane->pixels != NULL;
    answer = host->shown | (has_picture ? 2 : 0) | (host->dragging ? 4 : 0) | (host->wet ? 8 : 0);
  });
  return answer;
}

static void nick_forget_now(uint64_t turn) {
  if (turn != host->turn) return;
  if (host->dragging) {
    host->forgetting = YES;
    return;
  }
  forget_frames();
  [host->stage clearPiece];
}

void nick_forget(uint64_t turn) {
  on_main(^{ nick_forget_now(turn); });
}

static void nick_let_go_now(void) {
  uint64_t dropped = host->turn;
  host->dragging = NO;
  forget_frames();
  [host->stage clearPiece];
  if (!host->covering) [host hide];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(COOL_SECONDS * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ say(KindCooled, dropped, 0); });
}

void nick_let_go(void) {
  on_main(^{ nick_let_go_now(); });
}

static size_t nick_marks_now(uint32_t display, int32_t *out, size_t room) {
  Pane *pane = pane_at(display);
  if (!pane || !pane->marks) return 0;
  size_t count = pane->marks.length / 4;
  memcpy(out, pane->marks.bytes, MIN(count, room) * 4);
  return count;
}

uint64_t nick_marks(uint32_t display, int32_t *out, size_t room) {
  __block size_t answer;
  on_main(^{ answer = nick_marks_now(display, out, room); });
  return answer;
}

static size_t nick_nodes_now(uint32_t display, int32_t *out, size_t room) {
  if (display >= host->trees.count) return 0;
  size_t count = host->trees[display].length / 4;
  memcpy(out, host->trees[display].bytes, MIN(count, room) * 4);
  return count;
}

uint64_t nick_nodes(uint32_t display, int32_t *out, size_t room) {
  __block size_t answer;
  on_main(^{ answer = nick_nodes_now(display, out, room); });
  return answer;
}

static size_t nick_letters_now(uint32_t display, uint8_t *out, size_t room) {
  Pane *pane = pane_at(display);
  if (!pane || !pane->letters) return 0;
  memcpy(out, pane->letters.bytes, MIN(pane->letters.length, room));
  return pane->letters.length;
}

uint64_t nick_letters(uint32_t display, uint8_t *out, size_t room) {
  __block size_t answer;
  on_main(^{ answer = nick_letters_now(display, out, room); });
  return answer;
}

static size_t nick_object_now(uint32_t display, size_t index, int32_t *area, size_t area_room, uint8_t *alpha, size_t room) {
  Pane *pane = pane_at(display);
  if (!pane || index >= pane->things.count || area_room < 4) return 0;
  Thing *thing = pane->things[index];
  area[0] = thing.area.origin.x;
  area[1] = thing.area.origin.y;
  area[2] = thing.area.size.width;
  area[3] = thing.area.size.height;
  if (room >= thing.alpha.length) memcpy(alpha, thing.alpha.bytes, thing.alpha.length);
  return thing.alpha.length;
}

uint64_t nick_object(uint32_t display, uint64_t index, int32_t *area, size_t area_room, uint8_t *alpha, size_t room) {
  __block size_t answer;
  on_main(^{ answer = nick_object_now(display, index, area, area_room, alpha, room); });
  return answer;
}

static bool is_inside(CVPixelBufferRef pixels, int64_t x, int64_t y, int64_t width, int64_t height, size_t room) {
  return pixels && x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= (int64_t)CVPixelBufferGetWidth(pixels) && y + height <= (int64_t)CVPixelBufferGetHeight(pixels) && room >= (size_t)(width * height * 4);
}

static bool copy_out(CVPixelBufferRef pixels, int64_t x, int64_t y, int64_t width, int64_t height, uint8_t *rgba, size_t room) {
  if (!is_inside(pixels, x, y, width, height, room)) return false;
  CVPixelBufferLockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
  size_t stride = CVPixelBufferGetBytesPerRow(pixels);
  for (int64_t row = 0; row < height; row++) {
    const uint8_t *from = (uint8_t *)CVPixelBufferGetBaseAddress(pixels) + (y + row) * stride + x * 4;
    for (int64_t i = 0; i < width; i++, from += 4, rgba += 4) {
      rgba[0] = from[2];
      rgba[1] = from[1];
      rgba[2] = from[0];
      rgba[3] = 255;
    }
  }
  CVPixelBufferUnlockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
  return true;
}

bool nick_read_pixels(uint32_t display, int64_t x, int64_t y, int64_t width, int64_t height, uint8_t *rgba, size_t room) {
  __block bool answer;
  on_main(^{ answer = copy_out(pixels_at(display), x, y, width, height, rgba, room); });
  return answer;
}

bool nick_read_grown(uint32_t display, int64_t x, int64_t y, int64_t width, int64_t height, uint8_t *rgba, size_t room) {
  __block bool answer;
  on_main(^{ answer = copy_out(grown_at(display), x, y, width, height, rgba, room); });
  return answer;
}

static bool nick_write_pixels_now(uint32_t display, int64_t x, int64_t y, int64_t width, int64_t height, const uint8_t *rgba, size_t room) {
  Pane *pane = pane_at(display);
  if (!pane || !is_inside(pane->pixels, x, y, width, height, room)) return false;
  CVPixelBufferLockBaseAddress(pane->pixels, 0);
  size_t stride = CVPixelBufferGetBytesPerRow(pane->pixels);
  for (int64_t row = 0; row < height; row++) {
    uint8_t *to = (uint8_t *)CVPixelBufferGetBaseAddress(pane->pixels) + (y + row) * stride + x * 4;
    for (int64_t i = 0; i < width; i++, to += 4, rgba += 4) {
      to[0] = rgba[2];
      to[1] = rgba[1];
      to[2] = rgba[0];
    }
  }
  CVPixelBufferUnlockBaseAddress(pane->pixels, 0);
  return true;
}

bool nick_write_pixels(uint32_t display, int64_t x, int64_t y, int64_t width, int64_t height, const uint8_t *rgba, size_t room) {
  __block bool answer;
  on_main(^{ answer = nick_write_pixels_now(display, x, y, width, height, rgba, room); });
  return answer;
}

static void nick_to_srgb_now(uint32_t display, uint64_t width, uint64_t height, uint8_t *rgba, size_t room) {
  Pane *pane = pane_at(display);
  if (!pane || !pane->screen || room < width * height * 4) return;
  CGColorSpaceRef to = CGColorSpaceCreateWithName(kCGColorSpaceSRGB), from = pane->screen.colorSpace.CGColorSpace;
  NSData *copy = [NSData dataWithBytes:rgba length:width * height * 4];
  CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)copy);
  CGImageRef image = CGImageCreate(width, height, 8, 32, width * 4, from, (CGBitmapInfo)kCGImageAlphaNoneSkipLast, provider, NULL, false, kCGRenderingIntentDefault);
  NSMutableData *out = [NSMutableData dataWithLength:width * height * 4];
  CGContextRef target = CGBitmapContextCreate(out.mutableBytes, width, height, 8, width * 4, to, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
  if (target && image) {
    CGContextDrawImage(target, CGRectMake(0, 0, width, height), image);
    const uint8_t *done = out.bytes;
    for (size_t i = 0; i < width * height; i++) memcpy(rgba + i * 4, done + i * 4, 3);
  }
  CGContextRelease(target);
  CGImageRelease(image);
  CGDataProviderRelease(provider);
  CGColorSpaceRelease(to);
}

void nick_to_srgb(uint32_t display, uint64_t width, uint64_t height, uint8_t *rgba, size_t room) {
  on_main(^{ nick_to_srgb_now(display, width, height, rgba, room); });
}

static void nick_set_piece_now(uint64_t width, uint64_t height, const uint8_t *rgba, size_t room) {
  if (width > 0 && height > 0 && room >= width * height * 4) [host->stage setPieceWidth:width height:height rgba:rgba];
}

void nick_set_piece(uint64_t width, uint64_t height, const uint8_t *rgba, size_t room) {
  on_main(^{ nick_set_piece_now(width, height, rgba, room); });
}

static void nick_draw_now(const Scene *scene, const float *drops, size_t floats) {
  if (!host->shown) return;
  host->wet = floats > 0;
  @autoreleasepool {
    if (host->forgetting && scene->frame <= 0) forget_frames();
    id<MTLCommandBuffer> buffer = [host->stage commandBuffer];
    [host->stage poolDrops:drops count:floats / 3 scene:*scene into:buffer];
    BOOL is_first_glass = YES;
    for (Pane *pane in host->panes) is_first_glass &= pane->awaited > 0;
    for (Pane *pane in host->panes) {
      simd_float2 origin = simd_make_float2(pane->place.x, pane->place.y), size = simd_make_float2(pane->place.width, pane->place.height);
      if (host->still) {
        if (!host->film) {
          MTLTextureDescriptor *wanted = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:size.x * pane->place.scale height:size.y * pane->place.scale mipmapped:NO];
          wanted.usage = MTLTextureUsageRenderTarget;
          host->film = [host->stage.device newTextureWithDescriptor:wanted];
        }
        [host->stage drawScene:*scene frame:pane->frame origin:origin size:size scale:pane->place.scale to:host->film into:buffer];
        continue;
      }
      id<CAMetalDrawable> drawable = [host nextOn:pane];
      if (!drawable) continue;
      [host->stage drawScene:*scene frame:pane->frame origin:origin size:size scale:pane->place.scale to:drawable.texture into:buffer];
      if (pane->awaited > 0 && pane->frame) {
        double from = pane->awaited;
        pane->awaited = 0;
        if (host->trace && is_first_glass) [drawable addPresentedHandler:^(id<MTLDrawable> shown) {
          if (shown.presentedTime > 0) fprintf(stderr, "key to glass %.1f ms\n", (shown.presentedTime - from) * 1000);
        }];
        if (host->trace) [buffer addCompletedHandler:^(id<MTLCommandBuffer> drawn) { fprintf(stderr, "key to %s drawn %.1f ms\n", is_first_glass ? "pointer screen" : "other screen", (now() - from) * 1000); }];
      }
      [buffer presentDrawable:drawable];
    }
    BOOL is_first = host->pressed > 0;
    host->pressed = 0;
    [buffer commit];
    if (is_first && !host->still) dispatch_async(dispatch_get_main_queue(), ^{
        if (!host->covering) return;
        [host takeKeys];
        if (AXIsProcessTrusted()) read_trees(host->turn);
      });
    if (host->still) [buffer waitUntilCompleted];
  }
}

void nick_draw(const Scene *scene, const float *drops, size_t floats) {
  on_main(^{ nick_draw_now(scene, drops, floats); });
}

static void film_hint(uint8_t *bgra) {
  size_t width = host->film.width, height = host->film.height;
  double scale = host->panes[0]->place.scale;
  NSSize size = host->hintView.frame.size;
  if (host->hintView.line.length == 0) return;
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(bgra, width, height, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
  CGContextScaleCTM(context, scale, scale);
  CGContextTranslateCTM(context, host->hintAt.x - size.width / 2, height / scale - host->hintAt.y - size.height / 2);
  NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:NO];
  [host->hintView drawRect:host->hintView.bounds];
  NSGraphicsContext.currentContext = nil;
  CGContextRelease(context);
  CGColorSpaceRelease(space);
}

uint64_t nick_film(uint8_t *bgra, size_t room) {
  size_t need = host->film.width * host->film.height * 4;
  if (room >= need) [host->film getBytes:bgra bytesPerRow:host->film.width * 4 fromRegion:MTLRegionMake2D(0, 0, host->film.width, host->film.height) mipmapLevel:0];
  if (room < need) return need;
  CVPixelBufferLockBaseAddress(host->still, kCVPixelBufferLock_ReadOnly);
  uint8_t *whole = bgra;
  size_t stride = CVPixelBufferGetBytesPerRow(host->still);
  for (size_t y = 0; y < host->film.height; y++) {
    const uint8_t *under = (uint8_t *)CVPixelBufferGetBaseAddress(host->still) + y * stride;
    for (size_t x = 0; x < host->film.width; x++, under += 4, bgra += 4) {
      uint32_t left = 255 - bgra[3];
      if (left == 0) continue;
      for (int c = 0; c < 3; c++) bgra[c] = MIN(255, bgra[c] + under[c] * left / 255);
      bgra[3] = 255;
    }
  }
  CVPixelBufferUnlockBaseAddress(host->still, kCVPixelBufferLock_ReadOnly);
  film_hint(whole);
  return need;
}

double nick_slowest_gpu_ms(void) { return host->stage.slowestGpuMs; }

static void nick_offer_now(const char *type, const uint8_t *bytes, size_t length) {
  NSString *name = @(type);
  if (!host->flavors[name]) [host->order addObject:name];
  host->flavors[name] = [NSData dataWithBytes:bytes length:length];
}

void nick_offer(const char *type, const uint8_t *bytes, size_t length) {
  on_main(^{ nick_offer_now(type, bytes, length); });
}

static NSPasteboardItem *offered(void) {
  NSPasteboardItem *item = [NSPasteboardItem new];
  for (NSString *type in host->order) [item setData:host->flavors[type] forType:type];
  [host->order removeAllObjects];
  [host->flavors removeAllObjects];
  return item;
}

static bool nick_copy_now(void) {
  const char *name = getenv("NICK_PASTEBOARD");
  NSPasteboard *board = name ? [NSPasteboard pasteboardWithName:@(name)] : host->still ? [NSPasteboard pasteboardWithName:@"nick-still"] : NSPasteboard.generalPasteboard;
  [board clearContents];
  return [board writeObjects:@[ offered() ]];
}

bool nick_copy(void) {
  __block bool answer;
  on_main(^{ answer = nick_copy_now(); });
  return answer;
}

static bool nick_lift_now(void) {
  NSPasteboardItem *item = offered();
  if (host->still) return host->dragging = YES;
  if (!host->source || !host->press || !(NSEvent.pressedMouseButtons & 1)) return false;
  host->dragging = YES;
  NSDraggingItem *dragged = [[NSDraggingItem alloc] initWithPasteboardWriter:item];
  NSPoint at = [host->source convertPoint:host->press.locationInWindow fromView:nil];
  [dragged setDraggingFrame:NSMakeRect(at.x, at.y, 2, 2) contents:[[NSImage alloc] initWithSize:NSMakeSize(2, 2)]];
  NSDraggingSession *session = [host->source beginDraggingSessionWithItems:@[ dragged ] event:host->press source:host->source];
  session.animatesToStartingPositionsOnCancelOrFail = NO;
  host->press = nil;
  return true;
}

bool nick_lift(void) {
  __block bool answer;
  on_main(^{ answer = nick_lift_now(); });
  return answer;
}

static NSImage *menu_icon(void) {
  static const NSPoint MARK[] = {
    {1.4, 11.6}, {4.8, 7.0}, {9.6, 2.8}, {16.6, 0.6}, {14.0, 5.0}, {11.2, 7.7}, {7.9, 9.6}, {7.9, 11.4}, {9.7, 12.3}, {9.7, 14.4}, {9.7, 16.1}, {8.3, 17.5},
    {6.6, 17.5}, {4.9, 17.5}, {3.5, 16.1}, {3.5, 14.4}, {3.5, 12.5}, {5.2, 12.0}, {5.3, 10.6}, {4.0, 11.0}, {2.7, 11.3}, {1.4, 11.6},
  };
  NSImage *icon = [NSImage imageWithSize:NSMakeSize(MENU_ICON_SIDE, MENU_ICON_SIDE) flipped:YES drawingHandler:^(NSRect all) {
    NSBezierPath *mark = [NSBezierPath bezierPath];
    [mark moveToPoint:MARK[0]];
    for (size_t i = 1; i < sizeof MARK / sizeof *MARK; i += 3) [mark curveToPoint:MARK[i + 2] controlPoint1:MARK[i] controlPoint2:MARK[i + 1]];
    [mark fill];
    return YES;
  }];
  icon.template = YES;
  icon.accessibilityDescription = @"Nick";
  return icon;
}

static void nick_say_now(const char *line) {
  if (!host->status) return;
  host->status.button.image = menu_icon();
  host->status.button.imagePosition = NSImageOnly;
  host->note.title = @(line);
}

void nick_say(const char *line) {
  on_main(^{ nick_say_now(line); });
}

uint64_t nick_wall_ms(void) { return (uint64_t)(NSDate.date.timeIntervalSince1970 * 1000); }

bool nick_may_look(void) { return CGPreflightScreenCaptureAccess(); }

bool nick_may_look_afresh(void) {
  NSTask *task = [NSTask new];
  task.executableURL = NSBundle.mainBundle.executableURL;
  task.arguments = @[ @"--may-look" ];
  if (![task launchAndReturnError:nil]) return false;
  [task waitUntilExit];
  return task.terminationStatus == 0;
}

bool nick_is_on_its_own(void) { return is_on_its_own(); }

bool nick_was_reopened(void) { return [NSProcessInfo.processInfo.arguments containsObject:@"--reopened"]; }

bool nick_is_same_nick(void) { return is_known(@"ScreenCapture"); }

void nick_clear_approval(void) { clear(@"ScreenCapture"); }

void nick_ask_approval(void) {
  on_main(^{ CGRequestScreenCaptureAccess(); });
}

void nick_open_again(void) {
  NSTask *task = [NSTask new];
  task.executableURL = [NSURL fileURLWithPath:@"/bin/sh"];
  task.arguments = @[ @"-c", @"while kill -0 $0 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$1\" --args --reopened", @(getpid()).stringValue, NSBundle.mainBundle.bundlePath ];
  if (![task launchAndReturnError:nil]) return;
  on_main(^{ [NSApp terminate:nil]; });
}

uint32_t nick_choice(uint32_t which) {
  if (which == ChoiceCalm) return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
  if (which == ChoiceLog && getenv("NICK_LOG")) return 1;
  return (uint32_t)[NSUserDefaults.standardUserDefaults integerForKey:CHOICES[which]];
}

@implementation HintView
- (NSAttributedString *)styled {
  NSColor *color = NSColor.whiteColor;
  return [[NSAttributedString alloc] initWithString:self.line attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:15 weight:NSFontWeightMedium], NSForegroundColorAttributeName : color}];
}
- (NSSize)fittingSize {
  NSSize text = self.styled.size;
  return NSMakeSize(ceil(text.width) + 40, ceil(text.height) + 22);
}
- (void)drawRect:(NSRect)area {
  [[NSColor colorWithSRGBRed:0.09 green:0.08 blue:0.09 alpha:0.94] setFill];
  NSRect inside = NSInsetRect(self.bounds, 1, 1);
  NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:inside xRadius:inside.size.height / 2 yRadius:inside.size.height / 2];
  [pill fill];
  [[NSColor colorWithWhite:1 alpha:0.18] setStroke];
  [pill stroke];
  [self.styled drawAtPoint:NSMakePoint(20, 11)];
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  return YES;
}
- (void)mouseDown:(NSEvent *)event {
  if (!self.asksPermission) return;
  [host openSettings];
  [host->hintPanel orderOut:nil];
}
- (void)resetCursorRects {
  if (self.asksPermission) [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor];
}
@end

static void nick_hint_now(NSString *line, double x, double y, double seconds, bool asks_permission) {
  uint64_t mine = ++host->hinted;
  if (host->still) {
    host->hintView = [HintView new];
    host->hintView.line = line;
    host->hintView.frameSize = host->hintView.fittingSize;
    double half = host->hintView.frame.size.width / 2, width = host->panes[0]->place.width;
    host->hintAt = CGPointMake(MAX(half + 12, MIN(width - half - 12, x)), y);
    return;
  }
  if (line.length == 0) {
    [host->hintPanel orderOut:nil];
    return;
  }
  if (!host->hintPanel) {
    host->hintView = [HintView new];
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSZeroRect styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    panel.level = NSScreenSaverWindowLevel + 1;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = YES;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.releasedWhenClosed = NO;
    panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;
    panel.contentView = host->hintView;
    host->hintPanel = panel;
  }
  host->hintView.line = line;
  host->hintView.asksPermission = asks_permission;
  host->hintPanel.ignoresMouseEvents = !asks_permission;
  NSSize size = host->hintView.fittingSize;
  NSPoint middle = NSMakePoint(x, lead_height() - y);
  NSRect room = NSScreen.mainScreen.frame;
  for (NSScreen *screen in NSScreen.screens)
    if (NSPointInRect(middle, screen.frame)) room = screen.frame;
  NSRect place = NSMakeRect(middle.x - size.width / 2, middle.y - size.height / 2, size.width, size.height);
  place.origin.x = MAX(NSMinX(room) + 12, MIN(NSMaxX(room) - size.width - 12, place.origin.x));
  place.origin.y = MAX(NSMinY(room) + 12, MIN(NSMaxY(room) - size.height - 12, place.origin.y));
  [host->hintPanel setFrame:NSIntegralRect(place) display:NO];
  host->hintView.needsDisplay = YES;
  [host->hintPanel invalidateCursorRectsForView:host->hintView];
  [host->hintPanel orderFrontRegardless];
  [host->hintPanel invalidateShadow];
  NSAccessibilityPostNotificationWithUserInfo(host->hintPanel, NSAccessibilityAnnouncementRequestedNotification, @{NSAccessibilityAnnouncementKey : line, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
  if (seconds > 0)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      if (host->hinted == mine) [host->hintPanel orderOut:nil];
    });
}

void nick_hint(const char *line, double x, double y, double seconds, bool asks_permission) {
  NSString *kept = @(line);
  on_main(^{ nick_hint_now(kept, x, y, seconds, asks_permission); });
}

void nick_outline(const float *spots, size_t floats) {
  on_main(^{ [host->stage setOutlines:spots count:floats / 2]; });
}
