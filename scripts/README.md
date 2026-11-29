# Scripts Directory — Modular Architecture Reference

This directory contains two standalone, pure-ASCII CRLF polyglot diagnostic scripts tailored to distinct Windows servicing baselines:

| File | Edition | Target Operating Systems | OS Build Range | PowerShell Runtime |
| :--- | :--- | :--- | :--- | :--- |
| [`Invoke-EventViewerDiagnostics.cmd`](Invoke-EventViewerDiagnostics.cmd) | **Main (`25H2+`)** | Windows 11 `25H2`, `26H1`, `26H2`, and newer | `26200+` | Windows PowerShell 5.1 |
| [`Invoke-EventViewerDiagnostics-Compat.cmd`](Invoke-EventViewerDiagnostics-Compat.cmd) | **Compat (`24H2 & Older`)** | Windows 10 (`1507`–`22H2`), Windows 11 (`21H2`–`24H2` & LTSC 2024), Windows Server `2016`–`2025` (Desktop & Server Core) | `10240` – `26100` | Windows PowerShell 5.0 & 5.1 |

---

## Hard Engineering Constraints (Enforced Across Both Scripts)

1. **Pure 7-Bit ASCII + CRLF Line Endings:** Zero UTF-8 BOM, zero non-ASCII glyphs, strict `\r\n` line endings (enforced via `.gitattributes`).
2. **In-Memory Polyglot Execution (Zero Temp `.ps1` Files):** The CMD bootstrap locks `PATH` and `CWD` to `System32`/`Sysnative`, reads the script itself after the `#===PS1_START===` marker via `[System.IO.File]::ReadAllLines`, and executes it in memory via `[ScriptBlock]::Create(...)`.
3. **Deterministic Strict Mode + Stderr-Safe Native Execution:** `Set-StrictMode -Version 2.0` and `$ErrorActionPreference = 'Stop'` globally, with all native executables (`wevtutil.exe`, `reagentc.exe`, `tar.exe`) routed through `Invoke-NativeCommand` so Windows PowerShell 5.0/5.1 never converts stderr lines into terminating `NativeCommandError` exceptions.
4. **Zero Deprecated or PS7-Only APIs:** No `wmic.exe`, `Get-EventLog`, `Get-WmiObject`, PowerShell 2.0, `VBScript`/`MSHTA.exe`, `net session`, or PowerShell 7-only syntax (`` `e ``, `ForEach-Object -Parallel`, `Start-ThreadJob`).
5. **Session-Only Guards (Zero Registry / Power-Plan Edits):** All console and power-state adjustments run strictly for the current process/thread and are unconditionally restored in `try/finally`.

---

## Internal Modular Layout (Shared Across Both Scripts)

Each standalone `.cmd` file contains a 4-stage CMD bootstrap layer and 7 embedded PowerShell modules (23 modular helper functions per script):

### CMD Bootstrap Layer (Lines above `#===PS1_START===`)
* **Stage 0 — Path & Architecture Bootstrap:** Captures `%~f0` and `%~dp0` with `DisableDelayedExpansion` (preventing `!` path corruption), resolves `%SystemRoot%\Sysnative` when launched under 32-bit WOW64, sets `EVD_VERSION` / `EVD_EDITION`, parses `/NonInteractive` and `/NoWT` switches, and locks `PATH` and `CWD` to `System32`.
* **Stage 1 — Service-Independent Admin Check & UAC Prompt:** Uses `fltmc.exe` and `whoami.exe /groups` (`S-1-5-16-12288`) instead of `net session`. Uses flat `goto` control flow to prevent CMD parenthesized `%ERRORLEVEL%` expansion bugs, and preserves `/NoWT` when relaunching via UAC.
* **Stage 2 — Optional Windows Terminal Switch:** Checks `$env:WT_SESSION` and trusted `wt.exe` install paths (`%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe` and `%ProgramFiles%\Windows Terminal\wt.exe`); prompts `[Y/N]` (20s timeout, default `No`) when interactive and relaunches in a dedicated elevated window (`wt.exe -w new new-tab ... /NoWT`).
* **Stage 3 — In-Memory Payload Loader:** Reads lines after `#===PS1_START===` without writing temporary files and propagates the PowerShell exit code.

### Embedded PowerShell Modules (Below `#===PS1_START===`)
* **Module 1 — Session-Only Win32 Guards & Terminal Progress:**
  * `Initialize-Win32Interop`, `Enter-SessionGuards`, `Exit-SessionGuards`, `Set-TerminalProgress`
  * Manages `SetThreadExecutionState(0x80000001 -> 0x80000000)`, `SetConsoleMode` (`ENABLE_EXTENDED_FLAGS` without `ENABLE_QUICK_EDIT_MODE`, using explicit unsigned `[uint32]` bitmasks), and `OSC 9;4` taskbar progress (`[char]27` / `[char]7`).
* **Module 2 — StrictMode-Safe Helpers, Native Runner & Environment Context:**
  * `Get-SafeProperty`, `Invoke-NativeCommand`, `Test-IsAdministrator`, `Test-IsInteractiveSession`, `Get-HostEnvironmentInfo`, `Read-TimedChoice`, `Resolve-WritableOutputDir`
  * Reads `DisplayVersion`/`ReleaseId` and `UBR`, falls back to `HKLM:\...\CurrentVersion` Registry if `Winmgmt`/CIM is degraded, detects Server/Server Core in **Compat**, and falls back across `%SCRIPT_DIR%` -> `%TEMP%` -> `%PUBLIC%\Documents`.
* **Module 3 — Safe `Get-WinEvent` Query & Formatting Helpers:**
  * `Get-LogProviderLookup`, `Select-RegisteredProviders`, `Invoke-SafeWinEventQuery`, `Get-SafeEventTimestamp`, `Format-EventMessage`, `Add-TriagedEvent`, `Save-TriageCsv`
  * Queries `(Get-WinEvent -ListLog <LogName>).ProviderNames` to build per-log provider allowlists (with automatic per-provider retry fallback if `LogsAndProvidersDontOverlap` occurs), handles `NoMatchingEventsFound`, falls back to `$EventRecord.Properties.Value` when local message DLLs are missing, and always writes CSV headers even when 0 events match.
* **Module 4 — Six-Stage Event Viewer Triage Engine:**
  * `Invoke-EventTriagePipeline`
  * Runs Checks 1/6 through 6/6 and retains complete, deduplicated, untruncated records for CSV export while capping console display output. In **Main (`25H2+`)**, Check 5/6 also displays `UEFICA2023Status` and `WindowsUEFICA2023Capable`.
* **Module 5 — Portable `.evtx` Exports (`wevtutil`):**
  * `Export-PortableEvtxLogs`
  * Probes channels with `wevtutil gl`, exports with `wevtutil epl /ow:true`, archives localized metadata (`LocaleMetaData\*.MTA`) with `wevtutil al` (all via stderr-safe `Invoke-NativeCommand`), and writes `evtx_export_manifest.csv`.
* **Module 6 — Companion System Diagnostics:**
  * `Read-SharedLogTail`, `Export-CompanionDiagnostics`
  * **Shared in Both:** `Get-PhysicalDisk | Get-StorageReliabilityCounter` (with `Win32_DiskDrive` CIM fallback), `Win32_ReliabilityRecords` (Server/Server Core safe in **Compat**), `Get-PnpDevice -Status Error,Degraded` (with culture-invariant `CmdletizationQuery_NotFound` handling and `Win32_PnPEntity` CIM fallback), `Get-HotFix` (with `Win32_QuickFixEngineering` CIM fallback), crash dump metadata inventory (`Minidump\*.dmp` & `MEMORY.DMP`), and shared-read (`FileShare.ReadWrite | Delete`) circular-buffer tails of `CBS.log` (`[SR]`) and `dism.log`.
  * **Added in Main (`25H2+`):** Quick Machine Recovery & WinRE status (`reagentc.exe /info` & `/getrecoverysettings` -> `quick_machine_recovery.txt`) and Secure Boot 2023 CA Servicing registry telemetry (`secure_boot_servicing.csv`).
* **Module 7 — Archive Packaging:**
  * `Compress-DiagnosticBundle`
  * **Main (`25H2+`):** Uses `Compress-Archive -LiteralPath` for standard bundles (<1.8 GiB) and automatically routes large (>1.8 GiB) or failed archives to inbox `System32\tar.exe -a -c -f` (bypassing PowerShell 5.1's 2 GB `.NET 4.x` `ZipArchive` ceiling).
  * **Compat (`24H2 & Older`):** Enforces PowerShell 5.0/5.1's 2 GB per-file guard (~1.8 GiB threshold), uses `Compress-Archive -LiteralPath` with an automatic `.NET [System.IO.Compression.ZipFile]::CreateFromDirectory` fallback (for Windows 10 1507/1511 PS 5.0 module quirks), and retains the uncompressed folder if both fail.

---

## Output Bundle Structure (Mode 1 — Full Portable Bundle)

```text
EventViewer_Diagnostics_<YYYYMMDD_HHmmss>.zip
├── diagnostics_summary.txt
├── priority_event_triage.csv
├── top_error_providers.csv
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
    ├── quick_machine_recovery.txt          # Main (25H2+) only
    ├── secure_boot_servicing.csv           # Main (25H2+) only
    ├── crash_dump_inventory.csv
    ├── cbs_sr_tail.txt
    └── dism_log_tail.txt
```

---

## CSV Column Schemas

Every CSV file is written in UTF-8 without PowerShell type headers (`-NoTypeInformation`) and always emits its header row even when zero rows match.

| CSV File | Edition | Columns |
| :--- | :--- | :--- |
| `priority_event_triage.csv` *(and Mode 2 `EventViewer_Triage_<YYYYMMDD_HHmmss>.csv`)* | Both | `Category`, `TimeCreated`, `LogName`, `EventId`, `ProviderName`, `Level`, `RecordId`, `Message` |
| `top_error_providers.csv` | Both | `LogName`, `ProviderName`, `CriticalErrorCount` |
| `evtx/evtx_export_manifest.csv` | Both | `Channel`, `Enabled`, `ExportExitCode`, `ArchiveExitCode`, `SizeMB`, `Status` |
| `companion/storage_reliability_counters.csv` | Both | `DeviceId`, `FriendlyName`, `MediaType`, `BusType`, `HealthStatus`, `OperationalStatus`, `SizeGB`, `CounterStatus`, `Temperature`, `TemperatureMax`, `Wear`, `PowerOnHours`, `ReadErrorsTotal`, `ReadErrorsUncorrected`, `WriteErrorsTotal`, `WriteErrorsUncorrected`, `ReadLatencyMax`, `WriteLatencyMax`, `FlushLatencyMax`, `StartStopCycleCount`, `LoadUnloadCycleCount` |
| `companion/reliability_records.csv` | Both | `TimeGenerated`, `SourceName`, `ProductName`, `EventId`, `Message` |
| `companion/pnp_device_errors.csv` | Both | `Status`, `Class`, `FriendlyName`, `InstanceId`, `ProblemCode`, `Present` |
| `companion/installed_hotfixes.csv` | Both | `HotFixID`, `Description`, `InstalledOn`, `Caption` |
| `companion/secure_boot_servicing.csv` | **Main (`25H2+`)** | `UEFISecureBootEnabled`, `UEFICA2023Status`, `WindowsUEFICA2023Capable`, `UEFICA2023Error`, `UEFICA2023ErrorEvent` |
| `companion/crash_dump_inventory.csv` | Both | `DumpType`, `Name`, `FullPath`, `SizeMB`, `CreationTime`, `LastWriteTime` |

---

## CLI Flags, Environment Variables & Exit Codes

| Flag / Variable | Effect |
| :--- | :--- |
| `/NonInteractive` or `-NonInteractive` (`EVD_NONINTERACTIVE=1`) | Skips UAC GUI relaunch, Windows Terminal prompt, lookback/mode prompts (defaults to 14-day Full ZIP Bundle), and final `pause`. Requires an already-elevated shell. |
| `/NoWT` or `-NoWT` (`EVD_SKIP_WT_PROMPT=1`) | Skips the 20-second Windows Terminal relaunch prompt while keeping interactive triage prompts (automatically preserved across UAC elevation). |

| Exit Code | Meaning |
| :--- | :--- |
| `0` | Diagnostic run completed (or elevated / Windows Terminal child instance launched successfully). |
| `1` | Missing Administrator privileges, UAC declined/timed out/unavailable, or unhandled runtime error. |
| `2` | Windows Event Log service (`EventLog`) is not running. |
| `99` | Embedded `#===PS1_START===` payload marker could not be located. |
| `9009` | Windows PowerShell executable (`powershell.exe`) was not found under `System32`/`Sysnative`. |
