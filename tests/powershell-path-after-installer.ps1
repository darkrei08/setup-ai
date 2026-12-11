$ErrorActionPreference = 'Stop'
# #229: Mod-Bun / Mod-Herdr / Mod-Codex must refresh the live session PATH after
# their remote installer returns. The vendor installers update the User PATH
# registry, not the running setup-ai process, so without Update-SessionPath the
# post-install probe reports a false install_missing (verified live on VM 136:
# Bun installed to %USERPROFILE%\.bun\bin, module still failed).
#
# Fixture model (platform-agnostic): a fake remote installer drops the binary
# into a new bin dir and registers that dir in a fake User PATH registry. The
# live session only sees it after Update-SessionPath runs. `bun --version` /
# `codex --version` readbacks are served by shim functions that the
# Update-SessionPath stub defines from the registry dirs — mirroring how the
# real binary becomes resolvable once the living PATH is refreshed. Before the
# fix, Test-Cmd is false and the module throws install_missing instead.

$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$text = Get-Content -Raw -LiteralPath $setup
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

function Get-ModFunctionText {
    param([string]$Name)
    $fns = @($ast.FindAll({ param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $Name
    }, $true))
    if ($fns.Count -ne 1) { throw "Expected exactly one $Name function in setup-ai.ps1." }
    return $fns[0].Extent.Text
}

$script:Logs = @()
function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '')
    $script:Logs += [pscustomobject]@{ Level = $Level; Phase = $Phase; Event = $Event; Message = $Message }
}
function Invoke-Step { param($Phase, $Action, [switch]$Optional, [switch]$Verify) return $true }

$script:RegistryPath = ''
$script:SessionPathDirs = @()
$script:ShimVersions = @{}
function Test-Cmd {
    param([string]$Name)
    # Production: Get-Command over the live PATH. Fixture: only dirs the
    # Update-SessionPath stub has promoted into the session count.
    foreach ($dir in $script:SessionPathDirs) {
        if (-not $dir) { continue }
        foreach ($cand in @($Name, "$Name.exe", "$Name.cmd", "$Name.ps1")) {
            if (Test-Path -LiteralPath (Join-Path $dir $cand)) { return $true }
        }
    }
    return $false
}
function Update-SessionPath {
    $script:SessionPathDirs = @(@($script:RegistryPath -split ';' | Where-Object { $_ }))
    foreach ($name in @($script:ShimVersions.Keys)) {
        $ver = $script:ShimVersions[$name]
        $body = [scriptblock]::Create("Write-Output '$ver'")
        Set-Item -Path "function:global:$name" -Value $body
    }
}

function Reset-Fixture {
    param([string]$BinName, [string]$VersionOutput)
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ("path-after-installer-" + [guid]::NewGuid().ToString('N'))
    $binDir = Join-Path $root 'bin'
    New-Item -ItemType Directory -Force -Path $binDir | Out-Null
    Set-Content -LiteralPath (Join-Path $binDir "$BinName.ps1") -Value "Write-Output '$VersionOutput'" -Encoding ascii
    $script:SessionPathDirs = @()
    $script:RegistryPath = $binDir
    $script:ShimVersions = @{ $BinName = $VersionOutput }
    $script:Logs = @()
    return $root
}

function Assert-Logged {
    param([string]$Phase, [string]$Event)
    $hit = @($script:Logs | Where-Object { $_.Phase -eq $Phase -and $_.Event -eq $Event })
    if ($hit.Count -eq 0) { throw "Expected log $Phase/$Event; got: $(($script:Logs | ForEach-Object { "$($_.Phase)/$($_.Event)" }) -join ', ')" }
}

# --- Mod-Bun ---------------------------------------------------------------
$script:BunVersion = 'bun-v1.4.5'
$script:BunInstallSha256 = 'unused-in-fixture'
. ([scriptblock]::Create((Get-ModFunctionText 'Mod-Bun')))
function Install-PinnedRemoteScript {
    param($Phase, $Url, $Sha256, $Mode, $ScriptArguments)
    if ($Phase -ne 'bun') { throw "unexpected phase $Phase" }
}
$null = Reset-Fixture -BinName 'bun' -VersionOutput 'v1.4.5'
Mod-Bun
Assert-Logged -Phase 'bun' -Event 'installed'
Write-Host 'ok: Mod-Bun resolves bun after installer-only registry PATH update (#229)'

# --- Mod-Herdr --------------------------------------------------------------
$script:HerdrInstall = 'https://example.invalid/herdr.ps1'
$script:HerdrInstallSha256 = 'unused-in-fixture'
. ([scriptblock]::Create((Get-ModFunctionText 'Mod-Herdr')))
function Install-PinnedRemoteScript {
    param($Phase, $Url, $Sha256, $Mode, $ScriptArguments)
    if ($Phase -ne 'herdr') { throw "unexpected phase $Phase" }
}
$null = Reset-Fixture -BinName 'herdr' -VersionOutput 'herdr 0.9.5'
Mod-Herdr
Assert-Logged -Phase 'herdr' -Event 'installed'
Write-Host 'ok: Mod-Herdr resolves herdr after installer-only registry PATH update (#229)'

# --- Mod-Codex --------------------------------------------------------------
$script:CodexVersion = '0.177.1'
$script:CodexInstall = 'https://example.invalid/codex.ps1'
$script:CodexInstallSha256 = 'unused-in-fixture'
. ([scriptblock]::Create((Get-ModFunctionText 'Mod-Codex')))
function Install-PinnedRemoteScript {
    param($Phase, $Url, $Sha256, $Mode, $ScriptArguments)
    if ($Phase -ne 'codex') { throw "unexpected phase $Phase" }
}
$null = Reset-Fixture -BinName 'codex' -VersionOutput 'codex-cli 0.177.1'
Mod-Codex
Assert-Logged -Phase 'codex' -Event 'installed'
Write-Host 'ok: Mod-Codex resolves codex after installer-only registry PATH update (#229)'

Write-Host 'PASS: powershell path-after-installer tests passed successfully (#229).'
