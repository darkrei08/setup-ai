$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Mod-Node'
}, $true))
if ($functions.Count -ne 1) { throw 'Expected exactly one Mod-Node function in setup-ai.ps1.' }
. ([scriptblock]::Create($functions[0].Extent.Text))

$script:Logs = @()
$script:WingetCalls = @()
# Mod-Node resolves the default install dir from ProgramFiles; the Linux test host does not set it.
$env:ProgramFiles = Join-Path ([System.IO.Path]::GetTempPath()) 'program-files'
New-Item -ItemType Directory -Force -Path $env:ProgramFiles | Out-Null
$script:NodeMinimum = $true
$script:SetupAiNodeVersionProbe = 'v26.13.1'

function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '')
    $script:Logs += [pscustomobject]@{ Level = $Level; Event = $Event; Message = $Message }
}
function Test-NodeMinimum { return $script:NodeMinimum }
function Install-Winget { param($Id, $Phase, [switch]$Upgrade) $script:WingetCalls += [pscustomobject]@{ Id = $Id; Upgrade = [bool]$Upgrade } }
function Update-SessionPath { }
function Test-Cmd { param($Name) return ($Name -in @('node', 'npm')) }
function Invoke-Step { param($Phase, $Action, [switch]$Optional, [switch]$Verify) return $true }
function Assert-NodeMinimum { }
# SEC-05: Mod-Node reads back the pinned npm outside dry-run; this fixture stubs
# execution (Invoke-Step no-op), so plan-only is the matching mode.
$DryRun = $true

# A runtime that already meets the minimum must not trigger the pinned MSI, which
# fails with 1603 when another Node is present.
$script:NodeMinimum = $true
$script:WingetCalls = @()
$script:Logs = @()
$null = Mod-Node
if ($script:WingetCalls.Count -ne 0) {
    throw "Node.js was reinstalled although the runtime already meets the minimum: $($script:WingetCalls[0].Id)."
}
if (@($script:Logs | Where-Object { $_.Event -eq 'already_present' }).Count -ne 1) {
    throw 'A satisfied Node minimum was not reported as already_present.'
}

# No runtime: the pinned package is still installed.
$script:NodeMinimum = $false
$script:WingetCalls = @()
$script:Logs = @()
$null = Mod-Node
if ($script:WingetCalls.Count -ne 1 -or $script:WingetCalls[0].Id -ne 'OpenJS.NodeJS.22') {
    throw 'A missing Node runtime did not install the pinned package.'
}

'Node minimum checks passed.'
