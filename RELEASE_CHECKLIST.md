# Public Release Checklist

This checklist separates completed technical preparation from remaining owner-controlled publication gates.

## Technical & Repository Readiness (Automated / Verified)
- [x] **GMS3 Exclusion Verified**: Zero GMS3 AES constants, crypto functions, XML repair code, UI elements, or `lion.live` logic in staged files.
- [x] **No Proprietary Vendor Material**: Zero bundled `.bak`, `.dll`, `.exe`, `.reg`, or verbatim Razer JavaScript source excerpts.
- [x] **Privacy Hygiene Verified**: Zero developer usernames, hardcoded local paths, personal user IDs, endpoint GUIDs, or runtime logs.
- [x] **Clean Native Build Verified**: `scripts\build.bat` clears stale binaries and compiles cleanly via .NET Framework 4.8 `csc.exe` (x64, `requireAdministrator` manifest).
- [x] **Standalone Sandbox Tests Verified**: `tests\test_repair_installer.ps1` passes all standalone assertions without touching live Windows/Razer state.
- [x] **Documentation Consistent**: `README.md`, `docs\ARCHITECTURE.md`, `docs\REPAIR_GUIDE.md`, and `CHANGELOG.md` match implemented behavior and disclose limitations honestly.
- [x] **Source Integrity Manifest Generated**: `SHA256SUMS.txt` covers all staged source files.

## Owner & Legal Gates (Completed for v0.1.0)
- [x] **Choose & Add `LICENSE` File**: MIT License added at repository root (`Copyright (c) 2026 LeonardoRickardo`) covering original source code and documentation; `README.md` updated.
- [x] **Owner Authorization & Scope Confirmation**: Owner confirmed personal project ownership, MIT licensing, and public publication of the GMS3-free public edition.
- [x] **Distribution & Signing Decision**: Unsigned `RazerSynapseRepair.exe` + `RazerSynapseRepair.exe.sha256` published as GitHub Release assets (never committed to Git) with explicit Unknown Publisher / SmartScreen notice.
- [x] **Git Repository Initialization & Tagging**: Initialize `main`, verify `.gitignore` exclusions, tag `v0.1.0`, push to `LeonardoRickardo/razer-synapse-repair-utility`, and publish the `v0.1.0` GitHub Release.
