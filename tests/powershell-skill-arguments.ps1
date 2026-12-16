$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'New-SkillInstallArguments'
}, $true))
if ($functions.Count -ne 1) { throw 'Expected exactly one New-SkillInstallArguments function in setup-ai.ps1.' }
. ([scriptblock]::Create($functions[0].Extent.Text))

$skills = @('triage', 'grill-me', 'grilling')
$args = @(New-SkillInstallArguments -Source 'mattpocock/skills' -Skills $skills -Agent 'pi')

# Each skill name must be its own argument: a joined "triage grill-me grilling" is read
# by the CLI as one name and matches nothing.
foreach ($name in $skills) {
    if ($args -notcontains $name) { throw "Skill $name is not a standalone argument." }
}
if (@($args | Where-Object { $_ -match '\s' -and $_ -match 'grill' }).Count -ne 0) {
    throw 'Skill names were joined into one argument.'
}
if ($args -join ' ' -match '--skill triage grill-me grilling --global') {
    # correct shape, keep asserting the rest
} else {
    throw "Unexpected argument order: $($args -join ' ')"
}
if ($args -notcontains '--global' -or $args -notcontains '--copy' -or $args -notcontains 'pi') {
    throw 'Required flags are missing from the generated arguments.'
}

$single = @(New-SkillInstallArguments -Source 'herdrdev/herdr' -Skills @('herdr') -Agent 'claude-code')
if ($single -join ' ' -notmatch '--skill herdr --global --agent claude-code') {
    throw "Single-skill arguments look wrong: $($single -join ' ')"
}

# A space-separated string is split, so a registry entry with one string still works.
$fromString = @(New-SkillInstallArguments -Source 'x/y' -Skills @('triage grill-me') -Agent 'pi')
if (($fromString -notcontains 'triage') -or ($fromString -notcontains 'grill-me')) {
    throw "A space-separated skill string was not split: $($fromString -join ' ')"
}

# Multiple agents ride one invocation as repeated --agent flags (upstream supported):
# one fetch per source instead of one per agent.
$multi = @(New-SkillInstallArguments -Source 'mattpocock/skills' -Skills $skills -Agent @('pi', 'claude-code', 'codex'))
$joined = $multi -join ' '
if ($joined -notmatch '--agent pi --agent claude-code --agent codex --copy') {
    throw "Multi-agent arguments look wrong: $joined"
}
if (@($multi | Where-Object { $_ -eq '--agent' }).Count -ne 3) {
    throw "Expected three --agent flags: $joined"
}

'Skill argument checks passed.'
