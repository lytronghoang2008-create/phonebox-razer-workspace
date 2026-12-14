param(
    [switch]$ResetConfig
)
$ErrorActionPreference = 'Stop'

$src = Split-Path -Parent $MyInvocation.MyCommand.Path
$localRoot = Join-Path $env:LOCALAPPDATA 'PhoneBox'
# Official PhoneBox AppPaths.InstallDir is %LOCALAPPDATA%\PhoneBox\app
$dest = Join-Path $localRoot 'app'
$cfgDir = Join-Path $env:APPDATA 'PhoneBox'

Write-Host '[1/5] Stopping any running PhoneBoxAgent...' -ForegroundColor Cyan
Get-Process -Name 'PhoneBoxAgent' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 800

Write-Host "[2/5] Installing PhoneBoxAgent.exe to $dest (replacing old version)..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item -Force (Join-Path $src 'PhoneBoxAgent.exe') (Join-Path $dest 'PhoneBoxAgent.exe')
Copy-Item -Force (Join-Path $src 'e_sqlite3.dll') (Join-Path $dest 'e_sqlite3.dll')
Copy-Item -Force (Join-Path $src 'THIRD-PARTY-NOTICES.txt') (Join-Path $dest 'THIRD-PARTY-NOTICES.txt')

# Clean up stray binary from earlier folder layout if present
$strayExe = Join-Path $localRoot 'PhoneBoxAgent.exe'
if (Test-Path $strayExe) { Remove-Item -Force $strayExe -ErrorAction SilentlyContinue }

$extDest = Join-Path $localRoot 'browser-extension'
if (Test-Path $extDest) { Remove-Item -Recurse -Force $extDest }
Copy-Item -Recurse -Force (Join-Path $src 'browser-extension') $extDest

Write-Host '[3/5] Preparing Razer Neon v2 config...' -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
$marker = Join-Path $cfgDir '.neon-v2-migrated'
if (Test-Path $marker) { Remove-Item -Force $marker -ErrorAction SilentlyContinue }
if ($ResetConfig) {
    $cfgFile = Join-Path $cfgDir 'config.json'
    if (Test-Path $cfgFile) {
        $bak = Join-Path $cfgDir ("config.backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".json")
        Move-Item -Force $cfgFile $bak
        Write-Host "Backed up old config.json to $bak" -ForegroundColor Yellow
    }
}

Write-Host '[4/5] Updating Start Menu & Startup shortcuts...' -ForegroundColor Cyan
try {
    $ws = New-Object -ComObject WScript.Shell
    $startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\PhoneBox.lnk'
    $sc = $ws.CreateShortcut($startMenu)
    $sc.TargetPath = Join-Path $dest 'PhoneBoxAgent.exe'
    $sc.WorkingDirectory = $dest
    $sc.Save()

    $startupLnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\PhoneBox.lnk'
    if (Test-Path $startupLnk) {
        $sc2 = $ws.CreateShortcut($startupLnk)
        $sc2.TargetPath = Join-Path $dest 'PhoneBoxAgent.exe'
        $sc2.WorkingDirectory = $dest
        $sc2.Save()
    }
} catch {
    Write-Host "Shortcut update skipped: $_" -ForegroundColor DarkYellow
}

Write-Host '[5/5] Starting PhoneBox Razer Neon v2...' -ForegroundColor Green
Start-Process -FilePath (Join-Path $dest 'PhoneBoxAgent.exe') -WorkingDirectory $dest
Start-Sleep -Seconds 2

Write-Host ''
Write-Host '=== PHONEBOX RAZER NEON v2 INSTALLED SUCCESSFULLY ===' -ForegroundColor Green
Write-Host "Install folder : $dest"
Write-Host 'Panel UI       : http://127.0.0.1:8765/panel/'
Write-Host 'Settings PC    : http://127.0.0.1:8765'
Write-Host "Extension path : $extDest"
Write-Host ''
Write-Host 'Opening Razer Neon Panel in your browser...' -ForegroundColor Cyan
Start-Process 'http://127.0.0.1:8765/panel/'
