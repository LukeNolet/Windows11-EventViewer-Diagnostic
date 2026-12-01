# Windows Event Viewer & System Diagnostics Toolkit

![Main Target](https://img.shields.io/badge/Main%20Script-Windows%2011%2025H2%2B%20(26200%2B)-0078D4?logo=windows)
![Compat Target](https://img.shields.io/badge/Compat%20Script-Win%2010%20%7C%2011%2024H2%20%7C%20Server%202016--2025-5C2D91?logo=windows)
![PowerShell](https://img.shields.io/badge/PowerShell-7.x%20Auto--Detect%20%2F%205.0%20%2F%205.1%20StrictMode%202.0-5391FE?logo=powershell)
![Encoding](https://img.shields.io/badge/Encoding-Pure%20ASCII%20CRLF-2EA44F)
![Release](https://img.shields.io/badge/Release-v2.5.0-blue)

Standalone, pure-ASCII Windows Command Script (`.cmd`) polyglots powered by PowerShell 7.x (`pwsh.exe`, auto-detected) with automatic Windows PowerShell 5.0/5.1 fallback (`Set-StrictMode -Version 2.0`) for endpoint and server crash triage, unexpected reboot analysis, storage health auditing, portable `.evtx` log archiving (`wevtutil epl` + `wevtutil al`), 12-collector companion system & driver/software inventory, and a **17-section maximum-detail AI forensic diagnostic dossier** (`AI_Noteworthy_Events_Report.txt`) with an embedded **7-rule `[AI_INSTRUCTIONS]` contract**.

The toolkit is split into two zero-dependency standalone scripts so modern **Windows 11 25H2+** systems get native 25H2+ diagnostics while **Windows 11 24H2 and older / Windows 10 / Windows Server 2016–2025** retain dedicated cross-version compatibility fallback layers.

For a module-by-module breakdown of both scripts (8 PowerShell modules, 31 functions), 17-section AI dossier schema, CSV column schemas, CLI flags, and exit codes, see [`scripts/README.md`](scripts/README.md). A print-ready technician quick-reference guide is also available at [`docs/Windows11_EventViewer_Diagnostics_Guide.pdf`](docs/Windows11_EventViewer_Diagnostics_Guide.pdf).

---

## Which Script Should I Use?

| Standalone Script | Target Operating Systems & Builds | Runtime | Key Differentiators |
| :--- | :--- | :--- | :--- |
| **[`scripts/Invoke-EventViewerDiagnostics.cmd`](scripts/Invoke-EventViewerDiagnostics.cmd)** *(Main)* | **Windows 11 `25H2` and newer** (`25H2` `26200`, `26H1` `28000`, `26H2` `26300`, and newer builds `26200+`) | PowerShell **7.x** (`pwsh.exe`) -> Windows PowerShell **5.1** fallback (`/ForcePS5`) | 17-section maximum-detail AI forensic dossier with 7-rule `[AI_INSTRUCTIONS]` (Mode 1 & Mode 2), WinRE status (`reagentc /info` only — zero Wi-Fi credential exposure), **Secure Boot 2023 CA Servicing** registry telemetry (`UEFICA2023Status` / `WindowsUEFICA2023Capable` / `UEFICA2023Error`), full WUA/Driver Store/Signed Drivers/Installed Programs inventory, and inbox **`System32\tar.exe`** ZIP64 packaging to bypass PowerShell 5.1's 2 GB `.NET 4.x` `Compress-Archive` ceiling. |
| **[`scripts/Invoke-EventViewerDiagnostics-Compat.cmd`](scripts/Invoke-EventViewerDiagnostics-Compat.cmd)** *(Compatibility)* | **Windows 11 `24H2` and older** (`21H2`–`24H2`, LTSC 2024), **Windows 10** (`1507`–`22H2`, LTSB/LTSC/ESU), and **Windows Server `2016`–`2025`** (Desktop Experience & Server Core, builds `<= 26100`) | PowerShell **7.x** (`pwsh.exe`) -> Windows PowerShell **5.0 / 5.1** fallback (`/ForcePS5`) | Full 13-subsystem compatibility fallback chain: PS 5.0 safety (no PS 5.1-only properties), Server Core auto-detection (`ServerLevels` / `InstallationType`, skips GUI Notepad launch & avoids false Server Reliability Monitor warnings), `Win32_DiskDrive`, `Win32_PnPEntity`, `Win32_QuickFixEngineering`, Registry OS fallback, `.NET System.IO.Compression.ZipFile::CreateFromDirectory` fallback for PS 5.0 / Server 2016 / Win10 `1507`–`1709`, plus optional `System32\tar.exe` for `>1.8 GiB` bundles when available — alongside the identical 17-section AI forensic dossier. |

> **Note on Windows Server 2025 (`Build 26100`):** Per official Microsoft Learn release information, Windows Server 2025 shares the `26100` servicing baseline with Windows 11 `24H2` and requires Server/Server Core handling (such as disabled-by-default `Win32_ReliabilityRecords`), so Windows Server 2016–2025 belongs to **`Invoke-EventViewerDiagnostics-Compat.cmd`**. Both scripts automatically detect the host build at runtime and display an advisory if run on the other tier while still completing safely.

---

## Key Capabilities (Both Standalone Scripts)

* **Maximum-Detail 17-Section AI Forensic Dossier (`SECTION 0`–`SECTION 16`):** Generated in UTF-8 No-BOM in **both Mode `[1]` (Full ZIP + Sidecar) AND Mode `[2]` (CSV + Sidecar)** as `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt`. Includes:
  * **Embedded 7-Rule `[AI_INSTRUCTIONS]` Contract:** Grounding to official Microsoft Learn/Support, OEM websites, and ElevenForum; per-section `[TIME-FILTERABLE: YES / HYBRID / NO]` rules anchored to `Collected At` (`T_now`) with mandatory re-tallying; OEM & WHQL-only driver verification; cross-section triage workflow; detailed error-by-error output format; complete requestable ZIP file index; and mandatory `[READ-ONLY VERIFICATION]` vs `[SYSTEM-MODIFYING ACTION]` caution policy.
  * **10-Dimension Executive Health Scorecard & Root-Cause Suspects (`SECTION 0`):** `Hardware/WHEA`, `Crashes/Dumps`, `Disk/SMART/Space`, `App Crashes/Hangs`, `Windows Update/Setup`, `Secure Boot 2023/TPM`, `PnP Device Errors`, `General Sys/App Errors`, `Pending Reboot & Auto Services`, and `BitLocker Status` — tagged `[CRITICAL-P0]`, `[HIGH-P1]`, and `[MEDIUM-P2]`.
  * **Full Hardware, SKU, Storage, GPU, Memory, BitLocker & Service Profile (`SECTION 1`):** Manufacturer, Model, `SystemSKUNumber`, BIOS, CPU, Total/Free RAM, Fixed Drive free-space & `<10% [LOW SPACE]` warnings, Display/GPU adapters & driver versions, OS drive BitLocker status (`manage-bde.exe` via `Invoke-NativeCommand`), Pending Reboot registry flags, and stopped non-delayed Automatic services.
  * **Unified `[CRITICAL-P0]`–`[LOW-P3]` Priority Rating, Expanded Benign Noise Filtering & Top 10 Error Providers (`SECTION 2`–`3`):** Pre-filters routine background noise (`DCOM 10016`, `DeviceSetupManager`, `Security-SPP`, `Time-Service`, routine SCM/EventLog/Kernel lifecycle noise) while keeping high-signal events aligned 100% between CSV and AI dossier.
  * **Importance-Sorted Deduplicated Event Signatures (`SECTION 4`):** Ranked by Importance Score DESC then Count DESC, emitting `TimeSpan`, individual `Timestamps` lists (up to 100 at Level 3 / 25 at Level 2), `RecordIds`, and up to 3 distinct variant sample messages (completely untruncated at Level 3).
  * **True Chronological Event Timeline (`SECTION 5`, `TimeCreated DESC`):** Full event detail with zero artificial 250-row cap at Level 3 (up to 100,000 events, untruncated messages) covering BSOD/WHEA, Storage/NVMe, App Crashes/Hangs, Windows Update/Setup, TPM-WMI, and general non-duplicate Critical/Error events.
  * **Deep System, Driver & Software Companion Inventory (`SECTION 6`–`16`):** SMART/storage reliability counters, PnP error devices, Crash Dump metadata, WinRE (`reagentc /info`) & Secure Boot 2023 CA state, Reliability Monitor history, **ALL Installed Windows Updates** (`Get-HotFix` + WUA COM history up to 200), noise-filtered `CBS.log` `[SR]` & `DISM.log` error highlights, **Windows Driver Store** (`pnputil /enum-drivers`), **Signed Hardware Drivers** (`Win32_PnPSignedDriver`), **All Installed Programs** (Registry `Uninstall` keys with normalized `YYYY-MM-DD` dates — never `Win32_Product`), `.evtx` Export Manifest, and Collection Notes.
* **Security-First Design (Signed Zero-Temp UAC Elevation & Zero WinRE Wi-Fi Exposure):**
  * Locks `PATH` and `CWD` to `System32` / `Sysnative`, elevates via signed `System32\cmd.exe /c call "%SCRIPT_PATH%"` (eliminating Mark-of-the-Web "Open File - Security Warning" popups with **zero temporary `.ps1` files** written anywhere), and executes the embedded PowerShell payload in memory via `#===PS1_START===` + `[ScriptBlock]::Create(...)`.
  * Queries **`reagentc.exe /info` only** (`winre_status.txt`). Never executes `reagentc.exe /getrecoverysettings` so WinRE Wi-Fi credentials are never read or exported.
* **Service-Independent Admin Detection & Prompted UAC Elevation:** Checks elevation via `fltmc.exe` and `whoami.exe /groups` (`S-1-16-12288`) instead of `net session` (which fails when `LanmanServer` is disabled). Prompts `[Y/N]` (60-second timeout, default `Yes`), forwards all 10 CLI switches across elevation, and relaunches 64-bit elevated via `%SystemRoot%\Sysnative`.
* **Session-Only Safety Guards (`[SHIELD]`, `try/finally`, Zero System Edits):**
  * **Sleep Guard:** Win32 `SetThreadExecutionState` (`0x80000001` -> `0x80000000`) prevents idle sleep during collection without modifying power plans or the registry.
  * **QuickEdit Guard:** Win32 `SetConsoleMode` clears `ENABLE_QUICK_EDIT_MODE` (`0x0040`) with `ENABLE_EXTENDED_FLAGS` (`0x0080`) using explicit unsigned `[uint32]` bitmasks so accidental clicks never pause exports, restoring the original mode on exit.
  * **Universal No-Scroll Alternate Screen Buffer (Default-ON, `/AllowScroll` Opt-Out):** Enables `ENABLE_VIRTUAL_TERMINAL_PROCESSING` (`0x0004`) on `STD_OUTPUT_HANDLE` when needed (restored cleanly on exit) and activates the VT alternate buffer (`CSI ?1049h` / `CSI ?1049l`) by default across both Windows Terminal and VT-capable `conhost.exe` (skipping raw ESC codes on legacy non-VT hosts and `/NonInteractive` runs). Displays a `[SHIELD]` status banner. At finish, error or Ctrl+C the `finally` block turns QuickEdit back on, leaves the alternate buffer and **replays the whole session into normal scrollback** (shared `Toolkit-ScrollbackReplay` component), then shows the key-flushed `Press ENTER or ESC to close` prompt (`TOOLKIT_PAUSED_FLAG`), so results can be scrolled, selected and copied before the window closes. `/AllowScroll` skips the alternate buffer entirely.
  * **Automatic Windows Terminal Handoff:** Detects `$env:WT_SESSION`; if running interactively outside Windows Terminal on a host with `wt.exe` installed (and no `;` in the script path), automatically relaunches in a dedicated elevated Windows Terminal window via built-in `start "" "%WT_EXE%" -w new new-tab --title ... -d "%SystemRoot%\System32" -- "%SystemRoot%\System32\cmd.exe" /c call "%SCRIPT_PATH%"` (fixing WOW64 `Sysnative` failures, nested `cmd.exe /c` quote-stripping, and paths with spaces or parentheses) with `OSC 9;4` taskbar progress (`[char]27` / `[char]7`). Pass `/NoWT` to stay in `conhost.exe`.
* **Stderr-Safe Native Execution Under `ErrorActionPreference = 'Stop'`:** Routes all native CLI calls (`wevtutil.exe`, `reagentc.exe`, `pnputil.exe`, `manage-bde.exe`, `tar.exe`) through `Invoke-NativeCommand`, preventing Windows PowerShell 5.0/5.1 from converting benign native stderr messages into terminating `NativeCommandError` crashes.
* **Zero Deprecated Windows APIs:** Uses `Get-WinEvent -FilterHashtable` (with log-scoped `(Get-WinEvent -ListLog <LogName>).ProviderNames` filtering and per-provider fallback), `Get-CimInstance`, `wevtutil.exe`, `Get-PhysicalDisk | Get-StorageReliabilityCounter`, `Get-PnpDevice`, `Get-HotFix`, and `Compress-Archive`. Contains zero `wmic.exe`, `Get-EventLog`, `Get-WmiObject`, `Win32_Product`, PowerShell 2.0, `VBScript`/`MSHTA.exe`, or PowerShell 7-only syntax.
* **Portable `.evtx` Exports + 12-Collector Companion Diagnostics ZIP:** Exports 7 core operational/system channels with `LocaleMetaData\*.MTA` (`wevtutil epl` + `wevtutil al`), 11-column rated triage CSVs, top 10 error providers per log, 12 companion diagnostics (13 CSVs + 3 text reports), and optional session transcripts (`logs\Invoke-EventViewerDiagnostics*.log`, disabled via `/NoLog`).

---

## Quick Start

1. Pick the standalone script for your target OS:
   * **Windows 11 `25H2` and newer (`Build 26200+`):** `scripts\Invoke-EventViewerDiagnostics.cmd`
   * **Windows 11 `24H2` and older / Windows 10 / Windows Server `2016`–`2025` (`Build <= 26100`):** `scripts\Invoke-EventViewerDiagnostics-Compat.cmd`
2. Copy the single `.cmd` file to a local folder or removable USB drive. *(If launched from a read-only location, output automatically redirects to `%TEMP%` or `%PUBLIC%\Documents`.)*
3. Run the `.cmd` file and press `Y` at the `[Y/N]` UAC prompt (60s timeout, defaults to `Yes`) or launch directly from an elevated Command Prompt / Windows Terminal / Server Core shell.
4. When Windows Terminal is installed and you run interactively outside it, the script automatically opens a dedicated elevated Windows Terminal window (pass `/NoWT` to remain in `conhost.exe`).
5. **Prompt 1 — Lookback Window (30s timeout, default `[4]` 14d):** `1` = 24h, `2` = 72h, `3` = 7d, `4` = 14d, `5` = 30d, `6` = All Time.
6. **Prompt 2 — Output Detail Level (30s timeout, default `[2]` Level 2):**
   * `[1]` **Level 3 (Verbose):** Maximum AI dossier detail (untruncated signatures, timeline, and reliability records).
   * `[2]` **Level 2 (Medium — Default):** Expanded AI dossier, top events & full CSV export.
   * `[3]` **Level 1 (Summary):** Compact console output, full AI dossier on export.
7. **Prompt 3 — Export Mode (30s timeout, default `[1]` Full Bundle):**
   * **`[1]` Most Detailed Export (Default):** Writes `EventViewer_Diagnostics_<YYYYMMDD_HHmmss>.zip` (portable `.evtx` + `LocaleMetaData`, 11-column `priority_event_triage.csv`, `top_error_providers.csv`, all 12 companion diagnostics, and `AI_Noteworthy_Events_Report.txt`) **plus** a standalone sidecar `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt`.
   * **`[2]` Medium Export:** Writes `EventViewer_Triage_<YYYYMMDD_HHmmss>.csv` **plus** the complete 17-section `AI_Noteworthy_Events_Report_<HOST>_<YYYYMMDD_HHmmss>.txt` sidecar (no `.evtx` export).
   * **`[3]` Light Output:** Read-only console triage; writes no diagnostic exports.

### Command-Line Switches (Accepts `/` or `-` Prefix)
```cmd
:: Windows 11 25H2+ unattended run from an elevated shell (14d + Level 2 + Full ZIP + AI Dossier)
Invoke-EventViewerDiagnostics.cmd /NonInteractive

:: Maximum-detail All-Time forensic audit without transcript log
Invoke-EventViewerDiagnostics.cmd /AllTime /Level3 /NoLog

:: Windows 10 / 11 24H2 / Server 2016-2025 unattended run (e.g. Server Core / SSH / WinRM)
Invoke-EventViewerDiagnostics-Compat.cmd /NonInteractive /Level3

:: Force Windows PowerShell 5.0/5.1 even when PowerShell 7 (pwsh.exe) is installed
Invoke-EventViewerDiagnostics.cmd /ForcePS5 /NoWT

:: Keep Windows Terminal scrollback enabled instead of alternate screen buffer
Invoke-EventViewerDiagnostics.cmd /AllowScroll

:: Stay in conhost.exe with VT alternate screen buffer enabled
Invoke-EventViewerDiagnostics.cmd /NoWT /NoScroll
```

---

## Supported Windows Versions & Compatibility Fallback Layers

### Supported Operating Systems & Releases

| OS Family | Supported Versions / Editions | OS Build Range | Supported PowerShell | Assigned Standalone Script |
| :--- | :--- | :--- | :--- | :--- |
| **Windows 11 (`25H2` & Newer)** | `25H2` (`26200`), `26H1` (`28000`), `26H2` (`26300`), and newer builds | `26200+` | **7.x** (`pwsh`) -> **5.1** fallback | **`Invoke-EventViewerDiagnostics.cmd`** *(Main)* |
| **Windows 11 (`21H2`–`24H2`)** | `21H2` (`22000`), `22H2` (`22621`), `23H2` (`22631`), `24H2` (`26100`, LTSC 2024) | `22000` – `26100` | **7.x** (`pwsh`) -> **5.1** fallback | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |
| **Windows 10 (All Versions)** | `1507` *(LTSB 2015)*, `1511`, `1607` *(LTSB 2016)*, `1703`, `1709`, `1803`, `1809` *(LTSC 2019)*, `1903`, `1909`, `2004`, `20H2`, `21H1`, `21H2` *(LTSC 2021)*, `22H2` *(ESU)* | `10240` – `19045` | **7.x** -> **5.0** (`1507`/`1511`) & **5.1** (`1607`–`22H2`) | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |
| **Windows Server (Desktop Experience)** | **Server 2016** (`14393`), **Server 2019** (`17763`), **Server 2022** (`20348`), **Server 2025** (`26100`) | `14393` – `26100` | **7.x** (`pwsh`) -> **5.1** fallback | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |
| **Windows Server Core** | **Server 2016**, **2019**, **2022**, **2025** *(minimal GUI-less installs)* | `14393` – `26100` | **7.x** (`pwsh`) -> **5.1** fallback | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |

### Built-In Compatibility Fallback Layers

| Diagnostic Subsystem | Primary Layer | Fallback Layer(s) | Script Coverage & Trigger |
| :--- | :--- | :--- | :--- |
| **PowerShell Runtime** | PowerShell 7.x (`%ProgramW6432%\PowerShell\7\pwsh.exe`) | Windows PowerShell 5.0/5.1 (`System32\WindowsPowerShell\v1.0\powershell.exe` or `/ForcePS5`) | **Both** — zero PS 7-only syntax so both runtimes execute the identical script cleanly. |
| **Administrator Check** | `fltmc.exe` (64-bit `Sysnative`) | `whoami.exe /groups` (`S-1-16-12288`) -> `WindowsBuiltInRole::Administrator` | **Both** — hosts where `fltmc.exe` is restricted or `LanmanServer` is disabled. |
| **Console & Progress UI** | Windows Terminal (`wt.exe -w new`) + `OSC 9;4` | Classic `conhost.exe` (zero ANSI/OSC escape sequences) + Server Core GUI guard | **Both** — Win10 without Windows Terminal, Server Core, or SSH/WinRM sessions. |
| **Session Win32 Guards** | Win32 `SetThreadExecutionState` & `SetConsoleMode` (`Add-Type` C#) | Graceful no-op continuation | **Both** — hosts where `Add-Type` C# compilation is restricted (WDAC / Constrained Language). |
| **Native CLI Stderr Safety** | `Invoke-NativeCommand` (`ErrorActionPreference = 'Continue'` scope) | Captures exact exit code & merged output safely | **Both** — prevents PS 5.0/5.1 terminating `NativeCommandError` on `wevtutil`, `reagentc`, or `tar.exe`. |
| **OS & Hardware Profile** | `Get-CimInstance` (`Win32_OperatingSystem`, `ComputerSystem`, `BIOS`, `Processor`, `LogicalDisk`, `VideoController`, `Service`) | Registry (`ProductName`, `DisplayVersion`/`ReleaseId`, `CurrentBuildNumber`, `UBR`) + `[Environment]::OSVersion` | **Both** — distressed hosts where `Winmgmt` (WMI/CIM service) is stopped or degraded. |
| **Event Log Queries** | Batched `Get-WinEvent -FilterHashtable` using `(Get-WinEvent -ListLog <Log>).ProviderNames` | Per-provider `Get-WinEvent` retry & merge | **Both** — hosts where `-ListLog` fails or returns stale metadata causing `LogsAndProvidersDontOverlap`. |
| **Event Message Formatting** | `$EventRecord.Message` | `[RawProperties]` from `$EventRecord.Properties.Value` | **Both** — missing local provider message DLLs/manifests under `Set-StrictMode -Version 2.0`. |
| **Storage Health / SMART** | `Get-PhysicalDisk \| Get-StorageReliabilityCounter` (`Storage` module) | `Get-CimInstance Win32_DiskDrive` (`root\cimv2`) | **Both** — VMs, legacy RAID HBAs, or Server Core hosts lacking Storage WMI counters. |
| **Reliability Monitor** | `Get-CimInstance Win32_ReliabilityRecords` | Clean `[INFO]` note + header-only `reliability_records.csv` | **Compat** (Server/Server Core aware, no false `[WARN]`) & **Main** (`try/catch` guarded). |
| **PnP Device Errors** | `Get-PnpDevice -Status Error,Degraded` (`CmdletizationQuery_NotFound` safe) | `Get-CimInstance Win32_PnPEntity` (`ConfigManagerErrorCode <> 0`) | **Both** — non-English locales & minimal Server Core hosts missing `PnpDevice`. |
| **Installed Hotfixes** | `Get-HotFix` (`Microsoft.PowerShell.Management`) | `Get-CimInstance Win32_QuickFixEngineering` (`root\cimv2`) | **Both** — hosts where `Get-HotFix` encounters DCOM or date-formatting errors. |
| **Portable ZIP Packaging** | **Main (`25H2+`):** `Compress-Archive -LiteralPath` (<1.8 GiB) + inbox `System32\tar.exe -a -c -f` (>1.8 GiB / fallback)<br/>**Compat (`<=24H2`):** `Compress-Archive -LiteralPath` | **Main:** Retain uncompressed folder if both fail.<br/>**Compat:** 1. `.NET ZipFile::CreateFromDirectory` (PS 5.0 / Server 2016) 2. Optional `System32\tar.exe` when present (>1.8 GiB) 3. Retain uncompressed folder. | **Main** bypasses PS 5.1's 2 GB ceiling via inbox `tar.exe`; **Compat** works all the way back to Windows 10 `1507` (PS 5.0) and Server 2016. |
| **Output Location** | Script directory (`%SCRIPT_DIR%`) | 1. `%TEMP%`<br/>2. `%PUBLIC%\Documents` | **Both** — read-only USB drives, ISO mounts, or restricted network shares. |

---

## Diagnostic Pipeline & Collection Scope

| Stage / Module | Target Logs, Cmdlets & Files | Timeout / Default | Behavior |
| :--- | :--- | :--- | :--- |
| **Bootstrap 0–1: Elevation** | `fltmc.exe`, `whoami /groups` (`S-1-16-12288`), `%SystemRoot%\Sysnative` | `60s` / `Yes` | Locks `CWD`/`PATH` to `System32`; parses all 10 CLI switches; elevates via signed `System32\cmd.exe /c call` with zero temp files; aborts cleanly (`exit 1`) if declined. |
| **Bootstrap 2: Terminal Handoff** | `$env:WT_SESSION`, `wt.exe -w new --`, `System32\cmd.exe /c call` | Automatic (`/NoWT` opt-out) | Auto-launches a dedicated elevated Windows Terminal window when interactive outside WT using built-in `start`, explicit `--` delimiter, `-d System32`, 64-bit `System32\cmd.exe` (never `Sysnative`), and `;`-path safety. |
| **Prompt 1: Lookback Window** | `24h`, `72h`, `168h`, `336h`, `720h`, `All Time` | `30s` / `336h` (14d) | Sets `$since` (or `[datetime]::MinValue` for All Time / `/AllTime`) across triage queries and Reliability Records. |
| **Prompt 2: Detail Level** | `Level 3` (Verbose), `Level 2` (Medium), `Level 1` (Summary) | `30s` / `Level 2` | Controls console detail and AI dossier truncation caps (`/Level1`, `/Level2`, `/Level3`). |
| **Prompt 3: Export Mode** | Full `.zip` + AI Dossier / CSV + AI Dossier / Console Only | `30s` / Full Bundle | Produces full 17-section `AI_Noteworthy_Events_Report.txt` in both Mode `[1]` and Mode `[2]`. |
| **Check 1/6: Service & Profile** | `EventLog` service, OS release (`Build.UBR`), Hardware/SKU/Disk/GPU/RAM/BitLocker/PendingReboot/Services | Automatic | Blocks (`exit 2`) if `EventLog` is stopped; builds full `Get-DetailedSystemProfile` context for AI analysis. |
| **Check 2/6: Power, BSOD & WHEA** | `System`: Kernel-Power (`41`), BugCheck (`1001`), EventLog (`6008`), WHEA-Logger (`17`, `18`, `19`, `20`, `47`) | Automatic | Provider-scoped queries eliminate false-positive ID `1001` matches; assigns `5/5 [CRITICAL-P0]` ratings. |
| **Check 3/6: Storage & NVMe** | `System`: log-scoped providers (`disk`, `ntfs`, `Microsoft-Windows-Ntfs`, `stornvme`, `storahci`, `storvsc`, `volmgr`, `partmgr`, `storsvc`, `vmbus`) | Automatic | Filters candidates against `(Get-WinEvent -ListLog System).ProviderNames` before querying IDs `7/11/51/129/153` and Levels `1, 2, 3`. |
| **Check 4/6: App Faults** | `Application`: IDs `1000` (`Application Error`), `1002` (`Application Hang`), and bounded `1001` (`Windows Error Reporting`, up to 500) | Automatic | Separates informational WER buckets from true crashes/hangs with unified `[CRITICAL-P0]`–`[LOW-P3]` rating & noise filtering. |
| **Check 5/6: Servicing, Setup, TPM & SB** | `WindowsUpdateClient` (`System` + `Operational`), `Setup` (Levels `1–3`), `Microsoft-Windows-TPM-WMI`, `SecureBoot\Servicing` (`UEFICA2023Status` / `UEFICA2023Error`) | Automatic | Captures Update/Setup failures, TPM-WMI issues, and official Microsoft Learn Secure Boot 2023 CA servicing states (`NotStarted`, `InProgress`, `PendingReboot`, `Updated`, `Failed`). |
| **Check 6/6: Top 10 Providers & General Faults** | `System` & `Application` Levels `1, 2` | Automatic | Ranks Top 10 Critical/Error providers per log AND ingests non-duplicate, non-benign general Critical/Error events into triage so major faults outside hardcoded lists are never dropped. |
| **Bundle 1/4: Portable `.evtx`** | `wevtutil gl` / `epl` / `al` (7 channels + `LocaleMetaData\*.MTA`) | Automatic | Runs via stderr-safe `Invoke-NativeCommand`; skips absent/disabled channels cleanly and writes `evtx_export_manifest.csv`. |
| **Bundle 2/4: Companion Data (12 Collectors)** | Storage SMART counters, Reliability Monitor, PnP errors, Hotfixes, WUA COM history, Driver Store (`pnputil`), Signed Drivers (`Win32_PnPSignedDriver`), Installed Programs (Registry `Uninstall`), WinRE status (`reagentc /info`), Secure Boot 2023 CSV, Crash Dumps, `CBS.log` `[SR]` & `dism.log` tails | Automatic | Metadata-only dump inventory; shared-read log tailing (`FileShare.ReadWrite \| Delete`); zero `/getrecoverysettings`; zero `Win32_Product`; full CIM fallbacks. |
| **Bundle 3/4: 17-Section AI Dossier** | `Write-UnifiedAiDiagnosticReport` (`AI_Noteworthy_Events_Report.txt` + sidecar) | Automatic | Emits 7-rule `[AI_INSTRUCTIONS]` + `SECTION 0`–`SECTION 16` in UTF-8 No-BOM for Mode `[1]` and Mode `[2]`; wildcard-safe sidecar path via `Path.GetDirectoryName`; opens in `notepad.exe` on interactive non-Server-Core hosts. |
| **Bundle 4/4: ZIP Packaging** | **Main (`25H2+`):** `Compress-Archive` + inbox `tar.exe` (>1.8 GiB)<br/>**Compat (`<=24H2`):** `Compress-Archive` + `.NET ZipFile` + optional `tar.exe` | Automatic | Preserves `LocaleMetaData`; retains uncompressed folder cleanly if compression cannot complete. |

---

## Execution Flow

```mermaid
flowchart TD
    A["Select Script: Main (25H2+) or Compat (24H2 & Older / Server)"] --> B["Parse 10 CLI Flags, Auto-Detect pwsh 7 / PS 5.x & Lock PATH/CWD"]
    B --> C{"Is Admin?<br/>(fltmc / whoami S-1-16-12288)"}
    C -- "No" --> D["Prompt: Elevate via UAC? [Y/N]<br/>(60s timeout, default Yes)"]
    D -- "N / NonInteractive" --> Z1["Abort Cleanly (Exit 1)"]
    D -- "Y / Timeout" --> E["Signed System32\cmd.exe /c call -Verb RunAs<br/>(Zero Temp Files, Zero MOTW, Forwards All Flags)"]
    C -- "Yes" --> F{"WT_SESSION unset<br/>& wt.exe present?"}
    E --> F
    F -- "Yes (Interactive & no /NoWT)" --> H["Auto-Launch Dedicated Window<br/>(start wt.exe -w new -- System32\\cmd.exe /c call /NoWT)"]
    F -- "No" --> I["Load In-Memory PS Payload (#===PS1_START===)"]
    H --> I
    I --> J["Enter Session Guards [SHIELD] + Start Transcript (unless /NoLog)<br/>(Sleep Guard + Disable QuickEdit + Universal VT No-Scroll /AllowScroll + OSC 9;4)"]
    J --> K["Prompts 1-3: Lookback (24h-AllTime) · Detail (L1-L3) · Mode (ZIP / CSV / Console)"]
    K --> L["Check 1/6: Verify EventLog Service & Collect Detailed System Profile (SKU + BitLocker)"]
    L -- "Stopped" --> Z2["Restore Guards & Exit 2"]
    L -- "Running" --> M["Checks 2/6 - 6/6: BSOD/WHEA, Storage, App Faults,<br/>WU/Setup/TPM/SecureBoot, Top 10 Providers & General Critical/Errors"]
    M --> N{"Export Mode?"}
    N -- "Mode 1: Full ZIP + Sidecar" --> O["wevtutil epl + al (7 Channels + LocaleMetaData)<br/>& 12 Companion Collectors (SMART, RAC, PnP, Hotfixes, WUA, Drivers, Programs, WinRE, SB, Dumps, CBS/DISM)"]
    O --> P["Generate 17-Section AI Forensic Dossier (ZIP + Sidecar) & Package ZIP"]
    N -- "Mode 2: CSV + Sidecar" --> Q["Write 11-Col Triage CSV + 12 In-Memory Companion Collectors + 17-Section AI Dossier"]
    N -- "Mode 3: Console Only" --> R["Stop Transcript, Restore QuickEdit, Replay Session Into Scrollback, then ENTER Pause (finally)"]
    P --> R
    Q --> R
    R --> S["Complete (Exit 0)"]
```

---

## Shared launcher, switches and exit codes

The `.cmd` launcher part of both scripts is the shared **LAUNCHER v1** block from
[Powershell-sub-components](https://github.com/LukeNolet/Powershell-sub-components-/tree/main/launcher),
the same in every toolkit repo. Run any script with `/?` to list its switches.

| Switch | Effect |
| :--- | :--- |
| `/ForcePS5` | Use Windows PowerShell 5.1 even if PowerShell 7 is installed |
| `/NonInteractive` | No prompts or pauses; exits with code `1` instead of asking for UAC |
| `/NoWT` | Stay in the current console instead of reopening in Windows Terminal |
| `/NoLog` | Do not write a log file |
| `/AllowScroll` | Keep normal scrollback during the run (the no-scroll screen is the default) |
| `/?` | Show usage and exit |

Tool switches for this tool: `/AllTime`, `/Level1`, `/Level2`, `/Level3`.

Switches accept `/` or `-` and are forwarded through UAC and the Windows Terminal handoff.
Unknown switches print a warning instead of being ignored silently. UAC defaults to
**Yes** after 60 seconds.

Standard exit codes: `0` OK or warnings only, `1` script error / not admin / UAC
declined / payload marker missing / PowerShell not found, `2` blocked or critical
finding, `3` and up tool-specific. Event Viewer uses `2` when the Windows Event Log service is not running.

If the run ends while the no-scroll screen is active (for example PowerShell is
killed), the launcher restores the normal screen and prints the captured output so it
can still be scrolled and copied.

Every pull request runs `.github/workflows/verify-toolkit.yml`: `tools/verify-toolkit.mjs`
(ASCII and CRLF, launcher block identical to `tools/launcher-block.cmd`, versions in
agreement, known-bad patterns) and `tools/Test-ToolkitLaunchers.ps1` on Windows
(`/?` smoke test, every payload and `.ps1` parsed with PowerShell 5.1 and 7). To pick
up a new launcher version, copy `launcher/launcher-block.cmd` from the sub-components
repo to `tools/` and run `node tools/sync-launcher.mjs`.

## Official Microsoft Learn Documentation References

* [`wevtutil` Command Reference (`epl`, `al`, `gl`)](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/wevtutil)
* [`Get-WinEvent` PowerShell Cmdlet Reference](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.diagnostics/get-winevent)
* [Creating `Get-WinEvent` Queries with `FilterHashtable`](https://learn.microsoft.com/en-us/powershell/scripting/samples/creating-get-winevent-queries-with-filterhashtable)
* [`REAgentC` Command-Line Options (`/info`)](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/reagentc-command-line-options)
* [Secure Boot DB and DBX Variable Update Events & `UEFICA2023Status`](https://learn.microsoft.com/en-us/windows/security/hardware-security/secure-boot/troubleshooting-secure-boot-certificate-updates)
* [`tar` on Windows (`tar.exe -a -c -f`)](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/tar)
* [`Get-StorageReliabilityCounter` (Storage Module)](https://learn.microsoft.com/en-us/powershell/module/storage/get-storagereliabilitycounter)
* [`Win32_ReliabilityRecords` WMI Class](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/racwmiprov/win32-reliabilityrecords)
* [`Get-PnpDevice` (PnpDevice Module)](https://learn.microsoft.com/en-us/powershell/module/pnpdevice/get-pnpdevice)
* [`Get-HotFix` PowerShell Cmdlet Reference](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/get-hotfix)
* [`Compress-Archive` PowerShell Cmdlet Reference (2 GB Limit Note)](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.archive/compress-archive)
* [`.NET ZipFile.CreateFromDirectory` (`System.IO.Compression.FileSystem`)](https://learn.microsoft.com/en-us/dotnet/api/system.io.compression.zipfile.createfromdirectory)
* [`SetConsoleMode` Function (`ENABLE_QUICK_EDIT_MODE` / `ENABLE_EXTENDED_FLAGS`)](https://learn.microsoft.com/en-us/windows/console/setconsolemode)
* [`SetThreadExecutionState` Function (`ES_CONTINUOUS` / `ES_SYSTEM_REQUIRED`)](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-setthreadexecutionstate)
* [Windows Terminal Command-Line Arguments (`wt.exe -w new`)](https://learn.microsoft.com/en-us/windows/terminal/command-line-arguments)
* [Windows Terminal Progress Bar Sequences (`OSC 9;4`)](https://learn.microsoft.com/en-us/windows/terminal/tutorials/progress-bar-sequences)
* [Troubleshooting Windows Kernel-Power Event ID 41](https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/event-id-41-restart)
* [Windows Hardware Error Architecture (WHEA) Event Logging](https://learn.microsoft.com/en-us/windows-hardware/drivers/whea/whea-hardware-error-events)
* [Command Prompt (`cmd.exe`) Command-Line String Limitation (8,191 Characters)](https://learn.microsoft.com/en-us/troubleshoot/windows-client/shell-experience/command-line-string-limitation)
* [Windows PowerShell Support Lifecycle (5.0 / 5.1 / 7.x)](https://learn.microsoft.com/en-us/powershell/scripting/install/powershell-support-lifecycle)
* [Windows Release Information (Windows 10, Windows 11 & Windows Server)](https://learn.microsoft.com/en-us/windows/release-health/)

---

## Optional Local Documentation & Script Inspector

The repository includes a lightweight browser-based documentation reader and read-only inspector (`src/`) for reviewing both standalone `.cmd` scripts, verifying ASCII/CRLF encoding, and downloading CRLF-normalized copies:

```bash
npm install
npm run dev
```
