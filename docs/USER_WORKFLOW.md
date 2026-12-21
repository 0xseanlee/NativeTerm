# 使用者工作流程

## 初版腳本與 Files

1. 在終端右上角的「⋯」開啟 **Scripts & output**。用 **Paste** 貼入多行腳本，或用 **Import** 選取 Files 中的 UTF-8 文字或 `.sh`。未選取文字時，編輯器外的 **Paste** 會替換編輯器內容。點 **Run** 後由共享 Alpine rootfs 的本地 `/bin/sh` 執行，腳本工作從 `/` 啟動，stdin 在 EOF。需要互動輸入或目前終端的工作目錄時，可直接使用終端，或在腳本內先 `cd`。
2. **stdout**／**stderr** 分別預覽最近 32 KiB，程式實際寫出的位元組持續保存。**Copy** 複製目前所選串流的完整 UTF-8 內容，至多 8 MiB。更大的內容或非文字資料可用 **Save log** 透過 Files 匯出原始檔。**Cancel** 可停止腳本工作，已寫出的日誌會留存。工作記錄位於 App 沙盒 `Documents/Terminals/<引擎 UUID>/<工作 UUID>/`，包含 `stdout.log`、`stderr.log`、`result.json`。介面可取回本次開啟 App 期間最近一個腳本工作的輸出。
3. **Export** 將編輯器內容另存到所選位置。**Import** 讀取選取的副本，編輯與執行都在 App 內進行。初版提供檔案選擇與另存，資料夾授權持久化與掛載仍待開發。

## Phase 2 互動核心

點工具列的鍵盤按鈕可顯示或隱藏鍵盤。雙點終端文字以選取，按系統選單的 Copy 或工具列的複製按鈕。點放大鏡後輸入文字，用上下箭頭跳到前一筆或下一筆，點關閉回到終端工具列。搜尋範圍為目前工作階段的 SwiftTerm 可捲動歷史。

## Phase 3 本地 Alpine

第一次開啟終端會安裝內附的 Alpine 基礎檔案。`cd "$HOME"` 可進入 `/root`，例如在 `~/Documents` 保存腳本與資料。新工作階段和重新開啟 App 後會使用相同的 HOME 與已安裝套件。需要其他工具時，可在終端用 `apk add` 安裝。Python 套件可用 `pip --target` 指定 HOME 下的安裝目錄，再用 `PYTHONPATH` 載入。

## 手機完整工作流程目標

1. 由終端機畫面選擇工作階段或新增本地 Linux 工作階段。短指令直接輸入，鍵盤上緣的可捲動快捷鍵提供 Escape、Tab、Ctrl、Alt 和方向鍵。
2. 在 ChatGPT 和 NativeTerm 間交換資料。對大型 Python heredoc 或 Shell 腳本，使用者可原始貼上、貼入全螢幕腳本編輯器，或確認後執行。也可用客體工具從 GitHub raw 下載指定腳本。
3. Shell 管線與重新導向在 Linux 客體內遵守該 Shell 的輸入、輸出和退出狀態。工作進行時即時顯示 stdout 與 stderr，磁碟持續記錄。使用者可以中斷工作，並取得中斷前已寫入的內容。
4. 複製選取文字、最近指令的 stdout、stderr、完整工作階段或指令文字。一般指令空 stdout 保留空輸出的語義。掃描流程可明確選擇無結果時寫入 `NO result`。
5. 從 Files 授權所需資料夾，在終端開啟該工作目錄並看到對應的客體路徑。再次啟動時依儲存的授權恢復，授權失效時提示重新選取。
6. 編輯器提供載入、儲存、草稿自動保存、執行選取區段和整份腳本。回到 Terminal 時保留草稿。SSH 與 Native 工作階段各有明確標示。

## 剪貼簿範例

終端在前景時可透過 `/dev/clipboard` 讀寫 UTF-8 文字。預設仍為明確匯入模式：在「⋯ → Clipboard → Read clipboard into guest」或腳本頁使用 Paste／Copy，再讀取已授權快照。若要像 iSH 一樣直接讀取外部 App 剛複製的內容，在「⋯ → Clipboard → Allow direct clipboard reads」確認一次；設定會保留，亦可隨時取消。開啟後，每次唯讀 open 會在主執行緒請求目前系統剪貼簿，尊重 iOS 貼上授權；不會自動監聽剪貼簿，也不允許背景讀取。拒絕授權、離開前景或等待逾時會回傳 Permission denied；若剛同意系統提示仍失敗，可回到前景重試。注意只應對信任的 Linux 程式開啟此模式。App 離開前景時仍清除明確匯入的副本。

```sh
printf '%s\n' '繁體中文' >/dev/clipboard
python3 - <<'PY' >/dev/clipboard
import json
print(json.dumps({"結果": "完成"}, ensure_ascii=False))
PY
```

剪貼簿文字上限為 8 MiB，包含 UTF-8、JSON 及多行。空寫入保留現有剪貼簿。掃描工作可自行寫入 `NO result`。

## 背景定位 /dev/location

只有在你明確執行下列指令時才會要求 iOS 定位授權，並在開啟的讀取端存在期間持續定位：

```sh
cat /dev/location >/dev/null &
```

停止時以 `kill` 終止該程序，或在前景執行 `cat /dev/location` 並按 Ctrl+C。關閉最後一個 `/dev/location` 讀取端就會停止定位更新。權限可在 iOS「設定 → 隱私權與安全性 → 定位服務 → NativeTerm」變更。裝置會向讀取端提供實際座標，請勿將輸出傳送到不信任的程式。需要 iOS 授權、背景定位可用及應用未遭系統終止；**不保證永久背景執行**。實機行為仍待驗證。

## BLE
在 ⋯ → Advanced → Enable BLE 啟用所有本機工作階段的前景存取。只在信任目前腳本時開啟。依序用 `ble scan`、`ble connect <iOS UUID>`、`ble services`、`ble read 2A26`、`ble disconnect`。讀取需裝置支援。操作非同步，稍後用 `ble status` 查看最新快照。重新掃描會中斷連線。切入背景或選 Disable BLE 時清除原生快照，終端歷史仍保留。若已有 /usr/bin/ble 不覆蓋。

## BLE 21
前景授權於本次 NT 執行期間恢復。背景清空結果並停止連線及掃描。ble enable 需確認，ble disable 取消。ble connected [服務 UUID] 按服務查詢系統已連線裝置，非完整配對清單。ble scan -v --sort [--xiaomi] 顯示廣播欄位，品牌僅推測。ble info UUID 查看記錄，ble rssi UUID 追蹤廣播 10 秒或讀取一次已連線裝置訊號。升級僅替換原版 Build 20 指令。Shell 語法檢查通過，實機待驗證。
