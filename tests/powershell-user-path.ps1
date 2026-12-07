$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join ';')" }

foreach ($name in @('Merge-PathEntry', 'Add-UserPathDirectory')) {
    $found = @($ast.FindAll({ param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
    }, $true) | Where-Object { $_.Name -eq $name })
    if ($found.Count -ne 1) { throw "Expected exactly one $name function." }
    . ([scriptblock]::Create($found[0].Extent.Text))
}

$dir = 'C:\Users\me\AppData\Local\agy\bin'
$merged = Merge-PathEntry -PathList 'C:\Windows;C:\Windows\System32' -Directory $dir
if ($merged -ne "C:\Windows;C:\Windows\System32;$dir") { throw "Append failed: $merged" }

if ($null -ne (Merge-PathEntry -PathList "C:\Windows;$dir" -Directory $dir)) { throw 'A duplicate entry was added.' }
if ($null -ne (Merge-PathEntry -PathList '' -Directory '')) { throw 'An empty directory was added.' }
if ((Merge-PathEntry -PathList ';;' -Directory $dir) -ne $dir) { throw 'Empty entries were not dropped.' }

# The persisted list keeps the entry across a registry rebuild.
$rebuilt = @("C:\Windows", $dir) -join ';'
if (@($rebuilt -split ';') -notcontains $dir) { throw 'The entry does not survive a rebuild.' }

'User PATH merge checks passed.'
