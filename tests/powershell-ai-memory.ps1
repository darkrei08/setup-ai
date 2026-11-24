#!/usr/bin/env pwsh
# The Windows ai-memory module must plan the CLI and the project-memory skill in a
# dry run, and must never plan `aimem init`/`aimem bootstrap`: those scaffold and
# rehydrate a repository, which stays an operator action.
$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($setup, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Mod-AiMemory'
}, $true))
if ($functions.Count -ne 1) { throw 'Expected exactly one Mod-AiMemory function in setup-ai.ps1.' }

$script:Logs = New-Object System.Collections.ArrayList
function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '', $Summary = $null, $Optional = $false, $Behavior = '')
    [void]$script:Logs.Add("$Level|$Phase|$Event|$Message|$Meta")
}
. ([scriptblock]::Create($functions[0].Extent.Text))

$DryRun = $true
Mod-AiMemory
$joined = $script:Logs -join "`n"
if ($joined -notmatch 'project-memory') { throw 'Dry run did not plan the project-memory skill.' }
if ($joined -notmatch 'aimem init') { throw 'Dry run did not state the per-project boundary.' }
if ($joined -notmatch 'ai-memory-kit v') { throw 'Dry run did not plan the pinned ai-memory-kit CLI.' }
if ($joined -match '\|step_start\|') { throw 'Dry run executed an install step.' }

Write-Host 'PASS: PowerShell ai-memory dry run plans the CLI, the skill and the per-project boundary'
