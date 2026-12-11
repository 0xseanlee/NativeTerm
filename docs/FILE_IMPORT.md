# Import files

In the terminal's ellipsis menu, choose **Import files** and select one or more
files from iOS Files. The originals remain untouched. NativeTerm copies regular
files (including binary files) to /root/imports with the original name and mode
0600. Existing files are never overwritten. Failed copies are removed. The
completion alert lists paths and errors and can copy the guest paths.

The importer uses 256 KiB chunks and the guest filesystem, not the fakefs backing
directory. It does not paste commands, execute imported files, or mount folders.
iCloud/provider downloads and free disk space may limit an import.

## Manual regression on a real device
1. Save a text file and a binary ZIP to Files. Record their SHA-256 hashes.
2. Select both from Import files. Check both reported paths.
3. In the terminal run:
   ls -l /root/imports
   sha256sum /root/imports/*
4. Verify hashes and original names, then import the same files again. Expect
   an already-exists error and unchanged hashes.
5. Test a large file, zero-byte file, Unicode filename and picker cancellation.
6. Restart NativeTerm and verify imported files persist.
