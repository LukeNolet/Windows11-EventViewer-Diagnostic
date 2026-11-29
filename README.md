# Windows Event Viewer & System Diagnostics Toolkit

![Main Target](https://img.shields.io/badge/Main%20Script-Windows%2011%2025H2%2B%20(26200%2B)-0078D4?logo=windows)
![Compat Target](https://img.shields.io/badge/Compat%20Script-Win%2010%20%7C%2011%2024H2%20%7C%20Server%202016--2025-5C2D91?logo=windows)
![PowerShell](https://img.shields.io/badge/PowerShell-5.0%20%2F%205.1%20StrictMode%202.0-5391FE?logo=powershell)
![Encoding](https://img.shields.io/badge/Encoding-Pure%20ASCII%20CRLF-2EA44F)
![Release](https://img.shields.io/badge/Release-v2.1.0-blue)

Standalone, pure-ASCII Windows Command Script (`.cmd`) polyglots powered by Windows PowerShell (`Set-StrictMode -Version 2.0`) for endpoint and server crash triage, unexpected reboot analysis, storage health auditing, portable `.evtx` log archiving (`wevtutil epl` + `wevtutil al`), and companion system diagnostics.

The toolkit is split into two zero-dependency standalone scripts so modern **Windows 11 25H2+** systems get native 25H2+ diagnostics while **Windows 11 24H2 and older / Windows 10 / Windows Server 2016–2025** retain dedicated cross-version compatibility fallback layers.

For a module-by-module breakdown of both scripts, CSV column schemas, CLI flags, and exit codes, see [`scripts/README.md`](scripts/README.md).

---

## Which Script Should I Use?

| Standalone Script | Target Operating Systems & Builds | Runtime | Key Differentiators |
| :--- | :--- | :--- | :--- |
| **[`scripts/Invoke-EventViewerDiagnostics.cmd`](scripts/Invoke-EventViewerDiagnostics.cmd)** *(Main)* | **Windows 11 `25H2` and newer** (`25H2` `26200`, `26H1` `28000`, `26H2` `26300`, and newer builds `26200+`) | Windows PowerShell **5.1** | Adds **Quick Machine Recovery (QMR)** & WinRE status (`reagentc /getrecoverysettings` + `/info`), **Secure Boot 2023 CA Servicing** registry telemetry (`UEFICA2023Status` / `WindowsUEFICA2023Capable`), and inbox **`System32\tar.exe`** ZIP64 packaging to bypass PowerShell 5.1's 2 GB `.NET 4.x` `Compress-Archive` ceiling. |
| **[`scripts/Invoke-EventViewerDiagnostics-Compat.cmd`](scripts/Invoke-EventViewerDiagnostics-Compat.cmd)** *(Compatibility)* | **Windows 11 `24H2` and older** (`21H2`–`24H2`, LTSC 2024), **Windows 10** (`1507`–`22H2`, LTSB/LTSC/ESU), and **Windows Server `2016`–`2025`** (Desktop Experience & Server Core, builds `<= 26100`) | Windows PowerShell **5.0** & **5.1** | Full 12-subsystem compatibility fallback chain: PS 5.0 safety (no PS 5.1-only properties), Server Core auto-detection (`ServerLevels` / `InstallationType`), `Win32_DiskDrive`, `Win32_PnPEntity`, `Win32_QuickFixEngineering`, Registry OS fallback, and `.NET System.IO.Compression.ZipFile` fallback for PS 5.0 `Compress-Archive` v1.0 quirks. |

> **Note on Windows Server 2025 (`Build 26100`):** Per official Microsoft Learn release information, Windows Server 2025 shares the `26100` servicing baseline with Windows 11 `24H2` and requires Server/Server Core handling (such as disabled-by-default `Win32_ReliabilityRecords`), so Windows Server 2016–2025 belongs to **`Invoke-EventViewerDiagnostics-Compat.cmd`**. Both scripts automatically detect the host build at runtime and display an advisory if run on the other tier while still completing safely.

---

## Key Capabilities (Both Standalone Scripts)

* **In-Memory Polyglot Loader (Zero Temp `.ps1` Files):** Locks `PATH` and working directory (`CWD`) to `System32` / `Sysnative`, bypasses `cmd.exe`'s 8,191-character command-line limit, and loads the embedded PowerShell payload directly into memory via `#===PS1_START===` and `[ScriptBlock]::Create(...)`.
* **Service-Independent Admin Detection & Prompted UAC Elevation:** Checks elevation via `fltmc.exe` and `whoami.exe /groups` (`S-1-5-16-12288`) instead of `net session` (which fails when `LanmanServer` is disabled). Prompts `[Y/N]` with a 60-second timeout defaulting to `No`, preserves `/NoWT` across elevation, and relaunches 64-bit elevated via `%SystemRoot%\Sysnative`.
* **Session-Only Safety Guards (`try/finally`, Zero System Edits):**
  * **Sleep Guard:** Win32 `SetThreadExecutionState` (`0x80000001` -> `0x80000000`) prevents idle sleep during collection without modifying power plans or the registry.
  * **QuickEdit Guard:** Win32 `SetConsoleMode` clears `ENABLE_QUICK_EDIT_MODE` (`0x0040`) with `ENABLE_EXTENDED_FLAGS` (`0x0080`) using explicit unsigned `[uint32]` bitmasks so accidental clicks never pause log exports, restoring the original mode on exit.
  * **Windows Terminal Awareness:** Detects `$env:WT_SESSION`; if running in `conhost.exe` on a host with `wt.exe` installed, offers a 20-second `[Y/N]` prompt (default `No`) to relaunch in a dedicated elevated Windows Terminal window (`wt.exe -w new`). Emits PowerShell 5.0/5.1-safe `OSC 9;4` taskbar progress sequences (`[char]27` / `[char]7`) inside Windows Terminal and falls back cleanly on `conhost.exe` and Server Core.
* **Stderr-Safe Native Execution Under `ErrorActionPreference = 'Stop'`:** Routes all native CLI calls (`wevtutil.exe`, `reagentc.exe`, `tar.exe`) through `Invoke-NativeCommand`, preventing Windows PowerShell 5.0/5.1 from converting benign native stderr messages (such as missing optional event channels) into terminating `NativeCommandError` crashes.
* **Zero Deprecated Windows APIs:** Uses `Get-WinEvent -FilterHashtable` (with log-scoped `(Get-WinEvent -ListLog <LogName>).ProviderNames` filtering and per-provider fallback), `Get-CimInstance`, `wevtutil.exe`, `Get-PhysicalDisk | Get-StorageReliabilityCounter`, `Get-PnpDevice`, `Get-HotFix`, and `Compress-Archive`. Contains zero `wmic.exe`, `Get-EventLog`, `Get-WmiObject`, PowerShell 2.0, `VBScript`/`MSHTA.exe`, or PowerShell 7-only syntax.
* **Portable `.evtx` Exports + Companion Diagnostics ZIP:** Exports 7 core operational/system channels with `LocaleMetaData\*.MTA` (`wevtutil epl` + `wevtutil al`), complete untruncated triage CSVs, disk SMART/reliability counters, Reliability Monitor records, PnP error devices, installed hotfixes, crash dump metadata inventory (`Minidump\*.dmp` & `MEMORY.DMP`), and shared-read (`FileShare.ReadWrite | Delete`) tails of `CBS.log` (`[SR]`) and `dism.log`.

---

## Quick Start

1. Pick the standalone script for your target OS:
   * **Windows 11 `25H2` and newer (`Build 26200+`):** `scripts\Invoke-EventViewerDiagnostics.cmd`
   * **Windows 11 `24H2` and older / Windows 10 / Windows Server `2016`–`2025` (`Build <= 26100`):** `scripts\Invoke-EventViewerDiagnostics-Compat.cmd`
2. Copy the single `.cmd` file to a local folder or removable USB drive. *(If launched from a read-only location, output automatically redirects to `%TEMP%` or `%PUBLIC%\Documents`.)*
3. Run the `.cmd` file and press `Y` at the `[Y/N]` UAC prompt (or launch directly from an elevated Command Prompt / Windows Terminal / Server Core shell).
4. If prompted for Windows Terminal (20s timeout, default `No`), choose whether to relaunch in Windows Terminal or remain in `conhost.exe`.
5. Select a triage lookback window (`1` = 24h, `2` = 72h, `3` = 7d, `4` = 14d default, `5` = 30d).
6. Select an export mode:
   * **`[1]` Full Portable Diagnostic Bundle (Default):** Writes `EventViewer_Diagnostics_<YYYYMMDD_HHmmss>.zip` containing portable `.evtx` + `LocaleMetaData`, full triage CSV, top error providers, companion diagnostics, and `diagnostics_summary.txt`.
   * **`[2]` Priority Triage CSV Only:** Writes `EventViewer_Triage_<YYYYMMDD_HHmmss>.csv` beside the script.
   * **`[3]` Console Triage Only:** Read-only terminal audit; writes no files.

### Optional Command-Line Switches
```cmd
:: Windows 11 25H2+ unattended run from an elevated shell (14-day lookback + Full ZIP bundle)
Invoke-EventViewerDiagnostics.cmd /NonInteractive

:: Windows 10 / 11 24H2 / Server 2016-2025 unattended run (e.g. Server Core / SSH / WinRM)
Invoke-EventViewerDiagnostics-Compat.cmd /NonInteractive

:: Skip the 20-second Windows Terminal switch prompt while keeping interactive triage prompts
Invoke-EventViewerDiagnostics.cmd /NoWT
```

---

## Supported Windows Versions & Compatibility Fallback Layers

### Supported Operating Systems & Releases

| OS Family | Supported Versions / Editions | OS Build Range | Bundled PowerShell | Assigned Standalone Script |
| :--- | :--- | :--- | :--- | :--- |
| **Windows 11 (`25H2` & Newer)** | `25H2` (`26200`), `26H1` (`28000`), `26H2` (`26300`), and newer builds | `26200+` | **5.1** | **`Invoke-EventViewerDiagnostics.cmd`** *(Main)* |
| **Windows 11 (`21H2`–`24H2`)** | `21H2` (`22000`), `22H2` (`22621`), `23H2` (`22631`), `24H2` (`26100`, LTSC 2024) | `22000` – `26100` | **5.1** | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |
| **Windows 10 (All Versions)** | `1507` *(LTSB 2015)*, `1511`, `1607` *(LTSB 2016)*, `1703`, `1709`, `1803`, `1809` *(LTSC 2019)*, `1903`, `1909`, `2004`, `20H2`, `21H1`, `21H2` *(LTSC 2021)*, `22H2` *(ESU)* | `10240` – `19045` | **5.0** (`1507`/`1511`) & **5.1** (`1607`–`22H2`) | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |
| **Windows Server (Desktop Experience)** | **Server 2016** (`14393`), **Server 2019** (`17763`), **Server 2022** (`20348`), **Server 2025** (`26100`) | `14393` – `26100` | **5.1** | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |
| **Windows Server Core** | **Server 2016**, **2019**, **2022**, **2025** *(minimal GUI-less installs)* | `14393` – `26100` | **5.1** | **`Invoke-EventViewerDiagnostics-Compat.cmd`** *(Compat)* |

### Built-In Compatibility Fallback Layers

| Diagnostic Subsystem | Primary Layer | Fallback Layer(s) | Script Coverage & Trigger |
| :--- | :--- | :--- | :--- |
| **Administrator Check** | `fltmc.exe` (64-bit `Sysnative`) | `whoami.exe /groups` (`S-1-5-16-12288`) -> `WindowsBuiltInRole::Administrator` | **Both** — hosts where `fltmc.exe` is restricted or `LanmanServer` is disabled. |
| **Console & Progress UI** | Windows Terminal (`wt.exe -w new`) + `OSC 9;4` | Classic `conhost.exe` (zero ANSI/OSC escape sequences) | **Both** — Win10 without Windows Terminal, Server Core, or SSH/WinRM sessions. |
| **Session Win32 Guards** | Win32 `SetThreadExecutionState` & `SetConsoleMode` (`Add-Type` C#) | Graceful no-op continuation | **Both** — hosts where `Add-Type` C# compilation is restricted (WDAC / Constrained Language). |
| **Native CLI Stderr Safety** | `Invoke-NativeCommand` (`ErrorActionPreference = 'Continue'` scope) | Captures exit code & merged output safely | **Both** — prevents PS 5.0/5.1 terminating `NativeCommandError` on `wevtutil`, `reagentc`, or `tar.exe`. |
| **OS & Release Context** | `Get-CimInstance Win32_OperatingSystem` + `CurrentVersion` Registry | Registry (`ProductName`, `DisplayVersion`/`ReleaseId`, `CurrentBuildNumber`, `UBR`) + `[Environment]::OSVersion` | **Both** — distressed hosts where `Winmgmt` (WMI/CIM service) is stopped or corrupted. |
| **Event Log Queries** | Batched `Get-WinEvent -FilterHashtable` using `(Get-WinEvent -ListLog <Log>).ProviderNames` | Per-provider `Get-WinEvent` retry & merge | **Both** — hosts where `-ListLog` fails or returns stale metadata causing `LogsAndProvidersDontOverlap`. |
| **Event Message Formatting** | `$EventRecord.Message` | `[RawProperties]` from `$EventRecord.Properties.Value` | **Both** — missing local provider message DLLs/manifests under `Set-StrictMode -Version 2.0`. |
| **Storage Health / SMART** | `Get-PhysicalDisk \| Get-StorageReliabilityCounter` (`Storage` module) | `Get-CimInstance Win32_DiskDrive` (`root\cimv2`) | **Both** — VMs, legacy RAID HBAs, or Server Core hosts lacking Storage WMI counters. |
| **Reliability Monitor** | `Get-CimInstance Win32_ReliabilityRecords` | Clean `[INFO]` note + header-only `reliability_records.csv` | **Compat** (Server/Server Core safe) & **Main** (`try/catch` guarded). |
| **PnP Device Errors** | `Get-PnpDevice -Status Error,Degraded` (`CmdletizationQuery_NotFound` safe) | `Get-CimInstance Win32_PnPEntity` (`ConfigManagerErrorCode <> 0`) | **Both** — non-English locales & minimal Server Core hosts missing `PnpDevice`. |
| **Installed Hotfixes** | `Get-HotFix` (`Microsoft.PowerShell.Management`) | `Get-CimInstance Win32_QuickFixEngineering` (`root\cimv2`) | **Both** — hosts where `Get-HotFix` encounters DCOM or date-formatting errors. |
| **Portable ZIP Packaging** | **Main (`25H2+`):** `Compress-Archive -LiteralPath` (<1.8 GiB) + inbox `System32\tar.exe -a -c -f` (>1.8 GiB / fallback)<br/>**Compat (`<=24H2`):** `Compress-Archive -LiteralPath` | **Main:** Retain uncompressed folder if both fail.<br/>**Compat:** 1. `.NET ZipFile::CreateFromDirectory` (PS 5.0 quirks) 2. Retain uncompressed folder on 2 GB limit. | **Main** bypasses PS 5.1's 2 GB limit via inbox `tar.exe`; **Compat** works all the way back to Windows 10 `1507` (PS 5.0). |
| **Output Location** | Script directory (`%SCRIPT_DIR%`) | 1. `%TEMP%`<br/>2. `%PUBLIC%\Documents` | **Both** — read-only USB drives, ISO mounts, or restricted network shares. |

---

## Diagnostic Pipeline & Collection Scope

| Stage / Module | Target Logs, Cmdlets & Files | Timeout / Default | Behavior |
| :--- | :--- | :--- | :--- |
| **Bootstrap 0–1: Elevation** | `fltmc.exe`, `whoami /groups` (`S-1-5-16-12288`), `%SystemRoot%\Sysnative` | `60s` / `No` | Locks `CWD`/`PATH` to `System32`; preserves `/NoWT` on UAC relaunch; aborts cleanly (`exit 1`) if declined. |
| **Bootstrap 2: Terminal Check** | `$env:WT_SESSION`, `wt.exe -w new` | `20s` / `No` | Prompted only when interactive, outside Windows Terminal, and `wt.exe` is installed; stays in `conhost.exe` by default. |
| **Prompt 1: Lookback Window** | `24h`, `72h`, `168h`, `336h`, `720h` | `30s` / `336h` (14d) | Sets `$since = (Get-Date).AddHours(-$lookbackHours)` for triage queries and Reliability Records. |
| **Prompt 2: Export Mode** | Full `.zip` Bundle / CSV Only / Console Only | `30s` / Full Bundle | Controls whether full portable bundle, standalone CSV, or read-only console output is produced. |
| **Check 1/6: Service & OS** | `EventLog` service, `Win32_OperatingSystem` + Registry `CurrentVersion` | Automatic | Blocks (`exit 2`) if `EventLog` is stopped; prints OS release (`25H2`, `24H2`, `22H2`, etc.), full build (`Build.UBR`), and tier advisory. |
| **Check 2/6: Power, BSOD & WHEA** | `System`: Kernel-Power (`41`), BugCheck (`1001`), EventLog (`6008`), WHEA-Logger (`17`, `18`, `19`, `20`, `47`) | Automatic | Provider-scoped queries eliminate false-positive ID `1001` matches; exports all matching events to CSV. |
| **Check 3/6: Storage & NVMe** | `System`: log-scoped providers (`disk`, `ntfs`, `Microsoft-Windows-Ntfs`, `stornvme`, `storahci`, `storvsc`, `volmgr`, `partmgr`, `storsvc`, `vmbus`) | Automatic | Filters candidates against `(Get-WinEvent -ListLog System).ProviderNames` before querying IDs `7/11/51/129/153` and Levels `1, 2, 3`. |
| **Check 4/6: App Faults** | `Application`: IDs `1000` (`Application Error`), `1002` (`Application Hang`), and bounded `1001` (`Windows Error Reporting`) | Automatic | Separates informational WER buckets from true crashes/hangs so console & CSV focus on actionable faults. |
| **Check 5/6: Servicing & TPM** | `Microsoft-Windows-WindowsUpdateClient` (`System` + `Operational`), `Microsoft-Windows-TPM-WMI`, *(Main 25H2+: `SecureBoot\Servicing` status)* | Automatic | Captures Windows Update failures, `TPM-WMI` events, and (on Main 25H2+) `UEFICA2023Status` / `WindowsUEFICA2023Capable`. |
| **Check 6/6: Top Providers** | `System` & `Application` Levels `1, 2` | Automatic | Ranks top 5 Critical/Error providers per log by frequency. |
| **Bundle 1/3: Portable `.evtx`** | `wevtutil gl` / `epl` / `al` (7 channels + `LocaleMetaData\*.MTA`) | Automatic | Runs via stderr-safe `Invoke-NativeCommand`; skips absent/disabled channels cleanly and records `evtx_export_manifest.csv`. |
| **Bundle 2/3: Companion Data** | Storage counters, Reliability Records, PnP errors, Hotfixes, Crash Dumps, `CBS.log` `[SR]` & `dism.log` tails *(Main 25H2+ also adds QMR `reagentc` + `secure_boot_servicing.csv`)* | Automatic | Metadata-only dump inventory; shared-read log tailing (`FileShare.ReadWrite \| Delete`); CIM fallbacks. |
| **Bundle 3/3: ZIP Packaging** | **Main (`25H2+`):** `Compress-Archive` + inbox `tar.exe` (>2 GB)<br/>**Compat (`<=24H2`):** `Compress-Archive` + `.NET ZipFile` (2 GB guard) | Automatic | Preserves `LocaleMetaData`; retains uncompressed folder cleanly if compression cannot complete. |

---

## Execution Flow

```mermaid
flowchart TD
    A["Select Script: Main (25H2+) or Compat (24H2 & Older)"] --> B["Lock PATH & CWD to System32 / Sysnative"]
    B --> C{"Is Admin?<br/>(fltmc / whoami S-1-5-16-12288)"}
    C -- "No" --> D["Prompt: Elevate via UAC? [Y/N]<br/>(60s timeout, default No)"]
    D -- "N / Timeout / NonInteractive" --> Z1["Abort Cleanly (Exit 1)"]
    D -- "Y" --> E["Relaunch 64-bit Elevated<br/>(Start-Process -Verb RunAs)"]
    C -- "Yes" --> F{"WT_SESSION unset<br/>& wt.exe present?"}
    E --> F
    F -- "Yes (Interactive)" --> G["Prompt: Switch to Windows Terminal? [Y/N]<br/>(20s timeout, default No)"]
    G -- "Y" --> H["Relaunch in Dedicated Window (wt.exe -w new /NoWT)"]
    G -- "N / Timeout" --> I["Load In-Memory PS Payload (#===PS1_START===)"]
    F -- "No" --> I
    H --> I
    I --> J["Enter Session Guards + OS Tier Check<br/>(SetThreadExecutionState + Disable QuickEdit + OSC 9;4)"]
    J --> K["Select Lookback (24h-720h, default 14d)<br/>& Export Mode (ZIP Bundle / CSV / Console)"]
    K --> L["Check 1/6: Verify EventLog Service & OS Context"]
    L -- "Stopped" --> Z2["Restore Guards & Exit 2"]
    L -- "Running" --> M["Checks 2/6 - 6/6: Crash/Power, WHEA, Storage,<br/>App Faults, Windows Update, TPM-WMI & Top Providers"]
    M --> N{"Export Mode?"}
    N -- "Full ZIP Bundle" --> O["wevtutil epl + al (7 Channels + LocaleMetaData)<br/>& Companion Diagnostics (Main adds QMR + Secure Boot 2023)"]
    O --> P["Package ZIP (Main: Compress-Archive + tar.exe | Compat: Compress-Archive + .NET ZipFile)"]
    N -- "CSV Only" --> Q["Write EventViewer_Triage_YYYYMMDD_HHmmss.csv"]
    N -- "Console Only" --> R["Restore Session Guards (finally)"]
    P --> R
    Q --> R
    R --> S["Complete (Exit 0)"]
```

---

## Official Microsoft Learn Documentation References

* [`wevtutil` Command Reference (`epl`, `al`, `gl`)](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/wevtutil)
* [`Get-WinEvent` PowerShell Cmdlet Reference](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.diagnostics/get-winevent)
* [Creating `Get-WinEvent` Queries with `FilterHashtable`](https://learn.microsoft.com/en-us/powershell/scripting/samples/creating-get-winevent-queries-with-filterhashtable)
* [Windows 11 Quick Machine Recovery (`reagentc /getrecoverysettings`)](https://learn.microsoft.com/en-us/windows/configuration/quick-machine-recovery/)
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
* [Windows PowerShell Support Lifecycle (5.0 / 5.1)](https://learn.microsoft.com/en-us/powershell/scripting/install/powershell-support-lifecycle)
* [Windows Release Information (Windows 10, Windows 11 & Windows Server)](https://learn.microsoft.com/en-us/windows/release-health/)

---

## Optional Local Documentation & Script Inspector

The repository includes a lightweight browser-based documentation reader and read-only inspector (`src/`) for reviewing both standalone `.cmd` scripts, verifying ASCII/CRLF encoding, and downloading CRLF-normalized copies:

```bash
npm install
npm run dev
```
