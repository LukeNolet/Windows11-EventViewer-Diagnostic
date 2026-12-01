# Windows Event Viewer & System Diagnostics Toolkit

![Main](https://img.shields.io/badge/Main-Windows%2011%2025H2%20and%20newer-0078D4?logo=windows)
![Compat](https://img.shields.io/badge/Compat-Windows%2010%20%7C%2011%2024H2%20%7C%20Server%202016--2025-5C2D91?logo=windows)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20and%207-5391FE?logo=powershell)
![Release](https://img.shields.io/badge/Release-v2.7.0-blue)
![License](https://img.shields.io/badge/License-MIT-green)

A read-only Windows Event Viewer log diagnostic, written in PowerShell, for Windows 10,
Windows 11 and Windows Server 2016-2025. It helps troubleshoot unexpected restarts, blue
screens (bugchecks), hardware errors, failed Windows updates and driver problems. Run one
`.cmd` file as administrator and it reviews the System, Application, Setup and Windows
Update logs, rates what it finds, and writes a triage CSV, portable `.evtx`
copies of the logs and a plain-text report that you can read yourself or hand to an AI
assistant.

The report also lists the Windows feature updates, quality updates and driver installs
on the PC, and points out problems that started shortly after one of them. Many update
regressions change behaviour without logging an error (for example, Task Manager showing
the CPU stuck at its base clock after a feature update), so the date a symptom started is
compared with what changed just before it.

The tool does not change Windows settings, the registry, services or the power plan. It
only writes its own output files next to the script (or to `%TEMP%` when that folder is
read-only).

## Which file do I run?

Both files sit in the repository root and run the same PowerShell code. Only the label
and the edition advisory differ, and a check on every pull request keeps the two in step.

| File | Intended for |
| --- | --- |
| [`Invoke-EventViewerDiagnostics.cmd`](Invoke-EventViewerDiagnostics.cmd) (Main) | Windows 11 25H2 and newer (build 26200 and later) |
| [`Invoke-EventViewerDiagnostics-Compat.cmd`](Invoke-EventViewerDiagnostics-Compat.cmd) (Compat) | Windows 11 24H2 and older, Windows 10, Windows Server 2016-2025 including Server Core |

Running the other edition is safe: it prints an advisory and carries on, because every
fallback (Server Core, Reliability Monitor on Server, older ZIP support) is detected at
run time.

## Requirements

- Administrator rights (the script offers a User Account Control (UAC) prompt).
- Windows PowerShell 5.1 or PowerShell 7. PowerShell 7 is used when it is installed;
  `/ForcePS5` keeps Windows PowerShell 5.1. Windows 10 version 1607 and later include 5.1.
- Free memory: at least 512 MB, 1024 MB recommended. Below that the script warns and
  continues.
- Free disk space for the full export: about twice the size of the exported logs plus
  64 MB. When the drive would be left with less than 2 GB (or 5% of the drive) the script
  asks you to type `CONTINUE` before it writes the full bundle; anything else switches to
  the CSV and report only.

## Quick start

1. Copy one `.cmd` file to a local folder or a USB drive.
2. Double-click it and accept the UAC prompt (or run it from an elevated prompt).
3. Answer three prompts, each with a 30-second default:
   - Lookback window: 24 hours, 72 hours, 7 days, **14 days** (default), 30 days or all
     retained history.
   - Detail level: Level 3 (most detail), **Level 2** (default) or Level 1 (summary).
   - Export mode: **[1] full bundle** (default), [2] CSV and report, [3] console only.
4. Read the console summary. The report opens in Notepad when the run finishes.

While it runs, each stage prints a step line such as
`[06:35:18] Step 8 of 10: Writing the AI diagnostic report (17 sections)`, a status line
shows the current item, and the window title and taskbar button show that the script is
still working. There is no progress bar at the top of the window.

### Switches

| Switch | Effect |
| --- | --- |
| `/AllTime` | Default the lookback prompt to all retained history |
| `/Level1`, `/Level2`, `/Level3` | Default the detail-level prompt to that level |
| `/NonInteractive` | No prompts or pauses; defaults are used, and a typed confirmation is answered "no" unless `TOOLKIT_CONFIRM=CONTINUE` is set |
| `/ForcePS5` | Use Windows PowerShell 5.1 even if PowerShell 7 is installed |
| `/NoWT` | Stay in the current console instead of reopening in Windows Terminal |
| `/NoLog` | Do not write a transcript to `logs\` |
| `/AllowScroll` | Keep normal scrollback during the run |
| `/?` | Show help |

Switches accept `/` or `-`.

```cmd
:: Unattended run with the defaults (14 days, Level 2, full bundle)
Invoke-EventViewerDiagnostics.cmd /NonInteractive

:: Everything the logs still hold, most detail, no transcript
Invoke-EventViewerDiagnostics.cmd /AllTime /Level3 /NoLog
```

### Exit codes

`0` finished (findings are in the report), `1` error, not elevated, PowerShell older
than 5.1 or cancelled, `2` blocked because the Windows Event Log service is not running.

## What it checks

1. Event Log service and Windows version.
2. Unexpected shutdowns (Kernel-Power 41, EventLog 6008), blue screens (BugCheck 1001)
   and Windows Hardware Error Architecture (WHEA) events.
3. Disk, New Technology File System (NTFS) and storage controller events (IDs 7, 11, 51,
   129, 153 from the storage providers only).
4. Application crashes (1000), hangs (1002) and Windows Error Reporting (1001).
5. Windows Update history, failed installs, driver installs, Trusted Platform Module
   (TPM) events and the Secure Boot 2023 certificate status.
6. All other System and Application critical and error events, with the top error
   providers.

Known background noise (for example DCOM 10016) is counted but kept out of the findings.
Event IDs are always read together with their provider, because the same number means
different things from different providers.

## Update and change timeline

The report's SECTION 11 is built from four sources:

- Feature updates and in-place upgrades: the `HKLM\SYSTEM\Setup\Source OS` keys and the
  current install date.
- Windows Update history through the Windows Update Agent (WUA) interface: quality,
  preview, .NET, driver and Defender updates, failed installs and uninstalls. History
  dates are recorded in UTC and shown in local time.
- Packages added outside Windows Update (Setup log, Servicing event 2, and `Get-HotFix`).
- Driver installs and updates (System log, UserPnp event 20001).

It then lists the problem signatures that first appeared within 72 hours after a change,
and compares the daily error rate before and after each recent update. These are leads
to check, not proof of cause.

## Output

Mode 1 writes `EventViewer_Diagnostics_<date_time>.zip` and a copy of the report next to
it (`AI_Noteworthy_Events_Report_<PC>_<date_time>.txt`). The ZIP holds:

| File | Content |
| --- | --- |
| `AI_Noteworthy_Events_Report.txt` | The report (SECTION 0-16) with instructions for an AI assistant at the top |
| `priority_event_triage.csv` | Every rated event |
| `top_error_providers.csv` | Top error providers per log |
| `evtx\*.evtx`, `evtx\LocaleMetaData\` | Portable copies of 7 logs (`wevtutil epl` and `wevtutil al`) |
| `companion\update_history.csv` | Quality, driver, .NET and Defender updates, failures and uninstalls |
| `companion\feature_update_history.csv` | Windows versions this PC has run, with dates |
| `companion\driver_install_history.csv` | Driver installs and updates |
| `companion\storage_reliability_counters.csv` | Self-Monitoring, Analysis and Reporting Technology (SMART) counters |
| `companion\reliability_records.csv` | Reliability Monitor records |
| `companion\pnp_device_errors.csv` | Devices in an error or degraded state |
| `companion\crash_dump_inventory.csv` | Crash dump names, sizes and dates (not the dumps) |
| `companion\secure_boot_servicing.csv` | Secure Boot 2023 certificate status and verdict |
| `companion\winre_status.txt` | `reagentc /info` (Windows Recovery Environment status only) |
| `companion\cbs_sr_tail.txt`, `companion\dism_log_tail.txt` | Recent Component-Based Servicing (CBS) and DISM log errors |
| `companion\driver_store.csv`, `companion\hardware_signed_drivers.csv` | Driver store and in-use driver versions |
| `companion\installed_programs.csv` | Installed programs from the Uninstall registry keys |

Mode 2 writes `EventViewer_Triage_<date_time>.csv` and the report, without `.evtx`
copies. Mode 3 writes nothing.

### Using the report with an AI assistant

Paste or attach the report and describe the symptom and the day it started. The
instructions at the top of the report tell the assistant to start from that date, check
the updates and drivers installed in the week before it, cite the event provider and ID
for every claim, label each command as read-only or system-changing, and use Microsoft
Learn, Microsoft Support and the PC maker's support pages as sources.

## How the scripts are built

Each `.cmd` file is a short batch launcher followed by an embedded PowerShell script
after the line `#===PS1_START===`. The launcher is the shared LAUNCHER v1 block, and the
console guards, running indicator, typed confirmation, memory check, output folder
helper, safe helpers, Secure Boot check, update timeline and pending-restart check are
verbatim copies of the shared components in
[LukeNolet/Powershell-sub-components-](https://github.com/LukeNolet/Powershell-sub-components-).
The copies live in [`components/shared/`](components/shared/) and are pasted into both
`.cmd` files between `# >>> COMPONENT components/shared/<name>.ps1` and
`# <<< COMPONENT ...` lines by `node tools/sync-components.mjs`. Shared code is changed in
the shared repository first, copied into `components/shared/`, then synced; never edit
the pasted copy inside a `.cmd` file.

- Module-by-module reference: [`docs/SCRIPT_REFERENCE.md`](docs/SCRIPT_REFERENCE.md)
- Printable guide: [`docs/Windows11_EventViewer_Diagnostics_Guide.pdf`](docs/Windows11_EventViewer_Diagnostics_Guide.pdf)
- Rules for AI assistants that edit this repository or rebuild the guide:
  [`GEMINI.md`](GEMINI.md)
- Changes: [`CHANGELOG.md`](CHANGELOG.md)

### Checks

Every pull request runs:

- `node tools/verify-toolkit.mjs`: ASCII, CRLF line endings, launcher block, versions.
- `node tools/sync-components.mjs --check`: the copies pasted into both `.cmd` files
  match `components/shared/`.
- `node tools/check-editions.mjs`: the Main and Compat payloads are identical.
- `tests/Test-EventViewerPayload.ps1`: update classification, change correlation and a
  full report built from sample data, on Windows PowerShell 5.1 (64-bit and 32-bit),
  PowerShell 7 on Windows and PowerShell 7 on Linux.
- `tools/Test-ToolkitLaunchers.ps1`: `/?` help and payload parsing on Windows.
- `npm test`, `npm run lint` and `npm run build` for the documentation viewer in `src/`.

To browse the scripts and docs locally: `npm install` then `npm run dev`.

## Sources

- [wevtutil](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/wevtutil) - Microsoft Learn: `.evtx` export (`epl`), locale metadata (`al`) and log size (`gl`).
- [Get-WinEvent](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.diagnostics/get-winevent) - Microsoft Learn: event queries and `-ListLog`.
- [Creating Get-WinEvent queries with FilterHashtable](https://learn.microsoft.com/en-us/powershell/scripting/samples/creating-get-winevent-queries-with-filterhashtable) - Microsoft Learn: provider, ID, level and time filters.
- [Advanced troubleshooting for Event ID 41: "The system has rebooted without cleanly shutting down first"](https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/event-id-41-restart) - Microsoft Learn: Kernel-Power 41 and the BugcheckCode rule.
- [WHEA Hardware Error Events](https://learn.microsoft.com/en-us/windows-hardware/drivers/whea/whea-hardware-error-events) - Microsoft Learn: WHEA-Logger events.
- [Get-StorageReliabilityCounter](https://learn.microsoft.com/en-us/powershell/module/storage/get-storagereliabilitycounter) - Microsoft Learn: SMART counters in SECTION 6.
- [Win32_ReliabilityRecords class](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/racwmiprov/win32-reliabilityrecords) - Microsoft Learn: Reliability Monitor records in SECTION 10.
- [Get-PnpDevice](https://learn.microsoft.com/en-us/powershell/module/pnpdevice/get-pnpdevice) - Microsoft Learn: devices in error in SECTION 7.
- [Get-HotFix](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/get-hotfix) - Microsoft Learn: updates installed outside Windows Update.
- [IUpdateHistoryEntry interface (wuapi.h)](https://learn.microsoft.com/windows/win32/api/wuapi/nn-wuapi-iupdatehistoryentry) - Microsoft Learn: Windows Update history fields.
- [3.32.4.4 IUpdateHistoryEntry::Date (Opnum 11)](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-uamg/81f33109-ff5f-4c51-8a1c-412f49c47bab) - Microsoft Learn: history dates are UTC.
- [Windows Update common errors and mitigation](https://learn.microsoft.com/en-us/windows/deployment/update/windows-update-errors) - Microsoft Learn: update error codes shown in the console.
- [Error 0x800F0922 caused by corrupted scheduled task when installing Windows updates](https://learn.microsoft.com/en-us/troubleshoot/windows-server/installing-updates-features-roles/error-0x800f0922-installing-windows-updates) - Microsoft Learn: the 0x800F0922 note.
- [Windows release health](https://learn.microsoft.com/en-us/windows/release-health/) - Microsoft Learn: where the report sends the reader to check known issues for an update.
- [Windows 11, version 25H2 known issues and notifications](https://learn.microsoft.com/en-us/windows/release-health/status-windows-11-25h2) - Microsoft Learn: example known-issues page for the newest edition.
- [October 23, 2025—KB5070883 (OS Build 17763.7922) Out-of-band](https://support.microsoft.com/en-us/topic/october-23-2025-kb5070883-os-build-17763-7922-out-of-band-860bc03c-52fb-407c-89b2-14ecf4893c5c) - Microsoft Support: a combined SSU and LCU package cannot be removed with `wusa.exe /uninstall`; use DISM `/Remove-Package` with the LCU package name.
- [Go back to the previous version of Windows](https://support.microsoft.com/en-us/windows/deployment/install-upgrade/go-back-to-the-previous-version-of-windows) - Microsoft Support: the 10-day feature update rollback.
- [REAgentC command-line options](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/reagentc-command-line-options) - Microsoft Learn: `reagentc /info`.
- [Compress-Archive](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.archive/compress-archive) - Microsoft Learn: ZIP packaging and its 2 GB file limit.
- [ZipFile.CreateFromDirectory Method](https://learn.microsoft.com/en-us/dotnet/api/system.io.compression.zipfile.createfromdirectory) - Microsoft Learn: the .NET ZIP fallback.
- [SetConsoleMode function](https://learn.microsoft.com/en-us/windows/console/setconsolemode) - Microsoft Learn: QuickEdit and virtual terminal (VT) console modes.
- [SetThreadExecutionState function (winbase.h)](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-setthreadexecutionstate) - Microsoft Learn: keeping the PC awake during the run.
- [Using command line arguments for Windows Terminal](https://learn.microsoft.com/en-us/windows/terminal/command-line-arguments) - Microsoft Learn: the Windows Terminal handoff.
- [Tutorial: Set the progress bar in the Windows Terminal](https://learn.microsoft.com/en-us/windows/terminal/tutorials/progress-bar-sequences) - Microsoft Learn: taskbar progress (OSC 9;4).
- [Command prompt (Cmd. exe) command-line string limitation](https://learn.microsoft.com/en-us/troubleshoot/windows-client/shell-experience/command-line-string-limitation) - Microsoft Learn: batch line length limit.
- [PowerShell Support Lifecycle](https://learn.microsoft.com/en-us/powershell/scripting/install/powershell-support-lifecycle) - Microsoft Learn: supported PowerShell versions.
- [Registry Redirector](https://learn.microsoft.com/en-us/windows/win32/winprog64/registry-redirector) - Microsoft Learn: a 32-bit process sees `HKLM\Software` through `Wow6432Node`, so the Windows version and pending-restart keys are read from the 64-bit view.
- [RegistryKey.OpenBaseKey(RegistryHive, RegistryView) Method](https://learn.microsoft.com/en-us/dotnet/api/microsoft.win32.registrykey.openbasekey) - Microsoft Learn: opening the registry with an explicit view (`Get-ToolkitRegistryItem`).

## License

[MIT](LICENSE), Copyright (c) 2026 LukeNolet.
