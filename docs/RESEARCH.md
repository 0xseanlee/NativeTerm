# Phase 0 技術研究

查核日期為 2026-12-05（Asia/Taipei）。下列為當時公開預設分支 HEAD，時間取 Git committer。保留 [完整提交記錄](logs/phase0-upstreams.log)。候選的 README、原始碼及 CI 說明用於確認設計，實際建置與測試在下文另列。

## 候選來源、建置與角色

| 候選 | 分支及 HEAD | 建置與 iOS 證據 |
| --- | --- | --- |
| iSH | `master` [ce96e698f182](https://github.com/ish-app/ish/commit/ce96e698f1820b9d8db47e87c501ecb89119d7ce)，2026-11-07 | 專案指示先更新 submodules，再用 Xcode 跑 app，CLI 由 Meson/Ninja 建置。iOS Simulator 重試已到 Meson，但原始 script 將工作區空格當成參數分隔，退出。是使用者基準，客體 i386。見 [上游 README](https://github.com/ish-app/ish/blob/ce96e698f1820b9d8db47e87c501ecb89119d7ce/README.md)、[建置記錄](logs/phase0-ish-simulator-build.log)。 |
| ish-arm64 | `master` [5d0af765f9bd](https://github.com/xiao-zaiyi/ish-arm64/commit/5d0af765f9bd2c45d72a2a0f4159e29f2adadcd7)，2026-04-18 | Meson 的 `-Dguest_arch=arm64` 和 Xcode target 宣告 ARM64。預設分支的標準 `iSH-ARM64` target 引用未提交的 `AppARM64.xcconfig`，同時舊 deployment target 是 11.0。原樣無法在此環境建置。FFmpeg 試驗 scheme 另有用途。見 [ARM64 README](https://github.com/xiao-zaiyi/ish-arm64/blob/5d0af765f9bd2c45d72a2a0f4159e29f2adadcd7/README_arm64.md)、[建置記錄](logs/phase0-ish-arm64-simulator-build.log)。 |
| ios-linuxkit | `master` [d23ae89c0c33](https://github.com/rcarmo/ios-linuxkit/commit/d23ae89c0c3302e175879d20bbcc4136ff16021d)，2026-11-17，2.6.1 build 828 | 有 iSH-ARM64 Xcode scheme、Meson/Ninja、Linux host tests 與固定 Alpine 3.24.2 aarch64 下載。原樣 Xcode 27.0 拒絕 11.0 deployment target。提高 deployment 後，上游 `staticdefine.sh` 拆開了含空格路徑，導致 offset header 失效；缺 LLD 時還會產生空 VDSO。獨立 NativeTerm App 用傳遞 argv 的產生器和 ELF linker 解決此路徑，已透過 SDK 27.0 編譯 iOS 裝置與模擬器，模擬器實際執行。見 [上游 README](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/README.md)、[上游建置錯誤](logs/phase0-linuxkit-simulator-retry.log)、[PoC 真實輸出](logs/nativeterm-simulator-smoke.log)。 |
| a-Shell | `master` [6cbc05560dc1](https://github.com/holzschu/a-shell/commit/6cbc05560dc1670977bd779ae3383c3f510081d1)，2026-12-05 | 上游建議先抓 checksum-pinned frameworks 並建置 `a-Shell-noPython`，Xcode 27.x 需提高 deployment target。完整或 mini Python 目標需未公開的 iOS Python frameworks 等輸入，上游亦記載 simulator slices 分歧。iOS 原生工具及 Wasm 工作流程參考，未本機建成。見 [建置指南](https://github.com/holzschu/a-shell/blob/6cbc05560dc1670977bd779ae3383c3f510081d1/README.md#how-to-compile-it)。 |
| ios_system | `master` [e9b95c05eec7](https://github.com/holzschu/ios_system/commit/e9b95c05eec7bfc316a70d17cf288ddb15a63db9)，2026-11-29 | Xcode 直接建置各工具 framework，或採 SwiftPM pin 的 XCFrameworks（主要 v3.0.7）。CPython、Lua 等另有獨立 port。只讀原始碼與套件清單，作為 Native Engine 候選工具層。見 [建置和進程介面說明](https://github.com/holzschu/ios_system/blob/e9b95c05eec7bfc316a70d17cf288ddb15a63db9/README.md)、[SwiftPM manifest](https://github.com/holzschu/ios_system/blob/e9b95c05eec7bfc316a70d17cf288ddb15a63db9/Package.swift)。 |
| SwiftTerm | `main` [73aeaec57350](https://github.com/migueldeicaza/SwiftTerm/commit/73aeaec573503a3d81b56565dfc93b52cb68fa17)，2026-12-03 | SwiftPM 的 UIKit/AppKit 終端 renderer，提供 bytes 輸入輸出、畫面尺寸、選取、控制碼及鍵盤事件介面。直接用 Xcode 27.0 建置 HEAD 和 v1.21.0 遇到 host generator 路徑問題。Metal 工具已補裝，具體編譯證據見下文。見 [iOS renderer](https://github.com/migueldeicaza/SwiftTerm/tree/73aeaec573503a3d81b56565dfc93b52cb68fa17/Sources/SwiftTerm/iOS)。 |
| Blink | `raw` [66691814d05f](https://github.com/blinksh/blink/commit/66691814d05f96d8338d4cbb5d081415ac481d67)，2026-11-05 | Blink Xcode project 需 submodules、frameworks 和 Web renderer 資源，上游提供預建依賴或手動組裝方式。SSH/Mosh、SFTP 與 iOS 會話參考。部分本地命令來自 ios_system。本機未建成。見 [BUILD.md](https://github.com/blinksh/blink/blob/66691814d05f96d8338d4cbb5d081415ac481d67/BUILD.md)。 |
| UTM | `main` [3d4b8d8cb1ce](https://github.com/utmapp/UTM/commit/3d4b8d8cb1ce93a8b1a9610695c12487685f0c15)，2026-11-18 | QEMU 系統模擬。UTM SE 據上游使用 threaded interpreter，比較路徑可採 CI 的 `ios-tci` sysroot 及 Xcode app 建置；普通 JIT 路徑與本需求的預設條件不符。本機未建成。見 [SE 介紹](https://github.com/utmapp/UTM/blob/3d4b8d8cb1ce93a8b1a9610695c12487685f0c15/README.md)、[建置 CI](https://github.com/utmapp/UTM/blob/3d4b8d8cb1ce93a8b1a9610695c12487685f0c15/.github/workflows/build.yml)。 |

## 核心能力比較

| 路徑 | Syscall、程序、訊號與 PTY | rootfs、套件及檔案系統 | 加速與資源證據 |
| --- | --- | --- | --- |
| 原版 iSH | i386 user-mode 指令解譯與 syscall 轉譯。程式碼有 fork/exec/pipe/signals 和 Linux guest TTY/PTY。 | i386 Alpine / apk，套件與 pip 受該架構發行支援約束。fakefs 用 SQLite 保存 guest metadata，另有 host-backed realfs。 | 手機比較基準。此輪無同裝置效能或 RAM 實測。 |
| ish-arm64 | 增加 AArch64 ELF、48-bit VA 和 ARM64 syscall ABI，沿用客體程序與 TTY 核心。上游有訊號和 CLI 測例。 | iOS 配方使用 Alpine 3.21 aarch64。上游報告 apk、pip 和許多工具能跑，根檔版本與架構並非完全對等。目前標準 app target 的建置缺件。 | 上游 macOS 26.4.1 arm64 host 的 3 次中位數為特定 workload。效能約 1.1–12× 的樣本可作實驗設計參考，缺少同機 iPhone 成績和可對照的整體 RAM。Native Offload 是內嵌 API，語義需逐例驗證。 |
| ios-linuxkit | 可載入相符的 AArch64 ELF/musl。表中有 `clone`、`clone3`、`execve`、`pipe2`、`rt_sigaction`，也有 `io_uring_*` 等 stub；`execveat` 指到 `sys_execve`，需依 ABI 個別驗證。Phase 0 以動態 BusyBox、管線、客體訊號 handler/返回及 guest PTY 得到實測。 | 固定來源 AArch64 Alpine 3.24.2，SQLite fakefs、realfs、procfs 和 devpts。已在模擬器實際跑 apk、pip、heredoc，以及 Lua、curl、Git、SSH 的版本命令。 | 普通 Asbestos 使用預編譯 gadgets。Linux 主機 count-32 樣本中 Python gadget 約 24,048 KiB、選擇性 AOT 約 29,820 KiB，Bun 約 77,748 / 106,000 KiB；報告範圍無 AOT break-even。iPhone 測試需重跑。 |
| UTM SE | 以完整客體 Linux kernel 提供 syscall、fork/exec/pipe/signals 與 guest PTY。可以用 AArch64 客體配置，其行為依 QEMU/TCI machine、磁碟映像及 OS。 | 完整 Alpine 客體磁碟；在客體內用 apk/pip，外部檔案整合另需主客體分享。 | SE 路徑解譯整台機器。預期另有客體 kernel、裝置模型與 VM RAM 成本，具體數值留待實測。持續有絕對 Linux kernel 語義需求時再評估備案。 |
| a-Shell／ios_system | 以 iOS 可載入的原生框架或 Wasm 執行，`ios_execv` 為程序內模擬 API。管線/stream 支援依工具，a-Shell 的 Wasm README 說明 fork 和 sockets 限制。 | iOS sandbox 路徑及授權資料夾，a-Shell 自有 `pkg`，以 CPython port 執行純 Python pip 套件。 | 簽入原生程式可省解譯成本，無 Linux syscall、客體 ELF、通用 Linux PTY 或 Linux 套件語義。原生 benchmark 待量測。 |
| SwiftTerm／Blink | SwiftTerm 渲染並轉交輸入事件；Blink 使用 SSH/Mosh 與遠端 PTY，附部分本機框架命令。 | 兩者皆無 ARM64 ELF loader 或 Linux apk 根檔整合。 | SwiftTerm 的 renderer 記憶體和延遲取決於 scrollback、字形、輸出批次。Blink 的遠端速度含網路影響。 |

系統呼叫與 ELF 判斷見 [ARM64 syscall 表](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/kernel/arch/arm64/calls.c)、[ELF exec](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/kernel/exec.c) 和 [PTY](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/fs/pty.c)。上游測量見 [ish-arm64 host benchmark](https://github.com/xiao-zaiyi/ish-arm64/blob/5d0af765f9bd2c45d72a2a0f4159e29f2adadcd7/benchmark/BENCHMARK_PERF.md)、[host 相容性報告](https://github.com/xiao-zaiyi/ish-arm64/blob/5d0af765f9bd2c45d72a2a0f4159e29f2adadcd7/benchmark/BENCHMARK_COMPAT.md) 與 [LinuxKit AOT RSS 報告](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/docs/reports/audits/AOT_RSS_OPTIM_2026-11-16.md)。

## Native Offload 與限制

ios-linuxkit 的 cooperative handler 由啟動時註冊，在既有 guest task 上接收受限 context。它保存 guest VFS root/CWD/umask，設有取消檢查點。stdio 目前僅接受有連線的 INET/INET6 TCP，且有限額，所以現階段無法透明替換日常 shell pipe、一般檔案、PTY 和剪貼簿場景。Legacy handler 涉及 host CWD 及較寬的權限面。取代產品路徑前需先個別驗證 fd、VFS、env、exit 和取消；PoC 採獨立執行機制。見 [上游 offload contract](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/docs/NATIVE_OFFLOAD.md)。

iOS 以 code signing 限制原生映像和原生 library 的執行。AArch64 Linux ELF 的格式、loader 與 ABI 皆由 guest 解譯器處理。iOS sandbox 是外部權限邊界，guest fakefs 只提供客體語義。App 與 guest 共用 process，應明確管控授權目錄、原生 egress 和憑證。裝置配對、build、簽署、安裝及啟動各自驗收。見 [Apple code signing](https://support.apple.com/guide/security/app-code-signing-process-sec7c917bf14/web)、[Apple 裝置分發](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices)、[上游安全模型](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/SECURITY.md)。

## SwiftTerm 編譯複驗

Apple Metal Toolchain 由 Xcode 27.0 的 `-downloadComponent MetalToolchain` 安裝。SwiftTerm HEAD 的 Xcode package plugin 需要可在 macOS 主機執行的 generator，直接 build 把 binary 產在 `Debug-iphonesimulator`，plugin 查找 `Debug`。先用 `xcrun --sdk macosx swiftc -parse-as-library Sources/SwiftTermBuildInfoGenerator/*.swift` 編譯到 DerivedData 的 `Build/Products/Debug/SwiftTermBuildInfoGenerator`，再跑一般 `xcodebuild -scheme SwiftTerm -sdk iphonesimulator`，可完成 ARM64 iOS Simulator 建置。需要舊版備案時，v1.13.0 也完成 simulator build。使用 UIKit renderer 時的鍵盤、Unicode、TrueColor、選取、重繪與 PTY 接線由 Phase 2 驗證。[HEAD 重試](logs/phase0-swiftterm-head-retry.log) · [舊版驗證](logs/phase0-swiftterm-v1.13-metal.log)

## SDK 與 PoC 資料

| 項目 | 本機查驗 |
| --- | --- |
| M4 iMac | Mac16,3、arm64、24 GB、macOS 26.6.2 (25G83) |
| 工具鏈 | Xcode 27.0 (27A266a)，Apple clang 21.0.0、Swift 6.4、iOS／Simulator SDK 27.0 |
| 真機 | iPhone 14 Pro（iPhone15,2），iOS 27.2 (24B119)，Developer Mode enabled，DDI service 可用 |
| 簽署 | 0 個有效 identity 和 0 個本機 provisioning profile。專案未設定 Apple 開發團隊，實際簽署建置回報需團隊。 |
| SDK 27.2 | Apple 記載由 Xcode 27.2 提供並支援 macOS 26.6 及以上。SDK 27.0 編譯出的 device binary 是 iOS Mach-O，最低 iOS 17.0。27.2 裝置的啟動實測及使用 SDK 27.2 的編譯留待簽署與工具鏈可用。 |

[環境記錄](logs/phase0-environment.log) · [Apple Xcode 27.2](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes) · [ELF 與 SDK 結果](logs/phase0-elf-and-sdk-evidence.log) · [簽署建置](logs/phase0-nativeterm-signing-check.log) · [授權清單](THIRD_PARTY.md)

## Phase 3 客體名稱與 procfs

原始 fakefs 使用 BLOB 儲存 guest path，宿主路徑卻取同一原始名稱。既有模擬器的 `O_EXCL` 對照顯示宿主將大小寫不同的名稱視為同一 inode。因此需改變宿主儲存名稱，並保留 SQLite 的客體名稱、guest inode 與連結查詢。[歷史宿主對照](logs/phase3-host-vfs-case.log) · [固定核心 fakefs](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/fs/fake.c)

BusyBox 1.37.0 的 `procps_read_smaps` 由映射 header 的起訖位址和權限得出 `VSZ` 與 `VSZRW`。`top` 以共享及私有的 clean／dirty 分類自行加總 RSS。Darwin `mincore` 提供宿主 backing 是否 resident，新版 `smaps` 對應到客體映射並報告 `Rss`。Guest page 尺寸為 4 KiB，M4 宿主回報 16 KiB。此法使用客體位址範圍與宿主分頁駐留，可驗證受控映射的大小及增量。Alpine 內建 BusyBox 的 RSS／DIRTY 欄位仍只能使用它支援的分類數值。`smaps` 映射路徑中的換行依 Linux 格式轉義。[Linux VMA header](https://github.com/torvalds/linux/blob/master/fs/proc/task_mmu.c) · [BusyBox 1.37.0 原始碼](https://busybox.net/downloads/busybox-1.37.0.tar.bz2) · [XNU mincore 旗標](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/mman.h) · [來源核對記錄](logs/phase3-procfs-source.log)
