$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$installer = Join-Path $repo 'setup-ai.ps1'
$pwsh = (Get-Command pwsh).Source
$oldHome = $env:HOME
$oldProfile = $env:USERPROFILE
$oldPath = $env:PATH
$oldPiAgentDir = $env:PI_CODING_AGENT_DIR
$tempHome = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-lifecycle-" + [guid]::NewGuid().ToString('N'))

function Invoke-SetupAi {
    param([string[]]$Arguments)
    $output = (& $pwsh -NoProfile -File $installer @Arguments 2>&1 | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
}

function Assert-Result {
    param($Result, [int]$ExitCode, [string[]]$Contains)
    if ($Result.ExitCode -ne $ExitCode) {
        throw "Expected exit $ExitCode, got $($Result.ExitCode):`n$($Result.Output)"
    }
    foreach ($text in $Contains) {
        if (-not $Result.Output.Contains($text)) {
            throw "Output is missing '$text':`n$($Result.Output)"
        }
    }
}

function Get-HomeSnapshot {
    param([string]$Root)
    # pwsh writes host caches under HOME even with -NoProfile; exclude only those runtime paths.
    $powerShellCaches = @(
        (Join-Path $Root '.cache/powershell'),
        (Join-Path $Root '.local/share/powershell')
    )
    $cacheParents = @(
        (Join-Path $Root '.cache'), (Join-Path $Root '.local'), (Join-Path $Root '.local/share')
    )
    return @(Get-ChildItem -LiteralPath $Root -Force -Recurse | Where-Object {
        $path = $_.FullName
        $isCacheParent = $_.PSIsContainer -and ($cacheParents | Where-Object { $path.Equals($_, [StringComparison]::OrdinalIgnoreCase) })
        $isPowerShellCache = $powerShellCaches | Where-Object { $path.Equals($_, [StringComparison]::OrdinalIgnoreCase) -or $path.StartsWith(($_ + [IO.Path]::DirectorySeparatorChar), [StringComparison]::OrdinalIgnoreCase) }
        -not $isCacheParent -and -not $isPowerShellCache
    } | ForEach-Object {
        $relative = $_.FullName.Substring($Root.Length + 1)
        $length = if ($_.PSIsContainer) { 0 } else { $_.Length }
        "$relative|$($_.Attributes)|$length|$($_.LastWriteTimeUtc.Ticks)"
    } | Sort-Object)
}

try {
    $env:HOME = $tempHome
    $env:USERPROFILE = $tempHome
    $env:PI_CODING_AGENT_DIR = Join-Path $tempHome '.pi/agent'
    $fakeBin = Join-Path $tempHome 'bin'
    $npmRoot = Join-Path $tempHome 'npm-global'
    $npmCalls = Join-Path $tempHome 'npm-calls.log'
    New-Item -ItemType Directory -Force -Path $fakeBin, $npmRoot | Out-Null
    if ($IsWindows) {
        $fakeNpm = Join-Path $fakeBin 'npm.cmd'
        @"
@echo off
if "%~1"=="root" if "%~2"=="-g" echo $npmRoot
if "%~1"=="uninstall" echo invoked>>"$npmCalls" & exit /b 97
exit /b 97
"@ | Set-Content -LiteralPath $fakeNpm -Encoding ascii
    } else {
        $fakeNpm = Join-Path $fakeBin 'npm'
        @"
#!/bin/sh
if [ "`$1" = "root" ] && [ "`$2" = "-g" ]; then printf '%s\\n' '$npmRoot'; exit 0; fi
printf '%s\\n' "`$*" >> '$npmCalls'
exit 97
"@ | Set-Content -LiteralPath $fakeNpm -NoNewline
        [IO.File]::SetUnixFileMode($fakeNpm, [IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite -bor [IO.UnixFileMode]::UserExecute)
    }
    $env:PATH = $fakeBin
    $logDir = Join-Path $repo 'logs'
    $logsBefore = if (Test-Path -LiteralPath $logDir) {
        @(Get-ChildItem -LiteralPath $logDir -File | ForEach-Object { "$($_.Name)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" } | Sort-Object)
    } else { @() }
    $homeBeforeDryRun = Get-HomeSnapshot -Root $tempHome
    $dryRun = Invoke-SetupAi @('-DryRun', '-Only', 'extras,ai-memory')
    Assert-Result $dryRun 0 @(
        'Dry-run installation plan: 2 module(s)',
        'Planned operations (state-dependent actions are UNVERIFIED/PARTIAL):',
        'ai-memory: download and run the pinned installer',
        'extras: stage design-taste-frontend, humanizer, and heroui-react safely, install them to ~/.agents/skills, and link them to Pi/Claude/Codex/OpenCode/Gemini/Antigravity; update HyperFrames skills; install Impeccable globally with hooks disabled; install typescript-express-starter and @alibaba-group/open-code-review globally; copy pinned CLI-Anything assets into the Pi extension directory',
        'No installations were run or verified; no files, environment, registry, tasks, or processes were changed.'
    )
    if ($dryRun.Output.IndexOf('ai-memory') -gt $dryRun.Output.IndexOf('extras')) {
        throw 'Dry-run selection did not follow module order.'
    }

    $allPlan = Invoke-SetupAi @('-DryRun', '-All')
    Assert-Result $allPlan 0 @(
        'Dry-run installation plan: 21 module(s)',
        'base: install Windows system packages through winget',
        'rotator: install the CLI, register its scheduled task, and start the gateway if it is down',
        'dotenv: skip because dotenv setup is Linux-only',
        'extras: stage design-taste-frontend, humanizer, and heroui-react safely, install them to ~/.agents/skills, and link them to Pi/Claude/Codex/OpenCode/Gemini/Antigravity; update HyperFrames skills; install Impeccable globally with hooks disabled; install typescript-express-starter and @alibaba-group/open-code-review globally; copy pinned CLI-Anything assets into the Pi extension directory'
    )
    foreach ($module in @('base','node','bun','pi','dotenv','ai-memory','lazyvim','pi-packages','go','ee','skills','pi-workflows','herdr','claude-code','codex','antigravity','opencode','gentle-ai','cockpit','rotator','extras')) {
        if (-not $allPlan.Output.Contains("  ${module}:")) { throw "Dry-run plan has no planned operations for '$module'.`n$($allPlan.Output)" }
    }
    if (-not $allPlan.Output.Contains('No state-dependent actions were checked; their effects remain UNVERIFIED/PARTIAL.')) {
        throw "Dry-run did not identify unverified state-dependent actions:`n$($allPlan.Output)"
    }
    $homeAfterDryRun = Get-HomeSnapshot -Root $tempHome
    $homeDelta = @(Compare-Object $homeBeforeDryRun $homeAfterDryRun)
    if ($homeDelta.Count -gt 0) { throw "Dry-run changed files under the temporary HOME: $($homeDelta | Out-String)" }

    $allUninstallInventory = Invoke-SetupAi @('-Uninstall', '-DryRun', '-All')
    Assert-Result $allUninstallInventory 0 @(
        'Uninstall inventory:',
        'Declared NOT covered (left in place):',
        'not-covered',
        'shell',
        'Rotator data, scheduled tasks, and running processes are never inspected or changed.',
        'HyperFrames skill updates, Impeccable files, and Gentle AI MCP/configuration effects are not removed.'
    )
    foreach ($module in @('base','node','bun','pi','dotenv','ai-memory','lazyvim','pi-packages','go','ee','skills','pi-workflows','herdr','claude-code','codex','antigravity','opencode','gentle-ai','cockpit','rotator','extras','shell')) {
        $rowPattern = '(?m)^\s*' + [regex]::Escape($module) + '\s+not-covered\s+'
        if ($allUninstallInventory.Output -notmatch $rowPattern) { throw "Uninstall inventory has no explicit not-covered reason for '$module'.`n$($allUninstallInventory.Output)" }
    }
    if (-not $allUninstallInventory.Output.Contains('winget')) { throw 'Uninstall inventory has no explicit package-manager ownership reason.' }

    $invalidSelection = Invoke-SetupAi @('-DryRun', '-Only', 'not-a-module')
    Assert-Result $invalidSelection 2 @('Unknown module: not-a-module')

    $uninstallPlan = Invoke-SetupAi @('-Uninstall', '-DryRun', '-Only', 'extras')
    Assert-Result $uninstallPlan 0 @(
        'Uninstall inventory:',
        'typescript-express-starter',
        '@alibaba-group/open-code-review',
        'destructive',
        'Declared NOT covered (left in place):'
    )

    $confirmation = Invoke-SetupAi @('-Uninstall', '-Only', 'extras')
    Assert-Result $confirmation 2 @('Removal needs -Yes. Destructive entries additionally need -Purge.')

    $ownedSkill = Join-Path $env:HOME '.agents/skills/humanizer'
    $skillMarkers = Join-Path $env:HOME '.agents/skills/.setup-ai-extras'
    New-Item -ItemType Directory -Force -Path $ownedSkill, $skillMarkers | Out-Null
    Set-Content -LiteralPath (Join-Path $ownedSkill 'SKILL.md') -Value 'fixture'
    Set-Content -LiteralPath (Join-Path $skillMarkers 'humanizer') -Value 'setup-ai extras blader/humanizer humanizer' -NoNewline
    $ownedLink = Join-Path $env:HOME '.claude/skills/humanizer'
    $foreignLink = Join-Path $env:HOME '.codex/skills/humanizer'
    $foreignBacking = Join-Path $env:HOME 'foreign-humanizer'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ownedLink), (Split-Path -Parent $foreignLink), $foreignBacking | Out-Null
    $linkCreated = $false
    try {
        $linkType = if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }
        New-Item -ItemType $linkType -Path $ownedLink -Target $ownedSkill -ErrorAction Stop | Out-Null
        New-Item -ItemType $linkType -Path $foreignLink -Target $foreignBacking -ErrorAction Stop | Out-Null
        $linkCreated = $true
    } catch {
        Write-Host 'SKIP: platform did not permit creating temporary skill-link fixtures.'
    }
    $ownedRemoval = Invoke-SetupAi @('-Uninstall', '-Yes', '-Purge', '-Only', 'extras')
    Assert-Result $ownedRemoval 0 @("removed: $ownedSkill")
    if (Test-Path -LiteralPath $ownedSkill) { throw 'Exact-marker -Yes -Purge did not remove the temporary owned skill.' }
    if ($linkCreated) {
        if (-not $ownedRemoval.Output.Contains("removed: $ownedLink") -or (Get-Item -Force -LiteralPath $ownedLink -ErrorAction SilentlyContinue)) {
            throw "Extras skill link to the removed canonical skill was left behind.`n$($ownedRemoval.Output)"
        }
        if (-not (Get-Item -Force -LiteralPath $foreignLink -ErrorAction SilentlyContinue) -or -not (Test-Path -LiteralPath $foreignBacking)) {
            throw 'A skill link that does not point at the canonical extras skill was removed.'
        }
    }

    $unownedSkill = Join-Path $env:HOME '.agents/skills/design-taste-frontend'
    New-Item -ItemType Directory -Force -Path $unownedSkill | Out-Null
    Set-Content -LiteralPath (Join-Path $unownedSkill 'SKILL.md') -Value 'unowned fixture'
    Set-Content -LiteralPath (Join-Path $skillMarkers 'design-taste-frontend') -Value 'not setup-ai' -NoNewline
    $unownedRemoval = Invoke-SetupAi @('-Uninstall', '-Yes', '-Purge', '-Only', 'extras')
    Assert-Result $unownedRemoval 0 @('skipped (setup-ai ownership or path containment not verified):')
    if (-not (Test-Path -LiteralPath $unownedSkill)) { throw 'Unowned temporary skill was removed.' }

    $reparseTarget = Join-Path $env:PI_CODING_AGENT_DIR 'extensions/cli-anything'
    $reparseBacking = Join-Path $env:HOME 'preserve-cli-anything'
    New-Item -ItemType Directory -Force -Path $reparseBacking, (Split-Path -Parent $reparseTarget) | Out-Null
    Set-Content -LiteralPath (Join-Path $reparseBacking '.setup-ai-owned') -Value 'setup-ai extras CLI-Anything 34f519533bc175d2fe287ab8316b0dd99bb9cc43' -NoNewline
    $reparseCreated = $false
    try {
        $linkType = if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }
        New-Item -ItemType $linkType -Path $reparseTarget -Target $reparseBacking -ErrorAction Stop | Out-Null
        $reparseCreated = $true
    } catch {
        Write-Host 'SKIP: platform did not permit creating a temporary reparse-point fixture.'
    }
    if ($reparseCreated) {
        $reparseRemoval = Invoke-SetupAi @('-Uninstall', '-Yes', '-Purge', '-Only', 'extras')
        Assert-Result $reparseRemoval 0 @("skipped (setup-ai ownership or path containment not verified): $reparseTarget")
        if (-not (Test-Path -LiteralPath $reparseTarget) -or -not (Test-Path -LiteralPath (Join-Path $reparseBacking '.setup-ai-owned'))) {
            throw 'Reparse-point target or its backing fixture was altered.'
        }
    }

    if (Test-Path -LiteralPath $npmCalls) { throw 'Lifecycle test invoked npm uninstall instead of staying inside the temporary fixture.' }

    $confirmedEmptySelection = Invoke-SetupAi @('-Uninstall', '-Yes', '-Only', 'ai-memory')
    Assert-Result $confirmedEmptySelection 0 @('Uninstall inventory:', 'Declared NOT covered (left in place):')

    $aimemBin = Join-Path $env:HOME '.local/bin/aimem'
    $aimemShare = Join-Path $env:HOME '.local/share/ai-memory-kit'
    $aimemNeighbor = Join-Path $env:HOME '.local/share/keep-me.txt'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $aimemBin), $aimemShare | Out-Null
    Set-Content -LiteralPath $aimemBin -Value 'fixture'
    Set-Content -LiteralPath $aimemNeighbor -Value 'keep'
    $aimemRemoval = Invoke-SetupAi @('-Uninstall', '-Yes', '-Only', 'ai-memory')
    Assert-Result $aimemRemoval 0 @("removed: $aimemBin", "removed: $aimemShare")
    if ((Test-Path -LiteralPath $aimemBin) -or (Test-Path -LiteralPath $aimemShare) -or -not (Test-Path -LiteralPath $aimemNeighbor)) {
        throw 'ai-memory uninstall did not remove exactly its own paths.'
    }

    $purgeWithoutUninstall = Invoke-SetupAi @('-Purge')
    Assert-Result $purgeWithoutUninstall 2 @('-Purge is only valid with -Uninstall.')

    $logsAfter = if (Test-Path -LiteralPath $logDir) {
        @(Get-ChildItem -LiteralPath $logDir -File | ForEach-Object { "$($_.Name)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" } | Sort-Object)
    } else { @() }
    if (Compare-Object $logsBefore $logsAfter) { throw 'Lifecycle planning changed persistent log files.' }

    Write-Host 'PASS: PowerShell dry-run and uninstall lifecycle'
} finally {
    $env:HOME = $oldHome
    $env:USERPROFILE = $oldProfile
    $env:PATH = $oldPath
    $env:PI_CODING_AGENT_DIR = $oldPiAgentDir
    if (Test-Path -LiteralPath $tempHome) { Remove-Item -LiteralPath $tempHome -Recurse -Force -ErrorAction Stop }
}
