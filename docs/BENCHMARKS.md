# Benchmark 與驗收證據

Phase 0 和 Phase 1 的模擬器日誌提供功能與建置證據。Phase 1 連續十次啟動新的 App 程序，逐輪核對 tty 程序組、尺寸、退出狀態、重開和原始日誌。測試用時含刻意送出的訊號及等待檢查點，不作為效能基準。實機效能、峰值記憶體、耗電與熱量目前未量測。[模擬器證據](logs/phase1-stability.RHR91d/summary.json)

Phase 2 在三款模擬器各驗證 350 行正常輸出逐行落盤，並在輸出完成後使用歷史搜尋。此次限於有界樣本的完整性和後續 UI 操作。[原始輸出與截圖核對](logs/phase2-interaction-audit.log)

## iPhone 14 Pro 比較設計

1. 固定同一台 A16、iOS build、電量區間、電源模式、網路、可用儲存空間、前景狀態、螢幕亮度和初始 thermal state。記錄 SDK、簽署設定、iSH/NativeTerm 版本、rootfs 和解譯器路徑。
2. 各 app 以等價的 Alpine 套件版本與相同測試檔案執行。安裝測試分冷快取與暖快取，限定同一套件及版本，記錄網路差異。下載、執行與輸出落盤各自計時。
3. 分開收集冷啟動、shell 啟動與 EOF、ARM64 支援測試、CPU（Python fib 或 hash）、syscall/pipe、檔案 I/O、1 MiB 貼上及大量輸出。互動延遲採輸入到畫面更新時間和渲染 FPS，搭配記憶體警告與 thermal 通知。
4. 每個 workload 先判定完整性、退出狀態與是否發生截斷，再採交替順序重複至少 10 次，呈現中位數、p95 和原始樣本。記錄 M4 模擬器和 A16 實機分別的時間、RSS 或 phys_footprint。iOS 記憶體與熱壓力以裝置資訊、Instruments 或可用系統通知留證。
5. 4 KiB、64 KiB、256 KiB、1 MiB 各含 heredoc、繁中、全形、多行與長行。以對等模式保存 guest bytes，再用兩邊 SHA-256 和 byte count 核對。成功條件同時包含無卡死、終端回應、中斷後日誌仍可讀、stderr 與 stdout 各自精確。

實測命令、輸出與原始資料放 [logs](logs/)，時間以實測環境為標籤。上游相對效能數字保留在研究引用。
