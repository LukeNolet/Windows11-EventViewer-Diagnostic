import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const PACKAGE_VERSION = JSON.parse(readFileSync(resolve(process.cwd(), 'package.json'), 'utf8')).version as string;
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
  assert.equal(analysis.version, PACKAGE_VERSION, `${label}: launcher version must match package.json (${PACKAGE_VERSION})`);
  assert.equal(analysis.isPureAscii, true, `${label}: must be pure 7-bit ASCII`);
  assert.equal(analysis.hasStrictCrlf, true, `${label}: must use strict CRLF`);
  assert.ok(analysis.markerLine > 100, `${label}: marker line must follow CMD bootstrap`);
  assert.ok(analysis.maxCmdLineLength < 1000, `${label}: CMD line length must stay far below 8191`);
  assert.equal(new Set(analysis.functionNames).size, analysis.functionNames.length, `${label}: every PowerShell function name must be unique`);
  assert.equal(analysis.sections.length, 12, `${label}: expected 12 sections (CMD + shared components + 9 modules + Main)`);
  assert.deepEqual(analysis.sections.map((s) => s.id), ['cmd-bootstrap', 'shared-components', 'module-1', 'module-2', 'module-3', 'module-4', 'module-5', 'module-6', 'module-7', 'module-8', 'module-9', 'main-entrypoint'], `${label}: sections must be in order`);

  const psPayload = raw.slice(raw.indexOf('#===PS1_START==='));

  assert.ok(raw.includes('function Invoke-ToolkitNativeCommand'), `${label}: must use the shared Invoke-ToolkitNativeCommand for PS 5.x stderr safety`);
  assert.ok(!psPayload.includes('2>$null'), `${label}: PowerShell payload must route native tools via Invoke-ToolkitNativeCommand, never raw 2>$null`);
  assert.ok(raw.includes('function Get-EvdDetailedSystemProfile'), `${label}: must collect detailed hardware/disk/GPU/BitLocker/service profile`);
  assert.ok(raw.includes('SystemSKUNumber') && raw.includes('function Get-ToolkitBitLockerState') && raw.includes('function Format-EvdBitLockerSummary'), `${label}: must capture SystemSKU and BitLocker status (language-independent shared component, not manage-bde text)`);
  assert.ok(!psPayload.includes('manage-bde.exe'), `${label}: BitLocker status must not parse translated manage-bde output`);
  assert.ok(raw.includes('function Write-EvdUnifiedAiDiagnosticReport'), `${label}: must emit the 17-section AI diagnostic report`);
  assert.ok(raw.includes('[AI_INSTRUCTIONS]'), `${label}: AI report must include the [AI_INSTRUCTIONS] contract`);
  assert.ok(raw.includes('SECTION 16:'), `${label}: AI report must include SECTION 0 through SECTION 16`);
  assert.ok(raw.includes('TIME-FILTERABLE: YES') && raw.includes('TIME-FILTERABLE: HYBRID') && raw.includes('TIME-FILTERABLE: NO'), `${label}: AI report must tag sections for time-window filtering`);
  assert.ok(raw.includes('AI_Noteworthy_Events_Report'), `${label}: must generate AI_Noteworthy_Events_Report sidecar`);
  assert.ok(raw.includes('UTF8Encoding($false)'), `${label}: AI report must write UTF-8 No-BOM`);
  assert.ok(raw.includes('GetDirectoryName($zipPath)') && !psPayload.includes('Split-Path -Parent'), `${label}: must use wildcard-safe Path.GetDirectoryName instead of Split-Path -Parent`);
  assert.ok(raw.includes('update_history.csv') && raw.includes('feature_update_history.csv') && raw.includes('driver_install_history.csv') && raw.includes('driver_store.csv') && raw.includes('hardware_signed_drivers.csv') && raw.includes('installed_programs.csv'), `${label}: must export the update, driver and program inventory companion CSVs`);
  assert.ok(raw.includes('Get-ToolkitUpdateTimeline -Since $Since -AllTime:$script:CurrentAllTime') && raw.includes('function Get-EvdChangeCorrelation') && raw.includes('11-E.'), `${label}: must build the update and change timeline and correlate it with event onsets`);
  assert.ok(raw.includes('[QUICK FACTS]') && raw.includes('START FROM THE SYMPTOM AND WHEN IT STARTED'), `${label}: AI report must lead with quick facts and the symptom-start rule`);
  assert.ok(raw.includes('winre_status.txt'), `${label}: must export WinRE /info status only`);
  assert.ok(!raw.includes('& $choiceExe'), `${label}: Read-EvdTimedChoice must not pipe choice.exe (the prompt stays hidden until a key is pressed)`);
  assert.ok(raw.includes('Start-Process -FilePath $choiceExe') && raw.includes('-NoNewWindow -Wait -PassThru'), `${label}: Read-EvdTimedChoice fallback must run choice.exe on the shared console via Start-Process`);
  assert.ok(raw.includes('# >>> COMPONENT components/shared/Toolkit-ScrollbackReplay.ps1') && raw.includes('# <<< COMPONENT components/shared/Toolkit-ScrollbackReplay.ps1'), `${label}: must embed the shared Toolkit-ScrollbackReplay component`);
  assert.ok(raw.includes('# >>> COMPONENT components/shared/Toolkit-SecureBootStatus.ps1') && raw.includes('Get-ToolkitSecureBootState'), `${label}: must embed and use the shared Toolkit-SecureBootStatus component`);
  assert.ok(raw.includes('Enter-ToolkitAltBuffer') && raw.includes('Exit-ToolkitAltBuffer') && raw.includes('Wait-ToolkitExitKey -PausedFlagPath $env:TOOLKIT_PAUSED_FLAG'), `${label}: must replay the session into scrollback before the exit prompt`);
  assert.ok(!/(Out-File|Set-Content|WriteAllText|New-Item)[^\r\n]*\.ps1/i.test(psPayload), `${label}: must never create temporary .ps1 files`);
  assert.ok(raw.includes(':: >>> LAUNCHER v1') && raw.includes(':: <<< LAUNCHER v1'), `${label}: must carry the shared LAUNCHER v1 block`);
  assert.ok(raw.includes("Join-Path ([Environment]::SystemDirectory) 'cmd.exe'") && raw.includes('-Verb RunAs'), `${label}: UAC elevation must run signed System32 cmd.exe to avoid MOTW warnings`);
  assert.ok(raw.includes("' -- ' + $q + $cmdExe + $q + ' /d /c call '"), `${label}: WT handoff must use -- delimiter and System32 cmd.exe /c call (never Sysnative)`);
  assert.ok(raw.includes("$sp -match '[;\\x5E&|<>\\x25!\\x22]'"), `${label}: WT handoff must refuse semicolons and cmd metacharacters in the script path`);
  assert.ok(raw.includes('S-1-16-12288') && !raw.includes('S-1-5-16-12288'), `${label}: admin fallback must use the High integrity SID S-1-16-12288`);
  assert.ok(raw.includes('ProgramW6432'), `${label}: pwsh lookup must use ProgramW6432`);
  assert.ok(raw.includes('ENABLE_VIRTUAL_TERMINAL_PROCESSING') && raw.includes('STD_OUTPUT_HANDLE'), `${label}: Enter-SessionGuards must enable and restore VT output processing for universal No-Scroll default`);
  assert.ok(raw.includes('# >>> COMPONENT components/shared/Toolkit-Activity.ps1') && raw.includes('Start-ToolkitActivity -Name') && raw.includes('function Enter-EvdStep'), `${label}: must show the shared running indicator instead of a progress bar`);
  const psCode = psPayload.split(/\r?\n/).filter((l) => !l.trim().startsWith('#')).join('\n');
  assert.ok(!psCode.includes('Set-TerminalProgress') && !/\bWrite-Progress\b/.test(psCode), `${label}: must not draw a progress bar`);
  assert.ok(raw.includes('Test-ToolkitFreeMemory -MinimumMB'), `${label}: must warn when free RAM is below the minimum`);
  assert.ok(raw.includes("Read-ToolkitTypedConfirmation -Word 'CONTINUE'"), `${label}: a tight-disk full export must need the standard CONTINUE confirmation`);
  assert.ok(raw.includes('$pr = Get-ToolkitPendingReboot') && !raw.includes("Test-Path -LiteralPath 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Component Based Servicing"), `${label}: pending restart must come from the shared Toolkit-PendingReboot (64-bit registry view)`);
  assert.ok(raw.includes('GetByteCount($aiReportText)'), `${label}: AI report ReportBytes must measure UTF-8 bytes via GetByteCount`);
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

  // Shared components are checked in LukeNolet/Powershell-sub-components- and copied here verbatim,
  // so the token scan covers only this repo's own code (for example Toolkit-MemoryCheck keeps a
  // guarded Get-WmiObject fallback for Windows PowerShell 5.1 when CIM is unavailable).
  const ownCode = raw.replace(/^# >>> COMPONENT [^\r\n]*[\s\S]*?^# <<< COMPONENT [^\r\n]*$/gm, '');
  for (const forbidden of FORBIDDEN_APIS) {
    assert.ok(
      !ownCode.toLowerCase().includes(forbidden.toLowerCase()),
      `${label}: forbidden deprecated/PS7/security-risk token found: ${forbidden}`
    );
  }

  const readOnlyAutoVarAssign = /(?<!\.)\$(?:(?:local|script|private|global):)?(psedition|psversiontable|pshome|psscriptroot|pscommandpath|psculture|psuiculture|pid|host|home|executioncontext|iswindows|islinux|ismacos|iscoreclr|true|false|shellid|error|myinvocation|stacktrace|args|input|matches|psboundparameters|pscmdlet|psitem)\s*(?:\+|-)?=(?!=)/i;
  // "$null = ..." is the normal way to discard output, so it is allowed.
  for (const line of psPayload.split(/\r?\n/)) {
    if (line.trim().startsWith('#')) continue;
    assert.ok(
      !readOnlyAutoVarAssign.test(line),
      `${label}: must not assign to read-only PowerShell automatic variable: ${line.trim()}`
    );
  }
}

test('analyzes Main 25H2+ standalone script (Invoke-EventViewerDiagnostics.cmd)', () => {
  const raw = readFileSync(resolve(process.cwd(), 'Invoke-EventViewerDiagnostics.cmd'), 'utf8');
  assertSharedMicrosoftLearnCompliance(raw, 'Main-25H2Plus');
  assert.ok(raw.includes('System32\\tar.exe'), 'Main 25H2+ script must support inbox tar.exe for >2 GB ZIPs');
  assert.ok(raw.includes('26200'), 'Main 25H2+ script must enforce Build 26200+ tier check');
});

test('analyzes Compat 24H2 & Older standalone script (Invoke-EventViewerDiagnostics-Compat.cmd)', () => {
  const raw = readFileSync(resolve(process.cwd(), 'Invoke-EventViewerDiagnostics-Compat.cmd'), 'utf8');
  assertSharedMicrosoftLearnCompliance(raw, 'Compat-24H2AndOlder');
  assert.ok(raw.includes('ZipFile]::CreateFromDirectory'), 'Compat script must include .NET ZipFile fallback for older .NET / Server 2016');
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
