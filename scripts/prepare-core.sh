#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$root/.build"
source_dir="$work/dependencies/ios-linuxkit"
revision=d23ae89c0c3302e175879d20bbcc4136ff16021d
rootfs_sha=9bf70a7f18ea44094cbb5f70c58f9af129c8214745743db0e68e5502cc2ce773
rootfs="$work/assets/alpine-3.24.2-aarch64.tar.gz"
tools_dir="$work/host-tools"
sdk="${PLATFORM_NAME:?Set PLATFORM_NAME to iphoneos or iphonesimulator}"
minimum="${IPHONEOS_DEPLOYMENT_TARGET:-17.0}"
build="${CONFIGURATION_BUILD_DIR:?Set CONFIGURATION_BUILD_DIR}/NativeTermCore"
case "$sdk" in
    iphoneos) triple="arm64-apple-ios$minimum" ;;
    iphonesimulator) triple="arm64-apple-ios$minimum-simulator" ;;
    *) printf 'Unsupported SDK %s\n' "$sdk" >&2; exit 2 ;;
esac

mkdir -p "$work/dependencies" "$work/assets" "$build"
if [[ ! -x "$tools_dir/bin/meson" || ! -x "$tools_dir/bin/ninja" ||
      ! -x "$tools_dir/bin/python" ]] ||
    ! "$tools_dir/bin/python" -c 'import ziglang' 2>/dev/null; then
    "${Python3_ROOT_DIR:+$Python3_ROOT_DIR/bin/}python3" -m venv "$tools_dir"
    "$tools_dir/bin/python" -m pip install --upgrade pip
    "$tools_dir/bin/python" -m pip install meson==1.12.1 ninja==1.13.2 ziglang==0.15.2
fi
cat > "$tools_dir/bin/ld.lld" <<'WRAPPER'
#!/bin/sh
exec "$(dirname "$0")/python" -m ziglang ld.lld "$@"
WRAPPER
chmod +x "$tools_dir/bin/ld.lld"
export PATH="$tools_dir/bin:$PATH"

if [[ ! -d "$source_dir/.git" ]]; then
    git -c credential.helper= init -q "$source_dir"
    git -C "$source_dir" remote add origin https://github.com/rcarmo/ios-linuxkit.git
fi
if ! git -C "$source_dir" cat-file -e "$revision^{commit}" 2>/dev/null; then
    git -C "$source_dir" -c credential.helper= fetch --depth 1 origin "$revision"
fi
if [[ "$(git -C "$source_dir" rev-parse --verify HEAD 2>/dev/null || true)" != "$revision" ]]; then
    git -C "$source_dir" checkout --detach "$revision"
fi
git -C "$source_dir" -c credential.helper= submodule update --init --depth 1 deps/libarchive

for core_patch in "$root"/patches/ios-linuxkit-*.patch; do
    if ! git -C "$source_dir" apply --reverse --check "$core_patch" 2>/dev/null; then
        git -C "$source_dir" apply "$core_patch"
    fi
done

# Preserve the upstream include and Meson API while passing all paths as argv.
cp "$root/scripts/staticdefine.py" "$source_dir/tools/nativeterm-staticdefine.py"
cat > "$source_dir/tools/staticdefine.sh" <<'WRAPPER'
#!/bin/bash
set -eu
directory="$(dirname "$0")"
exec python3 "$directory/nativeterm-staticdefine.py" "$@" "$directory/staticdefine.h"
WRAPPER

if [[ ! -s "$rootfs" ]]; then
    temporary="$(mktemp "$work/assets/root.XXXXXX")"
    trap 'rm -f "$temporary"' EXIT
    curl -fL --retry 2 --max-time 120 \
        https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/aarch64/alpine-minirootfs-3.24.2-aarch64.tar.gz \
        -o "$temporary"
    [[ "$(shasum -a 256 "$temporary" | cut -d ' ' -f 1)" == "$rootfs_sha" ]]
    mv "$temporary" "$rootfs"
    trap - EXIT
fi
[[ "$(shasum -a 256 "$rootfs" | cut -d ' ' -f 1)" == "$rootfs_sha" ]]
cp "$rootfs" "$build/root.tar.gz"

sdk_dir="$(xcrun --sdk "$sdk" --show-sdk-path)"
clang="$(xcrun --sdk "$sdk" --find clang)"
ar="$(xcrun --sdk "$sdk" --find ar)"
export NATIVETERM_CC="$clang" NATIVETERM_AR="$ar" NATIVETERM_TARGET="$triple" NATIVETERM_SDK_DIR="$sdk_dir"
# Meson must not inherit Xcode's implicit host flags during its native probes.
unset SDKROOT IPHONEOS_DEPLOYMENT_TARGET CC CFLAGS CPPFLAGS LDFLAGS
python3 - "$build/cross.ini" <<'PY'
import os
from pathlib import Path
import sys

flags = ['-target', os.environ['NATIVETERM_TARGET'], '-isysroot', os.environ['NATIVETERM_SDK_DIR']]
Path(sys.argv[1]).write_text(f"""[binaries]
c = {os.environ['NATIVETERM_CC']!r}
ar = {os.environ['NATIVETERM_AR']!r}

[host_machine]
system = 'darwin'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'

[built-in options]
c_args = {flags!r}
c_link_args = {flags!r}

[properties]
needs_exe_wrapper = true
""")
PY

if [[ ! -e "$build/meson/build.ninja" ]] ||
   ! cmp -s "$build/cross.ini" "$build/active-cross.ini"; then
    setup=(setup)
    [[ ! -e "$build/meson/meson-private/coredata.dat" ]] || setup+=(--wipe)
    meson "${setup[@]}" --cross-file "$build/cross.ini" \
        --buildtype=release -Dguest_arch=arm64 -Djit=false -Djit_emit=false \
        -Dlog_handler=nslog "$build/meson" "$source_dir"
    cp "$build/cross.ini" "$build/active-cross.ini"
fi
ninja -C "$build/meson" libish.a libish_emu.a libfakefs.a
# Signals require the ARM64 rt_sigreturn trampoline, so reject an empty stub.
test -s "$build/meson/vdso/arm64/libvdso.so.elf"

archive="$source_dir/deps/libarchive/libarchive"
# Build the upstream Xcode static archive with SDK-matching object files.
# Isolate nested Xcode products from the calling app's Xcode build.
env -u CONFIGURATION_BUILD_DIR -u BUILD_DIR -u BUILT_PRODUCTS_DIR -u TARGET_BUILD_DIR \
    -u OBJROOT -u SYMROOT -u SRCROOT -u PROJECT_DIR -u EFFECTIVE_PLATFORM_NAME \
    -u OTHER_CFLAGS -u OTHER_CPLUSPLUSFLAGS -u OTHER_LDFLAGS \
    xcodebuild -project "$source_dir/deps/libarchive.xcodeproj" -target libarchive \
    -configuration Release -sdk "$sdk" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
    IPHONEOS_DEPLOYMENT_TARGET="$minimum" CONFIGURATION_BUILD_DIR="$build" \
    OBJROOT="$build/archive-objects" build
"$clang" -target "$triple" -isysroot "$sdk_dir" -std=gnu11 -O2 \
    -I "$source_dir" -I "$archive" -c "$source_dir/tools/fakefs.c" -o "$build/fakefs-import.o"
