#import <Cocoa/Cocoa.h>

static bool is_locked(void) {
  NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
  return !session || [session[@"CGSSessionScreenIsLocked"] boolValue];
}

int main(int count, char **words) {
  double quiet = atof(words[1]);
  for (int left = atoi(words[2]); left > 0; left--) {
    if (CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, ~0u) > quiet && !is_locked()) return 0;
    sleep(1);
  }
  puts("the Mac was in use or locked the whole time, nothing was tested");
  return 9;
}
