// SPDX-License-Identifier: GPL-3.0-only
extern char *NTBLECopy(void);
extern void NTBLECommand(const char *);

static int OpenNTBLE(int major, int minor, struct fd *fd) {
    fd->clipboard.buffer = NULL;
    if (!atomic_load(&clipboardActive)) return _EACCES;
    if ((fd->flags & O_ACCMODE_) == O_RDONLY_) {
        char *text = NTBLECopy();
        if (!text) return _EIO;
        NSData *data = [NSData dataWithBytes:text length:strlen(text)];
        free(text);
        fd->clipboard.buffer = (void *)CFBridgingRetain(data);
    } else if ((fd->flags & O_ACCMODE_) != O_WRONLY_) return _EINVAL;
    return 0;
}
static ssize_t WriteNTBLE(struct fd *fd, const void *bytes, size_t length) {
    if (!atomic_load(&clipboardActive)) return _EACCES;
    if (!length || length > 96) return _EINVAL;
    char line[97] = {0};
    memcpy(line, bytes, length);
    for (size_t i = 0; i < length; i++)
        if ((unsigned char)line[i] > 126 || !line[i]) return _EINVAL;
    NTBLECommand(line);
    return length;
}
static int CloseNTBLE(struct fd *fd) {
    if (fd->clipboard.buffer) CFRelease(fd->clipboard.buffer);
    return 0;
}
static struct dev_ops ntBLEDevice = {
    .open = OpenNTBLE,
    .fd.read = ReadClipboard,
    .fd.write = WriteNTBLE,
    .fd.poll = PollClipboard,
    .fd.close = CloseNTBLE,
};
static void ConfigureNTBLE(ProbeReporter report) {
    int minor = DEV_LOCATION_MINOR + 1;
    int rc = dyn_dev_register(&ntBLEDevice, DEV_CHAR, DYN_DEV_MAJOR, minor);
    if (!rc) rc = generic_mknodat(AT_PWD, "/dev/ntble", S_IFCHR | 0600, dev_make(DYN_DEV_MAJOR, minor));
    if (rc && rc != _EEXIST) {
        report([NSString stringWithFormat:@"[ble] device error %d", rc]);
        return;
    }
    static const char script[] = "#!/bin/sh\ncase \"$1\" in\nenable|disable|connected|info|scan|connect|read|disconnect|rssi)\n  printf '%s\\n' \"$*\" >/dev/ntble || exit 1\n  case \"$1\" in\n    scan) sleep 9;;\n    connect) sleep 4;;\n    rssi) for i in 1 2 3 4 5 6 7 8 9 10; do sleep 1; cat /dev/ntble; done; exit;;\n    enable) sleep 1; i=0; while [ \"$(cat /dev/ntble)\" = disabled ] && [ \"$i\" -lt 12 ]; do sleep 1; i=$((i+1)); done;;\n    *) sleep 1;;\n  esac ;;\ndevices|services|characteristics|status) ;;\n*) echo 'ble enable | disable | connected [SERVICE...] | scan [-v] [--sort] [--xiaomi] | info UUID | rssi UUID | devices | connect UUID | services | characteristics | read UUID | status | disconnect' >&2; exit 2;;\nesac\ncat /dev/ntble\n";
    rc = WriteGuestFile("/usr/bin/ble", [NSData dataWithBytes:script length:sizeof(script)-1], 0755, O_EXCL_);
    if (rc == _EEXIST) {
        static const char previous[] = "#!/bin/sh\ncase \"$1\" in\nscan|connect|read|disconnect)\n  printf '%s\\n' \"$*\" >/dev/ntble || exit 1\n  case \"$1\" in scan) sleep 9;; connect) sleep 4;; *) sleep 1;; esac ;;\ndevices|services|characteristics|status) ;;\n*) echo 'ble scan | devices | connect UUID | services | characteristics | read UUID | status | disconnect' >&2; exit 2;;\nesac\ncat /dev/ntble\n";
        struct fd *old = generic_open("/usr/bin/ble", O_RDONLY_ | O_NOFOLLOW_ | O_NONBLOCK_, 0);
        if (!IS_ERR(old)) {
            char buf[sizeof(previous)];
            ssize_t n = old->ops->read ? old->ops->read(old, buf, sizeof(buf)) : -1;
            fd_close(old);
            if (n == sizeof(previous)-1 && !memcmp(buf, previous, sizeof(previous)-1)) {
                rc = WriteGuestFile("/usr/bin/ble", [NSData dataWithBytes:script length:sizeof(script)-1], 0755, O_TRUNC_ | O_NOFOLLOW_);
            }
        }
    }
    if (rc && rc != _EEXIST) report([NSString stringWithFormat:@"[ble] install error %d", rc]);
}
