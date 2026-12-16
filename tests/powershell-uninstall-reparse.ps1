# PowerShell uninstall parity for issue #176: the Windows uninstall performs
# no recursive path deletion (only a receipt-backed environment value and a
# scheduled task are removed), and its sole file delete refuses any reparse
# point in the receipt path. This test proves both halves synthetically.
$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

# 1. No uninstall function deletes files or directories recursively.
$uninstallFunctions = @(
    'Invoke-WindowsEnvironmentUninstall', 'Remove-OpenCodeUserEnvironment',
    'Remove-SetupAiEnvironment', 'Remove-LegacyRotatorTask'
)
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $uninstallFunctions
}, $true))
if ($functions.Count -ne $uninstallFunctions.Count) {
    throw "uninstall functions not found: found $($functions.Count), expected $($uninstallFunctions.Count)"
}
foreach ($functionAst in $functions) {
    if ($functionAst.Extent.Text -match 'Remove-Item') {
        throw "$($functionAst.Name) must not delete paths; Windows uninstall is environment/task only"
    }
}

$functionNames = @('Get-SetupAiEnvironmentReceiptPath', 'Test-SetupAiEnvironmentReceiptLocation')
$extracted = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
foreach ($functionAst in $extracted) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('setup-ai-uninst-reparse-' + [Guid]::NewGuid().ToString('N'))
$previousLocalAppData = $env:LOCALAPPDATA
try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null

    # 2. Positive control: an ordinary (absent components allowed) receipt path is safe.
    $env:LOCALAPPDATA = Join-Path $testRoot 'localappdata'
    if (-not (Test-SetupAiEnvironmentReceiptLocation -Name 'OPENCODE_PI_BIN')) {
        throw 'ordinary receipt location must be accepted'
    }

    # 3. A reparse point (junction on Windows, symlink elsewhere) as the
    # LOCALAPPDATA root, pointing outside the synthetic tree, is refused.
    $realRoot = Join-Path $testRoot 'real-localappdata'
    New-Item -ItemType Directory -Force -Path $realRoot | Out-Null
    $linkRoot = Join-Path $testRoot 'link-localappdata'
    if ($IsWindows) {
        New-Item -ItemType Junction -Path $linkRoot -Target $realRoot | Out-Null
    } else {
        New-Item -ItemType SymbolicLink -Path $linkRoot -Target $realRoot | Out-Null
    }
    $env:LOCALAPPDATA = $linkRoot
    if (Test-SetupAiEnvironmentReceiptLocation -Name 'OPENCODE_PI_BIN') {
        throw 'receipt location under a reparse-point root must be refused'
    }

    Write-Host 'PASS: powershell uninstall performs no recursive delete and refuses reparse-point receipt paths.'
} finally {
    $env:LOCALAPPDATA = $previousLocalAppData
    # Remove the link itself first so cleanup can never follow it into $realRoot.
    $linkRoot = Join-Path $testRoot 'link-localappdata'
    if (Test-Path -LiteralPath $linkRoot) { Remove-Item -LiteralPath $linkRoot -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
