# Script reference (v2.7.0)

This page describes how `Invoke-EventViewerDiagnostics.cmd` and
`Invoke-EventViewerDiagnostics-Compat.cmd` are put together. For what the tool does and
how to run it, see the [README](../README.md).

## Two files, one payload

Both files live in the repository root. Everything after the line `#===PS1_START===` is
byte-identical in the two files (`node tools/check-editions.mjs` fails a pull request
otherwise). The editions differ only in the batch header:

| | Main | Compat |
| --- | --- | --- |
| File | `Invoke-EventViewerDiagnostics.cmd` | `Invoke-EventViewerDiagnostics-Compat.cmd` |
| `EVD_EDITION` | `Main-25H2Plus` | `Compat-24H2AndOlder` |
| Intended for | Windows 11 25H2 and newer (build 26200 and later) | Windows 11 24H2 and older, Windows 10, Windows Server 2016-2025 |

The payload reads `EVD_EDITION` only for the banner and the "other edition" advisory.
All compatibility handling (Server Core detection, Reliability Monitor on Server, the
.NET ZIP fallback, `tar.exe` for large bundles) is decided at run time from the host.

## File rules

- Pure 7-bit ASCII with CRLF line endings. `.gitattributes` stores `.cmd` and `.ps1`
  files byte for byte (`-text`).
- Windows PowerShell 5.1 (64-bit and 32-bit) and PowerShell 7, under
  `Set-StrictMode -Version 2.0`. No PowerShell 7-only syntax.
- No temporary `.ps1` files: the launcher reads the lines after `#===PS1_START===` and
  runs them with `[ScriptBlock]::Create()`.
- Native tools (`wevtutil`, `reagentc`, `pnputil`, `powercfg`, `tar`) run
  through `Invoke-ToolkitNativeCommand`, so their error output never stops the script.
- No `Write-Progress`. Progress is shown with the shared `Toolkit-Activity` component.
- `reagentc /info` only. `reagentc /getrecoverysettings` is never run, because its output
  can include saved Wi-Fi details for the recovery environment.
- Installed programs come from the Uninstall registry keys, never from `Win32_Product`.

## Layout of each file

### Batch header and launcher

1. Tool settings (`TOOL_NAME`, `TOOL_VERSION`, `TOOL_SWITCHES=AllTime Level1 Level2 Level3`).
2. The shared `LAUNCHER v1` block (do not edit here; source:
   `LukeNolet/Powershell-sub-components-/launcher/launcher-block.cmd`): switch parsing,
   help, PowerShell 7 or 5.1 selection, admin check (`fltmc`, then the High integrity
   SID `S-1-16-12288`), the UAC prompt, the Windows Terminal handoff, the payload loader
   and the crash-safe scrollback restore.
3. `:TOOL_ADAPTER`: maps the launcher's `TOOLKIT_*` variables to the `EVD_*` names the
   payload reads and sets `EVD_EDITION`.

### Shared components (verbatim copies)

Each block sits between `# >>> COMPONENT <Name>` and `# <<< COMPONENT <Name>` markers and
must not be edited in this repository.

| Component | Used for |
| --- | --- |
| `Toolkit-ScrollbackReplay` | No-scroll screen during the run, then the whole session is replayed into normal scrollback so it can be copied |
| `Toolkit-SessionGuards` | QuickEdit off, idle sleep blocked, both restored at exit; the `[SHIELD]` line |
| `Toolkit-SafeHelpers` | `Get-ToolkitSafeProperty`, `Get-ToolkitItemCount`, `Invoke-ToolkitNativeCommand`, `Test-ToolkitAdministrator`, `Test-ToolkitInteractiveSession`, `Get-ToolkitRegistryItem` (reads the 64-bit registry view even from 32-bit PowerShell) |
| `Toolkit-Log` | Debug log and transcript in `logs\` next to the script, never in the terminal |
| `Toolkit-DependencyCheck` | The dependency check at start, Administrator required |
| `Toolkit-OutputDir` | `Resolve-ToolkitWritableDir`: script folder, then `%TEMP%`, then `%PUBLIC%\Documents` |
| `Toolkit-SecureBootStatus` | `Get-ToolkitSecureBootState`: Secure Boot 2023 certificate status and verdict |
| `Toolkit-MemoryCheck` | `Test-ToolkitFreeMemory -MinimumMB 512 -RecommendedMB 1024` |
| `Toolkit-Activity` | Step lines, the live status line, the window title and taskbar progress |
| `Toolkit-Confirm` | `Read-ToolkitTypedConfirmation` (the `CONTINUE` prompt for a low-space full export) |
| `Toolkit-UpdateHistory` | `Get-ToolkitUpdateTimeline`, `Get-ToolkitUpdateKind`, `Repair-ToolkitProductName`: the update and change timeline (this tool wrote it first; it moved to the shared repository in 1.3.0) |
| `Toolkit-PendingReboot` | `Get-ToolkitPendingReboot`: Component-Based Servicing (CBS), Windows Update, `pending.xml` and computer-rename restart signals; pending file renames are only counted |

### Tool modules

Since 2.13.0 each module is a file in `components/` (`EventViewer-Host.ps1` for modules 1 and 2,
`-Events` 3, `-Triage` 4, `-Changes` 5 and 5A, `-EvtxExport` 6, `-Companion` 7, `-Join` 7D,
`-Recency` 7B, `-AiReport` 8, `-Archive` 9, `-Entry` for the main entrypoint). They are embedded
into both `.cmd` files between `# >>> COMPONENT components/<file>` markers. Dependency check and
logging: `Test-EvdDependencies` and `Initialize-ToolkitLog` in the entrypoint; the host entry is
`Invoke-EvdChecks`, the standalone run is `Invoke-EvdTool`. The shared `Toolkit-Log` and
`Toolkit-DependencyCheck` components are in the table above.

| Module | Functions | Purpose |
| --- | --- | --- |
| 1. Run state | `Get-EvdSecureBootState`, `Enter-EvdStep` | Detail level, lookback mode, step counter; reads Secure Boot state once per run |
| 2. Host info and system context | `Get-EvdHostEnvironmentInfo`, `Format-EvdBitLockerSummary`, `Get-EvdDetailedSystemProfile`, `Read-EvdTimedChoice`, `Read-EvdTimedChoiceCore` | Windows version and build (CIM, registry fallback), Server Core detection, hardware, disks, GPU, BitLocker (shared `Get-ToolkitBitLockerState`, no `manage-bde` text), pending restart, stopped services, CPU clock sample, power plan, Fast Startup; the 30-second prompts |
| 3. Rating, noise filter, safe queries | `Get-EvdEventImportanceRating`, `Test-EvdIsBenignEventNoise`, `Show-EvdTerminalOnlyErrorTranslations`, `Get-EvdLogProviderLookup`, `Select-EvdRegisteredProviders`, `Write-EvdProviderSkip`, `Invoke-EvdSafeWinEventQuery`, `Get-EvdSafeEventTimestamp`, `Get-EvdSafeEventId`, `Get-EvdSafeProviderName`, `Format-EvdEventMessage`, `Add-EvdTriagedEvent`, `Save-EvdTriageCsv` | Per-provider rating (`5/5 [CRITICAL-P0]` to `2/5 [LOW-P3]`), known-noise filter, provider-scoped `Get-WinEvent` queries with a per-provider fallback |
| 4. Triage engine | `Invoke-EvdEventTriagePipeline` | The six checks listed in the README |
| 5. Update and change timeline | `Get-EvdChangeCorrelation` (the timeline itself is the shared `Get-ToolkitUpdateTimeline`) | Feature, quality, driver and other updates; failures and uninstalls; changes linked to new problem signatures; error rates before and after updates |
| 5A. Change list | `Get-EvdChangeList`, `Get-EvdChangesAfter` | One dated list of Windows versions, successful updates, driver installs and (for the report) programs with an install date; the changes after a signature stopped, with programs named in the event text first. `Get-EvdChangeCorrelation` uses the same list without programs |
| 6. Portable `.evtx` exports | `Export-EvdPortableEvtxLogs` | `wevtutil gl`, `epl` and `al` for 7 logs plus the optional `-ExtraChannels` (Hyper-V, DxgKrnl, WSL; only on a PC with NVIDIA, WSL or Docker), plus `evtx_export_manifest.csv` |
| 6b. Local AI stack | `Get-EvdLocalAiOptions`, `Get-EvdLocalAiEvtxChannels`, `Invoke-EvdLocalAiCollection`, `Get-EvdGpuFaultLines`, `Get-EvdLocalAiReportLines` (shared `Toolkit-LocalAiStack`) | Read-only snapshots of NVIDIA, the TDR registry values, WSL, Docker and the WSL kernel log with a time limit and a status per row (`/SkipLocalAi`, `/IncludeDockerLogs`, `TOOLKIT_LOCALAI_LOGTAIL`, `TOOLKIT_LOCALAI_TIMEOUT`); files in `companion\local_ai\` (mode 1) and SECTION 18 |
| 6c. Intune / MDM audit (Intune edition) | `Test-EvdIntuneHosted`, `Get-EvdIntuneOptions`, `Get-EvdIntuneStepCount`, `Invoke-EvdIntuneCollection`, `Get-EvdIntuneJoinCrossCheck`, `Get-EvdIntuneReportLines`, `Get-EvdIntuneInstructionText` (guest: `Invoke-ImdChecks`, `Write-ImdOutputs`) | Read-only; calls the embedded Intune MDM Diagnostic modules (`modules/intune/`) and does nothing in Main and Compat. Writes `companion\intune\` in mode 1 and SECTION 19 |
| 7. Companion data | `Read-EvdSharedLogTail`, `Export-EvdCompanionDiagnostics` | SMART counters, Reliability Monitor, device errors, WinRE, Secure Boot, crash dumps, CBS and DISM tails, driver store (`Get-WindowsDriver -Online`, `pnputil` fallback), signed drivers, programs, update CSVs |
| 7B. Recency labels | `Get-EvdRecency`, `Get-EvdLogLineTimes`, `Get-EvdAreaRecency`, `Format-EvdAreaRecency` | Status (ONGOING, RECENT, QUIET, HISTORICAL, UNKNOWN), last seen, pattern, active days and entries since the last boot for SECTION 4 signatures, SECTION 12 log lines and each event-based scorecard area |
| 7C. SFC runs and retried updates | `Get-EvdSfcRuns`, `Get-EvdFailedUpdateStatus` | Splits CBS.log `[SR]` lines into System File Checker runs (CLEAN, REPAIRED, UNREPAIRED) for the SFC verdict; pairs each failed update install with a later successful install of the same KB |
| 7D. Device join, Entra ID, domain and MDM | `Invoke-EvdReadOnlyCommand`, `ConvertFrom-EvdDsregStatus`, `Get-EvdJoinVerdict`, `Get-EvdMdmEnrollments`, `Get-EvdJoinDiagnostics`, `Save-EvdJoinFiles` | Read-only `dsregcmd /status` and `w32tm /query /status` every run; `nltest /dsgetdc`, `nltest /sc_query`, `gpresult /r /scope:computer` and Group Policy errors on domain-joined PCs; MDM enrollments and AAD / device registration / MDM log errors when joined or enrolled; commands have a time limit |
| 8. AI diagnostic report | `Write-EvdUnifiedAiDiagnosticReport`, `Show-EvdRunSummary` | `[QUICK FACTS]`, `[AI_INSTRUCTIONS]` and SECTION 0-18 (SECTION 19 in the Intune edition); returns the scorecard, current suspects, past findings and the SFC verdict, which `Show-EvdRunSummary` prints at the end of the run |
| 9. Packaging | `Compress-EvdDiagnosticBundle`, `Confirm-EvdExportSpace` | `Compress-Archive`, then .NET `ZipFile`, then `tar.exe` for bundles over about 1.8 GB; free-space check and the `CONTINUE` confirmation |

### Main entry

1. Session guards and the transcript (`logs\`, unless `/NoLog`).
2. Banner, PowerShell version check (5.1 or later), administrator check, free-memory check.
3. Edition advisory, then the lookback, detail and export prompts.
4. For Mode 1, the free-space check (`Confirm-EvdExportSpace`).
5. `Start-ToolkitActivity` with 11 steps (Mode 1), 9 (Mode 2) or 7 (Mode 3), plus one when the local AI step runs (modes 1 and 2, not with `/SkipLocalAi`), plus 10 (9 with `/SkipIntuneNetwork`) when the Intune edition runs its audit (modes 1 and 2, not with `/SkipIntune`).
6. Triage, the device join checks (`Get-EvdJoinDiagnostics`, every mode), then the exports for the chosen mode; Mode 1 and 2 end with the health scorecard in the console.
7. `finally`: a run stopped by Ctrl+C prints `[CANCELLED]` and exits with 1; then the transcript stops, the guards are restored and the session is replayed.
7. `finally`: stop the activity indicator, stop the transcript, restore the session
   guards and replay the output, then wait for ENTER or ESC.

## The AI report

`AI_Noteworthy_Events_Report.txt` is UTF-8 without a byte order mark.

| Part | Content | Time filter tag |
| --- | --- | --- |
| `[READ FIRST]` | Computed tool verdict (`NOTHING URGENT` or n current findings), areas to check, SFC / DISM status, report size and 10 rules for the AI; the same 5-point checklist and `END OF REPORT` close the report | |
| `[QUICK FACTS]` | Windows version and build, last feature and quality update, update problems, uptime and power settings, changes linked to new problems, top 3 suspects | |
| `[AI_INSTRUCTIONS]` | Rules for the assistant: start from the symptom date and the changes in the 7 days before it, current or historical (recency labels, resolved by a later update / driver / program change, and the repair gate for SFC, DISM, CHKDSK and resets), evidence and confidence rules, sources, triage order, output format, safety and rollback, section map, files to ask for | |
| SECTION 0 | Scorecard (12 areas), current suspects and past findings | Whole window |
| SECTION 1 | System context: model, SKU, BIOS, CPU and clock sample, power plan, Fast Startup, RAM, disks, GPU, BitLocker, pending restart, services | NO |
| SECTION 2 | Event counts, severity, filtered noise | Whole window |
| SECTION 3 | Top error providers | Whole window |
| SECTION 4 | Deduplicated event signatures, each with a `Recency:` line (`Get-EvdRecency`); QUIET and HISTORICAL ones also get `AfterLastSeen:`, the updates, drivers and programs recorded after they stopped (`Get-EvdChangeList`, `Get-EvdChangesAfter`) | YES |
| SECTION 5 | Event timeline, newest first | YES |
| SECTION 6 | Storage and SMART counters | NO |
| SECTION 7 | Devices in error | NO |
| SECTION 8 | Crash dump list | YES |
| SECTION 9 | WinRE and Secure Boot 2023 | NO |
| SECTION 10 | Reliability Monitor | YES |
| SECTION 11 | Update and change timeline: 11-A Windows versions, 11-B updates, 11-C failed installs, 11-D driver installs, 11-E change correlation | HYBRID |
| SECTION 12 | SFC verdict and the newest SFC runs (`Get-EvdSfcRuns`), then CBS `[SR]` and dism.log Error-level lines without routine verify and provider-load lines, with a `Highlights Recency:` line per log (`Get-EvdLogLineTimes`, `Get-EvdRecency`) and Repaired / Cannot repair counts | YES |
| SECTION 13 | Driver store | NO |
| SECTION 14 | In-use driver versions | NO |
| SECTION 15 | Installed programs | HYBRID |
| SECTION 16 | `.evtx` manifest and collection notes | |
| SECTION 18 | Local AI stack: GPU bugchecks (0x116, 0x117, 0x141, 0x142) and Display / nvlddmkm / DxgKrnl events from the rated list, then the status table, NVRM / Xid / out-of-memory lines and key facts of the NVIDIA, WSL and Docker snapshots (`Get-EvdLocalAiReportLines`) | HYBRID |
| SECTION 17 | Device join, Entra ID, domain and MDM (`Get-EvdJoinDiagnostics`): join type, verdict, domain controller and secure channel, MDM enrollments, join log errors with recency, verbatim command output | HYBRID |

## CSV columns

All CSV files are UTF-8 and always have a header row, even with no data.

| File | Columns |
| --- | --- |
| `priority_event_triage.csv` (Mode 2: `EventViewer_Triage_<date_time>.csv`) | `Category`, `ImportanceRating`, `ImportanceScore`, `ImportanceTier`, `TimeCreated`, `LogName`, `EventId`, `ProviderName`, `Level`, `RecordId`, `Message` |
| `top_error_providers.csv` | `LogName`, `ProviderName`, `CriticalErrorCount` |
| `evtx\evtx_export_manifest.csv` | `Channel`, `Enabled`, `ExportExitCode`, `ArchiveExitCode`, `SizeMB`, `Status` |
| `companion\update_history.csv` | `DateText`, `Kind`, `KB`, `Build`, `Operation`, `Result`, `HResult`, `Source`, `Title` |
| `companion\feature_update_history.csv` | `DateText`, `Kind`, `FromVersion`, `FromBuild`, `ToVersion`, `ToBuild`, `ProductName` |
| `companion\driver_install_history.csv` | `DateText`, `Driver`, `Version`, `Provider`, `Device`, `Status`, `Succeeded` |
| `companion\storage_reliability_counters.csv` | `DeviceId`, `FriendlyName`, `MediaType`, `BusType`, `HealthStatus`, `OperationalStatus`, `SizeGB`, `CounterStatus`, `Temperature`, `TemperatureMax`, `Wear`, `PowerOnHours`, `ReadErrorsTotal`, `ReadErrorsUncorrected`, `WriteErrorsTotal`, `WriteErrorsUncorrected`, `ReadLatencyMax`, `WriteLatencyMax`, `FlushLatencyMax`, `StartStopCycleCount`, `LoadUnloadCycleCount` |
| `companion\reliability_records.csv` | `TimeGenerated`, `SourceName`, `ProductName`, `EventId`, `Message` |
| `companion\pnp_device_errors.csv` | `Status`, `Class`, `FriendlyName`, `InstanceId`, `ProblemCode`, `Present` |
| `companion\crash_dump_inventory.csv` | `DumpType`, `Name`, `FullPath`, `SizeMB`, `CreationTime`, `LastWriteTime` |
| `companion\secure_boot_servicing.csv` | `UEFISecureBootEnabled`, `UEFICA2023Status`, `WindowsUEFICA2023Capable`, `UEFICA2023Error`, `UEFICA2023ErrorEvent`, `Verdict`, `Summary` |
| `companion\driver_store.csv` | `PublishedName`, `OriginalName`, `Provider`, `Class`, `Version`, `Signer` |
| `companion\hardware_signed_drivers.csv` | `Class`, `DeviceName`, `Manufacturer`, `Provider`, `Version`, `DriverDate`, `InfName`, `IsSigned`, `Signer` |
| `companion\installed_programs.csv` | `Name`, `Version`, `Publisher`, `InstallDate` |

`update_history.csv` `Kind` values: `FeatureUpdate`, `Quality`, `QualityPreview`,
`ServicingStack`, `DotNet`, `Driver`, `Defender`, `MSRT` (Malicious Software Removal
Tool), `Edge`, `MicrosoftProduct`, `Other`. `Source` is `WindowsUpdate`, `HotFix` or
`ServicingLog`.

## Environment variables read by the payload

| Variable | Set by | Meaning |
| --- | --- | --- |
| `EVD_VERSION`, `EVD_EDITION` | adapter | Version and edition label |
| `EVD_NONINTERACTIVE` | `/NonInteractive` | No prompts; defaults used |
| `EVD_ALL_TIME` | `/AllTime` | Lookback prompt defaults to all history |
| `EVD_DETAIL_LEVEL` | `/Level1`-`/Level3` | Detail prompt default |
| `EVD_NO_LOG` | `/NoLog` | No transcript |
| `EVD_ALLOW_SCROLL` | `/AllowScroll` | Keep normal scrollback |
| `TOOLKIT_CONFIRM` | you | Set to `CONTINUE` to pre-approve the low-space full export in a `/NonInteractive` run |
