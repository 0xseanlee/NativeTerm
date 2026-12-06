# NativeTerm 檔案來源與夜間測試證據盤點

快照：2026-12-06T09:27:29+08:00；未將本次報告納入統計。盤點的是來源與用途，非每一行程式的正確性覆核。

## 1,410 個檔案與行數從哪裡來

以 `git ls-files -co --exclude-standard -z` 得到 **1,410** 個未被忽略的路徑；其中 Git index 已追蹤 **0** 個。這是待納入 Git 的範圍，不是提交差異，也不是整個磁碟的檔案數。

文字判定：UTF-8 可解碼且沒有 NUL，計算換行與末尾無換行的最後一行；不將 PNG、Mach-O 等二進位換行位元組計成程式碼。檔案不展開符號連結。這些是物理文字行，含空白和註解，並非 LOC 工具的有效程式碼行。

| 分類 | 檔案 | 文字 | 二進位／非 UTF-8 | 符號連結 | 文字行 | 邏輯位元組 |
|---|---:|---:|---:|---:|---:|---:|
| App 與 Xcode 專案設定 | 10 | 10 | 0 | 0 | 1,997 | 88,248 |
| 專案測試與建置工具 | 6 | 6 | 0 | 0 | 1,004 | 47,621 |
| 專案維護的第三方核心修補 | 2 | 2 | 0 | 0 | 53 | 1,726 |
| 授權與依賴鎖定檔 | 3 | 3 | 0 | 0 | 720 | 37,132 |
| 文件、規則與 Git 設定 | 13 | 13 | 0 | 0 | 481 | 69,158 |
| 測試證據（docs/logs） | 1,376 | 1,207 | 169 | 0 | 293,932 | 66,292,701 |
| Git 可納入合計 | 1,410 | 1,241 | 169 | 0 | 298,187 | 66,536,586 |

## 完整檢出範圍與忽略的建置樹

只統計一般檔案及符號連結，不循連結。建置樹中的依賴、結果、快取和第三方工具本來就由 `.build/` 排除；以下以路徑分類並核對套件與建置資料來源，沒有將二進位誤算成程式碼。

| 分類 | 一般檔案 | 符號連結 | 邏輯位元組 |
|---|---:|---:|---:|
| Git 可納入範圍 | 1,410 | 0 | 66,536,586 |
| Xcode／Meson 建置產物、快取與輸出（含未簽 IPA） | 15,343 | 12 | 1,312,772,003 |
| 下載的宿主工具與環境 | 19,520 | 3 | 382,361,788 |
| 專案 Git 元資料 | 935 | 0 | 60,009,861 |
| 建置依賴 checkout、套件鏡像與其元資料（LinuxKit／SwiftTerm／swift-argument-parser 等） | 2,540 | 2 | 88,155,285 |
| 第三方 Alpine／BusyBox 封存來源 | 2 | 0 | 6,593,794 |
| 第三方研究 checkout／來源及其探查日誌（八個候選與額外 SwiftTerm 版本） | 38,429 | 4 | 672,608,227 |
| 隔離測試結果、驗證腳本與暫存 | 7,272 | 0 | 538,224,848 |
| 合計 | 85,451 | 21 | 3,127,262,392 |

## 夜間測試證據全量索引

所有 `docs/logs/` 檔案依最上層執行項目彙總。每檔均計數／分類；JSON 均解析，來源組別的 `run.log` 或頂層同名日誌提取成功與失敗標記。表格只列件數與標記，不抄錄原始環境值、日誌內容或金鑰。XCTest 計分以 `summary.json` 全局欄位為準；核心「PASS」為檢查標記數，不混算同一案例的重複文字。僅標「—」不表示跳過或通過，需讀具體檔案。

| 項目 | 檔案 | 主要日誌 PASS / FAIL 或錯誤標記 | XCTest 通過／失敗／跳過 | JSON／PNG 檢查 |
|---|---:|---:|---:|---|
| `nativeterm-device-build.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `nativeterm-simulator-build.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `nativeterm-simulator-packages.log` | 1 | 1/0 | — | JSON 0/0；PNG 0/0 |
| `nativeterm-simulator-smoke.log` | 1 | 1/0 | — | JSON 0/0；PNG 0/0 |
| `nativeterm-unsigned-ipa.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-cross-linker.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-delivery-verification.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-device-before-single-scene.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-elf-and-sdk-evidence.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-environment.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-first-probe.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-ish-app_ish-deps.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-ish-arm64-simulator-build.log` | 1 | 0/5 | — | JSON 0/0；PNG 0/0 |
| `phase0-ish-simulator-build.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-linuxkit-simulator-build.log` | 1 | 0/4 | — | JSON 0/0；PNG 0/0 |
| `phase0-linuxkit-simulator-retry.log` | 1 | 0/2464 | — | JSON 0/0；PNG 0/0 |
| `phase0-nativeterm-device-build.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-nativeterm-signing-check.log` | 1 | 0/2 | — | JSON 0/0；PNG 0/0 |
| `phase0-nativeterm-simulator-build.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-nativeterm-simulator-initial.log` | 1 | 1/8 | — | JSON 0/0；PNG 0/0 |
| `phase0-package-dns-initial.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-poc-core-simulator.log` | 1 | 1/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-rcarmo_ios-linuxkit-deps.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-simulator-boot.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-smoke-before-signal.log` | 1 | 1/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-swiftterm-head-retry.log` | 1 | 1/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-swiftterm-host-generator.log` | 1 | 0/3 | — | JSON 0/0；PNG 0/0 |
| `phase0-swiftterm-simulator-build.log` | 1 | 0/1 | — | JSON 0/0；PNG 0/0 |
| `phase0-swiftterm-v1.13-metal.log` | 1 | 1/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-swiftterm-v1.13-simulator.log` | 1 | 0/2 | — | JSON 0/0；PNG 0/0 |
| `phase0-swiftterm-v1.21-metal.log` | 1 | 0/1 | — | JSON 0/0；PNG 0/0 |
| `phase0-swiftterm-v1.21-simulator.log` | 1 | 0/2 | — | JSON 0/0；PNG 0/0 |
| `phase0-upstreams.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-xcode-metal-toolchain.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase0-xiao-zaiyi_ish-arm64-deps.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-cursor.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-final.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-first.log` | 1 | 1/9 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-line-editor.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-proc-poll.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-prompt.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-pty-status.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-simulator-build-retry.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase1-stability.14iQxF` | 12 | 3/2 | — | JSON 3/3；PNG 0/0 |
| `phase1-stability.70rlVd` | 103 | 50/0 | — | JSON 12/12；PNG 0/0 |
| `phase1-stability.CmWJ5k` | 12 | 3/2 | — | JSON 3/3；PNG 0/0 |
| `phase1-stability.EE0xqi` | 12 | 3/2 | — | JSON 3/3；PNG 0/0 |
| `phase1-stability.FdDYb9` | 103 | 50/0 | — | JSON 12/12；PNG 0/0 |
| `phase1-stability.JpAe8f` | 13 | 3/2 | — | JSON 3/3；PNG 0/0 |
| `phase1-stability.LEIbPt` | 103 | 50/0 | — | JSON 12/12；PNG 0/0 |
| `phase1-stability.RHR91d` | 103 | 50/0 | — | JSON 12/12；PNG 0/0 |
| `phase1-stability.WaNzCr` | 12 | 3/2 | — | JSON 3/3；PNG 0/0 |
| `phase1-stability.ZxJ7Lp` | 13 | 4/1 | — | JSON 3/3；PNG 0/0 |
| `phase1-stability.j9XVAD` | 12 | 3/2 | — | JSON 3/3；PNG 0/0 |
| `phase1-stability.o7DefQ` | 103 | 50/0 | — | JSON 12/12；PNG 0/0 |
| `phase2-crash-audit.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase2-first-ui-idle-sample-command.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase2-first-ui-idle-sample.txt` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase2-interaction-audit.log` | 1 | 3/0 | — | JSON 0/0；PNG 0/0 |
| `phase2-session-core-build.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase2-sessions.3oCpQG` | 97 | 9/0 | — | JSON 5/5；PNG 0/0 |
| `phase2-sessions.5yXd82` | 97 | 9/0 | — | JSON 5/5；PNG 0/0 |
| `phase2-sessions.pLY8Ul` | 97 | 9/0 | — | JSON 5/5；PNG 0/0 |
| `phase2-sessions.q7BLcZ` | 34 | 3/0 | — | JSON 3/3；PNG 0/0 |
| `phase2-sessions.tyKyuU` | 97 | 9/0 | — | JSON 5/5；PNG 0/0 |
| `phase2-swiftterm-app-build.log` | 1 | 0/2 | — | JSON 0/0；PNG 0/0 |
| `phase2-ui-build-and-test-first-run.log` | 1 | 1/0 | — | JSON 0/0；PNG 0/0 |
| `phase2-ui-build-and-test-initial.log` | 1 | 0/1 | — | JSON 0/0；PNG 0/0 |
| `phase2-ui.GG2SSo` | 21 | 2/0 | 3/0/0 | JSON 2/2；PNG 14/14 |
| `phase2-ui.GRSjK5` | 21 | 2/0 | 3/0/0 | JSON 2/2；PNG 14/14 |
| `phase2-ui.IjyXU2` | 17 | 1/3 | 1/2/0 | JSON 2/2；PNG 10/10 |
| `phase2-ui.KILbW2` | 21 | 1/2 | 2/1/0 | JSON 2/2；PNG 13/13 |
| `phase2-ui.MX9wqY` | 21 | 2/0 | 3/0/0 | JSON 2/2；PNG 14/14 |
| `phase2-ui.Ndg3wP` | 21 | 2/0 | 3/0/0 | JSON 2/2；PNG 14/14 |
| `phase2-ui.b0MiYD` | 21 | 2/0 | 3/0/0 | JSON 2/2；PNG 14/14 |
| `phase2-ui.dIyXMp` | 20 | 1/2 | 2/1/0 | JSON 2/2；PNG 12/12 |
| `phase2-ui.dt6aj1` | 21 | 2/0 | 3/0/0 | JSON 2/2；PNG 14/14 |
| `phase2-ui.hkVu9e` | 21 | 2/0 | 3/0/0 | JSON 2/2；PNG 14/14 |
| `phase2-ui.i3AtwO` | 3 | 1/3 | 0/0/0 | JSON 2/2；PNG 0/0 |
| `phase2-ui.kOhVvo` | 16 | 1/3 | 0/3/0 | JSON 2/2；PNG 8/8 |
| `phase2-ui.lRUiE8` | 11 | 2/0 | 1/0/0 | JSON 2/2；PNG 6/6 |
| `phase2-ui.zc4cpa` | 9 | 2/0 | 1/0/0 | JSON 2/2；PNG 6/6 |
| `phase3-build-audit.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase3-build.XXXXXX.log` | 1 | 1/2 | — | JSON 0/0；PNG 0/0 |
| `phase3-build.m6y3Uy` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase3-default-storage.log` | 1 | 2/0 | — | JSON 0/0；PNG 0/0 |
| `phase3-host-vfs-case.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |
| `phase3-persistence.2WqtQS` | 5 | 1/2 | 0/1/0 | JSON 2/2；PNG 1/1 |
| `phase3-persistence.MZCg4J` | 13 | 6/0 | 1/0/0 | JSON 2/2；PNG 4/4 |
| `phase3-persistence.SgJXNP` | 11 | 1/2 | 0/1/0 | JSON 2/2；PNG 4/4 |
| `phase3-persistence.aLaoII` | 10 | 1/2 | 0/1/0 | JSON 2/2；PNG 3/3 |
| `phase3-persistence.y2D5bR` | 13 | 5/1 | 1/0/0 | JSON 2/2；PNG 3/3 |
| `phase3-procfs-source.log` | 1 | 0/0 | — | JSON 0/0；PNG 0/0 |

總計 1,376 個證據檔、93 個頂層項目；JSON 142/142 可解析，PNG 168/168 簽章正確。PNG 簽章不代表所有圖像內容已人工複核。

## 保留與整理建議

- **版本控制應保留**：App 原始碼、Xcode 目標／共用 scheme 和套件鎖定檔、建置與測試腳本、已套用修補、LICENSE/第三方聲明、進度與需求。SwiftTerm 本體、LinuxKit checkout、其子模組與研究 checkout 不在這 1,410 個 Git 候選內；用鎖定引用復建，不用把 checkout 放進 Git。
- **必須保全的測試證據**：目前文件直接連結的最新成功及代表性失敗、最小可重現指令、二進位雜湊、平台與編譯器資訊、摘要、必要原始 PTY，以及 iPhone 14 Pro／SE／18 Pro 各一套可證明功能的截圖。特別保留檔名大小寫宿主對照、`top` 缺失依據、簽署阻礙及崩潰時間線。移動前核對連結、雜湊與可還原方式。
- **適合另外封存、不宜直接刪除**：較早輪次的重複大型編譯輸出、重复截圖、guest trace 與原始 XCTest bundle。只有成功確認報告引用替換且封存可還原，再透過精確規則排除輸出；不宜直接整目錄忽略 `docs/logs/`，否則可追溯的既有結果會丟失。
- **不需納入 Git 的可重建資料**：DerivedData、模擬器 build、下載快取、比對上游工作樹、研究編譯產物。現有 `.build/` 規則可維持。兩個舊驗證腳本目前只在 `.build/`，若重現流程仍依賴它們，先用可重現版本取代，再清可重建快取。
- **未執行**：不刪除、不移動、不暫存、不提交、不推送；不逐行審查上游候選，不把模擬器的資料推論成真機結果。

夜間具體結果及根因續見 [PROGRESS.md](PROGRESS.md)、[KNOWN_ISSUES.md](KNOWN_ISSUES.md)；本文件保留首次盤點的歷史統計。
