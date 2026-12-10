$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$setup = Join-Path $repoRoot 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

# The shared formatter must keep its existing default for non-dry-run callers.
$summaryFunction = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Write-RunSummary'
}, $true))
if ($summaryFunction.Count -ne 1) { throw 'Expected exactly one Write-RunSummary function.' }
$summaryRoot = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-summary-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $summaryRoot | Out-Null
try {
    $RunId = 'summary-regression'
    $RunStartedAt = '2026-01-01T00:00:00Z'
    $RunStartTime = Get-Date
    $ReportFile = Join-Path $summaryRoot 'report.md'
    $script:Interrupted = $false
    $script:StepsInstalled = 0
    $script:StepsVerified = 0
    $script:StepsSkipped = 0
    $script:StepsFailed = 0
    $script:StepFailStep = ''
    $script:StepFailReturnCode = 0
    $script:LastErrorStep = ''
    $script:LastErrorReturnCode = 0
    $script:DefaultSummaryMessage = ''
    function Write-Log {
        param($Level, $Phase, $Event, $Message, $ReturnCode, $Meta, $Summary)
        if ($Event -eq 'run_summary') { $script:DefaultSummaryMessage = $Message }
    }
    . ([scriptblock]::Create($summaryFunction[0].Extent.Text))
    Write-RunSummary -Selected @('base') -Succeeded @('base') -FailedModules @() -ExitCode 0
    if ($script:DefaultSummaryMessage -notmatch '^Run summary: outcome=success;.*;modules_success=1;modules_failed=0;modules_skipped=0;') {
        throw "Default success summary changed: $script:DefaultSummaryMessage"
    }
} finally {
    Remove-Item -LiteralPath $summaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# Exercise the public Windows entrypoint in an isolated profile, not the private helper.
$pwsh = (Get-Command pwsh).Source
if (-not $pwsh) { throw 'pwsh was not found.' }
$testHome = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-dry-run-test-' + [Guid]::NewGuid().ToString('N'))
function Get-TreeSignature {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return '<missing>' }
    return @(
        # PowerShell rewrites this host-owned marker on each noninteractive process start.
        Get-ChildItem -LiteralPath $Path -Force -Recurse -ErrorAction Stop |
            Where-Object Name -ne 'StartupProfileData-NonInteractive' | ForEach-Object {
            $relativePath = $_.FullName.Substring($Path.Length)
            if ($_.PSIsContainer) { "D:$relativePath" }
            else { "F:${relativePath}:$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" }
        } | Sort-Object
    ) -join "`n"
}
$baselinePsi = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
$baselinePsi.UseShellExecute = $false
$baselinePsi.RedirectStandardOutput = $true
$baselinePsi.RedirectStandardError = $true
foreach ($argument in @('-NoLogo', '-NoProfile', '-NonInteractive', '-Command', 'exit 0')) {
    $baselinePsi.ArgumentList.Add($argument)
}
foreach ($name in @('HOME', 'USERPROFILE', 'LOCALAPPDATA', 'APPDATA', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME')) {
    $baselinePsi.Environment[$name] = $testHome
}
$baselinePsi.Environment['POWERSHELL_TELEMETRY_OPTOUT'] = '1'
$baselinePsi.Environment['DOTNET_CLI_TELEMETRY_OPTOUT'] = '1'
$baselineProcess = [System.Diagnostics.Process]::new()
$baselineProcess.StartInfo = $baselinePsi
try {
    if (-not $baselineProcess.Start()) { throw 'Could not start the PowerShell baseline process.' }
    $baselineStdout = $baselineProcess.StandardOutput.ReadToEndAsync()
    $baselineStderr = $baselineProcess.StandardError.ReadToEndAsync()
    $baselineProcess.WaitForExit()
    if ($baselineProcess.ExitCode -ne 0 -or $baselineStderr.GetAwaiter().GetResult() -cne '') {
        throw 'The isolated PowerShell baseline process failed.'
    }
    $baselineHomeState = Get-TreeSignature $testHome
} catch {
    if (Test-Path -LiteralPath $testHome) { Remove-Item -LiteralPath $testHome -Recurse -Force -ErrorAction SilentlyContinue }
    throw
} finally {
    $baselineProcess.Dispose()
}
$psi = [System.Diagnostics.ProcessStartInfo]::new($pwsh)
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
foreach ($argument in @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', $setup, '-DryRun', '-All', '-Verbose')) {
    $psi.ArgumentList.Add($argument)
}
foreach ($name in @('HOME', 'USERPROFILE', 'LOCALAPPDATA', 'APPDATA', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME')) {
    $psi.Environment[$name] = $testHome
}
$psi.Environment['POWERSHELL_TELEMETRY_OPTOUT'] = '1'
$psi.Environment['DOTNET_CLI_TELEMETRY_OPTOUT'] = '1'
$beforeTempRuns = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Directory -Filter 'setup-ai-dry-run-*' -ErrorAction SilentlyContinue | ForEach-Object Name | Sort-Object)
$process = [System.Diagnostics.Process]::new()
$process.StartInfo = $psi
try {
    if (-not $process.Start()) { throw 'Could not start the isolated dry-run process.' }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $stdout = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    if ($process.ExitCode -ne 0) { throw "Dry-run exit code was $($process.ExitCode). stdout: $stdout stderr: $stderr" }
    if ($stderr -cne '') { throw "Dry-run wrote to stderr: $stderr" }
    if ($stdout -notmatch 'Installation plan: 26 module\(s\)') { throw 'The -All dry-run did not plan 26 modules.' }
    if ([regex]::Matches($stdout, 'Run summary:').Count -ne 1) { throw 'Expected exactly one final run-summary line.' }
    if ($stdout -notmatch 'Run summary: outcome=dry-run;[^\r\n]*;modules_failed=0(?:;|\r?$)') {
        throw "Dry-run summary omitted its required fields: $stdout"
    }
    $afterHomeState = Get-TreeSignature $testHome
    if ($afterHomeState -cne $baselineHomeState) { throw "Dry-run changed isolated profile. Before: $baselineHomeState; after: $afterHomeState" }
    $afterTempRuns = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Directory -Filter 'setup-ai-dry-run-*' -ErrorAction SilentlyContinue | ForEach-Object Name | Sort-Object)
    if (($beforeTempRuns -join "`n") -cne ($afterTempRuns -join "`n")) { throw 'Dry-run left a temporary run directory behind.' }
} finally {
    $process.Dispose()
    if (Test-Path -LiteralPath $testHome) { Remove-Item -LiteralPath $testHome -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host 'PowerShell run-summary regression checks passed.'
