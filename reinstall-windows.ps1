<#
.SYNOPSIS
  Gỡ bản PhoneBox cũ trên Windows và cài bản mới (Razer Neon + Workspace Switcher).
.EXAMPLE
  .\reinstall-windows.ps1                     # Gỡ agent cũ (giữ settings cũ), cài agent mới
  .\reinstall-windows.ps1 -Purge              # Gỡ sạch cả settings cũ để lấy bộ trang mặc định mới (có sẵn Workspace)
  .\reinstall-windows.ps1 -Autostart -Apk     # Cài agent mới + tự khởi động cùng Windows + gỡ & cài lại APK mới lên điện thoại USB
  .\reinstall-windows.ps1 -Purge -Apk         # Cài mới sạch cả PC lẫn điện thoại Android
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
    throw "Không tìm thấy $exeSrc. Hãy giải nén đầy đủ gói phonebox-custom-build trước khi chạy script."
}

Write-Host '==> 1. Dừng PhoneBox Agent đang chạy...'
Get-Process PhoneBoxAgent, DeskAgent -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 600

Write-Host '==> 2. Gỡ bản PhoneBox hiện tại trên Windows...'
$unins = Join-Path $appDir 'unins000.exe'
if (Test-Path -LiteralPath $unins) {
    Write-Host "    Chạy trình gỡ cài đặt Inno Setup ($unins)..."
    Start-Process -FilePath $unins -ArgumentList '/VERYSILENT', '/NORESTART' -Wait
    Start-Sleep -Milliseconds 500
}
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'PhoneBox.lnk') -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'PhoneBox.lnk') -ErrorAction SilentlyContinue
Remove-Item (Join-Path $env:LOCALAPPDATA 'PhoneBox') -Recurse -Force -ErrorAction SilentlyContinue

if ($Purge) {
    Write-Host "    Đang xóa cấu hình cũ tại $cfgDir (-Purge)..."
    Remove-Item $cfgDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "==> 3. Cài đặt bản PhoneBox mới vào $appDir..."
New-Item -ItemType Directory -Path $appDir -Force | Out-Null
foreach ($file in @('PhoneBoxAgent.exe', 'e_sqlite3.dll', 'THIRD-PARTY-NOTICES.txt')) {
    $p = Join-Path $srcDir $file
    if (Test-Path -LiteralPath $p) {
        Copy-Item -LiteralPath $p -Destination $appDir -Force
    }
}

$exeDst = Join-Path $appDir 'PhoneBoxAgent.exe'
$programs = [Environment]::GetFolderPath('Programs')
if ($programs -and (Test-Path $programs)) {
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
    Write-Host '    Đã bật tự khởi động cùng Windows.'
}

Write-Host '==> 4. Khởi chạy PhoneBox Agent mới...'
Start-Process -FilePath $exeDst -WorkingDirectory $appDir
Start-Sleep -Seconds 2
try {
    $info = Invoke-RestMethod 'http://127.0.0.1:8765/api/info' -TimeoutSec 5
    Write-Host "    PhoneBox Agent đã chạy thành công (v$($info.version)) tại http://127.0.0.1:8765"
} catch {
    Write-Warning "    Agent đang khởi động hoặc chạy ở cổng khác 8765. Kiểm tra icon khay hệ thống hoặc $env:LOCALAPPDATA\PhoneBox\agent.log"
}

if ($Apk) {
    $apkFile = Join-Path $here 'PhoneBox-0.11.3-razer-workspace.apk'
    if (-not (Test-Path -LiteralPath $apkFile)) {
        throw "Không tìm thấy $apkFile"
    }
    $adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
    if (-not $adb) {
        $adb = @("$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe") +
            (Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Directory -Filter 'Google.PlatformTools*' -ErrorAction SilentlyContinue |
                ForEach-Object { Join-Path $_.FullName 'platform-tools\adb.exe' }) |
            Where-Object { Test-Path $_ } | Select-Object -First 1
    }
    if (-not $adb) { throw 'Không tìm thấy adb.exe. Hãy cài Android Platform Tools (winget install Google.PlatformTools) hoặc copy file .apk sang điện thoại để cài tay.' }

    $adbArgs = @()
    if ($Serial) { $adbArgs += @('-s', $Serial) }

    Write-Host '==> 5. Gỡ bản APK cũ trên điện thoại Android và cài APK mới...'
    & $adb @adbArgs uninstall net.oxog.phonebox.deskpanel 2>$null | Out-Null
    & $adb @adbArgs install $apkFile
    if ($LASTEXITCODE) { throw "adb install thất bại (exit code $LASTEXITCODE)" }
    Write-Host '    Đã cài xong APK mới lên điện thoại!'
}

Write-Host ''
Write-Host 'HOÀN TẤT! Nhớ nạp thư mục browser-extension\ vào Chrome/Edge/Brave (Developer mode -> Load unpacked).'
if (-not $Purge) {
    Write-Host 'Lưu ý: Nếu trước đó bạn đã có cấu hình cũ, hãy mở Settings (http://127.0.0.1:8765) -> Pages -> Add from template -> chọn "Workspace" (hoặc chạy lại script với -Purge).'
}
