#import <Cocoa/Cocoa.h>

int main(int count, char **words) {
  @autoreleasepool {
    NSString *text = [[NSPasteboard pasteboardWithName:@(words[1])] stringForType:NSPasteboardTypeString];
    fputs(text.UTF8String ?: "", stdout);
  }
}
