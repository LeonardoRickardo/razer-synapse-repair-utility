# Changelog

All notable changes to the **Razer Synapse 4 Repair Utility** are documented here.

## [0.1.2] - 2026-12-06 — Broader Razer Headset Detection & Graceful Update-Protection Skip

### Fixed
- **Broader Razer & THX Audio Device Detection**: Expanded active audio endpoint detection in `modules/RazerRepairEngine.ps1` to check `FriendlyName`, `DeviceDesc`, and full endpoint name against Razer headset/audio families (`Razer`, `BlackShark`, `Kraken`, `Barracuda`, `Nari`, `Kaira`, `Opus`, `Hammerhead`, `Nommo`, `Leviathan`, `THX Spatial`), fixing detection for wireless headsets such as **Razer BlackShark V2 Pro** and repairing all matching active endpoints in one run.
- **Graceful Skip on Non-4.0.896.29 Synapse Builds**: When Synapse Update Protection encounters a different Synapse Engine build hash (`UNKNOWN_HASH`), the repair workflow now reports `SKIPPED_UNSUPPORTED_BUILD` safely instead of failing the overall audio repair, and the GUI displays a clear amber informational status.

## [0.1.1] - 2026-12-01 — Complete Windows Package & Simplified Docs

### Changed
- **Complete Windows ZIP Distribution**: Packaged `RazerSynapseRepair.exe`, `Run-Repair.bat`, `QUICK_START.txt`, `LICENSE`, `modules/`, and `backups/` into a single ready-to-extract Windows ZIP release (`RazerSynapseRepair-v0.1.1-win64.zip`).
- **Autostart Preservation Fix**: Updated the repair engine and GUI so the user's existing Razer Synapse Windows autostart setting is always preserved without enabling or disabling it.
- **Simplified Documentation**: Rewrote `README.md`, `docs/REPAIR_GUIDE.md`, and added `QUICK_START.txt` in plain, user-friendly language for everyday Windows users.

## [0.1.0] - 2026-12-01 — Initial Public Release

### Added
- **THX Audio APO Restoration**: Detects active Razer USB audio render endpoints, backs up and verifies the registry key before modification, restores `PKEY_AudioEndpoint_Disable_SysFx = 0`, recycles Windows Audio services only when changes are applied, and verifies `THXOutAPO-SSE2-v3.dll` loading in `audiodg.exe`.
- **Synapse Engine `4.0.896` / `4.0.896.29` Update Protection**: Dynamic CacheStorage discovery, structural validation, fail-closed local master backups with `%ProgramData%\Razer\SynapseRepair\backups` failover, strictly read-only `Status`, and safe `Enable` / `Rollback` recovery.
- **Native Windows GUI & Launcher**: Administrative WinForms GUI (`src/RazerSynapseRepair.cs`), UAC manifest (`src/app.manifest`), auto-elevating launcher (`Run-Repair.bat`), native .NET 4.8 build script (`scripts/build.bat`), and MIT License (`LICENSE`).
- **Sandbox-Isolated Automated Test Suite**: Non-destructive PowerShell test suite (`tests/test_repair_installer.ps1`).
