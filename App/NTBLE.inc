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
    static const char script[] = "#!/bin/sh\ncase \"$1\" in\nscan|connect|read|disconnect)\n  printf '%s\\n' \"$*\" >/dev/ntble || exit 1\n  case \"$1\" in scan) sleep 9;; connect) sleep 4;; *) sleep 1;; esac ;;\ndevices|services|characteristics|status) ;;\n*) echo 'ble scan | devices | connect UUID | services | characteristics | read UUID | status | disconnect' >&2; exit 2;;\nesac\ncat /dev/ntble\n";
    rc = WriteGuestFile("/usr/bin/ble", [NSData dataWithBytes:script length:sizeof(script)-1], 0755, O_EXCL_);
    if (rc && rc != _EEXIST) report([NSString stringWithFormat:@"[ble] install error %d", rc]);
}
