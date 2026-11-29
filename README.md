# Windows Event Viewer & System Diagnostics Toolkit

![OS](https://img.shields.io/badge/OS-Windows%2010%20%7C%2011%20%7C%20Server%202016--2025-0078D4?logo=windows)
![PowerShell](https://img.shields.io/badge/PowerShell-5.0%20%2F%205.1%20StrictMode%202.0-5391FE?logo=powershell)
![Encoding](https://img.shields.io/badge/Encoding-Pure%20ASCII%20CRLF-2EA44F)
![Release](https://img.shields.io/badge/Release-v2.0.0-blue)

A standalone, pure-ASCII Windows Command Script (`.cmd`) polyglot powered by Windows PowerShell 5.0 / 5.1 (`Set-StrictMode -Version 2.0`) for cross-version endpoint and server crash triage, unexpected reboot analysis, storage health auditing, portable `.evtx` log archiving (`wevtutil epl` + `wevtutil al`), and companion system diagnostics across **Windows 10 (all versions)**, **Windows 11 (all versions)**, and **Windows Server 2016 through Windows Server 2025 (Desktop Experience and Server Core)**.

For a module-by-module breakdown of the embedded script architecture, CSV schemas, CLI flags, and exit codes, see [`scripts/README.md`](scripts/README.md).

---

## Key Capabilities

* **In-Memory Polyglot Loader (Zero Temp `.ps1` Files):** Locks `PATH` and working directory (`CWD`) to `System32` / `Sysnative`, bypasses `cmd.exe`'s 8,191-character command-line limit, and loads the embedded PowerShell payload directly into memory via `#===PS1_START===` and `[ScriptBlock]::Create(...)`.
* **Service-Independent Admin Detection & Prompted UAC Elevation:** Checks elevation via `fltmc.exe` and `whoami.exe /groups` (`S-1-5-16-12288`) instead of `net session` (which fails when the `LanmanServer` service is disabled). Prompts `[Y/N]` with a 60-second timeout defaulting to `No` before requesting 64-bit Administrator privileges via `%SystemRoot%\Sysnative`.
* **Session-Only Safety Guards (`try/finally`, Zero System Edits):**
  * **Sleep Guard:** Win32 `SetThreadExecutionState` (`0x80000001` -> `0x80000000`) prevents idle sleep during collection without modifying power plans or the registry.
  * **QuickEdit Guard:** Win32 `SetConsoleMode` clears `ENABLE_QUICK_EDIT_MODE` (`0x0040`) with `ENABLE_EXTENDED_FLAGS` (`0x0080`) so accidental mouse clicks never freeze log exports, restoring the original console mode on exit.
  * **Windows Terminal Awareness:** Detects `$env:WT_SESSION`; if running in `conhost.exe` on a host with `wt.exe` installed, offers a 20-second `[Y/N]` prompt (default `No`) to switch to Windows Terminal. Emits PowerShell 5.0/5.1-safe `OSC 9;4` taskbar progress sequences (`[char]27` / `[char]7`) inside Windows Terminal and falls back cleanly on `conhost.exe` and Server Core.
* **Zero Deprecated Windows APIs:** Uses `Get-WinEvent -FilterHashtable`, `Get-CimInstance`, `wevtutil.exe`, `Get-PhysicalDisk | Get-StorageReliabilityCounter`, `Get-PnpDevice` (with `Win32_PnPEntity` CIM fallback), `Get-HotFix`, and `Compress-Archive`. Contains zero `wmic.exe`, `Get-EventLog`, `Get-WmiObject`, PowerShell 2.0, `VBScript`/`MSHTA.exe`, or PowerShell 7-only syntax.
* **Portable `.evtx` Exports + Companion Diagnostics ZIP:** Exports 7 core operational/system channels with `LocaleMetaData\*.MTA` (`wevtutil epl` + `wevtutil al`), complete untruncated triage CSVs, disk SMART/reliability counters, Reliability Monitor records (client/enabled servers), PnP error devices, installed hotfixes, crash dump metadata inventory (`Minidump\*.dmp` & `MEMORY.DMP`), and shared-read tails of `CBS.log` (`[SR]`) and `dism.log`.

---

## Quick Start

1. Copy `scripts\Invoke-EventViewerDiagnostics.cmd` to a local folder or removable USB drive. *(If launched from a read-only location, output automatically redirects to `%TEMP%`.)*
2. Run `Invoke-EventViewerDiagnostics.cmd` and press `Y` at the `[Y/N]` UAC prompt (or launch directly from an elevated Command Prompt / Windows Terminal / Server Core shell).
3. If prompted for Windows Terminal (20s timeout, default `No`), choose whether to relaunch in Windows Terminal or remain in `conhost.exe`.
4. Select a triage lookback window (`1` = 24h, `2` = 72h, `3` = 7d, `4` = 14d default, `5` = 30d).
5. Select an export mode:
   * **`[1]` Full Portable Diagnostic Bundle (Default):** Writes `EventViewer_Diagnostics_<YYYYMMDD_HHmmss>.zip` containing portable `.evtx` + `LocaleMetaData`, full triage CSV, top error providers, companion diagnostics, and `diagnostics_summary.txt`.
   * **`[2]` Priority Triage CSV Only:** Writes `EventViewer_Triage_<YYYYMMDD_HHmmss>.csv` beside the script.
   * **`[3]` Console Triage Only:** Read-only terminal audit; writes no files.

### Optional Command-Line Switches
```cmd
:: Run unattended from an already-elevated shell (uses 14-day lookback + Full ZIP bundle, skips pause)
Invoke-EventViewerDiagnostics.cmd /NonInteractive

:: Skip the 20-second Windows Terminal switch prompt while keeping interactive triage prompts
Invoke-EventViewerDiagnostics.cmd /NoWT
```

---

## Diagnostic Pipeline & Collection Scope

| Stage / Module | Target Logs, Cmdlets & Files | Timeout / Default | Behavior |
| :--- | :--- | :--- | :--- |
| **Bootstrap 0–1: Elevation** | `fltmc.exe`, `whoami /groups` (`S-1-5-16-12288`), `%SystemRoot%\Sysnative` | `60s` / `No` | Locks `CWD`/`PATH` to `System32`; aborts cleanly (`exit 1`) if declined, timed out, or non-interactive without admin. |
| **Bootstrap 2: Terminal Check** | `$env:WT_SESSION`, `wt.exe` | `20s` / `No` | Prompted only when interactive, outside Windows Terminal, and `wt.exe` is installed; stays in `conhost.exe` by default. |
| **Prompt 1: Lookback Window** | `24h`, `72h`, `168h`, `336h`, `720h` | `30s` / `336h` (14d) | Sets `$since = (Get-Date).AddHours(-$lookbackHours)` for triage queries and Reliability Records. |
| **Prompt 2: Export Mode** | Full `.zip` Bundle / CSV Only / Console Only | `30s` / Full Bundle | Controls whether full portable bundle, standalone CSV, or read-only console output is produced. |
| **Check 1/6: Service & OS** | `EventLog` service, `Win32_OperatingSystem` | Automatic | Blocks (`exit 2`) if `EventLog` is stopped; detects OS build, Server/Server Core role, PS version, and uptime. |
| **Check 2/6: Power, BSOD & WHEA** | `System`: Kernel-Power (`41`), BugCheck (`1001`), EventLog (`6008`), WHEA-Logger (`17`, `18`, `19`, `20`, `47`) | Automatic | Provider-scoped queries eliminate false-positive ID `1001` matches; exports all matching events to CSV. |
| **Check 3/6: Storage & NVMe** | `System`: registered providers (`disk`, `ntfs`, `Microsoft-Windows-Ntfs`, `stornvme`, `storahci`, `storvsc`, `volmgr`, `partmgr`, `storsvc`, `vmbus`) | Automatic | Captures priority Disk/NVMe IDs (`7`, `11`, `51`, `129`, `153`) plus all Level `1, 2, 3` storage events. |
| **Check 4/6: App Faults** | `Application`: IDs `1000` (`Application Error`), `1002` (`Application Hang`), and bounded `1001` (`Windows Error Reporting`) | Automatic | Separates informational WER buckets from true crashes/hangs so console & CSV focus on actionable faults. |
| **Check 5/6: Servicing & TPM** | `Microsoft-Windows-WindowsUpdateClient` (`System` + `Operational`), `Microsoft-Windows-TPM-WMI` | Automatic | Captures Windows Update failures and TPM/Secure Boot firmware events; skips TPM cleanly on hosts without vTPM. |
| **Check 6/6: Top Providers** | `System` & `Application` Levels `1, 2` | Automatic | Ranks top 5 Critical/Error providers per log by frequency. |
| **Bundle 1/3: Portable `.evtx`** | `wevtutil epl` + `wevtutil al` (`System`, `Application`, `Setup`, `WindowsUpdateClient/Operational`, `Ntfs/Operational`, `Diagnostics-Performance/Operational`, `DriverFrameworks-UserMode/Operational`) | Automatic | Probes each channel with `wevtutil gl`, exports active channels, and archives `LocaleMetaData\*.MTA`. |
| **Bundle 2/3: Companion Data** | `Get-PhysicalDisk \| Get-StorageReliabilityCounter`, `Win32_ReliabilityRecords`, `Get-PnpDevice`, `Get-HotFix`, `Minidump\*.dmp` & `MEMORY.DMP`, `CBS.log` `[SR]` & `dism.log` tails | Automatic | Metadata-only dump inventory; shared-read log tailing (`FileShare.ReadWrite`); Server Core fallbacks. |
| **Bundle 3/3: ZIP Packaging** | `Compress-Archive -LiteralPath` | Automatic | Preserves `LocaleMetaData`; enforces PowerShell 5.0/5.1 2 GB per-file guard (retains uncompressed folder if exceeded). |

---

## Cross-OS Compatibility (Windows 10, 11 & Server 2016–2025)

| OS Family / Edition | Runtime & Platform Notes | Script Handling |
| :--- | :--- | :--- |
| **Windows 10 (1507 / 1511)** | Ships with Windows PowerShell 5.0 (unless WMF 5.1 installed); no built-in Windows Terminal. | Avoids PS 5.1-only properties (e.g. `$PSVersionTable.PSEdition`); runs cleanly in `conhost.exe`. |
| **Windows 10 (1607–22H2)** | Ships with Windows PowerShell 5.1; Windows Terminal optional. | Full feature support; prompts for Windows Terminal only if `wt.exe` is installed. |
| **Windows 11 (21H2–26H2)** | Ships with Windows PowerShell 5.1 and Windows Terminal. | Full feature support including `OSC 9;4` taskbar progress and `TPM-WMI` Secure Boot telemetry. |
| **Windows Server 2016 / 2019 / 2022 / 2025 (Desktop)** | `Win32_ReliabilityRecords` is disabled by default on Windows Server; `DriverFrameworks-UserMode/Operational` is often disabled; VMs often lack SMART/vTPM. | Logs clean `[INFO]` / `[SKIP]` entries for disabled/absent server features; queries VM storage providers (`storvsc`, `vmbus`). |
| **Windows Server Core (2016–2025)** | No Windows Terminal, no GUI UAC prompt, `Win32_ReliabilityRecords` unavailable, `PnpDevice` module may be minimal. | Auto-detects Server Core; falls back from `Get-PnpDevice` to `Win32_PnPEntity`; runs cleanly in `conhost.exe` or `/NonInteractive` SSH/WinRM sessions. |

---

## Execution Flow

```mermaid
flowchart TD
    A["Launch Invoke-EventViewerDiagnostics.cmd"] --> B["Lock PATH & CWD to System32 / Sysnative"]
    B --> C{"Is Admin?<br/>(fltmc / whoami S-1-5-16-12288)"}
    C -- "No" --> D["Prompt: Elevate via UAC? [Y/N]<br/>(60s timeout, default No)"]
    D -- "N / Timeout / NonInteractive" --> Z1["Abort Cleanly (Exit 1)"]
    D -- "Y" --> E["Relaunch 64-bit Elevated<br/>(Start-Process -Verb RunAs)"]
    C -- "Yes" --> F{"WT_SESSION unset<br/>& wt.exe present?"}
    E --> F
    F -- "Yes (Interactive)" --> G["Prompt: Switch to Windows Terminal? [Y/N]<br/>(20s timeout, default No)"]
    G -- "Y" --> H["Relaunch in Windows Terminal (/NoWT)"]
    G -- "N / Timeout" --> I["Load In-Memory PS Payload (#===PS1_START===)"]
    F -- "No" --> I
    H --> I
    I --> J["Enter Session Guards<br/>(SetThreadExecutionState + Disable QuickEdit + OSC 9;4)"]
    J --> K["Select Lookback (24h-720h, default 14d)<br/>& Export Mode (ZIP Bundle / CSV / Console)"]
    K --> L["Check 1/6: Verify EventLog Service & OS Context"]
    L -- "Stopped" --> Z2["Restore Guards & Exit 2"]
    L -- "Running" --> M["Checks 2/6 - 6/6: Crash/Power, WHEA, Storage,<br/>App Faults, Windows Update, TPM-WMI & Top Providers"]
    M --> N{"Export Mode?"}
    N -- "Full ZIP Bundle" --> O["wevtutil epl + al (7 Channels + LocaleMetaData)<br/>& Companion Diagnostics (Storage, RAC, PnP, HotFix, Dumps, CBS/DISM)"]
    O --> P["Compress-Archive (2 GB PS 5.1 Guard)"]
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
* [`Get-StorageReliabilityCounter` (Storage Module)](https://learn.microsoft.com/en-us/powershell/module/storage/get-storagereliabilitycounter)
* [`Win32_ReliabilityRecords` WMI Class](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/racwmiprov/win32-reliabilityrecords)
* [`Get-PnpDevice` (PnpDevice Module)](https://learn.microsoft.com/en-us/powershell/module/pnpdevice/get-pnpdevice)
* [`Get-HotFix` PowerShell Cmdlet Reference](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/get-hotfix)
* [`Compress-Archive` PowerShell Cmdlet Reference (2 GB Limit Note)](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.archive/compress-archive)
* [`SetConsoleMode` Function (`ENABLE_QUICK_EDIT_MODE` / `ENABLE_EXTENDED_FLAGS`)](https://learn.microsoft.com/en-us/windows/console/setconsolemode)
* [`SetThreadExecutionState` Function (`ES_CONTINUOUS` / `ES_SYSTEM_REQUIRED`)](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-setthreadexecutionstate)
* [Windows Terminal Progress Bar Sequences (`OSC 9;4`)](https://learn.microsoft.com/en-us/windows/terminal/tutorials/progress-bar-sequences)
* [Troubleshooting Windows Kernel-Power Event ID 41](https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/event-id-41-restart)
* [Windows Hardware Error Architecture (WHEA) Event Logging](https://learn.microsoft.com/en-us/windows-hardware/drivers/whea/whea-hardware-error-events)
* [Troubleshooting Windows Boot Manager Revocation & Secure Boot Updates (`TPM-WMI`)](https://learn.microsoft.com/en-us/windows/security/hardware-security/secure-boot/troubleshooting-secure-boot-certificate-updates)
* [Command Prompt (`cmd.exe`) Command-Line String Limitation (8,191 Characters)](https://learn.microsoft.com/en-us/troubleshoot/windows-client/shell-experience/command-line-string-limitation)
* [Windows PowerShell Support Lifecycle (5.0 / 5.1)](https://learn.microsoft.com/en-us/powershell/scripting/install/powershell-support-lifecycle)
