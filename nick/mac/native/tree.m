#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import "tree.h"

typedef enum { NodeGroup, NodeList, NodeRow, NodeCell, NodeControl, NodeLink, NodePicture, NodeText, NodeSecret } NodeRole;

static const NSUInteger MOST_NODES = 4000;
static const int DEEPEST = 80;
static const double LONGEST_APP_SECONDS = 0.8;
static const float LONGEST_ANSWER_SECONDS = 0.25;

typedef struct {
  int32_t role, depth, x, y, width, height;
} Node;

typedef struct {
  CGRect seen;
  int role, depth;
} Found;

static int role_of(NSString *role, NSString *subrole) {
  static NSDictionary<NSString *, NSNumber *> *known;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    known = @{
      @"AXStaticText" : @(NodeText),
      @"AXImage" : @(NodePicture),
      @"AXGroup" : @(NodeGroup),
      @"AXHeading" : @(NodeGroup),
      @"AXLayoutItem" : @(NodeGroup),
      @"AXList" : @(NodeList),
      @"AXOutline" : @(NodeList),
      @"AXTable" : @(NodeList),
      @"AXMenu" : @(NodeList),
      @"AXRow" : @(NodeRow),
      @"AXCell" : @(NodeCell),
      @"AXLink" : @(NodeLink),
      @"AXButton" : @(NodeControl),
      @"AXTextField" : @(NodeControl),
      @"AXTextArea" : @(NodeControl),
      @"AXPopUpButton" : @(NodeControl),
      @"AXMenuButton" : @(NodeControl),
      @"AXMenuItem" : @(NodeControl),
      @"AXComboBox" : @(NodeControl),
      @"AXRadioButton" : @(NodeControl),
      @"AXCheckBox" : @(NodeControl),
    };
  });
  if ([subrole isEqualToString:@"AXSecureTextField"]) return NodeSecret;
  NSNumber *found = known[role];
  return found ? found.intValue : -1;
}

static void read_node(AXUIElementRef element, int depth, CGRect clip, double until, NSMutableData *out) {
  static CFArrayRef wanted;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ wanted = CFBridgingRetain(@[ @"AXRole", @"AXSubrole", @"AXFrame", @"AXChildren", @"AXVisibleChildren" ]); });
  if (depth > DEEPEST || out.length / sizeof(Found) >= MOST_NODES || CFAbsoluteTimeGetCurrent() > until) return;
  CFArrayRef values = NULL;
  if (AXUIElementCopyMultipleAttributeValues(element, wanted, 0, &values) != kAXErrorSuccess || !values) return;
  NSArray *said = CFBridgingRelease(values);
  if (said.count < 5) return;
  CGRect frame = CGRectNull;
  if (CFGetTypeID((__bridge CFTypeRef)said[2]) == AXValueGetTypeID()) AXValueGetValue((__bridge AXValueRef)said[2], kAXValueTypeCGRect, &frame);
  CGRect seen = CGRectIsNull(frame) ? clip : CGRectIntersection(frame, clip);
  BOOL is_empty = CGRectIsNull(seen) || seen.size.width < 3 || seen.size.height < 3;
  if (is_empty && frame.size.width > 2 && frame.size.height > 2) return;
  NSString *role = [said[0] isKindOfClass:NSString.class] ? said[0] : @"", *subrole = [said[1] isKindOfClass:NSString.class] ? said[1] : @"";
  int known = role_of(role, subrole);
  if (!is_empty && known >= 0) [out appendBytes:&(Found){.seen = seen, .role = known, .depth = depth} length:sizeof(Found)];
  if (known == NodeSecret || [role isEqualToString:@"AXColumn"] || [role isEqualToString:@"AXMenuBar"]) return;
  BOOL is_holding = [role isEqualToString:@"AXScrollArea"] || [role isEqualToString:@"AXWebArea"];
  NSArray *inner = [said[4] isKindOfClass:NSArray.class] && [said[4] count] ? said[4] : [said[3] isKindOfClass:NSArray.class] ? said[3] : @[];
  for (id child in inner)
    if (CFGetTypeID((__bridge CFTypeRef)child) == AXUIElementGetTypeID()) read_node((__bridge AXUIElementRef)child, depth + 1, is_holding && !is_empty ? seen : clip, until, out);
}

static BOOL is_same_frame(CGRect a, CGRect b) {
  return fabs(a.origin.x - b.origin.x) < 3 && fabs(a.origin.y - b.origin.y) < 3 && fabs(a.size.width - b.size.width) < 3 && fabs(a.size.height - b.size.height) < 3;
}

static NSDictionary<NSNumber *, NSData *> *windows_of(pid_t pid, NSArray<NSDictionary *> *windows) {
  NSMutableDictionary *found = [NSMutableDictionary new];
  AXUIElementRef app = AXUIElementCreateApplication(pid);
  AXUIElementSetMessagingTimeout(app, LONGEST_ANSWER_SECONDS);
  double until = CFAbsoluteTimeGetCurrent() + LONGEST_APP_SECONDS;
  CFTypeRef value = NULL;
  AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &value);
  NSArray *all = CFBridgingRelease(value);
  for (id window in [all isKindOfClass:NSArray.class] ? all : @[]) {
    CFTypeRef held = NULL;
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)window, LONGEST_ANSWER_SECONDS);
    if (AXUIElementCopyAttributeValue((__bridge AXUIElementRef)window, CFSTR("AXFrame"), &held) != kAXErrorSuccess || !held) continue;
    CGRect frame = CGRectNull;
    AXValueGetValue(held, kAXValueTypeCGRect, &frame);
    CFRelease(held);
    for (NSUInteger i = 0; i < windows.count; i++) {
      if ([windows[i][@"pid"] intValue] != pid || found[@(i)] || !is_same_frame([windows[i][@"frame"] rectValue], frame)) continue;
      NSMutableData *nodes = [NSMutableData new];
      read_node((__bridge AXUIElementRef)window, 0, frame, until, nodes);
      found[@(i)] = nodes;
      break;
    }
  }
  CFRelease(app);
  return found;
}

static BOOL is_curtain(CGRect frame, const NickDisplay *displays, size_t count) {
  for (size_t i = 0; i < count; i++)
    if (CGRectContainsRect(CGRectInset(frame, -1, -1), CGRectMake(displays[i].x, displays[i].y, displays[i].width, displays[i].height))) return YES;
  return NO;
}

static NSArray<NSDictionary *> *windows_on_screen(pid_t own, const NickDisplay *displays, size_t count) {
  NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
  NSMutableArray *kept = [NSMutableArray new];
  for (NSDictionary *window in all) {
    CGRect frame;
    if ([window[(id)kCGWindowOwnerPID] intValue] == own || [window[(id)kCGWindowAlpha] doubleValue] < 0.1) continue;
    int layer = [window[(id)kCGWindowLayer] intValue];
    if (layer < 0 || layer >= kCGDockWindowLevel || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &frame)) continue;
    if (layer > 0 && is_curtain(frame, displays, count)) continue;
    if (frame.size.width < 40 || frame.size.height < 40) continue;
    [kept addObject:@{@"pid" : window[(id)kCGWindowOwnerPID], @"frame" : [NSValue valueWithRect:frame]}];
  }
  return kept;
}

static BOOL is_hidden(CGRect seen, NSArray<NSDictionary *> *windows, NSUInteger behind) {
  CGPoint middle = CGPointMake(CGRectGetMidX(seen), CGRectGetMidY(seen));
  for (NSUInteger i = 0; i < behind; i++)
    if (CGRectContainsPoint([windows[i][@"frame"] rectValue], middle)) return YES;
  return NO;
}

NSArray<NSData *> *nick_read_trees(const NickDisplay *displays, size_t count, pid_t own) {
  NSMutableArray<NSMutableData *> *out = [NSMutableArray new];
  for (size_t i = 0; i < count; i++) [out addObject:[NSMutableData new]];
  NSArray<NSDictionary *> *windows = windows_on_screen(own, displays, count);
  NSMutableOrderedSet<NSNumber *> *apps = [NSMutableOrderedSet new];
  for (NSDictionary *window in windows) [apps addObject:window[@"pid"]];
  NSMutableDictionary<NSNumber *, NSData *> *found = [NSMutableDictionary new];
  dispatch_apply(apps.count, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t i) {
    NSDictionary *mine = windows_of(apps[i].intValue, windows);
    @synchronized(found) {
      [found addEntriesFromDictionary:mine];
    }
  });
  for (NSUInteger i = 0; i < windows.count; i++) {
    const Found *nodes = found[@(i)].bytes;
    for (NSUInteger k = 0; k < found[@(i)].length / sizeof(Found); k++) {
      CGRect seen = nodes[k].seen;
      if (is_hidden(seen, windows, i)) continue;
      for (size_t d = 0; d < count; d++) {
        CGRect place = CGRectMake(displays[d].x, displays[d].y, displays[d].width, displays[d].height), here = CGRectIntersection(seen, place);
        if (CGRectIsNull(here) || here.size.width < 3 || here.size.height < 3) continue;
        double scale = displays[d].scale;
        Node node = {.role = nodes[k].role, .depth = nodes[k].depth + 1, .x = lround((here.origin.x - place.origin.x) * scale), .y = lround((here.origin.y - place.origin.y) * scale), .width = lround(here.size.width * scale), .height = lround(here.size.height * scale)};
        [out[d] appendBytes:&node length:sizeof node];
      }
    }
  }
  return out;
}

static CFStringRef waking_call(NSRunningApplication *app) {
  static NSSet<NSString *> *browsers, *editors;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    browsers = [NSSet setWithObjects:@"com.google.Chrome", @"com.google.Chrome.canary", @"org.chromium.Chromium", @"com.microsoft.edgemac", @"com.brave.Browser", @"company.thebrowser.Browser", @"com.vivaldi.Vivaldi", @"com.operasoftware.Opera", nil];
    editors = [NSSet setWithObjects:@"com.microsoft.VSCode", @"com.microsoft.VSCodeInsiders", @"com.vscodium", @"com.todesktop.230313mzl4w4u92", @"com.exafunction.windsurf", nil];
  });
  if (!app.bundleIdentifier || [editors containsObject:app.bundleIdentifier]) return NULL;
  if ([browsers containsObject:app.bundleIdentifier]) return CFSTR("AXEnhancedUserInterface");
  NSURL *shell = [app.bundleURL URLByAppendingPathComponent:@"Contents/Frameworks/Electron Framework.framework"];
  return [shell checkResourceIsReachableAndReturnError:nil] ? CFSTR("AXManualAccessibility") : NULL;
}

void nick_wake_app(NSRunningApplication *app) {
  if (!AXIsProcessTrusted()) return;
  CFStringRef call = waking_call(app);
  if (!call) return;
  AXUIElementRef element = AXUIElementCreateApplication(app.processIdentifier);
  AXUIElementSetMessagingTimeout(element, LONGEST_ANSWER_SECONDS);
  AXUIElementSetAttributeValue(element, call, kCFBooleanTrue);
  CFRelease(element);
}
