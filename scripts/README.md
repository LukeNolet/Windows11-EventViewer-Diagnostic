# Scripts Directory — Modular Architecture Reference

This directory contains two standalone, pure-ASCII CRLF polyglot diagnostic scripts (**v2.5.0**) tailored to distinct Windows servicing baselines:

| File | Edition | Target Operating Systems | OS Build Range | PowerShell Runtime |
| :--- | :--- | :--- | :--- | :--- |
| [`Invoke-EventViewerDiagnostics.cmd`](Invoke-EventViewerDiagnostics.cmd) | **Main (`25H2+`)** | Windows 11 `25H2`, `26H1`, `26H2`, and newer | `26200+` | PowerShell 7.x (`pwsh.exe`) -> Windows PowerShell 5.1 fallback (`/ForcePS5`) |
| [`Invoke-EventViewerDiagnostics-Compat.cmd`](Invoke-EventViewerDiagnostics-Compat.cmd) | **Compat (`24H2 & Older`)** | Windows 10 (`1507`–`22H2`), Windows 11 (`21H2`–`24H2` & LTSC 2024), Windows Server `2016`–`2025` (Desktop & Server Core) | `10240` – `26100` | PowerShell 7.x (`pwsh.exe`) -> Windows PowerShell 5.0 / 5.1 fallback (`/ForcePS5`) |

---

## Hard Engineering Constraints (Enforced Across Both Scripts)

1. **Pure 7-Bit ASCII + CRLF Line Endings:** Zero UTF-8 BOM, zero non-ASCII glyphs, strict `\r\n` line endings (enforced via `.gitattributes`).
2. **In-Memory Polyglot Execution (Zero Temp `.ps1` Files):** The CMD bootstrap locks `PATH` and `CWD` to `System32`/`Sysnative`, elevates via signed `System32\cmd.exe /c call "%SCRIPT_PATH%"` (`Start-Process -Verb RunAs`, eliminating MOTW warnings without writing any temporary `.ps1`), reads the script after `#===PS1_START===` via `[System.IO.File]::ReadAllLines`, and executes it in memory via `[ScriptBlock]::Create(...)`.
3. **WinRE Credential Hygiene:** Queries **`reagentc.exe /info` only** (`winre_status.txt`). Never executes `reagentc.exe /getrecoverysettings`, preventing any read or export of WinRE Wi-Fi passwords.
4. **Deterministic Strict Mode + Stderr-Safe Native Execution:** `Set-StrictMode -Version 2.0`, `$VerbosePreference = 'SilentlyContinue'`, and `$ErrorActionPreference = 'Stop'` globally, with all native executables (`wevtutil.exe`, `reagentc.exe`, `pnputil.exe`, `manage-bde.exe`, `tar.exe`) routed through `Invoke-NativeCommand` (zero raw `2>$null`) so Windows PowerShell 5.0/5.1 never converts stderr lines into terminating `NativeCommandError` exceptions.
5. **Zero Deprecated or PS7-Only APIs:** No `wmic.exe`, `Get-EventLog`, `Get-WmiObject`, `Win32_Product`, PowerShell 2.0, `VBScript`/`MSHTA.exe`, `net session`, or PowerShell 7-only syntax (`` `e ``, `ForEach-Object -Parallel`, `Start-ThreadJob`, unguarded `$PSVersionTable.PSEdition`).
6. **Session-Only Guards (Zero Registry / Power-Plan Edits):** All console (`STD_INPUT_HANDLE` QuickEdit + `STD_OUTPUT_HANDLE` `ENABLE_VIRTUAL_TERMINAL_PROCESSING`), universal alternate-buffer No-Scroll (default-ON across interactive Windows Terminal & VT-capable `conhost.exe`, opt-out via `/AllowScroll`), and power-state adjustments run strictly for the current process/thread, display a `[SHIELD]` status banner, and are unconditionally restored in `try/finally`: QuickEdit first, then the alternate buffer is left and the captured session output is replayed into normal scrollback (`Toolkit-ScrollbackReplay`), then the key-flushed `ENTER`/`ESC` prompt is shown (`TOOLKIT_PAUSED_FLAG`) so text can be copied before the window closes.

---

## Internal Modular Layout (Shared Across Both Scripts)

Each standalone `.cmd` file contains a 4-stage CMD bootstrap layer and **8 embedded PowerShell modules (31 modular helper functions per script)** plus the Main Entrypoint:

### CMD Bootstrap Layer (Lines above `#===PS1_START===`)
* **Stage 0 — Path, Runtime & CLI Flag Bootstrap:** Captures `%~f0` and `%~dp0` with `DisableDelayedExpansion` (preventing `!` path corruption), resolves `%SystemRoot%\Sysnative` under 32-bit WOW64, initializes `TOOLKIT_PAUSED_FLAG`, sets `EVD_VERSION=2.5.0` / `EVD_EDITION`, parses all 10 switches (`/ForcePS5`, `/NonInteractive`, `/NoWT`, `/NoLog`, `/AllowScroll`, `/NoScroll`, `/AllTime`, `/Level1`, `/Level2`, `/Level3`), auto-detects `%ProgramW6432%\PowerShell\7\pwsh.exe` with Windows PowerShell 5.0/5.1 fallback, and locks `PATH` and `CWD` to `System32`.
* **Stage 1 — Service-Independent Admin Check & Signed Zero-Temp UAC Prompt:** Uses `fltmc.exe` and `whoami.exe /groups` (`S-1-16-12288`) instead of `net session`. Prompts `[Y/N]` (60s timeout, default `Yes`), uses flat `goto` control flow to prevent CMD parenthesized `%ERRORLEVEL%` expansion bugs, checks `[Environment]::UserInteractive`, and elevates signed `System32\cmd.exe /c call "%SCRIPT_PATH%"` preserving all active CLI switches without temp files or MOTW popups.
* **Stage 2 — Automatic Windows Terminal Handoff:** Checks `$env:WT_SESSION`, guards against `;` in `%SCRIPT_PATH%` (`wt.exe` command delimiter), and checks trusted `wt.exe` install paths (`%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe`, `%ProgramFiles%\Windows Terminal\wt.exe`, `%LOCALAPPDATA%\Programs\Windows Terminal\wt.exe`); when interactive without `/NoWT`, launches a dedicated elevated window directly via built-in `start "" "%WT_EXE%" -w new new-tab --title ... -d "%SystemRoot%\System32" -- "%SystemRoot%\System32\cmd.exe" /c call "%SCRIPT_PATH%" /NoWT` (always targeting 64-bit `System32\cmd.exe`, never `Sysnative`, and avoiding nested `cmd.exe /c` quote-stripping).
* **Stage 3 — In-Memory Payload Loader:** Reads lines after `#===PS1_START===` without writing temporary files, propagates the PowerShell exit code, and skips the fallback `pause` when PowerShell already completed its key-flushed `ENTER` pause (`TOOLKIT_PAUSED_FLAG`).

### Embedded PowerShell Modules (Below `#===PS1_START===`)
* **Module 1 — Session-Only Win32 Guards, Universal VT No-Scroll & Terminal Progress:**
  * `Initialize-Win32Interop`, `Set-TerminalProgress`, `Enter-SessionGuards`, `Exit-SessionGuards`
  * Manages `SetThreadExecutionState(0x80000001 -> 0x80000000)`, `SetConsoleMode` on `STD_INPUT_HANDLE` (clears `ENABLE_QUICK_EDIT_MODE` with `ENABLE_EXTENDED_FLAGS`) and `STD_OUTPUT_HANDLE` (enables `ENABLE_VIRTUAL_TERMINAL_PROCESSING` on `conhost.exe` and restores the original mode on exit), universal No-Scroll alternate buffer (`CSI ?1049h` / `CSI ?1049l`, default-ON when interactive & VT-capable unless `/AllowScroll`), `[SHIELD]` status banner, and `OSC 9;4` taskbar progress (`[char]27` / `[char]7`).
* **Module 2 — Safe Helpers, Native Runner & Detailed System Context:**
  * `Get-SafeProperty`, `Get-ItemCount`, `Invoke-NativeCommand`, `Test-IsAdministrator`, `Test-IsInteractiveSession`, `Get-HostEnvironmentInfo`, `Get-DetailedSystemProfile`, `Read-TimedChoice`, `Resolve-WritableOutputDir`
  * Collects OS release (`DisplayVersion`/`ReleaseId` + `UBR`) with `HKLM:\...\CurrentVersion` Registry fallback if `Winmgmt`/CIM is degraded, detects Server & Server Core (`ServerLevels\Server-Gui-Shell` / `InstallationType`), reads PS 5.0-safe `PowerShellEdition`, builds the full hardware/SystemSKU/storage/GPU/memory/BitLocker (`manage-bde.exe` via `Invoke-NativeCommand`)/pending-reboot/stopped-auto-services profile via `Get-DetailedSystemProfile`, wraps `choice.exe` with `| Out-Host` in `Read-TimedChoice` (preventing pipeline pollution), and resolves writable output across `%SCRIPT_DIR%` -> `%TEMP%` -> `%PUBLIC%\Documents`.
* **Module 3 — Event Rating, Noise Filtering & Safe `Get-WinEvent` Helpers:**
  * `Get-EventImportanceRating`, `Test-IsBenignEventNoise`, `Show-TerminalOnlyErrorTranslations`, `Get-LogProviderLookup`, `Select-RegisteredProviders`, `Invoke-SafeWinEventQuery`, `Get-SafeEventTimestamp`, `Get-SafeEventId`, `Get-SafeProviderName`, `Format-EventMessage`, `Add-TriagedEvent`, `Save-TriageCsv`
  * Unifies event priority into 4 bracketed tiers (`5/5 [CRITICAL-P0]`, `4/5 [HIGH-P1]`, `3/5 [MEDIUM-P2]`, `2/5 [LOW-P3]`), suppresses known benign background noise (`DCOM 10016`, `DeviceSetupManager 131/200/201/202`, `Security-SPP`, `Time-Service 129/134`, routine SCM/EventLog/Kernel/Winlogon/WUClient Info events), prints console-only hex/NTSTATUS error translations (`Show-TerminalOnlyErrorTranslations`), queries `(Get-WinEvent -ListLog <LogName>).ProviderNames` (with per-provider retry fallback on `LogsAndProvidersDontOverlap`), falls back to `$EventRecord.Properties.Value` when local message DLLs are absent, and always writes full 11-column headers in `Save-TriageCsv` even when 0 events match.
* **Module 4 — Six-Stage Event Viewer Triage Engine:**
  * `Invoke-EventTriagePipeline`
  * Runs Checks 1/6 through 6/6: `EventLog` service health; `Kernel-Power 41` / `BugCheck 1001` / `EventLog 6008` / `WHEA-Logger`; Storage/NVMe providers; App Crashes (`1000`), Hangs (`1002`), and WER (`1001`, up to 500); Windows Update (`System` + `Operational`), `Setup` (Levels `1–3`), `TPM-WMI`, and official Microsoft Learn Secure Boot 2023 CA servicing telemetry (`NotStarted`/`InProgress`/`PendingReboot`/`Updated`/`Failed` + `UEFICA2023Error`/`UEFICA2023ErrorEvent`); and Top 10 Critical/Error providers per log plus ingestion of non-duplicate, non-benign general `System`/`Application` Critical & Error events.
* **Module 5 — Portable `.evtx` Exports (`wevtutil epl` + `wevtutil al` / `LocaleMetaData`):**
  * `Export-PortableEvtxLogs`
  * Probes 7 diagnostic channels with `wevtutil gl`, exports with `wevtutil epl /ow:true`, archives localized metadata (`LocaleMetaData\*.MTA`) with `wevtutil al` (all via stderr-safe `Invoke-NativeCommand`), and writes `evtx_export_manifest.csv`.
* **Module 6 — Companion Diagnostics (12 Collectors: Storage, RAC, PnP, Hotfix, WUA, WinRE, SB, Dumps, CBS/DISM, Driver Store, Signed Drivers, Installed Programs):**
  * `Read-SharedLogTail`, `Export-CompanionDiagnostics`
  * Collects `Get-PhysicalDisk | Get-StorageReliabilityCounter` (with `Win32_DiskDrive` CIM fallback), `Win32_ReliabilityRecords` (Server/Server Core safe in **Compat**), `Get-PnpDevice -Status Error,Degraded` (`CmdletizationQuery_NotFound` safe + `Win32_PnPEntity` CIM fallback), `Get-HotFix` (`Win32_QuickFixEngineering` CIM fallback), **Windows Update Agent COM History** (`Microsoft.Update.Session` up to 200 installed updates with `Marshal.ReleaseComObject` cleanup), WinRE status (`reagentc.exe /info` only -> `winre_status.txt`), Secure Boot 2023 CA servicing registry values (`secure_boot_servicing.csv`), crash dump metadata inventory (`Minidump\*.dmp` & `MEMORY.DMP`), shared-read (`FileShare.ReadWrite | Delete`) circular-buffer tails of `CBS.log` (`[SR]`) and `dism.log`, **Windows Driver Store** (`pnputil.exe /enum-drivers` via `Invoke-NativeCommand`), **Signed Hardware Drivers** (`Win32_PnPSignedDriver`), and **All Installed Programs** via Registry `Uninstall` keys (HKLM, WOW6432Node, HKCU — never `Win32_Product`, with `YYYY-MM-DD` normalized dates). Supports in-memory collection (`-ExportFiles $false`) for Mode `[2]` so the Mode `[2]` AI dossier receives all 12 companion datasets without writing `.evtx` bundles.
* **Module 7 — Unified Maximum-Detail AI Forensic Diagnostic Dossier:**
  * `Write-UnifiedAiDiagnosticReport`
  * Emits a comprehensive **17-section (`SECTION 0` through `SECTION 16`) UTF-8 No-BOM forensic dossier** prefixed with the **7-rule `[AI_INSTRUCTIONS]` contract** and `[TIME-FILTERABLE: YES / HYBRID / NO]` tags, written in **Mode `[1]`** (inside the ZIP as `AI_Noteworthy_Events_Report.txt` AND as a sidecar via wildcard-safe `[System.IO.Path]::GetDirectoryName($zipPath)`) and **Mode `[2]`** (as a sidecar alongside the triage CSV):
    * `[AI_INSTRUCTIONS]` — 7 strict grounding, time-window filtering/re-tally, OEM/WHQL driver verification, cross-section triage, output format, requestable ZIP inventory, and read-only vs system-modifying caution rules
    * `SECTION 0` — Executive Health Scorecard (10 diagnostic dimensions incl. BitLocker + `[CRITICAL-P0]`/`[HIGH-P1]`/`[MEDIUM-P2]` Root-Cause Suspects)
    * `SECTION 1` — Host, OS, Hardware (`Manufacturer`/`Model`/`SystemSKU`), Disk Space, GPU, Memory, BitLocker, Pending Reboot & Stopped Auto-Start Services `[TIME-FILTERABLE: NO]`
    * `SECTION 2` — Priority Tier Breakdown (`P0`–`P3`), Severity Distribution & Benign Noise Accounting
    * `SECTION 3` — Top 10 Error Providers (`System` & `Application`)
    * `SECTION 4` — Deduplicated Event Signatures (Importance Score DESC, Count DESC; `TimeSpan`, individual `Timestamps`, `RecordIds`, up to 3 distinct variant messages — untruncated at Level 3) `[TIME-FILTERABLE: YES]`
    * `SECTION 5` — Full Chronological Noteworthy Event Timeline (`TimeCreated DESC`, up to 100,000 untruncated rows at Level 3) `[TIME-FILTERABLE: YES]`
    * `SECTION 6` — Storage Health & SMART Reliability Counters `[TIME-FILTERABLE: NO]`
    * `SECTION 7` — PnP Device Errors & Problem Codes `[TIME-FILTERABLE: NO]`
    * `SECTION 8` — Kernel & Minidump Crash Inventory `[TIME-FILTERABLE: YES]`
    * `SECTION 9` — Windows RE (`reagentc /info`) & Secure Boot 2023 CA Servicing Telemetry `[TIME-FILTERABLE: NO]`
    * `SECTION 10` — Reliability Monitor History (`Win32_ReliabilityRecords`) `[TIME-FILTERABLE: YES]`
    * `SECTION 11` — All Installed Windows Updates (`Get-HotFix` all KBs + WUA COM History up to 200) `[TIME-FILTERABLE: HYBRID]`
    * `SECTION 12` — Servicing Log Highlights (`CBS.log` `[SR]` & `DISM.log` real errors, filtering benign `DummyPath-2BA51B78` / `DismInitializeInternal` probe lines) `[TIME-FILTERABLE: YES]`
    * `SECTION 13` — Windows Driver Store (`pnputil /enum-drivers`) `[TIME-FILTERABLE: NO]`
    * `SECTION 14` — Hardware Identified & Signed Driver Versions (`Win32_PnPSignedDriver`) `[TIME-FILTERABLE: NO]`
    * `SECTION 15` — All Installed Programs (Registry `Uninstall` Keys, `YYYY-MM-DD`) `[TIME-FILTERABLE: HYBRID]`
    * `SECTION 16` — Portable `.evtx` Export Manifest & Collection Notes
* **Module 8 — Archive Packaging:**
  * `Compress-DiagnosticBundle`
  * **Main (`25H2+`):** Uses `Compress-Archive -LiteralPath` for standard bundles (<1.8 GiB) and automatically routes large (>1.8 GiB) or failed archives to inbox `System32\tar.exe -a -c -f` (bypassing PowerShell 5.1's 2 GB `.NET 4.x` `ZipArchive` ceiling).
  * **Compat (`24H2 & Older`):** Enforces PowerShell 5.0/5.1's 2 GB per-file guard (~1.8 GiB threshold), uses `Compress-Archive -LiteralPath` -> automatic `.NET [System.IO.Compression.ZipFile]::CreateFromDirectory` fallback (for Windows 10 `1507`–`1709` / Server 2016 / PS 5.0) -> optional `System32\tar.exe -a -c -f` when present for `>1.8 GiB` bundles -> clean uncompressed folder retention.

---

## Output Bundle Structure (Mode 1 — Full Portable Bundle)

Mode `[1]` writes both the portable ZIP bundle and an immediately readable sidecar `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt` beside the ZIP. Mode `[2]` writes `EventViewer_Triage_<YYYYMMDD_HHmmss>.csv` plus the identical 17-section sidecar `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt`.

```text
AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt   # Standalone sidecar (Mode 1 & Mode 2)
EventViewer_Diagnostics_<YYYYMMDD_HHmmss>.zip              # Mode 1 portable bundle
├── AI_Noteworthy_Events_Report.txt                        # 17-section forensic AI dossier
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
    ├── wua_update_history.csv                             # WUA COM installed update history
    ├── driver_store.csv                                   # pnputil /enum-drivers OEM store
    ├── hardware_signed_drivers.csv                        # Win32_PnPSignedDriver table
    ├── installed_programs.csv                             # Registry Uninstall software list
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
| `companion/wua_update_history.csv` | Both | `Date`, `Title` |
| `companion/driver_store.csv` | Both | `PublishedName`, `OriginalName`, `Provider`, `Class`, `Version`, `Signer` |
| `companion/hardware_signed_drivers.csv` | Both | `Class`, `DeviceName`, `Manufacturer`, `Provider`, `Version`, `DriverDate`, `InfName`, `IsSigned`, `Signer` |
| `companion/installed_programs.csv` | Both | `Name`, `Version`, `Publisher`, `InstallDate` |
| `companion/secure_boot_servicing.csv` | Both | `UEFISecureBootEnabled`, `UEFICA2023Status`, `WindowsUEFICA2023Capable`, `UEFICA2023Error`, `UEFICA2023ErrorEvent` |
| `companion/crash_dump_inventory.csv` | Both | `DumpType`, `Name`, `FullPath`, `SizeMB`, `CreationTime`, `LastWriteTime` |

---

## CLI Flags, Environment Variables & Exit Codes

All 10 CLI flags accept either `/` or `-` prefixes and are automatically preserved across UAC elevation and Windows Terminal relaunches. `/?` prints the list. They are parsed by the shared launcher block, which sets `TOOLKIT_*` variables; the `:TOOL_ADAPTER` section maps them to the `EVD_*` names below.

| Flag / Variable | Effect |
| :--- | :--- |
| `/ForcePS5` or `-ForcePS5` (`FORCE_PS5=1`) | Forces Windows PowerShell 5.0/5.1 even when PowerShell 7 (`pwsh.exe`) is installed. |
| `/NonInteractive` or `-NonInteractive` (`EVD_NONINTERACTIVE=1`) | Skips UAC GUI relaunch, Windows Terminal handoff, lookback/detail/mode prompts (defaults to 14-day, Level 2, Full ZIP + AI Dossier), GUI `notepad.exe` launch, and final pause. Requires an already-elevated shell. |
| `/NoWT` or `-NoWT` (`EVD_SKIP_WT=1`) | Stays in the current console host (`conhost.exe`) instead of auto-launching Windows Terminal while keeping interactive triage prompts. |
| `/NoLog` or `-NoLog` (`EVD_NO_LOG=1`) | Disables automatic `Start-Transcript` session logging (`logs\Invoke-EventViewerDiagnostics*.log`). |
| `/AllowScroll` or `-AllowScroll` (`EVD_ALLOW_SCROLL=1`) | Disables the default-ON universal VT alternate screen buffer (`CSI ?1049h`) so console scrollback remains enabled. |
| `/NoScroll` or `-NoScroll` (`EVD_NO_SCROLL=1`) | Retained for CLI backward compatibility (No-Scroll is now enabled by default in interactive VT-capable terminals; ignored if `/AllowScroll` or `/NonInteractive` is set). |
| `/AllTime` or `-AllTime` (`EVD_ALL_TIME=1`) | Defaults Prompt 1 (and unattended `/NonInteractive` runs) to `[6] All Time` (entire retained event log history). |
| `/Level1`, `/Level2`, `/Level3` (`EVD_DETAIL_LEVEL=1\|2\|3`) | Sets the default output detail level (`1` = Summary, `2` = Medium default, `3` = Verbose / untruncated AI dossier). |

| Exit Code | Meaning |
| :--- | :--- |
| `0` | Diagnostic run completed (or elevated / Windows Terminal child instance launched successfully). |
| `1` | Missing Administrator privileges, UAC declined/timed out/unavailable, or unhandled runtime error. |
| `2` | Windows Event Log service (`EventLog`) is not running. |
| `99`, `9009` | No longer used. A missing `#===PS1_START===` marker or a missing PowerShell executable now exits `1` (shared launcher). |
