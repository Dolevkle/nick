// Throwaway: three glows and three peels over a really frozen screen. It exports nothing, because it has
// no redaction: a drop never delivers data and a click never copies.
#import <Cocoa/Cocoa.h>
#import <CoreImage/CoreImage.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <QuartzCore/QuartzCore.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <Vision/Vision.h>

static NSString *const SHADER = @R"(
#include <metal_stdlib>
using namespace metal;
struct Look { float4 box; float4 old; float2 size; float2 pointer; float time; float on; float oldOn; float frame; int glow; int hole; float pulse; float pad; };
struct V { float4 p [[position]]; float2 u; };
vertex V full(uint i [[vertex_id]]) { float2 u = float2((i << 1) & 2, i & 2); V o; o.p = float4(u * float2(2, -2) + float2(-1, 1), 0, 1); o.u = u; return o; }
constexpr sampler s(filter::linear, address::clamp_to_zero);
static float mask(texture2d<float> t, float2 at, float4 box) { float2 q = (at - box.xy) / box.zw; return any(q < 0) || any(q > 1) ? 0 : t.sample(s, q).r; }
static float noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); auto h = [](float2 q) { return fract(sin(dot(q, float2(127.1, 311.7))) * 43758.5453); };
  return mix(mix(h(i), h(i + float2(1, 0)), f.x), mix(h(i + float2(0, 1)), h(i + 1), f.x), f.y); }
static float3 lit(float3 c, float2 at, texture2d<float> m, texture2d<float> near, texture2d<float> far, float4 box, constant Look &k, float on) {
  if (on < 0.003) return c;
  float in = mask(m, at, box), a = mask(near, at, box), b = mask(far, at, box), out = 1 - in;
  float edge = saturate(1 - abs(a - 0.5) * 3.2);
  float3 blood = float3(0.86, 0.02, 0.05), hot = float3(1.0, 0.25, 0.16);
  float beat = 0.5 + 0.5 * sin(k.time * 2.4);
  if (k.glow == 0) {
    float halo = saturate(b * 2.1) * out;
    c = mix(c, blood, halo * on * (0.62 + 0.14 * beat));
    c = mix(c, hot, edge * on * 0.8);
  } else if (k.glow == 1) {
    float2 mid = box.xy + box.zw * 0.5; float turn = atan2(at.y - mid.y, at.x - mid.x) / 6.2831853 + 0.5;
    float run = pow(0.5 + 0.5 * cos((turn - k.time * 0.33) * 6.2831853), 6.0) + 0.55 * pow(0.5 + 0.5 * cos((turn - k.time * 0.33 + 0.5) * 6.2831853), 10.0);
    float vein = 0.35 + 0.8 * noise(at * 0.016 + float2(0, k.time * 0.7)) * noise(at * 0.009 - k.time * 0.3);
    c = mix(c, blood * 0.8, saturate(b * 2.0) * out * on * saturate(vein));
    c = mix(c, mix(blood, float3(1, 0.72, 0.6), saturate(run)), edge * on);
    c += hot * run * saturate(a * 1.4) * out * on * 0.55;
  } else {
    float gray = dot(c, float3(0.3, 0.59, 0.11));
    c = mix(c, mix(float3(gray), c, 0.35) * 0.42, on * out * (1 - 0.35 * saturate(b * 2)));
    c = mix(c, blood * 1.1, saturate(a * 1.7) * out * on * 0.75);
    c = mix(c, hot, edge * on * 0.55);
  }
  return mix(c, float3(1, 0.8, 0.75), in * k.pulse * on * 0.55);
}
fragment float4 screen(V v [[stage_in]], constant Look &k [[buffer(0)]], texture2d<float> f [[texture(0)]], texture2d<float> m [[texture(1)]], texture2d<float> n [[texture(2)]], texture2d<float> w [[texture(3)]],
    texture2d<float> om [[texture(4)]], texture2d<float> on [[texture(5)]], texture2d<float> ow [[texture(6)]]) {
  constexpr sampler edge(filter::linear, address::clamp_to_edge);
  float2 at = v.u * k.size; float3 c = f.sample(edge, v.u).rgb;
  if (k.hole) { float in = mask(m, at, k.box), a = mask(n, at, k.box); c = mix(c, float3(0.13, 0.0, 0.015) + 0.05 * noise(at * 0.09), in * 0.92); c = mix(c, float3(0.5, 0, 0.03), saturate(1 - abs(a - 0.5) * 3) * 0.7); }
  else { c = lit(c, at, om, on, ow, k.old, k, k.oldOn); c = lit(c, at, m, n, w, k.box, k, k.on); }
  return float4(c, 1) * k.frame;
}
struct Piece { float4 box; float2 size; float2 pull; float2 grab; float t; float scale; float lift; float fade; int peel; float wobble; };
struct P { float4 p [[position]]; float2 u; float shade; float back; };
vertex P piece(uint i [[vertex_id]], constant Piece &k [[buffer(0)]], constant float2 &shadow [[buffer(1)]]) {
  const uint N = 40; uint q = i / 6, c = i % 6; uint2 cell = uint2(q % N, q / N); uint2 o = uint2(c == 1 || c == 2 || c == 4, c == 2 || c == 4 || c == 5);
  float2 u = float2(cell + o) / N; float2 at = u * k.box.zw; float shade = 0, back = 0; float2 g = k.grab;
  if (k.peel == 1 && k.t < 1) { // curl: a cylinder rolls across the piece from the corner nearest the pointer
    float2 half_ = k.box.zw * 0.5; float2 away = normalize(half_ - g + float2(0.01, 0.013)); float len = abs(away.x) * k.box.z + abs(away.y) * k.box.w; float2 start = float2(away.x > 0 ? 0 : k.box.z, away.y > 0 ? 0 : k.box.w);
    float r = max(len * 0.13, 14.0); float line = sin(k.t * 3.14159) * len * 0.62; float d = line - dot(at - start, away);
    if (d > 0) { float a = d / r; float x = a < 3.14159 ? -r * sin(a) : d - 3.14159 * r; at += away * (d + x); shade = a < 3.14159 ? 0.45 * sin(a) : 0.12; back = a > 1.5708 ? 1 : 0; }
  }
  float2 place = k.box.xy + g + (at - g) * k.scale + k.pull;
  if (k.peel == 2 && k.t < 1) { // snap: far parts hold on to the page and stretch, then let go
    float hold = smoothstep(0.0, 1.0, saturate(length(at - g) / max(length(k.box.zw) * 0.42, 1.0))) * (1 - k.t); place -= k.pull * hold; }
  float2 fromG = (at - g); place += float2(-fromG.y, fromG.x) * k.wobble;
  place += shadow * k.lift;
  P v; v.p = float4(place / k.size * float2(2, -2) + float2(-1, 1), 0, 1); v.u = u; v.shade = shade; v.back = back; return v;
}
fragment float4 pieceColor(P v [[stage_in]], constant Piece &k [[buffer(0)]], constant Look &l [[buffer(1)]], texture2d<float> f [[texture(0)]], texture2d<float> m [[texture(1)]], texture2d<float> n [[texture(2)]]) {
  constexpr sampler e(filter::linear, address::clamp_to_edge);
  float2 at = l.box.xy + v.u * l.box.zw; float a = m.sample(e, v.u).r; float3 c = f.sample(e, at / k.size).rgb;
  c = mix(c, float3(0.93, 0.86, 0.84), v.back * 0.88); c *= 1 - v.shade; float rim = saturate(1 - abs(n.sample(e, v.u).r - 0.5) * 3) * (1 - v.back); c = mix(c, float3(1, 0.2, 0.14), rim * 0.55 * k.lift);
  return float4(c, 1) * a * k.fade;
}
fragment float4 pieceShadow(P v [[stage_in]], constant Piece &k [[buffer(0)]], texture2d<float> w [[texture(0)]]) { constexpr sampler e(filter::linear, address::clamp_to_zero); return float4(0.10, 0, 0.01, 1) * 0.0 + float4(0, 0, 0, saturate(w.sample(e, v.u).r) * 0.42 * k.lift * k.fade); }
)";

static double fakeClock; // set only while drawing the demo to files
static double clockNow(void) { return fakeClock > 0 ? fakeClock : CACurrentMediaTime(); }

typedef struct { simd_float4 box, old; simd_float2 size, pointer; float time, on, oldOn, frame; int glow, hole; float pulse, pad; } Look;
typedef struct { simd_float4 box; simd_float2 size, pull, grab; float t, scale, lift, fade; int peel; float wobble; } Piece;

@interface Item : NSObject { @public CGRect box; NSString *kind; id<MTLTexture> mask, near, far; } @end
@implementation Item @end

static float spring(float *v, float x, float to, float w, float z, float dt) { // one damped step, in small slices
  for (int i = 0; i < 4; i++) { float h = dt / 4; *v += (w * w * (to - x) - 2 * z * w * *v) * h; x += *v * h; } return x; }

@interface Feel : NSObject <NSApplicationDelegate, NSDraggingSource> @end
@interface Glass : NSView { @public __weak Feel *feel; } @end

@implementation Feel {
  id<MTLDevice> dev; id<MTLCommandQueue> queue; id<MTLRenderPipelineState> screenPass, piecePass, shadowPass; id<MTLTexture> frame, none;
  NSPanel *panel; Glass *glass; CAMetalLayer *layer; CADisplayLink *link; NSStatusItem *status; NSTextField *tag; SCShareableContent *content; CIContext *ci;
  NSMutableArray<Item *> *items; Item *now, *was; CGFloat k; NSSize size;
  BOOL held, frozen, dragging, warm; double freed; long turn; int glow, peel; double born, last, pressed, peelStart, dropAt; NSMutableArray<NSNumber *> *freezes;
  float on, vOn, wasOn, pulse, px, py, vx, vy, scale, vScale, lift, wobble, vWobble, frameOn; CGPoint grab, pointer; dispatch_queue_t work; BOOL dropped; id<MTLTexture> demo;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
  dev = MTLCreateSystemDefaultDevice(); queue = [dev newCommandQueue]; items = [NSMutableArray new]; freezes = [NSMutableArray new]; ci = [CIContext contextWithMTLDevice:dev]; work = dispatch_queue_create("find", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_USER_INTERACTIVE, 0));
  NSError *e; id<MTLLibrary> lib = [dev newLibraryWithSource:SHADER options:nil error:&e]; if (!lib) { fprintf(stderr, "%s\n", e.localizedDescription.UTF8String); exit(1); }
  screenPass = [self pass:lib v:@"full" f:@"screen"]; piecePass = [self pass:lib v:@"piece" f:@"pieceColor"]; shadowPass = [self pass:lib v:@"piece" f:@"pieceShadow"];
  MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm width:1 height:1 mipmapped:NO]; none = [dev newTextureWithDescriptor:d]; uint8_t zero = 0; [none replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&zero bytesPerRow:1];
  glow = (int)[NSUserDefaults.standardUserDefaults integerForKey:@"glow"]; peel = (int)[NSUserDefaults.standardUserDefaults integerForKey:@"peel"];
  if (getenv("GLOW")) glow = atoi(getenv("GLOW")); if (getenv("PEEL")) peel = atoi(getenv("PEEL"));
  [self buildWindow]; [self buildMenu];
  if (getenv("DEMO")) { [self demoFrom:@(getenv("DEMO")) to:@(getenv("OUT"))]; exit(0); }
  if (!CGPreflightScreenCaptureAccess()) CGRequestScreenCaptureAccess();
  [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES completionHandler:^(SCShareableContent *c, NSError *x) { self->content = c; }];
  [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged handler:^(NSEvent *ev) { [self key]; }];
  [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged handler:^(NSEvent *ev) { [self key]; return ev; }];
  [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t) { [self key]; }]; // covers a missed key-up
  dispatch_async(work, ^{ CGContextRef c = CGBitmapContextCreate(NULL, 400, 300, 8, 0, CGColorSpaceCreateWithName(kCGColorSpaceSRGB), (int)kCGImageAlphaNoneSkipLast); CGImageRef im = CGBitmapContextCreateImage(c);
    [[[VNImageRequestHandler alloc] initWithCGImage:im options:@{}] performRequests:@[ [self textRequest], [VNGenerateForegroundInstanceMaskRequest new] ] error:nil]; CGImageRelease(im); CGContextRelease(c);
    dispatch_async(dispatch_get_main_queue(), ^{ self->warm = YES; self->status.button.title = @"🩸"; printf("ready\n"); fflush(stdout); }); });
}
// Draws a scripted session over a still picture into one raw video file: point at item one, then two, pull two away, drop it.
- (void)demoFrom:(NSString *)path to:(NSString *)dir {
  CIImage *still = [CIImage imageWithContentsOfURL:[NSURL fileURLWithPath:path]]; size_t W = still.extent.size.width, H = still.extent.size.height; size = NSMakeSize(W / k, H / k);
  CVPixelBufferRef p; CVPixelBufferCreate(NULL, W, H, kCVPixelFormatType_32BGRA, (__bridge CFDictionaryRef) @{ (id)kCVPixelBufferIOSurfacePropertiesKey : @{} }, &p); CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); [ci render:still toCVPixelBuffer:p bounds:still.extent colorSpace:srgb];
  MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:W height:H mipmapped:NO]; frame = [dev newTextureWithDescriptor:d iosurface:CVPixelBufferGetIOSurface(p) plane:0]; d.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead; demo = [dev newTextureWithDescriptor:d];
  double x[6]; NSArray *a = [@(getenv("PATHXY")) componentsSeparatedByString:@","]; for (int i = 0; i < 6; i++) x[i] = [a[i] doubleValue];
  frozen = YES; frameOn = 1; fakeClock = born = last = 1; double t0 = CACurrentMediaTime(); [self findObjects:p turn:turn]; [self findText:p turn:turn]; printf("found in %.0f ms\n", (CACurrentMediaTime() - t0) * 1000); [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
  for (Item *i in items) printf("  %s %.0f,%.0f %.0fx%.0f\n", i->kind.UTF8String, i->box.origin.x + 70, i->box.origin.y + 70, i->box.size.width - 140, i->box.size.height - 140);
  FILE *out = fopen(dir.UTF8String, "w"); uint8_t *raw = malloc(W * H * 4); double cost = 0;
  for (int f = 0; f < 168; f++) { double t = f / 60.0; fakeClock = 1 + t; double u = t < 0.5 ? 0 : t < 0.8 ? (t - 0.5) / 0.3 : 1; u = u * u * (3 - 2 * u); double v = t < 1.6 ? 0 : MIN(1, (t - 1.6) / 0.75); v = v * v * (3 - 2 * v); pointer = CGPointMake(x[0] + (x[2] - x[0]) * u + (x[4] - x[2]) * v, x[1] + (x[3] - x[1]) * u + (x[5] - x[3]) * v);
    if (t >= 1.62 && !dragging && now) { dragging = YES; peelStart = last = clockNow(); grab = CGPointMake(x[2] - now->box.origin.x, x[3] - now->box.origin.y); scale = 1; } if (t > 2.6 && !dropAt) dropAt = clockNow(); if (dropAt && clockNow() - dropAt > 0.19) break;
    [self step]; double c = CACurrentMediaTime(); [self render]; cost = MAX(cost, CACurrentMediaTime() - c); [demo getBytes:raw bytesPerRow:W * 4 fromRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0];
    if (dragging) { CVPixelBufferLockBaseAddress(p, 1); uint8_t *live = CVPixelBufferGetBaseAddress(p); size_t S = CVPixelBufferGetBytesPerRow(p); for (size_t y = 0; y < H; y++) for (size_t q = 0; q < W * 4; q += 4) { uint8_t *o = raw + y * W * 4 + q, *b = live + y * S + q; int left = 255 - o[3]; for (int z = 0; z < 3; z++) o[z] = MIN(255, o[z] + b[z] * left / 255); } CVPixelBufferUnlockBaseAddress(p, 1); }
    fwrite(raw, 1, W * H * 4, out); }
  fclose(out);
  printf("%zux%zu, slowest frame drawn in %.1f ms\n", W, H, cost * 1000);
}
- (id<MTLRenderPipelineState>)pass:(id<MTLLibrary>)lib v:(NSString *)v f:(NSString *)f {
  MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new]; d.vertexFunction = [lib newFunctionWithName:v]; d.fragmentFunction = [lib newFunctionWithName:f]; MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[0];
  c.pixelFormat = MTLPixelFormatBGRA8Unorm; c.blendingEnabled = YES; c.sourceRGBBlendFactor = c.sourceAlphaBlendFactor = MTLBlendFactorOne; c.destinationRGBBlendFactor = c.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
  NSError *e; id p = [dev newRenderPipelineStateWithDescriptor:d error:&e]; if (!p) { fprintf(stderr, "%s\n", e.description.UTF8String); exit(1); } return p;
}
- (void)buildWindow {
  NSScreen *sc = NSScreen.screens[0]; k = sc.backingScaleFactor; size = sc.frame.size;
  panel = [[NSPanel alloc] initWithContentRect:sc.frame styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
  panel.level = NSScreenSaverWindowLevel; panel.opaque = NO; panel.backgroundColor = NSColor.clearColor; panel.hasShadow = NO; panel.animationBehavior = NSWindowAnimationBehaviorNone; panel.acceptsMouseMovedEvents = YES; panel.releasedWhenClosed = NO;
  panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;
  glass = [Glass new]; glass->feel = self; layer = [CAMetalLayer layer]; layer.device = dev; layer.pixelFormat = MTLPixelFormatBGRA8Unorm; layer.opaque = NO; layer.contentsScale = k; layer.drawableSize = CGSizeMake(size.width * k, size.height * k); layer.colorspace = sc.colorSpace.CGColorSpace;
  glass.layer = layer; glass.wantsLayer = YES; panel.contentView = glass;
  tag = [NSTextField labelWithString:@""]; tag.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold]; tag.textColor = NSColor.whiteColor; tag.wantsLayer = YES; tag.layer.backgroundColor = [NSColor colorWithRed:0.45 green:0 blue:0.03 alpha:0.94].CGColor; tag.layer.cornerRadius = 7; tag.alignment = NSTextAlignmentCenter; tag.hidden = YES; [glass addSubview:tag];
  link = [glass displayLinkWithTarget:self selector:@selector(draw:)]; link.paused = YES; [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
static NSArray *GLOWS, *PEELS;
- (void)buildMenu {
  GLOWS = @[ @"Ember (soft red halo that breathes)", @"Vein (a light that runs around the edge)", @"Spotlight (the rest goes dark)" ]; PEELS = @[ @"Lift (rises and follows)", @"Curl (rolls off like a sticker)", @"Snap (stretches, then lets go)" ];
  status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength]; status.button.title = @"⏳"; NSMenu *m = [NSMenu new]; [m addItemWithTitle:@"Hold right Option to freeze. Scroll to change the glow." action:nil keyEquivalent:@""]; [m addItem:NSMenuItem.separatorItem];
  [m addItemWithTitle:@"Glow" action:nil keyEquivalent:@""]; for (int i = 0; i < 3; i++) { NSMenuItem *x = [m addItemWithTitle:GLOWS[i] action:@selector(pickGlow:) keyEquivalent:@""]; x.tag = i; x.target = self; x.indentationLevel = 1; }
  [m addItemWithTitle:@"Peel" action:nil keyEquivalent:@""]; for (int i = 0; i < 3; i++) { NSMenuItem *x = [m addItemWithTitle:PEELS[i] action:@selector(pickPeel:) keyEquivalent:@""]; x.tag = i; x.target = self; x.indentationLevel = 1; }
  [m addItem:NSMenuItem.separatorItem]; [m addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@""]; status.menu = m; [self marks];
}
- (void)marks { for (NSMenuItem *x in status.menu.itemArray) { if (x.action == @selector(pickGlow:)) x.state = x.tag == glow; if (x.action == @selector(pickPeel:)) x.state = x.tag == peel; } }
- (void)pickGlow:(NSMenuItem *)x { glow = (int)x.tag; [NSUserDefaults.standardUserDefaults setInteger:glow forKey:@"glow"]; [self marks]; }
- (void)pickPeel:(NSMenuItem *)x { peel = (int)x.tag; [NSUserDefaults.standardUserDefaults setInteger:peel forKey:@"peel"]; [self marks]; }

- (void)key {
  BOOL down = (CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) & 0x40) != 0; if (down == held) return; held = down;
  if (down && !dragging && warm) [self freeze]; else if (!down && !dragging) [self thaw];
}
- (void)freeze {
  if (!content) return; long mine = ++turn; pressed = clockNow(); [items removeAllObjects]; now = was = nil; on = wasOn = vOn = pulse = 0; frame = nil; frameOn = 0; panel.ignoresMouseEvents = NO; [panel orderFrontRegardless];
  SCDisplay *display = content.displays[0]; NSMutableArray *own = [NSMutableArray new]; for (SCRunningApplication *a in content.applications) if (a.processID == getpid()) [own addObject:a];
  SCContentFilter *f = [[SCContentFilter alloc] initWithDisplay:display excludingApplications:own exceptingWindows:@[]]; SCStreamConfiguration *c = [SCStreamConfiguration new]; c.width = size.width * k; c.height = size.height * k; c.showsCursor = NO; c.pixelFormat = kCVPixelFormatType_32BGRA; c.captureResolution = SCCaptureResolutionBest;
  [SCScreenshotManager captureSampleBufferWithFilter:f configuration:c completionHandler:^(CMSampleBufferRef b, NSError *e) {
    if (!b) { fprintf(stderr, "capture: %s\n", e.localizedDescription.UTF8String); dispatch_async(dispatch_get_main_queue(), ^{ [self thaw]; }); return; } CVPixelBufferRef p = (CVPixelBufferRef)CFRetain(CMSampleBufferGetImageBuffer(b));
    dispatch_async(dispatch_get_main_queue(), ^{ if (self->turn == mine && self->held) [self show:p turn:mine]; CFRelease(p); }); }];
}
- (void)show:(CVPixelBufferRef)p turn:(long)mine {
  IOSurfaceRef s = CVPixelBufferGetIOSurface(p); MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:IOSurfaceGetWidth(s) height:IOSurfaceGetHeight(s) mipmapped:NO];
  frame = [dev newTextureWithDescriptor:d iosurface:s plane:0]; frozen = YES; frameOn = 1; born = last = clockNow(); link.paused = NO; [self render];
  CFRetain(p); dispatch_group_t g = dispatch_group_create();
  dispatch_group_async(g, work, ^{ [self findObjects:p turn:mine]; }); dispatch_group_async(g, work, ^{ [self findText:p turn:mine]; }); dispatch_group_notify(g, dispatch_get_main_queue(), ^{ CFRelease(p); });
}
- (VNRecognizeTextRequest *)textRequest { VNRecognizeTextRequest *r = [VNRecognizeTextRequest new]; r.recognitionLevel = VNRequestTextRecognitionLevelAccurate; r.usesLanguageCorrection = NO; return r; }
- (void)findText:(CVPixelBufferRef)p turn:(long)mine {
  VNRecognizeTextRequest *r = [self textRequest]; [[[VNImageRequestHandler alloc] initWithCVPixelBuffer:p options:@{}] performRequests:@[ r ] error:nil]; CGFloat W = CVPixelBufferGetWidth(p), H = CVPixelBufferGetHeight(p);
  NSMutableArray<NSMutableArray *> *blocks = [NSMutableArray new]; NSArray *sorted = [r.results sortedArrayUsingComparator:^(VNRecognizedTextObservation *a, VNRecognizedTextObservation *b) { return CGRectGetMaxY(a.boundingBox) > CGRectGetMaxY(b.boundingBox) ? NSOrderedAscending : NSOrderedDescending; }];
  for (VNRecognizedTextObservation *o in sorted) { CGRect q = o.boundingBox; CGRect b = CGRectMake(q.origin.x * W, (1 - CGRectGetMaxY(q)) * H, q.size.width * W, q.size.height * H); NSMutableArray *home = nil;
    for (NSMutableArray *g in blocks) { CGRect u = CGRectNull; for (NSValue *v in g) u = CGRectUnion(u, v.rectValue); CGRect tail = [g.lastObject rectValue]; CGFloat tall = MAX(tail.size.height, b.size.height); BOOL alike = MIN(tail.size.height, b.size.height) > tall * 0.55; if (alike && CGRectGetMinY(b) - CGRectGetMaxY(tail) < tall * 2.2 && MIN(CGRectGetMaxX(u), CGRectGetMaxX(b)) - MAX(u.origin.x, b.origin.x) > -tall) { home = g; break; } }
    if (!home) { home = [NSMutableArray new]; [blocks addObject:home]; } [home addObject:[NSValue valueWithRect:b]]; }
  for (NSArray *g in blocks) { CGRect u = CGRectNull; for (NSValue *v in g) u = CGRectUnion(u, CGRectInset(v.rectValue, -10, -7)); u = CGRectInset(CGRectIntegral(u), -70, -70); size_t w = u.size.width / 2, h = u.size.height / 2; if (w < 4 || h < 4) continue; CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, w, CGColorSpaceCreateWithName(kCGColorSpaceLinearGray), (int)kCGImageAlphaNone); CGContextSetGrayFillColor(c, 1, 1); CGContextScaleCTM(c, 0.5, 0.5);
    for (NSValue *v in g) { CGRect b = CGRectInset(v.rectValue, -10, -7); CGPathRef path = CGPathCreateWithRoundedRect(CGRectMake(b.origin.x - u.origin.x, u.size.height - (CGRectGetMaxY(b) - u.origin.y), b.size.width, b.size.height), MIN(8, b.size.width / 2), MIN(8, b.size.height / 2), NULL); CGContextAddPath(c, path); CGContextFillPath(c); CGPathRelease(path); }
    [self add:@"text" box:u bytes:CGBitmapContextGetData(c) w:w h:h stride:w turn:mine]; CGContextRelease(c); }
}
- (void)findObjects:(CVPixelBufferRef)p turn:(long)mine {
  VNGenerateForegroundInstanceMaskRequest *r = [VNGenerateForegroundInstanceMaskRequest new]; VNImageRequestHandler *h = [[VNImageRequestHandler alloc] initWithCVPixelBuffer:p options:@{}]; [h performRequests:@[ r ] error:nil]; VNInstanceMaskObservation *o = r.results.firstObject; if (!o) return;
  [o.allInstances enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) { CVPixelBufferRef m = [o generateScaledMaskForImageForInstances:[NSIndexSet indexSetWithIndex:i] fromRequestHandler:h error:nil]; if (!m) return; CVPixelBufferLockBaseAddress(m, 1); size_t W = CVPixelBufferGetWidth(m), H = CVPixelBufferGetHeight(m), S = CVPixelBufferGetBytesPerRow(m) / 4; float *a = CVPixelBufferGetBaseAddress(m); size_t x0 = W, x1 = 0, y0 = H, y1 = 0;
    for (size_t y = 0; y < H; y += 2) for (size_t x = 0; x < W; x += 2) if (a[y * S + x] > 0.5) { x0 = MIN(x0, x); x1 = MAX(x1, x); y0 = MIN(y0, y); y1 = MAX(y1, y); }
    if (x1 > x0 + 20 && y1 > y0 + 20) { CGRect u = CGRectMake((double)x0 - 70, (double)y0 - 70, x1 - x0 + 140, y1 - y0 + 140); size_t w = u.size.width, hh = u.size.height; uint8_t *out = calloc(w * hh, 1); for (size_t y = 0; y < hh; y++) for (size_t x = 0; x < w; x++) { long sx = x + (long)u.origin.x, sy = y + (long)u.origin.y; if (sx >= 0 && sy >= 0 && sx < (long)W && sy < (long)H) out[y * w + x] = (uint8_t)(MAX(0, MIN(1, a[sy * S + sx])) * 255); } [self add:@"object" box:u bytes:out w:w h:hh stride:w turn:mine]; free(out); }
    CVPixelBufferUnlockBaseAddress(m, 1); CVPixelBufferRelease(m); }];
}
- (void)add:(NSString *)kind box:(CGRect)box bytes:(void *)bytes w:(size_t)w h:(size_t)h stride:(size_t)stride turn:(long)mine {
  MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm width:w height:h mipmapped:NO]; d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite; Item *i = [Item new]; i->kind = kind; i->box = box; i->mask = [dev newTextureWithDescriptor:d]; [i->mask replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:bytes bytesPerRow:stride]; i->near = [dev newTextureWithDescriptor:d]; i->far = [dev newTextureWithDescriptor:d];
  float unit = (float)w / box.size.width; id<MTLCommandBuffer> cb = [queue commandBuffer]; [[[MPSImageGaussianBlur alloc] initWithDevice:dev sigma:5 * unit] encodeToCommandBuffer:cb sourceTexture:i->mask destinationTexture:i->near]; [[[MPSImageGaussianBlur alloc] initWithDevice:dev sigma:26 * unit] encodeToCommandBuffer:cb sourceTexture:i->mask destinationTexture:i->far]; [cb commit];
  dispatch_async(dispatch_get_main_queue(), ^{ if (self->turn == mine && self->frozen) { [self->items addObject:i]; [self point]; } });
}
- (CGRect)body:(Item *)i { return CGRectInset(i->box, 70, 70); }
- (void)point {
  if (!demo) { NSPoint m = [panel mouseLocationOutsideOfEventStream]; pointer = CGPointMake(m.x * k, (size.height - m.y) * k); } if (!frozen || dragging) return; Item *best = nil; double near = 24 * k, small = INFINITY;
  for (Item *i in items) { CGRect b = [self body:i]; double dx = MAX(MAX(b.origin.x - pointer.x, pointer.x - CGRectGetMaxX(b)), 0), dy = MAX(MAX(b.origin.y - pointer.y, pointer.y - CGRectGetMaxY(b)), 0), d = hypot(dx, dy), a = b.size.width * b.size.height; if (d < near || (d == near && a < small)) { best = i; near = d; small = a; } }
  if (best != now) { was = now; wasOn = on; now = best; on = 0; vOn = 0; }
}
- (void)say:(NSString *)t { tag.stringValue = t; [tag sizeToFit]; tag.frame = NSMakeRect(MIN(pointer.x / k + 16, size.width - tag.frame.size.width - 30), size.height - pointer.y / k - 38, tag.frame.size.width + 18, 22); tag.hidden = NO; long mine = turn; dispatch_after(dispatch_time(0, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (self->turn == mine) self->tag.hidden = YES; }); }
- (void)click { [self point]; if (now) { pulse = 1; [self say:[now->kind isEqual:@"text"] ? @"Text, copied (not in this prototype)" : @"Pull it away"]; } }
- (void)scroll { glow = (glow + 1) % 3; [self marks]; [self say:GLOWS[glow]]; }
- (void)pull:(NSEvent *)e from:(NSPoint)start {
  if (!now || dragging || !frozen) return; dragging = YES; peelStart = last = clockNow(); grab = CGPointMake(start.x * k - now->box.origin.x, (size.height - start.y) * k - now->box.origin.y); px = py = vx = vy = 0; scale = 1; vScale = lift = wobble = vWobble = 0; dropAt = freed = 0; tag.hidden = YES;
  NSPasteboardItem *w = [NSPasteboardItem new]; [w setString:@"" forType:@"local.nick.nothing"]; NSDraggingItem *d = [[NSDraggingItem alloc] initWithPasteboardWriter:w]; NSPoint p = [glass convertPoint:e.locationInWindow fromView:nil]; NSImage *blank = [[NSImage alloc] initWithSize:NSMakeSize(2, 2)]; [d setDraggingFrame:NSMakeRect(p.x, p.y, 2, 2) contents:blank];
  NSDraggingSession *s = [glass beginDraggingSessionWithItems:@[ d ] event:e source:self]; s.animatesToStartingPositionsOnCancelOrFail = NO; panel.ignoresMouseEvents = YES;
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)s sourceOperationMaskForDraggingContext:(NSDraggingContext)c { return NSDragOperationCopy; }
- (void)draggingSession:(NSDraggingSession *)s endedAtPoint:(NSPoint)p operation:(NSDragOperation)o { dropAt = clockNow(); dropped = YES; }
- (void)thaw { turn++; frozen = NO; tag.hidden = YES; link.paused = YES; [panel orderOut:nil]; frame = nil; [items removeAllObjects]; now = was = nil; dragging = NO; [self blank]; }
- (void)blank { id<CAMetalDrawable> d = [layer nextDrawable]; if (!d) return; id<MTLCommandBuffer> cb = [queue commandBuffer]; MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor new]; r.colorAttachments[0].texture = d.texture; r.colorAttachments[0].loadAction = MTLLoadActionClear; r.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0); r.colorAttachments[0].storeAction = MTLStoreActionStore; [[cb renderCommandEncoderWithDescriptor:r] endEncoding]; [cb presentDrawable:d]; [cb commit]; }
- (void)draw:(CADisplayLink *)l { [self step]; if (frame) [self render]; }
- (void)step {
  double t = clockNow(); float dt = MIN(0.033, t - last); last = t; [self point]; on = spring(&vOn, on, now ? 1 : 0, 26, 0.9, dt); wasOn = MAX(0, wasOn - dt * 9); pulse = MAX(0, pulse - dt * 4); if (!dragging) return;
  if (peel != 2) freed = peelStart; else if (!freed && (hypot(pointer.x - (now->box.origin.x + grab.x), pointer.y - (now->box.origin.y + grab.y)) > 75 * k || t - peelStart > 0.7)) freed = t;
  float age = freed ? t - freed : 0; frameOn = MAX(0, 1 - MAX(0, age - 0.12) / 0.16); float tx = pointer.x - (now->box.origin.x + grab.x), ty = pointer.y - (now->box.origin.y + grab.y); float stiff = peel == 2 ? (freed ? 38 : 30) : 40, damp = peel == 2 ? 0.55 : 0.8; float old = vx;
  px = spring(&vx, px, tx, stiff, damp, dt); py = spring(&vy, py, ty, stiff, damp, dt); lift = MIN(1, lift + dt * 7); if (!freed) lift = MIN(lift, 0.35); float big = MAX([self body:now].size.width, [self body:now].size.height), rest = MIN(1.0, 520 * k / 2 / big + 0.35); scale = spring(&vScale, scale, dropAt ? 0.86 : (age < 0.18 ? 1.05 : rest), 20, 0.62, dt); wobble = spring(&vWobble, wobble, MAX(-0.12, MIN(0.12, (vx + old) * 0.5 * -0.00003)), 18, 0.35, dt);
  if (dropAt && t - dropAt > 0.2) [self thaw];
}
- (void)render {
  id<CAMetalDrawable> dr = demo ? nil : [layer nextDrawable]; if (!dr && !demo) return; id<MTLCommandBuffer> cb = [queue commandBuffer]; MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor new]; r.colorAttachments[0].texture = demo ?: dr.texture; r.colorAttachments[0].loadAction = MTLLoadActionClear; r.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0); r.colorAttachments[0].storeAction = MTLStoreActionStore;
  simd_float4 (^box)(Item *) = ^(Item *i) { return i ? simd_make_float4(i->box.origin.x, i->box.origin.y, i->box.size.width, i->box.size.height) : simd_make_float4(-9, -9, 1, 1); };
  Look look = { box(now), box(was), simd_make_float2(size.width * k, size.height * k), simd_make_float2(pointer.x, pointer.y), clockNow() - born, now ? on : 0, was ? wasOn : 0, frameOn, glow, dragging, pulse, 0 };
  id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:r]; [e setRenderPipelineState:screenPass]; [e setFragmentBytes:&look length:sizeof look atIndex:0]; id<MTLTexture> t[7] = { frame, now ? now->mask : none, now ? now->near : none, now ? now->far : none, was ? was->mask : none, was ? was->near : none, was ? was->far : none }; [e setFragmentTextures:t withRange:NSMakeRange(0, 7)]; if (frameOn > 0) [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
  if (dragging && now) { float age = freed ? last - freed : 0, len = peel == 1 ? 0.42 : peel == 2 ? 0.16 : 0.15; Piece p = { look.box, look.size, simd_make_float2(px, py), simd_make_float2(grab.x, grab.y), MIN(1, age / len), scale, lift, dropAt ? MAX(0, 1 - (last - dropAt) / 0.18) : 1, peel, wobble }; simd_float2 sh = simd_make_float2(0, 26 * k / 2), zero = simd_make_float2(0, 0);
    [e setVertexBytes:&p length:sizeof p atIndex:0]; [e setFragmentBytes:&p length:sizeof p atIndex:0]; [e setFragmentBytes:&look length:sizeof look atIndex:1]; [e setRenderPipelineState:shadowPass]; [e setVertexBytes:&sh length:sizeof sh atIndex:1]; [e setFragmentTexture:now->far atIndex:0]; [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:9600];
    [e setRenderPipelineState:piecePass]; [e setVertexBytes:&zero length:sizeof zero atIndex:1]; id<MTLTexture> q[3] = { frame, now->mask, now->near }; [e setFragmentTextures:q withRange:NSMakeRange(0, 3)]; [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:9600]; }
  [e endEncoding]; if (pressed && !demo) { double p0 = pressed; pressed = 0; [dr addPresentedHandler:^(id<MTLDrawable> d) { printf("key to glass %.1f ms\n", (d.presentedTime - p0) * 1000); fflush(stdout); }]; } if (demo) { [cb commit]; [cb waitUntilCompleted]; return; } [cb presentDrawable:dr]; [cb commit];
}
@end

@implementation Glass { NSPoint start; BOOL moved; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)mouseDown:(NSEvent *)e { start = e.locationInWindow; moved = NO; }
- (void)mouseDragged:(NSEvent *)e { if (!moved && hypot(e.locationInWindow.x - start.x, e.locationInWindow.y - start.y) > 4) { moved = YES; [feel pull:e from:start]; } }
- (void)mouseUp:(NSEvent *)e { if (!moved) [feel click]; }
- (void)scrollWheel:(NSEvent *)e { static double last; if (e.timestamp - last > 0.5 && fabs(e.scrollingDeltaY) > 0.5) { last = e.timestamp; [feel scroll]; } }
@end

int main(void) { @autoreleasepool { NSApplication *a = NSApplication.sharedApplication; Feel *f = [Feel new]; a.delegate = f; a.activationPolicy = NSApplicationActivationPolicyAccessory; [a run]; } }
