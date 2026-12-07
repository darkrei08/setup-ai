$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Add-NodeDirectoriesToPath'
}, $true))
if ($functions.Count -ne 1) { throw 'Expected exactly one Add-NodeDirectoriesToPath function in setup-ai.ps1.' }
. ([scriptblock]::Create($functions[0].Extent.Text))

$root = Join-Path ([System.IO.Path]::GetTempPath()) ('setup-ai-node-path-' + [Guid]::NewGuid().ToString('N'))
$programFiles = Join-Path $root 'program-files'
$appData = Join-Path $root 'appdata'
New-Item -ItemType Directory -Force -Path (Join-Path $programFiles 'nodejs') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $appData 'npm') | Out-Null
$nodeDir = Join-Path $programFiles 'nodejs'
$npmDir = Join-Path $appData 'npm'

$previousProgramFiles = $env:ProgramFiles
$previousAppData = $env:APPDATA
$previousPath = $env:Path
try {
    $env:ProgramFiles = $programFiles
    $env:APPDATA = $appData
    $env:Path = '/usr/bin'

    Add-NodeDirectoriesToPath
    $entries = @($env:Path -split ';')
    if ($entries -notcontains $nodeDir) { throw 'The Node.js install directory was not added to PATH.' }
    if ($entries -notcontains $npmDir) { throw 'The npm shim directory was not added to PATH.' }

    # A second call must not duplicate the entries.
    Add-NodeDirectoriesToPath
    $after = @($env:Path -split ';')
    if ($after.Count -ne $entries.Count) { throw "Repeated calls changed PATH size from $($entries.Count) to $($after.Count)." }

    # Missing directories are skipped instead of inserted as dead entries.
    $env:Path = '/usr/bin'
    $env:ProgramFiles = Join-Path $root 'missing'
    Add-NodeDirectoriesToPath
    $missingEntries = @($env:Path -split ';')
    if ($missingEntries -contains (Join-Path (Join-Path $root 'missing') 'nodejs')) {
        throw 'A nonexistent Node.js directory was added to PATH.'
    }
    if ($missingEntries -notcontains $npmDir) { throw 'The existing npm directory was dropped when the Node.js directory was missing.' }
} finally {
    $env:ProgramFiles = $previousProgramFiles
    $env:APPDATA = $previousAppData
    $env:Path = $previousPath
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

'Node PATH checks passed.'
