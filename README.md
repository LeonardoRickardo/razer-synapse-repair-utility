# Razer Synapse 4 Repair Utility

A simple Windows utility that fixes disabled Razer Synapse 4 audio enhancements (EQ, Bass Boost, THX Spatial Audio) and prevents unwanted automatic updates on Synapse Engine `4.0.896`.

---

## What It Does

1. **Fixes Razer Audio Enhancements & THX Spatial Audio**: Restores the Windows audio setting (`Disable_SysFx = 0`) when Windows disables audio enhancements for your active Razer or THX Spatial audio devices (such as BlackShark V2 / V2 Pro, Kraken, Barracuda, Nari, or Razer USB Sound Card), and checks whether the THX audio module is loaded.
2. **Blocks Unwanted Synapse Engine Updates (`4.0.896`)**: Prevents Synapse Engine `4.0.896` / `4.0.896.29` from silently updating in the background, with automatic local backups and one-click restore. Other Synapse versions safely skip this step while still repairing audio.
3. **Preserves Your Startup Setting**: Keeps your existing Razer Synapse Windows autostart preference exactly as you set it.

---

## Prerequisites

- **Windows 10 or Windows 11 (64-bit)** with Administrator privileges.
- **Razer Synapse 4** already installed via the official Razer installer.
- Your **Razer USB audio device** connected and installed by Windows / Synapse. *(This tool does not install Razer drivers or THX packages.)*

---

## Download & Quick Start

1. Download the complete Windows ZIP package (`RazerSynapseRepair-v0.1.2-win64.zip`) from the official [GitHub Releases page](https://github.com/LeonardoRickardo/razer-synapse-repair-utility/releases).
2. **Extract the entire ZIP** to a normal folder on your PC (for example, `C:\Tools\RazerSynapseRepair`). Keep `RazerSynapseRepair.exe`, `Run-Repair.bat`, and the `modules` folder together.
3. **Exit Razer Synapse**: Right-click the Razer icon in the Windows system tray and choose **Exit All Apps**.
4. **Launch the tool**: Double-click `Run-Repair.bat` (or run `RazerSynapseRepair.exe` as Administrator).
5. **Approve the UAC prompt**: Administrator privileges are required to repair Windows audio settings and manage Synapse files.

### Unsigned Executable Notice

`RazerSynapseRepair.exe` is **not digitally signed**. Because it has no publisher certificate or established reputation, Windows may show an **Unknown Publisher** User Account Control (UAC) prompt or a Windows SmartScreen warning. These warnings simply mean the file is unsigned, not that it is malicious. Always download the ZIP only from the official [GitHub Releases page](https://github.com/LeonardoRickardo/razer-synapse-repair-utility/releases), or build it yourself from source.

---

## Basic Usage

When the window opens, it automatically checks your system without making any changes:

- **Check Status** — Re-checks your Synapse, audio, update protection, and autostart status without modifying anything.
- **Repair Synapse** — Creates automatic backups, restores disabled audio enhancements, and enables Engine `4.0.896` update protection. Your existing Synapse autostart setting is left unchanged.
- **Enable Auto-Updates** — Turns Synapse Engine automatic updates back on using your local backup.
- **Advanced Recovery...** — Restores the original Synapse Engine `4.0.896` file from your local backup if it was damaged or modified.
- **View Logs / Open Backups** — Opens the saved log or backup folder.

See [docs/REPAIR_GUIDE.md](docs/REPAIR_GUIDE.md) for troubleshooting tips and command-line usage.

---

## Known Limitations

- **Update protection supports Synapse Engine `4.0.896` / `4.0.896.29` only.** Newer or unknown versions are safely skipped.
- **Tested environment:** Verified on Windows 10 64-bit with a **Razer BlackShark V2 SE / Razer USB Sound Card**. Windows 11, clean Windows installs, and other Razer models have not been tested yet.
- **Drivers not bundled:** Install Razer Synapse 4 and let it finish setting up your headset drivers first.

---

## Building from Source (Optional)

Windows already includes the .NET Framework 4.8 C# compiler—no extra SDK is needed. Run:

```bat
scripts\build.bat
```

To run the non-destructive sandbox test suite:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test_repair_installer.ps1
```

---

## License & Disclaimer

Original source code and documentation are licensed under the **MIT License** — see [LICENSE](LICENSE).

This is an independent, unofficial community utility and is **not** affiliated with, endorsed by, or sponsored by Razer Inc. "Razer", "Synapse", "BlackShark", "THX", and related trademarks belong to their respective owners.
