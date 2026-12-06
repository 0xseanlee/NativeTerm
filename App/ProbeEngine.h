// SPDX-License-Identifier: GPL-3.0-only
#import <Foundation/Foundation.h>

typedef void (^ProbeReporter)(NSString *message);
void RunLinuxProbe(NSURL *evidence, BOOL packages, BOOL stability, ProbeReporter report);
void RunTerminalSessionRegression(NSURL *evidence, ProbeReporter report);
