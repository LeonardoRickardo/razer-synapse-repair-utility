# Repair Guide

## Before You Start

1. Connect your Razer USB headset / sound card and make sure **Razer Synapse 4** is already installed.
2. If you just reinstalled Windows or Synapse, open Synapse 4 once so it finishes installing your audio drivers and THX presets.
3. Close Synapse completely: right-click the Razer tray icon and click **Exit All Apps**.

---

## Step-by-Step Usage

1. Download the ZIP package from the official [GitHub Releases page](https://github.com/LeonardoRickardo/razer-synapse-repair-utility/releases) and **extract all files** to a folder on your PC.
2. Double-click **`Run-Repair.bat`** (or right-click `RazerSynapseRepair.exe` and select **Run as administrator**).
   - Because `RazerSynapseRepair.exe` is unsigned, Windows may display an **Unknown Publisher** UAC prompt or a SmartScreen warning. Only run files downloaded from the official GitHub Releases page (or built from source).
3. Review the status dashboard that appears automatically:
   - **Audio & THX Spatial Audio**: Shows whether audio enhancements are enabled (`Disable_SysFx = 0`) and whether the THX audio module is loaded.
   - **Automatic Update Protection**: Shows whether Synapse Engine `4.0.896` updates are blocked (`PROTECTED`) or active (`UNPROTECTED`).
   - **Synapse Autostart Preference**: Displays your current Windows startup setting; the tool never changes it.
4. Click **Repair Synapse** if repairs are needed. The tool creates backups automatically before applying changes.

### Buttons Overview
- **Repair Synapse**: Applies the audio fix and enables Engine `4.0.896` update protection (leaves autostart untouched).
- **Check Status**: Read-only check that refreshes the dashboard.
- **Enable Auto-Updates**: Restores normal Synapse Engine updates from your local backup.
- **Advanced Recovery...**: Recovers the original Engine `4.0.896` file from your local backup if it was modified or damaged.
- **View Logs / Open Backups**: Opens the logs or backups folder in File Explorer.

---

## Troubleshooting

- **Headset disconnected**: Plug in your Razer USB audio device and click **Check Status** again.
- **THX module not loaded**: Open Razer Synapse 4 once so it can finish installing THX presets, play a short sound, then exit Synapse and re-check.
- **File locked error**: Make sure all Razer apps are closed from the system tray before clicking **Repair Synapse**.
- **Unsupported Engine version**: Update protection only supports Synapse Engine `4.0.896` / `4.0.896.29` and safely skips other versions or builds without blocking audio repair.
- **Read-only folder (e.g., USB drive)**: Logs and backups are saved automatically to `C:\ProgramData\Razer\SynapseRepair`.

---

## Command-Line Usage (Optional)

Run from an elevated PowerShell prompt in the extracted folder:

```powershell
# Check status without changing anything
powershell -NoProfile -ExecutionPolicy Bypass -File .\modules\RazerRepairEngine.ps1 -Action Status

# Run repair
powershell -NoProfile -ExecutionPolicy Bypass -File .\modules\RazerRepairEngine.ps1 -Action Repair

# Manage Engine 4.0.896 update protection directly
powershell -NoProfile -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Status
powershell -NoProfile -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Disable
powershell -NoProfile -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Enable
powershell -NoProfile -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Rollback
```
