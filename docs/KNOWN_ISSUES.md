# 已知問題與待實測

| 項目 | 實際狀態 |
| --- | --- |
| iPhone 14 Pro 實機與簽署 | 已配對 iOS 27.2，Developer Mode enabled，DDI service 可用。SDK 27.0 的 arm64 device build 與未簽署 IPA 已驗證。Xcode 簽署要求開發團隊，本機未發現有效簽署身分及 profile。實機安裝、冷啟動與側載包為待驗收。 |
| iOS 27.2 SDK | 本機選用 Xcode 27.0。Apple Xcode 27.2 搭載 iOS 27.2 SDK，該版本尚未在本機建置。 |
| 客體 Linux 相容性 | 模擬器驗證基礎 ABI、管線、訊號、套件、PTY 前景程序組、`0x03` 中斷與 SIGWINCH。客體 `smaps` 提供映射及宿主分頁粒度的駐留數。`Pss`、Swap 與共享／私有的 clean／dirty 統計尚無可靠數值。NativeTerm 預設 `top` 顯示區段齊全時的 `smaps Rss`，SHR、DIRTY、PSS 顯示 `N/A`。`/bin/busybox top` 的進階欄位仍使用上游推算。全域 `/proc/meminfo` 沿用上游 4 GiB 顯示上限及部分既有欄位，無法作為 App 實際記憶體量測。SSH/SFTP 動態連線、完整 vim/nano 相容性、實機與長期壓力尚待驗收。 |
| 互動終端與資料流 | 矮畫面採單列工具列。iPhone 18 Pro 模擬器橫向開啟鍵盤由 2 列增至 5 列，iPhone 14 Pro 與 iPhone SE 3 量得 4 列。三款隱藏鍵盤後均為 19 列。搜尋使用 SwiftTerm 當前可捲動歷史，預設保留 500 列 scrollback。stdout/stderr 獨立檔案由命令探針驗證。互動 PTY 的兩路資料由客體 TTY 合流。iPad、實體及藍牙鍵盤和其餘手機 UI 驗收仍待執行。 |
| 工作階段清理 | 已修補較早的 session 最後成員回收崩潰，通過 36 次正常開關、24 組並行清理與關閉後 70 秒存活觀察。關閉和終止只涵蓋仍屬於 guest SID 的工作。程式自行建立新 session 後的生命週期、長時間壓力與 App 程序崩潰後復原仍為 NOT TESTED。 |
| 巨量輸入與剪貼簿 | 1 MiB 手機模擬器原生 Paste → 編輯器 → 本地 Shell 的繁中 heredoc 與 SHA-256 已核對。4 KiB、64 KiB、256 KiB 的分項、互動 PTY 大貼上與真機跨 App 讀取仍待驗收。剪貼簿支援至多 8 MiB 的 UTF-8 文字，較大的腳本可使用 Files。 |
| Files、編輯器與詳細服務 | 初版支援 UTF-8 腳本副本、選定串流原始日誌匯出與最近一次腳本輸出的複製。日誌持久化，App 重開後的日誌清單待實作。外部資料夾 bookmark、資料夾掛載、ZIP／IPA／APP 檔案介面、草稿自動保存、語法高亮、執行選取範圍、輸出配額與資源警告仍待實作。 |
| LinuxKit 原版建置 | 上游舊 deployment target 和 C offset 產生器遇到含空格路徑時會阻止目前 Xcode build。PoC 使用 workspace 內的包裝方案和非空 ARM64 ELF VDSO。 |
| 套件試驗的網路 | 測試從 Alpine 與 PyPI 下載，受 resolver、網路和上游索引影響。固定的是 rootfs、引擎提交以及測試用 Python 套件版本。現有客體 resolver 設定會原樣保存。設備換網後的 resolver 更新尚待驗收。 |
| 執行隔離與檔案系統 | Linux 客體與 App 共用 process。一般終端的 fakefs 保存在 App 的 Application Support。新版路徑使用區分大小寫的客體名稱編碼。超長巢狀路徑仍受宿主路徑長度及編碼後長度限制。遇到舊版已收合的名稱、資料不完整或物理宿主連結時，遷移會拒絕切換並留在原資料。客體看不到測試 Runner 的外部合成檔，這是客體 VFS 路徑測試。真機 iOS 沙盒與大小寫行為待實測。 |
| 資料量與效能 | 文字預覽有上限，原始日誌落盤。模擬器已比對 350 行正常輸出及其後的搜尋操作。長時間輸出、實機記憶體和熱量，以及同裝置的 iSH 效能比較仍待驗收。 |

- Network ABI patch pending validation; see [network acceptance](NETWORK_ACCEPTANCE.md).

- 2026-12-15: multiline stdin, termios, U+FFFC paste, clipboard read permission and Node/npm/pnpm HTTPS: see [terminal acceptance](TERMINAL_INPUT_ACCEPTANCE.md). Clipboard snapshot timing and paste review changed; runtime validation pending. HTTPS root cause remains unknown.
