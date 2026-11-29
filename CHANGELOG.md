# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/2.0.0.html).

## [2.0.0] - 2026-11-29

### Added
- Pure-ASCII CRLF in-memory polyglot architecture (`#===PS1_START===` + `[ScriptBlock]::Create(...)`, zero temp `.ps1` files) with `PATH` and `CWD` locked to `System32` / `Sysnative`, eliminating `cmd.exe`'s 8,191-character command-line limitation.
- Session-only Win32 safety guards restored in `try/finally` with zero registry or power-plan modifications:
  - `SetThreadExecutionState` (`0x80000001` -> `0x80000000`) idle sleep guard.
  - `SetConsoleMode` QuickEdit guard clearing `ENABLE_QUICK_EDIT_MODE` (`0x0040`) with `ENABLE_EXTENDED_FLAGS` (`0x0080`).
  - `$env:WT_SESSION` Windows Terminal detection with a 20-second `[Y/N]` switch prompt (default `No`), PowerShell 5.0/5.1-safe `OSC 9;4` taskbar progress (`[char]27` / `[char]7`), and clean `conhost.exe` fallback.
- Portable `.evtx` log exports (`wevtutil epl` + `wevtutil al` with `LocaleMetaData\*.MTA`) across 7 diagnostic channels (`System`, `Application`, `Setup`, `Microsoft-Windows-WindowsUpdateClient/Operational`, `Microsoft-Windows-Ntfs/Operational`, `Microsoft-Windows-Diagnostics-Performance/Operational`, `Microsoft-Windows-DriverFrameworks-UserMode/Operational`) plus `evtx_export_manifest.csv`.
- Companion diagnostic collection: `Get-PhysicalDisk | Get-StorageReliabilityCounter`, `Get-CimInstance Win32_ReliabilityRecords` (guarded for Windows Server / Server Core), `Get-PnpDevice -Status Error,Degraded` (with `Win32_PnPEntity` CIM fallback), `Get-HotFix`, `%SystemRoot%\Minidump\*.dmp` & `%SystemRoot%\MEMORY.DMP` metadata inventory, and shared-read (`FileShare.ReadWrite`) tails of `CBS.log` (`[SR]`) and `dism.log`.
- `Compress-Archive -LiteralPath` portable `.zip` packaging with a Windows PowerShell 5.0/5.1 2 GB per-file guard and automatic `%TEMP%` fallback when launched from read-only media.
- Optional `/NonInteractive` and `/NoWT` command-line switches for unattended and Server Core automation.
- Modular architecture reference in `scripts/README.md` and `*.zip` ignore rule in `.gitignore`.

### Changed
- Expanded target OS compatibility and documentation to **Windows 10 (all versions, PS 5.0/5.1)**, **Windows 11 (all versions)**, and **Windows Server 2016–2025 (Desktop Experience and Server Core)**.
- Replaced `net session` elevation check with service-independent `fltmc.exe` and `whoami.exe /groups` (`S-1-5-16-12288`) checks plus PowerShell `WindowsBuiltInRole::Administrator` verification.
- Updated default triage lookback window to `336h` (14 days, retaining `24h`, `72h`, `168h`, and `720h` options) and added three export modes (Full Portable ZIP Bundle, Priority Triage CSV Only, Console Triage Only).
- Scoped `System` Event ID `1001` queries to `Microsoft-Windows-WER-SystemErrorReporting` / `BugCheck`, added priority Disk/NVMe IDs (`7`, `11`, `51`, `129`, `153`) and WHEA-Logger IDs (`17`, `18`, `19`, `20`, `47`), expanded storage providers for server VMs (`storvsc`, `vmbus`, `storsvc`, `Microsoft-Windows-Ntfs`), and separated `Application` WER `1001` reports from crashes/hangs (`1000`/`1002`).

### Fixed
- Eliminated `EnableDelayedExpansion` path corruption for directories containing `!` and removed parenthesized `%ERRORLEVEL%` expansion hazards in CMD bootstrap blocks.
- Fixed CSV export truncation (previously capped by console display limits), missing `WHEA-Logger` rows in CSV exports, and 0-byte headerless CSV files when zero events matched.
- Added null-safe `TimeCreated` handling and `$EventRecord.Properties.Value` fallback when local provider message DLLs are absent under `Set-StrictMode -Version 2.0`.
- Filtered `Get-WinEvent -FilterHashtable` provider lists against locally registered providers (`Get-WinEvent -ListProvider *`) to prevent silent `LogsAndProvidersDontOverlap` query failures on hosts without NVMe or vTPM.

## [1.2.0] - 2026-11-29

### Added
- Prompted User Account Control (UAC) elevation (`[Y/N]`, 60-second timeout defaulting to `No`) instead of silent auto-elevation.
- `Microsoft-Windows-TPM-WMI` telemetry inspection, top recurring provider ranking, and timestamped UTF-8 CSV export.
- `README.md` with Shields.io badges, architecture/timeout tables, Mermaid flowchart, and Microsoft Learn references.

### Changed
- Enforced `Set-StrictMode -Version 2.0` across all embedded PowerShell 5.1 blocks.

## [1.1.0] - 2026-11-28

### Added
- Configurable lookback windows (`24h`, `72h`, `168h`, `720h`) and storage (`disk`, `ntfs`, `stornvme`) plus Windows Error Reporting (`1000`, `1001`, `1002`) triage.

## [1.0.0] - 2026-11-28

### Added
- Initial release of `scripts/Invoke-EventViewerDiagnostics.cmd` with Kernel-Power (`41`), BugCheck (`1001`), and Dirty Shutdown (`6008`) triage.
