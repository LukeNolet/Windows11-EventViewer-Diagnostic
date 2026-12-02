# ============================================================================
# Component : EventViewer-Intune
# Version   : 2.15.0
# Requires  : Windows PowerShell 5.1 or PowerShell 7, Set-StrictMode 2.0 safe
# Purpose   : Glue between Event Viewer and the Intune MDM Diagnostic modules
#             (modules/intune/IntuneMdm-*.ps1, embedded verbatim in the Intune
#             edition only): the options, the read-only collection step that calls
#             the guest's Invoke-ImdChecks, the join-state cross-check and the
#             SECTION 19 lines of the AI report. Embedded unchanged into every
#             launcher by tools/sync-components.mjs; without the guest modules
#             every function here returns "not hosted" and the report is unchanged.
# ============================================================================
# ============================================================================
# MODULE 7C: INTUNE / MDM ENROLLMENT AUDIT (INTUNE EDITION, READ-ONLY)
# ============================================================================
$script:EvdIntune = $null
# Step-ImdActivity calls in IntuneMdm-Collection.ps1 for one audit run (phase J, network, is skipped
# with /SkipIntuneNetwork). tests/Test-EventViewerPayload.ps1 checks this number against the module.
$script:EvdIntuneStepCount = 10

function Test-EvdIntuneHosted {
    # True only in the Intune edition: the guest's host entry is embedded in this script.
    return [bool](Get-Command -Name 'Invoke-ImdChecks' -CommandType Function -ErrorAction SilentlyContinue)
}

function Get-EvdIntuneOptions {
    # Switches come from the launcher (/SkipIntune -> EVD_SKIP_INTUNE, /SkipIntuneNetwork ->
    # EVD_INTUNE_SKIP_NETWORK). Hosted = the guest modules are embedded (Intune edition only).
    param(
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$Notes
    )
    $hosted = Test-EvdIntuneHosted
    return [pscustomobject]@{
        Hosted      = $hosted
        Skip        = ((-not $hosted) -or ($env:EVD_SKIP_INTUNE -eq '1'))
        SkipNetwork = ($env:EVD_INTUNE_SKIP_NETWORK -eq '1')
    }
}

function Get-EvdIntuneStepCount {
    # Numbered steps the Intune audit adds to the run (0 when it is off).
    param([Parameter(Mandatory = $true)]$Options)
    if ($Options.Skip) { return 0 }
    return $(if ($Options.SkipNetwork) { $script:EvdIntuneStepCount - 1 } else { $script:EvdIntuneStepCount })
}

function Get-EvdIntuneJoinCrossCheck {
    # Event Viewer and the Intune modules each read dsregcmd /status (Evd Join module, shared
    # Toolkit-Dsregcmd). One line says whether the two reads agree on the join type.
    param(
        [Parameter(Mandatory = $false)]$JoinInfo = $null,
        [Parameter(Mandatory = $false)]$Run = $null
    )
    if ($null -eq $JoinInfo -or $null -eq $Run -or $null -eq (Get-ToolkitSafeProperty -InputObject $Run -PropertyName 'Entra' -DefaultValue $null)) {
        return 'Join cross-check  : not possible (one of the two join reads is missing).'
    }
    $d = Get-ToolkitSafeProperty -InputObject $JoinInfo -PropertyName 'Dsreg' -DefaultValue $null
    if ($null -eq $d -or -not [bool](Get-ToolkitSafeProperty -InputObject $d -PropertyName 'Parsed' -DefaultValue $false)) {
        return 'Join cross-check  : not possible (Event Viewer could not read dsregcmd /status).'
    }
    $a = [bool]$d.AzureAdJoined; $e = [bool]$d.EnterpriseJoined; $dm = [bool]$d.DomainJoined
    $evdType = $(if ($a -and $dm) { 'HybridJoined' } elseif ($a) { 'EntraJoined' } elseif ($e -and $dm) { 'OnPremDrsJoined' } elseif ($dm) { 'DomainJoined' } else { 'Workgroup' })
    $imdType = [string](Get-ToolkitSafeProperty -InputObject $Run.Entra -PropertyName 'JoinType' -DefaultValue 'Unknown')
    if ($imdType -eq 'Unknown') { return 'Join cross-check  : not possible (the Intune audit could not read dsregcmd /status).' }
    if ($evdType -eq $imdType) { return ('Join cross-check  : both reads say ' + $evdType + ' (agree).') }
    return ('Join cross-check  : DIFFERENT. Event Viewer read ' + $evdType + ', the Intune audit read ' + $imdType + '. dsregcmd was run twice a few minutes apart: a join change during the run, or one read failed. Treat the join type as unconfirmed.')
}

function Invoke-EvdIntuneCollection {
    # One block of numbered steps (the guest's own phases). OutDir '' = no files (export mode 2): the
    # report section still gets the summary. Sets $script:EvdIntune; never throws, never ends the run.
    param(
        [Parameter(Mandatory = $true)]$Options,
        [Parameter(Mandatory = $false)][string]$OutDir = '',
        [Parameter(Mandatory = $false)][int]$LookbackHours = 336,
        [switch]$AllTime,
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$Notes
    )
    $script:EvdIntune = $null
    if ($Options.Skip) { return $null }
    try {
        # The guest's script-level settings (its launcher sets them): audit only, never a change.
        $script:ImdToolName = 'Windows 11 Intune MDM Diagnostic (hosted by Event Viewer)'
        $script:ImdToolVersion = '1.2.1'
        $script:ImdWhatIf = $false
        $script:ImdCmdlet = $null
        # The guest numbers its own steps; continue after the host's last one.
        $script:ImdStep = [int]$script:EvdStep
        $days = [math]::Max(1, [int][math]::Ceiling($LookbackHours / 24.0))
        if ($AllTime) { $days = 30 }
        $res = Invoke-ImdChecks -LookbackDays $days -SkipNetwork ([bool]$Options.SkipNetwork)
        $script:EvdStep = [math]::Max([int]$script:EvdStep, [int]$script:ImdStep)
        $run = $res.Run
        $files = @()
        if ($null -ne $run -and -not [string]::IsNullOrWhiteSpace($OutDir)) {
            [void](New-Item -ItemType Directory -Path $OutDir -Force)
            $run.OutputDir = $OutDir
            [void](Write-ImdOutputs -Run $run)
            $files = @($run.Files)
        }
        $script:EvdIntune = [pscustomobject]@{ Ran = ($null -ne $run); Result = [string]$res.Result; ExitCode = [int]$res.ExitCode; Run = $run; Files = $files }
        if ($null -eq $run) {
            Write-Host '  - [WARN] Intune / MDM audit could not run on this PC (see the dependency lines above and the log).' -ForegroundColor Yellow
            if ($null -ne $Notes) { $Notes.Add('Intune / MDM audit did not run: the Intune dependency check failed or the step stopped.') }
        } else {
            Write-Host ('  - [OK]   Intune / MDM audit: ' + [string]$res.Result + $(if ($OutDir) { ' (companion\intune: Summary.txt, FinalReport.html, AI_Report.txt and the CSV / JSON evidence)' } else { '' })) -ForegroundColor $(if ([int]$res.ExitCode -eq 0) { 'Green' } else { 'Yellow' })
        }
        Write-Host ''
        return $script:EvdIntune
    } catch {
        if ($null -ne $Notes) { $Notes.Add('Intune / MDM audit failed: ' + $_.Exception.Message) }
        Write-ToolkitError $_ 'Invoke-EvdIntuneCollection'
        Write-Host '  - [WARN] Intune / MDM audit failed; see the log. The rest of the run is not affected.' -ForegroundColor Yellow
        Write-Host ''
        $script:EvdIntune = $null
        return $null
    }
}

function Get-EvdIntuneReportLines {
    # Body of SECTION 19 (the header line is written by the report). Empty when the edition does not
    # host the Intune modules, so the Main and Compat reports are unchanged.
    param([Parameter(Mandatory = $false)]$JoinInfo = $null)
    if (-not (Test-EvdIntuneHosted)) { return @() }
    $out = New-Object System.Collections.Generic.List[string]
    if ($null -eq $script:EvdIntune) {
        $out.Add('Intune / MDM audit: not collected in this run (/SkipIntune, console-only export mode, or the step failed; see SECTION 16 notes).')
        return @($out.ToArray())
    }
    if (-not $script:EvdIntune.Ran) {
        $out.Add('Intune / MDM audit: did not run (its dependency check failed on this PC). Not checked: say "not checked", not "healthy".')
        return @($out.ToArray())
    }
    $run = $script:EvdIntune.Run
    $out.Add('Overall status    : ' + $script:EvdIntune.Result + ' (read-only audit; exit code ' + $script:EvdIntune.ExitCode + ')')
    $out.Add((Get-EvdIntuneJoinCrossCheck -JoinInfo $JoinInfo -Run $run))
    $out.Add('Files             : companion\intune\Summary.txt, FinalReport.html, AI_Report.txt (the Intune tool''s own sanitized report), Findings.json and the CSV evidence files (export mode 1 only).')
    $out.Add('')
    foreach ($l in @((Format-ImdSummaryText -Run $run) -split "`r?`n")) {
        if ($l -match '^(Output|Started)\s+:') { continue }
        if ($l -match '^Mode\s+:') { continue }
        $out.Add($l)
    }
    return @($out.ToArray())
}

function Get-EvdIntuneInstructionText {
    # Rule 13 of the AI report instructions; empty when the edition does not host the Intune modules.
    if (-not (Test-EvdIntuneHosted)) { return '' }
    $t = @'

13. INTUNE / MDM ENROLLMENT (SECTION 19, Intune edition only)
   - SECTION 19 is a read-only audit of Microsoft Intune / MDM enrollment, run from
     an elevated administrator session. It answers "is this PC enrolled and
     healthy", never "should it be". A PC with no Entra join, no MDM URL and no
     enrollment is a normal personal or workgroup PC: report it as such. Never
     suggest enrolling, joining or registering it, and never call missing
     enrollment a fault unless the user says the PC is meant to be managed.
   - Use the OVERALL STATUS and the findings list as the tool states them; do not
     promote a finding to a root cause on your own. Findings marked historical,
     not used for repair or old (recency rule 2) are context only.
   - Rows in the coverage table that say partial, skipped or needs-admin /
     needs-user were NOT checked: say "not checked", not "healthy". Entra user
     state (AzureAdPrt, NgcSet) describes this elevated account, not the user who
     reports the problem.
   - If the join cross-check says DIFFERENT, report the join type as unconfirmed
     and ask for dsregcmd /status again before any join, sign-in or policy advice.
   - Fixes belong to the organisation's Intune / Entra administrators. Never
     suggest deleting enrollments, removing the MDM account, dsregcmd /leave,
     resetting the PC or editing the Enrollments registry keys. Repairs exist only
     in the standalone Intune MDM Diagnostic tool (-Mode Repair, typed
     confirmations), not in this report.
   - The tool's own sanitized report is companion\intune\AI_Report.txt; use it for
     the full phase-by-phase detail and its own instructions.
'@
    return ($t -replace "`r?`n", [Environment]::NewLine)
}
