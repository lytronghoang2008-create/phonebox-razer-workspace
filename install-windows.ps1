param(
    [switch]$ResetConfig
)
$ErrorActionPreference = 'Stop'

$src = Split-Path -Parent $MyInvocation.MyCommand.Path
$dest = Join-Path $env:LOCALAPPDATA 'PhoneBox'
$cfgDir = Join-Path $env:APPDATA 'PhoneBox'

Write-Host '[1/4] Stopping running PhoneBoxAgent (if any)...' -ForegroundColor Cyan
Get-Process -Name 'PhoneBoxAgent' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 600

Write-Host "[2/4] Installing files to $dest ..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item -Force (Join-Path $src 'PhoneBoxAgent.exe') (Join-Path $dest 'PhoneBoxAgent.exe')
Copy-Item -Force (Join-Path $src 'e_sqlite3.dll') (Join-Path $dest 'e_sqlite3.dll')
Copy-Item -Force (Join-Path $src 'THIRD-PARTY-NOTICES.txt') (Join-Path $dest 'THIRD-PARTY-NOTICES.txt')
$extDest = Join-Path $dest 'browser-extension'
if (Test-Path $extDest) { Remove-Item -Recurse -Force $extDest }
Copy-Item -Recurse -Force (Join-Path $src 'browser-extension') $extDest

if ($ResetConfig) {
    $cfgFile = Join-Path $cfgDir 'config.json'
    if (Test-Path $cfgFile) {
        $bak = Join-Path $cfgDir ("config.backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".json")
        Move-Item -Force $cfgFile $bak
        Write-Host "Backed up old config.json to $bak (fresh Razer Neon default config will be created)." -ForegroundColor Yellow
    }
}

Write-Host '[3/4] Creating Start Menu shortcut...' -ForegroundColor Cyan
try {
    $startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
    $lnk = Join-Path $startMenu 'PhoneBox.lnk'
    $ws = New-Object -ComObject WScript.Shell
    $sc = $ws.CreateShortcut($lnk)
    $sc.TargetPath = Join-Path $dest 'PhoneBoxAgent.exe'
    $sc.WorkingDirectory = $dest
    $sc.Save()
} catch {
    Write-Host "Skipped shortcut creation: $_" -ForegroundColor DarkYellow
}

Write-Host '[4/4] Starting PhoneBoxAgent...' -ForegroundColor Green
Start-Process -FilePath (Join-Path $dest 'PhoneBoxAgent.exe') -WorkingDirectory $dest
Start-Sleep -Seconds 2

Write-Host ''
Write-Host '=== PHONEBOX RAZER NEON v0.11.3 INSTALLED ===' -ForegroundColor Green
Write-Host 'Settings PC    : http://127.0.0.1:8765'
Write-Host 'Panel Preview  : http://127.0.0.1:8765/panel/'
Write-Host "Extension path : $extDest"
Write-Host ''
Write-Host 'Tip: Load unpacked the Extension path above in chrome://extensions (Developer mode ON).'
Write-Host 'Tip: If keeping old config.json, open Settings -> Appearance -> Theme -> Razer Neon, or re-run with -ResetConfig.'
