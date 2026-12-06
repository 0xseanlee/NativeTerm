# 第三方授權與對應來源

## 此 PoC 使用的元件

| 元件 | 授權與來源 |
| --- | --- |
| ios-linuxkit、iSH Asbestos 與 fakefs | 源碼固定於 `d23ae89c0c3302e175879d20bbcc4136ff16021d`。上游聲明 GPLv3 與 `LICENSE.IOS`，列出的貢獻另授 GPLv2。PoC 應用、宿主建置修補、[procfs poll](../patches/ios-linuxkit-proc-poll.patch)、[session 清理](../patches/ios-linuxkit-session-reap.patch)、[fakefs 客體檔名](../patches/ios-linuxkit-fakefs-case.patch) 和 [客體 smaps](../patches/ios-linuxkit-proc-smaps.patch) 以 GPL-3.0-only 維護。保留 GNU GPL 與上游聲明，對照 [LICENSE.md](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/LICENSE.md) 和 [LICENSE.IOS](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/LICENSE.IOS)。 |
| SwiftTerm | Phase 2 App 以 SwiftPM 使用 v1.13.0 的 revision `8e7a1e154f470e19c709a00a8768df348ba5fc43`。MIT 通知併入 App 的 [SwiftTerm-LICENSE.txt](../App/SwiftTerm-LICENSE.txt)，以該版本的 [上游授權](https://github.com/migueldeicaza/SwiftTerm/blob/8e7a1e154f470e19c709a00a8768df348ba5fc43/LICENSE) 為準。 |
| libarchive | 固定 submodule `fc6563f5130d8a7ee1fc27c0e55baef35119f26c`，透過 LinuxKit 提供的 Xcode target 建立靜態庫。多數 BSD 2-clause，含 BSD 3-clause、public-domain 和個別例外，以檔頭為準。保留 [COPYING](https://github.com/libarchive/libarchive/blob/fc6563f5130d8a7ee1fc27c0e55baef35119f26c/COPYING) 和相符的 notices。 |
| Alpine 3.24.2 | 架構 aarch64，SHA-256 `9bf70a7f18ea44094cbb5f70c58f9af129c8214745743db0e68e5502cc2ce773`。套件及版本見下方，APK metadata 中的 SPDX/聲明是盤點入口。保留 Alpine 與個別套件的 notices，核對各 GPL package 的對應源碼、Alpine 構建修補及版本。見 [Alpine 發行檔](https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/aarch64/)、[aports](https://gitlab.alpinelinux.org/alpine/aports)。 |
| Meson、Ninja、Zig/LLD | 工作區宿主建置工具。Meson Apache-2.0、Ninja Apache-2.0、Zig MIT，所使用的 LLD 為 Apache-2.0 WITH LLVM-exception。有各自的來源與 notices，建置工具不包含在 IPA。見 [Meson](https://github.com/mesonbuild/meson)、[Ninja](https://github.com/ninja-build/ninja)、[Zig](https://github.com/ziglang/zig)、[LLVM](https://github.com/llvm/llvm-project/blob/main/llvm/LICENSE.TXT)。 |
| iOS system libraries | UIKit、Foundation、SQLite、CommonCrypto 的 SHA-256、zlib、bz2、iconv、resolver 由所選 iOS SDK 連結並由作業系統提供。 |

## 查核過的其他元件

| 專案 | 授權和派生注意事項 |
| --- | --- |
| 原版 iSH／ish-arm64 | 同 iSH 家族的 GPLv3 與有限 GPLv2 雙授權，外加 `LICENSE.IOS`。見 [iSH](https://github.com/ish-app/ish/blob/ce96e698f1820b9d8db47e87c501ecb89119d7ce/LICENSE.md)、[ish-arm64](https://github.com/xiao-zaiyi/ish-arm64/blob/5d0af765f9bd2c45d72a2a0f4159e29f2adadcd7/LICENSE.md)。 |
| a-Shell／ios_system | 專案 BSD-3-Clause，內含外部 frameworks 須核對各自授權，包含 GPL 的 TeX 類工具及各原生移植。見 [a-Shell](https://github.com/holzschu/a-shell/blob/6cbc05560dc1670977bd779ae3383c3f510081d1/LICENSE)、[ios_system](https://github.com/holzschu/ios_system/blob/e9b95c05eec7bfc316a70d17cf288ddb15a63db9/LICENSE)。 |
| Blink | GPLv3，另含 SSH/Mosh、OpenSSL、Protobuf 等相依。見 [COPYING](https://github.com/blinksh/blink/blob/66691814d05f96d8338d4cbb5d081415ac481d67/COPYING)。 |
| UTM | 前端 Apache-2.0，含 QEMU、(L)GPL 組件與靜態 GStreamer plugins，移植或散布要逐件處理。見 [UTM 授權說明](https://github.com/utmapp/UTM/blob/3d4b8d8cb1ce93a8b1a9610695c12487685f0c15/README.md#license)。 |

此本機 IPA 是簽署前工件。若提供他人，須隨二進位準備 GPL 相應版本的完整 Corresponding Source、建置腳本與修補，以及法律適用時的 Installation Information。確認 iSH 的 iOS 額外條款涵蓋範圍、各元件 notices 和分發條款後再散布。見 [GNU GPL v3](https://www.gnu.org/licenses/gpl-3.0.en.html)。

## Alpine 內建套件

資料取自固定 tarball 的 `/lib/apk/db/installed`，列出 package、版本及 license 欄位。選用測試下載的 apk/pip 套件在模擬器暫存 rootfs，未併入這份 IPA。

| 套件 | 版本 | APK license 欄位 |
| --- | --- | --- |
| `alpine-baselayout` | `3.7.2-r1` | `GPL-2.0-only` |
| `alpine-baselayout-data` | `3.7.2-r1` | `GPL-2.0-only` |
| `alpine-keys` | `2.6-r0` | `MIT` |
| `alpine-release` | `3.24.2-r0` | `MIT` |
| `apk-tools` | `3.0.8-r0` | `GPL-2.0-only` |
| `busybox` | `1.37.0-r31` | `GPL-2.0-only` |
| `busybox-binsh` | `1.37.0-r31` | `GPL-2.0-only` |
| `ca-certificates-bundle` | `20260909-r0` | `MPL-2.0 AND MIT` |
| `libapk` | `3.0.8-r0` | `GPL-2.0-only` |
| `libcrypto3` | `3.5.8-r0` | `Apache-2.0` |
| `libssl3` | `3.5.8-r0` | `Apache-2.0` |
| `musl` | `1.2.6-r2` | `MIT` |
| `musl-utils` | `1.2.6-r2` | `MIT AND BSD-2-Clause AND GPL-2.0-or-later` |
| `scanelf` | `1.3.9-r1` | `GPL-2.0-only` |
| `ssl_client` | `1.37.0-r31` | `GPL-2.0-only` |
| `zlib` | `1.3.2-r0` | `Zlib` |


## Build 12 原版 iSH UI 元件

`App/ISHUI/` 內 BarButton 與 ArrowBarButton 為 Theodore Dubois (2018) 原始碼；`App/Assets.xcassets/Paste.imageset` 與 `Hide Keyboard.imageset` 取自 [iSH 固定版本 2ff21d88b3967650aec9a5d5425142340bb43886](https://github.com/ish-app/ish/tree/2ff21d88b3967650aec9a5d5425142340bb43886/app)。保留上游檔頭、GPLv3 及適用的 LICENSE.IOS。NativeTerm 使用既有 GPL-3.0-only 授權；Swift 介面接合層為 NativeTerm 修改。
