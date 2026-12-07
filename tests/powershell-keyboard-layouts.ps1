$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Set-KeyboardLayouts'
}, $true))
if ($functions.Count -ne 1) { throw 'Expected exactly one Set-KeyboardLayouts function in setup-ai.ps1.' }
. ([scriptblock]::Create($functions[0].Extent.Text))

$script:Logs = @()
function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '')
    $script:Logs += [pscustomobject]@{ Level = $Level; Event = $Event; Message = $Message }
}

$script:FakeTags = @()
$script:FakeSetCalls = 0
$script:FakeSetTags = @()
$script:FakeThrow = $false
function Get-WinUserLanguageList {
    if ($script:FakeThrow) { throw 'language API unavailable' }
    $list = New-Object System.Collections.ArrayList
    foreach ($tag in $script:FakeTags) { [void]$list.Add([pscustomobject]@{ LanguageTag = $tag }) }
    Write-Output -NoEnumerate $list
}
function Set-WinUserLanguageList {
    param($LanguageList, [switch]$Force)
    $script:FakeSetCalls++
    $script:FakeSetTags = @($LanguageList | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.LanguageTag } })
}

# Both layouts already there: nothing to change.
$script:FakeTags = @('en-US', 'it-IT')
$script:Logs = @()
Set-KeyboardLayouts
if ($script:FakeSetCalls -ne 0) { throw "Set-WinUserLanguageList was called $($script:FakeSetCalls) time(s) although both layouts were present." }
if (@($script:Logs | Where-Object { $_.Event -eq 'already_present' }).Count -ne 1) {
    throw 'A no-op keyboard layout run was not reported as already_present.'
}

# Italian missing: it must be added and the existing default preserved first.
$script:FakeTags = @('en-US')
$script:Logs = @()
$script:FakeSetCalls = 0
Set-KeyboardLayouts
if ($script:FakeSetCalls -ne 1) { throw "Expected one Set-WinUserLanguageList call; got $($script:FakeSetCalls)." }
if ($script:FakeSetTags.Count -ne 2 -or $script:FakeSetTags[0] -ne 'en-US' -or $script:FakeSetTags[1] -ne 'it-IT') {
    throw "Unexpected language list written: $($script:FakeSetTags -join ',')."
}
if (@($script:Logs | Where-Object { $_.Event -eq 'step_ok' }).Count -ne 1) {
    throw 'Adding a missing input language was not logged.'
}

# A restricted host (Server Core, SYSTEM context) must degrade to WARN, never fail the module.
$script:FakeThrow = $true
$script:Logs = @()
$failed = $false
try { Set-KeyboardLayouts } catch { $failed = $true }
if ($failed) { throw 'An unavailable language API failed the module instead of warning.' }
if (@($script:Logs | Where-Object { $_.Level -eq 'WARN' -and $_.Event -eq 'keyboard_layouts_unavailable' }).Count -ne 1) {
    throw 'An unavailable language API was not reported as a warning.'
}

'Keyboard layout checks passed.'
