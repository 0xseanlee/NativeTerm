# Build 11 candidate mount acceptance

Not run; requires signed iPhone IPA. Use a disposable folder in Files, never a personal root.

1. `mkdir -p /mnt/ios; mount -t ios . /mnt/ios` must show folder picker. Cancel first: nonzero exit, no mount. Retry and select disposable folder.
2. `mount; ls -la /mnt/ios; printf 'NT11\\n' > /mnt/ios/nt11.txt; cat /mnt/ios/nt11.txt`. Verify file in Files; edit there and read guest contents.
3. `mkdir /mnt/ios/nt11dir; mv /mnt/ios/nt11.txt /mnt/ios/nt11dir/renamed.txt; cat /mnt/ios/nt11dir/renamed.txt`. Verify rename in Files. Try UTF-8 names.
4. Duplicate mount must fail. Cancelled and denied pickers must not create a mount. With two shell sessions, access concurrently; umount while a file is open must fail.
5. Force-quit then manually reopen: verify persisted mount before issuing another mount. `cd /; umount /mnt/ios`; verify mount removed and not restored after next reopen. Files must remain unchanged.
6. Test local On My iPhone first, then iCloud Drive and third-party provider separately. Permission loss must return an error, not silently point to another folder. If provider unavailable, no PASS claim.
7. Verify login profile, clipboard, bundled top, concurrent sessions and original filesystem after mount/unmount. Check Safari and lock separately; iOS background execution is not guaranteed.

Limitations: no host symlink creation, hardlinks, special files or path chmod/utime in candidate. No 1:1 iSH UI claim; the existing UI remains intact.
