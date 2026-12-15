# Terminal input and clipboard acceptance — 2026-12-15

- In unbracketed mode, multiline paste now requires explicit review. In a
  terminal app that requests bracketed paste, retain that protocol. No guessed
  shell-prompt detection or automatic delays between stdin lines.
- U+FFFC is never silently stripped. The user may explicitly remove attachment
  markers, paste exactly, or review the text in Local Script.
- Local Script is noninteractive (stdin /dev/null). Enter interactive answers
  separately at their prompt. Never put an actual token in the test.
- Clipboard writes publish the guest snapshot at close, before queued UIKit
  publication. Direct reads remain opt-in and obey iOS paste permission. No
  fallback to stale external clipboard data if the permission is denied.
- For clipboard EACCES, check foreground state, copy the intended text again,
  and use Clipboard > Read clipboard into guest. For live clipboard access,
  explicitly enable Allow direct clipboard reads and allow iOS paste permission.
  A prior cat log >/dev/clipboard overwrites the original token. Never display
  or export a secret to test clipboard access.

## Acceptance
1. Paste multiple lines including read -r at an idle shell. Cancel must send
   nothing. Paste as-is is a raw stdin operation and may consume subsequent
   lines as input; this is normal. Review in Local Script must not execute.
2. Paste text containing U+FFFC; check explicit cleanup and exact-paste paths.
3. In snapshot mode write a dummy marker to /dev/clipboard then immediately
   read it, repeat 20 times. Test after background/foreground, explicit
   snapshot import, direct opt-in and iOS permission denial. Do not bypass denial.
4. Run scripts/terminal_https_regression.py on NativeTerm and iSH, with the
   same network and installed tools. IPv6 can legitimately be unavailable.
   Compare curl, Node https, fetch, npm, pnpm, and PTY results. A failure is
   evidence for further debugging, not a diagnosis of the socket implementation.

No runtime results are claimed. The Node/npm/pnpm HTTPS failure and the reported
stty/PTY behavior have not yet been reproduced on a device; no speculative TLS
or kernel ABI patch is included. The original shell is not modified.
