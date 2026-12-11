# Regression test for issue #190 (PowerShell mirror): a partial LLMLingua
# venv (directory and pyvenv.cfg present, Scripts\python.exe missing) must
# be recreated with `uv venv --clear` instead of failing forever with
# 'A virtual environment already exists'. --clear is used ONLY in that
# guard; a healthy venv keeps the verified-runtime early return, and a
# fresh prefix creates without it. The fake uv/python on PATH are /bin/sh
# scripts, so this runs on Unix pwsh hosts only.
# Mirror: tests/llmlingua-venv.sh.
$ErrorActionPreference = 'Stop'

if ($IsWindows) {
    Write-Host 'SKIP: powershell-llmlingua-venv uses /bin/sh fakes (Unix pwsh only)'
    return
}

$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @('Mod-Llmlingua')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected Mod-Llmlingua in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$script:LogEvents = @()
function Write-Log {
    param([string]$Level, [string]$Phase, [string]$Event, [string]$Message, [int]$ReturnCode = 0, [string]$Meta = '')
    $script:LogEvents += [pscustomobject]@{ Level = $Level; Phase = $Phase; Event = $Event; Message = $Message; Meta = $Meta }
}
function Ensure-Uv {}
function Invoke-Step {
    param([string]$Phase, [scriptblock]$Action, [switch]$Optional, [switch]$Verify, [string]$Step = '', [string]$CaptureOutput = '')
    try {
        $global:LASTEXITCODE = 0
        & $Action
        if ($global:LASTEXITCODE -ne 0) { throw "Native command exited with code $global:LASTEXITCODE" }
        return $true
    } catch {
        if ($Optional) { return $false }
        throw
    }
}

$LlmlinguaVersion = '0.2.2'
$LlmlinguaTorchVersion = '2.6.0+cpu'
$LlmlinguaPythonVersion = '3.12'
$LlmlinguaCpuIndexUrl = 'https://download.pytorch.org/whl/cpu'
$LlmlinguaPypiIndexUrl = 'https://pypi.org/simple'
$script:LlmlinguaPrefix = $null

$work = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-llmlingua-venv-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $work | Out-Null
$savedPath = $env:PATH

$fakePython = Join-Path $work 'fake-python'
[IO.File]::WriteAllText($fakePython, @"
#!/bin/sh
here=`$(dirname -- "`$0")
if [ -f "`${here}/../.installed" ] || [ -f "`${here}/.installed" ]; then
    printf '2.6.0+cpu\n'
    exit 0
fi
exit 1
"@)
& /bin/chmod +x $fakePython
$env:FAKE_PY_TEMPLATE = $fakePython
$env:FAKE_TORCH_VERSION = $LlmlinguaTorchVersion

function New-FakeCase {
    param([string]$Name, [string]$Kind)
    $dir = Join-Path $work $Name
    New-Item -ItemType Directory -Force -Path "$dir/bin", "$dir/prefix" | Out-Null
    $uv = @'
#!/bin/sh
printf 'uv %s\n' "$*" >> "${UV_LOG:?}"
if [ "$1" = "venv" ]; then
    clear=0
    for a in "$@"; do
        [ "$a" = "--clear" ] && clear=1
    done
    target=""
    for target; do :; done
    if [ -d "$target" ] && [ "$clear" != "1" ]; then
        printf 'error: A virtual environment already exists at: %s\n' "$target" >&2
        exit 2
    fi
    mkdir -p "$target/Scripts"
    printf 'home = /fake\nuv = 0.12.19\n' > "$target/pyvenv.cfg"
    cp "${FAKE_PY_TEMPLATE:?}" "$target/Scripts\python.exe"
    cp "${FAKE_PY_TEMPLATE:?}" "$target/Scripts/python.exe"
    chmod +x "$target/Scripts\python.exe" "$target/Scripts/python.exe"
    exit 0
fi
if [ "$1" = "pip" ] && [ "$2" = "install" ]; then
    dry=0
    py=""
    prev=""
    for a in "$@"; do
        if [ "$prev" = "--python" ]; then py="$a"; fi
        [ "$a" = "--dry-run" ] && dry=1
        prev="$a"
    done
    if [ "$dry" = "1" ]; then
        printf ' + torch==%s\n' "${FAKE_TORCH_VERSION:?}"
        exit 0
    fi
    for d in "$(dirname -- "$py")" "$(dirname -- "$(dirname -- "$py")")"; do
        if [ -d "$d" ]; then touch "$d/.installed"; fi
    done
    exit 0
fi
exit 0
'@
    [IO.File]::WriteAllText("$dir/bin/uv", $uv)
    & /bin/chmod +x "$dir/bin/uv"
    $venv = Join-Path "$dir/prefix" 'venv'
    switch ($Kind) {
        'partial' {
            New-Item -ItemType Directory -Force -Path $venv | Out-Null
            [IO.File]::WriteAllText((Join-Path $venv 'pyvenv.cfg'), "home = /fake`nuv = 0.12.19`n")
        }
        'healthy' {
            New-Item -ItemType Directory -Force -Path $venv | Out-Null
            [IO.File]::WriteAllText((Join-Path $venv 'pyvenv.cfg'), "home = /fake`nuv = 0.12.19`n")
            New-Item -ItemType Directory -Force -Path (Join-Path $venv 'Scripts') | Out-Null
            $pyForward = Join-Path $venv 'Scripts/python.exe'
            Copy-Item -LiteralPath $fakePython -Destination $pyForward
            & /bin/chmod +x $pyForward
            New-Item -ItemType File -Force -Path (Join-Path $venv '.installed') | Out-Null
        }
        'fresh' {}
        'nonvenv' {
            New-Item -ItemType Directory -Force -Path $venv | Out-Null
            [IO.File]::WriteAllText((Join-Path $venv 'keepme.txt'), "keep me`n")
        }
        default { throw "unknown case kind $Kind" }
    }
    return $dir
}

function Invoke-Case {
    param([string]$Dir)
    $script:LogEvents = @()
    $env:PATH = "$Dir/bin:/usr/bin:/bin"
    $env:UV_LOG = "$Dir/uv.log"
    [IO.File]::WriteAllText("$Dir/uv.log", '')
    $script:LlmlinguaPrefix = "$Dir/prefix"
    $null = Mod-Llmlingua
}

function Assert-LogContains {
    param([string]$Dir, [string]$Label, [string]$Needle)
    $log = [IO.File]::ReadAllText("$Dir/uv.log")
    if (-not $log.Contains($Needle)) { throw "$Label : expected uv log to contain '$Needle', got: $log" }
    Write-Host "ok: $Label"
}

function Assert-LogNotContains {
    param([string]$Dir, [string]$Label, [string]$Needle)
    $log = [IO.File]::ReadAllText("$Dir/uv.log")
    if ($log.Contains($Needle)) { throw "$Label : unexpected '$Needle' in uv log: $log" }
    Write-Host "ok: $Label"
}

function Assert-EventContains {
    param([string]$Label, [string]$Needle)
    $text = ($script:LogEvents | ForEach-Object { "$($_.Event) $($_.Message)" }) -join "`n"
    if (-not $text.Contains($Needle)) { throw "$Label : expected event containing '$Needle', got: $text" }
    Write-Host "ok: $Label"
}

try {
    # Partial venv: recreated with --clear, then install proceeds and verifies.
    $partial = New-FakeCase 'partial' 'partial'
    Invoke-Case $partial
    Assert-LogContains $partial 'partial: uv venv --clear used' 'uv venv --clear'
    Assert-LogContains $partial 'partial: install proceeded after recreate' 'uv pip install --python'
    Assert-EventContains 'partial: installed and verified' 'Installed and verified CPU-only LLMLingua'
    $partialPython = Join-Path "$partial/prefix/venv" 'Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $partialPython -PathType Leaf)) { throw 'partial: Scripts\python.exe still missing after recreate' }
    Write-Host 'ok: partial: Scripts\python.exe recreated'

    # Healthy venv: verified-runtime early return, no recreation, no install.
    $healthy = New-FakeCase 'healthy' 'healthy'
    Invoke-Case $healthy
    Assert-EventContains 'healthy: verified-runtime early return' 'runtime_verified Existing CPU-only LLMLingua environment verified'
    Assert-LogNotContains $healthy 'healthy: no uv venv recreation (no --clear wipe)' 'uv venv'
    Assert-LogNotContains $healthy 'healthy: no pip install' 'uv pip install'

    # Fresh prefix: plain uv venv without --clear, then proceeds.
    $fresh = New-FakeCase 'fresh' 'fresh'
    Invoke-Case $fresh
    Assert-LogContains $fresh 'fresh: plain uv venv created' 'uv venv --python'
    Assert-LogNotContains $fresh 'fresh: --clear not used without existing dir' 'uv venv --clear'
    Assert-EventContains 'fresh: installed and verified' 'Installed and verified CPU-only LLMLingua'

    # Non-venv directory at the venv path: --clear must never run (it would
    # delete unrelated user files); plain uv venv fails as before instead.
    $nonvenv = New-FakeCase 'nonvenv' 'nonvenv'
    $threw = $false
    try { Invoke-Case $nonvenv } catch { $threw = $true }
    if (-not $threw) { throw 'nonvenv: expected failure from plain uv venv' }
    Write-Host 'ok: nonvenv: module fails instead of clearing'
    Assert-LogNotContains $nonvenv 'nonvenv: --clear never used on a non-venv directory' 'uv venv --clear'
    Assert-LogContains $nonvenv 'nonvenv: plain uv venv attempted' 'uv venv --python'
    if (-not (Test-Path -LiteralPath (Join-Path "$nonvenv/prefix/venv" 'keepme.txt') -PathType Leaf)) { throw 'nonvenv: unrelated file was deleted' }
    Write-Host 'ok: nonvenv: unrelated files untouched'

    Write-Host 'PASS: powershell llmlingua-venv tests passed successfully.'
} finally {
    $env:PATH = $savedPath
    Remove-Item -Recurse -Force -LiteralPath $work -ErrorAction SilentlyContinue
}
