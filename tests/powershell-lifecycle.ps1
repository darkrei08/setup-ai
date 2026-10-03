$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @(
    'Get-SetupAiUserEnvironmentValue', 'Set-SetupAiUserEnvironmentValue',
    'Get-SetupAiEnvironmentReceiptPath', 'Test-SetupAiEnvironmentReceiptLocation',
    'Get-SetupAiEnvironmentReceiptState', 'Write-SetupAiEnvironmentReceipt',
    'Get-SetupAiEnvironmentInventoryStatus', 'Remove-SetupAiEnvironment',
    'Get-OpenCodeUserEnvironmentValue', 'Set-OpenCodeUserEnvironmentValue',
    'Get-OpenCodeEnvReceiptPath', 'Get-OpenCodeEnvReceiptState',
    'Write-OpenCodeEnvReceipt', 'Get-OpenCodeEnvInventoryStatus',
    'Remove-OpenCodeUserEnvironment', 'Set-OpenCodePiBin',
    'Remove-StaleQuietToolsSwitch'
)
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected environment ownership functions in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('setup-ai-lifecycle-' + [Guid]::NewGuid().ToString('N'))
$env:LOCALAPPDATA = Join-Path $testRoot 'localappdata'
$script:FakeUserEnvironment = @{}
function Get-SetupAiUserEnvironmentValue {
    param([string]$Name)
    if ($script:FakeUserEnvironment.ContainsKey($Name)) { return $script:FakeUserEnvironment[$Name] }
    return $null
}
function Set-SetupAiUserEnvironmentValue {
    param($Name, $Value)
    if ($null -eq $Value) { $script:FakeUserEnvironment.Remove($Name) | Out-Null }
    else { $script:FakeUserEnvironment[$Name] = [string]$Value }
}
function Test-OpenCodeSpawn { param([string]$Bin = '') return ($Bin -eq 'C:\setup-ai\opencode.exe') }
function Get-OpenCodeNativeBin { return 'C:\setup-ai\opencode.exe' }
function Write-Log { param($Level, $Phase, $Event, $Message, $ReturnCode, $Meta) }

$previousProcessValue = $env:OPENCODE_PI_BIN
try {
    $env:OPENCODE_PI_BIN = $null
    $script:FakeUserEnvironment['OPENCODE_PI_BIN'] = 'C:\user\opencode.exe'
    Set-OpenCodePiBin
    if ($script:FakeUserEnvironment['OPENCODE_PI_BIN'] -cne 'C:\user\opencode.exe') { throw 'Pre-existing OPENCODE_PI_BIN was overwritten.' }
    if (Test-Path -LiteralPath (Get-OpenCodeEnvReceiptPath)) { throw 'Pre-existing OPENCODE_PI_BIN received an ownership receipt.' }

    $script:FakeUserEnvironment.Remove('OPENCODE_PI_BIN') | Out-Null
    Set-OpenCodePiBin
    $ownedOpenCode = 'C:\setup-ai\opencode.exe'
    if ($script:FakeUserEnvironment['OPENCODE_PI_BIN'] -cne $ownedOpenCode) { throw 'Fresh OPENCODE_PI_BIN was not written.' }
    if ((Get-OpenCodeEnvInventoryStatus).State -cne 'receipt-backed') { throw 'Fresh OPENCODE_PI_BIN was not receipt-backed.' }

    $script:FakeUserEnvironment['OPENCODE_PI_BIN'] = 'C:\user\replacement.exe'
    if ((Get-OpenCodeEnvInventoryStatus).State -cne 'protected' -or (Remove-OpenCodeUserEnvironment -Confirmed)) { throw 'Changed OPENCODE_PI_BIN was removable.' }
    $script:FakeUserEnvironment['OPENCODE_PI_BIN'] = $ownedOpenCode
    if (-not (Remove-OpenCodeUserEnvironment -Confirmed)) { throw "Receipt-backed OPENCODE_PI_BIN removal failed: state=$((Get-OpenCodeEnvInventoryStatus).State);failed=$script:SetupAiEnvironmentRemovalFailed;path=$(Get-OpenCodeEnvReceiptPath)" }
    if ($script:FakeUserEnvironment.ContainsKey('OPENCODE_PI_BIN') -or (Test-Path -LiteralPath (Get-OpenCodeEnvReceiptPath))) { throw 'OPENCODE_PI_BIN removal left state behind.' }

    $script:FakeUserEnvironment['GENTLE_PI_QUIET_TOOLS'] = '0'
    Remove-StaleQuietToolsSwitch
    if ($script:FakeUserEnvironment['GENTLE_PI_QUIET_TOOLS'] -cne '0') { throw 'Pre-existing GENTLE_PI_QUIET_TOOLS was removed.' }

    if (-not (Write-SetupAiEnvironmentReceipt -Name 'GENTLE_PI_QUIET_TOOLS' -Value '0')) { throw 'Fresh GENTLE_PI_QUIET_TOOLS receipt was not written.' }
    if ((Get-SetupAiEnvironmentInventoryStatus -Name 'GENTLE_PI_QUIET_TOOLS').State -cne 'receipt-backed') { throw 'Fresh GENTLE_PI_QUIET_TOOLS was not receipt-backed.' }
    Remove-StaleQuietToolsSwitch
    if ($script:FakeUserEnvironment.ContainsKey('GENTLE_PI_QUIET_TOOLS') -or
        (Test-Path -LiteralPath (Get-SetupAiEnvironmentReceiptPath -Name 'GENTLE_PI_QUIET_TOOLS'))) { throw 'GENTLE_PI_QUIET_TOOLS removal left state behind.' }
} finally {
    if ($null -eq $previousProcessValue) { Remove-Item Env:OPENCODE_PI_BIN -ErrorAction SilentlyContinue }
    else { $env:OPENCODE_PI_BIN = $previousProcessValue }
}

Write-Host 'PowerShell lifecycle regression checks passed.'
