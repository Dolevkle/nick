#pragma once
#include "edge.h"
#import <AppKit/AppKit.h>

NSArray<NSData *> *nick_read_trees(const Place *displays, size_t count, pid_t own);
void nick_wake_app(NSRunningApplication *app);
