# Public Release Checklist

## Technical & Repository Readiness
- [x] **No Proprietary Vendor Material**: Zero bundled vendor binaries, drivers, or source excerpts.
- [x] **Privacy Hygiene Verified**: Zero developer usernames, hardcoded local paths, personal user IDs, endpoint GUIDs, or runtime logs.
- [x] **Clean Native Build Verified**: `scripts\build.bat` clears stale binaries and compiles cleanly via .NET Framework 4.8 `csc.exe` (x64, `requireAdministrator` manifest).
- [x] **Standalone Sandbox Tests Verified**: `tests\test_repair_installer.ps1` passes all standalone assertions without touching live Windows/Razer state.
- [x] **Autostart Preservation Verified**: Existing user Synapse autostart setting is read-only and never altered during repair.
- [x] **Complete Windows ZIP Package Verified**: Freshly built ZIP extracted into a clean temporary directory and verified with all required runtime files and modules.
- [x] **MIT License & Documentation**: `LICENSE` (`Copyright (c) 2026 LeonardoRickardo`), simplified `README.md`, `QUICK_START.txt`, `docs/REPAIR_GUIDE.md`, and `CHANGELOG.md` finalized.
