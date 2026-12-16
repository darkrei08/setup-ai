$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

$functionNames = @('Get-ToolPathDirectories', 'Add-ToolDirectoriesToPath', 'Update-SessionPath')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected the tool PATH helpers and Update-SessionPath in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$root = Join-Path ([System.IO.Path]::GetTempPath()) ('setup-ai-session-path-' + [Guid]::NewGuid().ToString('N'))
$programFiles = Join-Path $root 'program-files'
$appData = Join-Path $root 'appdata'
New-Item -ItemType Directory -Force -Path (Join-Path $programFiles 'nodejs') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $programFiles 'Git\usr\bin') | Out-Null
$nodeDir = Join-Path $programFiles 'nodejs'
$gitUsrBin = Join-Path $programFiles 'Git\usr\bin'
$gitBin = Join-Path $programFiles 'Git\bin'
$npmDir = Join-Path $appData 'npm'
New-Item -ItemType Directory -Force -Path $npmDir | Out-Null

$previousProgramFiles = $env:ProgramFiles
$previousAppData = $env:APPDATA
$previousPath = $env:Path
try {
    $env:ProgramFiles = $programFiles
    $env:APPDATA = $appData

    $dirs = @(Get-ToolPathDirectories)
    foreach ($expected in @($nodeDir, $gitUsrBin, $gitBin, $npmDir)) {
        if ($dirs -notcontains $expected) { throw "Get-ToolPathDirectories missed $expected." }
    }

    $env:Path = '/usr/bin'
    Add-ToolDirectoriesToPath -Directory $dirs
    $entries = @($env:Path -split ';')
    foreach ($present in @($nodeDir, $gitUsrBin, $npmDir)) {
        if ($entries -notcontains $present) { throw "Add-ToolDirectoriesToPath did not add $present." }
    }
    # Git\bin does not exist here and must not become a dead entry.
    if ($entries -contains $gitBin) { throw 'A nonexistent directory was added to PATH.' }

    Add-ToolDirectoriesToPath -Directory $dirs
    $after = @($env:Path -split ';')
    if ($after.Count -ne $entries.Count) { throw "Repeated calls changed PATH size from $($entries.Count) to $($after.Count)." }
    # Tool directories go last so system tools (System32 tar.exe) keep precedence.
    if ($after[0] -ne '/usr/bin') { throw "Tool directories were prepended: PATH starts with $($after[0])." }

    # Update-SessionPath rebuilds PATH from the registry; the tool directories must survive.
    $env:Path = 'C:\Windows'
    Update-SessionPath
    $rebuilt = @($env:Path -split ';')
    foreach ($survivor in @($nodeDir, $gitUsrBin, $npmDir)) {
        if ($rebuilt -notcontains $survivor) { throw "Update-SessionPath dropped $survivor." }
    }
} finally {
    $env:ProgramFiles = $previousProgramFiles
    $env:APPDATA = $previousAppData
    $env:Path = $previousPath
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

'Session PATH checks passed.'
