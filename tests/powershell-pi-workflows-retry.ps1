# Regression tests for issues #175 and #191 (PowerShell mirror): every
# INSTALLED pi-extensible-workflows copy must prove the transient-rename
# retry AND carry the selected version. An installed copy (anchored by its
# exact <root>/node_modules/<pkg>/package.json) that lacks dist/src/io.js,
# the retry marker, or the expected version must fail even when another
# root passes. Roots with no installed copy (stale artifacts) never count.
$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @('Test-TransientRenameMarker', 'Assert-TransientRenameRetry', 'Verify-PiWorkflowsRetry')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected transient-rename retry functions in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$PiWorkflowsRetryMarker = 'renameWithRetry'
$script:LogEvents = @()
function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '')
    $script:LogEvents += [pscustomobject]@{ Level = $Level; Phase = $Phase; Event = $Event; Message = $Message; Meta = $Meta }
}

function New-Root {
    param([string]$Name, [string]$Kind)
    $root = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-retry-' + $Name + '-' + [Guid]::NewGuid().ToString('N'))
    $pkg = Join-Path $root 'node_modules/pi-extensible-workflows'
    $ioDir = Join-Path $pkg 'dist/src'
    New-Item -ItemType Directory -Force -Path $ioDir | Out-Null
    if ($Kind -in @('complete', 'missing-io', 'no-marker')) {
        Set-Content -LiteralPath (Join-Path $pkg 'package.json') -Value '{"name":"pi-extensible-workflows","version":"1.0.0"}'
    }
    if ($Kind -eq 'wrong-version') {
        Set-Content -LiteralPath (Join-Path $pkg 'package.json') -Value '{"name":"pi-extensible-workflows","version":"0.0.1"}'
    }
    if ($Kind -in @('complete', 'wrong-version')) { Set-Content -LiteralPath (Join-Path $ioDir 'io.js') -Value 'renameWithRetry();' }
    if ($Kind -eq 'no-marker' -or $Kind -eq 'stale') { Set-Content -LiteralPath (Join-Path $ioDir 'io.js') -Value 'bare rename();' }
    return $root
}

$script:FixtureRoots = @()
function Expect {
    param([string]$Label, [bool]$WantPass, [string[]]$Roots)
    try {
        $null = Verify-PiWorkflowsRetry -ExpectedVersion '1.0.0' -Roots $Roots
        $gotPass = $true
    } catch {
        $gotPass = $false
    }
    if ($gotPass -ne $WantPass) { throw "$Label : expected pass=$WantPass got pass=$gotPass" }
    Write-Host "ok: $Label"
}

$good = New-Root 'good' 'complete'; $script:FixtureRoots += $good
$good2 = New-Root 'good2' 'complete'; $script:FixtureRoots += $good2
$badIo = New-Root 'bad-io' 'missing-io'; $script:FixtureRoots += $badIo
$badMarker = New-Root 'bad-marker' 'no-marker'; $script:FixtureRoots += $badMarker
$wrongVersion = New-Root 'wrong-version' 'wrong-version'; $script:FixtureRoots += $wrongVersion
$stale = New-Root 'stale' 'stale'; $script:FixtureRoots += $stale
$empty = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-retry-empty-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $empty | Out-Null
$script:FixtureRoots += $empty

try {
    Expect 'mixed roots (complete + installed, io.js missing)' $false @($good, $badIo)
    Expect 'all complete' $true @($good, $good2)
    Expect 'single installed, io.js missing' $false @($badIo)
    Expect 'single installed, marker missing' $false @($badMarker)
    Expect 'no installed copies (empty + stale only)' $true @($empty, $stale)
    Expect 'complete beside stale markerless artifact' $true @($good, $stale)
    Expect 'managed root with marker but wrong version' $false @($wrongVersion)
    $mismatch = @($script:LogEvents | Where-Object { $_.Event -eq 'version_mismatch' })
    if ($mismatch.Count -ne 1) { throw "expected one version_mismatch log event, got $($mismatch.Count)" }
    if ($mismatch[0].Meta -notmatch "root=$([regex]::Escape($wrongVersion))" -or $mismatch[0].Meta -notmatch 'expected=1\.0\.0' -or $mismatch[0].Meta -notmatch 'actual=0\.0\.1') {
        throw "version mismatch error does not name root, expected and actual: $($mismatch[0].Meta)"
    }
    Write-Host 'ok: version mismatch error names root, expected and actual'

    Write-Host 'PASS: powershell pi-workflows-retry tests passed successfully.'
} finally {
    foreach ($root in $script:FixtureRoots) {
        Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
    }
}
