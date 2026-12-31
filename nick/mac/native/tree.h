#pragma once
#include "nick.h"
#import <AppKit/AppKit.h>

NSArray<NSData *> *nick_read_trees(const NickDisplay *displays, size_t count, pid_t own);
void nick_wake_app(NSRunningApplication *app);
