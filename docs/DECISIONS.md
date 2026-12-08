# 架構決策

| 決策 | 理由與目前適用範圍 |
| --- | --- |
| D01 採 ios-linuxkit 普通 Asbestos 解譯器作為 PoC Linux 核心 | 候選提供 ARM64 ELF、Alpine、guest syscall 與 PTY。SDK 27.0 的 simulator、device 目標已有獨立小型 App 建置證據。固定 `d23ae89c0c3302e175879d20bbcc4136ff16021d`。產品採用待 iPhone 14 Pro 的 Phase 1 時間、穩定性和相容性驗收。 |
| D02 將 App 與上游介面分離 | App 只依賴核心靜態庫和根檔案系統工具。App 專用 UIKit 預覽直接連接真正輸出。後續以 SwiftTerm UIKit 驗證後接線。 |
| D03 以正常 Apple 簽署和 SDK 管理實機測試 | iOS 27.2 實際目標，17.0 是本次暫用 deployment target，SDK 27.0 是本機工具鏈。釐清最低產品版本待真機測試與使用者需求。 |
| D04 保留 PTY 與獨立 fd 命令模式 | POSIX PTY 預設合流。獨立管線可實測純 stderr / stdout 和可複製記錄，互動模式保留原有控制字元與 TUI 行為。 |
| D05 初版不用 Native Offload 和 AOT | 對應客體 VFS、fd、取消、訊號及 exit 語義仍需驗證。LinuxKit 的 AOT 報告限制與實機基準見 [研究](RESEARCH.md)。 |
| D06 以 GPLv3-compatible PoC 源碼方式維護 | 根據 iSH 家族的授權保存修補、完整源碼取用與 notices。對外散布需要逐件核對靜態鏈結、Alpine payload、GPL 安裝資訊適用情形及 Apple 分發條款。 |
| D07 修正固定核心的 procfs 讀取就緒事件 | BusyBox `read` 會在讀客體 `/proc/<pid>/stat` 前等 `poll(POLLIN)`。固定核心的 procfs fd 無 poll callback，導致互動 shell 卡住。版本化的最小修補讓一般 proc 檔案回報可讀，包含可立即讀到 EOF 的情形。見 [修補](../patches/ios-linuxkit-proc-poll.patch)。 |
| D08 管理每個 guest session 的清理期限 | 退出觀察按 guest PID 登記，PTY 和原始日誌各自持有。結束工作階段時向該 SID 的成員送 guest 終止訊號，待回收後通知 UI，逾期回報失敗。修補最後一個成員離開時的 SID 資料存取。 |
| D09 以 SwiftTerm v1.13.0 接上 UIKit 終端 | 此版已驗證可用專案的 Xcode 工具鏈編譯。固定 revision `8e7a1e154f470e19c709a00a8768df348ba5fc43`，保留 SwiftPM lockfile 和 MIT notice。使用 Core Text renderer。 |
| D10 在矮畫面共用頂部工具列與鍵盤控制 | 將可點擊範圍維持在單列，回收原底部工具列的高度。搜尋只在當前工作階段使用 SwiftTerm 的有界 scrollback 與選取能力。保持原生鍵盤、SwiftTerm 快捷列與 PTY resize 傳輸。 |
| D11 將一般終端的 Alpine 與日誌分開保存 | rootfs 放在 App 的 Application Support。首次匯入使用同層暫存目錄，匯入成功後以 `RENAME_EXCL` 發布。存在的 rootfs 先驗證資料目錄與 metadata，再由 fakefs 掛載。不完整時保留現有內容並顯示錯誤。iOS Resolver 只為缺少 `resolv.conf` 的客體提供起始設定。隔離 UI 測試按 UUID 分配 rootfs，核心探針仍從暫存 rootfs 啟動。 |
| D12 將假檔案系統的客體檔名編碼到宿主名稱 | 小寫 ASCII 名稱直存，其餘以 SHA-256 鍵存放。SQLite 保留 exact bytes 和反查關係，建立前驗證鍵值歸屬。首次升級在暫存複製舊 DB 與資料，驗證兩側名稱、guest inode 與 hardlink，再排他改名。舊版 `Alpine` 留在原位置。選擇此設計以在一般不分大小寫的 Apple app container 提供客體大小寫行為。 |
| D13 以客體映射及宿主 residency 支援 smaps | 使用 guest 頁表及 lazy reservation 計算區段邊界、權限及 Size，Darwin mincore 回報可觀察的 Rss。略過無法量測的值。Alpine 內建 BusyBox 1.37.0 的 top 由區段 header 計算 VSZ／VSZRW，RSS 和 DIRTY 欄位依它自己的共享／私有分類加總。參見 [BusyBox 1.37.0 原始碼套件](https://busybox.net/downloads/busybox-1.37.0.tar.bz2) 和 [XNU mincore 定義](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/mman.h)。 |
| D14 以附帶 top 提供可核對的記憶體欄位 | 普通模式採 Alpine BusyBox top 的單次採樣。進階模式從 smaps 讀取客體區段，RSS 只在區段統計完整時顯示，SHR、DIRTY、PSS 顯示 N/A。獨立唯讀工具位於 PATH 之前，Alpine 套件與資料庫保留原路徑。曾嘗試 BusyBox C 修補，其靜態與動態 ARM64 產物均在本地 guest 執行得到 SIGSEGV，因此改用現有 BusyBox 工具。 |
| D15 以檔案執行大型腳本，獨立保存 stdout 和 stderr | 編輯器將經確認的 UTF-8 位元組寫入客體 `/tmp`，在獨立客體 SID 內用 `/bin/sh` 讀取檔案，避免互動 PTY 的 canonical 輸入限制。兩個輸出 fd 接到 App 沙盒內各自的檔案，預覽最多讀 32 KiB。互動 Shell 仍使用客體 PTY。著重可重現執行、輸出分流與取消。 |
| D16 以系統控制項接收外部文字與檔案 | 腳本貼上由原生 `UIPasteControl` 取得使用者選擇的文字。`/dev/clipboard` 在前景只讀使用者明確提供的快照，客體 UTF-8 寫入由主執行緒更新系統剪貼簿。Files 選擇器匯入與匯出副本，讀取時使用 security scope 與 file coordinator。 |


| D17 背景定位採按需開啟的客體裝置 | `/dev/location` 只在有明確唯讀 fd 時啟動 CLLocationManager，最後一個 fd 關閉即停止。使用 iOS 背景定位模式及 Always/When-In-Use 權限，由系統顯示定位指示。座標只送到客體讀取端，不自動上傳。背景執行能否持續取決於 iOS，不能視作永久保活方案。 |

| D18 剪貼簿直接讀取相容模式 | 預設保留明確匯入；使用者在 Clipboard 選單確認後，可持久啟用前景直接讀取。每次唯讀 open 請求當前系統文字，不將直接讀取結果存成共享快照，仍由 iOS 授權；主執行緒等待有上限，離開前景拒絕存取。 |
