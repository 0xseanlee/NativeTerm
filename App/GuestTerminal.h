// SPDX-License-Identifier: GPL-3.0-only
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^NTTerminalOutput)(NSData *bytes, NSUInteger skippedBytes);
typedef void (^NTTerminalExit)(int status, NSString * _Nullable error);

@interface NTTerminalSession : NSObject
@property (nonatomic, readonly) NSUUID *identifier;
@property (nonatomic, readonly) NSURL *logURL;
- (instancetype)init NS_UNAVAILABLE;
- (void)sendInput:(NSData *)input;
- (void)resizeRows:(NSUInteger)rows columns:(NSUInteger)columns NS_SWIFT_NAME(resize(rows:columns:));
// Stop work attached to the guest session and wait for kernel cleanup.
- (void)close;
@end

@interface NTScriptRun : NSObject
@property (nonatomic, readonly) NSURL *stdoutURL;
@property (nonatomic, readonly) NSURL *stderrURL;
- (void)cancel;
@end

// Explicit clipboard snapshots and copies are initiated by foreground UIKit actions.
void NTImportClipboardText(NSString * _Nullable text);
void NTCopyClipboardText(NSString *text);
// Number of currently open guest location devices (not a GPS availability guarantee).
NSUInteger NTLocationReaderCount(void);

typedef void (^NTFileImportCompletion)(NSArray<NSString *> *paths, NSArray<NSString *> *errors);

@interface NTTerminalEngine : NSObject
// A nil rootDirectory gives isolated engine probes a fresh temporary root.
- (instancetype)initWithDirectory:(NSURL *)directory rootDirectory:(nullable NSURL *)rootDirectory
    NS_SWIFT_NAME(init(directory:rootDirectory:));
// Output and completion are delivered on the main queue. Raw PTY bytes go to logURL.
- (NTTerminalSession *)openWithRows:(NSUInteger)rows
                           columns:(NSUInteger)columns
                            output:(NTTerminalOutput)output
                        completion:(NTTerminalExit)completion NS_SWIFT_NAME(open(rows:columns:output:completion:));
// Copy selected regular files through the guest filesystem; never execute them.
- (void)importFiles:(NSArray<NSURL *> *)urls completion:(NTFileImportCompletion)completion
    NS_SWIFT_NAME(importFiles(_:completion:));
- (NTScriptRun *)runScript:(NSData *)script completion:(NTTerminalExit)completion
    NS_SWIFT_NAME(run(script:completion:));
@end

NS_ASSUME_NONNULL_END
