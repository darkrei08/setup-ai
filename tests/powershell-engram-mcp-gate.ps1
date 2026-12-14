$ErrorActionPreference = 'Stop'
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'setup-ai.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw -LiteralPath $setup), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup-ai.ps1 has parse errors: $($parseErrors -join '; ')" }

$functionNames = @('Assert-EngramMcpConvergence', 'Get-PiPackageIdentity')
$functions = @($ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $functionNames
}, $true))
if ($functions.Count -ne $functionNames.Count) { throw 'Expected Assert-EngramMcpConvergence and Get-PiPackageIdentity in setup-ai.ps1.' }
foreach ($functionAst in $functions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

function Write-Log {
    param($Level, $Phase, $Event, $Message, $ReturnCode = 0, $Meta = '')
}
function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERT FAILED: $Message" }
}

$root = Join-Path ([IO.Path]::GetTempPath()) ('setup-ai-engram-gate-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $root | Out-Null
$script:PiAgentDir = $root

function Set-PiVersion {
    param([string]$Version)
    $fakeDir = Join-Path $root 'fakebin'
    New-Item -ItemType Directory -Force -Path $fakeDir | Out-Null
    $cmd = Join-Path $fakeDir 'pi.cmd'
    Set-Content -LiteralPath $cmd -Value "@echo $Version" -Encoding ascii
    $shim = Join-Path $fakeDir 'pi'
    Set-Content -LiteralPath $shim -Value "#!/bin/sh`necho $Version" -Encoding ascii
    if ($IsLinux -or $IsMacOS) { & chmod +x $shim }
    $env:PATH = "$fakeDir$([IO.Path]::PathSeparator)$env:PATH"
}

function Set-Settings {
    param([string]$Json)
    Set-Content -LiteralPath (Join-Path $root 'settings.json') -Value $Json -NoNewline
}

# 1: clean convergence (engram once, no adapter, native pi, mcp servers kept in file)
Set-PiVersion '1.2.3'
Set-Settings '{"packages":["npm:gentle-pi","npm:gentle-engram"]}'
Set-Content -LiteralPath (Join-Path $root 'mcp.json') -Value '{"mcpServers":{"keepme":{}}}' -NoNewline
Assert-EngramMcpConvergence

# 2: retired adapter present under native MCP -> fail
Set-Settings '{"packages":["npm:gentle-pi","npm:gentle-engram","npm:pi-mcp-adapter"]}'
$threw = $false
try { Assert-EngramMcpConvergence } catch { $threw = $_.Exception.Message -match 'retired pi-mcp-adapter' }
Assert-True $threw 'adapter under native MCP must fail'

# 3: duplicate engram -> fail
Set-Settings '{"packages":["npm:gentle-engram","npm:gentle-engram"]}'
$threw = $false
try { Assert-EngramMcpConvergence } catch { $threw = $_.Exception.Message -match 'exactly once' }
Assert-True $threw 'duplicate engram must fail'

# 4: legacy pi (<0.99) with adapter -> tolerated (legacy compatibility)
Set-PiVersion '0.50.0'
Set-Settings '{"packages":["npm:gentle-engram","npm:pi-mcp-adapter"]}'
Assert-EngramMcpConvergence

# 5: malformed mcp.json -> fail
Set-PiVersion '1.2.3'
Set-Settings '{"packages":["npm:gentle-engram"]}'
Set-Content -LiteralPath (Join-Path $root 'mcp.json') -Value '{broken' -NoNewline
$threw = $false
try { Assert-EngramMcpConvergence } catch { $threw = $_.Exception.Message -match 'mcp.json is malformed' }
Assert-True $threw 'malformed mcp.json must fail'

Remove-Item -Recurse -Force $root
Write-Host 'ok: Engram/MCP convergence gate (unique engram, adapter retirement by pi version, mcp.json preserved) (#283)'
