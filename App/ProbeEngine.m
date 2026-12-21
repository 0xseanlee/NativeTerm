// SPDX-License-Identifier: GPL-3.0-only
#import "ProbeEngine.h"
#import "GuestTerminal.h"
#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#include <stdatomic.h>
#include "fs/dyndev.h"
#include "util/sync.h"

#include <fcntl.h>
#include <netdb.h>
#include <resolv.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

#include "fs/devices.h"
#include "fs/fd.h"
#include "fs/poll.h"
#include "fs/path.h"
#include "fs/real.h"
#include "fs/tty.h"
#include "kernel/calls.h"
#include "kernel/errno.h"
#include "kernel/init.h"
#include "kernel/task.h"
#include "tools/fakefs.h"

static const char guestEnvironment[] =
    "TERM=xterm-256color\0HOME=/root\0PATH=/usr/sbin:/usr/bin:/sbin:/bin\0PYTHONMALLOC=malloc\0"
    "PS1=NT_PROMPT> \0";
#define BUNDLED_TOOLS_PATH "/.nativeterm-tools"

static const char terminalEnvironment[] =
    "TERM=xterm-256color\0HOME=/root\0PATH=/usr/sbin:/usr/bin:/sbin:/bin\0PYTHONMALLOC=malloc\0"
    "ENV=/root/.ashrc\0"
    "PS1=linux:\\w# \0";
static const char terminalWithBundledTools[] =
    "TERM=xterm-256color\0HOME=/root\0PATH=" BUNDLED_TOOLS_PATH ":/usr/sbin:/usr/bin:/sbin:/bin\0PYTHONMALLOC=malloc\0"
    "ENV=/root/.ashrc\0"
    "PS1=linux:\\w# \0";
static bool bundledToolsMounted;

static dispatch_queue_t GuestQueue(void) {
    static dispatch_once_t once;
    static dispatch_queue_t queue;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("org.nativeterm.guest", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

@interface ProbeChild : NSObject
@property (nonatomic) pid_t_ pid;
@property (nonatomic) int status;
@property (nonatomic, strong) dispatch_semaphore_t exited;
@property (nonatomic, copy) void (^onExit)(int status);
@end

@implementation ProbeChild
@end

// Registration, lookup and removal all use the kernel's pids_lock.
static NSMutableDictionary<NSNumber *, ProbeChild *> *watchedChildren;

// Only the upstream CLI needs to restore a host terminal.
void restore_termios(void) {}

static void RecordGuestExit(struct task *task, int status) {
    // The upstream exit hook runs with pids_lock held.
    @autoreleasepool {
        NSNumber *key = @(task->tgid);
        ProbeChild *child = watchedChildren[key];
        if (child) {
            child.status = status;
            [watchedChildren removeObjectForKey:key];
            dispatch_semaphore_signal(child.exited);
            if (child.onExit) {
                dispatch_async(GuestQueue(), ^{ child.onExit(status); });
            }
        }
    }
}

static void StopWatching(ProbeChild *child, bool cancel) {
    lock(&pids_lock);
    if (child && watchedChildren[@(child.pid)] == child) {
        struct task *task = cancel ? pid_get_task(child.pid) : NULL;
        if (task) {
            send_signal(task, SIGKILL_, SIGINFO_NIL);
        }
        [watchedChildren removeObjectForKey:@(child.pid)];
    }
    unlock(&pids_lock);
}

static int StartShellWithEnvironment(const char *script, ProbeChild *child, const char *environment) {
    const char interactive[] = "/bin/sh\0-i\0";
    // Ignore accidental EOF at the interactive ash prompt, not in foreground
    // applications or non-interactive scripts. Explicit exit remains available.
    const char loginInteractive[] = "/bin/sh\0-il\0-o\0ignoreeof\0";
    bool login = environment == terminalEnvironment || environment == terminalWithBundledTools;
    NSMutableData *arguments = nil;
    if (script) {
        const char command[] = "/bin/sh\0-c";
        arguments = [NSMutableData dataWithBytes:command length:sizeof(command)];
        [arguments appendBytes:script length:strlen(script) + 1];
        [arguments increaseLengthBy:1];
    }
    int error = do_execve("/bin/sh", script ? 3 : (login ? 4 : 2), script ? arguments.bytes : (login ? loginInteractive : interactive),
                         environment);
    if (error == 0) {
        if (child) {
            child.pid = current->pid;
            child.exited = dispatch_semaphore_create(0);
            lock(&pids_lock);
            watchedChildren[@(child.pid)] = child;
            unlock(&pids_lock);
        }
        error = task_start(current);
    }
    if (error < 0) {
        StopWatching(child, false);
        task_discard_unstarted(current);
    }
    current = NULL;
    return error;
}

static int StartShell(const char *script, ProbeChild *child) {
    return StartShellWithEnvironment(script, child, guestEnvironment);
}

static int WriteGuestFile(const char *path, NSData *bytes, mode_t mode, int flags) {
    struct fd *file = generic_open(path, O_WRONLY_ | O_CREAT_ | flags, mode);
    if (IS_ERR(file)) {
        return (int)PTR_ERR(file);
    }
    ssize_t written = file->ops->write(file, bytes.bytes, bytes.length);
    fd_close(file);
    if (written != (ssize_t)bytes.length) {
        if (flags & O_EXCL_) {
            generic_unlinkat(AT_PWD, path);
        }
        return -EIO;
    }
    return 0;
}

// Invoked on GuestQueue with a fresh guest task. Use guest filesystem APIs
// so fakefs metadata, case sensitivity and permissions remain consistent.
static int ImportGuestFile(int source, const char *path) {
    struct fd *file = generic_open(path, O_WRONLY_ | O_CREAT_ | O_EXCL_ | O_NOFOLLOW_, 0600);
    if (IS_ERR(file))
        return (int)PTR_ERR(file);
    int status = 0;
    const size_t capacity = 256 * 1024;
    unsigned char *buffer = malloc(capacity);
    if (!buffer)
        status = -ENOMEM;
    while (status == 0) {
        ssize_t count = read(source, buffer, capacity);
        if (count < 0 && errno == EINTR)
            continue;
        if (count < 0) {
            status = -EIO;
            break;
        }
        if (count == 0)
            break;
        size_t offset = 0;
        while (offset < (size_t)count) {
            ssize_t written = file->ops->write(file, buffer + offset, (size_t)count - offset);
            if (written <= 0) {
                status = written < 0 ? (int)written : -EIO;
                break;
            }
            offset += (size_t)written;
        }
    }
    free(buffer);
    int closed = fd_close(file);
    if (status == 0 && closed < 0)
        status = closed;
    if (status < 0)
        generic_unlinkat(AT_PWD, path);
    return status;
}

static int ConfigureGuestDNS(void) {
    const char *path = "/etc/resolv.conf";
    struct statbuf status;
    int existing = generic_statat(AT_PWD, path, &status, false);
    if (existing != -ENOENT) {
        return existing;
    }
    struct __res_state resolver = {};
    if (res_ninit(&resolver) != 0) {
        return -EIO;
    }
    union res_sockaddr_union servers[MAXNS];
    int count = res_getservers(&resolver, servers, MAXNS);
    res_nclose(&resolver);
    NSMutableString *configuration = [NSMutableString string];
    for (int index = 0; index < count && index < MAXNS; index++) {
        const struct sockaddr *address = (const struct sockaddr *)&servers[index];
        char host[NI_MAXHOST];
        if (address->sa_len &&
            getnameinfo(address, address->sa_len, host, sizeof(host), NULL, 0, NI_NUMERICHOST) == 0) {
            [configuration appendFormat:@"nameserver %s\n", host];
        }
    }
    if (configuration.length == 0) {
        return -ENOENT;
    }
    NSData *bytes = [configuration dataUsingEncoding:NSUTF8StringEncoding];
    int error = WriteGuestFile(path, bytes, 0644, O_EXCL_);
    return error == -EEXIST ? 0 : error;
}

static NSURL *TemporaryRoot(NSURL *evidence) {
    return [NSFileManager.defaultManager.temporaryDirectory
        URLByAppendingPathComponent:evidence.lastPathComponent isDirectory:YES];
}

static int ImportRoot(NSURL *root, ProbeReporter report) {
    NSURL *archive = [NSBundle.mainBundle URLForResource:@"root" withExtension:@"tar.gz"];
    if (archive == nil) {
        return -ENOENT;
    }
    struct fakefsify_error problem = {};
    if (!fakefs_import_case(archive.fileSystemRepresentation, root.fileSystemRepresentation,
                       &problem, (struct progress) {})) {
        report([NSString stringWithFormat:@"fakefs import failed (%d): %s",
                problem.code, problem.message ?: "unknown error"]);
        free(problem.message);
        return -EIO;
    }
    return 0;
}

static int ValidateRoot(NSURL *root) {
    struct stat status;
    if (lstat(root.fileSystemRepresentation, &status) < 0) {
        return -errno;
    }
    if (!S_ISDIR(status.st_mode)) {
        return -ENOTDIR;
    }
    NSURL *data = [root URLByAppendingPathComponent:@"data" isDirectory:YES];
    NSURL *metadata = [root URLByAppendingPathComponent:@"meta.db" isDirectory:NO];
    if (lstat(data.fileSystemRepresentation, &status) < 0 || !S_ISDIR(status.st_mode) ||
        lstat(metadata.fileSystemRepresentation, &status) < 0 || !S_ISREG(status.st_mode)) {
        return -EIO;
    }
    return 0;
}

static int ValidateCaseRoot(NSURL *root) {
    int status = ValidateRoot(root);
    return status == 0 ? fakefs_validate_case(root.fileSystemRepresentation) : status;
}

static int PreparePersistentRoot(NSURL *root, NSURL *legacy, ProbeReporter report) {
    int status = ValidateCaseRoot(root);
    if (status != -ENOENT) {
        report(status == 0 ? @"[engine] Reusing saved Alpine filesystem"
                           : @"[engine] Saved Alpine filesystem is incomplete or unavailable");
        return status;
    }

    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *parent = root.URLByDeletingLastPathComponent;
    NSError *directoryError = nil;
    if (![files createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:&directoryError]) {
        report([NSString stringWithFormat:@"[engine] Could not create Alpine storage (%ld)", (long)directoryError.code]);
        return -EIO;
    }
    NSURL *staging = [parent URLByAppendingPathComponent:
        [@".import-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
    int legacyStatus = ValidateRoot(legacy);
    if (legacyStatus != 0 && legacyStatus != -ENOENT) {
        report(@"[engine] Previous Alpine filesystem is incomplete or unavailable");
        return legacyStatus;
    }
    if (legacyStatus == 0) {
        status = fakefs_upgrade_case(legacy.fileSystemRepresentation, staging.fileSystemRepresentation);
        if (status < 0) {
            report([NSString stringWithFormat:@"[engine] Alpine filename migration stopped (%d). Previous storage retained.", status]);
        }
    } else {
        status = ImportRoot(staging, report);
    }
    if (status == 0) {
        status = ValidateCaseRoot(staging);
    }
    if (status == 0) {
        if (renamex_np(staging.fileSystemRepresentation, root.fileSystemRepresentation, RENAME_EXCL) == 0) {
            report(legacyStatus == 0 ? @"[engine] Migrated Alpine filenames. Previous storage retained."
                                     : @"[engine] Installed fresh Alpine filesystem");
            return 0;
        }
        status = errno == EEXIST ? ValidateCaseRoot(root) : -errno;
    }
    [files removeItemAtURL:staging error:nil];
    return status;
}

static int BundledToolsMount(struct mount *mount) {
    NSURL *directory = [NSBundle.mainBundle.resourceURL URLByAppendingPathComponent:@"GuestTools" isDirectory:YES];
    mount->root_fd = open(directory.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (mount->root_fd < 0) {
        return errno_map();
    }

    struct stat entry;
    int error = fstatat(mount->root_fd, "top", &entry, AT_SYMLINK_NOFOLLOW) < 0 ? errno_map() : 0;
    if (error == 0 && !S_ISREG(entry.st_mode)) {
        error = _ENOEXEC;
    }
    if (error < 0) {
        close(mount->root_fd);
    }
    return error;
}

static int BundledToolsUnmount(struct mount *mount) {
    return close(mount->root_fd) < 0 ? errno_map() : 0;
}

static bool BundledToolsEntry(const char *path) {
    return !*path || strcmp(path, "/top") == 0;
}

static struct fd *BundledToolsOpen(struct mount *mount, const char *path, int flags, int mode) {
    if (flags & (O_ACCMODE_ | O_CREAT_ | O_TRUNC_ | O_APPEND_)) {
        return ERR_PTR(_EROFS);
    }
    return BundledToolsEntry(path) ? realfs_open(mount, path, flags | O_NOFOLLOW_, mode) : ERR_PTR(_ENOENT);
}

static int BundledToolsPermissions(int status, struct statbuf *result) {
    if (status == 0) {
        // Bundle installers copy the tool as data. Only the guest grants x bits.
        result->mode = (result->mode & S_IFMT) | 0555;
        result->uid = 0;
        result->gid = 0;
    }
    return status;
}

static int BundledToolsStat(struct mount *mount, const char *path, struct statbuf *result) {
    int status = BundledToolsEntry(path) ? realfs_stat(mount, path, result) : _ENOENT;
    return BundledToolsPermissions(status, result);
}

static int BundledToolsFstat(struct fd *file, struct statbuf *result) {
    return BundledToolsPermissions(realfs_fstat(file, result), result);
}

static int BundledToolsGetPath(struct fd *file, char *path) {
    struct stat status;
    if (fstat(file->real_fd, &status) < 0) {
        return errno_map();
    }
    strcpy(path, S_ISDIR(status.st_mode) ? "" : "/top");
    return 0;
}

// This mount exposes only the bundled guest tool. Guest mount syscalls do not
// register this filesystem and the persistent Alpine root is never modified.
static const struct fs_ops bundledTools = {
    .name = "nativeterm-tools",
    .mount = BundledToolsMount,
    .umount = BundledToolsUnmount,
    .open = BundledToolsOpen,
    .stat = BundledToolsStat,
    .fstat = BundledToolsFstat,
    .getpath = BundledToolsGetPath,
    .close = realfs_close,
};

static void ConfigureBundledTools(ProbeReporter report) {
    struct statbuf entry;
    int status = generic_statat(AT_PWD, BUNDLED_TOOLS_PATH, &entry, false);
    if (status == _ENOENT) {
        status = do_mount(&bundledTools, "nativeterm-tools", BUNDLED_TOOLS_PATH, "", 0);
        bundledToolsMounted = status == 0;
    }
    if (!bundledToolsMounted) {
        report([NSString stringWithFormat:@"[engine] Bundled top unavailable (%d); using Alpine PATH",
            status == 0 ? _EEXIST : status]);
    }
}

static NSData *clipboardText;
static atomic_bool clipboardActive;

static NSObject *ClipboardMonitor(void) {
    static NSObject *monitor;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ monitor = [NSObject new]; });
    return monitor;
}

BOOL NTImportClipboardText(NSString *text) {
    NSData *bytes = [text dataUsingEncoding:NSUTF8StringEncoding];
    @synchronized (ClipboardMonitor()) {
        clipboardText = atomic_load(&clipboardActive) && bytes && bytes.length <= 8 * 1024 * 1024 ? bytes : nil;
        return clipboardText != nil;
    }
}

void NTCopyClipboardText(NSString *text) {
    if (atomic_load(&clipboardActive)) {
        [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text": text}]
                                         options:@{UIPasteboardOptionLocalOnly: @YES}];
        NTImportClipboardText(text);
    }
}

// Direct reads are an explicit persistent preference, not a background
// clipboard observer. UIKit still enforces the system's paste permission.
// Never hold ClipboardMonitor while waiting for the main queue.
static int ReadSystemClipboard(NSData **output) {
    __block NSData *result = nil;
    __block int status = _EACCES;
    const NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 30;
    void (^read)(void) = ^{
        if (NSProcessInfo.processInfo.systemUptime >= deadline ||
            !atomic_load(&clipboardActive) ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
            ![NSUserDefaults.standardUserDefaults boolForKey:@"NTDirectClipboardReads"])
            return;
        NSString *text = UIPasteboard.generalPasteboard.string;
        if (!atomic_load(&clipboardActive) ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
            ![NSUserDefaults.standardUserDefaults boolForKey:@"NTDirectClipboardReads"])
            return;
        if (!text)
            return;
        NSData *bytes = [text dataUsingEncoding:NSUTF8StringEncoding];
        if (!bytes) {
            status = _EINVAL;
            return;
        }
        if (bytes.length > 8 * 1024 * 1024) {
            status = _EFBIG;
            return;
        }
        result = bytes;
        status = 0;
    };
    if (NSThread.isMainThread) {
        read();
    } else {
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_main_queue(), ^{
            read();
            dispatch_semaphore_signal(done);
        });
        // Bound the wait if UIKit is busy or a permission prompt is unanswered.
        if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)))
            return _EACCES;
    }
    if (status == 0) {
        if (!atomic_load(&clipboardActive))
            return _EACCES;
        *output = result;
    }
    return status;
}

static int OpenClipboard(int major, int minor, struct fd *fd) {
    fd->clipboard.buffer = NULL;
    fd->clipboard.generation = 0;
    if (!atomic_load(&clipboardActive))
        return _EACCES;
    if ((fd->flags & O_ACCMODE_) == O_RDWR_ || (fd->flags & O_APPEND_))
        return _EINVAL;
    NSMutableData *buffer = [NSMutableData data];
    if ((fd->flags & O_ACCMODE_) == O_RDONLY_) {
        if ([NSUserDefaults.standardUserDefaults boolForKey:@"NTDirectClipboardReads"]) {
            NSData *bytes = nil;
            int error = ReadSystemClipboard(&bytes);
            if (error < 0)
                return error;
            [buffer appendData:bytes];
        } else {
            @synchronized (ClipboardMonitor()) {
                if (!clipboardText)
                    return _EACCES;
                [buffer appendData:clipboardText];
            }
        }
    }
    fd->clipboard.buffer = (void *)CFBridgingRetain(buffer);
    return 0;
}

static ssize_t ReadClipboard(struct fd *fd, void *bytes, size_t limit) {
    if (!atomic_load(&clipboardActive))
        return _EACCES;
    NSData *buffer = (__bridge NSData *)fd->clipboard.buffer;
    @synchronized (buffer) {
        size_t offset = MIN((size_t)fd->offset, buffer.length);
        size_t count = MIN(limit, buffer.length - offset);
        if (count)
            memcpy(bytes, (const char *)buffer.bytes + offset, count);
        fd->offset += count;
        return count;
    }
}

static ssize_t WriteClipboard(struct fd *fd, const void *bytes, size_t length) {
    if (!atomic_load(&clipboardActive))
        return _EACCES;
    NSMutableData *buffer = (__bridge NSMutableData *)fd->clipboard.buffer;
    @synchronized (buffer) {
        const NSUInteger cap = 8 * 1024 * 1024;
        if (length > cap - buffer.length) {
            fd->clipboard.generation = 1; // Discard a partial over-limit write.
            return _EFBIG;
        }
        [buffer appendBytes:bytes length:length];
        return length;
    }
}

static int CloseClipboard(struct fd *fd) {
    NSData *buffer = CFBridgingRelease(fd->clipboard.buffer);
    if ((fd->flags & O_ACCMODE_) != O_WRONLY_ || !buffer.length)
        return 0;
    if (!atomic_load(&clipboardActive) || fd->clipboard.generation)
        return _EIO;
    NSString *text = [[NSString alloc] initWithData:buffer encoding:NSUTF8StringEncoding];
    if (!text)
        return _EINVAL;
    // Publish the guest snapshot before close returns, not when UIKit later
    // runs its queued update. Never re-import an older queued snapshot.
    @synchronized (ClipboardMonitor()) {
        if (!atomic_load(&clipboardActive))
            return _EACCES;
        clipboardText = [buffer copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (atomic_load(&clipboardActive)) {
                [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text": text}]
                    options:@{UIPasteboardOptionLocalOnly: @YES}];
            }
        });
    }
    return 0;
}

// Clipboard I/O is synchronous against a per-open memory buffer. A read
// at EOF is ready, and a write over the size cap fails immediately (EFBIG).
// Do not wait for UIKit here: poll_wait holds the guest poll lock.
static int PollClipboard(struct fd *fd) {
    if (!atomic_load(&clipboardActive))
        return POLL_ERR;
    switch (fd->flags & O_ACCMODE_) {
        case O_RDONLY_: return POLL_READ;
        case O_WRONLY_: return POLL_WRITE;
        default: return POLL_ERR;
    }
}

static struct dev_ops nativeClipboard = {
    .open = OpenClipboard,
    .fd.read = ReadClipboard,
    .fd.write = WriteClipboard,
    .fd.poll = PollClipboard,
    .fd.close = CloseClipboard,
};

static void ConfigureClipboard(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = UIApplication.sharedApplication;
        atomic_store(&clipboardActive, app.applicationState == UIApplicationStateActive);
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
            object:app queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                atomic_store(&clipboardActive, true);
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification
            object:app queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                atomic_store(&clipboardActive, false);
                NTImportClipboardText(nil);
            }];
    });
    if (dyn_dev_register(&nativeClipboard, DEV_CHAR, DYN_DEV_MAJOR, DEV_CLIPBOARD_MINOR) == 0)
        generic_mknodat(AT_PWD, "/dev/clipboard", S_IFCHR | 0666, dev_make(DYN_DEV_MAJOR, DEV_CLIPBOARD_MINOR));
}


// NativeTerm /dev/location: explicit-open CoreLocation bridge.
// Reading this device starts location updates; closing the last reader stops them.
// No position is persisted by the host bridge.
static atomic_uint ntLocationReaderCount;
NSUInteger NTLocationReaderCount(void) {
    return atomic_load_explicit(&ntLocationReaderCount, memory_order_relaxed);
}

@interface NTLocationTracker : NSObject <CLLocationManagerDelegate> {
@public
    lock_t locationLock;
    cond_t locationUpdated;
    CLLocation *latestLocation;
    BOOL locationDenied;
    unsigned locationReaders;
}
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic) BOOL requestedAlways;
- (void)refreshTracking;
@end

@implementation NTLocationTracker
- (instancetype)init {
    if ((self = [super init])) {
        lock_init(&locationLock);
        cond_init(&locationUpdated);
    }
    return self;
}
- (void)refreshTracking {
    // All CLLocationManager operations must run on the main thread.
    NSAssert(NSThread.isMainThread, @"CoreLocation requires the main thread");
    lock(&locationLock);
    BOOL needed = locationReaders != 0;
    unlock(&locationLock);
    if (!needed) {
        [self.manager stopUpdatingLocation];
        return;
    }
    if (!self.manager) {
        self.manager = [CLLocationManager new];
        self.manager.delegate = self;
        self.manager.desiredAccuracy = kCLLocationAccuracyHundredMeters;
        self.manager.pausesLocationUpdatesAutomatically = NO;
    }
    CLAuthorizationStatus status = self.manager.authorizationStatus;
    if (status == kCLAuthorizationStatusDenied || status == kCLAuthorizationStatusRestricted) {
        lock(&locationLock);
        locationDenied = YES;
        notify(&locationUpdated);
        unlock(&locationLock);
        return;
    }
    if (status == kCLAuthorizationStatusNotDetermined) {
        if (!self.requestedAlways) {
            self.requestedAlways = YES;
            [self.manager requestAlwaysAuthorization];
        }
        return;
    }
    if (status == kCLAuthorizationStatusAuthorizedWhenInUse && !self.requestedAlways) {
        self.requestedAlways = YES;
        [self.manager requestAlwaysAuthorization];
    }
    lock(&locationLock);
    locationDenied = NO;
    unlock(&locationLock);
    self.manager.allowsBackgroundLocationUpdates = YES;
    [self.manager startUpdatingLocation];
}
- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager {
    [self refreshTracking];
}
- (void)locationManager:(CLLocationManager *)manager
     didUpdateLocations:(NSArray<CLLocation *> *)locations {
    CLLocation *value = locations.lastObject;
    if (!value || !CLLocationCoordinate2DIsValid(value.coordinate)) return;
    lock(&locationLock);
    latestLocation = value;
    notify(&locationUpdated);
    unlock(&locationLock);
}
- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
    if (error.code != kCLErrorDenied) return;
    lock(&locationLock);
    locationDenied = YES;
    notify(&locationUpdated);
    unlock(&locationLock);
}
@end

static NTLocationTracker *SharedLocationTracker(void) {
    static NTLocationTracker *tracker;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (NSThread.isMainThread) {
            tracker = [NTLocationTracker new];
        } else {
            dispatch_sync(dispatch_get_main_queue(), ^{ tracker = [NTLocationTracker new]; });
        }
    });
    return tracker;
}

@interface NTLocationFile : NSObject
@property (nonatomic, strong) NTLocationTracker *tracker;
@property (nonatomic, strong) CLLocation *previous;
@property (nonatomic, strong) NSData *buffer;
@property (nonatomic) NSUInteger offset;
@end
@implementation NTLocationFile
@end

static int OpenLocation(int major, int minor, struct fd *fd) {
    if ((fd->flags & O_ACCMODE_) != O_RDONLY_) return _EACCES;
    NTLocationTracker *tracker = SharedLocationTracker();
    NTLocationFile *file = [NTLocationFile new];
    file.tracker = tracker;
    fd->data = (void *)CFBridgingRetain(file);
    lock(&tracker->locationLock);
    tracker->locationReaders++;
    atomic_store_explicit(&ntLocationReaderCount, tracker->locationReaders, memory_order_relaxed);
    unlock(&tracker->locationLock);
    dispatch_async(dispatch_get_main_queue(), ^{ [tracker refreshTracking]; });
    return 0;
}

static ssize_t ReadLocation(struct fd *fd, void *bytes, size_t limit) {
    if (!limit) return 0;
    NTLocationFile *file = (__bridge NTLocationFile *)fd->data;
    @synchronized (file) {
        if (!file.buffer || file.offset == file.buffer.length) {
            NTLocationTracker *tracker = file.tracker;
            lock(&tracker->locationLock);
            while (!tracker->locationDenied &&
                   (!tracker->latestLocation || tracker->latestLocation == file.previous)) {
                int status = wait_for(&tracker->locationUpdated, &tracker->locationLock, NULL);
                if (status < 0) {
                    unlock(&tracker->locationLock);
                    return status;
                }
            }
            if (tracker->locationDenied) {
                unlock(&tracker->locationLock);
                return _EACCES;
            }
            CLLocation *location = tracker->latestLocation;
            file.previous = location;
            unlock(&tracker->locationLock);
            NSString *line = [NSString stringWithFormat:@"%+.6f,%+.6f\n",
                location.coordinate.latitude, location.coordinate.longitude];
            file.buffer = [line dataUsingEncoding:NSUTF8StringEncoding];
            file.offset = 0;
        }
        NSUInteger count = MIN((NSUInteger)limit, file.buffer.length - file.offset);
        [file.buffer getBytes:bytes range:NSMakeRange(file.offset, count)];
        file.offset += count;
        return (ssize_t)count;
    }
}

static int CloseLocation(struct fd *fd) {
    NTLocationFile *file = CFBridgingRelease(fd->data);
    fd->data = NULL;
    NTLocationTracker *tracker = file.tracker;
    lock(&tracker->locationLock);
    if (tracker->locationReaders) tracker->locationReaders--;
    atomic_store_explicit(&ntLocationReaderCount, tracker->locationReaders, memory_order_relaxed);
    unlock(&tracker->locationLock);
    dispatch_async(dispatch_get_main_queue(), ^{ [tracker refreshTracking]; });
    return 0;
}

static struct dev_ops nativeLocation = {
    .open = OpenLocation,
    .fd.read = ReadLocation,
    .fd.close = CloseLocation,
};

static void ConfigureLocation(void) {
    if (dyn_dev_register(&nativeLocation, DEV_CHAR, DYN_DEV_MAJOR, DEV_LOCATION_MINOR) == 0) {
        generic_mknodat(AT_PWD, "/dev/location", S_IFCHR | 0600,
                       dev_make(DYN_DEV_MAJOR, DEV_LOCATION_MINOR));
    }
}

#include "NTBLE.inc"
#include "IOSMount.inc"

typedef enum { GuestDNSDisabled, GuestDNSOptional, GuestDNSRequired } GuestDNSMode;

static int Boot(NSURL *root, NSURL *socketPrefix, GuestDNSMode dns, ProbeReporter report) {
    // Read-only host interface snapshots; no route mutation or VPN control.
    setenv("ISH_NETLINK_STUB", "1", 1);

    int error = mount_root(&fakefs, [root URLByAppendingPathComponent:@"data"].fileSystemRepresentation);
    if (error < 0 || (error = become_first_process()) < 0) {
        return error;
    }
    generic_mkdirat(AT_PWD, "/dev/pts", 0755);
    generic_mkdirat(AT_PWD, "/dev/shm", 01777);
    generic_mkdirat(AT_PWD, "/tmp", 01777);
    generic_mknodat(AT_PWD, "/dev/null", S_IFCHR | 0666, dev_make(MEM_MAJOR, DEV_NULL_MINOR));
    generic_mknodat(AT_PWD, "/dev/urandom", S_IFCHR | 0666, dev_make(MEM_MAJOR, DEV_URANDOM_MINOR));
    generic_mknodat(AT_PWD, "/dev/tty", S_IFCHR | 0666, dev_make(TTY_ALTERNATE_MAJOR, DEV_TTY_MINOR));
    // Guest posix_openpt/openpty need the real master allocation device.
    generic_mknodat(AT_PWD, "/dev/ptmx", S_IFCHR | 0666, dev_make(TTY_ALTERNATE_MAJOR, DEV_PTMX_MINOR));
    error = do_mount(&procfs, "proc", "/proc", "", 0);
    if (error < 0 || (error = do_mount(&devptsfs, "devpts", "/dev/pts", "", 0)) < 0) {
        return error;
    }
    if (dns != GuestDNSDisabled && (error = ConfigureGuestDNS()) < 0) {
        report([NSString stringWithFormat:@"[engine] Guest DNS configuration failed (%d)", error]);
        if (dns == GuestDNSRequired) {
            return error;
        }
    }
    ConfigureBundledTools(report);
    ConfigureClipboard();
    ConfigureLocation();
    ConfigureNTBLE(report);
    ConfigureIOSMounts(dns == GuestDNSOptional && ![root.path containsString:@"/UITests/"], report);
    error = create_stdio("/dev/null", MEM_MAJOR, DEV_NULL_MINOR);
    if (error < 0) {
        return error;
    }
    extern const char *sock_tmp_prefix;
    sock_tmp_prefix = strdup(socketPrefix.fileSystemRepresentation);
    watchedChildren = [NSMutableDictionary dictionary];
    exit_hook = RecordGuestExit;
    return StartShell("while :; do /bin/busybox sleep 3600; done", nil);
}

static bool WriteAll(int fd, const void *buffer, size_t length) {
    const char *position = buffer;
    while (length != 0) {
        ssize_t count = write(fd, position, length);
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            return false;
        }
        position += count;
        length -= (size_t)count;
    }
    return true;
}

static void CloseFD(int *fd) {
    if (*fd >= 0) {
        close(*fd);
        *fd = -1;
    }
}

static int InstallHostFD(int *nativeFD, int guestFD, mode_t_ type) {
    struct fd *file = adhoc_fd_create(&realfs_fdops);
    if (file == NULL) {
        return -ENOMEM;
    }
    file->real_fd = *nativeFD;
    file->stat.mode = type | 0600;
    file->flags = guestFD == STDIN_FILENO ? O_RDONLY_ : O_WRONLY_;
    *nativeFD = -1;
    int actual = f_install(file, 0);
    return actual == guestFD ? 0 : (actual < 0 ? actual : -EIO);
}

static bool Drain(int pipeReader, NSURL *destination, NSString *channel, ProbeReporter report) {
    int log = open(destination.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    bool complete = log >= 0;
    size_t previewBytes = 0;
    for (;;) {
        char buffer[4096];
        ssize_t count = read(pipeReader, buffer, sizeof(buffer));
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            complete = complete && count == 0;
            break;
        }
        if (log >= 0 && !WriteAll(log, buffer, (size_t)count)) {
            complete = false;
            CloseFD(&log);
        }
        if (previewBytes < 4096) {
            NSString *text = [[NSString alloc] initWithBytes:buffer length:(NSUInteger)count
                                                   encoding:NSUTF8StringEncoding];
            if (text) {
                report([NSString stringWithFormat:@"[%@] %@", channel, text]);
            }
            previewBytes += (size_t)count;
        }
    }
    CloseFD(&log);
    close(pipeReader);
    return complete;
}

static int ReadExit(ProbeChild *child, unsigned timeout) {
    if (dispatch_semaphore_wait(child.exited, dispatch_time(DISPATCH_TIME_NOW, timeout * NSEC_PER_SEC)) != 0) {
        StopWatching(child, true);
        return -ETIMEDOUT;
    }
    int status = child.status;
    if (WIFEXITED(status)) {
        return WEXITSTATUS(status);
    }
    return WIFSIGNALED(status) ? 128 + WTERMSIG(status) : -EIO;
}

static int RunPipedShell(NSURL *evidence, const char *script, unsigned timeout, ProbeReporter report) {
    ProbeChild *child = [ProbeChild new];
    int pipes[3][2] = {{-1, -1}, {-1, -1}, {-1, -1}};
    int result = become_new_init_child();
    if (result < 0) {
        return result;
    }
    for (int channel = 0; channel < 3; channel++) {
        if (pipe(pipes[channel]) < 0) {
            result = -errno;
            break;
        }
        result = InstallHostFD(&pipes[channel][channel == STDIN_FILENO ? 0 : 1], channel, S_IFIFO);
        if (result < 0) {
            break;
        }
    }
    if (result == 0) {
        result = StartShell(script, child);
    } else {
        task_discard_unstarted(current);
        current = NULL;
    }
    if (result == 0) {
        dispatch_group_t group = dispatch_group_create();
        dispatch_queue_t readers = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
        __block bool stdoutOK = false;
        __block bool stderrOK = false;
        int stdoutReader = pipes[STDOUT_FILENO][0];
        int stderrReader = pipes[STDERR_FILENO][0];
        pipes[STDOUT_FILENO][0] = pipes[STDERR_FILENO][0] = -1;
        dispatch_group_async(group, readers, ^{
            stdoutOK = Drain(stdoutReader, [evidence URLByAppendingPathComponent:@"stdout.log"], @"stdout", report);
        });
        dispatch_group_async(group, readers, ^{
            stderrOK = Drain(stderrReader, [evidence URLByAppendingPathComponent:@"stderr.log"], @"stderr", report);
        });
        const char input[] = "繁體中文 stdin\n";
        bool inputOK = WriteAll(pipes[STDIN_FILENO][1], input, sizeof(input) - 1);
        CloseFD(&pipes[STDIN_FILENO][1]);
        result = ReadExit(child, timeout);
        if (result >= 0) {
            if (dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
                result = -ETIMEDOUT;
            } else if (!inputOK || !stdoutOK || !stderrOK) {
                result = -EIO;
            }
        }
    }
    for (int channel = 0; channel < 3; channel++) {
        CloseFD(&pipes[channel][0]);
        CloseFD(&pipes[channel][1]);
    }
    return result;
}

@interface ProbeTerminalLog : NSObject
@property (nonatomic, strong) NSFileHandle *file;
@property (nonatomic, copy) ProbeReporter report;
@property (nonatomic, strong) NSMutableData *pending;
@property (nonatomic) NSUInteger previewBytes;
@property (nonatomic, copy) NTTerminalOutput output;
@property (nonatomic) NSUInteger skippedBytes;
@property (nonatomic) BOOL flushScheduled;
@property (nonatomic) BOOL writeFailed;
@property (nonatomic, copy) dispatch_block_t onDrained;
- (void)flushOutput;
@end

@implementation ProbeTerminalLog
- (void)flushOutput {
    NSData *batch;
    NSUInteger skipped = 0;
    dispatch_block_t drained = nil;
    @synchronized (self) {
        NSUInteger count = MIN(self.pending.length, 16384);
        batch = [self.pending subdataWithRange:NSMakeRange(0, count)];
        [self.pending replaceBytesInRange:NSMakeRange(0, count) withBytes:NULL length:0];
        if (self.pending.length > 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self flushOutput]; });
        } else {
            skipped = self.skippedBytes;
            self.skippedBytes = 0;
            self.flushScheduled = NO;
            drained = self.onDrained;
            self.onDrained = nil;
        }
    }
    self.output(batch, skipped);
    if (drained) {
        drained();
    }
}
@end

static int WritePTY(struct tty *tty, const void *bytes, size_t length, bool blocking) {
    @autoreleasepool {
        ProbeTerminalLog *log = (__bridge ProbeTerminalLog *)tty->data;
        @synchronized (log) {
            if (!WriteAll(log.file.fileDescriptor, bytes, length)) {
                log.writeFailed = YES;
                return -EIO;
            }
            if (log.output) {
                // Keep complete bytes on disk and cap queued display updates.
                // Do not block a guest producer or the main thread waiting on each other.
                NSUInteger count = log.skippedBytes ? 0 : MIN(length, 262144 - log.pending.length);
                [log.pending appendBytes:bytes length:count];
                log.skippedBytes += length - count;
                if (!log.flushScheduled) {
                    log.flushScheduled = YES;
                    dispatch_async(dispatch_get_main_queue(), ^{ [log flushOutput]; });
                }
                return (int)length;
            }
            NSUInteger count = MIN(length, 8192 - log.previewBytes);
            if (count > 0) {
                [log.pending appendBytes:bytes length:count];
                log.previewBytes += count;
                const char *start = log.pending.bytes;
                NSUInteger completeLength = log.pending.length;
                while (completeLength > 0 && start[completeLength - 1] != '\n') {
                    completeLength--;
                }
                if (completeLength > 0) {
                    NSString *text = [[NSString alloc] initWithBytes:start length:completeLength
                                                           encoding:NSUTF8StringEncoding];
                    if (text) {
                        log.report([@"[PTY] " stringByAppendingString:text]);
                    }
                    [log.pending replaceBytesInRange:NSMakeRange(0, completeLength)
                                           withBytes:NULL length:0];
                }
            }
        }
        return (int)length;
    }
}

static void DisposePTYLog(struct tty *tty) {
    if (tty->data) {
        (void)CFBridgingRelease(tty->data);
        tty->data = NULL;
    }
}

static const struct tty_driver_ops probeTTYOperations = {.write = WritePTY, .cleanup = DisposePTYLog};
static struct tty_driver probeTTYDriver = {.ops = &probeTTYOperations};

static void ReleasePTY(struct tty *tty) {
    lock(&ttys_lock);
    tty_release(tty);
    unlock(&ttys_lock);
}

// Returns with a new, unstarted guest task in current on success.
static struct tty *OpenPTY(NSURL *path, ProbeReporter report, NTTerminalOutput output) {
    if (![NSFileManager.defaultManager createFileAtPath:path.path contents:nil attributes:nil]) {
        return ERR_PTR(-EIO);
    }
    ProbeTerminalLog *log = [ProbeTerminalLog new];
    log.file = [NSFileHandle fileHandleForWritingToURL:path error:nil];
    if (log.file == nil) {
        return ERR_PTR(-EIO);
    }
    log.report = report;
    log.output = output;
    log.pending = [NSMutableData data];
    int error = become_new_init_child();
    if (error < 0) {
        return ERR_PTR(error);
    }
    struct tty *tty = pty_open_fake(&probeTTYDriver);
    if (IS_ERR(tty)) {
        error = (int)PTR_ERR(tty);
    } else {
        tty->data = (void *)CFBridgingRetain(log);
        char slave[64];
        snprintf(slave, sizeof(slave), "/dev/pts/%d", tty->num);
        error = create_stdio(slave, TTY_PSEUDO_SLAVE_MAJOR, tty->num);
    }
    if (error < 0) {
        task_discard_unstarted(current);
        current = NULL;
        if (!IS_ERR(tty)) {
            ReleasePTY(tty);
        }
        return ERR_PTR(error);
    }
    tty_set_winsize(tty, (struct winsize_) {.row = 24, .col = 40});
    return tty;
}

static bool SendPTYInput(struct tty *tty, const char *input) {
    size_t length = strlen(input);
    return tty_input(tty, input, length, false) == (ssize_t)length;
}

static int RunPTY(NSURL *path, ProbeChild *child, ProbeReporter report) {
    struct tty *tty = OpenPTY(path, report, nil);
    if (IS_ERR(tty)) {
        return (int)PTR_ERR(tty);
    }
    int error = StartShell("test -t 0 && test -t 1 && test -t 2 || exit 91; "
                           "stty size || exit 92; IFS= read -r line || exit 93; "
                           "printf 'PTY received: %s\n' \"$line\"; exit 23", child);
    if (error == 0) {
        bool inputOK = SendPTYInput(tty, "終端輸入\n");
        error = ReadExit(child, 15);
        if (!inputOK && error >= 0) {
            error = -EIO;
        }
    }
    ReleasePTY(tty);
    return error;
}

static bool ExpectPTYAfter(NSURL *path, const char *marker, const char *after, ProbeReporter report) {
    NSData *expected = [NSData dataWithBytes:marker length:strlen(marker)];
    NSData *anchor = after ? [NSData dataWithBytes:after length:strlen(after)] : nil;
    double deadline = NSProcessInfo.processInfo.systemUptime + 5;
    do {
        @autoreleasepool {
            NSData *bytes = [NSData dataWithContentsOfURL:path];
            NSRange full = NSMakeRange(0, bytes.length);
            NSRange prior = anchor ? [bytes rangeOfData:anchor options:0 range:full] : NSMakeRange(0, 0);
            NSUInteger start = prior.location == NSNotFound ? bytes.length : NSMaxRange(prior);
            NSRange search = NSMakeRange(start, bytes.length - start);
            if (bytes && [bytes rangeOfData:expected options:0 range:search].location != NSNotFound) {
                return true;
            }
        }
        [NSThread sleepForTimeInterval:0.01];
    } while (NSProcessInfo.processInfo.systemUptime < deadline);
    report([NSString stringWithFormat:@"[host] PTY checkpoint timed out: %s", marker]);
    return false;
}

static bool ExpectPTY(NSURL *path, const char *marker, ProbeReporter report) {
    return ExpectPTYAfter(path, marker, NULL, report);
}

static void ResizePTY(struct tty *tty, word_t rows, word_t columns) {
    // Update dimensions under the tty lock, then signal outside it.
    // send_group_signal takes pids_lock and guest tty open takes it first.
    lock(&tty->lock);
    pid_t_ group = 0;
    if (tty->winsize.row != rows || tty->winsize.col != columns) {
        tty->winsize = (struct winsize_) {.row = rows, .col = columns};
        group = tty->fg_group;
    }
    unlock(&tty->lock);
    if (group > 0) {
        send_group_signal(group, SIGWINCH_, SIGINFO_NIL);
    }
}

// The SID stays reserved in the kernel until its last member is reaped.
static bool StopSessionMembers(pid_t_ sid) {
    lock(&pids_lock);
    struct pid *session = pid_get(sid);
    bool empty = session == NULL || list_empty(&session->session);
    if (!empty) {
        struct tgroup *group;
        list_for_each_entry(&session->session, group, session) {
            struct task *task;
            list_for_each_entry(&group->threads, task, group_links) {
                send_signal(task, SIGKILL_, SIGINFO_NIL);
            }
        }
    }
    unlock(&pids_lock);
    return empty;
}

@interface NTTerminalEngine ()
@property (nonatomic, strong) NSURL *directory;
@property (nonatomic, strong, nullable) NSURL *rootDirectory;
@property (nonatomic, strong) NSMutableSet<NTTerminalSession *> *sessions;
@property (nonatomic) BOOL attemptedBoot;
@property (nonatomic) int bootStatus;
@end

@interface NTTerminalSession ()
@property (nonatomic, readwrite, strong) NSUUID *identifier;
@property (nonatomic, readwrite, strong) NSURL *logURL;
@property (nonatomic, weak) NTTerminalEngine *engine;
@property (nonatomic, copy) NTTerminalExit completion;
@property (nonatomic, strong) ProbeChild *child;
@property (nonatomic, strong) ProbeTerminalLog *outputLog;
@property (nonatomic) struct tty *tty;
@property (nonatomic) BOOL exited;
@property (nonatomic) int status;
@property (nonatomic) BOOL closing;
@property (nonatomic) BOOL finished;
@property (nonatomic) NSTimeInterval closeDeadline;
@property (nonatomic, strong) NSMutableData *inputQueue;
@property (nonatomic) NSUInteger inputOffset;
@property (nonatomic) BOOL inputScheduled;
- (instancetype)initWithEngine:(NTTerminalEngine *)engine completion:(NTTerminalExit)completion;
- (void)startWithRows:(word_t)rows columns:(word_t)columns output:(NTTerminalOutput)output;
@end

@interface NTScriptRun ()
@property (nonatomic, readwrite, strong) NSURL *stdoutURL;
@property (nonatomic, readwrite, strong) NSURL *stderrURL;
@property (nonatomic, strong) ProbeChild *child;
@property (nonatomic) BOOL finished;
@end

@implementation NTScriptRun
- (void)cancel {
    dispatch_async(GuestQueue(), ^{
        if (!self.finished && self.child.pid > 0)
            StopSessionMembers(self.child.pid);
    });
}
@end

@implementation NTTerminalEngine

- (instancetype)initWithDirectory:(NSURL *)directory rootDirectory:(NSURL *)rootDirectory {
    self = [super init];
    if (self) {
        _directory = [directory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        _rootDirectory = rootDirectory;
        _sessions = [NSMutableSet set];
    }
    return self;
}

- (NTTerminalSession *)openWithRows:(NSUInteger)rows columns:(NSUInteger)columns
                            output:(NTTerminalOutput)output completion:(NTTerminalExit)completion {
    NTTerminalSession *session = [[NTTerminalSession alloc] initWithEngine:self completion:completion];
    dispatch_async(GuestQueue(), ^{
        [self.sessions addObject:session];
        if (!self.attemptedBoot) {
            self.attemptedBoot = YES;
            ProbeReporter report = ^(NSString *message) { NSLog(@"%@", message); };
            BOOL created = [NSFileManager.defaultManager createDirectoryAtURL:self.directory
                                                 withIntermediateDirectories:YES attributes:nil error:nil];
            NSURL *legacy = self.rootDirectory;
            NSURL *root = legacy ? [legacy.URLByDeletingLastPathComponent
                URLByAppendingPathComponent:@"Alpine-case-v1" isDirectory:YES] : TemporaryRoot(self.directory);
            self.bootStatus = created ? (legacy ? PreparePersistentRoot(root, legacy, report)
                                               : ImportRoot(root, report)) : -EIO;
            if (self.bootStatus == 0) {
                NSURL *socketPrefix = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"nativeterm-sock-"];
                self.bootStatus = Boot(root, socketPrefix, self.rootDirectory ? GuestDNSOptional : GuestDNSDisabled, report);
            }
        }
        [session startWithRows:(word_t)MAX(1, MIN(rows, UINT16_MAX))
                       columns:(word_t)MAX(1, MIN(columns, UINT16_MAX)) output:output];
    });
    return session;
}

- (void)importFiles:(NSArray<NSURL *> *)urls completion:(NTFileImportCompletion)completion {
    // File providers may need time to download a selected document. Coordinate
    // off the UI and guest queues, keeping the security scope valid until copied.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<NSString *> *paths = [NSMutableArray array];
        NSMutableArray<NSString *> *errors = [NSMutableArray array];
        for (NSURL *url in urls) {
            @autoreleasepool {
                NSString *name = url.lastPathComponent;
                if (!name.length || [name isEqualToString:@"."] || [name isEqualToString:@".."] ||
                    [name containsString:@"/"] || [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
                    [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 255) {
                    [errors addObject:@"Invalid file name."];
                    continue;
                }
                NSString *path = [@"/root/imports/" stringByAppendingString:name];
                BOOL scoped = [url startAccessingSecurityScopedResource];
                NSError *coordinationError = nil;
                __block int status = -EIO;
                NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
                [coordinator coordinateReadingItemAtURL:url options:0 error:&coordinationError
                    byAccessor:^(NSURL *resolved) {
                    int source = open(resolved.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
                    if (source < 0)
                        return;
                    struct stat nativeStatus;
                    if (fstat(source, &nativeStatus) == 0 && S_ISREG(nativeStatus.st_mode)) {
                        dispatch_sync(GuestQueue(), ^{
                            if (!self.attemptedBoot || self.bootStatus != 0)
                                return;
                            status = become_new_init_child();
                            if (status != 0)
                                return;
                            status = generic_mkdirat(AT_PWD, "/root/imports", 0700);
                            if (status == 0 || status == -EEXIST) {
                                struct statbuf entry;
                                status = generic_statat(AT_PWD, "/root/imports", &entry, false);
                                if (status == 0)
                                    status = S_ISDIR(entry.mode) ? ImportGuestFile(source, path.UTF8String) : -ENOTDIR;
                            }
                            task_discard_unstarted(current);
                            current = NULL;
                        });
                    } else {
                        status = -EINVAL;
                    }
                    close(source);
                }];
                if (scoped)
                    [url stopAccessingSecurityScopedResource];
                if (status == 0) {
                    [paths addObject:path];
                } else if (status == -EEXIST) {
                    [errors addObject:[NSString stringWithFormat:@"%@: already exists; not overwritten.", name]];
                } else {
                    [errors addObject:[NSString stringWithFormat:@"%@: %@", name,
                        coordinationError.localizedDescription ?: [NSString stringWithFormat:@"import failed (%d)", status]]];
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(paths, errors); });
    });
}

- (NTScriptRun *)runScript:(NSData *)script completion:(NTTerminalExit)completion {
    NTScriptRun *run = [NTScriptRun new];
    NSURL *job = [self.directory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    run.stdoutURL = [job URLByAppendingPathComponent:@"stdout.log"];
    run.stderrURL = [job URLByAppendingPathComponent:@"stderr.log"];
    NSString *guestScript = [@"/tmp/nativeterm-script-" stringByAppendingString:NSUUID.UUID.UUIDString];
    NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
    dispatch_async(GuestQueue(), ^{
        __block BOOL staged = NO;
        void (^finish)(int, NSString *) = ^(int status, NSString *error) {
            run.finished = YES;
            if (staged && become_new_init_child() == 0) {
                generic_unlinkat(AT_PWD, guestScript.UTF8String);
                task_discard_unstarted(current);
                current = NULL;
            }
            NSDictionary *result = @{@"exit": @(status), @"seconds": @(NSProcessInfo.processInfo.systemUptime - started)};
            [[NSJSONSerialization dataWithJSONObject:result options:0 error:nil]
                writeToURL:[job URLByAppendingPathComponent:@"result.json"] atomically:YES];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(status, error); });
        };
        if (!self.attemptedBoot || self.bootStatus != 0) {
            finish(-EIO, @"Alpine is unavailable.");
            return;
        }
        if (![NSFileManager.defaultManager createDirectoryAtURL:job withIntermediateDirectories:YES attributes:nil error:nil]) {
            finish(-EIO, @"Could not prepare the script.");
            return;
        }
        int native[3] = {
            open("/dev/null", O_RDONLY | O_CLOEXEC),
            open(run.stdoutURL.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600),
            open(run.stderrURL.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600),
        };
        int result = native[0] < 0 || native[1] < 0 || native[2] < 0 ? -EIO : become_new_init_child();
        if (result == 0) {
            // construct_task creates the isolated guest session before installing I/O.
            for (int channel = 0; channel < 3 && result == 0; channel++)
                result = InstallHostFD(&native[channel], channel, S_IFREG);
            if (result == 0) {
                result = WriteGuestFile(guestScript.UTF8String, script, 0600, O_EXCL_);
                staged = result == 0;
            }
            if (result != 0) {
                task_discard_unstarted(current);
                current = NULL;
            }
        }
        for (int channel = 0; channel < 3; channel++)
            CloseFD(&native[channel]);
        if (result == 0) {
            run.child = [ProbeChild new];
            __weak NTScriptRun *weakRun = run;
            run.child.onExit = ^(int waitStatus) {
                NTScriptRun *jobRun = weakRun;
                if (jobRun)
                    StopSessionMembers(jobRun.child.pid);
                int status = WIFEXITED(waitStatus) ? WEXITSTATUS(waitStatus) : 128 + WTERMSIG(waitStatus);
                finish(status, nil);
                jobRun.child.onExit = nil;
            };
            NSString *command = [@"exec /bin/sh " stringByAppendingString:guestScript];
            result = StartShellWithEnvironment(command.UTF8String, run.child,
                bundledToolsMounted ? terminalWithBundledTools : guestEnvironment);
            if (result < 0)
                run.child.onExit = nil;
        }
        if (result < 0)
            finish(result, @"Could not start the local script.");
    });
    return run;
}

@end

// Session state is accessed on GuestQueue. Only the renderer callbacks run on main.
@implementation NTTerminalSession

- (instancetype)initWithEngine:(NTTerminalEngine *)engine completion:(NTTerminalExit)completion {
    self = [super init];
    if (self) {
        _engine = engine;
        _completion = [completion copy];
        _identifier = NSUUID.UUID;
        _logURL = [engine.directory URLByAppendingPathComponent:
            [_identifier.UUIDString stringByAppendingPathExtension:@"pty"]];
        _inputQueue = [NSMutableData data];
    }
    return self;
}

- (void)finishWithError:(NSString *)error {
    self.finished = YES;
    if (self.tty) {
        ReleasePTY(self.tty);
        self.tty = NULL;
    }
    [self.engine.sessions removeObject:self];
    ProbeTerminalLog *log = self.outputLog;
    NTTerminalExit callback = self.completion;
    int status = self.status;
    @synchronized (log) {
        if (!error && log.writeFailed) {
            error = @"Could not save the complete session log.";
        }
        dispatch_block_t reportExit = ^{ callback(status, error); };
        if (log.flushScheduled) {
            log.onDrained = reportExit;
        } else {
            dispatch_async(dispatch_get_main_queue(), reportExit);
        }
    }
    self.outputLog = nil;
}

- (void)checkClosed {
    bool empty = StopSessionMembers(self.child.pid);
    if (empty && self.exited) {
        [self finishWithError:nil];
    } else if (NSProcessInfo.processInfo.systemUptime >= self.closeDeadline) {
        StopWatching(self.child, true);
        [self finishWithError:@"Guest work did not finish closing in time."];
    } else {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), GuestQueue(), ^{
            [self checkClosed];
        });
    }
}

- (void)beginClosing {
    if (self.closing || self.finished) {
        return;
    }
    self.closing = YES;
    [self.inputQueue setLength:0];
    self.inputOffset = 0;
    self.closeDeadline = NSProcessInfo.processInfo.systemUptime + 8;
    lock(&self.tty->lock);
    tty_hangup(self.tty);
    unlock(&self.tty->lock);
    [self checkClosed];
}

- (void)startWithRows:(word_t)rows columns:(word_t)columns output:(NTTerminalOutput)output {
    if (self.engine.bootStatus != 0) {
        self.status = self.engine.bootStatus;
        [self finishWithError:[NSString stringWithFormat:@"Could not open Alpine (%d).", self.status]];
        return;
    }
    struct tty *tty = OpenPTY(self.logURL, nil, output);
    if (IS_ERR(tty)) {
        self.status = (int)PTR_ERR(tty);
        [self finishWithError:@"Could not open a guest terminal."];
        return;
    }
    self.tty = tty;
    self.outputLog = (__bridge ProbeTerminalLog *)tty->data;
    tty->winsize = (struct winsize_) {.row = rows, .col = columns};
    self.child = [ProbeChild new];
    __weak typeof(self) weakSelf = self;
    self.child.onExit = ^(int status) {
        NTTerminalSession *session = weakSelf;
        if (session && !session.finished) {
            session.exited = YES;
            session.status = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
            [session beginClosing];
        }
    };
    int error = StartShellWithEnvironment(NULL, self.child,
        bundledToolsMounted ? terminalWithBundledTools : terminalEnvironment);
    if (error < 0) {
        self.status = error;
        [self finishWithError:@"Could not start the guest shell."];
    }
}

- (void)drainInput {
    self.inputScheduled = NO;
    if (!self.tty || self.closing || self.finished) {
        return;
    }
    size_t length = MIN(self.inputQueue.length - self.inputOffset, 4096);
    const char *bytes = self.inputQueue.bytes;
    ssize_t count = tty_input(self.tty, bytes + self.inputOffset, length, false);
    if (count > 0) {
        self.inputOffset += (NSUInteger)count;
    }
    if (self.inputOffset == self.inputQueue.length) {
        [self.inputQueue setLength:0];
        self.inputOffset = 0;
    } else {
        if (self.inputOffset >= 65536) {
            [self.inputQueue replaceBytesInRange:NSMakeRange(0, self.inputOffset) withBytes:NULL length:0];
            self.inputOffset = 0;
        }
        self.inputScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC), GuestQueue(), ^{
            [self drainInput];
        });
    }
}

- (void)sendInput:(NSData *)input {
    NSData *ownedInput = [input copy];
    dispatch_async(GuestQueue(), ^{
        if (!self.tty || self.closing || self.finished || ownedInput.length == 0) {
            return;
        }
        [self.inputQueue appendData:ownedInput];
        if (!self.inputScheduled) {
            [self drainInput];
        }
    });
}

- (void)resizeRows:(NSUInteger)rows columns:(NSUInteger)columns {
    if (!rows || !columns) {
        return;
    }
    dispatch_async(GuestQueue(), ^{
        if (self.tty && !self.closing && !self.finished) {
            ResizePTY(self.tty, (word_t)MIN(rows, UINT16_MAX), (word_t)MIN(columns, UINT16_MAX));
        }
    });
}

- (void)close {
    dispatch_async(GuestQueue(), ^{
        if (self.tty && !self.finished) {
            [self beginClosing];
        }
    });
}

@end

static int RunInteractivePTY(NSURL *path, ProbeChild *child, ProbeReporter report) {
    const char foreground[] =
        "trap 'printf \"NT_WINCH \"; stty size' WINCH\n"
        "trap 'printf \"NT_SIGINT\\n\"; trap - INT; kill -INT \"$$\"' INT\n"
        "read -r pid comm state parent pgid sid tty fg rest </proc/$$/stat || exit 91\n"
        "printf 'NT_JOB %s %s %s %s %s\\n' \"$pid\" \"$pgid\" \"$sid\" \"$tty\" \"$fg\"\n"
        "printf 'NT_JOB_READY\\n'\n"
        "for attempt in 1 2 3 4 5 6; do\n"
        "  if IFS= read -r -t 8 input; then printf 'NT_JOB_INPUT %s\\n' \"$input\"; fi\n"
        "done\n"
        "exit 98\n";
    struct tty *tty = OpenPTY(path, report, nil);
    if (IS_ERR(tty)) {
        return (int)PTR_ERR(tty);
    }
    int error = WriteGuestFile("/tmp/nativeterm-foreground.sh",
                               [NSData dataWithBytes:foreground length:sizeof(foreground) - 1], 0600, O_TRUNC_);
    if (error < 0) {
        task_discard_unstarted(current);
        current = NULL;
        ReleasePTY(tty);
        return error;
    }
    error = StartShell(NULL, child);
    if (error < 0) {
        ReleasePTY(tty);
        return error;
    }

    bool ok = ExpectPTY(path, "NT_PROMPT> ", report)
        && SendPTYInput(tty, "set -m; "
                           "read -r pid comm state parent pgid sid tty fg rest </proc/$$/stat; "
                           "printf '\\nNT_SHELL %s %s %s %s %s\\n' \"$pid\" \"$pgid\" \"$sid\" \"$tty\" \"$fg\"; "
                           "printf 'NT_INITIAL '; stty size; printf 'NT_SHELL_READY\\n'\r")
        && ExpectPTY(path, "NT_SHELL_READY\r\n", report)
        // Read the background job's stat as one record while it may be execing.
        && SendPTYInput(tty, "/bin/busybox sleep 60 & bg=$!; "
                        "bg_stat=$(/bin/busybox cat /proc/$bg/stat) || exit 94; "
                        "set -- ${bg_stat##*) }; "
                        "printf '\\nNT_BG %s %s %s %s %s\\n' \"$bg\" \"$3\" \"$4\" \"$5\" \"$6\"; "
                        "/bin/sh /tmp/nativeterm-foreground.sh\r")
        && ExpectPTY(path, "NT_JOB_READY\r\n", report)
        && SendPTYInput(tty, "繁體中文 foreground\n")
        && ExpectPTY(path, "NT_JOB_INPUT 繁體中文 foreground\r\n", report);
    if (ok) {
        ResizePTY(tty, 31, 73);
        ok = ExpectPTY(path, "NT_WINCH 31 73\r\n", report);
    }
    if (ok) {
        ResizePTY(tty, 42, 100);
        ok = ExpectPTY(path, "NT_WINCH 42 100\r\n", report);
    }
    if (ok) {
        report(@"[host] Sending byte 03 through the guest TTY");
        ok = SendPTYInput(tty, "\003")
            // Interactive ash raises SIGINT on itself after reaping the interrupted job.
            // Read its exit status as the first command at the recovered prompt.
            && ExpectPTYAfter(path, "NT_PROMPT> ", "NT_SIGINT\r\n", report)
            && SendPTYInput(tty, "printf '\\nNT_JOB_EXIT %s\\n' \"$?\"; "
                            "read -r pid comm state parent pgid sid tty fg rest </proc/$$/stat; "
                            "printf '\\nNT_SHELL_POST %s %s %s %s %s\\n' \"$pid\" \"$pgid\" \"$sid\" \"$tty\" \"$fg\"; "
                            "if kill -0 \"$bg\" && bg_stat=$(/bin/busybox cat /proc/$bg/stat); then "
                            "set -- ${bg_stat##*) }; printf 'NT_BG_ALIVE %s %s\\n' \"$bg\" \"$1\"; fi; "
                            "kill \"$bg\"; wait \"$bg\" 2>/dev/null; "
                            "printf 'NT_BEFORE_KILL stdout\\n'; printf 'NT_BEFORE_KILL stderr\\n' >&2; "
                            "kill -KILL \"$$\"\r");
    }
    if (!ok) {
        // Wake blocked fixture I/O and end the observed guest shell on failure.
        lock(&tty->lock);
        tty_hangup(tty);
        unlock(&tty->lock);
        StopWatching(child, true);
    }
    error = ok ? ReadExit(child, 10) : -EIO;
    ReleasePTY(tty);
    return error;
}

static NSDictionary *RunStability(NSURL *evidence, ProbeReporter report) {
    NSURL *pipeEvidence = [evidence URLByAppendingPathComponent:@"interrupted-pipe" isDirectory:YES];
    int pipeExit = -EIO;
    if ([NSFileManager.defaultManager createDirectoryAtURL:pipeEvidence withIntermediateDirectories:NO
                                               attributes:nil error:nil]) {
        pipeExit = RunPipedShell(pipeEvidence, "IFS= read -r line; "
                                 "printf 'before interrupt: %s\n' \"$line\"; "
                                 "printf 'before interrupt: stderr\n' >&2; kill -KILL \"$$\"", 15, report);
    }
    report([NSString stringWithFormat:@"[guest] Interrupted pipe exit %d", pipeExit]);
    ProbeChild *interactive = [ProbeChild new];
    int terminalExit = RunInteractivePTY([evidence URLByAppendingPathComponent:@"interactive-pty.log"],
                                         interactive, report);
    report([NSString stringWithFormat:@"[guest] Interactive shell PID %d exit %d", interactive.pid, terminalExit]);
    ProbeChild *reopened = [ProbeChild new];
    NSNumber *reopenExit = nil;
    int status = interactive.status;
    if (terminalExit == 137 && WIFSIGNALED(status) && WTERMSIG(status) == SIGKILL_) {
        reopenExit = @(RunPTY([evidence URLByAppendingPathComponent:@"reopened-pty.log"], reopened, report));
        report([NSString stringWithFormat:@"[guest] Reopened shell PID %d exit %@", reopened.pid, reopenExit]);
    }
    return @{@"interruptedPipeExit": @(pipeExit),
             @"interactivePID": @(interactive.pid), @"interactiveExit": @(terminalExit),
             @"interactiveWaitStatus": @(interactive.status), @"reopenedPID": @(reopened.pid),
             @"reopenedExit": reopenExit ?: (id)NSNull.null};
}

void RunLinuxProbe(NSURL *evidence, BOOL packages, BOOL stability, ProbeReporter report) {
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    NSURL *root = TemporaryRoot(evidence);
    int boot = ImportRoot(root, report);
    if (boot == 0) {
        boot = Boot(root, [root URLByAppendingPathComponent:@"s"], packages ? GuestDNSRequired : GuestDNSDisabled, report);
    }
    report([NSString stringWithFormat:@"[engine] Alpine boot %d", boot]);
    const char *shell = "set -e; IFS= read -r payload; "
        "printf '%s\n' \"$payload\"; /bin/busybox uname -m; "
        "printf 'pipeline\n' | /bin/busybox tr a-z A-Z; "
        "printf 'redirected\n' > /tmp/nativeterm-probe; /bin/busybox cat /tmp/nativeterm-probe; "
        "trap 'printf \"SIGUSR1 handled\\n\"' USR1; kill -USR1 \"$$\"; "
        "printf 'stderr marker\n' >&2; exit 37";
    const char *packageScript = "set -e; IFS= read -r payload; printf '%s\n' \"$payload\"; "
        "/bin/busybox timeout 150 apk add --no-cache python3 py3-pip lua5.4 curl git openssh-client; "
        "python3 - <<'PY'\nprint('Python heredoc: 繁體中文')\nPY\n"
        "/bin/busybox timeout 45 python3 -m pip install --disable-pip-version-check "
        "--no-cache-dir --target /tmp/nativeterm-pip idna==3.10; "
        "PYTHONPATH=/tmp/nativeterm-pip python3 -c 'import idna; print(idna.__version__)'; "
        "lua5.4 -v; curl --version; git --version; ssh -V";
    int stdoutStatus = boot == 0 ? RunPipedShell(evidence, packages ? packageScript : shell,
                                                packages ? 210 : 15, report) : boot;
    report([NSString stringWithFormat:@"[guest] Piped shell exit %d", stdoutStatus]);
    int ptyStatus = stdoutStatus >= 0 ? RunPTY([evidence URLByAppendingPathComponent:@"pty.log"],
                                             [ProbeChild new], report) : stdoutStatus;
    report([NSString stringWithFormat:@"[guest] PTY shell exit %d", ptyStatus]);
    NSMutableDictionary *result = [@{@"boot": @(boot), @"shellExit": @(stdoutStatus), @"ptyExit": @(ptyStatus),
        @"packageProbe": @(packages)} mutableCopy];
    if (stability && !packages && stdoutStatus == 37 && ptyStatus == 23) {
        result[@"stability"] = RunStability(evidence, report);
    }
    result[@"elapsedSeconds"] = @(CFAbsoluteTimeGetCurrent() - start);
    NSError *saveError = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:&saveError];
    if (![json writeToURL:[evidence URLByAppendingPathComponent:@"result.json"]
                  options:NSDataWritingAtomic error:&saveError]) {
        report([NSString stringWithFormat:@"[host] Cannot save result: %@", saveError.localizedDescription]);
    }
}

@interface SessionRegressionRun : NSObject
@property (nonatomic, strong) NTTerminalSession *session;
@property (nonatomic, strong) dispatch_semaphore_t closed;
@property (nonatomic) int status;
@property (nonatomic, copy) NSString *error;
@end

@implementation SessionRegressionRun
@end

static SessionRegressionRun *OpenRegressionSession(NTTerminalEngine *engine, ProbeReporter report) {
    SessionRegressionRun *run = [SessionRegressionRun new];
    run.closed = dispatch_semaphore_create(0);
    __weak SessionRegressionRun *weakRun = run;
    run.session = [engine openWithRows:24 columns:80 output:^(NSData *bytes, NSUInteger skipped) {
        NSString *text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
        if (text.length > 0) {
            report(text);
        }
    } completion:^(int status, NSString *error) {
        SessionRegressionRun *observed = weakRun;
        if (observed) {
            observed.status = status;
            observed.error = error;
            dispatch_semaphore_signal(observed.closed);
        }
    }];
    return run;
}

static void SendRegressionLine(SessionRegressionRun *run, NSString *line) {
    NSData *input = [[line stringByAppendingString:@"\r"] dataUsingEncoding:NSUTF8StringEncoding];
    [run.session sendInput:input];
}

static bool WaitForRegressionClose(SessionRegressionRun *run, ProbeReporter report) {
    if (dispatch_semaphore_wait(run.closed, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) != 0) {
        report(@"[session] Close callback deadline expired");
        return false;
    }
    report([NSString stringWithFormat:@"[session] Close status %d %@", run.status, run.error ?: @""]);
    return run.error == nil;
}

static int LoggedGuestPID(SessionRegressionRun *run, NSString *label) {
    NSString *text = [NSString stringWithContentsOfURL:run.session.logURL
                                             encoding:NSUTF8StringEncoding error:nil];
    NSRange marker = [text rangeOfString:[NSString stringWithFormat:@"\r\n%@ ", label]];
    return text && marker.location != NSNotFound ? [text substringFromIndex:NSMaxRange(marker)].intValue : 0;
}

static BOOL TestSerialClose(NTTerminalEngine *engine, NSUInteger index, ProbeReporter report) {
    SessionRegressionRun *run = OpenRegressionSession(engine, report);
    if (!ExpectPTY(run.session.logURL, "# ", report)) {
        [run.session close];
        return NO;
    }
    if (index == 0) {
        SendRegressionLine(run, @"NT_EOF_PID=$; cd /tmp; printf '\\nNT_EOF_READY\\n'");
        if (!ExpectPTY(run.session.logURL, "\r\nNT_EOF_READY\r\n", report)) {
            [run.session close];
            return NO;
        }
        // Send the actual terminal EOF control byte, not a printed "^D".
        const unsigned char eof = 4;
        [run.session sendInput:[NSData dataWithBytes:&eof length:1]];
        if (!ExpectPTY(run.session.logURL, "Use \"exit\" to leave shell.", report)) {
            [run.session close];
            return NO;
        }
        SendRegressionLine(run, @"test \"$NT_EOF_PID\" = \"$\" && test \"$PWD\" = /tmp && printf '\\nNT_EOF_PRESERVED\\n'");
        if (!ExpectPTY(run.session.logURL, "\r\nNT_EOF_PRESERVED\r\n", report)) {
            [run.session close];
            return NO;
        }
        report(@"[session] Ctrl+D preserves PID, shell variable, and cwd");
    }
    NSString *marker = [NSString stringWithFormat:@"NT_CYCLE_%lu", (unsigned long)index];
    SendRegressionLine(run, [NSString stringWithFormat:@"printf '\\n%@\\n'; exit 0", marker]);
    BOOL closed = WaitForRegressionClose(run, report);
    NSString *record = [NSString stringWithFormat:@"\r\n%@\r\n", marker];
    return closed && run.status == 0 && ExpectPTY(run.session.logURL, record.UTF8String, report);
}

static BOOL TestParallelClose(NTTerminalEngine *engine, NSUInteger index, ProbeReporter report) {
    SessionRegressionRun *first = OpenRegressionSession(engine, report);
    SessionRegressionRun *second = OpenRegressionSession(engine, report);
    if (!ExpectPTY(first.session.logURL, "# ", report) ||
        !ExpectPTY(second.session.logURL, "# ", report)) {
        [first.session close];
        [second.session close];
        return NO;
    }
    BOOL natural = index % 2 == 0;
    SendRegressionLine(first, natural ?
        @"/bin/busybox sleep 45 & printf '\\nNT_BG_PID %s\\n' \"$!\"; exit 0" :
        @"/bin/busybox sleep 45 & printf '\\nNT_BG_PID %s\\n' \"$!\"; "
         "/bin/sh -c 'printf \"\\nNT_FG_PID %s\\n\" \"$$\"; exec /bin/busybox sleep 45'");
    SendRegressionLine(second, @"printf '\\nNT_SECOND_READY\\n'");
    BOOL ready = ExpectPTYAfter(first.session.logURL, "\r\n", "\r\nNT_BG_PID ", report) &&
        (natural || ExpectPTYAfter(first.session.logURL, "\r\n", "\r\nNT_FG_PID ", report)) &&
        ExpectPTY(second.session.logURL, "\r\nNT_SECOND_READY\r\n", report);
    int bg = LoggedGuestPID(first, @"NT_BG_PID");
    int fg = natural ? bg : LoggedGuestPID(first, @"NT_FG_PID");
    if (!natural || !ready) {
        [first.session close];
    }
    BOOL closedFirst = WaitForRegressionClose(first, report);
    if (!ready || !closedFirst || bg <= 1 || fg <= 1 || (natural && first.status != 0)) {
        [second.session close];
        return NO;
    }
    SendRegressionLine(second, [NSString stringWithFormat:
        @"test ! -d /proc/%d && test ! -d /proc/%d && printf '\\nNT_SECOND_CONFIRMED_CLEAN\\n'; exit 0", bg, fg]);
    BOOL closedSecond = WaitForRegressionClose(second, report);
    NSString *firstLog = [NSString stringWithContentsOfURL:first.session.logURL
                                                 encoding:NSUTF8StringEncoding error:nil];
    NSString *secondLog = [NSString stringWithContentsOfURL:second.session.logURL
                                                  encoding:NSUTF8StringEncoding error:nil];
    return closedSecond && second.status == 0 &&
        ExpectPTY(second.session.logURL, "\r\nNT_SECOND_CONFIRMED_CLEAN\r\n", report) &&
        firstLog && secondLog && ![firstLog containsString:@"NT_SECOND_"] &&
        ![secondLog containsString:@"NT_BG_PID"];
}

void RunTerminalSessionRegression(NSURL *evidence, ProbeReporter report) {
    NTTerminalEngine *engine = [[NTTerminalEngine alloc] initWithDirectory:evidence rootDirectory:nil];
    NSMutableArray<NSString *> *serial = [NSMutableArray array];
    NSMutableArray<NSString *> *parallel = [NSMutableArray array];
    for (NSUInteger index = 0; index < 12; index++) {
        NSString *status = TestSerialClose(engine, index, report) ? @"PASS" : @"FAIL";
        [serial addObject:status];
        report([NSString stringWithFormat:@"[session] Serial %lu %@", (unsigned long)index + 1, status]);
    }
    for (NSUInteger index = 0; index < 8; index++) {
        NSString *status = TestParallelClose(engine, index, report) ? @"PASS" : @"FAIL";
        [parallel addObject:status];
        report([NSString stringWithFormat:@"[session] Parallel %lu %@", (unsigned long)index + 1, status]);
    }
    NSDictionary *result = @{@"mode": @"sessions", @"serial": serial, @"parallel": parallel};
    NSError *error = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:&error];
    if (![json writeToURL:[evidence URLByAppendingPathComponent:@"result.json"]
                  options:NSDataWritingAtomic error:&error]) {
        report([NSString stringWithFormat:@"[session] Cannot save result: %@", error.localizedDescription]);
    }
}
