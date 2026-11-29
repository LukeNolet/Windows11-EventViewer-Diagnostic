# Windows 11 Event Viewer Diagnostic

![OS](https://img.shields.io/badge/OS-Windows%2011%2023H2%20%7C%2024H2%20%7C%2025H2-0078D4?logo=windows)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20StrictMode%202.0-5391FE?logo=powershell)
![Encoding](https://img.shields.io/badge/Encoding-ASCII%20CRLF-2EA44F)
![Release](https://img.shields.io/badge/Release-v1.2.0-blue)

A standalone, pure-ASCII Windows Command Script (`.cmd`) powered by Windows PowerShell 5.1 (`Set-StrictMode -Version 2.0`) and `Get-WinEvent` for rapid endpoint crash triage, unexpected reboot analysis, storage health auditing, application fault inspection, and Trusted Platform Module (TPM) / Secure Boot event telemetry.

---

## Key Capabilities

* **Prompted User Account Control (UAC) Elevation:** Checks `net session` and prompts `[Y/N]` (60-second timeout defaulting to `No`) before requesting 64-bit Administrator privileges via `%WINDIR%\Sysnative`.
* **Bounded Interactive Prompts:** Lookback window (`24h`, `72h`, `168h`, `720h`) and optional Comma-Separated Values (CSV) export default cleanly after 30 seconds so unattended sessions never hang.
* **High-Speed Indexed Log Queries (`Get-WinEvent -FilterHashtable`):** Uses kernel-side hashtable filtering rather than deprecated `Get-EventLog` or `WMIC ntevent` calls.
* **Six-Stage Triage Pipeline:** Audits `EventLog` service health and system uptime, Kernel-Power (`41`) / BugCheck (`1001`) / Dirty Shutdown (`6008`) / WHEA hardware errors, disk/NTFS/NVMe storage faults, Windows Error Reporting (`1000`/`1001`/`1002`), Windows Update / `TPM-WMI` (`1795`/`1796`/`1801`/`1808`), and top recurring error providers.

---

## Quick Start

1. Copy `scripts\Invoke-EventViewerDiagnostics.cmd` to a local folder or removable Universal Serial Bus (USB) drive.
2. Run `Invoke-EventViewerDiagnostics.cmd` and press `Y` at the `[Y/N]` UAC prompt.
3. Choose a lookback window (`1` = 24h, `2` = 72h, `3` = 7d, `4` = 30d) and optionally press `Y` to export a timestamped `EventViewer_Triage_<YYYYMMDD_HHMMSS>.csv` file beside the script.

---

## Diagnostic Pipeline & Prompts

| Stage / Prompt | Target Logs & Providers | Timeout / Default | Behavior |
| :--- | :--- | :--- | :--- |
| **Stage 0: UAC Elevation** | `net session`, `%WINDIR%\Sysnative` | `60s` / `No` | Aborts cleanly (`exit 1`) if declined or timed out. |
| **Prompt 1: Lookback Window** | `24h`, `72h`, `168h`, `720h` | `30s` / `24h` | Sets `$since = (Get-Date).AddHours(-$hours)`. |
| **Prompt 2: CSV Export** | `EventViewer_Triage_*.csv` | `30s` / `No` | Writes UTF-8 CSV beside `%SCRIPT_DIR%` when `Y` is selected. |
| **Check 1/6: Service & Uptime** | `EventLog` service, `Win32_OperatingSystem` | Automatic | Blocks (`exit 2`) if `EventLog` is stopped; prints OS build and uptime. |
| **Check 2/6: Power & Crashes** | `System` IDs `41`, `1001`, `6008`, `WHEA-Logger` | Automatic | Surfaces unexpected power loss, Blue Screen of Death (BSOD) stop codes, and hardware faults. |
| **Check 3/6: Storage Health** | `disk`, `ntfs`, `stornvme`, `storahci`, `volmgr`, `partmgr` | Automatic | Filters Critical/Error/Warning storage events. |
| **Check 4/6: App Faults** | `Application` IDs `1000`, `1001`, `1002` | Automatic | Lists faulting executables, modules, and application hangs. |
| **Check 5/6: Servicing & TPM** | `WindowsUpdateClient`, `Microsoft-Windows-TPM-WMI` | Automatic | Reports update failures and Secure Boot / TPM firmware events. |
| **Check 6/6: Top Providers** | `System` & `Application` Levels `1, 2` | Automatic | Groups and ranks top 5 Critical/Error providers by frequency. |

---

## Execution Flow

```mermaid
flowchart TD
    A["Launch Invoke-EventViewerDiagnostics.cmd"] --> B{"Is Admin?<br/>(net session)"}
    B -- "No" --> C["Prompt: Elevate via UAC? [Y/N]<br/>(60s timeout, default No)"]
    C -- "N / Timeout" --> Z1["Abort Cleanly (Exit 1)"]
    C -- "Y" --> D["Relaunch 64-bit Elevated<br/>(%WINDIR%\Sysnative)"]
    B -- "Yes" --> E["Select Lookback Window (24h-720h)<br/>& Optional CSV Export (30s timeout)"]
    D --> E
    E --> F["Check 1/6: Verify EventLog Service & Uptime"]
    F -- "Stopped" --> Z2["Blocked (Exit 2)"]
    F -- "Running" --> G["Checks 2/6 - 5/6: Crash/Power, Storage,<br/>App Faults, Windows Update & TPM-WMI"]
    G --> H["Check 6/6: Group & Rank Top Error Providers"]
    H --> I{"CSV Export = Y?"}
    I -- "Yes" --> J["Write EventViewer_Triage_YYYYMMDD_HHMMSS.csv"]
    I -- "No" --> K["Display Summary & Pause"]
    J --> K
```

---

## Official Microsoft Learn Documentation References

* [`Get-WinEvent` PowerShell Cmdlet Reference](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.diagnostics/get-winevent)
* [Creating `Get-WinEvent` queries with `FilterHashtable`](https://learn.microsoft.com/en-us/powershell/scripting/samples/creating-get-winevent-queries-with-filterhashtable)
* [Troubleshooting Windows Kernel-Power Event ID 41](https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/event-id-41-restart)
* [Windows Hardware Error Architecture (WHEA) Event Logging](https://learn.microsoft.com/en-us/windows-hardware/drivers/whea/whea-hardware-error-events)
* [Troubleshooting Windows Boot Manager revocation and Secure Boot certificate updates (`TPM-WMI`)](https://learn.microsoft.com/en-us/windows/security/hardware-security/secure-boot/troubleshooting-secure-boot-certificate-updates)
