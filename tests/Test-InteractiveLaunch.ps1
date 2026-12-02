# ============================================================================
# tests/Test-InteractiveLaunch.ps1 - double-click launch path, end to end (Windows only)
# The other CI runs pass /NonInteractive /NoWT, which skips the Windows Terminal handoff
# that a real double-click takes. This test puts a stand-in wt.exe where the launcher looks
# for Windows Terminal, so the launcher hands off exactly as on a PC with Terminal
# installed: the stand-in records the command line it was given, then runs the part after
# "--" (cmd.exe /d /c call "<script>" /NoWT ...) the way Terminal would. Each edition is
# copied to a folder with spaces and to a browser-style "name (1).cmd" file first.
# The transcript must show a finished run, no unhandled error, and no failed capture of a
# Write-Host line (the end-of-run replay is built from those records).
# Usage: powershell -NoProfile -File tests\Test-InteractiveLaunch.ps1
# ============================================================================
param([string]$RepoRoot = (Split-Path -Parent $PSScriptRoot))
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$failures = 0
function Assert-True([bool]$Condition, [string]$Message) {
    if ($Condition) { Write-Host ('[ OK ] ' + $Message) -ForegroundColor Green }
    else { $script:failures++; Write-Host ('[FAIL] ' + $Message) -ForegroundColor Red }
}

$work = Join-Path ([System.IO.Path]::GetTempPath()) ('evd launch test ' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Path $work -Force)
$fakeLocal = Join-Path $work 'LocalAppData'
$wtDir = Join-Path $fakeLocal 'Microsoft\WindowsApps'
[void](New-Item -ItemType Directory -Path $wtDir -Force)
$argLog = Join-Path $work 'wt-args.txt'

$src = @'
using System;
using System.Diagnostics;
using System.IO;
public static class FakeWt {
    public static int Main() {
        string cl = Environment.CommandLine;
        File.AppendAllText(Environment.GetEnvironmentVariable("FAKE_WT_LOG"), cl + Environment.NewLine);
        int i = cl.IndexOf(" -- ");
        if (i < 0) { return 9; }
        string rest = cl.Substring(i + 4).Trim();
        string exe; string args;
        if (rest.StartsWith("\"")) { int e = rest.IndexOf('"', 1); exe = rest.Substring(1, e - 1); args = rest.Substring(e + 1).Trim(); }
        else { int s = rest.IndexOf(' '); exe = rest.Substring(0, s); args = rest.Substring(s + 1); }
        ProcessStartInfo psi = new ProcessStartInfo(exe, args);
        psi.UseShellExecute = false;
        psi.RedirectStandardInput = true;
        psi.EnvironmentVariables["WT_SESSION"] = Guid.NewGuid().ToString();
        Process p = Process.Start(psi);
        p.StandardInput.Close();
        p.WaitForExit();
        File.AppendAllText(Environment.GetEnvironmentVariable("FAKE_WT_LOG"), "EXIT " + p.ExitCode + Environment.NewLine);
        return 0;
    }
}
'@
Add-Type -TypeDefinition $src -OutputAssembly (Join-Path $wtDir 'wt.exe') -OutputType ConsoleApplication

foreach ($edition in @('Invoke-EventViewerDiagnostics.cmd', 'Invoke-EventViewerDiagnostics-Compat.cmd', 'Invoke-EventViewerDiagnostics-Intune.cmd')) {
    $base = [System.IO.Path]::GetFileNameWithoutExtension($edition)
    $dir = Join-Path $work ('run ' + $base)
    [void](New-Item -ItemType Directory -Path $dir -Force)
    $target = Join-Path $dir ($base + ' (1).cmd')
    Copy-Item -LiteralPath (Join-Path $RepoRoot $edition) -Destination $target
    if (Test-Path -LiteralPath $argLog) { Remove-Item -LiteralPath $argLog -Force }

    $env:FAKE_WT_LOG = $argLog
    $env:LOCALAPPDATA = $fakeLocal
    Remove-Item Env:\WT_SESSION -ErrorAction SilentlyContinue
    $outFile = Join-Path $work ($base + '.out.txt')
    $p = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList ('/d /c ""' + $target + '" /Level1 < nul > "' + $outFile + '" 2>&1"') -Wait -PassThru -NoNewWindow
    $deadline = (Get-Date).AddMinutes(10)
    while (-not ((Test-Path -LiteralPath $argLog) -and ((Get-Content -LiteralPath $argLog -Raw) -match 'EXIT ')) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 2 }
    $outer = $(if (Test-Path -LiteralPath $outFile) { Get-Content -LiteralPath $outFile -Raw } else { '' })
    $wtLog = $(if (Test-Path -LiteralPath $argLog) { Get-Content -LiteralPath $argLog -Raw } else { '' })
    Write-Host ('---- ' + $edition + ': launcher output ----'); Write-Host $outer
    Write-Host ('---- ' + $edition + ': Windows Terminal stand-in ----'); Write-Host $wtLog
    Assert-True ($wtLog -match ' -- ') ($edition + ': launcher handed off to Windows Terminal')
    Assert-True ($wtLog -match 'EXIT 0') ($edition + ': the run inside Windows Terminal exited with code 0')
    $transcripts = @(Get-ChildItem -LiteralPath (Join-Path $dir 'logs') -Filter '*_Transcript_*.log' -ErrorAction SilentlyContinue)
    Assert-True ($transcripts.Count -gt 0) ($edition + ': session transcript written')
    if ($transcripts.Count -gt 0) {
        $t = Get-Content -LiteralPath $transcripts[0].FullName -Raw
        Write-Host ('---- ' + $edition + ': transcript ----'); Write-Host $t
        Assert-True ($t -match 'Diagnostic run complete\.') ($edition + ': run completed inside Windows Terminal')
        Assert-True ($t -notmatch 'Unhandled diagnostic error') ($edition + ': no unhandled error')
        $capErr = ([regex]::Matches($t, 'TerminatingError\(Add-ToolkitCaptureRecord\)')).Count
        Assert-True ($capErr -eq 0) ($edition + ': no-scroll capture recorded every line (capture errors: ' + $capErr + ')')
    }
}
if ($failures) { Write-Host ('Test-InteractiveLaunch: ' + $failures + ' failure(s)') -ForegroundColor Red; exit 1 }
Write-Host 'Test-InteractiveLaunch: all checks passed' -ForegroundColor Green
