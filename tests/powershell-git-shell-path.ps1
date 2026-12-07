$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Add-GitShellToPath'
}, $true))
if ($functions.Count -ne 1) { throw 'Expected exactly one Add-GitShellToPath function in setup-ai.ps1.' }
. ([scriptblock]::Create($functions[0].Extent.Text))

$root = Join-Path ([System.IO.Path]::GetTempPath()) ('setup-ai-git-shell-' + [Guid]::NewGuid().ToString('N'))
$programFiles = Join-Path $root 'program-files'
New-Item -ItemType Directory -Force -Path (Join-Path $programFiles 'Git\usr\bin') | Out-Null
$usrBin = Join-Path $programFiles 'Git\usr\bin'

$previousProgramFiles = $env:ProgramFiles
$previousPath = $env:Path
try {
    $env:ProgramFiles = $programFiles
    $env:Path = 'C:\Program Files\Git\cmd'

    Add-GitShellToPath
    $entries = @($env:Path -split ';')
    if ($entries -notcontains $usrBin) { throw 'Git usr\bin was not added to PATH.' }

    Add-GitShellToPath
    $after = @($env:Path -split ';')
    if ($after.Count -ne $entries.Count) { throw "Repeated calls changed PATH size from $($entries.Count) to $($after.Count)." }

    # Git\bin is absent here: it must be skipped, not inserted as a dead entry.
    if ($entries -contains (Join-Path $programFiles 'Git\bin')) { throw 'A nonexistent Git bin directory was added to PATH.' }

    # Without Git installed nothing changes.
    $before = $env:Path
    $env:ProgramFiles = Join-Path $root 'missing'
    Add-GitShellToPath
    if ($env:Path -ne $before) { throw 'PATH changed although no Git installation exists.' }
} finally {
    $env:ProgramFiles = $previousProgramFiles
    $env:Path = $previousPath
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

'Git shell PATH checks passed.'
