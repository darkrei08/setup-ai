$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$sourcePath = Join-Path $PSScriptRoot '..' 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    $sourcePath,
    [ref]$tokens,
    [ref]$parseErrors
)
if ($parseErrors.Count -ne 0) {
    throw "Could not parse $sourcePath"
}

$functionAsts = @($ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
}, $true))
foreach ($name in @('Write-Log', 'Invoke-Step')) {
    $definition = @($functionAsts | Where-Object { $_.Name -eq $name })
    if ($definition.Count -ne 1) {
        throw "Expected one $name definition in $sourcePath"
    }
    . ([scriptblock]::Create($definition[0].Extent.Text))
}

$script:StepResults = @()
function Write-StepResult {
    param([string]$Phase, [string]$Status, [int]$ReturnCode, [string]$Step)
    $script:StepResults += [pscustomobject]@{
        Phase = $Phase
        Status = $Status
        ReturnCode = $ReturnCode
        Step = $Step
    }
}

$tempDir = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempDir | Out-Null
try {
    $JsonlLog = Join-Path $tempDir 'events.jsonl'
    $HumanLog = Join-Path $tempDir 'human.log'
    $RunId = 'test-run'
    $script:VerboseOutput = $false
    $script:LastErrorStep = ''
    $script:LastErrorReturnCode = 0
    $expectedCode = -1978335212

    $result = Invoke-Step -Phase 'test' -Optional -Verify -ExpectedExitCodes $expectedCode -Action {
        $global:LASTEXITCODE = $expectedCode
        throw 'simulated expected native exit'
    }
    if ($null -ne $result) {
        throw 'Expected Invoke-Step to return null for an expected exit'
    }

    $records = @(Get-Content -LiteralPath $JsonlLog | ForEach-Object { $_ | ConvertFrom-Json })
    $expected = @($records | Where-Object {
        $_.level -eq 'INFO' -and
        $_.event -eq 'expected_exit' -and
        $_.return_code -eq $expectedCode -and
        $_.message -match 'no installed package matches'
    })
    if ($expected.Count -ne 1) {
        throw 'Expected one INFO expected_exit record with the winget meaning and code'
    }

    $unexpectedWarnings = @($records | Where-Object {
        $_.level -eq 'WARN' -and $_.event -eq 'step_failed_optional'
    })
    if ($unexpectedWarnings.Count -ne 0) {
        throw 'An expected exit must not produce step_failed_optional'
    }

    if ($script:StepResults.Count -ne 1 -or $script:StepResults[0].Status -ne 'skipped') {
        throw 'Expected exit accounting must remain skipped'
    }
} finally {
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host 'winget expected-exit logging check passed'
