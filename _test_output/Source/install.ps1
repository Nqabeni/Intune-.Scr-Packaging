param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$logDir = Join-Path $env:windir 'Temp\IntuneScreenSaver'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$logFile = Join-Path $logDir 'DemoSaver.log'
Start-Transcript -Path $logFile -Append

$srcFile = Join-Path $PSScriptRoot 'DemoSaver.src'
$arch = '64'
$registryMode = 'Off'

$targetDir = ''
if ($arch -eq '64') {
    if ($env:PROCESSOR_ARCHITEW6432) { $targetDir = Join-Path $env:SystemRoot 'Sysnative' } else { $targetDir = Join-Path $env:SystemRoot 'System32' }
}
else {
    $targetDir = Join-Path $env:SystemRoot 'SysWOW64'
    if (-not (Test-Path -LiteralPath $targetDir)) { $targetDir = Join-Path $env:SystemRoot 'System32' }
}
$targetFile = Join-Path $targetDir 'DemoSaver.src'

$regPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Control Panel\Desktop'
if ($arch -eq '32') {
    $defaultDir = Join-Path $env:SystemRoot 'SysWOW64'
    if (-not (Test-Path -LiteralPath $defaultDir)) { $defaultDir = Join-Path $env:SystemRoot 'System32' }
}
else {
    $defaultDir = Join-Path $env:SystemRoot 'System32'
}
$defaultScriptPath = Join-Path $defaultDir 'DemoSaver.src'

try {
    if ($Uninstall) {
        Remove-Item -LiteralPath "$env:SystemRoot\System32\DemoSaver.src" -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath "$env:SystemRoot\SysWOW64\DemoSaver.src" -Force -ErrorAction SilentlyContinue
        if ($registryMode -eq 'On') {
            if (Test-Path -LiteralPath $regPath) {
                Set-ItemProperty -Path $regPath -Name 'ScreenSaveActive' -Value '0' -Type String
                Remove-ItemProperty -Path $regPath -Name 'SCRNSAVE.EXE' -ErrorAction SilentlyContinue
            }
        }
        Write-Output "Uninstall complete."
        Stop-Transcript
        exit 0
    }

    Copy-Item -Path $srcFile -Destination $targetFile -Force
    if (-not (Test-Path -LiteralPath $targetFile)) { throw "Copy failed: $targetFile" }

    if ($registryMode -eq 'On') {
        New-Item -Path $regPath -Force | Out-Null
        Set-ItemProperty -Path $regPath -Name 'ScreenSaveActive' -Value '1' -Type String
        Set-ItemProperty -Path $regPath -Name 'SCRNSAVE.EXE' -Value $defaultScriptPath -Type String
        Set-ItemProperty -Path $regPath -Name 'ScreenSaveTimeOut' -Value '600' -Type String
        Set-ItemProperty -Path $regPath -Name 'ScreenSaverIsSecure' -Value '0' -Type String
    }

    Write-Output "Installed screen saver: $targetFile"
    Stop-Transcript
    exit 0
}
catch {
    Write-Error $_
    Stop-Transcript
    exit 1
}
