# Scripts Directory — Modular Architecture Reference

This directory contains two standalone, pure-ASCII CRLF polyglot diagnostic scripts (**v2.4.0**) tailored to distinct Windows servicing baselines:

| File | Edition | Target Operating Systems | OS Build Range | PowerShell Runtime |
| :--- | :--- | :--- | :--- | :--- |
| [`Invoke-EventViewerDiagnostics.cmd`](Invoke-EventViewerDiagnostics.cmd) | **Main (`25H2+`)** | Windows 11 `25H2`, `26H1`, `26H2`, and newer | `26200+` | PowerShell 7.x (`pwsh.exe`) -> Windows PowerShell 5.1 fallback (`/ForcePS5`) |
| [`Invoke-EventViewerDiagnostics-Compat.cmd`](Invoke-EventViewerDiagnostics-Compat.cmd) | **Compat (`24H2 & Older`)** | Windows 10 (`1507`–`22H2`), Windows 11 (`21H2`–`24H2` & LTSC 2024), Windows Server `2016`–`2025` (Desktop & Server Core) | `10240` – `26100` | PowerShell 7.x (`pwsh.exe`) -> Windows PowerShell 5.0 / 5.1 fallback (`/ForcePS5`) |

---

## Hard Engineering Constraints (Enforced Across Both Scripts)

1. **Pure 7-Bit ASCII + CRLF Line Endings:** Zero UTF-8 BOM, zero non-ASCII glyphs, strict `\r\n` line endings (enforced via `.gitattributes`).
2. **In-Memory Polyglot Execution (Zero Temp `.ps1` Files):** The CMD bootstrap locks `PATH` and `CWD` to `System32`/`Sysnative`, elevates via inline splatted `Start-Process -Verb RunAs` without writing any temporary `.ps1`, reads the script after `#===PS1_START===` via `[System.IO.File]::ReadAllLines`, and executes it in memory via `[ScriptBlock]::Create(...)`.
3. **WinRE Credential Hygiene:** Queries **`reagentc.exe /info` only** (`winre_status.txt`). Never executes `reagentc.exe /getrecoverysettings`, preventing any read or export of WinRE Wi-Fi passwords.
4. **Deterministic Strict Mode + Stderr-Safe Native Execution:** `Set-StrictMode -Version 2.0`, `$VerbosePreference = 'SilentlyContinue'`, and `$ErrorActionPreference = 'Stop'` globally, with all native executables (`wevtutil.exe`, `reagentc.exe`, `tar.exe`) routed through `Invoke-NativeCommand` so Windows PowerShell 5.0/5.1 never converts stderr lines into terminating `NativeCommandError` exceptions.
5. **Zero Deprecated or PS7-Only APIs:** No `wmic.exe`, `Get-EventLog`, `Get-WmiObject`, PowerShell 2.0, `VBScript`/`MSHTA.exe`, `net session`, or PowerShell 7-only syntax (`` `e ``, `ForEach-Object -Parallel`, `Start-ThreadJob`, unguarded `$PSVersionTable.PSEdition`).
6. **Session-Only Guards (Zero Registry / Power-Plan Edits):** All console, alternate-buffer (`/NoScroll`), and power-state adjustments run strictly for the current process/thread and are unconditionally restored in `try/finally`.

---

## Internal Modular Layout (Shared Across Both Scripts)

Each standalone `.cmd` file contains a 4-stage CMD bootstrap layer and **8 embedded PowerShell modules (31 modular helper functions per script)** plus the Main Entrypoint:

### CMD Bootstrap Layer (Lines above `#===PS1_START===`)
* **Stage 0 — Path, Runtime & CLI Flag Bootstrap:** Captures `%~f0` and `%~dp0` with `DisableDelayedExpansion` (preventing `!` path corruption), resolves `%SystemRoot%\Sysnative` under 32-bit WOW64, sets `EVD_VERSION=2.4.0` / `EVD_EDITION`, parses all 9 switches (`/ForcePS5`, `/NonInteractive`, `/NoWT`, `/NoLog`, `/NoScroll`, `/AllTime`, `/Level1`, `/Level2`, `/Level3`), auto-detects `%ProgramFiles%\PowerShell\7\pwsh.exe` with Windows PowerShell 5.0/5.1 fallback, and locks `PATH` and `CWD` to `System32`.
* **Stage 1 — Service-Independent Admin Check & Zero-Temp UAC Prompt:** Uses `fltmc.exe` and `whoami.exe /groups` (`S-1-5-16-12288`) instead of `net session`. Prompts `[Y/N]` (60s timeout, default `Yes`), uses flat `goto` control flow to prevent CMD parenthesized `%ERRORLEVEL%` expansion bugs, checks `[Environment]::UserInteractive`, and relaunches elevated via inline splatted `Start-Process -Verb RunAs` preserving all active CLI switches.
* **Stage 2 — Optional Windows Terminal Switch:** Checks `$env:WT_SESSION` and trusted `wt.exe` install paths (`%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe` and `%ProgramFiles%\Windows Terminal\wt.exe`); prompts `[Y/N]` (15s timeout, default `Yes`) when interactive and relaunches in a dedicated elevated window (`wt.exe -w new new-tab ... /NoWT` plus all active flags).
* **Stage 3 — In-Memory Payload Loader:** Reads lines after `#===PS1_START===` without writing temporary files and propagates the PowerShell exit code.

### Embedded PowerShell Modules (Below `#===PS1_START===`)
* **Module 1 — Session-Only Win32 Guards, Alternate Buffer & Terminal Progress:**
  * `Initialize-Win32Interop`, `Set-TerminalProgress`, `Enter-SessionGuards`, `Exit-SessionGuards`
  * Manages `SetThreadExecutionState(0x80000001 -> 0x80000000)`, `SetConsoleMode` (`ENABLE_EXTENDED_FLAGS` without `ENABLE_QUICK_EDIT_MODE`, using explicit unsigned `[uint32]` bitmasks), optional `/NoScroll` alternate buffer (`CSI ?1049h` / `CSI ?1049l`), and `OSC 9;4` taskbar progress (`[char]27` / `[char]7`).
* **Module 2 — Safe Helpers, Native Runner & Detailed System Context:**
  * `Get-SafeProperty`, `Get-ItemCount`, `Invoke-NativeCommand`, `Test-IsAdministrator`, `Test-IsInteractiveSession`, `Get-HostEnvironmentInfo`, `Get-DetailedSystemProfile`, `Read-TimedChoice`, `Resolve-WritableOutputDir`
  * Collects OS release (`DisplayVersion`/`ReleaseId` + `UBR`) with `HKLM:\...\CurrentVersion` Registry fallback if `Winmgmt`/CIM is degraded, detects Server & Server Core (`ServerLevels\Server-Gui-Shell` / `InstallationType`), builds the full hardware/storage/GPU/memory/pending-reboot/stopped-auto-services system profile via `Get-DetailedSystemProfile`, wraps `choice.exe` with `| Out-Host` in `Read-TimedChoice` (preventing pipeline pollution), and resolves writable output across `%SCRIPT_DIR%` -> `%TEMP%` -> `%PUBLIC%\Documents`.
* **Module 3 — Event Rating, Noise Filtering & Safe `Get-WinEvent` Helpers:**
  * `Get-EventImportanceRating`, `Test-IsBenignEventNoise`, `Show-TerminalOnlyErrorTranslations`, `Get-LogProviderLookup`, `Select-RegisteredProviders`, `Invoke-SafeWinEventQuery`, `Get-SafeEventTimestamp`, `Get-SafeEventId`, `Get-SafeProviderName`, `Format-EventMessage`, `Add-TriagedEvent`, `Save-TriageCsv`
  * Scores every triaged event (`0–100` across `CRITICAL`, `HIGH`, `MEDIUM`, `LOW`, `INFO`), classifies known benign background noise (`DCOM 10016`, `PrintService`, `Security-SPP`, `DistributedCOM` noise), prints console-only hex/NTSTATUS error translations (`Show-TerminalOnlyErrorTranslations`), queries `(Get-WinEvent -ListLog <LogName>).ProviderNames` (with per-provider retry fallback on `LogsAndProvidersDontOverlap`), falls back to `$EventRecord.Properties.Value` when local message DLLs are absent, and always writes full 11-column headers in `Save-TriageCsv` even when 0 events match.
* **Module 4 — Six-Stage Event Viewer Triage Engine:**
  * `Invoke-EventTriagePipeline`
  * Runs Checks 1/6 through 6/6: `EventLog` service health; `Kernel-Power 41` / `BugCheck 1001` / `EventLog 6008` / `WHEA-Logger`; Storage/NVMe providers; App Crashes (`1000`), Hangs (`1002`), and WER (`1001`, up to 500); Windows Update (`System` + `Operational`), `Setup` (Levels `1–3`), `TPM-WMI`, and official Microsoft Learn Secure Boot 2023 CA servicing telemetry (`NotStarted`/`InProgress`/`PendingReboot`/`Updated`/`Failed` + `UEFICA2023Error`/`UEFICA2023ErrorEvent`); and Top 10 Critical/Error providers per log plus ingestion of non-duplicate, non-benign general `System`/`Application` Critical & Error events.
* **Module 5 — Portable `.evtx` Exports (`wevtutil epl` + `wevtutil al` / `LocaleMetaData`):**
  * `Export-PortableEvtxLogs`
  * Probes 7 diagnostic channels with `wevtutil gl`, exports with `wevtutil epl /ow:true`, archives localized metadata (`LocaleMetaData\*.MTA`) with `wevtutil al` (all via stderr-safe `Invoke-NativeCommand`), and writes `evtx_export_manifest.csv`.
* **Module 6 — Companion Diagnostics (Storage, RAC, PnP, Hotfix, WinRE, SB, Dumps):**
  * `Read-SharedLogTail`, `Export-CompanionDiagnostics`
  * Collects `Get-PhysicalDisk | Get-StorageReliabilityCounter` (with `Win32_DiskDrive` CIM fallback), `Win32_ReliabilityRecords` (Server/Server Core safe in **Compat**), `Get-PnpDevice -Status Error,Degraded` (`CmdletizationQuery_NotFound` safe + `Win32_PnPEntity` CIM fallback), `Get-HotFix` (`Win32_QuickFixEngineering` CIM fallback), WinRE status (`reagentc.exe /info` only -> `winre_status.txt`), Secure Boot 2023 CA servicing registry values (`secure_boot_servicing.csv`), crash dump metadata inventory (`Minidump\*.dmp` & `MEMORY.DMP`), and shared-read (`FileShare.ReadWrite | Delete`) circular-buffer tails of `CBS.log` (`[SR]`) and `dism.log`. Supports in-memory collection (`-ExportFiles $false`) for Mode `[2]` so the Mode `[2]` AI report receives complete companion context without writing `.evtx` bundles.
* **Module 7 — Unified Maximum-Detail AI Diagnostic Report:**
  * `Write-UnifiedAiDiagnosticReport`
  * Emits a comprehensive **14-section (`SECTION 0` through `SECTION 13`) forensic plain-text report** optimized for both human engineers and AI analysis, written in **Mode `[1]`** (inside the ZIP as `AI_Noteworthy_Events_Report.txt` AND as a sidecar `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt`) and **Mode `[2]`** (as a sidecar alongside the triage CSV):
    * `SECTION 0` — Executive Health Scorecard (9 diagnostic dimensions + automated Root-Cause Suspects & recommended next actions)
    * `SECTION 1` — Host, OS, Hardware, Disk Space, GPU, Memory, Pending Reboot & Stopped Auto-Start Services
    * `SECTION 2` — Severity Distribution, Category Breakdown & Benign Noise Accounting
    * `SECTION 3` — Top 10 Error Providers (`System` & `Application`)
    * `SECTION 4` — Deduplicated Event Signatures (sorted by Importance Score DESC then Count DESC, with first/last timestamps, burst duration, sample Record IDs, and up to 3 distinct variant messages)
    * `SECTION 5` — Chronological Noteworthy Event Timeline (strictly sorted `TimeCreated DESC`)
    * `SECTION 6` — Storage Health & SMART Reliability Counters
    * `SECTION 7` — PnP Device Errors & Problem Codes
    * `SECTION 8` — Kernel & Minidump Crash Inventory
    * `SECTION 9` — Windows RE (`reagentc /info`) & Secure Boot 2023 CA Servicing Telemetry
    * `SECTION 10` — Reliability Monitor History (`Win32_ReliabilityRecords`)
    * `SECTION 11` — Recently Installed Windows Updates / Hotfixes (Top 30)
    * `SECTION 12` — Servicing Log Highlights (`CBS.log` `[SR]` & `DISM.log` error/repair lines)
    * `SECTION 13` — Portable `.evtx` Export Manifest & Collection Notes
* **Module 8 — Archive Packaging:**
  * `Compress-DiagnosticBundle`
  * **Main (`25H2+`):** Uses `Compress-Archive -LiteralPath` for standard bundles (<1.8 GiB) and automatically routes large (>1.8 GiB) or failed archives to inbox `System32\tar.exe -a -c -f` (bypassing PowerShell 5.1's 2 GB `.NET 4.x` `ZipArchive` ceiling).
  * **Compat (`24H2 & Older`):** Enforces PowerShell 5.0/5.1's 2 GB per-file guard (~1.8 GiB threshold), uses `Compress-Archive -LiteralPath` -> automatic `.NET [System.IO.Compression.ZipFile]::CreateFromDirectory` fallback (for Windows 10 `1507`–`1709` / Server 2016 / PS 5.0) -> optional `System32\tar.exe -a -c -f` when present for `>1.8 GiB` bundles -> clean uncompressed folder retention.

---

## Output Bundle Structure (Mode 1 — Full Portable Bundle)

Mode `[1]` writes both the portable ZIP bundle and an immediately readable sidecar `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt` beside the ZIP. Mode `[2]` writes `EventViewer_Triage_<YYYYMMDD_HHmmss>.csv` plus the identical 14-section sidecar `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt`.

```text
AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt   # Standalone sidecar (Mode 1 & Mode 2)
EventViewer_Diagnostics_<YYYYMMDD_HHmmss>.zip              # Mode 1 portable bundle
├── AI_Noteworthy_Events_Report.txt                        # 14-section forensic AI report
├── priority_event_triage.csv                              # 11-column rated triage CSV
├── top_error_providers.csv                                # Top 10 System & App providers
├── evtx/
│   ├── evtx_export_manifest.csv
│   ├── System.evtx
│   ├── Application.evtx
│   ├── Setup.evtx
│   ├── Microsoft-Windows-WindowsUpdateClient_Operational.evtx
│   ├── Microsoft-Windows-Ntfs_Operational.evtx
│   ├── Microsoft-Windows-Diagnostics-Performance_Operational.evtx
│   ├── Microsoft-Windows-DriverFrameworks-UserMode_Operational.evtx
│   └── LocaleMetaData/
│       └── *.MTA
└── companion/
    ├── storage_reliability_counters.csv
    ├── reliability_records.csv
    ├── pnp_device_errors.csv
    ├── installed_hotfixes.csv
    ├── winre_status.txt                                   # reagentc /info ONLY (zero Wi-Fi keys)
    ├── secure_boot_servicing.csv                          # UEFICA2023Status / Error telemetry
    ├── crash_dump_inventory.csv
    ├── cbs_sr_tail.txt
    └── dism_log_tail.txt
```

---

## CSV Column Schemas

Every CSV file is written in UTF-8 without PowerShell type headers (`-NoTypeInformation`) and always emits its full header row even when zero rows match.

| CSV File | Edition | Columns |
| :--- | :--- | :--- |
| `priority_event_triage.csv` *(and Mode 2 `EventViewer_Triage_<YYYYMMDD_HHmmss>.csv`)* | Both | `Category`, `ImportanceRating`, `ImportanceScore`, `ImportanceTier`, `TimeCreated`, `LogName`, `EventId`, `ProviderName`, `Level`, `RecordId`, `Message` |
| `top_error_providers.csv` | Both | `LogName`, `ProviderName`, `CriticalErrorCount` |
| `evtx/evtx_export_manifest.csv` | Both | `Channel`, `Enabled`, `ExportExitCode`, `ArchiveExitCode`, `SizeMB`, `Status` |
| `companion/storage_reliability_counters.csv` | Both | `DeviceId`, `FriendlyName`, `MediaType`, `BusType`, `HealthStatus`, `OperationalStatus`, `SizeGB`, `CounterStatus`, `Temperature`, `TemperatureMax`, `Wear`, `PowerOnHours`, `ReadErrorsTotal`, `ReadErrorsUncorrected`, `WriteErrorsTotal`, `WriteErrorsUncorrected`, `ReadLatencyMax`, `WriteLatencyMax`, `FlushLatencyMax`, `StartStopCycleCount`, `LoadUnloadCycleCount` |
| `companion/reliability_records.csv` | Both | `TimeGenerated`, `SourceName`, `ProductName`, `EventId`, `Message` |
| `companion/pnp_device_errors.csv` | Both | `Status`, `Class`, `FriendlyName`, `InstanceId`, `ProblemCode`, `Present` |
| `companion/installed_hotfixes.csv` | Both | `HotFixID`, `Description`, `InstalledOn`, `Caption` |
| `companion/secure_boot_servicing.csv` | Both | `UEFISecureBootEnabled`, `UEFICA2023Status`, `WindowsUEFICA2023Capable`, `UEFICA2023Error`, `UEFICA2023ErrorEvent` |
| `companion/crash_dump_inventory.csv` | Both | `DumpType`, `Name`, `FullPath`, `SizeMB`, `CreationTime`, `LastWriteTime` |

---

## CLI Flags, Environment Variables & Exit Codes

All CLI flags accept either `/` or `-` prefixes and are automatically preserved across UAC elevation and Windows Terminal relaunches.

| Flag / Variable | Effect |
| :--- | :--- |
| `/ForcePS5` or `-ForcePS5` (`FORCE_PS5=1`) | Forces Windows PowerShell 5.0/5.1 even when PowerShell 7 (`pwsh.exe`) is installed. |
| `/NonInteractive` or `-NonInteractive` (`EVD_NONINTERACTIVE=1`) | Skips UAC GUI relaunch, Windows Terminal prompt, lookback/detail/mode prompts (defaults to 14-day, Level 2, Full ZIP + AI Report), GUI `notepad.exe` launch, and final `pause`. Requires an already-elevated shell. |
| `/NoWT` or `-NoWT` (`EVD_SKIP_WT_PROMPT=1`) | Skips the 15-second Windows Terminal relaunch prompt while keeping interactive triage prompts. |
| `/NoLog` or `-NoLog` (`EVD_NO_LOG=1`) | Disables automatic `Start-Transcript` session logging (`logs\Invoke-EventViewerDiagnostics*.log`). |
| `/NoScroll` or `-NoScroll` (`EVD_NO_SCROLL=1`) | Activates the VT alternate screen buffer (`CSI ?1049h`) during interactive console execution and restores the primary buffer (`CSI ?1049l`) on exit. |
| `/AllTime` or `-AllTime` (`EVD_ALL_TIME=1`) | Defaults Prompt 1 (and unattended `/NonInteractive` runs) to `[6] All Time` (entire retained event log history). |
| `/Level1`, `/Level2`, `/Level3` (`EVD_DETAIL_LEVEL=1\|2\|3`) | Sets the default output detail level (`1` = Summary, `2` = Medium default, `3` = Verbose / untruncated AI report messages). |

| Exit Code | Meaning |
| :--- | :--- |
| `0` | Diagnostic run completed (or elevated / Windows Terminal child instance launched successfully). |
| `1` | Missing Administrator privileges, UAC declined/timed out/unavailable, or unhandled runtime error. |
| `2` | Windows Event Log service (`EventLog`) is not running. |
| `99` | Embedded `#===PS1_START===` payload marker could not be located. |
| `9009` | Target PowerShell executable (`pwsh.exe` / `powershell.exe`) was not found. |
