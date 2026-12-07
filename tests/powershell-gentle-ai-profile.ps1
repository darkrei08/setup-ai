$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }
$found = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-GentleAiProfilePath'
}, $true))
if ($found.Count -ne 1) { throw 'Expected exactly one Test-GentleAiProfilePath function.' }
. ([scriptblock]::Create($found[0].Extent.Text))

$original = $env:USERPROFILE
try {
    $cases = @(
        @{ Path = 'C:\Users\setupai'; Safe = $true },
        @{ Path = "C:\Users\setup'ai"; Safe = $false },
        @{ Path = 'C:\Users\setup ai'; Safe = $false },
        @{ Path = 'C:\Users\set"up'; Safe = $false },
        @{ Path = ''; Safe = $true }
    )
    foreach ($case in $cases) {
        $env:USERPROFILE = $case.Path
        $actual = Test-GentleAiProfilePath
        if ($actual -ne $case.Safe) { throw "Profile [$($case.Path)] expected safe=$($case.Safe), got $actual." }
    }
} finally {
    $env:USERPROFILE = $original
}

if (-not (Select-String -LiteralPath $setup -Pattern 'configurator_unsafe_profile' -Quiet)) {
    throw 'The gentle-ai module does not refuse an unsafe profile path.'
}

'gentle-ai profile path checks passed.'
