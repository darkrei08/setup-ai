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
for (const modules of [bashModules, powershellModules, nodeModules]) {
  if (modules.at(-1) !== 'extras') throw new Error('extras must be the final optional module');
}
const bashSkillAgents = sh.match(/SKILL_AGENT_NAMES=\(([^)]+)\)/)?.[1].trim().split(/\s+/) ?? [];
const powershellSkillAgents = ps.match(/\$SkillAgentNames = @\(([^)]+)\)/)?.[1]
  .split(',').map((item) => item.replaceAll("'", '').trim()) ?? [];
if (JSON.stringify(bashSkillAgents) !== JSON.stringify(powershellSkillAgents) ||
    bashSkillAgents.includes('antigravity') || !bashSkillAgents.includes('antigravity-cli') ||
    powershellSkillAgents.includes('antigravity') || !powershellSkillAgents.includes('antigravity-cli')) {
  throw new Error(JSON.stringify({ bashSkillAgents, powershellSkillAgents }));
}
const bashAgentConfig = sh.match(/agent_config_dir\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const bashAgentRoot = sh.match(/agent_skill_root\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const powershellAgentConfig = ps.match(/\$SkillAgentConfigDirs = @\{([\s\S]*?)\n\}/)?.[1] ?? '';
const powershellAgentRoot = ps.match(/\$SkillAgentRoots = @\{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!bashAgentConfig.includes('antigravity-cli)') || !bashAgentConfig.includes('${HOME}/.gemini/antigravity-cli') ||
    bashAgentConfig.includes('antigravity)') || !bashAgentRoot.includes('antigravity-cli)') ||
    !powershellAgentConfig.includes("'antigravity-cli' = Join-Path $HOME \".gemini\\antigravity-cli\"") ||
    powershellAgentConfig.includes('antigravity =') ||
    !powershellAgentRoot.includes("'antigravity-cli' = Join-Path $HOME \".gemini\\antigravity-cli\\skills\"")) {
  throw new Error('Antigravity skills detection and roots must use the antigravity-cli harness');
}
const bashGentle = sh.match(/mod_gentle_ai\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const powershellGentle = ps.match(/function Mod-GentleAi \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!bashGentle.includes('GENTLE_AI_AGENT_NAMES') || !bashGentle.includes('gentle_ai_agent_config_dir') ||
    !powershellGentle.includes('Get-GentleAiTargetAgents') ||
    !ps.includes("$GentleAiAgentNames = @('pi','claude-code','gemini-cli','cursor','antigravity','codex','opencode')")) {
  throw new Error('gentle-ai must retain its antigravity harness name separately from skills CLI');
}
const bashEe = sh.match(/mod_ee\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const bashSkills = sh.match(/mod_skills\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!bashEe.includes('SKILL_AGENT_NAMES') || !bashSkills.includes('SKILL_AGENT_NAMES') ||
    !ps.includes('Get-TargetSkillAgents')) {
  throw new Error('skills CLI loops must use the corrected harness list');
}
const shellOptional = sh.match(/module_is_optional\(\)\s*\{\s*\[\[([^\]]+)\]\]/)?.[1] ?? '';
const powershellOptional = ps.match(/\$ModuleOptional\s*=\s*@\{([^}]+)\}/)?.[1] ?? '';
if (!shellOptional.includes('"extras"') || !/'extras'\s*=\s*\$true/.test(powershellOptional)) {
  throw new Error('extras must be optional in Bash and PowerShell');
}
const nodeExtras = mjs.match(/\{ name: "extras",\s*core: (true|false)/);
if (!nodeExtras || nodeExtras[1] !== 'false') throw new Error('Node extras must be unchecked by default');
const bashStage = sh.match(/install_extras_skill\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psStage = ps.match(/function Install-ExtrasSkill \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!bashStage.includes('cd "${stage_home}"') || /skills@latest add[^\n]*--global/.test(bashStage) ||
    !bashStage.includes('"${stage_home}/.agents/skills/${skill}"') ||
    !psStage.includes('Push-Location -LiteralPath $stageHome') || /skills@latest add[^\n]*--global/.test(psStage) ||
    !psStage.includes('Join-Path $stageHome ".agents\\\\skills\\\\$Skill"')) {
  throw new Error('extras skills must be staged locally before canonical installation');
}
const bashLink = sh.match(/link_extras_skill\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psLink = ps.match(/function Link-ExtrasSkill \{([\s\S]*?)\n\}/)?.[1] ?? '';
const bashAgentRoots = sh.match(/agent_skill_root\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!bashLink.includes('for agent in claude-code codex opencode gemini-cli antigravity-cli') ||
    !bashLink.includes('root="$(agent_skill_root "${agent}")"') ||
    !bashLink.includes('"${canonical}/SKILL.md"') || !bashLink.includes('skill_link_conflict') ||
    /for agent in pi\\b/.test(bashLink) ||
    !bashAgentRoots.includes('"${HOME}/.gemini/antigravity-cli/skills"') ||
    bashAgentRoots.includes('"${HOME}/.antigravity/skills"') ||
    bashLink.includes('link-skills.mjs') || !bashLink.includes('if ! link_target=') ||
    !bashLink.includes('if ! canonical_target=') || bashLink.includes('readlink "${target}"') ||
    !psLink.includes('$canonical = Join-Path $HOME ".agents\\\\skills\\\\$Skill"') || psLink.includes('$PiAgentDir') ||
    psLink.includes('$DotenvDir') || psLink.includes('link-skills.mjs') ||
    !psLink.includes('Resolve-Path -LiteralPath $target') || !psLink.includes('Resolve-Path -LiteralPath $canonical') ||
    !['.claude\\\\skills', '.codex\\\\skills', '.config\\\\opencode\\\\skills', '.gemini\\\\skills', '.gemini\\\\antigravity-cli\\\\skills'].every((root) => psLink.includes(root)) ||
    psLink.includes('.antigravity\\\\skills')) {
  throw new Error('extras must preserve copies and resolve existing link targets before comparing');
}
const bashExtras = sh.match(/mod_extras\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psExtras = ps.match(/function Mod-Extras \{([\s\S]*?)\n\}/)?.[1] ?? '';
for (const skill of [
  'Leonxlnx/taste-skill', 'design-taste-frontend',
  'blader/humanizer', 'humanizer',
  'heroui-inc/heroui', 'heroui-react',
]) {
  if (!bashExtras.includes(skill) || !psExtras.includes(skill)) throw new Error(`Missing extras skill ${skill}`);
}
const impeccableInstallArgs = 'impeccable install -y --providers=claude,codex,opencode,gemini,antigravity,pi --scope=global --no-hooks';
if (!bashExtras.includes(impeccableInstallArgs) || !psExtras.includes(impeccableInstallArgs)) {
  throw new Error('extras must install Impeccable globally without hooks');
}
for (const needle of [
  'https://claude.ai/install.sh',
  'run_vendor_installer "claude-code"',
  'nvim --headless "+Lazy! sync" +qa',
  'XDG_CONFIG_HOME="${TMP_DIR}" NVIM_APPNAME=nvim',
  'LAZYVIM_CLONED',
  '/opt/nvim-linux-x86_64/bin',
]) {
  if (!sh.includes(needle)) throw new Error(`Bash missing ${needle}`);
}
const powershellClaude = ps.match(/function Mod-ClaudeCode \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!powershellClaude.includes('npm install -g @anthropic-ai/claude-code') ||
    powershellClaude.includes('https://claude.ai/install.ps1') ||
    powershellClaude.includes('Invoke-RemoteScriptNoPrompt')) {
  throw new Error('Claude Code PowerShell install must use npm directly');
}
for (const needle of [
  'npm install -g @anthropic-ai/claude-code',
  'function Mod-ClaudeCode',
  'nvim --headless "+Lazy! sync" +qa',
  '$script:LazyVimCloned',
]) {
  if (!ps.includes(needle)) throw new Error(`PowerShell missing ${needle}`);
}
// Issue #103: every Pi package install goes through the ownership helper, both scripts
// publish receipts under the same layout and schema, and uninstall keeps the Pi roots.
const bashPiOwned = sh.match(/install_pi_package_owned\(\) \{([\s\S]*?)\n\}/)?.[1] ?? '';
const psPiOwned = ps.match(/function Install-PiPackageOwned \{([\s\S]*?)\n\}/)?.[1] ?? '';
if (!/run_cmd[^\n]*\bpi install\b/.test(bashPiOwned) || /run_cmd[^\n]*\bpi install\b/.test(sh.replace(bashPiOwned, '')) ||
    !/\{\s*pi install\b/.test(psPiOwned) || /\{\s*pi install\b/.test(ps.replace(psPiOwned, ''))) {
  throw new Error('Pi package installs must go through install_pi_package_owned / Install-PiPackageOwned');
}
if (!sh.includes('/setup-ai/ownership/pi-packages') || !ps.includes("'setup-ai' 'ownership' 'pi-packages'") ||
    !sh.includes('schemaVersion: 1') || !ps.includes('schemaVersion = 1') || /printf 'path\|pi\|/.test(sh)) {
  throw new Error('Pi ownership receipts must share one layout and schema, and uninstall must keep the Pi roots');
}
if (ps.includes('ai-memory') || mjs.includes('ai-memory')) {
  throw new Error('unrelated ai-memory module leaked into the issue branch');
}
console.log(`PASS: ${bashModules.length} module entries match across Bash, PowerShell, and Node`);
NODE
