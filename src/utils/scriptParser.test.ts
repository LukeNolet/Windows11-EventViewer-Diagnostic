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
];

function assertSharedMicrosoftLearnCompliance(raw: string, label: string) {
  const analysis = analyzeScript(raw);
  assert.equal(analysis.version, '2.1.0', `${label}: expected v2.1.0`);
  assert.equal(analysis.isPureAscii, true, `${label}: must be pure 7-bit ASCII`);
  assert.equal(analysis.hasStrictCrlf, true, `${label}: must use strict CRLF`);
  assert.ok(analysis.markerLine > 100, `${label}: marker line must follow CMD bootstrap`);
  assert.ok(analysis.maxCmdLineLength < 1000, `${label}: CMD line length must stay far below 8191`);
  assert.equal(analysis.functionNames.length, 23, `${label}: expected 23 PowerShell functions`);
  assert.equal(analysis.sections.length, 9, `${label}: expected 9 sections`);

  assert.ok(raw.includes('function Invoke-NativeCommand'), `${label}: must use Invoke-NativeCommand for PS 5.x stderr safety`);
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

  for (const forbidden of FORBIDDEN_APIS) {
    assert.ok(
      !raw.toLowerCase().includes(forbidden.toLowerCase()),
      `${label}: forbidden deprecated/PS7 API found: ${forbidden}`
    );
  }
}

test('analyzes Main 25H2+ standalone script (Invoke-EventViewerDiagnostics.cmd)', () => {
  const raw = readFileSync(resolve(process.cwd(), 'scripts/Invoke-EventViewerDiagnostics.cmd'), 'utf8');
  assertSharedMicrosoftLearnCompliance(raw, 'Main-25H2Plus');
  assert.ok(raw.includes('/getrecoverysettings'), 'Main 25H2+ script must capture Quick Machine Recovery settings');
  assert.ok(raw.includes('UEFICA2023Status'), 'Main 25H2+ script must inspect Secure Boot 2023 CA servicing');
  assert.ok(raw.includes('System32\\tar.exe'), 'Main 25H2+ script must support inbox tar.exe for >2 GB ZIPs');
  assert.ok(raw.includes('26200'), 'Main 25H2+ script must enforce Build 26200+ tier check');
});

test('analyzes Compat 24H2 & Older standalone script (Invoke-EventViewerDiagnostics-Compat.cmd)', () => {
  const raw = readFileSync(resolve(process.cwd(), 'scripts/Invoke-EventViewerDiagnostics-Compat.cmd'), 'utf8');
  assertSharedMicrosoftLearnCompliance(raw, 'Compat-24H2AndOlder');
  assert.ok(raw.includes('ZipFile]::CreateFromDirectory'), 'Compat script must include .NET ZipFile fallback for PS 5.0');
  assert.ok(raw.includes('ServerLevels'), 'Compat script must detect Windows Server Core');
  assert.ok(!raw.includes('/getrecoverysettings'), 'Compat script must not invoke 25H2-only QMR switch');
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
