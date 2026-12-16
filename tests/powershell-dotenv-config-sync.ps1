$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @('Mod-Dotenv', 'Merge-DotenvSettings', 'Merge-DotenvSettingsEntry', 'Get-DotenvSettingsEntrySource', 'Get-PiPackageIdentity')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected Mod-Dotenv in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$script:LogEvents = @()
$script:GitCalls = @()
$script:FakeGitMode = 'clone'
$script:RunId = 'testrun1'
$global:DryRun = $false

function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '')
    $script:LogEvents += [pscustomobject]@{ Level = $Level; Phase = $Phase; Event = $Event; Message = $Message; Meta = $Meta }
}
function Test-Cmd {
    param([string]$Name)
    return $Name -eq 'git'
}
function Invoke-Step {
    param(
        [string]$Phase,
        [scriptblock]$Action,
        [switch]$Optional,
        [switch]$Verify
    )
    $global:LASTEXITCODE = 0
    & $Action | Out-Null
    if ($global:LASTEXITCODE -ne 0) { throw "fake step failed: $Phase" }
    return $true
}
function git {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$GitArgs)
    $script:GitCalls += @($GitArgs -join ' ')
    if ($script:FakeGitMode -eq 'fail') {
        $global:LASTEXITCODE = 128
        return
    }
    $target = $GitArgs[-1]
    if (-not (Test-Path -LiteralPath (Split-Path -Parent $target) -PathType Container)) {
        $global:LASTEXITCODE = 128
        return
    }
    $agentRoot = Join-Path (Join-Path (Join-Path $target 'pi') 'agent') 'extensions'
    New-Item -ItemType Directory -Force -Path (Join-Path $target '.git') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $agentRoot 'pi-tool-display') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $agentRoot 'other-ext') | Out-Null
    $fakeSettings = if ($script:FakeSettingsJson) { $script:FakeSettingsJson } else { '{"repo":true}' }
    Set-Content -LiteralPath (Join-Path (Join-Path $target 'pi') 'agent/settings.json') -Value $fakeSettings -NoNewline
    Set-Content -LiteralPath (Join-Path (Join-Path $target 'pi') 'agent/pi-packages.txt') -Value 'npm:some-package@1.0.0' -NoNewline
    Set-Content -LiteralPath (Join-Path (Join-Path $agentRoot 'pi-tool-display') 'config.json') -Value '{"edit":false}' -NoNewline
    Set-Content -LiteralPath (Join-Path (Join-Path $agentRoot 'other-ext') 'config.json') -Value '{"other":true}' -NoNewline
    Set-Content -LiteralPath (Join-Path (Join-Path $agentRoot 'other-ext') 'ha.json') -Value '{"repo-ha":true}' -NoNewline
    $global:LASTEXITCODE = 0
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERT FAILED: $Message" }
}
function Get-RelHash {
    param([string]$Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Get-Mtimes {
    param($Fixture)
    $files = @(
        (Join-Path $Fixture.PiAgentDir 'settings.json'),
        (Join-Path $Fixture.PiAgentDir 'pi-packages.txt'),
        (Join-Path (Join-Path $Fixture.PiAgentDir 'extensions/pi-tool-display') 'config.json')
    )
    return @($files | ForEach-Object { (Get-Item -LiteralPath $_).LastWriteTimeUtc.Ticks })
}
function New-Fixture {
    $root = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-dotenv-sync-' + [Guid]::NewGuid().ToString('N'))
    $dotenvDir = Join-Path $root 'pi-dotenv'
    $piAgent = Join-Path $root 'pi-agent'
    $toolDisplay = Join-Path $piAgent 'extensions/pi-tool-display'
    New-Item -ItemType Directory -Force -Path $toolDisplay | Out-Null
    Set-Content -LiteralPath (Join-Path $piAgent 'settings.json') -Value '{"repo":true}' -NoNewline
    Set-Content -LiteralPath (Join-Path $toolDisplay 'config.json') -Value '{"stale":true}' -NoNewline
    Set-Content -LiteralPath (Join-Path $piAgent 'ha.json') -Value '{"secret":"keep-me"}' -NoNewline
    return [pscustomobject]@{ Root = $root; DotenvDir = $dotenvDir; PiAgentDir = $piAgent }
}
function Set-FixtureVariables {
    param($Fixture)
    $script:DotenvDir = $Fixture.DotenvDir
    $script:PiAgentDir = $Fixture.PiAgentDir
    $script:LogEvents = @()
    $script:GitCalls = @()
}

# Run 1: no checkout -> clone, sync, backup drifted config, leave ha.json untouched.
$fixture = New-Fixture
Set-FixtureVariables $fixture
$script:FakeGitMode = 'clone'
$haBefore = Get-RelHash (Join-Path $fixture.PiAgentDir 'ha.json')
Mod-Dotenv
Assert-True ($script:GitCalls.Count -eq 1 -and $script:GitCalls[0] -like 'clone*') 'run 1 must clone pi-dotenv once'
Assert-True ((Get-Content -Raw -LiteralPath (Join-Path $fixture.PiAgentDir 'pi-packages.txt')) -eq 'npm:some-package@1.0.0') 'pi-packages.txt must be copied'
$syncedConfig = Join-Path $fixture.PiAgentDir 'extensions/pi-tool-display/config.json'
Assert-True ((Get-Content -Raw -LiteralPath $syncedConfig) -eq '{"edit":false}') 'drifted config.json must be replaced by repo copy'
$backups = @(Get-ChildItem -LiteralPath (Split-Path -Parent $syncedConfig) -Filter 'config.json.bak.testrun1')
Assert-True ($backups.Count -eq 1) 'drifted config must exist as config.json.bak.<run-id>'
Assert-True ((Get-Content -Raw -LiteralPath $backups[0].FullName) -eq '{"stale":true}') 'backup must hold previous content'
Assert-True (-not (Test-Path -LiteralPath (Join-Path $fixture.PiAgentDir 'extensions/other-ext/ha.json') -PathType Leaf)) 'repo ha.json under extensions must not be copied'
Assert-True ((Get-RelHash (Join-Path $fixture.PiAgentDir 'ha.json')) -eq $haBefore) 'ha.json must be byte-identical'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'backed_up' }).Count -ge 1) 'run 1 must log backed_up'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'synced' }).Count -eq 1) 'run 1 must log synced'
$mtimesRun1 = Get-Mtimes $fixture

# Run 2: checkout exists -> reuse, already_in_sync, no mtime changes, no new backups.
Set-FixtureVariables $fixture
Mod-Dotenv
Assert-True ($script:GitCalls.Count -eq 0) 'run 2 must reuse the existing checkout (no clone)'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'repository_exists' }).Count -eq 1) 'run 2 must log repository_exists'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'already_in_sync' }).Count -ge 1) 'run 2 must log already_in_sync'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -in @('copied', 'backed_up') }).Count -eq 0) 'run 2 must not copy or back up'
$mtimesRun2 = Get-Mtimes $fixture
Assert-True (($mtimesRun1 -join ',') -eq ($mtimesRun2 -join ',')) 'run 2 must not change file mtimes'
Assert-True (@(Get-ChildItem -LiteralPath (Split-Path -Parent $syncedConfig) -Filter 'config.json.bak.*').Count -eq 1) 'run 2 must not add backups'
Assert-True ((Get-RelHash (Join-Path $fixture.PiAgentDir 'ha.json')) -eq $haBefore) 'ha.json must stay byte-identical on run 2'

# Clone failure: clear module failure, nothing synced.
$failFixture = New-Fixture
Set-FixtureVariables $failFixture
$script:FakeGitMode = 'fail'
$threw = $false
try { Mod-Dotenv } catch { $threw = $true }
Assert-True $threw 'clone failure must fail the module'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'clone_failed' }).Count -eq 1) 'clone failure must log clone_failed'
Assert-True (-not (Test-Path -LiteralPath (Join-Path $failFixture.PiAgentDir 'pi-packages.txt') -PathType Leaf)) 'clone failure must not sync files'

# Directory at a config target: clear module failure, never a silent copy into it.
$dirFixture = New-Fixture
Set-FixtureVariables $dirFixture
$script:FakeGitMode = 'clone'
$configAsDir = Join-Path $dirFixture.PiAgentDir 'extensions/pi-tool-display/config.json'
Remove-Item -LiteralPath $configAsDir -Force
New-Item -ItemType Directory -Force -Path $configAsDir | Out-Null
$threw = $false
try { Mod-Dotenv } catch { $threw = $true }
Assert-True $threw 'directory target must fail the module'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'target_not_file' }).Count -eq 1) 'directory target must log target_not_file'
Assert-True (-not (Test-Path -LiteralPath (Join-Path $configAsDir 'config.json') -PathType Leaf)) 'must not copy into the directory target'

# Linked target file: fail closed, external file untouched.
$linkFixture = New-Fixture
Set-FixtureVariables $linkFixture
$script:FakeGitMode = 'clone'
$configAsLink = Join-Path $linkFixture.PiAgentDir 'extensions/pi-tool-display/config.json'
$externalFile = Join-Path $linkFixture.Root 'external.json'
Set-Content -LiteralPath $externalFile -Value '{"external":true}' -NoNewline
Remove-Item -LiteralPath $configAsLink -Force
New-Item -ItemType SymbolicLink -Path $configAsLink -Target $externalFile | Out-Null
$threw = $false
try { Mod-Dotenv } catch { $threw = $true }
Assert-True $threw 'linked target must fail the module'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'target_is_link' }).Count -ge 1) 'linked target must log target_is_link'
Assert-True ((Get-Content -Raw -LiteralPath $externalFile) -eq '{"external":true}') 'linked external file must be unchanged'

# Linked parent directory: fail closed, external file untouched.
$parentFixture = New-Fixture
Set-FixtureVariables $parentFixture
$script:FakeGitMode = 'clone'
$realExtDir = Join-Path $parentFixture.PiAgentDir 'extensions/pi-tool-display'
Remove-Item -LiteralPath $realExtDir -Recurse -Force
$externalDir = Join-Path $parentFixture.Root 'external-ext'
New-Item -ItemType Directory -Force -Path $externalDir | Out-Null
Set-Content -LiteralPath (Join-Path $externalDir 'config.json') -Value '{"external":true}' -NoNewline
New-Item -ItemType SymbolicLink -Path $realExtDir -Target $externalDir | Out-Null
$threw = $false
try { Mod-Dotenv } catch { $threw = $true }
Assert-True $threw 'linked parent must fail the module'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'target_is_link' }).Count -ge 1) 'linked parent must log target_is_link'
Assert-True ((Get-Content -Raw -LiteralPath (Join-Path $externalDir 'config.json')) -eq '{"external":true}') 'external file behind linked parent must be unchanged'

# Dangling target symlink (points nowhere): fail closed before any copy.
$danglingFixture = New-Fixture
Set-FixtureVariables $danglingFixture
$script:FakeGitMode = 'clone'
$configAsDangling = Join-Path $danglingFixture.PiAgentDir 'extensions/pi-tool-display/config.json'
$missingExternal = Join-Path $danglingFixture.Root 'does-not-exist.json'
Remove-Item -LiteralPath $configAsDangling -Force
New-Item -ItemType SymbolicLink -Path $configAsDangling -Target $missingExternal | Out-Null
$threw = $false
try { Mod-Dotenv } catch { $threw = $true }
Assert-True $threw 'dangling linked target must fail the module'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'target_is_link' }).Count -ge 1) 'dangling linked target must log target_is_link'
Assert-True (-not (Test-Path -LiteralPath $missingExternal -PathType Leaf)) 'must not write through a dangling link'

# Log replay (#277): runtime registrations survive dotenv settings merge.
# Target already has gentle-pi + a pinned-object PEW entry + a user package +
# a custom key; repo source has gentle-pi, floating PEW object, dotenv-pkg.
$mergeFixture = New-Fixture
Set-FixtureVariables $mergeFixture
$script:FakeGitMode = 'clone'
$script:FakeSettingsJson = '{"repo":true,"packages":["npm:gentle-pi",{"source":"npm:pi-extensible-workflows","extensions":["!dist/subagents/index.js"]},"npm:dotenv-pkg"]}'
$mergeTarget = Join-Path $mergeFixture.PiAgentDir 'settings.json'
Set-Content -LiteralPath $mergeTarget -Value '{"myKey":1,"packages":["npm:gentle-pi",{"source":"npm:pi-extensible-workflows@6.4.0","extensions":["!dist/subagents/index.js"]},"npm:user-extra-pkg"]}' -NoNewline
Mod-Dotenv
$merged = Get-Content -Raw -LiteralPath $mergeTarget | ConvertFrom-Json
Assert-True ($merged.myKey -eq 1) 'merge must preserve target-only top-level keys'
$mergedSources = @($merged.packages | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.source } })
Assert-True ($mergedSources -contains 'npm:gentle-pi') 'merge must keep gentle-pi'
Assert-True ($mergedSources -contains 'npm:user-extra-pkg') 'merge must preserve runtime-registered user package'
Assert-True ($mergedSources -contains 'npm:dotenv-pkg') 'merge must add repo packages'
Assert-True ($mergedSources -contains 'npm:pi-extensible-workflows') 'merge must keep floating PEW source identity'
$pewEntry = @($merged.packages | Where-Object { $_ -isnot [string] -and $_.source -eq 'npm:pi-extensible-workflows' })[0]
Assert-True ($null -ne $pewEntry -and @($pewEntry.extensions).Count -ge 1) 'merge must preserve PEW object selectors'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'merged' -and $_.Meta -like 'path=settings.json*' }).Count -eq 1) 'merge must log merged event for settings.json'
Assert-True (@(Get-ChildItem -LiteralPath $mergeFixture.PiAgentDir -Filter 'settings.json.bak.testrun1').Count -eq 1) 'merge must keep the run backup'
# Second run: merged state is a no-op (no rewrite, no new backup).
Set-FixtureVariables $mergeFixture
$script:FakeSettingsJson = $null
$script:FakeGitMode = 'clone'
$mergedHashBefore = Get-RelHash $mergeTarget
Mod-Dotenv
Assert-True ((Get-RelHash $mergeTarget) -eq $mergedHashBefore) 'second merge run must be a no-op'
Assert-True (@(Get-ChildItem -LiteralPath $mergeFixture.PiAgentDir -Filter 'settings.json.bak.*').Count -eq 1) 'second merge run must not add backups'
$script:FakeSettingsJson = $null

# Malformed live settings: fail closed, live file byte-identical.
$badFixture = New-Fixture
Set-FixtureVariables $badFixture
$script:FakeGitMode = 'clone'
$badTarget = Join-Path $badFixture.PiAgentDir 'settings.json'
Set-Content -LiteralPath $badTarget -Value '{broken' -NoNewline
$badBefore = Get-RelHash $badTarget
$threw = $false
try { Mod-Dotenv } catch { $threw = $true }
Assert-True $threw 'malformed live settings.json must fail the module'
Assert-True (@($script:LogEvents | Where-Object { $_.Event -eq 'settings_merge_failed' }).Count -ge 1) 'malformed merge must log settings_merge_failed'
Assert-True ((Get-RelHash $badTarget) -eq $badBefore) 'malformed live settings.json must stay byte-identical'

Write-Host 'ok: Mod-Dotenv clones/reuses pi-dotenv, syncs config with backup, idempotent already_in_sync, ha.json untouched (#235)'
Write-Host 'ok: settings.json merge preserves runtime registrations, no-op on second run, malformed target fails closed (#277)'
