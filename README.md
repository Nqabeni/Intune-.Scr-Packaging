# Intune Packaging

Author: Noel Simela · noel@ambient.co.bw · www.ambient.co.bw

PowerShell helper for packaging Windows screen savers (`.src`) as Intune Win32
applications.

## Contents

| File | Description |
|------|-------------|
| `New-IntuneScreenSaverPackage.ps1` | Builds an Intune Win32 app package from a `.src` file |

## Overview

`New-IntuneScreenSaverPackage.ps1` takes a screen saver `.src` file and produces:

- A `Source\` folder containing the `.src` plus generated `install.ps1`,
  `uninstall.ps1`, and `detection.ps1` — this folder is what gets wrapped with
  `IntuneWinAppUtil.exe`.
- An `Intune-Configuration.txt` summary with the exact install/uninstall commands,
  the detection rule, and Intune app settings.
- Optionally, the `.intunewin` package (via `-RunContentPrep`).

## Usage

```powershell
& "C:\Temp\Projects\Intune Packaging\New-IntuneScreenSaverPackage.ps1" `
    -SrcFilePath "C:\Packages\MySaver.src"
```

### Parameters

| Parameter | Required | Default | Description |
|-----------|----------|---------|-------------|
| `-SrcFilePath` | Yes | — | Path to the `.src` (or `.exe`) file |
| `-OutputFolder` | No | `<src dir>\<Name>_IntunePackage` | Where the package is built |
| `-ScreenSaverName` | No | File base name | Display/install name (e.g. `MySaver`) |
| `-Architecture` | No | `Auto` | `Auto` (PE header detect), `64`, or `32` |
| `-SetDefaultScreenSaver` | Switch | off | Configure the saver as default via HKLM policy key |
| `-ScreenSaveTimeout` | No | `600` | Idle seconds before saver starts (seconds) |
| `-SecureScreenSaver` | Switch | off | Set `ScreenSaverIsSecure = 1` (password on resume) |
| `-RunContentPrep` | Switch | off | Run `IntuneWinAppUtil.exe` to produce the `.intunewin` |
| `-IntuneWinAppUtilPath` | No | auto-search | Explicit path to `IntuneWinAppUtil.exe` |

### Example — full default configuration

```powershell
& "C:\Temp\Projects\Intune Packaging\New-IntuneScreenSaverPackage.ps1" `
    -SrcFilePath "C:\Packages\MySaver.src" `
    -SetDefaultScreenSaver `
    -ScreenSaveTimeout 300 `
    -SecureScreenSaver `
    -RunContentPrep
```

## How the install works

The generated `install.ps1` (run in **System** device context):

1. Copies the `.src` to `C:\Windows\System32` (64-bit) or
   `C:\Windows\SysWOW64` (32-bit; falls back to System32 on 32-bit OS).
2. If default screen saver is enabled, sets the machine-wide policy key:
   `HKLM\SOFTWARE\Policies\Microsoft\Windows\Control Panel\Desktop`
   - `ScreenSaveActive = 1`
   - `SCRNSAVE.EXE = C:\Windows\System32\<Name>.src`
   - `ScreenSaveTimeOut = <timeout>`
   - `ScreenSaverIsSecure = 0|1`
3. Writes a transcript log to `C:\Windows\Temp\IntuneScreenSaver\<Name>.log`.

`uninstall.ps1` (`-Uninstall`) removes the file from System32/SysWOW64 and resets
`ScreenSaveActive` / clears `SCRNSAVE.EXE`.

`detection.ps1` exits `0` if the `.src` is present, `1` otherwise. A file-based
detection rule is recommended instead (see `Intune-Configuration.txt`).

## Intune app settings (generated)

```
Install command   : powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1
Uninstall command : powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1 -Uninstall
Install behavior  : System
Detection rule    : File exists at C:\Windows\System32\<Name>.src
Requirements      : 64-bit (unless packaged as 32-bit)
```

## Creating the .intunewin

The generated `Intune-Configuration.txt` includes the exact command, e.g.:

```
IntuneWinAppUtil.exe -c <Source folder> -s install.ps1 -o <output folder>
```

Or use `-RunContentPrep` to run it automatically (the tool is auto-located in the
script folder or Desktop; override with `-IntuneWinAppUtilPath`).

Then in Intune: **Apps → Windows → Add → Windows app (Win32)** and upload the
`.intunewin`, using the commands above.

## Step-by-step instructions

### 1. Prerequisites

- A Windows machine with PowerShell 5.1+ (any recent Windows 10/11 build).
- The `.src` screen saver file you want to deploy. Confirm it actually runs
  (place a copy in `C:\Windows\System32` and pick it in Settings → Lock screen →
  Screen saver → test preview).
- **Optional:** the Microsoft Win32 Content Prep Tool `IntuneWinAppUtil.exe`.
  Download from `https://learn.microsoft.com/mem/intune/apps/apps-win32-prepare`.
  You only need this if you want the script to generate the `.intunewin` directly.
- Intune admin access (Intune Administrator or Application Administrator role)
  and the target devices enrolled / co-managed.

### 2. Run the packaging script

Open an elevated PowerShell console and run:

```powershell
& "C:\Temp\Projects\Intune Packaging\New-IntuneScreenSaverPackage.ps1" `
    -SrcFilePath "C:\Packages\MySaver.src" `
    -SetDefaultScreenSaver `
    -ScreenSaveTimeout 300 `
    -SecureScreenSaver
```

Parameters explained:

| Parameter | What it controls |
|-----------|------------------|
| `-SrcFilePath` | (Required) the `.src` to package |
| `-ScreenSaverName` | Rename the saver inside the package (defaults to the file name) |
| `-Architecture` | Force 64/32 instead of auto-detecting from the PE header |
| `-OutputFolder` | Where the package is written (defaults to `<src dir>\<Name>_IntunePackage`) |
| `-SetDefaultScreenSaver` | Also configure it as the machine-wide default screen saver |
| `-ScreenSaveTimeout` | Idle seconds before the saver starts (default 600) |
| `-SecureScreenSaver` | Require a password on resume (`ScreenSaverIsSecure=1`) |
| `-RunContentPrep` | Generate the `.intunewin` automatically after building the Source folder |
| `-IntuneWinAppUtilPath` | Point to `IntuneWinAppUtil.exe` if it is not in the script folder/Desktop |

### 3. Inspect the output

After the script finishes, you should have:

```
<OutputFolder>\                       e.g. C:\Packages\MySaver_IntunePackage\
├── Intune-Configuration.txt          Intune settings + commands (read this)
└── Source\
    ├── MySaver.src                   The screen saver, renamed if requested
    ├── install.ps1                   Install + optional registry setup
    ├── uninstall.ps1                 Removal
    └── detection.ps1                 Exit 0 = installed, 1 = not installed
```

If `-RunContentPrep` was used, you will also see `MySaver.intunewin` in
`<OutputFolder>`.

### 4. (Optional) Create the .intunewin manually

If you did not use `-RunContentPrep`:

1. Open an **elevated** command prompt.
2. Run the content prep tool against the `Source` folder:

   ```
   IntuneWinAppUtil.exe -c "C:\Packages\MySaver_IntunePackage\Source" -s install.ps1 -o "C:\Packages\MySaver_IntunePackage"
   ```

3. On success you get `MySaver.intunewin` (keep the `Source` folder; it is the
   input, the `.intunewin` is what gets uploaded).

### 5. Upload the app to Intune

1. Sign in to `https://intune.microsoft.com`.
2. Go to **Apps → All apps → Add**.
3. Select **Windows app (Win32)** → **Select**.
4. **Select app package file** → choose `MySaver.intunewin` → **OK**.
5. Fill in **App information**:
   - Name: `MySaver` (or your saver name)
   - Description: e.g. "Company screen saver – deployed by Intune"
   - Publisher: `Noel Simela · www.ambient.co.bw`
   - Logo: optional image.
6. **Program** page — use the values from `Intune-Configuration.txt`:
   - Install command:
     `powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1`
   - Uninstall command:
     `powershell.exe -ExecutionPolicy Bypass -WindowStyle Hidden -File install.ps1 -Uninstall`
   - Install behavior: **System**
   - Device restart behavior: **No specific action** (default)
7. **Requirements**: leave defaults unless you packaged 32-bit, in which case set
   Operating system architecture to **32-bit/64-bit**.
8. **Detection rules** — add a rule:
   - Rules format: **Use custom detection script** → upload `detection.ps1`
     (exit code 0 = installed), **or**
   - Rules format: **Manually configure detection rules** → Rule type **File**,
     Path `C:\Windows\System32`, file or folder `MySaver.src`, detection method
     **File or folder exists**.
9. **Return codes**: defaults are fine (0 = success).
10. Click **Next** through Assignments/Review and **Create**.

### 6. Assign and deploy

1. In the app's **Properties** (or during creation), open **Assignments**.
2. **Required** → **Add group** → select the target device/user group.
3. Set deadline (e.g. "as soon as possible") and click **Next → Create**.
4. Devices install on their next Intune check-in (typically within 15 minutes;
   force it with the Company Portal "Check for updates" or `gpupdate`).

### 7. Verify deployment

- On a target device, confirm the file exists:
  `Test-Path C:\Windows\System32\MySaver.src`
- Check the install log:
  `C:\Windows\Temp\IntuneScreenSaver\MySaver.log`
- If the default screen saver was enabled, verify:
  `Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Control Panel\Desktop"`
  → `ScreenSaveActive = 1`, `SCRNSAVE.EXE = C:\Windows\System32\MySaver.src`.
- In Intune, open the app → **Device install status** to confirm **Installed**.

### 8. Troubleshooting

| Symptom | Likely cause / fix |
|---------|--------------------|
| App stuck on "Pending" / "Failed" in Intune | Device has not checked in; retry via Company Portal. Review `%ProgramData%\Microsoft\IntuneManagementExtension\Logs\IntuneManagementExtension.log`. |
| Install log shows copy failure | The `.src` is blocked by policy/AV, or System32 is protected. Check `install.ps1` ran as SYSTEM (Install behavior = System). |
| `.src` never launches | Wrong architecture folder (32-bit saver placed in System32 on 64-bit OS). Rebuild with `-Architecture 32`. |
| Screen saver settings greyed out | A Windows policy overrides the desktop key — the HKLM policy key we write takes precedence; if another policy is enforced, remove the conflict. |
| Default saver not applied on sign-in | The policy is machine-wide and applies at next refresh; run `gpupdate /force` and sign out/in. |
| IntuneWinAppUtil errors | Ensure the Source folder only contains the package files and run from an elevated prompt. |

### 9. Rollback / uninstall

- In Intune, remove the assignment or uninstall the app; the uninstall command
  removes the `.src` from System32/SysWOW64 and resets `ScreenSaveActive`.
- For an immediate manual test:
  `powershell.exe -ExecutionPolicy Bypass -File "Source\install.ps1" -Uninstall`
