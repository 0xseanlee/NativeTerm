# iSH 工作痛點

| 使用者回報 | NativeTerm 驗收 |
| --- | --- |
| 約 4096 bytes 的單次貼上限制影響 heredoc、數千行腳本與 ChatGPT 資料交換 | 4 KiB、64 KiB、256 KiB、1 MiB 多行貼上均比對 SHA-256 與位元組數，保留繁中、換行、空白和字元 |
| 長時間執行要等結束才看到結果，輸出可能難以取回 | 執行中串流，落盤完整日誌，顯示已耗時間和退出碼，中斷後可複製 |
| 需要 `>/dev/clipboard`、獨立 stdout 和 stderr 複製、大量 UTF-8 | 驗證明確的複製目標及客體裝置行為，將 PTY 畫面與個別資料流分開 |
| 無結果時想用 `NO result` 覆蓋剪貼簿 | 由特定掃描工作流程選擇 |
| 每次使用 Files 目錄會重新 mount | 儲存 security-scoped bookmark 並驗證 App 重啟後恢復 |
| 手機畫面與鍵盤空間有限 | 終端置中，配置暫時性工作階段選單、簡短工具列和可捲動按鍵 |

`fs/tty.h` 在目前的 iSH 衍生核心內使用 4096-byte 佇列，`fs/tty.c` 的寫入可能部分完成或遇到 `EAGAIN`。這是有界佇列的證據。使用者遇到的單次限制仍需透過固定版本的完整貼上路徑重現。見 [ios-linuxkit tty 原始碼](https://github.com/rcarmo/ios-linuxkit/blob/d23ae89c0c3302e175879d20bbcc4136ff16021d/fs/tty.c)。
