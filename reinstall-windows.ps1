<#
.SYNOPSIS
  Go ban PhoneBox cu tren Windows va cai ban moi (Razer Neon + Workspace Switcher).
.EXAMPLE
  .\reinstall-windows.ps1                     # Go agent cu (giu settings cu), cai agent moi
  .\reinstall-windows.ps1 -Purge              # Go sach ca settings cu de lay trang mac dinh moi (co san Workspace)
  .\reinstall-windows.ps1 -Autostart -Apk     # Cai agent moi + tu khoi dong + go & cai lai APK moi qua USB
  .\reinstall-windows.ps1 -Purge -Apk         # Cai moi sach ca PC lan dien thoai Android
#>
param(
    [switch]$Purge,
    [switch]$Apk,
    [switch]$Autostart,
    [string]$Serial
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$appDir = Join-Path $env:LOCALAPPDATA 'PhoneBox\app'
$cfgDir = Join-Path $env:APPDATA 'PhoneBox'
$srcDir = Join-Path $here 'win-x64'
$exeSrc = Join-Path $srcDir 'PhoneBoxAgent.exe'

if (-not (Test-Path -LiteralPath $exeSrc)) {
    throw "Khong tim thay $exeSrc. Hay giai nen day du goi PhoneBox-0.11.3-Razer-Workspace-win-x64.zip truoc khi chay script."
}

Write-Host '==> 1. Dung PhoneBox Agent dang chay...'
Get-Process PhoneBoxAgent, DeskAgent -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 600

Write-Host '==> 2. Go ban PhoneBox hien tai tren Windows...'
$unins = Join-Path $appDir 'unins000.exe'
if (Test-Path -LiteralPath $unins) {
    Write-Host "    Chay trinh go cai dat Inno Setup ($unins)..."
    Start-Process -FilePath $unins -ArgumentList '/VERYSILENT', '/NORESTART' -Wait
    Start-Sleep -Milliseconds 500
}
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'PhoneBox.lnk') -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'PhoneBox.lnk') -ErrorAction SilentlyContinue
Remove-Item (Join-Path $env:LOCALAPPDATA 'PhoneBox') -Recurse -Force -ErrorAction SilentlyContinue

if ($Purge) {
    Write-Host "    Dang xoa cau hinh cu tai $cfgDir (-Purge)..."
    Remove-Item $cfgDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "==> 3. Cai dat ban PhoneBox moi vao $appDir..."
New-Item -ItemType Directory -Path $appDir -Force | Out-Null
foreach ($file in @('PhoneBoxAgent.exe', 'e_sqlite3.dll', 'THIRD-PARTY-NOTICES.txt')) {
    $p = Join-Path $srcDir $file
    if (Test-Path -LiteralPath $p) {
        Copy-Item -LiteralPath $p -Destination $appDir -Force
    }
}

$exeDst = Join-Path $appDir 'PhoneBoxAgent.exe'
$programs = [Environment]::GetFolderPath('Programs')
if ($programs -and (Test-Path -LiteralPath $programs)) {
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut((Join-Path $programs 'PhoneBox.lnk'))
    $lnk.TargetPath = $exeDst
    $lnk.WorkingDirectory = $appDir
    $lnk.Description = 'PhoneBox Agent (Razer Neon + Workspace Switcher)'
    $lnk.Save()
}

if ($Autostart) {
    $startup = [Environment]::GetFolderPath('Startup')
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut((Join-Path $startup 'PhoneBox.lnk'))
    $lnk.TargetPath = $exeDst
    $lnk.WorkingDirectory = $appDir
    $lnk.Description = 'PhoneBox Agent (Razer Neon + Workspace Switcher)'
    $lnk.Save()
    Write-Host '    Da bat tu khoi dong cung Windows.'
}

Write-Host '==> 4. Khoi chay PhoneBox Agent moi...'
Start-Process -FilePath $exeDst -WorkingDirectory $appDir
Start-Sleep -Seconds 2
try {
    $info = Invoke-RestMethod 'http://127.0.0.1:8765/api/info' -TimeoutSec 5
    Write-Host "    PhoneBox Agent da chay thanh cong (v$($info.version)) tai http://127.0.0.1:8765"
} catch {
    Write-Warning "    Agent dang khoi dong hoac chay o cong khac 8765. Kiem tra icon khay he thong hoac $env:LOCALAPPDATA\PhoneBox\agent.log"
}

if ($Apk) {
    $apkFile = Join-Path $here 'PhoneBox-0.11.3-razer-workspace.apk'
    if (-not (Test-Path -LiteralPath $apkFile)) {
        throw "Khong tim thay $apkFile"
    }
    $adbCmd = Get-Command adb -ErrorAction SilentlyContinue
    $adb = if ($adbCmd) { $adbCmd.Source } else { $null }
    if (-not $adb) {
        $candidates = @("$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe")
        $wingetPkgs = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Directory -Filter 'Google.PlatformTools*' -ErrorAction SilentlyContinue
        foreach ($pkg in $wingetPkgs) {
            $candidates += (Join-Path $pkg.FullName 'platform-tools\adb.exe')
        }
        $adb = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    }
    if (-not $adb) {
        throw 'Khong tim thay adb.exe. Hay cai Android Platform Tools (winget install Google.PlatformTools) hoac copy file .apk sang dien thoai de cai tay.'
    }

    $adbArgs = @()
    if ($Serial) { $adbArgs += @('-s', $Serial) }

    Write-Host '==> 5. Go ban APK cu tren dien thoai Android va cai APK moi...'
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $adb @adbArgs uninstall net.oxog.phonebox.deskpanel 2>$null | Out-Null
    & $adb @adbArgs install $apkFile
    $adbExit = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($adbExit -ne 0) { throw "adb install that bai (exit code $adbExit)" }
    Write-Host '    Da cai xong APK moi len dien thoai!'
}

Write-Host ''
Write-Host 'HOAN TAT! Nho nap thu muc browser-extension\ vao Chrome/Edge/Brave (Developer mode -> Load unpacked).'
if (-not $Purge) {
    Write-Host 'Luu y: Neu truoc do ban da co cau hinh cu, hay mo Settings (http://127.0.0.1:8765) -> Pages -> Add from template -> chon "Workspace" (hoac chay lai script voi -Purge).'
}
