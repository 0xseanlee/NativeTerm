# 產品需求與驗收

## 平台與核心

NativeTerm 是在非越獄 iPhone 上本地執行程式的終端機。使用 Xcode 建置、正常簽署與 IPA 側載。測試機為 iOS 27.2 的 iPhone 14 Pro（A16），開發機為 M4 iMac、24 GB。預設執行路徑須在無 JIT、特殊 entitlement 或遠端服務的條件下啟動。核心選擇以實際原始碼、建置、授權和測試為依據。

- Linux 引擎執行 ARM64 ELF，提供 Alpine rootfs、apk、Linux 客體 syscall、虛擬程序、fork/exec、管線、訊號及 PTY。驗收 Python heredoc、pip、Lua、curl、Git、SSH 和 vim 或 nano，記錄可用版本與限制。
- Native 引擎評估綁定並簽入 App 的 CPython、Lua、libcurl。當 Linux fd、環境、退出碼、管線、取消與 VFS 語義無法維持時，以獨立 Native 工作階段呈現。
- SSH 引擎提供 SSH、SFTP、遠端 PTY、會話管理、主機金鑰驗證。憑證置於 Keychain。
- 執行可取消，本地和遠端須明確標示。只依公開 iOS API、外層 Sandbox 與已有簽署權限運作。輸出、檔案與剪貼簿的傳輸由使用者觸發。背景執行依 iOS 生命週期。

## 手機介面

- 先驗證 393 × 852 points 的直向 iPhone，再檢查小螢幕、橫向及 iPad。終端畫面由頂部單行（工作階段、加號、更多）、中間終端、底部精簡工具列與鍵盤上方快捷列組成。工作階段列表用 Sheet 或暫時側欄。
- 黑色背景，預設實測 12–14 pt 等寬字型，字級可調並支援雙指縮放。驗證 ANSI、256 色、TrueColor、Unicode、繁中、全形與游標、換行、resize。支援選取、搜尋、歷史、自動跟隨與暫停，以及 vim、nano、top 等進入 alternate screen 的操作。
- 採用 iOS 原生鍵盤，終端模式關閉自動大寫、智慧引號、自動更正。快捷列橫向可捲動，至少包括 ESC、TAB、CTRL、ALT、四方向。可配置 `| / \ ~ - _ : ; & > < $`。實測 Ctrl+C/D/Z/L、實體及藍牙鍵盤、觸控範圍與 TUI 手勢。
- 工具列提供 Files、編輯器、貼上、複製輸出、搜尋、中斷與隱藏鍵盤。鍵盤出現及消失時重算 rows/cols，處理 Safe Area、Dynamic Island、Home Indicator，保持游標可視與終端空間。
- 全螢幕編輯器支援大型貼上、行號、等寬字型、基礎語法上色、載入及儲存腳本、執行選取或全檔、草稿自動保存與跨畫面保留。
- 主頁以終端空間為先，低頻操作放選單。禁止常駐側欄、資源儀表板、堆疊導覽、大卡片、廣告、動畫背景及假終端輸出。

## 工作流程與資料

- 驗證 4 KiB、64 KiB、256 KiB、1 MiB 多行 UTF-8 貼上的 SHA-256 與位元組數，包含 heredoc、繁中、混合語言、全形、空行及長行。原始貼上、貼到編輯器與確認執行都需要獨立驗證。壓力測試途中檢查 UI 仍可接受輸入。
- `/dev/clipboard` 允許客體前景下讀寫 UTF-8、多行、繁中、JSON 和大量文字。支援選取、最近命令 stdout、單獨 stderr、全工作階段與命令本身的複製。顯示空 stdout 與選用掃描 `NO result`。
- stdout、stderr 各自保存完整原始位元組，含執行時間、退出碼和中斷前已產生的輸出。畫面保留有界歷史與批次更新，完整日誌串流到磁碟。驗證大量輸出時的 UI 回應和低記憶體處理。
- Files 目錄選擇、security-scoped bookmarks、過期更新和授權回收處理。提供本地工作目錄、授權外部目錄、實際客體掛載路徑，以及 ZIP、IPA、APP 的匯入、改名、複製、搬移、匯出與從 Terminal 開啟。外部來源以實際授權 URL 為準。

## 階段與退出條件

| 階段 | 交付和驗收 |
| --- | --- |
| 0 研究 | 環境、SDK、簽署、八個上游候選、授權、可重現核心建置、最小可執行 PoC |
| 1 核心 | 實機無 JIT 的 ARM64 ELF / shell、stdin、分離 stdout/stderr、PTY、退出碼、訊號 |
| 2 互動核心 | SwiftTerm 或替代、真實 PTY、原生鍵盤、方向變更與安全區、Ctrl+C、多工作階段、基本選取與搜尋、ANSI／Unicode 和一個實際本地全螢幕 TUI |
| 3 rootfs 與套件 | 空白首次啟動、跨工作階段與重啟後的持久 rootfs、基本 VFS、apk／pip 安裝與錯誤、Python／Lua／curl／Git／SSH 本地樣本，以及 vim 或 nano 相容性。在宿主不分大小寫的條件下驗證客體同目錄大小寫差異、inode、精確查找、rename、硬連結、持久性。遷移錯誤須保留既有 rootfs。用已知大小的真實映射檢查 `smaps` 以及普通和進階 `top` 的操作。記錄可觀測的離線執行證據與沙盒驗收範圍 |
| 4 手機 UI | 依手機操作需求完成工具列、快捷鍵、字級、手勢、各手機尺寸、iPad 與實體鍵盤驗收 |
| 5 貼上與工作流程 | 4 KiB、64 KiB、256 KiB、1 MiB 大貼上 SHA-256、剪貼簿、Files 持久授權、腳本編輯器、可取消及完整日誌 |
| 6 SSH 與效能 | SSH/SFTP、主機金鑰與憑證管理、Native 加速評估。維持 Linux 語義，效能和資源驗收以同機同工作量的 iSH 為比較基準 |
| 7 回歸、授權與 IPA | 核心、手機 UI、工作流程和資源壓力回歸、第三方授權與相應源碼、開發或 Ad Hoc 簽署 IPA 在非越獄裝置安裝啟動 |

最佳化優先順序為同架構解譯、指令成本、syscall、原生工具、批次渲染、減少資料複製、檔案 I/O、記憶體與熱量。量測先於 Metal、多執行緒與 SIMD。監測 iOS memory pressure、thermal state 及工作階段資源。
