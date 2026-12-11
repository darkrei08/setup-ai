# Regression test for issue #178 (PowerShell mirror): Mod-Graphify probes
# graphify-mcp with the explicit Test-Cmd boolean (no failure masking);
# absence throws, presence verifies. The fake uv/graphify/graphify-mcp on
# PATH are /bin/sh scripts, so this runs on Unix pwsh hosts only.
# Mirror: tests/graphify-lookup.sh.
$ErrorActionPreference = 'Stop'

if ($IsWindows) {
    Write-Host 'SKIP: powershell-graphify-lookup uses /bin/sh fakes (Unix pwsh only)'
    return
}

$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @('Mod-Graphify', 'Test-Cmd')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected Mod-Graphify and Test-Cmd in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$modGraphify = ($functions | Where-Object Name -eq 'Mod-Graphify').Extent.Text
if ($modGraphify -notmatch 'Test-Cmd graphify-mcp') {
    throw 'Mod-Graphify must probe graphify-mcp explicitly via Test-Cmd.'
}
if ($modGraphify -match '\|\|\s*true') {
    throw 'Mod-Graphify must not mask lookup failures with || true.'
}

function Write-Log { param([Parameter(ValueFromRemainingArguments = $true)]$Rest) }
function Ensure-Uv {}
function Invoke-Step {
    param([string]$Phase, [scriptblock]$Action, [switch]$Optional, [switch]$Verify, [string]$Step = '', [string]$CaptureOutput = '')
    & $Action
}

function New-FakeCase {
    param([string]$Dir, [bool]$WithMcp, [string]$VersionOut)
    New-Item -ItemType Directory -Force -Path "$Dir/bin", "$Dir/tool/graphifyy/bin" | Out-Null
    [IO.File]::WriteAllText("$Dir/bin/uv", "#!/bin/sh`nif [ `"`$1`" = tool ] && [ `"`$2`" = dir ]; then printf '%s\n' '$Dir/tool'; exit 0; fi`nexit 0`n")
    [IO.File]::WriteAllText("$Dir/bin/graphify", "#!/bin/sh`nprintf '%s\n' '$VersionOut'`n")
    [IO.File]::WriteAllText("$Dir/tool/graphifyy/bin/python", "#!/bin/sh`nexit 0`n")
    if ($WithMcp) { [IO.File]::WriteAllText("$Dir/bin/graphify-mcp", "#!/bin/sh`nexit 0`n") }
    foreach ($p in @("$Dir/bin/uv", "$Dir/bin/graphify", "$Dir/tool/graphifyy/bin/python")) { & /bin/chmod +x $p }
    if ($WithMcp) { & /bin/chmod +x "$Dir/bin/graphify-mcp" }
}

$work = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-graphify-" + [guid]::NewGuid().ToString('N'))
$savedPath = $env:PATH
try {
    # Present graphify + graphify-mcp: verifies.
    New-FakeCase "$work/present" $true '1.2.3'
    $env:PATH = "$work/present/bin:/usr/bin:/bin"
    Mod-Graphify
    if ($script:SetupAiGraphifyVersion -ne '1.2.3') { throw "present: expected version 1.2.3, got '$script:SetupAiGraphifyVersion'" }
    Write-Host 'ok: present -> verified, version 1.2.3'

    # Absent graphify-mcp: explicit throw, no masking.
    New-FakeCase "$work/absent-mcp" $false '1.2.3'
    $env:PATH = "$work/absent-mcp/bin:/usr/bin:/bin"
    $threw = $false
    try { Mod-Graphify } catch { $threw = $_.Exception.Message -match 'graphify-mcp not found' }
    if (-not $threw) { throw 'absent graphify-mcp: expected explicit graphify-mcp throw' }
    Write-Host 'ok: absent graphify-mcp -> explicit throw'

    # Empty version output: explicit throw.
    New-FakeCase "$work/empty" $true ''
    $env:PATH = "$work/empty/bin:/usr/bin:/bin"
    $threw = $false
    try { Mod-Graphify } catch { $threw = $_.Exception.Message -match 'printed nothing' }
    if (-not $threw) { throw 'empty version: expected printed-nothing throw' }
    Write-Host 'ok: empty version -> explicit throw'
} finally {
    $env:PATH = $savedPath
    Remove-Item -Recurse -Force -LiteralPath $work -ErrorAction SilentlyContinue
}

Write-Host 'PASS: powershell graphify-lookup tests passed successfully.'
