# Scripts Directory — Modular Architecture Reference

This directory contains the single-file, pure-ASCII CRLF polyglot diagnostic utility [`Invoke-EventViewerDiagnostics.cmd`](Invoke-EventViewerDiagnostics.cmd).

---

## Hard Engineering Constraints

Every revision of `Invoke-EventViewerDiagnostics.cmd` enforces the following rules:

1. **Pure 7-Bit ASCII + CRLF Line Endings:** Zero UTF-8 BOM, zero non-ASCII glyphs, strict `\r\n` line endings (enforced via `.gitattributes`).
2. **In-Memory Polyglot Execution (Zero Temp `.ps1` Files):** The CMD bootstrap locks `PATH` and `CWD` to `System32`/`Sysnative`, reads the script itself after the `#===PS1_START===` marker via `[System.IO.File]::ReadAllLines`, and executes it in memory via `[ScriptBlock]::Create(...)`.
3. **Deterministic Strict Mode:** `Set-StrictMode -Version 2.0` and `$ErrorActionPreference = 'Stop'` across all embedded PowerShell modules, compatible with both Windows PowerShell 5.0 (Windows 10 1507/1511) and 5.1 (Windows 10 1607+, Windows 11, Windows Server 2016–2025).
4. **Zero Deprecated or PS7-Only APIs:** No `wmic.exe`, `Get-EventLog`, `Get-WmiObject`, PowerShell 2.0, `VBScript`/`MSHTA.exe`, `net session`, or PowerShell 7-only syntax (`` `e ``, `ForEach-Object -Parallel`, `Start-ThreadJob`).
5. **Session-Only Guards (Zero Registry / Power-Plan Edits):** All console and power-state adjustments run strictly for the current process/thread and are unconditionally restored in `try/finally`.

---

## Internal Modular Layout (`Invoke-EventViewerDiagnostics.cmd`)

Although distributed as one portable `.cmd` file, the script is organized into distinct logical modules:

### CMD Bootstrap Layer (Lines above `#===PS1_START===`)
* **Stage 0 — Path & Architecture Bootstrap:** Captures `%~f0` and `%~dp0` with `DisableDelayedExpansion` (preventing `!` path corruption), resolves `%SystemRoot%\Sysnative` when launched under 32-bit WOW64, parses `/NonInteractive` and `/NoWT` switches, and locks `PATH` and `CWD` to `System32`.
* **Stage 1 — Service-Independent Admin Check & UAC Prompt:** Uses `fltmc.exe` and `whoami.exe /groups` (`S-1-5-16-12288`) instead of `net session`. Uses flat `goto` control flow to prevent CMD parenthesized `%ERRORLEVEL%` expansion bugs.
* **Stage 2 — Optional Windows Terminal Switch:** Checks `$env:WT_SESSION` and trusted `wt.exe` install paths (`%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe` and `%ProgramFiles%\Windows Terminal\wt.exe`); prompts `[Y/N]` (20s timeout, default `No`) when interactive.
* **Stage 3 — In-Memory Payload Loader:** Reads lines after `#===PS1_START===` without writing temporary files and propagates the PowerShell exit code.

### Embedded PowerShell Modules (Below `#===PS1_START===`)
* **Module 1 — Session-Only Win32 Guards & Terminal Progress:**
  * `Initialize-Win32Interop`, `Enter-SessionGuards`, `Exit-SessionGuards`, `Set-TerminalProgress`
  * Manages `SetThreadExecutionState(0x80000001 -> 0x80000000)`, `SetConsoleMode` (`~0x0040 | 0x0080`), and `OSC 9;4` taskbar progress (`[char]27` / `[char]7`).
* **Module 2 — StrictMode-Safe Helpers, Environment & Timed Prompts:**
  * `Get-SafeProperty`, `Test-IsAdministrator`, `Test-IsInteractiveSession`, `Get-HostEnvironmentInfo`, `Read-TimedChoice`, `Resolve-WritableOutputDir`
  * Detects Client vs. Windows Server vs. Server Core and falls back to `%TEMP%` if `%SCRIPT_DIR%` is read-only.
* **Module 3 — Safe `Get-WinEvent` Query & Formatting Helpers:**
  * `Get-RegisteredProviderLookup`, `Select-RegisteredProviders`, `Invoke-SafeWinEventQuery`, `Get-SafeEventTimestamp`, `Format-EventMessage`, `Add-TriagedEvent`, `Save-TriageCsv`
  * Filters provider lists against locally registered providers, handles `NoMatchingEventsFound`, falls back to `$EventRecord.Properties.Value` when local message DLLs are missing, and always writes CSV headers even when 0 events match.
* **Module 4 — Six-Stage Event Viewer Triage Engine:**
  * `Invoke-EventTriagePipeline`
  * Runs Checks 1/6 through 6/6 and retains complete, deduplicated, untruncated records for CSV export while capping console display output.
* **Module 5 — Portable `.evtx` Exports (`wevtutil`):**
  * `Export-PortableEvtxLogs`
  * Probes channels with `wevtutil gl`, exports with `wevtutil epl /ow:true`, archives localized metadata (`LocaleMetaData\*.MTA`) with `wevtutil al`, and writes `evtx_export_manifest.csv`.
* **Module 6 — Companion System Diagnostics:**
  * `Read-SharedLogTail`, `Export-CompanionDiagnostics`
  * Collects `Get-PhysicalDisk | Get-StorageReliabilityCounter`, `Win32_ReliabilityRecords` (Server/Server Core safe), `Get-PnpDevice -Status Error,Degraded` (with `Win32_PnPEntity` CIM fallback), `Get-HotFix`, crash dump metadata inventory (`Minidump\*.dmp` & `MEMORY.DMP`), and shared-read (`FileShare.ReadWrite`) circular-buffer tails of `CBS.log` (`[SR]`) and `dism.log`.
* **Module 7 — Archive Packaging:**
  * `Compress-DiagnosticBundle`
  * Checks staging files against PowerShell 5.0/5.1's 2 GB `ZipArchive` limit (~1.8 GiB safety threshold), zips via `Compress-Archive -LiteralPath` to preserve `LocaleMetaData` and handle bracketed folder paths, and retains the uncompressed folder on fallback.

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
    ├── crash_dump_inventory.csv
    ├── cbs_sr_tail.txt
    └── dism_log_tail.txt
```

---

## CLI Flags, Environment Variables & Exit Codes

| Flag / Variable | Effect |
| :--- | :--- |
| `/NonInteractive` or `-NonInteractive` (`EVD_NONINTERACTIVE=1`) | Skips UAC GUI relaunch, Windows Terminal prompt, lookback/mode prompts (defaults to 14-day Full ZIP Bundle), and final `pause`. Requires an already-elevated shell. |
| `/NoWT` or `-NoWT` (`EVD_SKIP_WT_PROMPT=1`) | Skips the 20-second Windows Terminal relaunch prompt while keeping interactive triage prompts. |

| Exit Code | Meaning |
| :--- | :--- |
| `0` | Diagnostic run completed (or elevated / Windows Terminal child instance launched successfully). |
| `1` | Missing Administrator privileges, UAC declined/timed out/unavailable, or unhandled runtime error. |
| `2` | Windows Event Log service (`EventLog`) is not running. |
| `99` | Embedded `#===PS1_START===` payload marker could not be located. |
| `9009` | Windows PowerShell executable (`powershell.exe`) was not found under `System32`/`Sysnative`. |
