# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.0] - 2026-11-29

### Added
- Prompted User Account Control (UAC) elevation (`[Y/N]`, 60-second timeout defaulting to `No`) instead of silent auto-elevation.
- `Microsoft-Windows-TPM-WMI` telemetry inspection, top recurring provider ranking, and timestamped UTF-8 CSV export.
- `README.md` with Shields.io badges, architecture/timeout tables, Mermaid flowchart, and Microsoft Learn references.

### Changed
- Enforced `Set-StrictMode -Version 2.0` across all embedded PowerShell 5.1 blocks.

## [1.1.0] - 2026-11-28

### Added
- Configurable lookback windows (`24h`, `72h`, `168h`, `720h`) and storage (`disk`, `ntfs`, `stornvme`) plus Windows Error Reporting (`1000`, `1001`, `1002`) triage.

## [1.0.0] - 2026-11-28

### Added
- Initial release of `scripts/Invoke-EventViewerDiagnostics.cmd` with Kernel-Power (`41`), BugCheck (`1001`), and Dirty Shutdown (`6008`) triage.
