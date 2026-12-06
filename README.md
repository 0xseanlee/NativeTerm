# NativeTerm

NativeTerm 的目標是在非越獄 iPhone 上以無 JIT 的方式本地執行 ARM64 Linux，保留互動終端、套件管理與手機工作流程。核心先驗證，再建立完整 UI。

**初版提供本地終端與腳本工作流程。** App 內的 Alpine 3.24.2 執行 ARM64 BusyBox Shell。一般終端共用一份持久 rootfs，重新啟動後可繼續使用 HOME、文件和自行安裝的套件。SwiftTerm 呈現實際 guest PTY，支援原生鍵盤、Ctrl+C、橫直切換、多工作階段、文字選取和可捲動歷史搜尋。

終端右上的「⋯」選 **Scripts & output**。用原生 **Paste** 貼入腳本，或從 **Import** 選 UTF-8 腳本，再點 **Run**。輸出可切換 stdout／stderr 並分別 **Copy** 或 **Save log**，**Cancel** 會停止腳本工作。一般終端保留合流的 PTY；需要獨立 stdout／stderr 時使用腳本頁。剪貼簿、Files 與日誌位置見 [使用方式](docs/USER_WORKFLOW.md)。

## 本機重現

在 Apple Silicon、Xcode（含 iOS SDK、iOS Simulator runtime 和 Metal Toolchain）、Python 3 和 Git 的環境下執行。首次 build 會下載固定提交的核心、libarchive 和 SwiftTerm、Alpine rootfs 及工作區建置工具。SwiftTerm 需要 Metal Toolchain 編譯套件資源，終端目前採 Core Text 渲染。專案使用 17.0 deployment target，目前實測 SDK 為 27.0。可由 [NativeTerm.xcodeproj](NativeTerm.xcodeproj/project.pbxproj) 的 NativeTerm scheme 執行，或使用下列腳本。

```sh
scripts/poc.sh simulator
# 已啟動 iOS Simulator 後安裝並打開互動終端
xcrun simctl install booted .build/poc/Build/Products/Release-iphonesimulator/NativeTerm.app
xcrun simctl launch booted org.nativeterm.poc
# 選用回歸測試
scripts/poc.sh smoke
scripts/poc.sh stability --runs 10
scripts/poc.sh sessions --runs 3
scripts/poc.sh ui
scripts/poc.sh top
# 已在指定模擬器安裝 App 時，可驗證初版日常流程
scripts/poc.sh initial
# 在隔離模擬器中從 Alpine 與 PyPI 下載測試套件，再驗證持久化
scripts/poc.sh persistence
scripts/poc.sh packages
scripts/poc.sh device
scripts/poc.sh ipa
```

可用 `SIMULATOR_ID` 指定測試腳本使用的模擬器。`smoke` 驗證逐 byte 的輸出，`stability` 驗證冷啟動、前景程序組、訊號與 PTY。`sessions` 驗證多輪與並行關閉，`ui` 透過 XCUITest 操作鍵盤、工作階段、選取、搜尋與本地 BusyBox TUI，匯出截圖與每個測試的原始 PTY 日誌。互動工作階段的原始合流 PTY 位元組保存在 App 沙盒的 `Documents/Terminals/`。核心探針的獨立 stdout、stderr 與 PTY 保存在 `Documents/Probes/`，測試腳本同步保存到 [專案日誌](docs/logs/)。

一般互動終端的 `top` 來自 NativeTerm 的唯讀工具目錄 `/.nativeterm-tools`，`command -v top` 可查到其位置。普通畫面由 Alpine BusyBox 的單次採樣提供。按 `s` 進入記憶體模式，按 `n` 切回，按 `q` 退出。進階 RSS 來自 `smaps`，SHR、DIRTY 與 PSS 顯示 `N/A`。用 `/bin/busybox top` 可取得 Alpine 原版互動及其選項。用 `scripts/poc.sh top` 重現驗收。

`persistence` 透過一般終端 UI 驗證首次開機、套件安裝、跨工作階段與重啟後的資料，用不同 App 程序記錄客體 syscall 並以 loopback 連線校驗記錄。一般 rootfs 存於 App 的 Application Support 下 `NativeTerm/Alpine-case-v1`，測試在 `NativeTerm/UITests/<UUID>/Alpine-case-v1` 建立獨立 rootfs。`persistence` 也核對客體大小寫、兩組受控 `smaps` 映射與重啟後的 inode。用 `scripts/poc.sh migration <隔離測試的舊版 Alpine 路徑>` 可驗證遷移成功與拒絕兩種案例。請使用歷史 Phase 3 XCTest 產生的合成資料。`packages` 保留舊版的暫存探針入口。[實測範圍](docs/PROGRESS.md)

`device` 產出 Release iOS arm64 app，`ipa` 打包為 `.build/NativeTerm-unsigned.ipa`。本機 Apple Development identity 和 provisioning profile 尚未可用。取得簽署後，在 Xcode 的 Signing & Capabilities 選擇適用團隊和 bundle ID，選已配對 iPhone 執行，或用 Archive → Distribute App → Debugging/Release Testing 匯出適合該裝置的簽署 IPA。真機安裝及啟動以 iPhone 14 Pro 的 iOS 27.2 為驗收標準。[Apple 裝置分發文件](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices)

這一輪的本機初版工件為 `.build/NativeTerm-initial-unsigned.ipa`。簽署前核對檔案的 SHA-256 `899bbf22d069485302193c57099ed205cc5c289e17ad720cdede7cda16017ec1`。[完整建置和封裝日誌](docs/logs/initial-device.lYqSW6/run.log)

## 專案資料

[進度與實測](docs/PROGRESS.md) · [八個候選研究](docs/RESEARCH.md) · [產品需求](docs/REQUIREMENTS.md) · [架構](docs/ARCHITECTURE.md) · [決策](docs/DECISIONS.md) · [驗收與效能](docs/BENCHMARKS.md) · [已知問題](docs/KNOWN_ISSUES.md) · [第三方授權](docs/THIRD_PARTY.md)
