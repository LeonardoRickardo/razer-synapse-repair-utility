# System Architecture & Technical Specifications (Public Edition)

> [!IMPORTANT]
> **Public Edition Scope**: Razer Game Manager Service 3 (GMS3) encrypted game-database inspection and repair are intentionally excluded from this public edition. Only Windows CoreAudio THX APO restoration, Synapse Engine `4.0.896 / 4.0.896.29` update protection, and disabled autostart preservation are implemented.

## 1. Subsystem Architecture

### 1.1 Windows CoreAudio & THX APO Processing Pipeline
Windows CoreAudio relies on registry-defined properties stored under `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{Endpoint_GUID}`.
- **Root Failure Mode**: If an Audio Processing Object (APO) faults or Windows flags endpoint instability, the property `PKEY_AudioEndpoint_Disable_SysFx` (`{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5`) is set to `1` in `FxProperties` or `Properties`, instructing the audio engine to bypass all system effects.
- **Mechanism of Action**:
  - The tool enumerates active audio render endpoints (`DeviceState = 1`), identifying the target Razer USB playback device by matching active render endpoint friendly names (`{a45c254e-df1c-4efd-8020-67d146a850e0},2`) or device descriptions (`{b3f8fa53-0004-438e-9003-51a46e139bfc},6`) against `*Razer USB Sound Card*` or `*Razer*`.
  - It backs up the endpoint registry key and ensures `Disable_SysFx` is set to `0` (DWORD) in existing `FxProperties`/`Properties` subkeys, restoring effect processing.
  - The Windows Audio service (`Audiosrv`) and Audio Endpoint Builder (`AudioEndpointBuilder`) are recycled only when modifications occur.
  - Runtime verification queries `audiodg.exe` process modules to confirm `THXOutAPO-SSE2-v3.dll` is actively mapped.
- **Prerequisites**: This utility does not bundle or install Razer audio drivers or `THX V3 APO Presets`.

### 1.2 Service Worker CacheStorage Update Control Pipeline
Synapse 4's Electron architecture delegates engine upgrade checks to a background service worker bundle located within `%LOCALAPPDATA%\Razer\RazerAppEngine\User Data\Default\Service Worker\CacheStorage`.
- **Root Failure Mode**: Automatic updates can introduce regressions, overwrite custom configurations, or alter driver packages unexpectedly.
- **Mechanism of Action**:
  - The tool checks that the installed Engine matches the strictly pinned version (`4.0.896` / `4.0.896.29`; newer or unknown versions are refused).
  - It dynamically scans all CacheStorage bucket directories under deterministic origin `3842aea8f625086ac73d0f8e1c00277da03b0e65` (`SHA-1("https_apps.razer.com_0")`) for `f9ba752e57509440_0`, rejecting zero matches (`FILE_NOT_FOUND`, code `4`) and rejecting multiple/ambiguous matches (`AMBIGUOUS_COMPONENT`, code `3`).
  - Before patching, it verifies exact file length (`581,874` bytes), stock SHA-256 (`43FA8B49...`), statement boundary (`;`), printable-ASCII method header (`getManifestURL(){`), balanced brace structure across the 375-byte span, and slice SHA-256 (`45691835...`) without embedding Razer JavaScript source code.
  - An exact-length binary substitution neutralizes `getManifestURL()` (`return""` space-padded to 375 bytes), maintaining file size and preventing Content-Length header mismatches while causing update queries to resolve harmlessly to empty results.
  - `Status` queries operate strictly read-only, reporting `IsReadable`, `IsReadOnly`, and `WriteAccessLikely` (`$true`, `$false`, or `$null` when indeterminate) without creating test files or conflating read-only targets with `LOCKED`.

---

## 2. Safety and Recovery Model

| Component | Normal Operation | Protection / Repair Action | Rollback / Backup Action |
| :--- | :--- | :--- | :--- |
| **Audio APO** | `Disable_SysFx = 0` | Resets registry key to `0` | Exports pre-repair `.reg` backup |
| **Update Cache** | Stock updater script (`4.0.896`) | Exact-length byte patch | Restores local verified master backup |
| **Autostart** | Disabled per user preference | Preserves disabled `StartupApproved\Run` entry | Exports prior binary value if changed |

---

## 3. Dynamic Local Backup Model & Fail-Closed Guarantees

To maintain a clean distribution without vendor proprietary binaries:
1. When update protection is first requested, the engine verifies the local target file and probes the primary `backups/` directory for writability, failing over to `%ProgramData%\Razer\SynapseRepair\backups` if needed.
2. Verified master backup (`f9ba752e57509440_0_original.bak`), verified JSON metadata (`f9ba752e57509440_0_original.json`), and a verified timestamped pre-operation backup are all written and SHA-256/schema-validated before touching the target file. Existing valid master backups are never overwritten.
3. If any required backup write or verification step fails across available destinations, execution aborts fail-closed (`BACKUP_FAILED`, exit code `4`) and the target component remains unmodified.
4. Subsequent `Enable` or `Rollback` operations validate both the master backup digest and metadata schema/version before restoring.
