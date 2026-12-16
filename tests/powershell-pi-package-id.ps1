# Regression tests for issues #177 and #188 (PowerShell mirror):
# Get-PiPackageId must keep the npm scope, so @other/pi-extensible-workflows
# is not mistaken for the pi-workflows module's pi-extensible-workflows;
# and git/local sources keep their full normalized identity, so an
# unrelated source sharing the basename is not skipped. Only the npm form
# of pi-extensible-workflows maps to the owned id.
# Mirror: tests/pi-package-id.sh.
$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @('Get-PiPackageId')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected Get-PiPackageId in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

function Expect-Id {
    param([string]$Spec, [string]$Want)
    $got = Get-PiPackageId -Spec $Spec
    if ($got -ne $Want) { throw "Get-PiPackageId '$Spec': expected '$Want', got '$got'" }
    Write-Host "ok: $Spec -> $got"
}

function Expect-Not {
    param([string]$Spec, [string]$Other)
    $got = Get-PiPackageId -Spec $Spec
    $otherGot = Get-PiPackageId -Spec $Other
    if ($got -eq $otherGot) { throw "Get-PiPackageId '$Spec' collides with '$Other' ('$got')" }
    Write-Host "ok: $Spec -> $got (distinct from $Other)"
}

$intended = 'npm:pi-extensible-workflows'

# Unscoped npm specs keep the pre-fix id.
Expect-Id $intended 'pi-extensible-workflows'
Expect-Id 'npm:pi-extensible-workflows@1.2.3' 'pi-extensible-workflows'
Expect-Id 'npm:plain@version' 'plain'

# Scoped npm specs keep the scope, with or without a version suffix.
Expect-Id 'npm:@other/pi-extensible-workflows' '@other/pi-extensible-workflows'
Expect-Id 'npm:@other/pi-extensible-workflows@1.2.3' '@other/pi-extensible-workflows'
Expect-Id 'npm:@scope/name@version' '@scope/name'
# A bare @scope/name has no npm: prefix, so it stays a local path,
# exactly as Get-PiPackageIdentity treats it.
Expect-Id '@scope/name@version' 'local:@scope/name'

# Same basename under different scopes never collides, nor with the unscoped name.
Expect-Not 'npm:@other/pi-extensible-workflows' $intended
Expect-Not 'npm:@a/pkg' 'npm:@b/pkg'
Expect-Not 'npm:@a/pkg' 'npm:pkg'

# Git and local sources keep their full normalized identity, so they never
# collide with the owned npm id merely by sharing the basename (#188).
Expect-Id 'git:github.com/owner/repo@feat/branch' 'git:github.com/owner/repo'
Expect-Id 'git:github.com/owner/pi-extensible-workflows@main' 'git:github.com/owner/pi-extensible-workflows'
Expect-Id 'git:https://github.com/owner/repo.git#v1' 'git:https://github.com/owner/repo'
Expect-Id 'github:owner/repo' 'git:owner/repo'
Expect-Id 'C:\git\pi-extensible-workflows' 'local:C:/git/pi-extensible-workflows'
Expect-Id 'C:\git\pi-extensible-workflows\' 'local:C:/git/pi-extensible-workflows'
$homeNorm = $HOME.Replace('\', '/')
Expect-Id '~/git/pi-extensible-workflows' "local:$homeNorm/git/pi-extensible-workflows"
Expect-Not '/home/dev/work/pi-extensible-workflows' $intended
Expect-Not 'git:github.com/someone-else/pi-extensible-workflows' $intended
Expect-Not 'git:github.com/darkrei08/pi-extensible-workflows' $intended

Write-Host 'PASS: powershell pi-package-id tests passed successfully.'
