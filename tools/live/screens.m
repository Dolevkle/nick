#import <Cocoa/Cocoa.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) NSArray<CGVirtualDisplayMode *> *modes;
@property(nonatomic) uint32_t hiDPI;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic) NSString *name;
@property(nonatomic) uint32_t maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) dispatch_queue_t queue;
@end

@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property(nonatomic, readonly) uint32_t displayID;
@end

static CGVirtualDisplay *made(uint32_t number) {
  uint32_t sharpness = number % 2 ? 2 : 1;
  CGVirtualDisplayDescriptor *about = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
  about.name = [NSString stringWithFormat:@"Nick test %u", number];
  about.maxPixelsWide = 1920 * sharpness;
  about.maxPixelsHigh = 1080 * sharpness;
  about.vendorID = 0x4E4B;
  about.productID = 0x4E00 + number;
  about.serialNum = number;
  about.sizeInMillimeters = CGSizeMake(530, 300);
  about.queue = dispatch_get_main_queue();
  CGVirtualDisplay *display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:about];
  CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
  settings.hiDPI = sharpness == 2;
  settings.modes = @[ [[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1920 height:1080 refreshRate:60] ];
  return [display applySettings:settings] ? display : nil;
}

static void lead_with(NSScreen *screen) {
  CGRect lead = CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
  CGDisplayConfigRef plan;
  CGBeginDisplayConfiguration(&plan);
  for (NSScreen *each in NSScreen.screens) {
    CGDirectDisplayID display = [each.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
    CGRect place = CGDisplayBounds(display);
    CGConfigureDisplayOrigin(plan, display, place.origin.x - lead.origin.x, place.origin.y - lead.origin.y);
  }
  CGCompleteDisplayConfiguration(plan, kCGConfigureForAppOnly);
}

static void after(double seconds, dispatch_block_t work) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), work); }

static CGVirtualDisplay *guest;

int main(int count, char **words) {
  @autoreleasepool {
    setvbuf(stdout, NULL, _IOLBF, 0);
    [NSApplication sharedApplication];
    NSMutableArray *kept = [NSMutableArray new];
    for (int i = 1; i <= atoi(words[1]); i++) {
      CGVirtualDisplay *display = made(i);
      if (!display) {
        puts("macOS refused a pretend screen");
        return 1;
      }
      [kept addObject:display];
    }
    signal(SIGUSR1, SIG_IGN);
    dispatch_source_t plug = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(plug, ^{ guest = guest ? nil : made(atoi(words[1]) + 1); });
    dispatch_resume(plug);
    NSUInteger lead = atoi(words[2]);
    after(2, ^{
      if (lead > 0 && lead < NSScreen.screens.count) lead_with(NSScreen.screens[lead]);
    });
    after(5, ^{
      for (NSScreen *screen in NSScreen.screens) {
        CGDirectDisplayID display = [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
        CGRect place = CGDisplayBounds(display);
        printf("screen %u at %.0f %.0f size %.0f %.0f sharpness %.0f built-in %d\n", display, place.origin.x, place.origin.y, place.size.width, place.size.height, screen.backingScaleFactor, CGDisplayIsBuiltin(display));
      }
      puts("ready");
    });
    [NSApp run];
    [kept removeAllObjects];
  }
}
