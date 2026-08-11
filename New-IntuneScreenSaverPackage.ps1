# =============================================================================
# New-IntuneScreenSaverPackage.ps1
#
# Description : Packages a Windows screen saver (.src) as an Intune Win32 app
#               (builds a Source folder with install/uninstall/detection scripts,
#                prints the Intune app configuration, and optionally produces a
#                .intunewin via IntuneWinAppUtil.exe).
#
# Author : Noel Simela
# Email  : noel@ambient.co.bw
# Company: www.ambient.co.bw
# Date   : 2026-08-11
# Version: 1.0
# =============================================================================

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string]$SrcFilePath,

    [string]$OutputFolder,

    [string]$ScreenSaverName,

    [ValidateSet('Auto', '64', '32')]
    [string]$Architecture = 'Auto',

    [switch]$SetDefaultScreenSaver,

    [ValidateRange(0, 3600)]
    [int]$ScreenSaveTimeout = 600,

    [switch]$SecureScreenSaver,

    [switch]$RunContentPrep,

    [string]$IntuneWinAppUtilPath
)

function Get-PEArchitecture {
    param([string]$Path)
    try {
        $fs = [System.IO.File]::OpenRead($Path)
        $br = New-Object System.IO.BinaryReader($fs)
        $null = $fs.Seek(0x3C, [System.IO.SeekOrigin]::Begin)
        $peOffset = $br.ReadInt32()
        $null = $fs.Seek($peOffset + 4, [System.IO.SeekOrigin]::Begin)
        $machine = $br.ReadUInt16()
        $br.Close()
        switch ($machine) {
            0x8664 { return '64' }
            0x014c { return '32' }
            default { return 'Unknown' }
        }
    }
    catch {
        return 'Unknown'
    }
}

function Resolve-IntuneWinAppUtil {
    if ($IntuneWinAppUtilPath) {
        if (Test-Path -LiteralPath $IntuneWinAppUtilPath -PathType Leaf) { return (Resolve-Path -LiteralPath $IntuneWinAppUtilPath).Path }
        throw "IntuneWinAppUtilPath not found: $IntuneWinAppUtilPath"
    }
    $candidates = @(
        (Join-Path $env:USERPROFILE 'Desktop\IntuneWinAppUtil\IntuneWinAppUtil.exe'),
        (Join-Path $PSScriptRoot 'IntuneWinAppUtil\IntuneWinAppUtil.exe'),
        (Join-Path $PSScriptRoot 'IntuneWinAppUtil.exe')
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c -PathType Leaf) { return (Resolve-Path -LiteralPath $c).Path }
    }
    throw "IntuneWinAppUtil.exe not found. Pass -IntuneWinAppUtilPath or place it in the script folder."
}

$srcFile = (Resolve-Path -LiteralPath $SrcFilePath).Path
if ([System.IO.Path]::GetExtension($srcFile) -notin @('.src', '.exe')) {
    Write-Warning "File is not a .src/.exe; continuing anyway: $srcFile"
}

$resolvedName = $ScreenSaverName
if (-not $resolvedName) { $resolvedName = [System.IO.Path]::GetFileNameWithoutExtension($srcFile) }

$arch = $Architecture
if ($arch -eq 'Auto') {
    $arch = Get-PEArchitecture -Path $srcFile
    if ($arch -eq 'Unknown') {
        $arch = '64'
        Write-Warning "Could not detect PE architecture; defaulting to 64-bit."
    }
}
$systemDir = if ($arch -eq '32') { 'SysWOW64' } else { 'System32' }
$targetFileName = "$resolvedName.src"

if (-not $OutputFolder) {
    $OutputFolder = Join-Path (Split-Path -Parent $srcFile) "${resolvedName}_IntunePackage"
}
$OutputFolder = [System.IO.Path]::GetFullPath($OutputFolder)
$sourceFolder = Join-Path $OutputFolder 'Source'
New-Item -ItemType Directory -Path $sourceFolder -Force | Out-Null

$packagedSrc = Join-Path $sourceFolder $targetFileName
Copy-Item -LiteralPath $srcFile -Destination $packagedSrc -Force

$detectionPath64 = "C:\Windows\System32\$targetFileName"
$detectionPath32 = "C:\Windows\SysWOW64\$targetFileName"

$installScript = @'
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$logDir = Join-Path $env:windir 'Temp\IntuneScreenSaver'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$logFile = Join-Path $logDir '__NAME__.log'
Start-Transcript -Path $logFile -Append

$srcFile = Join-Path $PSScriptRoot '__SRCFILE__'
$arch = '__ARCH__'
$registryMode = '__REGDEFAULT__'

$targetDir = ''
if ($arch -eq '64') {
    if ($env:PROCESSOR_ARCHITEW6432) { $targetDir = Join-Path $env:SystemRoot 'Sysnative' } else { $targetDir = Join-Path $env:SystemRoot 'System32' }
}
else {
    $targetDir = Join-Path $env:SystemRoot 'SysWOW64'
    if (-not (Test-Path -LiteralPath $targetDir)) { $targetDir = Join-Path $env:SystemRoot 'System32' }
}
$targetFile = Join-Path $targetDir '__TARGET__'

$regPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Control Panel\Desktop'
if ($arch -eq '32') {
    $defaultDir = Join-Path $env:SystemRoot 'SysWOW64'
    if (-not (Test-Path -LiteralPath $defaultDir)) { $defaultDir = Join-Path $env:SystemRoot 'System32' }
}
else {
    $defaultDir = Join-Path $env:SystemRoot 'System32'
}
$defaultScriptPath = Join-Path $defaultDir '__TARGET__'

try {
    if ($Uninstall) {
        Remove-Item -LiteralPath "$env:SystemRoot\System32\__TARGET__" -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath "$env:SystemRoot\SysWOW64\__TARGET__" -Force -ErrorAction SilentlyContinue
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
        Set-ItemProperty -Path $regPath -Name 'ScreenSaveTimeOut' -Value '__TIMEOUT__' -Type String
        Set-ItemProperty -Path $regPath -Name 'ScreenSaverIsSecure' -Value '__SECURE__' -Type String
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
'@

$installScript = $installScript.Replace('__NAME__', $resolvedName)
$installScript = $installScript.Replace('__SRCFILE__', $targetFileName)
$installScript = $installScript.Replace('__ARCH__', $arch)
$installScript = $installScript.Replace('__TARGET__', $targetFileName)
$installScript = $installScript.Replace('__REGDEFAULT__', $(if ($SetDefaultScreenSaver) { 'On' } else { 'Off' }))
$installScript = $installScript.Replace('__TIMEOUT__', [string]$ScreenSaveTimeout)
$installScript = $installScript.Replace('__SECURE__', $(if ($SecureScreenSaver) { '1' } else { '0' }))

$installPath = Join-Path $sourceFolder 'install.ps1'
Set-Content -LiteralPath $installPath -Value $installScript -Encoding utf8

$detectionScript = @'
$target64 = '__DETECT64__'
$target32 = '__DETECT32__'
if (Test-Path -LiteralPath $target64) { exit 0 }
if (Test-Path -LiteralPath $target32) { exit 0 }
exit 1
'@

$detectionScript = $detectionScript.Replace('__DETECT64__', $detectionPath64).Replace('__DETECT32__', $detectionPath32)
$detectionPath = Join-Path $sourceFolder 'detection.ps1'
Set-Content -LiteralPath $detectionPath -Value $detectionScript -Encoding utf8

$configText = @"
============================================================
  Intune Win32 App Configuration - $resolvedName
  Packaged: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Source file: $srcFile
  Architecture: $arch (target: C:\Windows\$systemDir)
============================================================

Name                 : $resolvedName
Description          : Screen saver deployed via Intune

INSTALL COMMAND
  powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1

UNINSTALL COMMAND
  powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1 -Uninstall

INSTALL BEHAVIOR
  System (device context)

DETECTION RULE (recommended - File)
  Path : C:\Windows\$systemDir\$targetFileName
  Method: File or folder exists

Alternative detection (script) : detection.ps1 (exit 0 = found, 1 = not found)

REQUIREMENTS
  Operating system architecture : $(if ($arch -eq '32') { '32-bit / 64-bit' } else { '64-bit' })

DEPLOYMENT NOTES
  - The packaged folder to wrap with IntuneWinAppUtil.exe is: $sourceFolder
  - Content prep:  IntuneWinAppUtil.exe -c $sourceFolder -s install.ps1 -o $OutputFolder
  - The .intunewin produced is the file to upload as the Win32 app.
$(if ($SetDefaultScreenSaver) { @"
  - Default screen saver is ENABLED for this package (HKLM policy key):
      HKLM\SOFTWARE\Policies\Microsoft\Windows\Control Panel\Desktop
      ScreenSaveActive = 1
      SCRNSAVE.EXE    = C:\Windows\$systemDir\$targetFileName
      ScreenSaveTimeOut = $ScreenSaveTimeout
      ScreenSaverIsSecure = $(if ($SecureScreenSaver) { '1' } else { '0' })
"@ } else { "  - Default screen saver NOT configured (deployment only). Use -SetDefaultScreenSaver to enable." })
============================================================
"@

$configPath = Join-Path $OutputFolder 'Intune-Configuration.txt'
Set-Content -LiteralPath $configPath -Value $configText -Encoding utf8

Write-Host ""
Write-Host "Package prepared:" -ForegroundColor Green
Write-Host "  Source folder (wrap this): $sourceFolder"
Write-Host "  Config summary           : $configPath"
Write-Host ""
Write-Host $configText

if ($RunContentPrep) {
    $tool = Resolve-IntuneWinAppUtil
    Write-Host "Running IntuneWinAppUtil.exe..." -ForegroundColor Cyan
    & $tool -c $sourceFolder -s 'install.ps1' -o $OutputFolder
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "IntuneWinAppUtil exited with code $LASTEXITCODE."
    }
    else {
        $intunewin = Join-Path $OutputFolder "$resolvedName.intunewin"
        if (Test-Path -LiteralPath $intunewin) {
            Write-Host "Created: $intunewin" -ForegroundColor Green
        }
    }
}

[PSCustomObject]@{
    SrcFile         = $srcFile
    ScreenSaverName = $resolvedName
    Architecture    = $arch
    SourceFolder    = $sourceFolder
    ConfigFile      = $configPath
    InstallCommand  = 'powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1'
    UninstallCommand = 'powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1 -Uninstall'
    IntuneWinFile   = if ($RunContentPrep) { Join-Path $OutputFolder "$resolvedName.intunewin" } else { $null }
}
