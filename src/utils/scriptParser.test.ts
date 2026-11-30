import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { analyzeScript, normalizeToCrlf, searchScriptLines } from './scriptParser';

const FORBIDDEN_APIS = [
  'wmic.exe',
  'Get-EventLog',
  'Get-WmiObject',
  'net session',
  'mshta.exe',
  'vbscript',
  'ForEach-Object -Parallel',
  'Start-ThreadJob',
  '$PSVersionTable.PSEdition',
  '/getrecoverysettings',
];

function assertSharedMicrosoftLearnCompliance(raw: string, label: string) {
  const analysis = analyzeScript(raw);
  assert.equal(analysis.version, '2.4.0', `${label}: expected v2.4.0`);
  assert.equal(analysis.isPureAscii, true, `${label}: must be pure 7-bit ASCII`);
  assert.equal(analysis.hasStrictCrlf, true, `${label}: must use strict CRLF`);
  assert.ok(analysis.markerLine > 100, `${label}: marker line must follow CMD bootstrap`);
  assert.ok(analysis.maxCmdLineLength < 1000, `${label}: CMD line length must stay far below 8191`);
  assert.equal(analysis.functionNames.length, 31, `${label}: expected 31 PowerShell functions`);
  assert.equal(analysis.sections.length, 10, `${label}: expected 10 sections (CMD + 8 modules + Main)`);

  assert.ok(raw.includes('function Invoke-NativeCommand'), `${label}: must use Invoke-NativeCommand for PS 5.x stderr safety`);
  assert.ok(raw.includes('function Get-DetailedSystemProfile'), `${label}: must collect detailed hardware/disk/GPU/service profile`);
  assert.ok(raw.includes('function Write-UnifiedAiDiagnosticReport'), `${label}: must emit unified 14-section AI diagnostic report`);
  assert.ok(raw.includes('SECTION 13:'), `${label}: AI report must include SECTION 0 through SECTION 13`);
  assert.ok(raw.includes('AI_Noteworthy_Events_Report'), `${label}: must generate AI_Noteworthy_Events_Report sidecar`);
  assert.ok(raw.includes('winre_status.txt'), `${label}: must export WinRE /info status only`);
  assert.ok(raw.includes('& $choiceExe') && raw.includes('| Out-Host'), `${label}: Read-TimedChoice must pipe choice.exe to Out-Host`);
  assert.ok(!raw.includes('.ps1'), `${label}: must never create temporary .ps1 files`);
  assert.ok(raw.includes('Get-WinEvent -ListLog $LogName'), `${label}: must use log-scoped -ListLog ProviderNames`);
  assert.ok(!raw.includes('Get-WinEvent -ListProvider *'), `${label}: must not use unscoped -ListProvider *`);
  assert.ok(raw.includes('-w new new-tab'), `${label}: must launch elevated Windows Terminal via -w new`);
  assert.ok(!raw.includes('-w 0 new-tab'), `${label}: must not target existing window (-w 0)`);
  assert.ok(raw.includes('RegistryFallback'), `${label}: must include Registry OS fallback`);
  assert.ok(raw.includes('LogsAndProvidersDontOverlap'), `${label}: must include per-provider Get-WinEvent fallback`);
  assert.ok(raw.includes('Win32_DiskDrive'), `${label}: must include Win32_DiskDrive fallback`);
  assert.ok(raw.includes('Win32_PnPEntity'), `${label}: must include Win32_PnPEntity fallback`);
  assert.ok(raw.includes('Win32_QuickFixEngineering'), `${label}: must include Win32_QuickFixEngineering fallback`);
  assert.ok(raw.includes('CmdletizationQuery_NotFound'), `${label}: must check culture-invariant PnP not-found error`);
  assert.ok(raw.includes('UEFICA2023Status') && raw.includes('NotStarted') && raw.includes('PendingReboot'), `${label}: must check official Microsoft Learn Secure Boot 2023 status values`);
  assert.ok(raw.includes('/NoScroll') && raw.includes('[?1049h'), `${label}: must wire /NoScroll to alternate screen buffer`);
  assert.ok(raw.includes('/AllTime') && raw.includes('/Level3'), `${label}: must support /AllTime and /Level1-3 CLI switches`);

  for (const forbidden of FORBIDDEN_APIS) {
    assert.ok(
      !raw.toLowerCase().includes(forbidden.toLowerCase()),
      `${label}: forbidden deprecated/PS7/security-risk token found: ${forbidden}`
    );
  }
}

test('analyzes Main 25H2+ standalone script (Invoke-EventViewerDiagnostics.cmd)', () => {
  const raw = readFileSync(resolve(process.cwd(), 'scripts/Invoke-EventViewerDiagnostics.cmd'), 'utf8');
  assertSharedMicrosoftLearnCompliance(raw, 'Main-25H2Plus');
  assert.ok(raw.includes('System32\\tar.exe'), 'Main 25H2+ script must support inbox tar.exe for >2 GB ZIPs');
  assert.ok(raw.includes('26200'), 'Main 25H2+ script must enforce Build 26200+ tier check');
});

test('analyzes Compat 24H2 & Older standalone script (Invoke-EventViewerDiagnostics-Compat.cmd)', () => {
  const raw = readFileSync(resolve(process.cwd(), 'scripts/Invoke-EventViewerDiagnostics-Compat.cmd'), 'utf8');
  assertSharedMicrosoftLearnCompliance(raw, 'Compat-24H2AndOlder');
  assert.ok(raw.includes('ZipFile]::CreateFromDirectory'), 'Compat script must include .NET ZipFile fallback for PS 5.0 / Server 2016');
  assert.ok(raw.includes('ServerLevels'), 'Compat script must detect Windows Server Core');
  assert.ok(raw.includes('InstallationType'), 'Compat script must check InstallationType for Server Core');
});

test('normalizeToCrlf converts LF to strict CRLF', () => {
  const result = normalizeToCrlf('@echo off\necho ok');
  assert.equal(result, '@echo off\r\necho ok\r\n');
  assert.equal(analyzeScript(result).hasStrictCrlf, true);
});

test('searchScriptLines performs case-insensitive line search with offsets', () => {
  const lines = ['Set-StrictMode -Version 2.0', 'wevtutil epl System', 'Compress-Archive'];
  assert.deepEqual(searchScriptLines(lines, 'WEVTUTIL', 100), [101]);
  assert.deepEqual(searchScriptLines(lines, '', 1), []);
});
