# 開發進度

## Build 11 候選：iOS Files 掛載（尚未建置或真機驗收）

新增 `App/IOSMount.inc`，沿用 iSH 的資料夾選擇與 security-scoped bookmark 設計，以固定 ARM64 核心的 `fs_register`/`realfs` 接入 `mount -t ios . /mnt/ios`。取消選擇回傳錯誤；重啟恢復成功掛載的 bookmark，umount 清除。限制 host symlink 跟隨及特殊檔案操作；一般讀寫、目錄、刪除、改名路徑已接入。提供者協調只涵蓋開啟與路徑操作，iCloud 等遠端提供者仍需實測。核心修補移除可能跨 umount 失效的 thread-local mount cache，並初始化空 mount options。尚未在 Xcode 編譯或真機驗收，不得視為已完成。iSH 1:1 UI 移植、背景及定位回歸另待實作與驗證。參考 iSH `app/iOSFS.m`（Noah Peeters，2019），固定來源 `2ff21d88b3967650aec9a5d5425142340bb43886`。

## 2026-12-06 · /dev/location 背景定位裝置（原始碼待實機驗證）

加入 CoreLocation-backed guest character device `/dev/location`（major 240, minor 1）。只有客體明確開啟唯讀裝置時才請求定位權限並啟動 CLLocationManager；最後一個 fd 關閉時停止更新。每次取得新定位才回傳一行 `+latitude,+longitude`，讀取會等待下一次更新，客體不會自動將座標寫入日誌。App 選單提供操作與停止指示。Info.plist 宣告 Always/When-In-Use 用途與 location 背景模式，連結 CoreLocation。此修改不保證永久背景執行，iOS 可暫停或終止 App。尚未在 Xcode 與實機驗證；需檢查定位提示、拒絕授權時返回、Ctrl+C 停止及 Safari 跨 App localhost 傳輸。


## 2026-12-06 · 四鍵快捷列發布

快捷列前四鍵為 Tab、Ctrl、Esc、方向鍵，方向鍵支援選單與滑動。模擬器已核對四鍵順序、Ctrl 修飾、Tab、Esc、選單向上和手勢向右的實際 PTY 位元組。完整快捷鍵回歸另跑，實機未測。arm64 iOS 未簽建置通過，原下載連結已更新並以匿名下載核對 SHA-256 `3cc4e98bc09efe537c8972fda4113c4f18077ee77d676a4d3f015cb74b9c8076`，同時保留前版與各自源碼。[鍵入驗收](logs/four-keys.YPfzSc/run.log) · [最新版回歸](logs/four-keys.ZSmcGn/run.log) · [裝置建置](logs/four-keys-device.dtg1Ge/run.log)

## 2026-12-06 · 緊湊介面 IPA 更新

未簽署 iOS arm64 Build 通過。緊湊版 IPA 與對應源碼已發布，舊版以 `NativeTerm-original-ui-unsigned.ipa` 保留。未登入重新下載原有連結，驗得新版 SHA-256 `721204c4885923c6ab7a007aa62e6fe9343f382aa230b973837048565c82cf32`。實機仍待驗證。[建置日誌](logs/compact-device.exhBgJ/run.log) · [IPA](https://github.com/0xseanlee/sideload/releases/download/nativeterm-v0.1.0-r1/NativeTerm-initial-unsigned.ipa)

## 2026-12-06 · 純黑終端與緊湊版面

依附圖將終端設為純黑底，預設使用 12 pt 中等字重的系統等寬字型，保留使用者已儲存的字級。左右內容間距為 5 pt，上下工具列為 40 pt，鍵盤快捷列為 34 pt。採用使用者提供的圖作為 AppIcon。iSH 對照圖為介面示意。此輪只修改 UIKit 介面與圖示。[測試日誌](logs/compact-ui.1wF5Fn/run.log)

PASS：iPhone 14 Pro 模擬器的 `testLocalShellControls` 通過，直向鍵盤可見 22 列，橫向可見 5 列。AppIcon 已編譯並列入 app bundle。NOT TESTED：實機；未封裝新 IPA。[直向截圖](logs/compact-ui.1wF5Fn/screenshots/C95F2602-AF8A-42F3-B911-2604CBE92499.png)

## 2026-12-06 · 終端 UI 微調

檢視使用者提供的 iSH App 套件後，以 NativeTerm 現有 SwiftTerm 介面實作。快捷列採等寬字型、內距、較柔和的背景與明確的 Ctrl／Alt 啟用色，工具列統一圖示大小和筆畫。PTY 輸出照常傳給 SwiftTerm，工具列只在工作階段狀態改變時重整。未引入附件的程式碼或資產。未量測效能差異。[模擬器測試日誌](logs/ui-polish.IyJtbT/run.log)

PASS：Xcode 27.0、iPhone 14 Pro 模擬器 iOS 27.0，`testLocalShellControls` 1/1。本地 shell、Ctrl+C 退出 130、PTY 尺寸 `19×43 → 4×82 → 19×82`、游標與工作階段切換通過。NOT TESTED：實機與效能。此版未封裝 IPA。[直向鍵盤](logs/ui-polish.IyJtbT/screenshots/71A004FA-DDAC-4CCD-9844-2A599CFC6762.png) · [橫向鍵盤](logs/ui-polish.IyJtbT/screenshots/8D065A1A-A3A5-47B9-9662-BF9BC7E81213.png)

## 2026-12-06 · NativeTerm 0.1.0-r1 發布

經使用者授權，在 `0xseanlee/sideload` 以公開預發版發布初版 iOS arm64 IPA 和對應原始碼。對應源碼含 NativeTerm 建置檔、修補、固定上游提交及從 IPA 套件資料庫核對的 Alpine 套件來源。GitHub 回報兩個附件的 SHA-256 與本機一致，並以未登入的下載再次驗證 IPA 雜湊。實機與 PiSideload 遠端安裝尚待驗收。[發布頁](https://github.com/0xseanlee/sideload/releases/tag/nativeterm-v0.1.0-r1)

## 2026-12-06 · 可用初版日常流程切片

從 Phase 4 保留直橫向終端、PTY 與控制鍵。新增原生腳本編輯器，經明確貼上或 Files 選擇後才執行；獨立工作將 stdout／stderr 寫入不同檔案，取消使用客體工作階段清理。新增前景文字剪貼簿裝置及明確的剪貼簿讀取動作。首輪在 iPhone 14 Pro 模擬器測試 1 MiB 繁中 heredoc、SHA-256、分流、取消與 Files。[首輪測試](logs/initial-workflow.yCYYoD/run.log)

原生 `UIPasteControl` 已通過貼入 1 MiB。首輪腳本因重複建立客體 session 而無法啟動，`construct_task` 已包含該步驟。移除重複呼叫後，合成腳本在 Alpine 回報 1,048,576 bytes 和預期 SHA-256，兩個輸出檔分開。剪貼簿來回與取消後的輸出斷言已通過。該輪 XCTest 的剩餘失敗是 Files 匯出選擇器未找到 `Save`。同期本地 Shell／Ctrl+C／PTY 尺寸回歸通過。[初次啟動腳本失敗](logs/initial-workflow.4iFfvE/run.log) · [修正後日誌](logs/initial-workflow.alRp4h/run.log) · [客體 stdout](logs/initial-workflow.alRp4h/guest/EF009B5F-3922-48DF-BAB4-47896CEF8E03/745D2682-E01A-4AB9-BA7E-0D6026DCD9F0/FD4C6903-EF01-46FB-8DB8-ACAE7899D445/stdout.log)

後續截圖確認 Files 使用繁中「儲存」，改以系統控制項識別碼操作。「我的 iPhone」匯出及匯回內容逐字比對已通過。同輪也驗證客體將繁中與換行寫入 `/dev/clipboard` 後，系統 Paste 能送入相同文字。[繁中 Files 畫面](logs/initial-workflow.9KXfIp/files-picker-observed.png) · [通過工作流程](logs/initial-workflow.cgntRF/run.log)

| 驗收 | 狀態 | 證據與範圍 |
| --- | --- | --- |
| 初版工作流程和本地 Shell | PASS | Xcode 27.0（27A266a）、iPhone 14 Pro 模擬器 iOS 27.0、ARM64 Release，兩個 XCTest 均通過。原生鍵盤、Ctrl+C 後 `$?=130`、多工作階段及游標 `4,1` 可視。鍵盤直向、橫向、橫向隱藏依序量得 PTY `19×43 → 4×82 → 19×82`。[XCTest 摘要](logs/initial-workflow.cgntRF/summary.json) · [Ctrl+C 畫面](logs/initial-workflow.cgntRF/screenshots/D6C58ECF-5B2A-42B6-9D04-8CE7D3567C0B.png) |
| 1 MiB UTF-8 與 heredoc | PASS | UUID 依測試隔離，合成資料預置到模擬器的系統剪貼簿，XCTest 點原生 Paste，再點 Run。本地 Shell 回報 1,048,576 bytes、退出 0，SHA-256 `b1a01271137b305d4e288da51a11ffca1639773b588e4f9ccfad6f165411e76d`。[畫面](logs/initial-workflow.cgntRF/screenshots/E112C22F-5BEC-4E5A-B928-768F327EE17C.png) · [原始日誌稽核](logs/initial-workflow.cgntRF/audit.log) |
| 複製 stderr、客體剪貼簿與中斷後輸出 | PASS | 複製 stderr 後，客體 `cat /dev/clipboard` 讀回相同繁中。客體寫入另一份含繁中的多行腳本後，正式 Paste 控制項匯入。長工作執行時讀到 stderr，點 Cancel 後狀態 137，兩個原始檔各含自己的中斷前資料。[客體日誌](logs/initial-workflow.cgntRF/guest/) · [保留輸出畫面](logs/initial-workflow.cgntRF/screenshots/B61BA2C5-B943-4FFF-8B59-8E28EDE61D66.png) |
| Files 本機匯出與匯入 | PASS | 系統選擇器儲存合成 UTF-8 `.sh` 副本至「我的 iPhone」，再選擇匯入，核對位元組數和編輯器文字。資料夾授權、掛載與日誌匯出分項尚未驗收。[匯出畫面](logs/initial-workflow.cgntRF/screenshots/72D0F214-4B64-4ECD-A7AD-C99F91702D5C.png) · [匯入畫面](logs/initial-workflow.cgntRF/screenshots/A78715AA-DEDE-4446-9F5D-C66819F19A5E.png) |
| 核心煙霧 | PASS | 同一模擬器冷啟動 1 次，5/5。真 ARM64 shell、UTF-8、獨立管線位元組、Signal、PTY、Ctrl+C 和客體異常退出後重開通過。核心沿用 `d23ae89c0c3302e175879d20bbcc4136ff16021d`。[結果](logs/phase1-stability.xeQfue/summary.json) · [完整日誌](logs/phase1-stability.xeQfue/run.log) |
| iOS arm64 裝置版與未簽署 IPA | PASS | `CODE_SIGNING_ALLOWED=NO` 的名義裝置 Release 建置通過，Mach-O 平台 `IOS`、SDK 27.0、minos 17.0，未含簽章或 profile。核心設定 `guest_arch=arm64`、`jit=false`、`jit_emit=false`，IPA ZIP 完整性通過。工件 `.build/NativeTerm-initial-unsigned.ipa` 共 5,134,344 bytes，SHA-256 `899bbf22d069485302193c57099ed205cc5c289e17ad720cdede7cda16017ec1`。[建置與封裝](logs/initial-device.lYqSW6/run.log) |
| 完整 Phase 4／5 矩陣 | NOT TESTED | 本輪未重跑 SE、iPad、實體鍵盤、Ctrl+Z 快捷鍵完整驗收、真機跨 App 貼上、4 KiB／64 KiB／256 KiB 分項、背景或長時間壓力。編輯器進階功能、Files bookmark 與重開後的日誌清單仍待開發。 |
| iPhone 14 Pro／iOS 27.2 真機側載 | BLOCKED | 仍缺有效的 Apple 簽署與 provisioning profile。 |

重現初版使用 `SIMULATOR_ID=01A7B04A-6EEA-4F0C-A359-FB2B65896B93 scripts/poc.sh initial`。煙霧測試使用同一 `SIMULATOR_ID` 搭配 `scripts/poc.sh stability --runs 1`。

本輪交付到初版審查。移除測試啟動參數後，一般入口在指定模擬器顯示 `linux:/#` 並保留 App 開啟。下一步為取得獲准的裝置簽署後複驗 iOS 27.2，並依需求補齊尚未驗證的手機與工作流程項目。[一般啟動畫面](logs/initial-workflow.cgntRF/normal-launch.png)

## 2026-12-06 · Phase 4 手機介面切片

沿用 SwiftTerm 與既有 ARM64 PTY。切片處理單列頂部工具、可收合底部控制列、可捲動的原生鍵盤快捷列、字級操作與語系輸入。下一步以 iPhone 14 Pro、iPhone SE 3 模擬器重跑直橫向操作、客體控制碼、搜尋、選取與 ANSI／繁中，保存原始 PTY、尺寸和截圖。實體鍵盤目前為 NOT TESTED，iPhone 14 Pro／iOS 27.2 真機側載仍為 BLOCKED。

已接線頂部工作階段、加號與更多選單，底列可收合且鍵盤和中斷按鈕仍可使用。SwiftTerm 的原生輸入接上橫向快捷列和一次性 Ctrl／Alt，符號偏好與新工作階段預設字級保存到 UserDefaults。雙指縮放在 SIGWINCH／PTY 尺寸鏈路驗證中。iPhone 14 Pro 首次驗收已進入 XCTest，待查原始結果、補正失敗與重跑小螢幕。[實作](../App/TerminalViewController.swift) · [首輪日誌](logs/phase4-phone.dMDkRV/run.log)


## 2026-12-06 · Phase 3 預設 top 記憶體收尾

- 預設 `top` 從唯讀的 `/.nativeterm-tools` 執行。普通模式採 Alpine BusyBox 的單次快照，進階模式逐程序讀 `/proc/<pid>/smaps`。VSZ 和 VSZRW 取自映射大小和可寫權限。所有區段有有效的 Rss 才顯示加總。SHR、DIRTY、PSS 顯示 `N/A`。Alpine 原版用 `/bin/busybox top` 執行。[工具原始碼](../App/GuestTools/top) · [決策 D14](DECISIONS.md)
- 先評估 BusyBox 1.37.0 小修補。Zig 0.15.2 的靜態和動態 ARM64 ELF 均能建置及載入，兩者在客體啟動後皆以 139 結束。修補、原始追蹤與結果已封存，App 內的預設工具改用 Alpine 隨附的 BusyBox。[原型修補](logs/phase3-top-source-review.jrB10m/busybox-nativeterm-top.patch) · [靜態結果](logs/phase3-top-ui.TeaTVL/run.log) · [動態結果](logs/phase3-top-ui.iA4I6J/run.log)

| 驗收 | 狀態 | 實際結果 |
| --- | --- | --- |
| 預設 `top` 的 RSS，SHR／DIRTY／PSS | PASS | iPhone 14 Pro Simulator、iOS 27.0。客體 PID 12 實際填寫 6 MiB 以上資料，`/proc/<pid>/smaps` 的 Rss 加總從 1,408 增至 8,872 KiB。畫面中的同一 PID 顯示 8,872，三個不可用欄位均為 `N/A`。原始 PTY 的兩次畫面列與獨立 guest 讀值吻合。[XCTest](logs/phase3-top-ui.vDV82u/run.log) · [畫面](logs/phase3-top-ui.vDV82u/screenshots/2A0E9B9F-0CA7-4F72-A59F-5F911471CDC6.png) · [PTY 稽核](logs/phase3-top-live-audit.G8MWnZ/audit.log) |
| 批次啟動、普通到進階、TTY 與套件 | PASS | 預設 `top` 批次啟動退出 0。普通畫面按 `s` 進入進階，按 `n` 返回，再進進階後按 `q` 退出 0，終端模式恢復，測試程序結束。寫入獨立掛載點被拒，`/bin/busybox` 和 `/lib/apk/db/installed` 的 SHA-256 驗證通過，Alpine 原版可啟動。[結果](logs/phase3-top-ui.vDV82u/run.log) · [原始驗證摘要](logs/phase3-top-live-audit.G8MWnZ/audit.log) |
| 受影響 UI 與核心煙霧 | PASS | iPhone 18 Pro Simulator 的 UI 測試 4/4。三次獨立冷啟動 15/15，涵蓋 ARM64 Shell、UTF-8、stdout／stderr、前景程序組、Ctrl+C、SIGWINCH 和異常結束後重開。[UI](logs/phase2-ui.5ulFDM/summary.json) · [核心](logs/phase1-stability.hpu5G9/summary.json) · [完整日誌](logs/phase3-top-final-regression.FNY3QF/run.log) |
| Alpine 原版進階 `top` | FAIL（原版限制） | 上游 applet 仍以缺少的 SHR／DIRTY 分類推算 RSS。NativeTerm 預設 `top` 的 RSS 取自客體 `/proc/<pid>/smaps`。 |
| iPhone 14 Pro／iOS 27.2 實機簽署與側載 | BLOCKED | 既有 Apple 簽署阻礙尚在。 |
| 本輪實體鍵盤與長時間資源採樣 | NOT TESTED | 本輪只驗證預設 `top` 的客體統計、互動及受影響回歸。 |

重現使用 `SIMULATOR_ID=<UDID> scripts/poc.sh top`。測試以本地 BusyBox awk 程序填寫並保留可核對的記憶體。此輪停在 Phase 3 審查點。


## 2026-12-06 · Phase 3 客體檔名、遷移與 smaps

Phase 3 延續固定的 ios-linuxkit `d23ae89c0c3302e175879d20bbcc4136ff16021d`、Alpine 3.24.2 和 SwiftTerm。M4 iMac 上使用 Xcode 27.0（27A266a）、iOS 27.0 SDK／模擬器 runtime（24A434）、ARM64 Release。以乾淨上游索引核對修補可重套，Meson 設定為 `guest_arch=arm64`、`jit=false`、`jit_emit=false`。沿用歷史檔案盤點及原始記錄。[最終修補及宿主對照](logs/phase3-final-source.VUPn99/audit.log) · [建置設定稽核](logs/phase3-reproducibility.bFnadV/audit.log)

前一輪以宿主原名存放檔案，遇到 APFS 的大小寫收合。此輪保留 SQLite 裡的客體名稱和 inode，讓宿主使用小寫 ASCII 和帶前綴的 SHA-256 鍵。原版 `Alpine` 保留，同層暫存先完成資料與 WAL 恢復和目錄核對，再發佈 `Alpine-case-v1`。保留跨重啟的 HOME、套件及檔案語義。客體 `smaps` 從頁表、lazy reservation 與 Darwin backing residency 取得可核對的統計。[D12／D13](DECISIONS.md) · [架構](ARCHITECTURE.md) · [宿主對照](logs/phase3-host-vfs-case.log)

| 驗收 | 狀態 | 實際結果 |
| --- | --- | --- |
| 大小寫、精確查找和重啟 | PASS | 同目錄以排他建立 `CaseProbe`／`caseprobe`，兩者內容、inode 各異。錯誤拼法讀不到。純大小寫 rename、同 inode hardlink rename、已開啟目錄 rename、Unicode 組合字及 255-byte 客體名稱通過。重啟比對 inode、連結與內容。同一宿主 volume 的原名排他建立仍回傳 `EEXIST`。[宿主對照](logs/phase3-final-source.VUPn99/audit.log) |
| 舊版遷移與錯誤保留 | PASS | 從前一輪的合成 Alpine 複製兩份隔離測試資料。成功組保留套件、文件、guest inode 及硬連結，重啟後仍可取用兩種大小寫。故障組有舊 SQLite 別名，App 拒絕發佈。兩組舊樹各 2,972／2,970 個檔案的 SHA-256、宿主 inode 與連結數一致。[XCTest 與稽核](logs/phase3-migration.0R0ASc/run.log) · [遷移畫面](logs/phase3-migration.0R0ASc/screenshots/BA0BD7ED-01A6-4726-AE94-0AABE22D48D7.png) · [拒絕畫面](logs/phase3-migration.0R0ASc/screenshots/55584CC1-F41E-4F54-9A29-EFF4EC0649EB.png) |
| 受控 `smaps` | PASS | 檔案共享映射 offset 4096、客體起訖位址、`rw-s`、guest inode、包含換行的檔名轉義及 32 KiB Size／Rss 符合。256 MiB lazy mapping 的 Size 保持固定，觸碰兩個客體頁面後 Rss 從 0 增至 8 KiB。稽核以舊版原始結果做負對照，大小寫與兩組 `smaps` 均被拒絕。[稽核](logs/phase3-validation-audit.75sdea/audit.log) |
| 真實套件及離線重啟 | PASS | 獨立模擬器重新執行 apk／pip 安裝與錯誤、跨兩個終端、兩次重啟、原始 PTY、HOME、SHA-256、Python heredoc、Lua、curl、Git、OpenSSH、nano、客體路徑界線。離線工具批次在 15,768 筆 guest syscall 中沒有連線或傳送。唯一的 Internet socket 建立後立即關閉。獨立 loopback 正向對照捕捉兩筆連線／傳送呼叫。[完整日誌](logs/phase3-persistence.z0pWv1/run.log) · [XCTest](logs/phase3-persistence.z0pWv1/summary.json) · [nano 畫面](logs/phase3-persistence.z0pWv1/screenshots/C1547971-8313-42FB-8EEA-6C66F77F6444.png) |
| 普通與進階 `top`、真實 TUI | PASS | 三款模擬器實際按 `s` 顯示帶非零 VSZ／VSZRW 的程序列表，`n` 返回普通模式，再進入進階畫面以 `q` 退出 0。真實 vi 插入、存檔並退出 0。[進階畫面](logs/phase2-ui.zx01BX/screenshots/B332B143-86ED-4404-9F01-5D8A740D10BE.png) |
| 冷啟動與工作階段清理 | PASS | 冷啟動 10 個 App PID、50/50 項檢查通過。覆蓋前景程序組、stdin、獨立 stdout/stderr、Ctrl+C、SIGWINCH、退出碼與異常結束後重開。同版 36 次正常開關、24 組並行工作階段皆通過，最後一個 App PID 在結束後 70 秒仍存活。[冷啟動結果](logs/phase1-stability.gdBM8T/summary.json) · [工作階段結果](logs/phase2-sessions.7dMZTv/summary.json) · [存活記錄](logs/phase3-full-regression.8mIopt/session-liveness.log) |
| 三款模擬器互動回歸 | PASS | iPhone 18 Pro、iPhone 14 Pro、iPhone SE（第 3 代）各 3/3。重驗工具列、直橫向鍵盤、PTY resize、Ctrl+C、多工作階段、ANSI／繁中、選取與搜尋。[18 Pro](logs/phase2-ui.zx01BX/run.log) · [14 Pro](logs/phase2-ui.u1u7mv/run.log) · [SE 3](logs/phase2-ui.W9TjJ3/run.log) · [最終版回歸與 binary SHA-256](logs/phase3-final-ui.7bJh82/run.log) |
| Alpine 內建 `top` 的 RSS／SHR／DIRTY 數值 | FAIL | BusyBox 1.37.0 以未有可靠資料的共享／私有 clean/dirty 細項加總 RSS，顯示 0。分析可讀 `smaps` 的量測 Rss，精細 Pss 和共享／髒頁分類仍缺。[BusyBox 來源](https://busybox.net/downloads/busybox-1.37.0.tar.bz2) · [Darwin 旗標](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/mman.h) |
| ARM64 裝置目標建置 | PASS | iPhoneOS SDK 27.0 的 unsigned Release build 退出 0。產物為 arm64 Mach-O、平台 iOS、最低 iOS 17.0。[建置及回歸記錄](logs/phase3-full-regression.8mIopt/run.log) · [Mach-O 查核](logs/phase3-full-regression.8mIopt/device-binary.log) |
| 實體鍵盤、整機離線、長期壓力及 iSH 基準 | NOT TESTED | 本輪重點為模擬器核心及隔離 VFS。 |
| iPhone 14 Pro／iOS 27.2 簽署與 IPA 側載 | BLOCKED | 需要有效 Apple 簽署身分及 provisioning profile。 |

重現使用 `SIMULATOR_ID=<UDID> scripts/poc.sh persistence` 和 `scripts/poc.sh migration <合成舊版 Alpine 路徑>`。遷移可用歷史 Phase 3 XCTest 留存的 `F2975DCF-9A0F-408B-BBDA-C1AD77A9C8C1/Alpine`，腳本只對其讀取並建立新 UUID 的兩份副本。[歷史測試來源](logs/phase3-persistence.MZCg4J/run.log) · [測試入口](../scripts/poc.sh)

第一次遷移的 XCTest 通過，宿主稽核讀到 Xcode 更新前的容器路徑。合成錯誤案例的 SQLite 連線也在快照後才關閉。稽核改用現行容器內的測試 UUID，先完成關閉再取基準，重跑並比較完整舊樹檔案指紋。[初次稽核](logs/phase3-migration.n1AH29/run.log) · [修正後稽核](logs/phase3-migration.0R0ASc/run.log)

Phase 3 審查仍須留意 BusyBox 的記憶體欄位限制及真機簽署。Phase 4 手機 UI 依階段安排進入下一輪。


## 2026-12-06 · Phase 3 Alpine 與套件

- 一般終端改用 Application Support 保存 fakefs。首次匯入用同層暫存加排他改名，已存在的資料走驗證與掛載。`/etc/resolv.conf` 在缺檔時才以 iOS resolver 建立。App 的一般、測試與原始核心探針各自取得適用的 rootfs 路徑。[決策 D11](DECISIONS.md) · [儲存與啟動](../App/ProbeEngine.m)
- **FAIL（模擬器 fakefs 大小寫）**。首次測試在同一資料夾建立 `CaseProbe` 後，`caseprobe` 建立回報 `File exists`。同一模擬器容器的宿主檔案系統在相同排他建立測試也回傳 `EEXIST`，兩種拼法指向同一 inode。大小寫結果保留在驗收，其他檢查獨立執行。[首次結果](logs/phase3-persistence.2WqtQS/run.log) · [宿主對照](logs/phase3-host-vfs-case.log)
- **FAIL（BusyBox `top` 進階記憶體畫面）**。客體測得 `/proc/self/smaps` 缺少。對照 BusyBox 1.37.0 原始碼，進階畫面會掃描各 PID 的 `smaps`，固定 ios-linuxkit 只暴露 `maps`、`statm` 等項目。保留真實缺值及原有普通 `top` 操作結果。[Phase 2 實際錯誤](logs/phase2-ui.IjyXU2/run.log) · [原始碼對照](logs/phase3-procfs-source.log)

### 建置與驗收環境

M4 iMac 使用 Xcode 27.0（27A266a）及 iOS Simulator SDK 27.0，Release ARM64 App 在隔離的 iPhone 14 Pro 模擬器 iOS 27.0（24A434）執行。ARM64 rootfs 持續使用 Alpine 3.24.2 及既有 SHA-256。ios-linuxkit 固定 `d23ae89c0c3302e175879d20bbcc4136ff16021d`。核心選項 `jit=false`、`jit_emit=false`。[Release 建置](logs/phase3-build.m6y3Uy/run.log) · [二進位與來源核對](logs/phase3-build-audit.log)

`SIMULATOR_ID=<隔離模擬器的 UDID> scripts/poc.sh persistence` 重現一般終端中的安裝、跨工作階段、重啟和離線樣本，輸出完整 XCTest 日誌、JSON 結果、截圖、原始 PTY 與客體 syscall 記錄。一般入口的附加檢查在同一隔離模擬器直接由 `simctl launch` 開啟兩次，對照 `Application Support/NativeTerm/Alpine` 下的 `data/` 和 `meta.db` inode。另提供一份只有合成檔案的錯誤 rootfs，檢查啟動拒絕、原檔雜湊一致與一般 rootfs 保留。[一般入口與錯誤資料日誌](logs/phase3-default-storage.log)

### Phase 3 實際結果

| 驗收 | 狀態 | 實測 |
| --- | --- | --- |
| 一般入口與既有 rootfs 安全 | PASS | 首次由 App 建立預設 Alpine 目錄，第二個 App PID 重掛相同 `data/` 與 `meta.db` inode。另一份不完整 rootfs 回報錯誤，合成原檔 SHA-256 不變，普通 rootfs 維持原 inode。[獨立儲存測試](logs/phase3-default-storage.log) |
| HOME、文件、跨工作階段與 App 重啟 | PASS | 首次客體為 `aarch64`／Alpine 3.24.2，HOME 為 `/root`，起始驗證檔和 Python 皆未安裝或建立。第二個工作階段查到同一份文件、套件與 resolver 雜湊。再次啟動後指令讀回檔案與 resolver，已裝 Python 和 `idna` 仍可用。[完整日誌](logs/phase3-persistence.MZCg4J/run.log) · [XCTest 結果](logs/phase3-persistence.MZCg4J/summary.json) |
| apk 與 pip 安裝和錯誤 | PASS | 終端實際向 Alpine 與 PyPI 取件，`apk add` 和 `pip install` 皆退出 0，指定不存在的套件或版本皆退出 1。重啟後可查到已裝套件。Python 3.14.10、pip 26.1.2、idna 3.10、Lua 5.4.8、curl 8.23.0、Git 2.54.1、OpenSSH 10.3p1、nano 9.3。[安裝與工具日誌](logs/phase3-persistence.MZCg4J/run.log) |
| 本地工具和離線樣本 | PASS | 已重啟的 App 透過 Python heredoc 執行 `idna`、用 Lua 讀文件、curl 驗證 `file://` 複本、Git 建立並讀回本地提交，OpenSSH 解析設定與以合成金鑰驗證本地簽章。nano 讀回文件並以 Ctrl+X 退出 0。[XCTest 與稽核](logs/phase3-persistence.MZCg4J/run.log) · [nano 截圖](logs/phase3-persistence.MZCg4J/screenshots/8327D1EE-3171-4AE8-B5CD-7A7993B3E13E.png) |
| 客體網路呼叫偵測 | PASS | 本地工具執行期間記錄到 13,939 筆客體 syscall。唯一的 IPv6 socket 建立後由同一 guest PID 立即關閉。`connect`、`sendto`、`sendmsg`、`sendmmsg` 均為 0。獨立 TCP loopback 對照捕捉到兩筆連線／傳送呼叫。整台設備切斷網路的測試為 NOT TESTED。[原始證據與校驗](logs/phase3-persistence.MZCg4J/run.log) |
| 基本 VFS 與客體路徑界線 | PASS | 檔案模式 `640`、UID/GID `0:0`、硬連結 inode、相對符號連結、rename、unlink 後開啟的 fd，以及重啟後的 metadata 均核對。客體檔案查詢看不到測試 Runner 建立的合成檔。專案沿用既有 App container 和掛載範圍，真機 iOS 沙盒驗收仍為 BLOCKED。[完整日誌](logs/phase3-persistence.MZCg4J/run.log) |
| 其他未執行項目 | NOT TESTED | 完整 Vim 相容性、遠端 SSH/SFTP、長時間讀寫壓力、套件安裝中斷後復原、版本升級時遷移、外部 Files 資料夾。 |
| iPhone 14 Pro 實機 iOS 27.2 與 IPA | BLOCKED | 仍需有效 Apple 簽署身分與 provisioning profile。[先前簽署檢查](logs/phase0-nativeterm-signing-check.log) |

初輪曾以「不得建立任何 Internet socket」判定離線樣本，後續改為核查該 socket 由同一 guest PID 立即關閉以及沒有連線／傳送。nano 在 43 欄顯示檔名與 View，退出後回到目前目錄的 `linux:~/Documents#`。已修正測試的狀態列與提示符預期。[初次 trace 判定](logs/phase3-persistence.y2D5bR/run.log) · [回查證據](logs/phase3-persistence.y2D5bR/trace-verification.log) · [較早的 nano 測試](logs/phase3-persistence.SgJXNP/run.log)

### Phase 1／2 回歸

- **PASS 50/50**。`scripts/poc.sh stability --runs 10` 重跑 ARM64 Shell、UTF-8、獨立輸出、Ctrl+C、前景程序組、SIGWINCH、退出碼及異常退出後重開。[原始日誌](logs/phase1-stability.LEIbPt/run.log) · [逐輪結果](logs/phase1-stability.LEIbPt/summary.json)
- **PASS 36/36、24/24**。`scripts/poc.sh sessions --runs 3` 重跑正常開關與前景、背景和並行程序清理。[原始日誌](logs/phase2-sessions.pLY8Ul/run.log) · [逐輪結果](logs/phase2-sessions.pLY8Ul/summary.json)

## 2026-12-06 · Phase 2 互動核心收束

- 矮畫面的中斷與鍵盤控制移至頂部，搜尋期間暫用同一列。選取、色彩、搜尋索引與終端控制碼沿用 SwiftTerm v1.13.0。終端的無障礙文字使用 SwiftTerm text range，略過全形字元的續格。[架構與決策](DECISIONS.md) · [介面程式碼](../App/TerminalViewController.swift)
- 初輪 iPhone SE 3 測試記錄了工作階段切換後 XCTest 等待動畫逾時，以及無障礙文字匯出含全形續格。將焦點交給新工作階段後再移除舊視圖，並只在工作階段列表或選擇變更時刷新選單。兩項初輪結果保留於原始驗收資料。[初輪日誌](logs/phase2-ui.kOhVvo/run.log)
- 截圖檢查發現 SwiftTerm 回傳搜尋命中時，UIKit 可視區仍停在最後一頁。以 SwiftTerm 的命中列同步 `contentOffset`，並把可視區中的兩個不同命中加入 XCTest 斷言。[初次搜尋與截圖索引](logs/phase2-ui.dIyXMp/screenshots/manifest.json)
- **FAIL（客體 `top` 的進階記憶體畫面）**。普通全螢幕程序畫面可顯示。按 `s` 後 BusyBox 回報 `top: no process info in /proc`，客體程序資訊相容性留待 Phase 3。`m` 是排序鍵，初次對它預期進入進階畫面是測試錯誤。[進階畫面結果](logs/phase2-ui.IjyXU2/run.log) · [BusyBox `top` 原始碼](https://github.com/mirror/busybox/blob/master/procps/top.c)
- 先前的測試保留了首次編譯的 UIKit selector 命名衝突，以及初次以 XCTest 按鈕查找觸發 Escape 時的無效點擊。改以實際快捷列座標按鍵，先確認 `vi` 已離開插入模式，再送出存檔指令。[首次編譯](logs/phase2-ui.i3AtwO/run.log) · [初次 Escape 測試](logs/phase2-ui.KILbW2/run.log)

### 核心回歸

使用 M4 iMac、Xcode 27.0（27A266a）、iOS Simulator SDK 27.0、iPhone 18 Pro 模擬器 iOS 27.0。Release App 使用 ARM64 Asbestos 解譯器，`jit=false`、`jit_emit=false`。ios-linuxkit 固定 `d23ae89c0c3302e175879d20bbcc4136ff16021d`，包含 procfs 與 session 清理修補。[二進位雜湊與環境](logs/phase1-stability.70rlVd/environment.json)

| 驗收 | 狀態 | 實測與證據 |
| --- | --- | --- |
| 冷啟動與核心回歸 | PASS 50/50 | `scripts/poc.sh stability --runs 10`。10 次程序冷啟動，逐輪檢查 ARM64 Shell、UTF-8、獨立 stdout/stderr、退出碼、Ctrl+C 與前景群組、SIGWINCH、重開工作階段。[日誌](logs/phase1-stability.70rlVd/run.log) · [逐輪結果](logs/phase1-stability.70rlVd/summary.json) |
| 工作階段開關與並行清理 | PASS 36/36、24/24 | `scripts/poc.sh sessions --runs 3`。確認一般關閉、客體前景與背景程序退出，以及並行另一工作階段可用。最後一次關閉後同一 App 程序持續存活 70 秒。[日誌](logs/phase2-sessions.5yXd82/run.log) · [逐輪結果](logs/phase2-sessions.5yXd82/summary.json) · [存活觀察](logs/phase2-sessions.5yXd82/post-close-liveness.log) |

### 模擬器互動驗收

以 `SIMULATOR_ID=<UDID> scripts/poc.sh ui` 重跑 Release ARM64 App。三款模擬器皆使用 iOS 27.0（24A434），合計 9/9 項通過。每款保留 4 份原始 PTY 日誌與 14 張截圖。客體尺寸為 `stty size` 讀回的列 × 欄。截圖核對亮色游標位於終端區域，鍵盤與快捷列位於終端下方。iPhone 14 Pro 橫向終端寬度測得 718 點，左右各留 67 點，涵蓋安全區與終端內距。[原始 PTY 與截圖核對](logs/phase2-interaction-audit.log)

| 裝置與個別驗收 | 狀態 | 實測與證據 |
| --- | --- | --- |
| iPhone 14 Pro（393 × 852 點） | PASS 3/3 | 直向鍵盤開啟 19×43，橫向鍵盤開啟 4×82，隱藏鍵盤 19×82。[完整 XCTest 日誌](logs/phase2-ui.b0MiYD/run.log) · [結果](logs/phase2-ui.b0MiYD/summary.json) · [14 張截圖](logs/phase2-ui.b0MiYD/screenshots/manifest.json) |
| iPhone SE 3（375 × 667 點） | PASS 3/3 | 直向鍵盤開啟 14×39，橫向鍵盤開啟 4×72，隱藏鍵盤 19×72。[完整 XCTest 日誌](logs/phase2-ui.dt6aj1/run.log) · [結果](logs/phase2-ui.dt6aj1/summary.json) · [14 張截圖](logs/phase2-ui.dt6aj1/screenshots/manifest.json) |
| iPhone 18 Pro（402 × 874 點） | PASS 3/3 | 直向鍵盤開啟 20×44，橫向鍵盤開啟 5×84，隱藏鍵盤 19×84。同一模擬器先前的橫向鍵盤開啟結果為 2×84。[完整 XCTest 日誌](logs/phase2-ui.GG2SSo/run.log) · [結果](logs/phase2-ui.GG2SSo/summary.json) · [14 張截圖](logs/phase2-ui.GG2SSo/screenshots/manifest.json) · [前次 2 列證據](logs/phase2-ui.lRUiE8/run.log) |
| 選取、歷史搜尋與呈現 | PASS | 雙點選取並核對複製到模擬器剪貼簿的固定字串。搜尋驗證無結果，以及上一筆和下一筆各自捲入可視區。核對 ANSI 基本色、256 色、RGB 樣本像素與原始控制碼，並核對繁中與全形字元原始 UTF-8。350 行輸出逐行保留，完成後可搜尋。[核對日誌](logs/phase2-interaction-audit.log) |
| 本地全螢幕 TUI | PASS | BusyBox `top` 普通畫面以 `q` 退出 0。BusyBox `vi` 經原生鍵盤進入插入模式，按 SwiftTerm 的 Escape、執行 `:wq`，退出 0。核對寫入的樣本文字與換行，原始 PTY 含 alternate screen 的進出控制碼。[核對日誌](logs/phase2-interaction-audit.log) |
| 實體及藍牙鍵盤 | NOT TESTED | 本輪測試模擬器軟體鍵盤和 SwiftTerm 快捷列。 |
| 其餘介面與長時間行為 | NOT TESTED | iPad、繁中輸入法組字、完整 vim/nano、長時間壓力、客體自行另建 session、App 崩潰後復原與 4 KiB／64 KiB／256 KiB／1 MiB 大型貼上。 |
| iPhone 14 Pro 實機 iOS 27.2 與 IPA | BLOCKED | 實機仍需有效 Apple 簽署身分與 provisioning profile。Phase 0 未簽 IPA 對應先前版本。[簽署檢查](logs/phase0-nativeterm-signing-check.log) |

交接停在 Phase 2。依新版階段編號，Phase 3 確認持久 rootfs、VFS 與套件行為，並追蹤 `top` 進階畫面的客體 `/proc` 資料需求。Phase 4 至 7 的手機 UI、工作流程、SSH／效能、回歸／授權／IPA 規格在需求文件。[階段與驗收](REQUIREMENTS.md)

## 2026-12-06 · 工作階段清理與 Phase 2

### 先前的清理崩潰

- **FAIL（較早的 Phase 1 二進位）**。模擬器報告於 00:14:49.5739（台灣時間）捕捉到 host PID 82757 的 `EXC_BAD_ACCESS`，棧位於 `task_leave_session` → `reap_if_needed` → `do_wait`。PID 與 00:13:49 啟動的較早測試一致，映像 UUID 為 `24D30213-783B-3C13-AD5B-2608285306A0`。00:16:04 開始的 10 次冷啟動測試使用不同雜湊的二進位，該輪的 PASS 無法判定較早崩潰已修復。[崩潰摘要](logs/phase2-crash-audit.log) · [較早測試](logs/phase1-stability.WaNzCr/run.log) · [00:16 複驗環境](logs/phase1-stability.RHR91d/environment.json)
- 反組譯與上游程式碼指出，清理程序在移除 session 最後一個成員後才查找 session PID。若 leader 已被回收，查找可能回傳空。此次編譯前先套用 [session 清理修補](../patches/ios-linuxkit-session-reap.patch)，並以一般開關、程序清理與並行工作階段驗證。

### 已完成與原因

- 工作階段依自己的 guest SID 清理程序並等待退出，各自持有 PTY、退出狀態與原始日誌。畫面使用有界批次更新，原始 bytes 直接寫入該工作階段的日誌。[核心](../App/ProbeEngine.m) · [決策 D08](DECISIONS.md)
- App 正常啟動會開啟 SwiftTerm 和一個本地 Linux 工作階段。原生鍵盤、Ctrl+C、尺寸變化與新增、切換、關閉均連到實際 PTY；測試探針仍可獨立執行。選用已可編譯的 SwiftTerm v1.13.0（`8e7a1e154f470e19c709a00a8768df348ba5fc43`）及 Core Text renderer。[介面](../App/TerminalViewController.swift) · [決策 D09](DECISIONS.md)

### 實際測試

M4 iMac、Xcode 27.0（27A266a）、iOS Simulator SDK 27.0、iPhone 18 Pro 模擬器 iOS 27.0（24A434）。Release ARM64 模擬器構建使用 ios-linuxkit `d23ae89c0c3302e175879d20bbcc4136ff16021d` 和兩個本地修補。Asbestos 設為 `jit=false`、`jit_emit=false`。執行 `scripts/poc.sh ui`、`scripts/poc.sh stability --runs 10`、`scripts/poc.sh sessions --runs 3`，三項退出狀態皆為 0。[環境及二進位雜湊](logs/phase2-sessions.tyKyuU/environment.json)

| 驗收 | 狀態 | 實測與證據 |
| --- | --- | --- |
| Phase 1 冷啟動與核心回歸 | PASS 10/10 | 每次通過 5 項檢查，共 50 項。涵蓋 UIScene、ARM64 shell、UTF-8 stdin、獨立 stdout/stderr 及退出碼、前景程序組、Ctrl+C、SIGWINCH、異常退出後重開 PTY。[完整日誌](logs/phase1-stability.o7DefQ/run.log) · [逐輪結果](logs/phase1-stability.o7DefQ/summary.json) |
| 正常開關與並行清理 | PASS 36/36、24/24 | 3 次冷啟動，每次 12 次正常開關及 8 組並行工作階段。涵蓋 shell 自行退出時的背景工作，以及主動關閉時的前景和背景工作；確認被關閉的工作程序消失，另一個工作階段可繼續執行並保留自己的日誌。[完整日誌](logs/phase2-sessions.tyKyuU/run.log) · [逐輪結果](logs/phase2-sessions.tyKyuU/summary.json) |
| 關閉後短時觀察 | PASS | 最後一次多工作階段測試後，同一 App PID 持續存活 70 秒；診斷目錄未出現本輪的 NativeTerm 崩潰報告。[存活觀察](logs/phase2-sessions.tyKyuU/post-close-liveness.log) |
| SwiftTerm 真實操作 | PASS 1/1 | XCTest 透過原生鍵盤執行 BusyBox，收到 `aarch64`。旋轉後客體 `stty` 由 20×44 變為 2×84；以介面 Ctrl+C 中斷前景工作並讀到退出碼 130；新增、切換及關閉後確認存活工作階段保有自己的輸出。[XCTest 日誌](logs/phase2-ui.lRUiE8/run.log) · [結果](logs/phase2-ui.lRUiE8/summary.json) · [六張截圖索引](logs/phase2-ui.lRUiE8/screenshots/manifest.json) · [第一工作階段 PTY](logs/phase2-ui.lRUiE8/guest/8537DFF6-64FF-4E67-A45E-626002FB6C8E/C34C0C06-BCC6-4BFF-8BA3-5CE8D6B39895.pty) · [第二工作階段 PTY](logs/phase2-ui.lRUiE8/guest/8537DFF6-64FF-4E67-A45E-626002FB6C8E/122D7EA8-DBE9-4366-9275-7E4C0FB703DC.pty) |
| iPhone 14 Pro iOS 27.2 簽署、側載、實機驗證 | BLOCKED | 缺有效 Apple 簽署身分與 profile。Phase 0 的未簽署 IPA 為先前版本。[簽署檢查](logs/phase0-nativeterm-signing-check.log) |
| 剩餘穩定性與終端驗收 | NOT TESTED | 長時壓力、客體自行另建 SID、App 崩潰後復原、實體鍵盤、小螢幕及 iPad、選取與全螢幕 TUI、4 KiB／64 KiB／256 KiB／1 MiB 真實貼上。獨立 stdout/stderr 在命令探針驗證；互動 shell 的原始日誌保留 PTY 合流。 |

### 未解問題與下一步

- 模擬器橫向且鍵盤開啟時只剩 2 列，完整小螢幕與橫向體驗仍待驗收。工作階段長時間穩定性與額外 SID 的清理也需獨立驗證。[已知問題](KNOWN_ISSUES.md)
- 本輪交接停在已驗收的最小終端。待確認後繼續 Phase 2 剩餘的鍵盤、選取、搜尋與 TUI 驗收。大型貼上的 heredoc、繁中、SHA-256、兩路輸出及中斷後日誌依 [REQUIREMENTS.md](REQUIREMENTS.md) 驗收。

## 2026-12-06 · Phase 1 模擬器核心

### 已完成與原因

- 對照 2026-12-05 23:37:32（台灣時間）的啟動失敗。UIKit 的訊息明確指出 SDK 要求 UIScene 生命週期。以 Phase 0 的 scene manifest 和 `UIWindowSceneDelegate` 作為回歸基準，每輪確認新的 App PID、客體測試結果及同一 App 程序仍存活。[首次失敗](logs/phase0-first-probe.log#L42) · [現在的 UIScene 入口](../App/main.m)
- 互動樣本初次卡在 BusyBox `read`。宿主取樣看到 guest shell 停在 `ppoll`，固定核心的 procfs fd 缺少讀取就緒 callback。加入可重現的 [procfs 修補](../patches/ios-linuxkit-proc-poll.patch) 後，guest shell 可直接用 `read` 讀取其程序狀態。互動 ash 在前景工作被 SIGINT 終止時會回到提示符，因此測試在下一條命令讀取其退出碼。[卡住時的取樣](logs/phase1-stability.JpAe8f/run-01/native-sample.txt#L231) · [修補後的首次訊號證據](logs/phase1-stability.WaNzCr/run-01/guest/interactive-pty.log)
- 將退出通知和 PTY 原始日誌分配給各自的 guest 程序和終端。尺寸更新在 tty lock 下寫入，釋放 lock 後通知前景群組。互動 PTY 保存合流 bytes，管線模式以獨立檔案保存 stdout/stderr。測試使用 Alpine 內建命令與本地 UTF-8 樣本。
- 貼上規格補入 256 KiB。4 KiB、64 KiB、256 KiB、1 MiB 均需以 heredoc、繁中、SHA-256、分離輸出及中斷後可讀日誌驗收。這項文件修訂的實測狀態是 NOT TESTED。

### 實際測試

環境為 M4 iMac 上的 iPhone 18 Pro 模擬器，iOS 27.0 runtime，Xcode 27.0（27A266a），iOS Simulator SDK 27.0。核心為 ios-linuxkit `d23ae89c0c3302e175879d20bbcc4136ff16021d` 加上專案的 procfs 修補，Asbestos 解譯器維持 `jit=false`／`jit_emit=false`。執行 Release 模擬器建置後以 `scripts/poc.sh stability --runs 10` 重現，原始退出狀態 0。每輪保留 stdout、stderr、PTY、App 日誌與結果 JSON。[建置日誌](logs/phase1-simulator-build-final.log) · [完整測試日誌](logs/phase1-stability.RHR91d/run.log) · [環境與雜湊](logs/phase1-stability.RHR91d/environment.json) · [逐輪狀態](logs/phase1-stability.RHR91d/summary.json)

| 驗收 | 狀態 | 實測 |
| --- | --- | --- |
| UIScene 冷啟動回歸 | PASS 10/10 | 十個不同 App PID 均產生結果，guest 異常退出後 App 仍存活。 |
| ARM64 shell、stdin、stdout、stderr、退出碼 | PASS 10/10 | 原始 stdout/stderr 逐 byte 相符。正常 shell 退出 37，PTY 讀到繁中並退出 23。獨立命令被 guest SIGKILL 終止，退出 137，終止前兩路日誌仍可各自讀取。 |
| 前景程序組、Ctrl+C 與背景隔離 | PASS 10/10 | guest `/proc` 顯示前景工作的 PGID 等於 TPGID。宿主只送 `0x03`，前景 trap 收到 SIGINT，ash 回到提示符回報 130 並取回前景，背景工作仍存活。 |
| PTY 執行中 resize | PASS 10/10 | 初始 24×40；前景工作在兩次 SIGWINCH 後以 `stty size` 讀到 31×73 和 42×100。 |
| 工作階段異常退出與重開 | PASS 10/10 | 被 guest SIGKILL 終止的 shell 原始 wait status 為 9，原 PTY 日誌保留。新 guest PID 在同一 App 程序取得新 PTY，讀入繁中並退出 23。 |
| iPhone 14 Pro iOS 27.2 側載與實機 Phase 1 | BLOCKED | Phase 0 查明缺合法 Apple 簽署身分和 provisioning profile。本輪只執行模擬器驗收。 |
| 大貼上矩陣、實體鍵盤與 UI、長期會話壓力 | NOT TESTED | 本輪驗證的是 PTY transport 注入、固定樣本與串行重開。 |

### 未解問題與下一步

- 保留模擬器證據供確認。待有有效 Apple 簽署並獲准操作實機後，在 iPhone 14 Pro 上複驗核心。本輪以模擬器驗收為停止點。
- 長時間重開及並行多會話、客體其他崩潰型態與 App 崩潰復原、實體鍵盤與完整 renderer 的接線，仍需各自驗收。大貼上與工作流程依 [REQUIREMENTS.md](REQUIREMENTS.md)。

## 2026-12-05 · Phase 0

### 已完成與原因

- 空工作區已建立 Git 與持久記憶文件。八個指定上游均取得公開預設分支的 pinned commit、建置路徑與授權。比較及授權分別見 [RESEARCH.md](RESEARCH.md) 和 [THIRD_PARTY.md](THIRD_PARTY.md)。
- 選定 LinuxKit ARM64 Asbestos 普通解譯器作為 PoC，固定提交、libarchive submodule 與 Alpine tarball SHA-256。獨立 Xcode App 使用核心函式及 fakefs。普通解譯器、PTY 與獨立 fd 命令模式的選擇見 [DECISIONS.md](DECISIONS.md)。
- 修正工作區空格造成的 offset 產生及 SDK 設定問題。用工作區 Meson、Ninja、Zig LLD 建置，拒絕空 VDSO。首輪 app install 後因 SDK 要求 UIScene 未啟動，已改用 UIScene。套件首輪因沒有客體 DNS 失敗，調整為選用測試時讀取系統 resolver 並寫入 guest `/etc/resolv.conf`。
- 提供啟動 Xcode、模擬器、實測、device build 和打包的可重現路徑。裝置簽署資料由 Apple 工作流程管理。

### 實際測試

| 項目 | 結果及證據 |
| --- | --- |
| 環境 | M4 iMac 24 GB，Xcode 27.0，裝置 iPhone 14 Pro iOS 27.2，Developer Mode enabled，本機 0 個有效簽署身分。[環境日誌](logs/phase0-environment.log) |
| ARM64 ELF 和無 JIT 編譯 | BusyBox 本體是 aarch64 動態 ELF，loader 為 musl。生成的 VDSO 是 aarch64 ELF。Meson 使用 `-Djit=false -Djit_emit=false`。[檔案及 SDK 證據](logs/phase0-elf-and-sdk-evidence.log) |
| Simulator 核心 smoke | 真實 `/bin/sh`、UTF-8 stdin、ARM64 BusyBox、fork/exec 管線和檔案重導向、`SIGUSR1` trap，stdout/stderr 與固定 bytes 完全相符。管線模式 exit 37，PTY 讀到 24×40，接受繁中 input 並 exit 23。[測試日誌](logs/nativeterm-simulator-smoke.log) |
| Simulator 套件 | `apk add` 完成 38 個新增安裝步驟，Python 3.14.10 heredoc 輸出繁中，pip 安裝 `idna==3.10` 並 import，Lua 5.4.8、curl 8.23.0、Git 2.54.1 與 OpenSSH 10.3p1 執行版本命令，exit 0。[測試日誌](logs/nativeterm-simulator-packages.log) |
| SwiftTerm | HEAD 在 Xcode 27.0 需先補裝 Apple Metal Toolchain，再以 macOS Swift 編譯 host generator 到 package 的預期路徑，後續 simulator build 通過。v1.13.0 補裝 Metal 後亦通過。尚未接入 PoC。[HEAD build](logs/phase0-swiftterm-head-retry.log) · [v1.13.0 build](logs/phase0-swiftterm-v1.13-metal.log) |
| Device build 及 IPA | Xcode SDK 27.0，arm64 Mach-O iOS、deployment 17.0，已打包並檢查 ZIP；完整輸出與 SHA-256 見 [編譯日誌](logs/nativeterm-device-build.log)、[IPA 打包](logs/nativeterm-unsigned-ipa.log)。 |
| 實機簽署 | 正常 signed build 退出 65，Xcode 回報需選擇開發團隊。[簽署檢查](logs/phase0-nativeterm-signing-check.log) |

### 未解問題與下一步

- 以可用的開發團隊與 profile 在 iPhone 14 Pro (iOS 27.2) 安裝、啟動、回收原始 PoC 日誌。Xcode 27.2 可用時進行相同 build 與測試。
- Phase 1 先驗證真機 guest 前景 process group、Ctrl+C、獨立輸出、PTY resize、host 空間和崩潰復原。之後再接入 SwiftTerm 並驗收完整手機工作流程。
- 記錄功能缺口與完整階段依 [REQUIREMENTS.md](REQUIREMENTS.md) 和 [KNOWN_ISSUES.md](KNOWN_ISSUES.md)。後續每次修改追加實測與剩餘工作。


## Build 12 — iSH 原始工具列移植

固定 iSH revision 2ff21d88b3967650aec9a5d5425142340bb43886，直接引入原版 BarButton、ArrowBarButton Objective-C 程式、Paste/Hide Keyboard 原始 PDF assets。依 Terminal.storyboard 與 resizeBar 版面移除 NativeTerm 頂底常駐工具列，沿用原版 keyboard row 順序、尺寸及箭頭拖曳連發，額外一個 shell 選擇按鈕。保留 SwiftTerm renderer、原設定選單與 scripts 入口，並非完整 iSH About storyboard 或 renderer 移植。使用 dark palette、12pt regular font。Build 11 掛載與定位程式未變。尚無真機像素及行為驗收；現有舊工具列 UI tests 需改寫。


## Build 13 — single ellipsis extension menu

Replace the extra shell icon with a native ellipsis menu in the original iSH keyboard row. Nested shell actions, Local Script, Files mount management (separate script editor; no commands inserted into active PTY), live location-device reader count, clipboard, search, PTY log export and advanced controls. The info button retains text size and About. Existing location startup configuration, mount driver, root filesystem and iSH controls are unchanged. Mount bookmark names are not treated as live mount status; the list action runs mount. Physical-device and visual validation remain pending. Full iSH About/settings storyboard and renderer are still not ported.


## Build 14 — Protect interactive shells from accidental Ctrl+D

Launch real terminal login shells with `/bin/sh -il -o ignoreeof`. Explicit `exit`, UI close, foreground program EOF and noninteractive scripts are unchanged. Session regression now sends byte 0x04 and checks that ash remains alive with its previous PID, variable and cwd. Relax obsolete hardcoded `linux:/# ` prompt expectation because login profiles can change PS1. BusyBox ash may still exit after its built-in limit of consecutive EOFs, or if the user disables ignoreeof; this is not an absolute EOF interception. Device and simulator runtime tests are pending.


## 2026-12-07 — Network ABI repair (validation pending)

- Added Linux IPv4/IPv6 multicast socket option mappings and Darwin IPv4 byte/integer and ip_mreqn conversions. Enabled the existing read-only route-netlink snapshot bridge before boot. Added the local-network permission description. No multicast entitlement or permission bypass is introduced.
- Added `scripts/network_regression.py` for interface enumeration, multicast options, membership and TCP loopback. Source inspection only; device and simulator tests have not run.
- User's iPhone 14 Pro RandomX light run reached 244 hashes in 70.182 s (~3.48 H/s) before app exit. Guest 4 GiB is not physical app memory. Need matching .ips/JetsamEvent and native resource telemetry; no crash, AES or JIT fix claimed.
- Native Bonjour, authenticated RemotePairing relay, bounded background lifetime and actual cross-network signed installation remain unimplemented or unverified. Do not expose pairing ports publicly. See [network acceptance](NETWORK_ACCEPTANCE.md). Push to main triggers existing unsigned IPA workflow, not a runtime acceptance result.


## Build 19 — terminal paste review and clipboard snapshot ordering

Preserve bracketed paste, require review for unbracketed multiline and U+FFFC text, offer explicit cleanup or Local Script review. Commit guest clipboard snapshot on close before asynchronous UIKit update; expose snapshot import success/failure without displaying content. Existing opt-in direct clipboard permission and background policy remain. Add bounded non-secret PTY/Node/HTTPS regression script and acceptance checklist. Source inspection only; physical device execution and HTTPS diagnosis pending.

## Foreground BLE inspection
CoreBluetooth on main queue, memory snapshot via guest character device. Explicit foreground opt-in for trusted sessions, no writes to peripherals. Source review only. Verify device registration, permissions, discovery, read and background clearing on iPhone. No hardware test yet.

## BLE 21
前景授權於本次 NT 執行期間恢復。背景清空結果並停止連線及掃描。ble enable 需確認，ble disable 取消。ble connected [服務 UUID] 按服務查詢系統已連線裝置，非完整配對清單。ble scan -v --sort [--xiaomi] 顯示廣播欄位，品牌僅推測。ble info UUID 查看記錄，ble rssi UUID 追蹤廣播 10 秒或讀取一次已連線裝置訊號。升級僅替換原版 Build 20 指令。Shell 語法檢查通過，實機待驗證。
