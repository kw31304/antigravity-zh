param(
    [string]$AppDir = '',
    [string]$WorkDir = '',
    [string]$Locale = 'zh-TW',
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
if ($Locale -notmatch '^[A-Za-z0-9-]+$') {
    Write-Host ("[失敗] 無效的語言代碼：{0}" -f $Locale) -ForegroundColor Red
    exit 1
}
$Host.UI.RawUI.WindowTitle = ("Antigravity 中文介面 ({0}) - 安裝" -f $Locale)

. (Join-Path $PSScriptRoot 'common.ps1')

if (-not $WorkDir) { $WorkDir = Join-Path $env:LOCALAPPDATA 'antigravity-zh' }
$WebUiDir     = Join-Path $WorkDir 'webui'
$WebUiStaging = Join-Path $WorkDir 'webui.new'
$WebUiOld     = Join-Path $WorkDir 'webui.old'

Write-Host ''
Write-Host '=========================================' -ForegroundColor Cyan
Write-Host ("  Antigravity 中文介面（安裝：{0}）" -f $Locale) -ForegroundColor Cyan
Write-Host '  使用用戶端內建的官方語言包' -ForegroundColor Cyan
Write-Host '=========================================' -ForegroundColor Cyan
Write-Host ''

# ---------- 1. 找安裝資料夾 ----------
Write-Host '· 搜尋 Antigravity 安裝位置 …'
if (-not $AppDir) {
    $dirs = @(Get-InstallDirs)
    if ($dirs.Count -eq 0) {
        Done $false '[失敗] 找不到 Antigravity。請確認已安裝桌面用戶端（不適用於瀏覽器版）。'
    }
    $AppDir = Select-InstallDir $dirs
}

$AppDir = $AppDir.Trim().Trim('"').Trim().TrimEnd('\')
$ResDir     = Join-Path $AppDir 'resources'
$AsarPath   = Join-Path $ResDir 'app.asar'
$AsarSaved  = Join-Path $ResDir 'app.asar.orig-zh'
$UnpackDir  = Join-Path $ResDir 'app'
$StagingDir = Join-Path $ResDir 'app.zh-staging'
$OldAppDir  = Join-Path $ResDir 'app.zh-old'
$Unpacked   = Join-Path $ResDir 'app.asar.unpacked'
$LsBin      = Join-Path $ResDir 'bin\language_server.exe'

if (-not (Test-Path $LsBin)) { Done $false ("[失敗] 安裝資料夾不完整：{0}" -f $AppDir) }
Write-Host ("  安裝路徑：{0}" -f $AppDir) -ForegroundColor DarkGray

# ---------- 2. 讓使用者先結束用戶端 ----------
if (-not (Wait-AppExit $AppDir)) {
    Done $false '[失敗] 用戶端尚未結束，檔案被佔用。結束後請重新雙擊本腳本。'
}

# ---------- 3. 先做唯讀檢查：此版本是否支援 ----------
Write-Host '· 檢查用戶端是否支援中文語言包 …'
$helpText = ''
$oldEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    $helpText = (& $LsBin --help 2>&1 | Out-String)
} catch {
    $helpText = ''
} finally {
    $ErrorActionPreference = $oldEap
}

if ($helpText -notmatch '(?m)^\s*-{1,2}locale=' -or $helpText -notmatch '(?m)^\s*-{1,2}web_bundle_path=') {
    Done $false @'
[失敗] 此 Antigravity 版本不支援所需參數，為避免損壞用戶端，已停止執行（未更動任何檔案）。

常見原因：版本過新或過舊。請將用戶端版本號回報給維護者。
'@
}
Write-Host '  參數支援：OK' -ForegroundColor DarkGray

# 客户端同时存在 app.asar 和 app 目录时加载的是 app.asar，所以：
#   有 app.asar        -> 它就是当前版本的原件（首次安装，或客户端更新过）
#   只有 app.asar.orig-zh -> 之前装过汉化，用这份备份重新生成
$fromBackup = $false
if (Test-Path $AsarPath) {
    $SourceAsar = $AsarPath
} elseif (Test-Path $AsarSaved) {
    $SourceAsar = $AsarSaved
    $fromBackup = $true
    $bkVer  = Get-AsarVersion $AsarSaved
    $exeVer = Get-ClientVersion $AppDir
    if ($bkVer -and $exeVer -and -not $exeVer.StartsWith($bkVer)) {
        Done $false ("[失敗] 備份的 app.asar（{0}）與目前用戶端（{1}）版本不一致，未更動任何檔案。請重新安裝 Antigravity 後再執行本腳本。" -f $bkVer, $exeVer)
    }
} else {
    Done $false '[失敗] 安裝資料夾內既沒有 app.asar 也沒有其備份，無法繼續。請重新安裝 Antigravity。'
}

# ---------- 4. 从客户端里抽出官方 Web UI（先放到临时目录） ----------
function Find-Marker {
    param([string]$Path, [string]$Marker, [int64]$StartAt = 0, [int64]$ChunkSize = 16MB)
    $fs = [IO.File]::OpenRead($Path)
    try {
        $len = $fs.Length
        $buf = New-Object byte[] $ChunkSize
        $pos = $StartAt
        $overlap = [Math]::Max(0, $Marker.Length - 1)
        $carry = ''
        $enc = [Text.Encoding]::GetEncoding(28591)   # Latin-1：字节与字符一一对应
        while ($pos -lt $len) {
            $fs.Position = $pos
            $read = $fs.Read($buf, 0, $buf.Length)
            if ($read -le 0) { break }
            $s = $carry + $enc.GetString($buf, 0, $read)
            $i = $s.IndexOf($Marker, [StringComparison]::Ordinal)
            if ($i -ge 0) { return [int64]($pos - $carry.Length + $i) }
            $carry = $s.Substring([Math]::Max(0, $s.Length - $overlap))
            $pos += $read
        }
        return [int64]-1
    } finally { $fs.Dispose() }
}

function Read-At {
    param([string]$Path, [int64]$Offset, [int]$Count)
    $fs = [IO.File]::OpenRead($Path)
    try {
        $fs.Position = $Offset
        $buf = New-Object byte[] $Count
        $n = $fs.Read($buf, 0, $Count)
        if ($n -lt $Count) { return $null }
        return $buf
    } finally { $fs.Dispose() }
}

function Copy-Range {
    param([string]$Path, [int64]$Offset, [int64]$Count, [string]$Dest)
    $fs = [IO.File]::OpenRead($Path)
    try {
        $fs.Position = $Offset
        $out = [IO.File]::Open($Dest, [IO.FileMode]::Create, [IO.FileAccess]::Write)
        try {
            $buf = New-Object byte[] 1MB
            $left = $Count
            while ($left -gt 0) {
                $want = [int][Math]::Min([int64]$buf.Length, $left)
                $n = $fs.Read($buf, 0, $want)
                if ($n -le 0) { break }
                $out.Write($buf, 0, $n)
                $left -= $n
            }
        } finally { $out.Dispose() }
    } finally { $fs.Dispose() }
}

function Remove-Staging {
    foreach ($d in @($StagingDir, $WebUiStaging)) {
        if (Test-Path $d) { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Write-Host '· 從用戶端擷取官方介面資源 …'
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
$zipPath = Join-Path $WorkDir 'webui.zip'

$i18nPos = Find-Marker -Path $LsBin -Marker ("i18n/{0}.json" -f $Locale)
if ($i18nPos -lt 0) {
    Done $false ("[失敗] 此版本未內建 {0} 語言包，無法切換語言（未更動任何檔案）。" -f $Locale)
}

$eocdMarker = 'PK' + [char]5 + [char]6
$searchFrom = [Math]::Max([int64]0, $i18nPos - 20MB)
$zipStart = -1; $zipEnd = -1
while ($true) {
    $p = Find-Marker -Path $LsBin -Marker $eocdMarker -StartAt $searchFrom
    if ($p -lt 0) { break }
    $tail = Read-At -Path $LsBin -Offset $p -Count 22
    if ($tail) {
        $cdSize  = [BitConverter]::ToUInt32($tail, 12)
        $cdOff   = [BitConverter]::ToUInt32($tail, 16)
        $entries = [BitConverter]::ToUInt16($tail, 10)
        if ($entries -gt 0 -and $cdSize -gt 0 -and $cdSize -lt 200MB) {
            $start = $p - $cdSize - $cdOff
            if ($start -ge 0 -and $start -lt $i18nPos) {
                $sig = Read-At -Path $LsBin -Offset $start -Count 4
                if ($sig -and $sig[0] -eq 0x50 -and $sig[1] -eq 0x4B) {
                    $zipStart = $start; $zipEnd = $p + 22
                    break
                }
            }
        }
    }
    $searchFrom = $p + 4
}
if ($zipStart -lt 0) { Done $false '[失敗] 無法定位介面資源包（未更動任何檔案）。' }

Copy-Range -Path $LsBin -Offset $zipStart -Count ($zipEnd - $zipStart) -Dest $zipPath
if (Test-Path $WebUiStaging) { Remove-Item $WebUiStaging -Recurse -Force }
Expand-Archive -Path $zipPath -DestinationPath $WebUiStaging -Force
Remove-Item $zipPath -Force -ErrorAction SilentlyContinue

foreach ($need in @('index.html', 'main.js', ("i18n\{0}.json" -f $Locale))) {
    if (-not (Test-Path (Join-Path $WebUiStaging $need))) {
        Remove-Staging
        Done $false ("[失敗] 擷取結果不完整（缺少 {0}），未更動用戶端。" -f $need)
    }
}
Write-Host '  介面資源：OK' -ForegroundColor DarkGray

# ---------- 5. 打开 i18n 开关 ----------
# 只把 dRe({enabled:<实验开关>, appConfigLocale:...}) 里的 enabled 改成 !0。
# 语言本身由 --locale zh-CN 注入，不需要改 appConfigLocale。
function Set-I18nEnabled {
    param([string]$Path)
    $t = [IO.File]::ReadAllText($Path)

    $searchPos = 0
    while ($true) {
        $idx = $t.IndexOf('appConfigLocale:', $searchPos, [StringComparison]::Ordinal)
        if ($idx -lt 0) { return 'notfound' }
        $searchPos = $idx + 16

        # 向前找到这段对象字面量的 '{'
        $depth = 0; $open = -1
        for ($i = $idx - 1; $i -ge 0; $i--) {
            $ch = $t[$i]
            if ($ch -eq '}') { $depth++ }
            elseif ($ch -eq '{') {
                if ($depth -eq 0) { $open = $i; break } else { $depth-- }
            }
        }
        if ($open -lt 0) { continue }

        # 找到匹配的 '}'
        $p = 0; $b = 0; $cD = 0; $inStr = $false; $q = [char]0; $close = -1
        for ($i = $open + 1; $i -lt $t.Length; $i++) {
            $ch = $t[$i]
            if ($inStr) {
                if ($ch -eq '\') { $i++ }
                elseif ($ch -eq $q) { $inStr = $false }
                continue
            }
            if ($ch -eq '"' -or $ch -eq "'") { $inStr = $true; $q = $ch; continue }
            if ($ch -eq '(') { $p++; continue }
            if ($ch -eq ')') { $p--; continue }
            if ($ch -eq '[') { $b++; continue }
            if ($ch -eq ']') { $b--; continue }
            if ($ch -eq '{') { $cD++; continue }
            if ($ch -eq '}') {
                if ($p -eq 0 -and $b -eq 0 -and $cD -eq 0) { $close = $i; break }
                $cD--; continue
            }
        }
        if ($close -lt 0) { continue }

        $obj = $t.Substring($open + 1, $close - $open - 1)

        # 找顶层的 enabled 属性
        $start = 0; $p = 0; $b = 0; $cD = 0; $inStr = $false; $q = [char]0
        $valStart = -1; $valEnd = -1
        for ($i = 0; $i -le $obj.Length; $i++) {
            $atEnd = ($i -eq $obj.Length)
            if (-not $atEnd) {
                $ch = $obj[$i]
                if ($inStr) {
                    if ($ch -eq '\') { $i++ }
                    elseif ($ch -eq $q) { $inStr = $false }
                    continue
                }
                if ($ch -eq '"' -or $ch -eq "'") { $inStr = $true; $q = $ch; continue }
                if ($ch -eq '(') { $p++; continue }
                if ($ch -eq ')') { $p--; continue }
                if ($ch -eq '[') { $b++; continue }
                if ($ch -eq ']') { $b--; continue }
                if ($ch -eq '{') { $cD++; continue }
                if ($ch -eq '}') { $cD--; continue }
            }
            if ($atEnd -or ($ch -eq ',' -and $p -eq 0 -and $b -eq 0 -and $cD -eq 0)) {
                $seg = $obj.Substring($start, $i - $start)
                $ci = $seg.IndexOf(':')
                if ($ci -ge 0 -and $seg.Substring(0, $ci).Trim() -eq 'enabled') {
                    $valStart = $start + $ci + 1; $valEnd = $i
                    break
                }
                $start = $i + 1
            }
        }
        if ($valStart -lt 0) { continue }
        if ($obj.Substring($valStart, $valEnd - $valStart).Trim() -eq '!0') { return 'already' }

        $absStart = $open + 1 + $valStart
        $absEnd   = $open + 1 + $valEnd
        $new = $t.Substring(0, $absStart) + '!0' + $t.Substring($absEnd)
        [IO.File]::WriteAllText($Path, $new, (New-Object System.Text.UTF8Encoding($false)))
        return 'patched'
    }
}

Write-Host '· 開啟官方語言包開關 …'
$r = Set-I18nEnabled -Path (Join-Path $WebUiStaging 'main.js')
if ($r -eq 'notfound') {
    Remove-Staging
    Done $false @'
[失敗] 此版本的介面腳本結構已變更，找不到語言開關，已停止執行（未更動用戶端）。

這通常代表用戶端版本較新，需要更新中文化腳本。
'@
}
Write-Host ("  main.js：{0}" -f $(if ($r -eq 'already') { '已開啟' } else { '已修改' })) -ForegroundColor DarkGray

# ---------- 6. 在临时目录里生成打好补丁的 app ----------
function Expand-Asar {
    param([string]$AsarPath, [string]$OutDir)
    $bytes = [IO.File]::ReadAllBytes($AsarPath)
    $h = Read-AsarHeader $bytes
    $base = $h.Base

    $stack = New-Object System.Collections.Stack
    $stack.Push([pscustomobject]@{ Node = $h.Header; Dir = $OutDir })
    $count = 0
    while ($stack.Count -gt 0) {
        $cur = $stack.Pop()
        if (-not (Test-Path $cur.Dir)) { New-Item -ItemType Directory -Path $cur.Dir -Force | Out-Null }
        foreach ($prop in $cur.Node.files.PSObject.Properties) {
            $entry = $prop.Value
            $target = Join-Path $cur.Dir $prop.Name
            if ($entry.PSObject.Properties.Name -contains 'files') {
                $stack.Push([pscustomobject]@{ Node = $entry; Dir = $target })
                continue
            }
            if ($entry.PSObject.Properties.Name -contains 'unpacked') { continue }
            $size = [int64]$entry.size
            $off  = [int64]$entry.offset
            if ($size -eq 0) {
                [IO.File]::WriteAllBytes($target, (New-Object byte[] 0))
            } else {
                $buf = New-Object byte[] $size
                [Array]::Copy($bytes, $base + $off, $buf, 0, $size)
                [IO.File]::WriteAllBytes($target, $buf)
            }
            $count++
        }
    }
    return $count
}

# 只给本机直接启动的 language_server 加参数。
# WSL 和远程 SSH 主机上的 language_server 不加：这个路径在那边不存在。
function Add-LsArgsPatch {
    param([string]$DistDir, [string]$WebUiPath, [string]$Locale = 'zh-TW')
    $f = Join-Path $DistDir 'languageServer.js'
    if (-not (Test-Path $f)) { return 'notfound' }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains($PatchMarker)) { return 'already' }

    $anchors = [regex]::Matches($t, '(?m)^([ \t]*)let spawnCmd = exports\.LS_BINARY;')
    if ($anchors.Count -ne 1) { return 'notfound' }
    if ($t -notmatch 'const\s*\{[^}]*\bwsl\b[^}]*\}\s*=\s*options') { return 'notfound' }
    if ($t -notmatch '(?m)^\s*const args = \[') { return 'notfound' }

    $indent = $anchors[0].Groups[1].Value
    $jsPath = ($WebUiPath | ConvertTo-Json)   # 带引号并转义好的 JS 字符串
    $jsLocale = ($Locale | ConvertTo-Json)
    $lines = @(
        "/* $($PatchMarker): 由「Antigravity 中文介面」安裝腳本插入，解除安裝時隨 app 資料夾一併刪除 */",
        'if (!wsl) {',
        '    try {',
        "        const zhWebUi = $jsPath;",
        "        if (require('fs').existsSync(require('path').join(zhWebUi, 'index.html'))) {",
        "            args.push('--locale', $jsLocale, '--web_bundle_path', zhWebUi);",
        '        }',
        '    }',
        '    catch (e) { /* 失敗則維持原狀 */ }',
        '}'
    )
    $block = (($lines | ForEach-Object { $indent + $_ }) -join "`n") + "`n"
    $new = $t.Substring(0, $anchors[0].Index) + $block + $t.Substring($anchors[0].Index)
    [IO.File]::WriteAllText($f, $new, (New-Object System.Text.UTF8Encoding($false)))
    return 'patched'
}

Write-Host '· 產生中文版用戶端檔案 …'
try {
    if (Test-Path $StagingDir) { Remove-Item $StagingDir -Recurse -Force }
    $n = Expand-Asar -AsarPath $SourceAsar -OutDir $StagingDir
    Write-Host ("  解包 {0} 個檔案" -f $n) -ForegroundColor DarkGray
    if (Test-Path $Unpacked) {
        Get-ChildItem $Unpacked -Force | ForEach-Object { Copy-Item $_.FullName $StagingDir -Recurse -Force }
    }
} catch {
    Remove-Staging
    Done $false ("[失敗] 解包 app.asar 發生錯誤：{0}`n未更動用戶端。" -f $_.Exception.Message)
}

$r2 = Add-LsArgsPatch -DistDir (Join-Path $StagingDir 'dist') -WebUiPath $WebUiDir -Locale $Locale
if ($r2 -ne 'patched') {
    Remove-Staging
    Done $false @'
[失敗] 此版本啟動 language_server 的程式碼結構已變更，找不到插入點，已停止執行（未更動用戶端）。

這通常代表用戶端版本較新，需要更新中文化腳本。
'@
}
Write-Host '  language_server 參數：已插入（僅限本機，不含 WSL / 遠端 SSH）' -ForegroundColor DarkGray

foreach ($need in @('package.json', 'dist\main.js', 'dist\languageServer.js', 'dist\lsDefaults.js')) {
    if (-not (Test-Path (Join-Path $StagingDir $need))) {
        Remove-Staging
        Done $false ("[失敗] 解包結果不完整（缺少 {0}），未更動用戶端。" -f $need)
    }
}

# ---------- 7. 切換：到此步驟才實際更動用戶端 ----------
# 順序確保任何一步失敗時用戶端仍可啟動：
#   先就緒 app 資料夾，最後才將 app.asar 更名為備份（更名前用戶端仍載入 app.asar）。
Write-Host '· 套用變更 …'

if (Test-Path $WebUiOld) { Remove-Item $WebUiOld -Recurse -Force }
if (Test-Path $WebUiDir) { Rename-Item $WebUiDir (Split-Path $WebUiOld -Leaf) }
try {
    Rename-Item $WebUiStaging (Split-Path $WebUiDir -Leaf)
} catch {
    if (Test-Path $WebUiOld) { Rename-Item $WebUiOld (Split-Path $WebUiDir -Leaf) }
    Remove-Staging
    Done $false ("[失敗] 無法寫入介面資源資料夾：{0}`n用戶端未被更動。" -f $_.Exception.Message)
}
if (Test-Path $WebUiOld) { Remove-Item $WebUiOld -Recurse -Force -ErrorAction SilentlyContinue }

$movedOldApp = $false
try {
    if (Test-Path $OldAppDir) { Remove-Item $OldAppDir -Recurse -Force }
    if (Test-Path $UnpackDir) {
        Rename-Item $UnpackDir (Split-Path $OldAppDir -Leaf)
        $movedOldApp = $true
    }
    Rename-Item $StagingDir (Split-Path $UnpackDir -Leaf)
} catch {
    if ($movedOldApp -and -not (Test-Path $UnpackDir)) {
        Rename-Item $OldAppDir (Split-Path $UnpackDir -Leaf) -ErrorAction SilentlyContinue
    }
    Remove-Staging
    Done $false ("[失敗] 無法替換 resources\app 資料夾：{0}`n已回復至執行腳本前的狀態。請確認用戶端已完全結束後重試。" -f $_.Exception.Message)
}

if (-not $fromBackup) {
    try {
        # 每次皆以目前的 app.asar 覆蓋舊備份，確保備份與用戶端版本一致
        if (Test-Path $AsarSaved) { Remove-Item $AsarSaved -Force }
        Move-Item $AsarPath $AsarSaved
    } catch {
        Done $false ("[失敗] 無法將 app.asar 更名為備份：{0}`n用戶端仍可正常使用（英文介面）。請確認用戶端已完全結束後重試。" -f $_.Exception.Message)
    }
}

if (Test-Path $OldAppDir) { Remove-Item $OldAppDir -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ''
Write-Host '安裝完成，現在開啟 Antigravity 即為中文介面。' -ForegroundColor Green
Write-Host '（用戶端自動更新後會變回英文，重新雙擊「一鍵安裝繁體中文.cmd」即可。）' -ForegroundColor DarkGray
Write-Host ("工作目錄：{0}" -f $WorkDir) -ForegroundColor DarkGray
if (-not $NoPause) { Read-Host '按 Enter 鍵結束' | Out-Null }
exit 0
