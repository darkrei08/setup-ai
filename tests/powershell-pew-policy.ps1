$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @('Sync-PiWorkflowRegistrationPolicy', 'Get-PiPackageIdentity')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected Sync-PiWorkflowRegistrationPolicy and Get-PiPackageIdentity in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$script:LogEvents = @()
function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '')
    $script:LogEvents += [pscustomobject]@{ Level = $Level; Phase = $Phase; Event = $Event; Message = $Message; Meta = $Meta }
}
function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERT FAILED: $Message" }
}
function New-CaseDir {
    param([string]$SettingsJson)
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-pew-policy-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Set-Content -LiteralPath (Join-Path $dir 'settings.json') -Value $SettingsJson -NoNewline
    $script:PiAgentDir = $dir
    $script:LogEvents = @()
    return $dir
}
function Get-PewSources {
    param([string]$Dir)
    $doc = Get-Content -Raw -LiteralPath (Join-Path $Dir 'settings.json') | ConvertFrom-Json
    return @($doc.packages | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.source } } | Where-Object { $_ -match 'pi-extensible-workflows' })
}

# 1: installer-owned pinned-resolved migrates to floating (string form).
$dir = New-CaseDir '{"packages":["npm:pi-extensible-workflows@6.4.0"]}'
$r = Sync-PiWorkflowRegistrationPolicy -ResolvedVersion '6.4.0' -Pinned $false
Assert-True $r.Changed 'case1 must migrate'
Assert-True ((Get-PewSources $dir) -join ',' -eq 'npm:pi-extensible-workflows') 'case1 must float'

# 2: user pin at another version is preserved, no write.
$dir = New-CaseDir '{"packages":["npm:pi-extensible-workflows@1.0.0"]}'
$before = (Get-FileHash -LiteralPath (Join-Path $dir 'settings.json')).Hash
$r = Sync-PiWorkflowRegistrationPolicy -ResolvedVersion '6.4.0' -Pinned $false
Assert-True (-not $r.Changed) 'case2 must not migrate user pin'
Assert-True (-not $r.Satisfied) 'case2 must report unsatisfied'
Assert-True ((Get-FileHash -LiteralPath (Join-Path $dir 'settings.json')).Hash -eq $before) 'case2 must not rewrite'

# 3: floating + installer-owned pinned duplicate -> duplicate dropped.
$dir = New-CaseDir '{"packages":["npm:pi-extensible-workflows","npm:pi-extensible-workflows@6.4.0"]}'
$r = Sync-PiWorkflowRegistrationPolicy -ResolvedVersion '6.4.0' -Pinned $false
Assert-True $r.Changed 'case3 must drop duplicate'
Assert-True ((Get-PewSources $dir).Count -eq 1) 'case3 must keep exactly one entry'

# 4: object form keeps selectors when source migrates to floating.
$dir = New-CaseDir '{"packages":[{"source":"npm:pi-extensible-workflows@6.4.0","extensions":["!dist/subagents/index.js"]}]}'
$r = Sync-PiWorkflowRegistrationPolicy -ResolvedVersion '6.4.0' -Pinned $false
$doc = Get-Content -Raw -LiteralPath (Join-Path $dir 'settings.json') | ConvertFrom-Json
$pew = @($doc.packages | Where-Object { $_ -isnot [string] })[0]
Assert-True ($pew.source -eq 'npm:pi-extensible-workflows') 'case4 source must float'
Assert-True (@($pew.extensions) -contains '!dist/subagents/index.js') 'case4 selectors must survive'

# 5: explicit pin policy converts floating to pinned@resolved.
$dir = New-CaseDir '{"packages":["npm:pi-extensible-workflows"]}'
$r = Sync-PiWorkflowRegistrationPolicy -ResolvedVersion '6.4.0' -Pinned $true
Assert-True $r.Changed 'case5 must pin'
Assert-True ((Get-PewSources $dir) -join ',' -eq 'npm:pi-extensible-workflows@6.4.0') 'case5 must pin resolved'

# 6: already floating -> no change, hash identical.
$dir = New-CaseDir '{"packages":["npm:pi-extensible-workflows"]}'
$before = (Get-FileHash -LiteralPath (Join-Path $dir 'settings.json')).Hash
$r = Sync-PiWorkflowRegistrationPolicy -ResolvedVersion '6.4.0' -Pinned $false
Assert-True ($r.Satisfied -and -not $r.Changed) 'case6 must be satisfied no-op'
Assert-True ((Get-FileHash -LiteralPath (Join-Path $dir 'settings.json')).Hash -eq $before) 'case6 must not rewrite'

Write-Host 'ok: PEW registration policy readback/migration (float, user-pin preserve, dedupe, pin policy) (#279)'
