# Component : tools/Test-ToolkitSyntax.ps1
# Version   : 1.1.0
# Requires  : PowerShell 7.x or Windows PowerShell 5.1 (any OS; reads files only)
# Purpose   : Static compatibility lint. Parses every tracked .ps1 and the PowerShell payload
#             of every .cmd launcher, and fails on parse errors, on syntax that only
#             PowerShell 7 understands (ternary, &&/||, ??/??=, ?./?[], -Parallel, clean),
#             and on assignments to read-only automatic variables ($PSEdition, $PID, $Host, etc.).
# Usage     : pwsh -NoProfile -File tools/Test-ToolkitSyntax.ps1 [-Root <repo folder>] [-Quiet]
#             powershell.exe -NoProfile -File tools\Test-ToolkitSyntax.ps1 [-Root <repo folder>] [-Quiet]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$Quiet
)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$failures = 0
$checked = 0
$readOnlyAutoVars = @('PSEdition', 'PSVersionTable', 'PID', 'PWD', 'Host', 'Home', 'ShellId', 'IsWindows', 'IsLinux', 'IsMacOS', 'ExecutionContext', 'MyInvocation', 'PSScriptRoot', 'PSCommandPath')
$files = @()
if (Test-Path -LiteralPath (Join-Path $Root '.git')) { $files = @(git -C $Root ls-files '*.ps1' '*.cmd' 2>$null) }
if ($files.Count -eq 0) { $files = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Include *.ps1, *.cmd | ForEach-Object { $_.FullName.Substring($Root.Length + 1) }) }
foreach ($rel in $files) {
    if ($rel -match '^(node_modules|dist)/') { continue }
    $full = Join-Path $Root $rel
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $text = [System.IO.File]::ReadAllText($full, [System.Text.Encoding]::ASCII)
    $offset = 0
    if ($rel -like '*.cmd') {
        $i = $text.IndexOf('#===PS1_START===')
        if ($i -lt 0) { continue }
        $offset = $text.Substring(0, $i).Split("`n").Count
        $text = $text.Substring($i)
    }
    $checked++
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
    foreach ($e in @($errors)) {
        $failures++
        Write-Host ('[FAIL] ' + $rel + ':' + ($e.Extent.StartLineNumber + $offset) + ' parse error: ' + $e.Message) -ForegroundColor Red
    }
    $bad = $ast.FindAll({
        param($n)
        $tn = $n.GetType().Name
        ($tn -eq 'TernaryExpressionAst') -or
        ($tn -eq 'PipelineChainAst') -or
        (($n -is [System.Management.Automation.Language.MemberExpressionAst]) -and $n.PSObject.Properties['NullConditional'] -and $n.NullConditional) -or
        (($n -is [System.Management.Automation.Language.IndexExpressionAst]) -and $n.PSObject.Properties['NullConditional'] -and $n.NullConditional) -or
        (($n -is [System.Management.Automation.Language.BinaryExpressionAst]) -and [string]$n.Operator -eq 'QuestionQuestion') -or
        (($n -is [System.Management.Automation.Language.AssignmentStatementAst]) -and [string]$n.Operator -eq 'QuestionQuestionEquals') -or
        (($n -is [System.Management.Automation.Language.CommandParameterAst]) -and $n.ParameterName -eq 'Parallel') -or
        (($n -is [System.Management.Automation.Language.NamedBlockAst]) -and [string]$n.BlockKind -eq 'Clean')
    }, $true)
    foreach ($n in @($bad)) {
        $failures++
        Write-Host ('[FAIL] ' + $rel + ':' + ($n.Extent.StartLineNumber + $offset) + ' PowerShell 7-only syntax: ' + $n.GetType().Name + ' "' + $n.Extent.Text.Split("`n")[0].Trim() + '"') -ForegroundColor Red
    }
    $badAssign = $ast.FindAll({
        param($n)
        if ($n -is [System.Management.Automation.Language.AssignmentStatementAst]) {
            if ($n.Left -is [System.Management.Automation.Language.VariableExpressionAst]) {
                $vp = $n.Left.VariablePath
                if ($vp.IsUnqualified -and ($readOnlyAutoVars -contains $vp.UserPath)) { return $true }
            }
        }
        return $false
    }, $true)
    foreach ($n in @($badAssign)) {
        $failures++
        Write-Host ('[FAIL] ' + $rel + ':' + ($n.Extent.StartLineNumber + $offset) + ' assigns read-only automatic variable: ' + $n.Left.Extent.Text) -ForegroundColor Red
    }
}
if ($failures -gt 0) { Write-Host ('Test-ToolkitSyntax: ' + $failures + ' problem(s) in ' + $checked + ' file(s)') -ForegroundColor Red; exit 1 }
if (-not $Quiet) { Write-Host ('Test-ToolkitSyntax: ' + $checked + ' file(s) parse cleanly and use only Windows PowerShell 5.1 syntax') -ForegroundColor Green }
else { Write-Output ('PASS: ' + $checked + ' file(s)') }
exit 0
