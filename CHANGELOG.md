# Changelog

All notable changes to the **Razer Synapse 4 Maintenance and Repair Tool (Public Edition)** are documented here.

## [0.1.0] - 2026-12-01 — Initial Public Release

### Included Capabilities
- **THX Audio APO Restoration**: Detects active Razer USB audio render endpoints, creates and verifies a `.reg` backup before modification, restores `PKEY_AudioEndpoint_Disable_SysFx = 0` (DWORD), recycles Windows Audio services only when changes are applied, and verifies `THXOutAPO-SSE2-v3.dll` loading in `audiodg.exe`.
- **Synapse Engine `4.0.896` / `4.0.896.29` Update Protection**:
  - Dynamically discovers the CacheStorage target component `f9ba752e57509440_0` under deterministic origin `3842aea8f625086ac73d0f8e1c00277da03b0e65` (`SHA-1("https_apps.razer.com_0")`) without hardcoded bucket UUIDs.
  - Validates exact size (`581,874` bytes), stock SHA-256, structural `getManifestURL()` method boundaries, and slice SHA-256 without embedding proprietary vendor JavaScript source excerpts or vendor binaries.
  - Captures and verifies local master backups (`backups\f9ba752e57509440_0_original.bak` + `.json`) and timestamped pre-operation backups with fail-closed abort semantics (`BACKUP_FAILED`, exit code `4`) and `%ProgramData%\Razer\SynapseRepair\backups` failover.
  - Enforces strictly read-only `Status`, strict version pinning (`4.0.896` / `4.0.896.29`), and distinct `Enable` vs `Rollback` recovery semantics.
- **Disabled Autostart Preservation**: Preserves disabled `StartupApproved\Run\RazerAppEngine` entries (`-SkipAutostart` supported in CLI mode).
- **Native Windows GUI & Launcher**: Administrative WinForms GUI (`src\RazerSynapseRepair.cs`), UAC manifest (`src\app.manifest`), auto-elevating launcher (`Run-Repair.bat`), and native .NET 4.8 build script (`scripts\build.bat`).
- **Sandbox-Isolated Automated Test Suite**: Non-destructive PowerShell test suite (`tests\test_repair_installer.ps1`).
- **MIT License & Release Assets**: Licensed under the MIT License (`LICENSE`). Pre-built unsigned `RazerSynapseRepair.exe` and `RazerSynapseRepair.exe.sha256` checksum file published as GitHub Release assets (not committed to the Git repository).

### Intentional Exclusions
- **No GMS3 Support**: Razer Game Manager Service 3 (GMS3) encrypted game-database inspection, decryption, and repair are intentionally excluded from this public edition.
- **No Bundled Vendor Binaries or Installers**: No proprietary Razer binaries, drivers, `THX V3 APO Presets`, or backup files are included.
