# Antigravity-ZH

將 Antigravity 桌面用戶端（Windows）的介面切換為繁體中文（預設 `zh-TW`，亦可透過參數指定簡體中文 `zh-CN` 或其他內建語言）。

使用的是用戶端內**自帶的官方中文語言包**，並非機器翻譯詞庫，本儲存庫亦不包含任何翻譯檔案。

> 本專案為非官方工具，與 Google 無關。它會修改用戶端安裝資料夾內的檔案，不在官方支援範圍內，請自行評估後再使用。

> **Mac 使用者**：本儲存庫僅支援 Windows。macOS 可參考社群獨立實驗專案 [jchen0102/Antigravity-Native-ZH](https://github.com/jchen0102/Antigravity-Native-ZH)（由 [@jchen0102](https://github.com/jchen0102) 維護，與本儲存庫無關；在 Apple Silicon 的 2.41.2 上測試可載入內建中文，少量文案如 Knowledge Work、Software Engineering、Remote 仍可能顯示英文）。Windows 使用者直接使用本儲存庫即可。

## 原理

Antigravity 用戶端其實已內建 16 種語言的介面文案（包含繁體中文 `zh-TW` 與簡體中文 `zh-CN`），只是語言切換由伺服器端下發的實驗性開關 `enable-i18n` 控制，目前尚未對一般使用者開放，因此介面固定顯示英文。

語言包與整套介面資源都內嵌於 `resources\bin\language_server.exe` 中。此程式本身支援兩個啟動參數：

- `--locale`：指定介面語言（例如 `zh-TW`、`zh-CN`）
- `--web_bundle_path`：改用指定資料夾內的介面資源，而非內嵌版本

腳本執行的步驟如下：

1. 從 `language_server.exe` 擷取出官方介面資源，存放至 `%LOCALAPPDATA%\antigravity-zh\webui`
2. 在擷取出的 `main.js` 中修改一處，將語言包開關從「跟隨實驗」改為「開啟」
3. 讓用戶端啟動本機 `language_server` 時自動加上 `--locale zh-TW`（或指定語言）與 `--web_bundle_path`

官方語言包檔案本身不做任何修改。

## 使用方式

1. 完全結束 Antigravity：關閉所有視窗，並在右下角系統列圖示上按右鍵 → Quit
2. 下載本儲存庫（Code → Download ZIP）並解壓縮
3. 雙擊 `一鍵安裝繁體中文.cmd`（預設安裝繁體中文 `zh-TW`）
4. 重新開啟 Antigravity

第一次執行時可能會出現 Windows SmartScreen 提示，請點選「其他資訊」→「仍要執行」。

若想還原為英文介面，雙擊 `一鍵恢復英文.cmd` 即可。

## 適用範圍

- Windows 10 / 11（64 位元）
- Antigravity 桌面用戶端（不適用於瀏覽器網頁版）
- 於 Antigravity 2.41.1 / 2.42.0 驗證通過
- 全程離線執行，無須安裝 Node.js 或 Python，僅使用系統內建的 PowerShell

腳本開始前會先進行檢查。若目前版本沒有對應語言包、不支援所需參數，或程式碼結構不符，將會直接停止並提示，不會更動用戶端檔案。

## 修改了哪些檔案

| 位置 | 變動內容 |
| --- | --- |
| `resources\app.asar` | 解包為 `resources\app` 資料夾，原檔更名為 `app.asar.orig-zh` 作為備份 |
| `resources\app\dist\languageServer.js` | 插入一小段程式碼，為本機啟動的 `language_server` 加上兩個啟動參數 |
| `%LOCALAPPDATA%\antigravity-zh\webui` | 新增資料夾，存放擷取出的官方介面資源 |

不會更動的項目：

- `Antigravity.exe` 與 `language_server.exe`（數位簽章保持有效）
- 對話紀錄、登入狀態、專案設定
- Windows 登錄檔、開機啟動項、工作排程

執行解除安裝腳本即可將上述變動完整還原。

## 已知情況

- **用戶端更新後會變回英文**：重新雙擊 `一鍵安裝繁體中文.cmd` 即可，腳本會依據新版本重新擷取官方語言包。
- **WSL 與遠端 SSH 視窗維持英文**：參數僅套用於本機的 `language_server`，因為介面資源資料夾在遠端主機上不存在。
- **少量文案仍顯示英文**：官方語言包中有部分詞條與英文原文相同，新版本新增的文案也可能尚未完成翻譯。
- **專案名稱、模型名稱、程式碼、終端機輸出不會翻譯。**
- 若先前曾安裝過其他中文化工具，建議先解除安裝再使用本工具，以免互相衝突。

## 安全性設計

- 所有檔案皆先於暫存資料夾內產生並完成驗證，最後一步才進行切換。若中途失敗會回復至執行前的狀態，用戶端仍可正常啟動。
- 備份始終與目前用戶端版本一致：更新後重新安裝會更新備份；解除安裝時若偵測到用戶端已更新，會保留新版檔案，不會以舊備份覆蓋。
- 若備份版本與目前用戶端不一致，安裝程式會拒絕繼續執行。
- 腳本全程不連網、不下載任何外部檔案，所有資源皆取自本機已安裝的用戶端。

## 目錄結構

```
一鍵安裝繁體中文.cmd
一鍵恢復英文.cmd
使用說明.txt
tools\
  common.ps1        安裝與解除安裝共用函式
  install-zh.ps1    安裝腳本（預設 zh-TW）
  uninstall-zh.ps1  解除安裝與還原腳本
```

亦可直接於 PowerShell 中執行，支援自訂安裝路徑與切換其他內建語言（例如 `zh-TW`、`zh-CN`、`ja`、`ko` 等）：

```powershell
# 指定安裝路徑（預設繁體中文 zh-TW）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\install-zh.ps1 -AppDir "D:\Apps\Antigravity"

# 改為安裝簡體中文
powershell -NoProfile -ExecutionPolicy Bypass -File tools\install-zh.ps1 -Locale zh-CN
```

## 致謝

本專案 Fork 自 [a3974892-cmd/Antigravity-ZH](https://github.com/a3974892-cmd/Antigravity-ZH)（原儲存庫基於網友分享的構想與初版腳本改進，確保備份不過期、安裝失敗可自動回滾、不影響 WSL 與遠端 SSH，以及程序退出偵測涵蓋系統列背景程序）。本儲存庫在其基礎上進一步加入繁體中文（`zh-TW`）預設支援、自訂語言代碼（`-Locale`）、Antigravity 2.42.0 相容性修正，並將文件與終端機介面全面改為台灣繁體中文。

## 免責聲明

本工具僅供個人學習與自用。Antigravity 為 Google 的產品與商標，介面文案之著作權歸 Google 所有。使用本工具所造成的任何問題概由使用者自行承擔。
