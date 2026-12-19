param(
    [string]$AppDir = '',
    [string]$WorkDir = '',
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'Antigravity 中文介面 - 解除安裝'

. (Join-Path $PSScriptRoot 'common.ps1')

if (-not $WorkDir) { $WorkDir = Join-Path $env:LOCALAPPDATA 'antigravity-zh' }

Write-Host ''
Write-Host '=========================================' -ForegroundColor Cyan
Write-Host '  Antigravity 中文介面（解除安裝與還原）' -ForegroundColor Cyan
Write-Host '=========================================' -ForegroundColor Cyan
Write-Host ''

function Test-ZhTraces {
    param([string]$Dir)
    $res = Join-Path $Dir 'resources'
    foreach ($name in @('app.asar.orig-zh', 'app.asar.disabled-i18npatch', 'app.zh-staging', 'app.zh-old')) {
        if (Test-Path (Join-Path $res $name)) { return $true }
    }
    $app = Join-Path $res 'app'
    return ((Test-Path $app) -and (Test-ZhAppDir $app))
}

if (-not $AppDir) {
    $dirs = @(Get-InstallDirs)
    if ($dirs.Count -eq 0) { Done $false '[失敗] 找不到 Antigravity 安裝資料夾。' }
    $patched = @($dirs | Where-Object { Test-ZhTraces $_ })
    if ($patched.Count -eq 0) {
        if (Test-Path $WorkDir) { Remove-Item $WorkDir -Recurse -Force -ErrorAction SilentlyContinue }
        Done $true '未發現中文化變動，用戶端已是官方原狀，無須還原。'
    }
    $AppDir = Select-InstallDir $patched
}

$AppDir = $AppDir.Trim().Trim('"').Trim().TrimEnd('\')
$ResDir     = Join-Path $AppDir 'resources'
$AsarPath   = Join-Path $ResDir 'app.asar'
$AsarSaved  = Join-Path $ResDir 'app.asar.orig-zh'
$AsarOld    = Join-Path $ResDir 'app.asar.disabled-i18npatch'
$UnpackDir  = Join-Path $ResDir 'app'
$StagingDir = Join-Path $ResDir 'app.zh-staging'
$OldAppDir  = Join-Path $ResDir 'app.zh-old'

Write-Host ("· 安裝路徑：{0}" -f $AppDir) -ForegroundColor DarkGray

if (-not (Wait-AppExit $AppDir)) {
    Done $false '[失敗] 用戶端尚未結束，檔案被佔用。結束後請重新雙擊本腳本。'
}

if (Test-Path $AsarPath) {
    # 有 app.asar 時用戶端載入的就是它（首次安裝中斷，或用戶端已更新），
    # 保留它並清除本工具留下的檔案。舊備份屬於舊版本，不可用來覆蓋。
    Write-Host '· 目前的 app.asar 為用戶端原檔，予以保留' -ForegroundColor DarkGray
    foreach ($bk in @($AsarSaved, $AsarOld)) {
        if (Test-Path $bk) {
            Remove-Item $bk -Force
            Write-Host ("· 已刪除過期備份 {0}" -f (Split-Path $bk -Leaf)) -ForegroundColor DarkGray
        }
    }
    if (Test-Path $UnpackDir) {
        if (Test-ZhAppDir $UnpackDir) {
            Remove-Item $UnpackDir -Recurse -Force
            Write-Host '· 已刪除解包資料夾 resources\app' -ForegroundColor DarkGray
        } else {
            Write-Host '· resources\app 並非本工具產生，未予刪除（用戶端不會載入它）' -ForegroundColor Yellow
        }
    }
} else {
    $backup = $null
    if (Test-Path $AsarSaved) { $backup = $AsarSaved }
    elseif (Test-Path $AsarOld) { $backup = $AsarOld }
    if (-not $backup) {
        Done $false '[失敗] 找不到可還原的 app.asar，用戶端可能不完整，請重新安裝 Antigravity。'
    }

    $bkVer  = Get-AsarVersion $backup
    $exeVer = Get-ClientVersion $AppDir
    if ($bkVer -and $exeVer -and -not $exeVer.StartsWith($bkVer)) {
        Write-Host ("· 注意：備份的 app.asar 版本（{0}）與用戶端（{1}）不一致，還原後若有異常請重新安裝 Antigravity。" -f $bkVer, $exeVer) -ForegroundColor Yellow
    }

    # 先將 app.asar 放回，再刪除 app 資料夾：中途失敗用戶端仍可啟動
    Move-Item $backup $AsarPath
    Write-Host '· 已還原原始 app.asar' -ForegroundColor DarkGray
    if (Test-Path $UnpackDir) {
        Remove-Item $UnpackDir -Recurse -Force
        Write-Host '· 已刪除解包資料夾 resources\app' -ForegroundColor DarkGray
    }
}

foreach ($d in @($StagingDir, $OldAppDir)) {
    if (Test-Path $d) { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue }
}

if (Test-Path $WorkDir) {
    Remove-Item $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '· 已清理中文化工作目錄' -ForegroundColor DarkGray
}

Done $true '已還原為官方英文介面，重新開啟 Antigravity 即可。'
