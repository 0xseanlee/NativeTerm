# NativeTerm 專案指引

每個新 Codex 工作階段先讀完以下文件，然後確認最近的實測與待辦。

1. [README.md](README.md)
2. [docs/USER_WORKFLOW.md](docs/USER_WORKFLOW.md)
3. [docs/ISH_PAIN_POINTS.md](docs/ISH_PAIN_POINTS.md)
4. [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md)
5. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
6. [docs/RESEARCH.md](docs/RESEARCH.md)
7. [docs/DECISIONS.md](docs/DECISIONS.md)
8. [docs/BENCHMARKS.md](docs/BENCHMARKS.md)
9. [docs/KNOWN_ISSUES.md](docs/KNOWN_ISSUES.md)
10. [docs/PROGRESS.md](docs/PROGRESS.md)
11. [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md)

以 ARM64 Linux ELF、無 JIT、iOS 裝置簽署與可重現驗收為核心。先驗證真實引擎，再擴充 UI。實測請標示提交、SDK、裝置、條件、命令和結果。原始碼查核、上游聲明、模擬器執行及實機結果屬於不同的證據。

每次修改後更新 `docs/PROGRESS.md`，記錄已完成項目、修改原因、架構決策、實際測試、未解問題及下一步。有新決策或測試則更新對應文件。用 `tee` 保存完整建置及測試日誌，並保留工具原始退出狀態。終端及使用者檔案內容預設只留在裝置。憑證、金鑰、權杖與 Apple 帳號資訊留在系統的授權機制，勿寫入 Git 或文件。

變更依賴時固定提交與來源，核對授權及散布義務。依賴下載、環境和建置產物在 `.build/`。完整長期行為規格以 `docs/REQUIREMENTS.md` 為準。
