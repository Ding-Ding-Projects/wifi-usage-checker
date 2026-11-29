# Changelog

## 0.1.4

- Add a read-only collector health command with independent Startup registration, worker identity and heartbeat freshness.
- Distinguish stopped, missing, stale and unverifiable worker states.

## 0.1.3

- Report and export per-application totals across committed UTC history hours.
- Identify missing hours and keep recorded zero-traffic intervals distinct.

## 0.1.2

- Publish the unsigned Squirrel.Windows installer and phone-size guide after the main branch passes its publication-language scan.
- Bind the release tag and package to the scanned commit and verify the downloadable attachments against their SHA-256 manifest.
- Keep the existing local collector tests available separately from production packaging.

- 主分支通過發布用字掃描之後，自動發布未簽署嘅 Squirrel.Windows 安裝檔同手機版指南。
- 將發布標籤同套件綁定到已掃描嘅提交，並用 SHA-256 清單驗證下載附件。
- 本機收集器測試同正式打包分開，可以照常執行。

## 0.1.1

- Add an unsigned Squirrel.Windows installer with a native launcher and bundled Git.
- Publish a phone-size guide with a linked table of contents and the prepared wiki.
- Preserve the local hourly history separately from the program installation.

- 加入未簽署嘅 Squirrel.Windows 安裝檔、啟動程式同內置 Git。
- 加入適合手機閱讀嘅指南，包含可點擊目錄同準備好嘅 wiki。
- 每小時用量紀錄同安裝目錄分開保存。
