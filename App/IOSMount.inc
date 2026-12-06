// SPDX-License-Identifier: GPL-3.0-only
// NativeTerm iOS Files bridge. Based on the design of iSH app/iOSFS.m
// (Noah Peeters, 2019), source: ish-app/ish@2ff21d88b3967650aec9a5d5425142340bb43886.
// Included by ProbeEngine.m, after the guest filesystem headers.
@interface NTDirectoryPicker : NSObject <UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate> {
@public
    lock_t mutex;
    cond_t changed;
    BOOL finished;
    NSURL *selectedURL;
}
@property (nonatomic, strong) UIDocumentPickerViewController *picker;
- (int)choose:(NSURL **)url;
@end

@implementation NTDirectoryPicker
- (instancetype)init {
    if ((self = [super init])) {
        lock_init(&mutex);
        cond_init(&changed);
    }
    return self;
}
- (void)finish:(NSURL *)url {
    lock(&mutex);
    if (!finished) {
        selectedURL = url;
        finished = YES;
        notify(&changed);
    }
    unlock(&mutex);
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self finish:urls.firstObject];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self finish:nil];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {
    [self finish:nil];
}
- (int)choose:(NSURL **)url {
    if (NSThread.isMainThread) return _EIO;
    dispatch_async(dispatch_get_main_queue(), ^{
        lock(&self->mutex);
        BOOL cancelled = self->finished;
        unlock(&self->mutex);
        if (cancelled) return;
        UIViewController *presenter = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class] ||
                scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (window.isKeyWindow) { presenter = window.rootViewController; break; }
            }
            if (presenter) break;
        }
        while (presenter.presentedViewController) presenter = presenter.presentedViewController;
        if (!presenter || presenter.isBeingDismissed || presenter.isBeingPresented) {
            [self finish:nil];
            return;
        }
        UIDocumentPickerViewController *picker =
            [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.folder"]
                                                                   inMode:UIDocumentPickerModeOpen];
        self.picker = picker;
        picker.allowsMultipleSelection = NO;
        picker.delegate = self;
        picker.presentationController.delegate = self;
        [presenter presentViewController:picker animated:YES completion:nil];
    });
    lock(&mutex);
    int error = 0;
    while (!finished) {
        error = wait_for(&changed, &mutex, NULL);
        if (error < 0) {
            finished = YES;
            break;
        }
    }
    NSURL *result = selectedURL;
    unlock(&mutex);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (error < 0 && self.picker.presentingViewController)
            [self.picker dismissViewControllerAnimated:YES completion:nil];
        self.picker = nil;
    });
    if (error < 0) return error;
    if (!result) return _ECANCELED;
    *url = result;
    return 0;
}
- (void)dealloc {
    cond_destroy(&changed);
    pthread_mutex_destroy(&mutex.m);
}
@end

static struct fs_ops ntIOSFS;
static NSMutableDictionary<NSString *, NSDictionary *> *ntMountBookmarks;
static NSURL *ntRestoringFolder;
static BOOL ntSaveMounts;
static NSString *const NTMountBookmarkKey = @"NativeTerm.IOSMounts.v1";

static void NTSaveMountBookmarks(void) {
    if (ntSaveMounts)
        [NSUserDefaults.standardUserDefaults setObject:ntMountBookmarks forKey:NTMountBookmarkKey];
}

static int NTIOSMount(struct mount *mount) {
    if (!mount->point[0] || strcmp(mount->point, "/") == 0) return _EINVAL;
    // Never stack a second filesystem on an existing mount.
    struct mount *existing;
    list_for_each_entry(&mounts, existing, mounts) {
        if (strcmp(existing->point, mount->point) == 0) return _EBUSY;
    }
    BOOL restoring = ntRestoringFolder != nil;
    NSURL *url = ntRestoringFolder;
    if (!restoring) {
        if (strcmp(mount->source, ".") != 0) return _EINVAL;
        NTDirectoryPicker *picker = [NTDirectoryPicker new];
        int status = [picker choose:&url];
        if (status < 0) return status;
    }
    if (![url startAccessingSecurityScopedResource]) return _EACCES;
    char *source = strdup(url.fileSystemRepresentation);
    if (!source) {
        [url stopAccessingSecurityScopedResource];
        return _ENOMEM;
    }
    free((void *)mount->source);
    mount->source = source;
    int status = realfs.mount(mount);
    if (status < 0) {
        [url stopAccessingSecurityScopedResource];
        return status;
    }
    mount->data = (void *)CFBridgingRetain(url);
    if (ntSaveMounts && !restoring) {
        NSString *point = [NSString stringWithUTF8String:mount->point];
        NSData *bookmark = [url bookmarkDataWithOptions:0
                           includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
        if (bookmark && point) {
            ntMountBookmarks[point] = @{@"bookmark": bookmark, @"flags": @(mount->flags)};
            NTSaveMountBookmarks();
        } else {
            NSLog(@"[iosfs] Folder mounted, but a persistent bookmark could not be created.");
        }
    }
    return 0;
}

static int NTIOSUnmount(struct mount *mount) {
    int status = close(mount->root_fd) < 0 ? errno_map() : 0;
    NSURL *url = CFBridgingRelease(mount->data);
    mount->data = NULL;
    [url stopAccessingSecurityScopedResource];
    NSString *point = [NSString stringWithUTF8String:mount->point];
    if (ntSaveMounts && point) {
        [ntMountBookmarks removeObjectForKey:point];
        NTSaveMountBookmarks();
    }
    return status;
}

// Resolve each parent relative to the granted directory, without following
// host symlinks. The guest VFS resolves guest symlinks separately.
static int NTIOSParent(struct mount *mount, const char *path, int *parent, char leaf[MAX_PATH]) {
    if (strlen(path) >= MAX_PATH) return _ENAMETOOLONG;
    char components[MAX_PATH];
    strcpy(components, path[0] == '/' ? path + 1 : path);
    int dir = dup(mount->root_fd);
    if (dir < 0) return errno_map();
    char *part = components;
    char *slash;
    while ((slash = strchr(part, '/')) != NULL) {
        *slash = '\0';
        if (!*part || !strcmp(part, ".") || !strcmp(part, "..")) {
            close(dir); return _EINVAL;
        }
        int next = openat(dir, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (next < 0) {
            int status = errno_map(); close(dir); return status;
        }
        close(dir);
        dir = next;
        part = slash + 1;
    }
    if (!strcmp(part, ".") || !strcmp(part, "..")) {
        close(dir); return _EINVAL;
    }
    if (*part) {
        leaf[0] = '/';
        strcpy(leaf + 1, part);
    } else {
        leaf[0] = '\0';
    }
    *parent = dir;
    return 0;
}

static NSURL *NTIOSURL(struct mount *mount, const char *path) {
    NSURL *root = (__bridge NSURL *)mount->data;
    NSString *relative = [NSString stringWithUTF8String:path[0] == '/' ? path + 1 : path];
    if (!relative) return nil;
    return relative.length ? [root URLByAppendingPathComponent:relative] : root;
}
static int NTIOSCoordError(NSError *error) {
    while (error) {
        if ([error.domain isEqualToString:NSPOSIXErrorDomain]) return err_map((int)error.code);
        error = error.userInfo[NSUnderlyingErrorKey];
    }
    return _EIO;
}

// Coordinate metadata and file-open operations with Files providers. The
// descriptor remains open after the coordination callback, as for realfs.
static int NTIOSCoordinate(struct mount *mount, const char *path, BOOL writing,
                          NSFileCoordinatorWritingOptions options, int (^operation)(struct mount *, const char *)) {
    @autoreleasepool {
        NSURL *url = NTIOSURL(mount, path);
        if (!url) return _EINVAL;
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        NSError *error = nil;
        __block int status = _EIO;
        void (^access)(NSURL *) = ^(NSURL *resolved) {
            // Fail closed if the provider changes the requested pathname.
            if (![[resolved.path stringByStandardizingPath] isEqualToString:[url.path stringByStandardizingPath]]) {
                status = _EXDEV;
                return;
            }
            int parent;
            char leaf[MAX_PATH];
            status = NTIOSParent(mount, path, &parent, leaf);
            if (status < 0) return;
            struct mount local = *mount;
            local.root_fd = parent;
            status = operation(&local, leaf);
            close(parent);
        };
        if (writing)
            [coordinator coordinateWritingItemAtURL:url options:options error:&error byAccessor:access];
        else
            [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges error:&error byAccessor:access];
        return error && status < 0 ? NTIOSCoordError(error) : status;
    }
}

static struct fd *NTIOSOpen(struct mount *mount, const char *path, int flags, int mode) {
    __block struct fd *result = ERR_PTR(_EIO);
    BOOL writing = (flags & (O_ACCMODE_ | O_CREAT_ | O_TRUNC_ | O_APPEND_)) != 0;
    int status = NTIOSCoordinate(mount, path, writing, NSFileCoordinatorWritingForMerging,
        ^int(struct mount *local, const char *leaf) {
            result = realfs_open(local, leaf, flags | O_NOFOLLOW_, mode);
            return IS_ERR(result) ? (int)PTR_ERR(result) : 0;
        });
    return status < 0 ? ERR_PTR(status) : result;
}
static int NTIOSStat(struct mount *mount, const char *path, struct statbuf *out) {
    return NTIOSCoordinate(mount, path, NO, 0, ^int(struct mount *local, const char *leaf) {
        return realfs_stat(local, leaf, out);
    });
}
static ssize_t NTIOSReadlink(struct mount *mount, const char *path, char *buffer, size_t size) {
    // Path normalization calls readlink for each component, including files
    // that do not exist yet. Do not trigger provider downloads at this stage.
    int parent;
    char leaf[MAX_PATH];
    int status = NTIOSParent(mount, path, &parent, leaf);
    if (status < 0) return status;
    struct mount local = *mount;
    local.root_fd = parent;
    ssize_t result = realfs_readlink(&local, leaf, buffer, size);
    close(parent);
    return result;
}
static int NTIOSMkdir(struct mount *mount, const char *path, mode_t_ mode) {
    return NTIOSCoordinate(mount, path, YES, NSFileCoordinatorWritingForMerging,
        ^int(struct mount *local, const char *leaf) { return realfs_mkdir(local, leaf, mode); });
}
static int NTIOSUnlink(struct mount *mount, const char *path) {
    return NTIOSCoordinate(mount, path, YES, NSFileCoordinatorWritingForDeleting,
        ^int(struct mount *local, const char *leaf) { return realfs_unlink(local, leaf); });
}
static int NTIOSRmdir(struct mount *mount, const char *path) {
    return NTIOSCoordinate(mount, path, YES, NSFileCoordinatorWritingForDeleting,
        ^int(struct mount *local, const char *leaf) { return realfs_rmdir(local, leaf); });
}
static int NTIOSRename(struct mount *mount, const char *src, const char *dst) {
    @autoreleasepool {
        NSURL *from = NTIOSURL(mount, src), *to = NTIOSURL(mount, dst);
        if (!from || !to) return _EINVAL;
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        NSError *error = nil;
        __block int status = _EIO;
        [coordinator coordinateWritingItemAtURL:from options:NSFileCoordinatorWritingForMoving
                             writingItemAtURL:to options:NSFileCoordinatorWritingForReplacing
                                        error:&error byAccessor:^(NSURL *a, NSURL *b) {
            if (![[a.path stringByStandardizingPath] isEqualToString:[from.path stringByStandardizingPath]] ||
                ![[b.path stringByStandardizingPath] isEqualToString:[to.path stringByStandardizingPath]]) {
                status = _EXDEV;
                return;
            }
            int p1, p2;
            char l1[MAX_PATH], l2[MAX_PATH];
            status = NTIOSParent(mount, src, &p1, l1);
            if (status < 0) return;
            status = NTIOSParent(mount, dst, &p2, l2);
            if (status == 0) {
                if (!l1[0] || !l2[0]) status = _EBUSY;
                else status = renameat(p1, l1 + 1, p2, l2 + 1) < 0 ? errno_map() : 0;
                close(p2);
            }
            close(p1);
        }];
        return error && status < 0 ? NTIOSCoordError(error) : status;
    }
}
static void ConfigureIOSMounts(BOOL persistent, ProbeReporter report) {
    ntIOSFS = realfs;
    ntIOSFS.name = "ios";
    ntIOSFS.magic = 0x694f5320;
    ntIOSFS.mount = NTIOSMount;
    ntIOSFS.umount = NTIOSUnmount;
    ntIOSFS.open = NTIOSOpen;
    ntIOSFS.stat = NTIOSStat;
    ntIOSFS.readlink = NTIOSReadlink;
    ntIOSFS.mkdir = NTIOSMkdir;
    ntIOSFS.unlink = NTIOSUnlink;
    ntIOSFS.rmdir = NTIOSRmdir;
    ntIOSFS.rename = NTIOSRename;
    // Do not follow host symlinks during attribute changes or create host
    // special files/hard links until their containment rules are verified.
    ntIOSFS.link = NULL;
    ntIOSFS.symlink = NULL;
    ntIOSFS.mknod = NULL;
    ntIOSFS.setattr = NULL;
    ntIOSFS.utime = NULL;
    fs_register(&ntIOSFS);
    ntSaveMounts = persistent;
    ntMountBookmarks = persistent ?
        [NSUserDefaults.standardUserDefaults dictionaryForKey:NTMountBookmarkKey].mutableCopy : nil;
    if (!ntMountBookmarks) ntMountBookmarks = [NSMutableDictionary new];
    for (NSString *point in ntMountBookmarks.allKeys) {
        NSDictionary *entry = ntMountBookmarks[point];
        NSData *bookmark = entry[@"bookmark"];
        if (![point isKindOfClass:NSString.class] || ![bookmark isKindOfClass:NSData.class]) continue;
        struct statbuf st;
        if (generic_statat(AT_PWD, point.UTF8String, &st, false) < 0 || !S_ISDIR(st.mode)) {
            report([NSString stringWithFormat:@"[iosfs] Missing mount point %@", point]);
            continue;
        }
        BOOL stale = NO;
        NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark options:0 relativeToURL:nil
                                  bookmarkDataIsStale:&stale error:nil];
        if (!url) {
            report([NSString stringWithFormat:@"[iosfs] Cannot resolve bookmark for %@", point]);
            continue;
        }
        ntRestoringFolder = url;
        lock(&mounts_lock);
        int status = do_mount(&ntIOSFS, ".", point.UTF8String, "", [entry[@"flags"] intValue]);
        unlock(&mounts_lock);
        ntRestoringFolder = nil;
        if (status == 0 && stale) {
            NSData *fresh = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
            if (fresh) ntMountBookmarks[point] = @{@"bookmark": fresh, @"flags": entry[@"flags"] ?: @0};
        }
        report([NSString stringWithFormat:@"[iosfs] Restore %@: %d", point, status]);
    }
    NTSaveMountBookmarks();
}
