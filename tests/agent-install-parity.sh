#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="${ROOT}" node <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const root = process.env.ROOT;
const sh = fs.readFileSync(path.join(root, 'setup-ai.sh'), 'utf8');
const ps = fs.readFileSync(path.join(root, 'setup-ai.ps1'), 'utf8');
const mjs = fs.readFileSync(path.join(root, 'bin/setup-ai.mjs'), 'utf8');
const bashModules = sh.match(/MODULE_ORDER=\(([^)]+)\)/)[1].trim().split(/\s+/);
const powershellModules = ps.match(/\$ModuleOrder = @\(([^)]+)\)/)[1]
  .split(',').map((item) => item.replaceAll("'", '').trim());
const nodeModules = [...mjs.matchAll(/\{ name: "([^"]+)"/g)].map((match) => match[1]);
if (JSON.stringify(bashModules) !== JSON.stringify(powershellModules) ||
    JSON.stringify(bashModules) !== JSON.stringify(nodeModules)) {
  throw new Error(JSON.stringify({ bashModules, powershellModules, nodeModules }, null, 2));
}
const bashDescBlock = sh.match(/module_desc\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const bashDescriptions = Object.fromEntries([...bashDescBlock.matchAll(/^\s+([a-z-]+)\) printf '%s\\n' "([^"]*)" ;;$/gm)].map((match) => [match[1], match[2]]));
const powershellDescBlock = ps.match(/\$ModuleDesc = \[ordered\]@\{([\s\S]*?)\n\}/)?.[1] ?? '';
const powershellDescriptions = Object.fromEntries([...powershellDescBlock.matchAll(/^\s*'([^']+)'\s*=\s*'([^']*)'$/gm)].map((match) => [match[1], match[2]]));
const nodeModulesMeta = Object.fromEntries([...mjs.matchAll(/\{ name: "([^"]+)",\s*core: (true|false),\s*desc: "([^"]*)" \}/g)].map((match) => [match[1], { core: match[2] === 'true', desc: match[3] }]));
for (const name of bashModules) {
  const expectedOptional = ['cockpit', 'rotator', 'extras'].includes(name);
  if (bashDescriptions[name] !== powershellDescriptions[name] || bashDescriptions[name] !== nodeModulesMeta[name]?.desc) {
    throw new Error(`Description mismatch for ${name}`);
  }
  if (nodeModulesMeta[name]?.core !== !expectedOptional) {
    throw new Error(`Core/optional mismatch for ${name}`);
  }
}
if (!ps.includes('[switch]$Purge') || !ps.includes("'-Purge is only valid with -Uninstall.'") ||
    !ps.includes('function Test-UninstallPathInHome') || !ps.includes('function Test-UninstallItemOwned') ||
    !ps.includes('Declared NOT covered (left in place):') ||
    ps.includes('Remove-ScheduledTask') || ps.includes('Stop-Process')) {
  throw new Error('PowerShell lifecycle must gate purge, prove ownership/path containment, and leave task/process state untouched');
}
if (!mjs.includes('if (has("--purge")) uninstallArgs.push(isWin ? "-Purge" : "--purge");')) {
  throw new Error('Node launcher must forward --purge to both native uninstallers');
}
const psNpmInstall = ps.match(/function Install-ExtrasGlobalPackage \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psUninstallOwnership = ps.match(/function Test-UninstallItemOwned \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!psNpmInstall.includes('package_preserved') || !psNpmInstall.includes('setup-ai extras npm-global $Package') ||
    !psNpmInstall.includes('Test-UninstallPathInHome') || !psUninstallOwnership.includes('.setup-ai-owned') ||
    !psUninstallOwnership.includes('$Item.Expected') || !psUninstallOwnership.includes('ReparsePoint')) {
  throw new Error('PowerShell extras removal requires a newly-created, contained package with exact ownership and identity markers');
}
for (const modules of [bashModules, powershellModules, nodeModules]) {
  if (!modules.includes('extras')) throw new Error('Missing extras module');
  if (modules.at(-1) !== 'extras') throw new Error('extras must follow the existing module order');
}
const shellOptional = sh.match(/module_is_optional\(\)\s*\{\s*\[\[([^\]]+)\]\]/)?.[1] ?? '';
if (!shellOptional.includes('"extras"')) throw new Error('Bash extras is not optional');
const powershellOptional = ps.match(/\$ModuleOptional\s*=\s*@\{([^}]+)\}/)?.[1] ?? '';
if (!/'extras'\s*=\s*\$true/.test(powershellOptional)) throw new Error('PowerShell extras is not optional');
const nodeExtras = mjs.match(/\{ name: "extras",\s*core: (true|false)/);
if (!nodeExtras || nodeExtras[1] !== 'false') throw new Error('Node extras must be unchecked by default');
const bashStage = sh.match(/install_extras_skill\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psStage = ps.match(/function Install-ExtrasSkill \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!bashStage.includes('cd "${stage_home}"') || /skills@latest add[^\n]*--global/.test(bashStage) ||
    !bashStage.includes('"${stage_home}/.agents/skills/${skill}"')) {
  throw new Error('Bash skills CLI must stage local Codex output under .agents/skills');
}
if (!psStage.includes('Push-Location -LiteralPath $stageHome') || /skills@latest add[^\n]*--global/.test(psStage) ||
    !psStage.includes('Join-Path $stageHome ".agents\\skills\\$Skill"')) {
  throw new Error('PowerShell skills CLI must stage local Codex output under .agents/skills');
}
const bashLink = sh.match(/link_extras_skill\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psLink = ps.match(/function Link-ExtrasSkill \{([\s\S]*?)\n\}/)?.[1] ?? '';
const bashAgentRoots = sh.match(/agent_skill_root\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!bashLink.includes('for agent in claude-code codex opencode gemini-cli antigravity') ||
    !bashLink.includes('root="$(agent_skill_root "${agent}")"') ||
    !bashLink.includes('"${canonical}/SKILL.md"') || !bashLink.includes('skill_link_conflict') ||
    /for agent in pi\b/.test(bashLink) ||
    !bashAgentRoots.includes('"${HOME}/.gemini/antigravity-cli/skills"') ||
    bashAgentRoots.includes('"${HOME}/.antigravity/skills"') ||
    !psLink.includes('$canonical = Join-Path $HOME ".agents\\skills\\$Skill"') || psLink.includes('$PiAgentDir') ||
    !['.claude\\skills', '.codex\\skills', '.config\\opencode\\skills', '.gemini\\skills', '.gemini\\antigravity-cli\\skills'].every((root) => psLink.includes(root)) ||
    psLink.includes('.antigravity\\skills')) {
  throw new Error('Pi must use the canonical root and the five per-agent roots must match configuration');
}
const bashNpmInstall = sh.match(/install_extras_global_package\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const packageExistsAt = bashNpmInstall.indexOf('if [[ -e "${package_dir}" || -L "${package_dir}" ]]; then');
const existingVerifyAt = bashNpmInstall.indexOf('verify_extras_global_package "${package}"', packageExistsAt);
const existingReturnAt = bashNpmInstall.indexOf('return 0', packageExistsAt);
const packageInstallAt = bashNpmInstall.indexOf('npm install -g "${package}"');
const existingPackageBranch = bashNpmInstall.slice(packageExistsAt, packageInstallAt);
const packageVerifyAt = bashNpmInstall.indexOf('verify_extras_global_package', packageInstallAt);
const ownershipMarkAt = bashNpmInstall.indexOf('setup-ai extras npm-global ${package}');
const packageVerify = sh.match(/verify_extras_global_package\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const bashExtras = sh.match(/mod_extras\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psExtras = ps.match(/function Mod-Extras \{([\s\S]*?)\n\}/)?.[1] ?? '';
const impeccableInstallArgs = 'impeccable install -y --providers=claude,codex,opencode,gemini,antigravity,pi --scope=global --no-hooks';
if (!bashExtras.includes(impeccableInstallArgs) || !psExtras.includes(impeccableInstallArgs)) {
  throw new Error('Impeccable global installs must not create project-local hook manifests');
}
if (packageExistsAt < 0 || existingVerifyAt < packageExistsAt || existingReturnAt < existingVerifyAt ||
    bashNpmInstall.indexOf('npm install -g "${package}"', packageExistsAt) >= 0 &&
      bashNpmInstall.indexOf('npm install -g "${package}"', packageExistsAt) < existingReturnAt ||
    existingPackageBranch.includes('setup-ai extras npm-global ${package}') ||
    packageInstallAt < existingReturnAt || packageVerifyAt < packageInstallAt || ownershipMarkAt < packageVerifyAt ||
    !packageVerify.includes('-L "${scope_dir}"') || !packageVerify.includes('-L "${package_dir}"') ||
    !packageVerify.includes('! -L "${package_json}"') || !packageVerify.includes('JSON.parse') ||
    !packageVerify.includes('.name!==name') || !packageVerify.includes('"${package}"') ||
    !bashExtras.includes('install_extras_global_package')) {
  throw new Error('Bash extras must verify and preserve existing packages, failing closed before installation');
}
const uninstallNpm = sh.match(/uninstall_remove_npm_global\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const npmOwnership = sh.match(/uninstall_npm_global_owned\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!uninstallNpm.includes('uninstall_npm_global_owned') || !npmOwnership.includes('.setup-ai-owned') ||
    !npmOwnership.includes('package.json') || !npmOwnership.includes('node -e') ||
    !npmOwnership.includes('cmp -s <(printf') || !npmOwnership.includes('"${expected}"')) {
  throw new Error('Bash uninstall must require an exact owned npm package marker and metadata');
}
for (const packageName of ['typescript-express-starter', '@alibaba-group/open-code-review']) {
  if (!sh.includes(`npm-global|extras|${packageName}|-|setup-ai extras npm-global ${packageName}`)) {
    throw new Error(`Missing exact npm ownership catalog entry for ${packageName}`);
  }
}
if (!/\} finally \{\s*\$env:HOME = \$oldHome; \$env:USERPROFILE = \$oldProfile\s*if \(Test-Path -LiteralPath \$stageHome\) \{ Remove-Item -LiteralPath \$stageHome -Recurse -Force -ErrorAction Stop \}/.test(psStage)) {
  throw new Error('PowerShell staging must restore environment and remove the stage in finally');
}
const bashAiMemory = sh.match(/mod_ai_memory\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psAiMemory = ps.match(/function Mod-AiMemory \{([\s\S]*?)\n\}/)?.[1] ?? '';
const bashMemoryInstallAt = bashAiMemory.indexOf('run_cmd "ai-memory" env AIMEM_REF=');
const bashExistingTemplateCheckAt = bashAiMemory.indexOf('-d "${aimem_templates}"');
const bashFreshTemplateCheckAt = bashAiMemory.indexOf('-d "${aimem_templates}"', bashMemoryInstallAt);
const bashReuseAt = bashAiMemory.indexOf('return 0', bashExistingTemplateCheckAt);
const psMemoryInstallAt = psAiMemory.indexOf('& $pwshPath -NoProfile -ExecutionPolicy Bypass -File $installer');
const psExistingTemplateCheckAt = psAiMemory.indexOf('Test-Path -LiteralPath $aimemTemplates -PathType Container');
const psFreshTemplateCheckAt = psAiMemory.indexOf('Test-Path -LiteralPath $aimemTemplates -PathType Container', psMemoryInstallAt);
const psReuseAt = psAiMemory.indexOf('return');
if (!bashAiMemory.includes('local aimem_templates="${AIMEM_PREFIX}/share/ai-memory-kit/templates"') ||
    bashMemoryInstallAt < 0 || bashReuseAt < 0 ||
    bashExistingTemplateCheckAt < 0 || bashExistingTemplateCheckAt > bashReuseAt ||
    bashFreshTemplateCheckAt < bashMemoryInstallAt ||
    !psAiMemory.includes('Join-Path $aimemPrefix "share\\ai-memory-kit\\templates"') ||
    psMemoryInstallAt < 0 || psReuseAt < 0 ||
    psExistingTemplateCheckAt < 0 || psExistingTemplateCheckAt > psReuseAt ||
    psFreshTemplateCheckAt < psMemoryInstallAt) {
  throw new Error('Bash and PowerShell must verify ai-memory-kit templates at AIMEM_PREFIX/share/ai-memory-kit/templates before reuse and after install');
}
for (const needle of [
  'https://claude.ai/install.sh',
  'run_vendor_installer "claude-code"',
  'nvim --headless "+Lazy! sync" +qa',
  'LAZYVIM_CLONED',
  '/opt/nvim-linux-x86_64/bin',
]) {
  if (!sh.includes(needle)) throw new Error(`Bash missing ${needle}`);
}
for (const needle of [
  'https://claude.ai/install.ps1',
  'Invoke-RemoteScriptNoPrompt',
  'npm install -g @anthropic-ai/claude-code',
  'function Mod-ClaudeCode',
  'nvim --headless "+Lazy! sync" +qa',
  '$script:LazyVimCloned',
]) {
  if (!ps.includes(needle)) throw new Error(`PowerShell missing ${needle}`);
}
console.log(`PASS: ${bashModules.length} module entries match across Bash, PowerShell, and Node`);
NODE
