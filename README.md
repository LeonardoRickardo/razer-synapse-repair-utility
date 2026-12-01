# Razer Synapse 4 Maintenance and Repair Tool (Public Edition)

An MIT-licensed community utility designed to inspect, repair, and stabilize local Razer Synapse 4 audio enhancements and Synapse Engine update settings on Windows 10 and Windows 11.

> [!IMPORTANT]
> **GMS3 Scope Exclusion (Intentional)**: Razer Game Manager Service 3 (GMS3) encrypted game-database repair is **not included** in this public edition. This public edition does **not** decrypt, inspect, modify, or repair GMS3 game databases, nor does it migrate game lists or profiles.

---

## Overview

This public edition provides a diagnostic and maintenance utility focused strictly on:
1. **THX Audio APO Restoration**: Restores the Windows CoreAudio enhancement pipeline (`PKEY_AudioEndpoint_Disable_SysFx = 0`) for active Razer audio render endpoints and verifies whether `THXOutAPO-SSE2-v3.dll` is actively loaded in `audiodg.exe`.
2. **Synapse Engine Update Protection**: Controls Synapse Engine background updates **exclusively for Synapse Engine `4.0.896` / `4.0.896.29`** by pinning the supported engine version locally without disrupting peripheral PnP drivers or unrelated Razer services.
3. **Disabled Autostart Preservation**: Preserves disabled Windows startup status for `RazerAppEngine` (`StartupApproved\Run\RazerAppEngine`); the utility never enables Synapse autostart (pass `-SkipAutostart` in CLI mode to skip this step entirely).

---

## Scope, Prerequisites & Known Limitations

### Supported Environment & Dependencies
- **Operating Systems**: Windows 10 (64-bit, 20H1–22H2) and Windows 11 (64-bit). *Note: Tested only on Windows 10 64-bit (build 19044); Windows 11 and clean Windows installations have not been tested.*
- **Required Windows Components**: Microsoft .NET Framework 4.8, Windows PowerShell 5.1, and Administrator privileges (`requireAdministrator`).
- **Required Razer Software & Drivers**:
  - Razer Synapse 4 must already be installed using the official Razer installer.
  - For THX audio processing, the Razer USB Sound Card driver and `THX V3 APO Presets` package must already be installed by Windows PnP / Razer Synapse. **This utility does not install Razer drivers, THX APO packages, or vendor installers.**
- **Hardware Tested**: Verified only with a **Razer BlackShark V2 SE / Razer USB Sound Card**. Universal device compatibility across other Razer peripherals is not claimed or verified.
- **Supported Engine Version (Update Protection)**: Strictly pinned to **Synapse Engine `4.0.896` / `4.0.896.29`**. Newer or unknown versions are safely refused (exit code `2`).

### Intentional Exclusions & Untested Scenarios
- **No GMS3 Database Support**: This public edition intentionally omits all GMS3 encrypted game-database decryption, inspection, repair, and profile migration.
- **Clean Windows Installation Untested**: Post-reinstall deployment steps have not yet been verified end-to-end on a fresh/clean Windows installation.
- **Ambiguous CacheStorage Candidates**: Update protection dynamically scans all CacheStorage bucket directories under origin `3842aea8f625086ac73d0f8e1c00277da03b0e65` for `f9ba752e57509440_0` instead of relying on a single hardcoded bucket UUID. If zero candidates exist (`FILE_NOT_FOUND`, exit code `4`) or more than one candidate exists (`AMBIGUOUS_COMPONENT`, exit code `3`), modification is safely refused.

---

## Repository Structure

```text
├── src/
│   ├── RazerSynapseRepair.cs       # Windows Forms administrative GUI application
│   └── app.manifest                # Application manifest requiring elevation
├── modules/
│   ├── RazerRepairEngine.ps1       # Repair orchestrator and diagnostic engine
│   └── SynapseUpdateProtection.ps1 # Engine update control and version safeguard module
├── scripts/
│   └── build.bat                   # Native compilation script (using .NET 4.8 csc.exe)
├── tests/
│   └── test_repair_installer.ps1   # Sandbox-isolated automated test suite
├── docs/
│   ├── ARCHITECTURE.md             # Technical design and data flows
│   └── REPAIR_GUIDE.md             # Operational manual and troubleshooting guide
├── backups/                        # Local backup directory (populated at runtime)
├── Run-Repair.bat                  # Auto-elevating launcher script
├── CHANGELOG.md                    # Public edition release history
├── LICENSE                         # MIT License (original source and docs)
├── RELEASE_CHECKLIST.md            # Pre-publication verification checklist
├── SHA256SUMS.txt                  # Source file integrity checksums
└── README.md
```

---

## Installation & Usage

### Option 1: Download from GitHub Releases (Unsigned Executable)
1. Download `RazerSynapseRepair.exe` and `RazerSynapseRepair.exe.sha256` **only** from the official [GitHub Releases page](https://github.com/LeonardoRickardo/razer-synapse-repair-utility/releases).
2. Verify the downloaded executable's SHA-256 hash against `RazerSynapseRepair.exe.sha256`:
   ```powershell
   Get-FileHash -LiteralPath .\RazerSynapseRepair.exe -Algorithm SHA256
   ```
3. Place `RazerSynapseRepair.exe` alongside the repository's `modules/` directory (or build locally from source) and run as Administrator.
4. Click **Check Status** first to inspect your current configuration non-destructively, then use **Repair Synapse** if repairs are needed. See [docs/REPAIR_GUIDE.md](docs/REPAIR_GUIDE.md) for detailed GUI and CLI instructions.

### Option 2: Building from Source, Testing & Security Verification

### Compilation
The project compiles using the Microsoft Visual C# compiler included with .NET Framework 4.8 on Windows (`%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\csc.exe`). No third-party package managers or external SDK installations are required.

To compile:
1. Open a command prompt or terminal in the repository root.
2. Run `scripts\build.bat`.
3. Stale executables are cleared before compilation; the fresh executable is written to `bin\RazerSynapseRepair.exe` and copied to `dist\` and the root directory. *(Note: Standard .NET C# 5 PE headers embed build timestamps/MVIDs, so consecutive builds produce functionally equivalent binaries with different SHA-256 hashes.)*

### Running the Sandbox-Isolated Test Suite
To run the automated non-destructive test suite without modifying live Razer or Windows settings:
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test_repair_installer.ps1
```
*(Suite 9 requires an optional local `-StockComponentPath` pointing to a stock Synapse `4.0.896` component and is skipped automatically when omitted.)*

### Unsigned Executable Notice & Security Verification
- **Not Digitally Signed**: `RazerSynapseRepair.exe` (both the downloadable GitHub Release asset and locally compiled builds) is **not digitally signed** (`NotSigned`).
- **Expected Windows Warnings**: Because the executable has no trusted publisher signature or established SmartScreen reputation, Windows may display an **Unknown Publisher** message in the User Account Control (UAC) prompt and Windows SmartScreen may show a reputation-based warning.
- **What These Warnings Mean**: These warnings do not, by themselves, establish that a file is malicious; they indicate that the executable is unsigned and does not have an established publisher reputation.
- **Administrator Privileges**: The utility requires Administrator privileges (`requireAdministrator`) to inspect and repair CoreAudio registry keys, recycle Windows Audio services when needed, and manage Synapse update protection.
- **Recommended Verification**:
  1. Download `RazerSynapseRepair.exe` **only** from the official GitHub repository's [Releases page](https://github.com/LeonardoRickardo/razer-synapse-repair-utility/releases).
  2. Verify the downloaded file against the published `RazerSynapseRepair.exe.sha256` checksum before running it.
  3. If you prefer, inspect `src\RazerSynapseRepair.cs`, `modules\RazerRepairEngine.ps1`, and `modules\SynapseUpdateProtection.ps1` directly and compile locally from source using `scripts\build.bat`.

---

## Operating Principles & Safety Safeguards

### Dynamic Local Backup Creation & Fail-Closed Protection
To avoid redistributing proprietary vendor binaries:
- **No proprietary vendor binaries or vendor JavaScript source excerpts are bundled in this repository.**
- When update protection is activated on a stock Synapse `4.0.896` system, `SynapseUpdateProtection.ps1` dynamically locates the target component across CacheStorage buckets, validates exact file size (`581,874` bytes), full-file SHA-256 (`43FA8B49...`), method structure (`getManifestURL()`), and slice SHA-256 (`45691835...`), then captures and verifies a local master backup (`backups\f9ba752e57509440_0_original.bak` + `.json`) and a timestamped pre-patch backup before applying the patch.
- If the primary `backups\` folder is unwritable, backups fail over cleanly to `%ProgramData%\Razer\SynapseRepair\backups`. If all backup destinations or verification checks fail, the operation aborts fail-closed (`BACKUP_FAILED`, exit code `4`) without modifying the target file.
- `Status` is strictly read-only and non-destructive: it inspects component readability, read-only attributes, ACL write likelihood, and cryptographic hashes separately without creating files or misclassifying readable read-only targets as `LOCKED`.
- Subsequent `Enable` and `Rollback` operations restore exclusively from the locally verified master backup. If the target file is missing or backup metadata is invalid, restoration is safely refused.

### Safe Rollback Semantics
- `Enable` toggles from `PROTECTED` to `UNPROTECTED` and refuses if the target hash is unknown (`UNKNOWN_HASH`, exit code `3`).
- `Rollback` recovers stock state from a verified `4.0.896` master backup even if the target is corrupted, while strictly refusing newer or unsupported Engine versions (exit code `2`).

---

## License & Disclaimer

The original source code and documentation in this repository are licensed under the **MIT License** — see [LICENSE](LICENSE) for details. The MIT License applies solely to this project's original source code and documentation and does **not** grant any rights to Razer trademarks, proprietary vendor software, drivers, or third-party materials.

This project is an independent, unofficial community utility. It is **not** affiliated with, endorsed by, or sponsored by Razer Inc. "Razer", "Synapse", "BlackShark", "THX", and related trademarks are the property of their respective owners.
