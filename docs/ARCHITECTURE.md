# 架構

```text
App
  SwiftUI / UIKit ⋅ Terminal View ⋅ Session Manager ⋅ Script Editor ⋅ File Browser ⋅ Settings
Core
  Terminal Renderer ⋅ Input Controller ⋅ Output Controller ⋅ Session Lifecycle ⋅ Execution Router
Engines
  Linux Engine ⋅ Native Engine ⋅ SSH Engine
Services
  Virtual File System ⋅ Clipboard Bridge ⋅ File Access ⋅ Log Manager ⋅ Credential Store ⋅ Resource Monitor
```

## 執行與輸出

每個工作階段的引擎能力獨立報告。預定命令介面傳遞 argv、客體工作目錄、環境、stdin byte stream、resize、cancel 和 exit event。兩類終端傳輸需要各自定義：

| 傳輸 | 語義 |
| --- | --- |
| 互動 PTY | stdin/stdout/stderr 預設共用 slave，主端可接收完整螢幕流，支援 TUI 與前景 process group |
| 可複製的命令執行 | stdout/stderr 兩個獨立 fd 與各自的 byte log。輸出時間線可建立帶 channel tag 的畫面預覽 |

初版腳本頁以資料檔傳遞完整 UTF-8 內容。在同一 Alpine 掛載內，獨立客體 session 以 `/bin/sh` 開啟暫存腳本，stdin 接到 EOF。stdout 和 stderr 各連接到沙盒的日誌檔，介面取所選檔案的 32 KiB 尾段。腳本退出後保存狀態及耗時，取消時向同 SID 的程序送出訊號。這條路徑與互動 PTY 一起保留，各自有實測輸出。

PTY 已合流的歷史無法還原個別通道。若互動 Shell 也要複製最近命令的純 stdout，需要 Shell 明確協作並標示捕獲模式，例如由編輯器發送可記錄的命令。TUI 和捕獲命令需各有驗收。

Input Controller 接收 UTF-8 資料及明確貼上模式。大貼上在主執行緒以外排隊，按已接收 byte count 更新 offset，遇到短寫或 `EAGAIN` 等待可寫。檔案路徑可提供避開 canonical 長行限制的逐 byte 匯入。測試區分 PTY 正常行規則與原始 bytes 模式。Output Controller 將每路 byte stream 落盤，對 renderer 發送有界批次。記錄 I/O 失敗與取消。UI 收到一系列具生命週期和通道標記的事件。

## 核心與服務邊界

- Linux Engine 以固定提交的 ios-linuxkit 解譯器為候選。以小型 Objective-C/C 邊界存取 `mount_root`、`do_execve`、客體 fd、`task_start`、`exit_hook`、`pty_open_fake`。Linux 的 PID、fd、根目錄和 tty 狀態在同一 App process。Phase 1 的固定樣本共用該次 App 啟動的暫存 fakefs，依序建立 guest shell。每個被觀察的 guest PID 有自己的退出通知，每個 PTY 有自己的原始日誌。PTY 尺寸變更先在 tty lock 下更新尺寸，釋放 lock 後再向前景程序組發出 `SIGWINCH`。
- 一般終端以 `Library/Application Support/NativeTerm/Alpine-case-v1` 保存 fakefs `data/` 與 SQLite `meta.db`。客體名稱以位元組比對，宿主使用小寫 ASCII 名稱。其餘名稱使用帶保留前綴的 SHA-256 鍵，目錄列舉和開啟的目錄路徑經 SQLite 反查。inode 和連結仍依 Linux 客體 metadata。多個工作階段共用此掛載，App 重啟再掛載同一份資料。
- 首次安裝與舊版 `Alpine` 遷移均在同層暫存，再以 `RENAME_EXCL` 發佈。遷移先複製 SQLite 主檔和 WAL，在暫存恢復資料庫。逐項比對宿主實際列出的名稱、客體 metadata 與連結關係，檢出舊版名稱收合或不完整資料時停止。舊版資料保存在原路徑，遷移後資料和硬連結存於新版根目錄。格式化的宿主名稱屬於 App 內部路徑，編碼掛載拒絕上游的 raw host bind。模擬器測試使用各自的 UUID 路徑和證據目錄。
- 客體 `/proc/<pid>/smaps` 使用 ARM64 頁表和 lazy reservation，按客體位址與權限列出虛擬範圍。 `Rss` 依 Darwin `mincore` 的宿主駐留狀態折算至客體映射。宿主分頁較大時，駐留觀察的最細單位是宿主分頁。比例記憶體、交換及共享／私有髒頁明細尚缺少可靠統計來源。[XNU mincore 旗標](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/mman.h) · [SQLite WAL 檔案](https://www.sqlite.org/wal.html)
- 附帶的 `top` 是由客體 BusyBox shell 執行的命令。普通畫面使用 Alpine BusyBox 的單次採樣，進階畫面從客體 `smaps` 讀取程序統計。App 只將該檔暴露在 `/.nativeterm-tools` 的唯讀客體掛載，從互動 shell 的 PATH 選用。掛載點已存在或資源不可用時沿用 Alpine PATH。套件、套件驗證與持久 rootfs 使用原路徑。此掛載不註冊給 Linux mount syscall。
- Phase 2 使用固定版本的 SwiftTerm UIKit renderer。每個工作階段保有獨立的 `TerminalView` 和客體 PTY。輸入 delegate 把原始位元組送到 guest，畫面 rows/cols 傳到 PTY，Ctrl+C 送入 `0x03`。宿主橋接序列化狀態變更，客體程序可並行執行。關閉時等待該 SID 原有成員回收，再回報關閉狀態。SwiftTerm 接收有界的顯示批次，原始 PTY 日誌與畫面預覽分開。
- 終端介面以 UIKit 的安全區和鍵盤 layout guide 約束 PTY 的視窗大小。compact height 將中斷與鍵盤開關移入頂部單列。搜尋沿用 SwiftTerm 的 scrollback 索引與命中選取，再將 UIKit 的內容偏移移到命中的畫面位置。搜尋列暫時複用頂部空間，保留鍵盤以維持選取的列數。文字選取及按下複製後的系統剪貼簿寫入沿用 SwiftTerm。
- Native Engine 使用獨立環境和工作目錄。若導入 offload，入口須限定精確的可用命令，權限由 App 注入。先跑 stdout/stderr、pipe、env、signal/cancel、truncation、退出碼及 VFS 寫入一致性驗收。
- Files 的具權限 URL 生命周期與客體掛載分離。初版以選擇器匯入腳本副本並匯出腳本或日誌。後續資料夾橋接的範圍依使用者授權，應公開客體掛載點與來源。Bookmark 過期、搬移或撤銷時重新解析或請使用者授權。
- Clipboard Bridge 在前景以主執行緒寫入系統剪貼簿。預設客體讀取由使用者動作提供的文字快照，離開前景便清除。使用者可明確開啟持久化的直接讀取設定；此時唯讀 open 會在前景主執行緒向系統請求目前剪貼簿，保留 iOS 授權並限制等待時間，不在背景監聽或讀取。寫入只保留有效的非空 UTF-8，來源 stdout 和 stderr 可分別選擇，同裝置寫入使用 `localOnly`。
- 資料保留時記住日誌路徑、退出狀態與時間。使用有限的記憶體 ring buffer，支援長期保存的磁碟配額政策。Resource Monitor 在適當階段接收 memory-pressure 通知和 `ProcessInfo.thermalState`，回應方式以實測為準。
- SSH 主機連線和主機金鑰由 SSH Engine 管理。金鑰和密碼在 Keychain，終端輸出與互動輸入採使用者明確選擇的目的地。

相關公開 API 見 [Apple 的資料夾存取](https://developer.apple.com/documentation/uikit/providing-access-to-directories)、[UIPasteControl](https://developer.apple.com/documentation/uikit/uipastecontrol) 與 [thermalState](https://developer.apple.com/documentation/foundation/processinfo/thermalstate)。
