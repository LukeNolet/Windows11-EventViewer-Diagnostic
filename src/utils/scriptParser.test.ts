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
  assert.equal(analysis.version, '2.5.0', `${label}: expected v2.5.0`);
  assert.equal(analysis.isPureAscii, true, `${label}: must be pure 7-bit ASCII`);
  assert.equal(analysis.hasStrictCrlf, true, `${label}: must use strict CRLF`);
  assert.ok(analysis.markerLine > 100, `${label}: marker line must follow CMD bootstrap`);
  assert.ok(analysis.maxCmdLineLength < 1000, `${label}: CMD line length must stay far below 8191`);
  assert.equal(analysis.functionNames.length, 39, `${label}: expected 39 PowerShell functions (31 tool + Write-ProviderSkip + 7 shared component functions)`);
  assert.equal(analysis.sections.length, 10, `${label}: expected 10 sections (CMD + 8 modules + Main)`);

  const psPayload = raw.slice(raw.indexOf('#===PS1_START==='));

  assert.ok(raw.includes('function Invoke-NativeCommand'), `${label}: must use Invoke-NativeCommand for PS 5.x stderr safety`);
  assert.ok(!psPayload.includes('2>$null'), `${label}: PowerShell payload must route native tools via Invoke-NativeCommand, never raw 2>$null`);
  assert.ok(raw.includes('function Get-DetailedSystemProfile'), `${label}: must collect detailed hardware/disk/GPU/BitLocker/service profile`);
  assert.ok(raw.includes('SystemSKUNumber') && raw.includes('manage-bde.exe'), `${label}: must capture SystemSKU and BitLocker status`);
  assert.ok(raw.includes('function Write-UnifiedAiDiagnosticReport'), `${label}: must emit unified 17-section AI forensic dossier`);
  assert.ok(raw.includes('[AI_INSTRUCTIONS]'), `${label}: AI dossier must include 7-rule [AI_INSTRUCTIONS] contract`);
  assert.ok(raw.includes('SECTION 16:'), `${label}: AI dossier must include SECTION 0 through SECTION 16`);
  assert.ok(raw.includes('TIME-FILTERABLE: YES') && raw.includes('TIME-FILTERABLE: HYBRID') && raw.includes('TIME-FILTERABLE: NO'), `${label}: AI dossier must tag sections for time-window filtering`);
  assert.ok(raw.includes('AI_Noteworthy_Events_Report'), `${label}: must generate AI_Noteworthy_Events_Report sidecar`);
  assert.ok(raw.includes('UTF8Encoding($false)'), `${label}: AI dossier must write UTF-8 No-BOM`);
  assert.ok(raw.includes('GetDirectoryName($zipPath)') && !psPayload.includes('Split-Path -Parent'), `${label}: must use wildcard-safe Path.GetDirectoryName instead of Split-Path -Parent`);
  assert.ok(raw.includes('wua_update_history.csv') && raw.includes('driver_store.csv') && raw.includes('hardware_signed_drivers.csv') && raw.includes('installed_programs.csv'), `${label}: must export all 4 deep inventory companion CSVs`);
  assert.ok(raw.includes('winre_status.txt'), `${label}: must export WinRE /info status only`);
  assert.ok(!raw.includes('& $choiceExe'), `${label}: Read-TimedChoice must not pipe choice.exe (the prompt stays hidden until a key is pressed)`);
  assert.ok(raw.includes('Start-Process -FilePath $choiceExe') && raw.includes('-NoNewWindow -Wait -PassThru'), `${label}: Read-TimedChoice fallback must run choice.exe on the shared console via Start-Process`);
  assert.ok(raw.includes('# >>> COMPONENT Toolkit-ScrollbackReplay') && raw.includes('# <<< COMPONENT Toolkit-ScrollbackReplay'), `${label}: must embed the shared Toolkit-ScrollbackReplay component`);
  assert.ok(raw.includes('# >>> COMPONENT Toolkit-SecureBootStatus') && raw.includes('Get-ToolkitSecureBootState'), `${label}: must embed and use the shared Toolkit-SecureBootStatus component`);
  assert.ok(raw.includes('Enter-ToolkitAltBuffer') && raw.includes('Exit-ToolkitAltBuffer') && raw.includes('Wait-ToolkitExitKey -PausedFlagPath $env:TOOLKIT_PAUSED_FLAG'), `${label}: must replay the session into scrollback before the exit prompt`);
  assert.ok(!raw.includes('.ps1'), `${label}: must never create temporary .ps1 files`);
  assert.ok(raw.includes(':: >>> LAUNCHER v1') && raw.includes(':: <<< LAUNCHER v1'), `${label}: must carry the shared LAUNCHER v1 block`);
  assert.ok(raw.includes("Join-Path ([Environment]::SystemDirectory) 'cmd.exe'") && raw.includes('-Verb RunAs'), `${label}: UAC elevation must run signed System32 cmd.exe to avoid MOTW warnings`);
  assert.ok(raw.includes("' -- ' + $q + $cmdExe + $q + ' /d /c call '"), `${label}: WT handoff must use -- delimiter and System32 cmd.exe /c call (never Sysnative)`);
  assert.ok(raw.includes("$sp -match '[;\\x5E&|<>\\x25!\\x22]'"), `${label}: WT handoff must refuse semicolons and cmd metacharacters in the script path`);
  assert.ok(raw.includes('S-1-16-12288') && !raw.includes('S-1-5-16-12288'), `${label}: admin fallback must use the High integrity SID S-1-16-12288`);
  assert.ok(raw.includes('ProgramW6432'), `${label}: pwsh lookup must use ProgramW6432`);
  assert.ok(raw.includes('ENABLE_VIRTUAL_TERMINAL_PROCESSING') && raw.includes('STD_OUTPUT_HANDLE'), `${label}: Enter-SessionGuards must enable and restore VT output processing for universal No-Scroll default`);
  assert.ok(raw.includes('[BUNDLE 1/4]') && raw.includes('[BUNDLE 2/4]') && raw.includes('[BUNDLE 3/4]') && raw.includes('[BUNDLE 4/4]'), `${label}: Bundle progress steps must be consistently numbered 1/4 through 4/4`);
  assert.ok(raw.includes('GetByteCount($aiReportText)'), `${label}: AI dossier ReportBytes must measure UTF-8 bytes via GetByteCount`);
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
  assert.ok(raw.includes('/AllowScroll') && raw.includes('/NoScroll') && raw.includes('[?1049h'), `${label}: must support universal No-Scroll default with /AllowScroll opt-out`);
  assert.ok(raw.includes('[SHIELD]') && raw.includes('TOOLKIT_PAUSED_FLAG'), `${label}: must display [SHIELD] status banner and use key-flushed ENTER exit pause`);
  assert.ok(raw.includes('TOOL_SWITCHES=AllTime Level1 Level2 Level3'), `${label}: must support /AllTime and /Level1-3 CLI switches`);

  for (const forbidden of FORBIDDEN_APIS) {
    assert.ok(
      !raw.toLowerCase().includes(forbidden.toLowerCase()),
      `${label}: forbidden deprecated/PS7/security-risk token found: ${forbidden}`
    );
  }

  const readOnlyAutoVarAssign = /(?<!\.)\$(?:(?:local|script|private|global):)?(psedition|psversiontable|pshome|psscriptroot|pscommandpath|psculture|psuiculture|pid|host|home|executioncontext|iswindows|islinux|ismacos|iscoreclr|true|false|null|shellid|error|myinvocation|stacktrace|args|input|matches|psboundparameters|pscmdlet|psitem)\s*(?:\+|-)?=(?!=)/i;
  for (const line of psPayload.split(/\r?\n/)) {
    if (line.trim().startsWith('#')) continue;
    assert.ok(
      !readOnlyAutoVarAssign.test(line),
      `${label}: must not assign to read-only PowerShell automatic variable: ${line.trim()}`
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
