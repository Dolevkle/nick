#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>

static NSImage *page;

@interface Counter : NSView
@end

@interface Board : NSWindow
@end
@implementation Board
- (BOOL)canBecomeKeyWindow {
  return YES;
}
@end

@implementation Counter
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  return YES;
}
- (BOOL)acceptsFirstResponder {
  return YES;
}
- (void)keyDown:(NSEvent *)event {
  printf("key %d at %.3f\n", event.keyCode, CACurrentMediaTime());
}
- (void)mouseDown:(NSEvent *)event {
  printf("click at %.3f\n", CACurrentMediaTime());
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)drag {
  return NSDragOperationCopy;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)drag {
  NSPasteboard *board = drag.draggingPasteboard;
  NSURL *file = [NSURL URLFromPasteboard:board];
  printf("drop picture %lu file %lu\n", [board dataForType:NSPasteboardTypePNG].length, file ? [NSData dataWithContentsOfURL:file].length : 0);
  return YES;
}
- (void)drawRect:(NSRect)area {
  [NSColor.whiteColor set];
  NSRectFill(self.bounds);
  [page drawInRect:NSMakeRect(0, 160, 1150, 640)];
}
@end

int main(int count, char **words) {
  @autoreleasepool {
    setvbuf(stdout, NULL, _IOLBF, 0);
    [NSApplication sharedApplication];
    NSScreen *screen = NSScreen.screens[MIN(NSScreen.screens.count - 1, (NSUInteger)atoi(words[2]))];
    page = [[NSImage alloc] initWithContentsOfFile:[NSString stringWithFormat:@"%s-%.0f.png", words[1], screen.backingScaleFactor]];
    printf("sharpness %.0f\n", screen.backingScaleFactor);
    CGRect place = CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
    printf("displays %lu\norigin %.0f %.0f\n", NSScreen.screens.count, place.origin.x, place.origin.y);
    NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
    Board *window = [[Board alloc] initWithContentRect:NSMakeRect(screen.frame.origin.x + 180, NSMaxY(screen.frame) - 860, 1150, 800) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.level = NSFloatingWindowLevel;
    window.contentView = [Counter new];
    [window.contentView registerForDraggedTypes:@[ NSPasteboardTypePNG, NSPasteboardTypeString, NSPasteboardTypeFileURL ]];
    NSNotificationCenter *spaces = NSWorkspace.sharedWorkspace.notificationCenter;
    [spaces addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
      NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
      if (app.processIdentifier != getpid()) printf("%s came to the front at %.3f\n", app.bundleIdentifier.UTF8String ?: "an app", CACurrentMediaTime());
    }];
    [NSApp activateIgnoringOtherApps:YES];
    [window makeFirstResponder:window.contentView];
    [window makeKeyAndOrderFront:nil];
    [NSApp run];
  }
}
