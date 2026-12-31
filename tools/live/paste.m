#import <Cocoa/Cocoa.h>

int main(int count, char **words) {
  @autoreleasepool {
    NSPasteboard *board = [NSPasteboard pasteboardWithName:@(words[1])];
    if (count > 2) [board clearContents];
    else fputs([board stringForType:NSPasteboardTypeString].UTF8String ?: "", stdout);
  }
}
