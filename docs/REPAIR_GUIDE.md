# Operational Guide and Deployment Manual (Public Edition)

## 1. Intended Recovery Procedure (After Windows / Synapse Reinstallation)

> [!IMPORTANT]
> The procedure below describes the intended workflow after reinstalling Windows or Razer Synapse 4, based on the tool's implemented checks. **End-to-end execution on a clean Windows installation has not yet been tested.**
>
> **Note on GMS3**: This public edition intentionally excludes Razer Game Manager Service 3 (GMS3) encrypted game-database repair. It does not inspect, decrypt, modify, or migrate GMS3 game lists or profiles.

### Step 1: Connect Hardware and Install Razer Prerequisites
1. Connect your Razer USB audio device (tested with **Razer BlackShark V2 SE / Razer USB Sound Card**) and allow Windows Plug-and-Play (PnP) to register the device.
2. Download and install Razer Synapse 4 using the official Razer installer.
3. Launch Synapse 4 **once** and allow it to complete background driver installations and the `THX V3 APO Presets` installation. *(This utility does not bundle or install Razer drivers or THX APO packages.)*
4. Exit Synapse 4 completely by right-clicking the system tray icon and selecting **Exit All Apps**.

### Step 2: Launch the Utility & Check Status (Non-Destructive)
1. Download `RazerSynapseRepair.exe` and `RazerSynapseRepair.exe.sha256` from the official GitHub Releases page (and verify the SHA-256 checksum), or compile locally with `scripts\build.bat`. Then launch `Run-Repair.bat` (or run `RazerSynapseRepair.exe` as Administrator).
   - *Note*: `RazerSynapseRepair.exe` is **not digitally signed (`NotSigned`)**. Windows may display an **Unknown Publisher** UAC prompt or a SmartScreen reputation-based warning. These warnings indicate the lack of a publisher signature/reputation rather than malicious behavior. Always verify the SHA-256 checksum or compile locally from source if preferred.
2. The dashboard executes `Check Status` automatically:
   - **Audio Subsystem**: Verifies whether `Disable_SysFx = 0` and whether `THXOutAPO-SSE2-v3.dll` is mapped in `audiodg.exe`.
   - **Update Protection**: Checks whether Engine `4.0.896` / `4.0.896.29` CacheStorage updater component is active, protected, or missing.
   - **Autostart**: Reports whether `RazerAppEngine` Windows startup entry remains disabled.

### Step 3: Apply Maintenance (Conditional)
- Click **Repair Synapse** if audio enhancements are bypassed (`Disable_SysFx != 0`) or if you wish to lock Synapse Engine `4.0.896` updates while preserving disabled Windows autostart.
- The utility creates and verifies a session backup before modifying registry keys or the update component.

### GUI Controls Summary
- **Repair Synapse**: Runs the guided repair workflow (Audio APO `Disable_SysFx = 0`, Engine `4.0.896` update protection, disabled autostart preservation).
- **Check Status**: Runs a read-only diagnostic check and refreshes the 4-row dashboard.
- **Enable Auto-Updates**: Restores the stock Engine `4.0.896` update component from the verified local master backup (refuses unknown hashes).
- **Advanced Recovery...**: Runs `Rollback` to recover the stock Engine `4.0.896` component from a verified local master backup even if the target is corrupted (refuses newer/unknown Engine versions).
- **View Logs** / **Open Backups**: Opens the active logs or backups folder in Windows Explorer (falls back to `%ProgramData%\Razer\SynapseRepair` on read-only media).

---

## 2. Command Line Usage

The PowerShell engine `modules\RazerRepairEngine.ps1` can be run directly from an elevated PowerShell 5.1 prompt:

```powershell
# Perform non-destructive health inspection
powershell -ExecutionPolicy Bypass -File .\modules\RazerRepairEngine.ps1 -Action Status

# Run repair workflow (pass -SkipAutostart to leave Windows startup unchanged)
powershell -ExecutionPolicy Bypass -File .\modules\RazerRepairEngine.ps1 -Action Repair
powershell -ExecutionPolicy Bypass -File .\modules\RazerRepairEngine.ps1 -Action Repair -SkipAutostart

# Manage update protection directly (Engine 4.0.896 / 4.0.896.29 only)
powershell -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Status
powershell -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Disable
powershell -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Enable
powershell -ExecutionPolicy Bypass -File .\modules\SynapseUpdateProtection.ps1 -Action Rollback
```

---

## 3. Troubleshooting and Edge Cases

- **Headset Disconnected**: If the Razer audio device is unplugged, the audio stage reports `SKIPPED_NOT_FOUND` rather than altering other audio endpoints.
- **THX APO Missing**: If `Disable_SysFx = 0` but `THXOutAPO-SSE2-v3.dll` is not loaded in `audiodg.exe`, launch Synapse 4 once to complete THX preset installation and check Windows audio playback.
- **CacheStorage Path Not Found (`FILE_NOT_FOUND`, Exit Code 4) or Ambiguous (`AMBIGUOUS_COMPONENT`, Exit Code 3)**: Update protection dynamically searches Synapse CacheStorage buckets for Engine `4.0.896`. If zero matching files or multiple candidates exist, modification is safely refused.
- **Backup Write Failure (`BACKUP_FAILED`, Exit Code 4)**: If neither the local `backups\` folder nor `%ProgramData%\Razer\SynapseRepair\backups` can be written and verified, update protection aborts without modifying target files.
- **Read-Only Target During `Status` vs Mutating Operations**: `Check Status` inspects read-only files safely without reporting `LOCKED`; mutating operations (`Disable` / `Enable` / `Rollback`) require write access and report `LOCKED` (exit code `5`) if the file is read-only or held open by Razer processes. Exit all Razer apps before running repair.
- **Read-Only Media**: If run from a write-protected directory, `RazerRepairEngine.ps1`, `SynapseUpdateProtection.ps1`, and the GUI divert logs and backups to `%ProgramData%\Razer\SynapseRepair`.
