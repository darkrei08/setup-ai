#Requires -Version 7.3
<#
==============================================================================
 AI Dev Suite - Engineering Excellence Edition (Windows)
 Version: 4.3.1

 Windows-native installer, sibling of setup-ai.sh. Uses each tool's official
 Windows method: winget for language runtimes, vendor installers where documented,
 npm for Claude Code and opencode, and `npx skills` / `pi install` for skills and
 pi packages.

 The Node launcher bin/setup-ai.mjs dispatches here on win32 and can pass a
 module selection via -Only (from its interactive menu).

 Usage:
   pwsh -File setup-ai.ps1                 # core module set
   pwsh -File setup-ai.ps1 -All            # every module (incl. GUI apps)
   pwsh -File setup-ai.ps1 -Only pi,codex,opencode
   pwsh -File setup-ai.ps1 -Yes            # never prompt: no interactive selectors
   pwsh -File setup-ai.ps1 -List
   pwsh -File setup-ai.ps1 -Help
   pwsh -File setup-ai.ps1 -Verbose
   pwsh -File setup-ai.ps1 -DryRun
   pwsh -File setup-ai.ps1 -Uninstall
==============================================================================
#>

[CmdletBinding()]
param(
    [string]$Only = "",
    [string]$Extras = "",
    [switch]$All,
    [switch]$List,
    [switch]$Yes,
    [switch]$Help,
    [switch]$DryRun,
    [switch]$Uninstall
)

$OnlySpecified = $PSBoundParameters.ContainsKey('Only')
$ExtrasSpecified = $PSBoundParameters.ContainsKey('Extras')
# Registry ids chosen with -Extras; empty means the whole extras module.
$ExtrasOnly = @()
$script:VerboseOutput = ($VerbosePreference -eq 'Continue' -or $env:VERBOSE -eq '1')
if ($script:VerboseOutput) { $env:DEBUG = '1' }

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# PowerShell 7.3+ turns native nonzero exits into terminating errors, so a
# failed command cannot be hidden by a later successful command in the same step.
$PSNativeCommandUseErrorActionPreference = $true

# Render child-process UTF-8 output (npx skills box-drawing, banners) correctly
# instead of mojibake on the default Windows console codepage.
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8
    if (Get-Command chcp -ErrorAction SilentlyContinue) { chcp 65001 | Out-Null }
} catch {
    # Non-fatal: child output may show mojibake, but the run can proceed.
    Write-Warning "Could not set UTF-8 console encoding: $($_.Exception.Message)"
}

$ScriptVersion = "4.3.1"
$ScriptPath = $PSCommandPath
$ScriptDir = Split-Path -Parent $ScriptPath
$DryRunRoot = $null
# Persistent operator-owned log dir (survives npx cache eviction).
# Override: SETUP_AI_LOG_DIR. Default: %LOCALAPPDATA%\setup-ai\logs.
$LogDir = if ($env:SETUP_AI_LOG_DIR) { $env:SETUP_AI_LOG_DIR } elseif ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA "setup-ai\logs" } else { Join-Path $ScriptDir "logs" }
if ($DryRun -and -not $Uninstall) {
    $DryRunRoot = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-dry-run-" + [guid]::NewGuid().ToString("N"))
    $LogDir = Join-Path $DryRunRoot "logs"
    $env:npm_config_cache = Join-Path $DryRunRoot "npm-cache"
}
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

$RunId = (Get-Date -AsUTC -Format "yyyyMMddTHHmmssZ")
$HumanLog = Join-Path $LogDir "setup_$RunId.log"
$JsonlLog = Join-Path $LogDir "setup_$RunId.jsonl"
$ReportFile = Join-Path $LogDir "engineering-report_$RunId.md"
$RunStartedAt = (Get-Date -AsUTC -Format "yyyy-MM-ddTHH:mm:ssZ")
$RunStartTime = Get-Date

$EE_Slug  = "darkrei08/Engineering-Excellence"
$EE_Skill = "engineering-excellence"
$DotenvDir  = if ($env:DOTENV_DIR) { $env:DOTENV_DIR } else { Join-Path $HOME "git\personale\pi.dev\pi-dotenv" }
$PiAgentDir = if ($env:PI_CODING_AGENT_DIR) { $env:PI_CODING_AGENT_DIR } else { Join-Path $HOME ".pi\agent" }
$PiExtDir   = Join-Path $PiAgentDir "extensions"
$PiNpmDir   = Join-Path $PiAgentDir "npm"
$SkillOptRepo = if ($env:SKILLOPT_REPO) { $env:SKILLOPT_REPO } else { "https://github.com/darkrei08/SkillOpt.git" }
# SEC-01: pinned to today's HEAD (364 commits past v0.2.0); an env override restores tracking a mutable ref.
$SkillOptRef = if ($env:SKILLOPT_REF) { $env:SKILLOPT_REF } else { "b91a5f02c6206299747f93476f80461092aa5abc" }
# SEC-01 pins: fetch the pinned release script and verify its SHA-256 before
# executing it. Overriding the ref still requires overriding the hash.
$GentleAiRef = if ($env:GENTLE_AI_REF) { $env:GENTLE_AI_REF } else { "v5.3.0" }
$GentleAiInstallSha256 = if ($env:GENTLE_AI_INSTALL_SHA256) { $env:GENTLE_AI_INSTALL_SHA256 } else { "06e71c130006feb2ec0e783b73d85f42837351f660828c5fb87833861520e289" }
$GentleAiInstall = if ($env:GENTLE_AI_INSTALL) { $env:GENTLE_AI_INSTALL } else { "https://raw.githubusercontent.com/Gentleman-Programming/gentle-ai/$GentleAiRef/scripts/install.ps1" }
# SEC-02 pins: vendor installers are fetched pinned (versioned URL where the
# vendor publishes one, content pin where it does not) and SHA-256-verified
# before execution. Overriding a version/ref or install URL still requires
# overriding the matching hash. Version values here are byte-identical to
# setup-ai.sh; script hashes are per-platform. ps1 has no claude-code vendor
# script (npm-only there); opencode is npm-only on ps1 and pinned below.
$UvVersion = if ($env:UV_VERSION) { $env:UV_VERSION } else { "0.13.14" }
$UvInstallSha256 = if ($env:UV_INSTALL_SHA256) { $env:UV_INSTALL_SHA256 } else { "95087dd5e6bf9cc63fb5b603424cd19024a8761fecd6ff3fbc7121e49ebcdc23" }
$UvInstall = if ($env:UV_INSTALL) { $env:UV_INSTALL } else { "https://github.com/astral-sh/uv/releases/download/$UvVersion/uv-installer.ps1" }
$BunVersion = if ($env:BUN_VERSION) { $env:BUN_VERSION } else { "bun-v1.4.5" }
$BunInstallSha256 = if ($env:BUN_INSTALL_SHA256) { $env:BUN_INSTALL_SHA256 } else { "11195a540a5e7ce6c6992e044b8c0dde17dbb254448098a24d21dd878c796daa" }
$PiInstallSha256 = if ($env:PI_INSTALL_SHA256) { $env:PI_INSTALL_SHA256 } else { "3ba23d3451e17649495bdee14414ec1f3616ad7ae7246b4edd2e7166e7b3af51" }
# herdr: pinned raw GitHub URL at the tag. The script still reads the moving
# herdr.dev/latest.json manifest for the binary: the latest.json manifest remains moving (follow-up, not SEC-02).
$HerdrRef = if ($env:HERDR_REF) { $env:HERDR_REF } else { "v0.9.5" }
$HerdrInstallSha256 = if ($env:HERDR_INSTALL_SHA256) { $env:HERDR_INSTALL_SHA256 } else { "369e0d2b5a5f976e11b512f3c4b610a2eba6119732b292a2f587ca8f80fe0baf" }
$HerdrInstall = if ($env:HERDR_INSTALL) { $env:HERDR_INSTALL } else { "https://raw.githubusercontent.com/herdrdev/herdr/$HerdrRef/distribution/install.ps1" }
$CodexVersion = if ($env:CODEX_VERSION) { $env:CODEX_VERSION } else { "0.177.1" }
$CodexInstallSha256 = if ($env:CODEX_INSTALL_SHA256) { $env:CODEX_INSTALL_SHA256 } else { "3b64bb89a409ba3f8f19cc4caf6a44acba1701033e31b70bf0506474c580e980" }
$CodexInstall = if ($env:CODEX_INSTALL) { $env:CODEX_INSTALL } else { "https://github.com/openai/codex/releases/download/rust-v$CodexVersion/install.ps1" }
$AntigravityInstallSha256 = if ($env:ANTIGRAVITY_INSTALL_SHA256) { $env:ANTIGRAVITY_INSTALL_SHA256 } else { "51c2cb4fada22ce0228da71b9506370383d6544bfebcec85fe7616a52b805344" }
$OpencodeVersion = if ($env:OPENCODE_VERSION) { $env:OPENCODE_VERSION } else { "1.19.6" }
# SEC-05 pins: npm/npx installs run at exact versions, never at the latest dist-tag. The
# opencode npm fallback was already pinned in SEC-02; these cover the rest.
# Deliberately NOT env-overridable (unlike the SEC-02 refs): an env override could
# restore a dist-tag and defeat the pin. Bump in-repo, byte-identical to setup-ai.sh.
$NpmVersion = "12.2.3"
$SkillsCliVersion = "1.10.1"
$SkillsCliSpec = "skills@$SkillsCliVersion"
$ClaudeCodeNpmVersion = "2.1.341"
$ImpeccableVersion = "4.13.8"
$HyperframesVersion = "0.10.35"
$TypescriptExpressStarterVersion = "11.2.0"
$OpenCodeReviewVersion = "1.14.11"
# SEC-03 pins: the Cockpit .msi runs elevated via msiexec at an exact version
# with SHA-256 verified before install. Deliberately NOT env-overridable (same
# reason as SEC-05). Digests are the GitHub API digest values of the pinned
# release; bump in-repo, byte-identical to setup-ai.sh. Neovim is sh-only
# here (ps1 lazyvim uses winget).
$CockpitRef = "v1.5.10"
$CockpitMsiSha256 = "48ca3d7a7397861829555fe7c0142803f052b2c7cd5e540358a2f6705e7c9e0b"
$SkillOptHome = if ($env:SKILLOPT_HOME) { $env:SKILLOPT_HOME } else { Join-Path $HOME ".skillopt" }
$SkillOptVenv = if ($env:SKILLOPT_VENV) { $env:SKILLOPT_VENV } else { Join-Path $SkillOptHome "venv" }
$ToonVersion = if ($env:TOON_VERSION) { $env:TOON_VERSION } else { '2.3.0' }
$ToonPackage = if ($env:TOON_PACKAGE) { $env:TOON_PACKAGE } else { '@toon-format/cli' }
$LeaPrefix = if ($env:LEA_PREFIX) { $env:LEA_PREFIX } else { Join-Path $HOME '.local\share\setup-ai\lea' }
$LlmlinguaVersion = if ($env:LLMLINGUA_VERSION) { $env:LLMLINGUA_VERSION } else { '0.2.2' }
$LlmlinguaTorchVersion = if ($env:LLMLINGUA_TORCH_VERSION) { $env:LLMLINGUA_TORCH_VERSION } else { '2.6.0+cpu' }
$LlmlinguaPythonVersion = if ($env:LLMLINGUA_PYTHON_VERSION) { $env:LLMLINGUA_PYTHON_VERSION } else { '3.12' }
$LlmlinguaCpuIndexUrl = if ($env:LLMLINGUA_CPU_INDEX_URL) { $env:LLMLINGUA_CPU_INDEX_URL } else { 'https://download.pytorch.org/whl/cpu' }
$LlmlinguaPypiIndexUrl = if ($env:LLMLINGUA_PYPI_INDEX_URL) { $env:LLMLINGUA_PYPI_INDEX_URL } else { 'https://pypi.org/simple' }
$LlmlinguaPrefix = if ($env:LLMLINGUA_PREFIX) { $env:LLMLINGUA_PREFIX } else { Join-Path $HOME '.local\share\setup-ai\llmlingua' }
# Pinned CLI-Anything revision whose .pi-extension/cli-anything assets the extras module installs.
$CliAnythingRef = '34f519533bc175d2fe287ab8316b0dd99bb9cc43'

# --- Pi packages: per-machine defaults ---------------------------------------
# Declarative manifest of extra Pi packages, one source per line
# (`npm:<pkg>[@<version>]`, `git:<host>/<owner>/<repo>[@<ref>]`, or a local path;
# `#` starts a comment). Where the manifest is read from follows the same split
# the dotenv repo uses: the Pi CONFIG (settings, package list) lives in the dotenv
# checkout that ~/.pi/agent points at, while the extensions stay separate packages:
#   1. PI_PACKAGES_FILE, when set explicitly
#   2. <pi agent dir>/pi-packages.txt   (the dotenv/config repo)
#   3. <script dir>/pi-packages.txt     (a profile kept next to the installer)
# Nothing found is not an error: no extra packages are installed.
# Only the values setup-ai.sh lets the environment override are read from the
# environment here too; the pi roots and the retry marker stay fixed, as in Bash.
if (-not $env:PI_PACKAGES_FILE) { $PiPackagesFile = "" } else { $PiPackagesFile = $env:PI_PACKAGES_FILE }

# Marker of the transient-rename retry in pi-extensible-workflows. State is written as
# a bare write(.tmp) + rename(), so a transient lock on the target (Defender, indexing,
# sync client, or a concurrent pi process) fails the write with EPERM unless the loaded
# artifact retries it. The retry ships in the published release; the version string
# cannot prove which build pi loads, so the symbol in the artifact is the proof.
$PiWorkflowsRetryMarker = 'renameWithRetry'
# Holds the resolved published workflow version for the module and its readbacks.
$script:SetupAiWorkflowVersion = ''
$script:LazyVimCloned = $false

# npm 12 blocks a dependency's install scripts until that package is explicitly
# approved; these are the ones the toolchain depends on. Declared once so the
# .npmrc policy and the post-install approve/rebuild pass cannot drift apart.
$Npm12InstallScriptPackages = @('gentle-pi','node-pty','pi-tool-display')

# Declarative `npx skills add` registry, mirrored in setup-ai.sh (SKILL_REGISTRY).
# Entry: Id, Module, Source, Skills[], Agents[]. Module 'skills' is the upstream stack
# mirrored from darkrei08/pi-dotenv setup_env.sh; its agent '*' means every detected agent.
# Module 'extras' entries are selectable one by one (-Extras id[,id...]); their agents
# must be universal (shared ~/.agents/skills root) because they are staged before the
# canonical copy. Every install runs:
#   npx $SkillsCliSpec add <source> --skill <skill> --global --agent <agent>... --copy --yes (one invocation per source)
$SkillRegistry = @(
    @{ Id = 'herdr';      Module = 'skills'; Source = 'herdrdev/herdr';                      Skills = @('herdr');                                                                                      Agents = @('*') }
    @{ Id = 'mattpocock'; Module = 'skills'; Source = 'mattpocock/skills';                   Skills = @('triage','grill-me','grilling','wayfinder','domain-modeling','prototype','research');          Agents = @('*') }
    @{ Id = 'pedronauck'; Module = 'skills'; Source = 'https://github.com/pedronauck/skills'; Skills = @('typescript-advanced');                                                                         Agents = @('*') }
    @{ Id = 'humanlayer'; Module = 'skills'; Source = 'humanlayer/skills';                   Skills = @('show-me');                                                                                    Agents = @('*') }
    @{ Id = 'archify';    Module = 'skills'; Source = 'tt-a1i/archify';                       Skills = @('archify','archify-pr');                                                                           Agents = @('*') }
    @{ Id = 'taste';      Module = 'extras'; Source = 'Leonxlnx/taste-skill';                Skills = @('design-taste-frontend');                                                                      Agents = @('pi') }
    @{ Id = 'humanizer';  Module = 'extras'; Source = 'blader/humanizer';                    Skills = @('humanizer');                                                                                  Agents = @('pi') }
    @{ Id = 'heroui';     Module = 'extras'; Source = 'heroui-inc/heroui';                   Skills = @('heroui-react');                                                                               Agents = @('pi') }
    @{ Id = 'emilkowalski'; Module = 'extras'; Source = 'emilkowalski/skills';                Skills = @('emil-design-eng','animation-vocabulary','apple-design');                                      Agents = @('pi') }
    @{ Id = 'mjml-email'; Module = 'extras'; Source = 'https://github.com/framix-team/skill-email-html-mjml'; Skills = @('email-html-mjml');                                                              Agents = @('pi') }
)
$UpstreamSkillNames = @($SkillRegistry | Where-Object { $_.Module -eq 'skills' } | ForEach-Object { $_.Skills })
# These are `skills` CLI harness names. The installer module remains `antigravity`,
# while the skills package distinguishes the CLI harness as `antigravity-cli`.
$SkillAgentNames = @('pi','claude-code','gemini-cli','cursor','antigravity-cli','codex','opencode')
$GentleAiAgentNames = @('pi','claude-code','gemini-cli','cursor','antigravity','codex','opencode')
$SkillAgentConfigDirs = @{
    pi = Join-Path $HOME ".pi"
    'claude-code' = Join-Path $HOME ".claude"
    'gemini-cli' = Join-Path $HOME ".gemini"
    cursor = Join-Path $HOME ".cursor"
    'antigravity-cli' = Join-Path $HOME ".gemini\antigravity-cli"
    codex = Join-Path $HOME ".codex"
    opencode = Join-Path $HOME ".config\opencode"
}
$SkillAgentRoots = @{
    pi = Join-Path $PiAgentDir "skills"
    'claude-code' = Join-Path $HOME ".claude\skills"
    'gemini-cli' = Join-Path $HOME ".gemini\skills"
    cursor = Join-Path $HOME ".cursor\skills"
    'antigravity-cli' = Join-Path $HOME ".gemini\antigravity-cli\skills"
    codex = Join-Path $HOME ".codex\skills"
    opencode = Join-Path $HOME ".config\opencode\skills"
}
# Agents the skills CLI classifies as universal (`agents[type].skillsDir ==
# ".agents/skills"`, skills 1.5.26): their --global install target IS the shared root
# and they read it at user scope, so no copy under their own config dir is expected.
$SkillSharedRootAgents = @('codex', 'pi')
# Candidate skill roots per agent: verification passes if SKILL.md exists in any
# of them. The agent's own config dir comes first, and the shared ~/.agents/skills
# root is accepted for every agent because upstream `skills add --global` installs
# there and names it as the install target in its own summary, copying into an
# agent's config dir only when it supports that agent. A shared root must never hide
# a skipped copy, so Assert-SkillInstalledForAgents warns per agent.
$SkillAgentCandidateRoots = @{}
foreach ($skillAgent in $SkillAgentNames) {
    $agentRoots = @()
    if ($SkillAgentRoots.ContainsKey($skillAgent)) { $agentRoots += $SkillAgentRoots[$skillAgent] }
    $agentRoots += (Join-Path $HOME ".agents\skills")
    $SkillAgentCandidateRoots[$skillAgent] = $agentRoots
}

# ------------------------------------------------------------------------------
# Logging (human + JSONL)
# ------------------------------------------------------------------------------

function Write-Log {
    param(
        [ValidateSet('INFO','WARN','ERROR','DEBUG')] [string]$Level,
        [string]$Phase, [string]$Event, [string]$Message, [int]$ReturnCode = 0, [string]$Meta = "",
        [System.Collections.IDictionary]$Summary = $null, [bool]$Optional = $false, [string]$Behavior = ""
    )
    $ts = (Get-Date -AsUTC -Format "yyyy-MM-ddTHH:mm:ssZ")
    $optionalSupplied = $PSBoundParameters.ContainsKey('Optional')
    $behaviorSupplied = $PSBoundParameters.ContainsKey('Behavior')
    $obj = [ordered]@{
        ts = $ts; lvl = $Level; ph = $Phase; ev = $Event
        msg = $Message; rc = $ReturnCode; rid = $RunId; pid = $PID
    }
    if ($Meta) { $obj.meta = $Meta }
    if ($Summary) { $obj.summary = $Summary }
    if ($ReturnCode -ne 0) {
        $err = [ordered]@{ rc = $ReturnCode }
        if ($optionalSupplied) { $err.optional = $Optional }
        if ($behaviorSupplied) { $err.behavior = $Behavior }
        $obj.err = $err
    }
    # -Depth 5 keeps the nested summary object (modules/steps) intact; the default of 2
    # would flatten it to type names.
    ($obj | ConvertTo-Json -Compress -Depth 5) | Add-Content -Path $JsonlLog

    # First failure wins: later wrapper events (`script_failed`, `module_failed`,
    # `completed_with_failures`) only announce the failure this one named, so they must not
    # replace the root cause the summary falls back to.
    if ($Level -eq 'ERROR' -and -not $script:LastErrorStep) {
        # Fallback diagnosis for the run summary when no step recorded the failure itself.
        $script:LastErrorStep = "$Event`: $Message"
        $script:LastErrorReturnCode = $ReturnCode
    }

    $line = "$ts [$Level] $Phase $Event`: $Message"
    $line | Add-Content -Path $HumanLog
    if ($script:VerboseOutput) {
        Write-Host ""
        Write-Host "[$Level] $Phase / $Event"
        Write-Host "  $Message"
        if ($Meta) { Write-Host "  Details: $Meta" }
        if ($ReturnCode -ne 0) { Write-Host "  Return code: $ReturnCode" }
    } else {
        switch ($Level) {
            'INFO'  { Write-Host $line -ForegroundColor Blue }
            'WARN'  { Write-Host $line -ForegroundColor Yellow }
            'ERROR' { Write-Host $line -ForegroundColor Red }
            'DEBUG' { if ($env:DEBUG -eq '1') { Write-Host $line -ForegroundColor DarkGray } }
            default { Write-Host $line }
        }
    }
}

function Write-ModuleBanner {
    param([int]$Index, [int]$Total, [string]$Name)
    Write-Host ""
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
    Write-Host ("  [{0}/{1}] {2}" -f $Index, $Total, $Name) -ForegroundColor White
    Write-Host ("  {0}" -f $ModuleDesc[$Name]) -ForegroundColor Gray
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
    Write-Host ""
}

# ------------------------------------------------------------------------------
# Run summary state
#
# One `run_summary` record per run, built from the state below as the run progresses.
# Step counters are incremented by Write-StepResult from Invoke-Step; module outcomes
# come from the module loop, plus whatever was current when the failure happened.
# ------------------------------------------------------------------------------

$script:CurrentModule = ''
$script:SelectedModules = @()
$script:SucceededModules = @()
$script:FailedModules = @()
$script:RunActive = $false
# Post-install steps a module cannot perform for the user (an interactive login, a
# token). They are printed with the closing summary so they are not buried in the log.
$script:PostInstallActions = @()
# Ctrl+C: Windows has no HUP/TERM, so the console event is cancelled and the run
# finishes with the same `interrupted` summary setup-ai.sh writes on a signal.
$script:Interrupted = $false
$script:InterruptSignal = ""
# The module that was running when the signal arrived, kept separate from
# $script:CurrentModule because the later phases overwrite that one.
$script:InterruptModule = ""
$script:StepsInstalled = 0
$script:StepsVerified = 0
$script:StepsSkipped = 0
$script:StepsFailed = 0
$script:StepFailStep = ''
$script:StepFailReturnCode = 0
$script:LastErrorStep = ''
$script:LastErrorReturnCode = 0

# One machine-readable outcome per executed step, so the summary is counted from the
# run itself instead of by re-parsing the log.
# status: installed|verified|skipped|failed.
function Write-StepResult {
    param([string]$Phase, [string]$Status, [int]$ReturnCode, [string]$Step)
    switch ($Status) {
        'installed' { $script:StepsInstalled++ }
        'verified'  { $script:StepsVerified++ }
        'skipped'   { $script:StepsSkipped++ }
        'failed'    {
            $script:StepsFailed++
            $script:StepFailStep = $Step
            $script:StepFailReturnCode = $ReturnCode
        }
    }
    $level = switch ($Status) { 'failed' { 'ERROR' } 'skipped' { 'WARN' } default { 'INFO' } }
    Write-Log $level $Phase "step_result" "Step $Status" $ReturnCode "step=$Step;module=$script:CurrentModule;status=$Status"
}

# Terminal record for the run, written once from the report block, so a failed run
# still reports what failed and why.
function Write-RunSummary {
    param([string[]]$Selected, [string[]]$Succeeded, [string[]]$FailedModules, [int]$ExitCode, [switch]$DryRun)

    # -DryRun is the same terminal outcome setup-ai.sh writes for a planned run.
    $outcome = if ($DryRun) { 'dry-run' } elseif ($ExitCode -eq 0) { 'success' } else { 'failed' }
    $level = if ($ExitCode -eq 0) { 'INFO' } else { 'ERROR' }
    if ($script:Interrupted) {
        # The same terminal outcome setup-ai.sh writes when a signal ends the run.
        $outcome = 'interrupted'
        $level = 'ERROR'
    }
    $endedAt = (Get-Date -AsUTC -Format "yyyy-MM-ddTHH:mm:ssZ")
    $duration = [int]((Get-Date) - $RunStartTime).TotalSeconds
    if ($duration -lt 0) { $duration = 0 }

    # A failed step names itself; anything else falls back to the last ERROR record.
    $failedStep = $script:StepFailStep
    $failedReturnCode = $script:StepFailReturnCode
    if (-not $failedStep) {
        $failedStep = $script:LastErrorStep
        $failedReturnCode = $script:LastErrorReturnCode
    }
    # A negative code is a real Windows exit code (HRESULT style), so only 0 - "failed
    # without a code" - is replaced.
    if ($failedReturnCode -eq 0) { $failedReturnCode = 1 }

    $moduleNames = @($Selected)
    foreach ($f in @($FailedModules)) {
        # A gate can fail outside any selected module.
        if ($Selected -notcontains $f) { $moduleNames += $f }
    }

    $entries = @()
    $reportLines = @("", "## Run summary", "", "- Run ID: ``$RunId``", "- Outcome: $outcome")
    $reportLines += "- Started: $RunStartedAt"
    $reportLines += "- Ended: $endedAt ($($duration)s)"
    $mSuccess = 0; $mFailed = 0; $mSkipped = 0
    foreach ($m in $moduleNames) {
        if ($Succeeded -contains $m) { $status = 'success'; $mSuccess++ }
        elseif ($FailedModules -contains $m) { $status = 'failed'; $mFailed++ }
        else { $status = 'skipped'; $mSkipped++ }
        $entry = [ordered]@{ name = $m; status = $status }
        if ($status -eq 'failed') {
            $entry.failed_step = $failedStep
            $entry.return_code = $failedReturnCode
            $reportLines += "- Module ``$m``: failed at ``$failedStep`` (return code $failedReturnCode)"
        } else {
            $reportLines += "- Module ``$m``: $status"
        }
        $entries += $entry
    }
    $reportLines += "- Steps: $script:StepsInstalled installed, $script:StepsVerified verified, $script:StepsSkipped skipped, $script:StepsFailed failed"

    $message = "Run summary: outcome=$outcome;duration_seconds=$duration"
    $message += ";modules_success=$mSuccess;modules_failed=$mFailed;modules_skipped=$mSkipped"
    $message += ";steps_installed=$script:StepsInstalled;steps_verified=$script:StepsVerified"
    $message += ";steps_skipped=$script:StepsSkipped;steps_failed=$script:StepsFailed"
    if ($outcome -eq 'failed') {
        $message += ";failed_step=$failedStep;return_code=$failedReturnCode"
    }
    if ($script:Interrupted) {
        $message += ";interrupted=true;signal=$($script:InterruptSignal)"
        $reportLines += "- Interrupted by: $($script:InterruptSignal)"
    }

    Add-Content -Path $ReportFile -Value $reportLines
    Write-Log $level "bootstrap" "run_summary" $message $ExitCode -Summary ([ordered]@{
        run_id = $RunId
        outcome = $outcome
        started_at = $RunStartedAt
        ended_at = $endedAt
        duration_seconds = $duration
        modules = $entries
        steps = [ordered]@{
            installed = $script:StepsInstalled
            verified = $script:StepsVerified
            skipped = $script:StepsSkipped
            failed = $script:StepsFailed
        }
    })
}

# PowerShell has no exit trap; this is the equivalent of the one in setup-ai.sh. A
# terminating error that escapes the module loop still ends the run with a summary.
# Argument errors exit before $script:RunActive is set and stay summary-free, which is
# also what setup-ai.sh does for `--list`, `--help` and an invalid selection.
trap {
    Write-Log ERROR "bootstrap" "script_failed" "Setup failed: $($_.Exception.Message)" 1
    if ($script:RunActive) {
        # setup-ai.sh names the module (or phase) that was current when the run failed;
        # an unexpected failure has no entry in $script:FailedModules yet, so add it here.
        $failedModules = @($script:FailedModules)
        if ($script:CurrentModule) { $failedModules += $script:CurrentModule }
        Write-RunSummary -Selected $script:SelectedModules -Succeeded $script:SucceededModules -FailedModules $failedModules -ExitCode 1
    }
    exit 1
}

# Ctrl+C is the Windows counterpart of the signals setup-ai.sh traps. .NET delivers
# it as SIGINT, and the handler must be pure .NET because a PowerShell scriptblock
# cannot run on the signal thread. Cancelling the default termination lets the run
# reach its `interrupted` summary instead of dying without one; the module loop and
# the gates stop at the next boundary. The handler is registered in the main flow,
# after the -List/-Help exits, so queries never pay for Add-Type.
function Test-Interrupted {
    if (-not $script:Interrupted -and [SetupAiInterrupt]::Interrupted) {
        $script:Interrupted = $true
        $script:InterruptSignal = 'INT'
        # Snapshot the first place that observed the signal; the later phase
        # reassignments overwrite $script:CurrentModule.
        if (-not $script:InterruptModule) { $script:InterruptModule = $script:CurrentModule }
    }
    return $script:Interrupted
}

function Test-Cmd { param([string]$Name) [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

function Resolve-GentleAiCli {
    if (Test-Cmd gentle-ai) { return }
    # The vendor install.ps1 uses `go install` (GOBIN, else GOPATH\bin, else the default
    # %USERPROFILE%\go\bin); the legacy %LOCALAPPDATA% layout is kept for older installs.
    $candidates = @($env:GOBIN)
    $candidates += @($env:GOPATH -split [IO.Path]::PathSeparator | Where-Object { $_ } | ForEach-Object { Join-Path $_ "bin" })
    if ($env:USERPROFILE) { $candidates += Join-Path $env:USERPROFILE "go\bin" }
    if ($env:LOCALAPPDATA) { $candidates += Join-Path $env:LOCALAPPDATA "gentle-ai\bin" }
    foreach ($directory in ($candidates | Where-Object { $_ })) {
        $binary = Join-Path $directory "gentle-ai.exe"
        if (Test-Path -LiteralPath $binary -PathType Leaf) {
            $env:Path = "$directory;$env:Path"
            Write-Log INFO "gentle-ai" "cli_resolved" "Resolved gentle-ai CLI outside PATH" 0 "directory=$directory"
            return
        }
    }
}

# winget updates the registry PATH, not the live process. Re-read it so tools
# installed this run (node, git, ...) resolve without opening a new terminal.
function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path','Machine')
    $user    = [Environment]::GetEnvironmentVariable('Path','User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
    # The registry does not carry the directories tools add for themselves (npm's
    # shims, Git's sh), so a rebuild would hide them from the rest of the run.
    Add-ToolDirectoriesToPath -Directory (Get-ToolPathDirectories)
}

# Run a step; $Optional means failures are logged as WARN and swallowed. $Verify marks
# a readback step, whose successful outcome counts as verified instead of installed.
function Invoke-Step {
    param(
        [string]$Phase,
        [scriptblock]$Action,
        [switch]$Optional,
        [int[]]$ExpectedExitCodes = @(),
        [switch]$Verify,
        [string]$Step = '',
        [string]$CaptureOutput = ''
    )
    # Step identity for the step_result record: an explicit label when the helper has
    # one, otherwise the action source with whitespace collapsed.
    $step = if ($Step) { $Step } else { ($Action.ToString() -replace '\s+', ' ').Trim() }
    $kind = if ($Verify) { 'verified' } else { 'installed' }
    Write-Log INFO $Phase "step_start" "Running step" 0 "step=$step"
    Write-Host "  Step: $step" -ForegroundColor Gray
    Write-Host "  Live output follows. Prompts, including sudo, appear here." -ForegroundColor DarkMagenta
    Write-Host ""
    try {
        $global:LASTEXITCODE = 0
        if ($CaptureOutput) {
            [IO.File]::WriteAllText($CaptureOutput, [string]::Empty)
            & $Action 2>&1 | Tee-Object -FilePath $HumanLog -Append | Tee-Object -FilePath $CaptureOutput -Append | Out-Host
        } else {
            & $Action 2>&1 | Tee-Object -FilePath $HumanLog -Append | Out-Host
        }
        $nativeExitCode = $global:LASTEXITCODE
        if ($nativeExitCode -ne 0) {
            if ($ExpectedExitCodes -contains $nativeExitCode) {
                Write-Log INFO $Phase "step_expected" "Step returned expected exit code $nativeExitCode" $nativeExitCode -Optional:$Optional -Behavior continue
                Write-StepResult -Phase $Phase -Status $kind -ReturnCode 0 -Step $step
                return $null
            }
            throw "Native command exited with code $nativeExitCode"
        }
        Write-Log INFO $Phase "step_ok" "Step completed"
        Write-StepResult -Phase $Phase -Status $kind -ReturnCode 0 -Step $step
        return $true
    } catch {
        $nativeExitCode = $global:LASTEXITCODE
        if ($ExpectedExitCodes -contains $nativeExitCode) {
            Write-Log INFO $Phase "step_expected" "Step returned expected exit code $nativeExitCode" $nativeExitCode -Optional:$Optional -Behavior continue
            Write-StepResult -Phase $Phase -Status $kind -ReturnCode 0 -Step $step
            return $null
        }
        # Keep the real code, including a negative HRESULT-style one; only a missing code
        # (a wrapped exception rather than a native failure) falls back to 1.
        $rc = if ($null -ne $nativeExitCode) { [int]$nativeExitCode } else { 1 }
        if ($rc -eq 0) { $rc = 1 }
        if ($Optional) {
            Write-Log WARN $Phase "step_failed_optional" "$($_.Exception.Message); continuing" $rc -Optional:$Optional -Behavior continue
            Write-StepResult -Phase $Phase -Status 'skipped' -ReturnCode $rc -Step $step
            return $false
        }
        Write-Log ERROR $Phase "step_failed" "$($_.Exception.Message)" $rc -Optional:$false -Behavior abort
        Write-StepResult -Phase $Phase -Status 'failed' -ReturnCode $rc -Step $step
        throw
    }
}

function Test-WingetInstalled {
    param([string]$Id, [string]$Phase)
    $probe = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-winget-" + [guid]::NewGuid().ToString("N") + ".log")
    $wingetNoApplicationsFoundExitCode = -1978335212 # 0x8A150014: package is not installed.
    try {
        # Keep the query inside Invoke-Step so its exit status and output are
        # logged; a failed probe is treated as "not installed" and followed
        # by the mandatory install step.
        $listed = Invoke-Step -Phase $Phase -Optional -Verify -ExpectedExitCodes $wingetNoApplicationsFoundExitCode -Action {
            winget list --id $Id -e --accept-source-agreements | Out-File -LiteralPath $probe -Encoding utf8
        }
        if ($null -eq $listed) {
            Write-Log INFO $Phase "not_installed" "$Id is not installed; will install"
            return $false
        }
        return ($listed -and [bool](Select-String -Path $probe -SimpleMatch $Id -Quiet))
    } finally {
        if (Test-Path $probe) {
            try {
                Remove-Item -LiteralPath $probe -Force -ErrorAction Stop
            } catch {
                Write-Log WARN $Phase "cleanup_failed" "Could not remove temporary winget probe: $($_.Exception.Message)"
            }
        }
    }
}

function Install-Winget {
    param([string]$Id, [string]$Phase, [switch]$Upgrade)
    if (-not (Test-Cmd winget)) {
        throw "winget not available; cannot install '$Id'"
    }
    $wingetUpdateNotApplicableExitCode = -1978335189 # 0x8A15002B: package is already installed.
    $wingetUserScopeElevationExitCode = -1978335107 # 0x8A15007D: user-scope package refused under elevation.
    if (Test-WingetInstalled -Id $Id -Phase $Phase) {
        if (-not $Upgrade) {
            Write-Log INFO $Phase "already_present" "$Id already installed"
            return
        }
        Invoke-Step -Phase $Phase -Action {
            winget upgrade -e --id $Id --accept-package-agreements --accept-source-agreements --silent
        }
        return
    }
    try {
        $installed = Invoke-Step -Phase $Phase -ExpectedExitCodes $wingetUpdateNotApplicableExitCode -Action {
            winget install -e --id $Id --accept-package-agreements --accept-source-agreements --silent
        }
    } catch {
        # An elevated process cannot install a user-scope package. Most of these
        # packages also ship a machine-scope installer, which elevation allows.
        if ($global:LASTEXITCODE -ne $wingetUserScopeElevationExitCode) { throw }
        Write-Log WARN $Phase "user_scope_elevated" "$Id refused user scope under elevation; retrying with machine scope" -Optional:$false -Behavior continue
        $installed = Invoke-Step -Phase $Phase -ExpectedExitCodes $wingetUpdateNotApplicableExitCode -Action {
            winget install -e --id $Id --scope machine --accept-package-agreements --accept-source-agreements --silent
        }
    }
    if ($null -eq $installed) {
        Write-Log INFO $Phase "already_present" "$Id already installed (winget reported UPDATE_NOT_APPLICABLE)"
    }
}

# SEC-01/SEC-02: download a pinned vendor installer as raw bytes (-OutFile),
# so the SHA-256 is over the exact bytes served, verify it before any
# execution, then run it in the mode the site already used:
# -Mode Iex keeps the in-session semantics required by bun/herdr/codex/
#   antigravity/gentle-ai; antigravity must stay in-session because its script
#   detects sourced execution and an `exit` under IEX would kill setup-ai;
# -Mode File runs uv/pi in an empty-stdin child pwsh process.
# A checksum mismatch throws before any execution (fail closed).
function Install-PinnedRemoteScript {
    param(
        [Parameter(Mandatory = $true)][string]$Phase,
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Sha256,
        [Parameter(Mandatory = $true)][ValidateSet('Iex', 'File')][string]$Mode,
        [hashtable]$ScriptArguments = @{}
    )
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-" + $Phase + "-" + [guid]::NewGuid().ToString("N") + ".ps1")
    try {
        Invoke-Step -Phase $Phase -Action {
            Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $tmp
            $actual = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -cne $Sha256.ToLowerInvariant()) {
                throw "$Phase installer checksum mismatch (expected=$Sha256;actual=$actual)"
            }
            if ($Mode -eq 'File') {
                $pwshPath = (Get-Process -Id $PID).Path
                # SEC-10 (accepted risk): Bypass is scoped to this already-downloaded,
                # hash-verified temp script; it removes the policy gate for exactly
                # the file this installer is about to run, nothing wider.
                "" | & $pwshPath -NoProfile -ExecutionPolicy Bypass -File $tmp
                if ($LASTEXITCODE -ne 0) { throw "remote installer exited with code $LASTEXITCODE" }
            } elseif ($ScriptArguments.Count -gt 0) {
                $scriptText = Get-Content -LiteralPath $tmp -Raw
                & ([scriptblock]::Create($scriptText)) @ScriptArguments
            } else {
                $scriptText = Get-Content -LiteralPath $tmp -Raw
                Invoke-Expression $scriptText
            }
        }
    } finally {
        if (Test-Path -LiteralPath $tmp) {
            try {
                Remove-Item -LiteralPath $tmp -Force -ErrorAction Stop
            } catch {
                Write-Log WARN $Phase "cleanup_failed" "Could not remove temporary $Phase installer: $($_.Exception.Message)"
            }
        }
    }
}

# SEC-01 wrapper kept: same name, same IEX semantics, same throw-before-exec.
function Install-GentleAiPinned {
    Install-PinnedRemoteScript -Phase "gentle-ai" -Url $GentleAiInstall -Sha256 $GentleAiInstallSha256 -Mode Iex
}

function Ensure-Uv {
    if (Test-Cmd uv) { return }
    if ($DryRun) {
        Write-Log INFO 'uv' 'plan' "Install uv into $(Join-Path $HOME '.local\bin') and add it to PATH"
        return
    }
    $uvDir = Join-Path $HOME '.local\bin'
    $previousInstallDir = $env:UV_INSTALL_DIR
    $previousNoModifyPath = $env:UV_NO_MODIFY_PATH
    try {
        $env:UV_INSTALL_DIR = $uvDir
        $env:UV_NO_MODIFY_PATH = '1'
        Install-PinnedRemoteScript -Phase "uv" -Url $UvInstall -Sha256 $UvInstallSha256 -Mode File
    } finally {
        $env:UV_INSTALL_DIR = $previousInstallDir
        $env:UV_NO_MODIFY_PATH = $previousNoModifyPath
    }
    $env:Path = "$uvDir;$env:Path"
    if (-not (Test-Cmd uv)) { throw "uv not found on PATH after installation" }
}

function Test-NodeMinimum {
    param(
        [int]$MinimumMajor = 22,
        [int]$MinimumMinor = 19
    )
    $script:SetupAiNodeVersionProbe = ''
    if (-not (Test-Cmd node)) { return $false }
    $versionText = ""
    $ok = Invoke-Step -Phase "node" -Optional -Verify -Action {
        $script:SetupAiNodeVersionProbe = (node --version).Trim()
    }
    if (-not $ok) { return $false }
    $versionText = $script:SetupAiNodeVersionProbe
    if ($versionText -notmatch '^v?(\d+)\.(\d+)') { return $false }
    $major = [int]$Matches[1]
    $minor = [int]$Matches[2]
    return (($major -gt $MinimumMajor) -or (($major -eq $MinimumMajor) -and ($minor -ge $MinimumMinor)))
}

function Assert-NodeMinimum {
    if (-not (Test-Cmd node)) {
        throw "Node.js is required; pi-extensible-workflows and @earendil-works/pi-coding-agent need Node.js 22.19 or newer"
    }
    $versionText = ""
    Invoke-Step -Phase "node" -Verify -Action {
        $script:SetupAiNodeVersion = (node --version).Trim()
    }
    $versionText = $script:SetupAiNodeVersion
    if ($versionText -notmatch '^v?(\d+)\.(\d+)') {
        throw "Could not parse Node.js version '$versionText'"
    }
    $major = [int]$Matches[1]
    $minor = [int]$Matches[2]
    if (($major -lt 22) -or (($major -eq 22) -and ($minor -lt 19))) {
        throw "Node.js $versionText is too old; pi-extensible-workflows and @earendil-works/pi-coding-agent need >= 22.19"
    }
    Write-Log INFO "node" "runtime_validated" "Node.js version satisfies the pi and workflow requirements" 0 "version=$versionText;minimum=22.19"
}

function Get-ReportCommandValue {
    param([string]$Command, [string[]]$Arguments)
    $script:SetupAiReportValue = ""
    $ok = Invoke-Step -Phase "report" -Optional -Verify -Step "$Command $($Arguments -join ' ')" -Action {
        $script:SetupAiReportValue = (& $Command @Arguments).Trim()
    }
    if ($ok -and $script:SetupAiReportValue) { return $script:SetupAiReportValue }
    return "n/a"
}

function Get-TargetSkillAgents {
    $found = @()
    foreach ($agent in $SkillAgentNames) {
        if (Test-Path $SkillAgentConfigDirs[$agent]) { $found += $agent }
    }
    if ($found.Count -eq 0) { return @('pi') }
    return $found
}

function Get-GentleAiTargetAgents {
    $found = @()
    foreach ($agent in $GentleAiAgentNames) {
        $skillAgent = if ($agent -eq 'antigravity') { 'antigravity-cli' } else { $agent }
        if (Test-Path $SkillAgentConfigDirs[$skillAgent]) { $found += $agent }
    }
    if ($found.Count -eq 0) { return @('pi') }
    return $found
}

function Assert-SkillInstalledForAgents {
    param([string]$Phase, [string]$Skill, [string[]]$Agents)
    foreach ($agent in $Agents) {
        $checked = @($SkillAgentCandidateRoots[$agent] | ForEach-Object { Join-Path (Join-Path $_ $Skill) "SKILL.md" })
        if (-not ($checked | Where-Object { Test-Path $_ })) {
            throw "$Skill SKILL.md missing for targeted agent '$agent' (checked: $($checked -join ', '))"
        }
        # A skill found only under the shared root means upstream skipped the copy into
        # this agent's own config dir: reported, never hidden, and never a failure. An
        # agent whose own install target is that shared root is reported at INFO.
        $ownRoot = if ($SkillAgentRoots.ContainsKey($agent)) { $SkillAgentRoots[$agent] } else { $null }
        if ($ownRoot -and -not (Test-Path -LiteralPath (Join-Path (Join-Path $ownRoot $Skill) "SKILL.md"))) {
            if ($SkillSharedRootAgents -contains $agent) {
                Write-Log INFO $Phase "skill_shared_root_only" "Skill is installed under the shared skills root, which is this agent's own install target" 0 "agent=$agent;skill=$Skill;shared=$(Join-Path $HOME '.agents\skills')"
            } else {
                Write-Log WARN $Phase "skill_not_copied_to_agent_root" "Skill is installed under the shared skills root but was not copied into this agent's own config dir" 0 "agent=$agent;skill=$Skill;shared=$(Join-Path $HOME '.agents\skills')"
            }
        }
    }
    Write-Log INFO $Phase "skill_verified" "$Skill verified for every targeted agent" 0 "agents=$($Agents -join ',')"
}

# ==============================================================================
# Pi install roots
#
# Concept: pi reads packages from TWO user-scope npm roots, and both must hold
# the same build or one silently shadows the other.
#
#   <agentDir>\npm         managed root: what `pi install` and
#                          `pi update --extensions` write and load
#   <agentDir>\extensions  shared resolution root: what setup-ai installs into so
#                          extension code can `import` these packages
#
# Every write into those roots goes through the helpers below, so npm behavior and
# artifact verification live in one place instead of being duplicated per module.
# ==============================================================================

# Prefer a caller-provided GitHub token, then the GitHub CLI's current login, so
# release metadata requests do not spend the unauthenticated API quota.
function Get-GitHubToken {
    $token = if ($env:GITHUB_TOKEN) { $env:GITHUB_TOKEN.Trim() } else { '' }
    if (-not $token -and (Test-Cmd gh)) {
        try {
            $token = (@(gh auth token 2>$null) -join '').Trim()
        } catch {
            $token = ''
        }
    }
    return $token
}

function Get-GitHubApiHeaders {
    $token = Get-GitHubToken
    $headers = @{ 'User-Agent' = 'setup-ai' }
    if ($token) { $headers['Authorization'] = "Bearer $token" }
    return $headers
}

# Append one line to a file only when that exact line is absent, so an existing
# .npmrc (user-owned, and it may hold other npm keys) is never rewritten or
# clobbered. Returns nothing: callers re-read the file to verify the result.
function Add-LineIfMissing {
    param([string]$Path, [string]$Line)
    $present = $false
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $present = [bool](Select-String -LiteralPath $Path -CaseSensitive -Pattern ('^' + [regex]::Escape($Line) + '$') -Quiet)
    }
    if (-not $present) { Add-Content -LiteralPath $Path -Value $Line }
}

# npm 12 turns URL/tarball ("remote") sources off by default and aborts with
# EALLOWREMOTE. pi runs its managed installs as
# `npm install <spec> --prefix <agentDir>/npm --legacy-peer-deps`, and npm resolves
# its local .npmrc from the prefix it is given, so the opt-in belongs in the
# install root itself - never globally, never in the caller's cwd.
# npm < 12 does not know the key, so it is only written when npm >= 12.
function Enable-NpmRemoteSources {
    param([string]$Dir)
    $phase = "pi-npm"
    $npmrc = Join-Path $Dir ".npmrc"

    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    # Mark the directory as an npm project root, so this helper can never make npm
    # walk up into an ancestor project.
    $dirPkgJson = Join-Path $Dir "package.json"
    if (-not (Test-Path -LiteralPath $dirPkgJson -PathType Leaf)) {
        Set-Content -LiteralPath $dirPkgJson -Value '{"name":"pi-extensions","private":true}'
    }

    if (-not (Test-Cmd npm)) {
        Write-Log WARN $phase "npm_missing" "npm is unavailable; remote-source opt-in was not written" 0 "dir=$Dir"
        return
    }

    $probeOk = Invoke-Step -Phase $phase -Optional -Verify -Action { $script:SetupAiNpmVersion = (npm --version).Trim() }
    if (-not $probeOk) {
        Write-Log WARN $phase "npm_version_unavailable" "Could not read the npm version; remote-source opt-in was not written" 0 "dir=$Dir"
        return
    }
    $npmVersion = $script:SetupAiNpmVersion
    $npmMajor = ($npmVersion -split '\.')[0]
    if ($npmMajor -notmatch '^[0-9]+$') {
        Write-Log WARN $phase "npm_version_unparsed" "Could not parse the npm version; remote-source opt-in was not written" 0 "version=$npmVersion"
        return
    }

    if ([int]$npmMajor -lt 12) {
        Write-Log INFO $phase "remote_sources_default" "npm $npmVersion fetches remote sources by default; no opt-in needed" 0 "npmrc=$npmrc"
        return
    }

    # Append-only: an existing .npmrc belongs to the user and may hold other keys.
    # SEC-06: allow-remote/allow-git are scoped to `root` (only URL/git specs in
    # this root's own package.json), never `all`, so a later pi install here
    # cannot silently fetch an arbitrary URL/git dependency.
    #
    # allow-scripts is the policy that has to survive `pi update --extensions`: an
    # approval written into package.json's allowScripts field is lost the next time pi
    # rewrites that file, and the blocked scripts come back as "pending". npm reads the
    # policy from .npmrc as well, and pi does not own that file.
    $allowScriptsLine = 'allow-scripts=' + ($Npm12InstallScriptPackages -join ',')
    Add-LineIfMissing -Path $npmrc -Line 'allow-remote=root'
    Add-LineIfMissing -Path $npmrc -Line 'allow-git=root'
    Add-LineIfMissing -Path $npmrc -Line $allowScriptsLine

    # Verify the file npm will actually read, not the write we intended.
    $verified = $false
    if (Test-Path -LiteralPath $npmrc -PathType Leaf) {
        $verified = [bool](Select-String -LiteralPath $npmrc -CaseSensitive -Pattern '^allow-remote=root$' -Quiet) -and [bool](Select-String -LiteralPath $npmrc -CaseSensitive -Pattern '^allow-git=root$' -Quiet) -and [bool](Select-String -LiteralPath $npmrc -CaseSensitive -Pattern ('^' + [regex]::Escape($allowScriptsLine) + '$') -Quiet)
    }
    if (-not $verified) {
        Write-Log ERROR $phase "remote_sources_unverified" "Could not enable remote sources; pi install/update would fail with EALLOWREMOTE" 1 "npmrc=$npmrc"
        throw "Could not enable npm remote sources ($npmrc)"
    }
    Write-Log INFO $phase "remote_sources_enabled" "npm $npmVersion remote (URL/tarball) sources enabled for this install root" 0 "npmrc=$npmrc"
}

# npm 12 blocks a dependency's install scripts until that package is explicitly
# approved, and `pi install` runs a plain `npm install` with no post-processing, so
# a blocked script never runs on a fresh machine. gentle-pi's postinstall is the
# load-bearing one: it installs the package-local gentle-ai review binary the `gga`
# gate uses; node-pty and pi-tool-display ship install scripts too.
#
# This is deliberately a post-install pass and NOT part of Enable-NpmRemoteSources:
# `npm install-scripts approve` only accepts an INSTALLED package (it exits ENOMATCH
# otherwise) and the npm-root helper runs before the first package exists, so on a
# fresh machine an approval there would be a silent no-op. The installer calls this
# once after the modules that install pi packages.
#
# Idempotent: every present target is approved and then rebuilt, and npm must report
# none of them pending afterwards, so the end state is the same on every run - and a
# build that failed on a previous run is retried. Approval is by NAME, not npm's
# default <pkg>@<version> pin: pi updates packages on its own (`pi update
# --extensions`), and a pinned entry stops covering the new version, re-blocking
# the script and silently removing what it installs (gentle-pi's review binary)
# until this pass runs again. An absent package and an npm without
# `install-scripts` are skips, never failures.

# Read npm's own install-script state and return the subset of $Names npm still
# reports as pending (unreviewed). Sets $script:SetupAiInstallScriptsStateOk so the
# caller can tell an empty list from an unreadable state; never throws.
function Get-PendingInstallScripts {
    param([string]$Dir, [string]$Phase, [string[]]$Names)
    $script:SetupAiInstallScriptsStateOk = $false
    $script:SetupAiInstallScriptsJson = ""
    $read = Invoke-Step -Phase $Phase -Optional -Verify -Action {
        $script:SetupAiInstallScriptsJson = (npm install-scripts ls --json --prefix $Dir | Out-String)
    }
    if (-not $read) { return @() }
    $pending = @()
    try {
        $state = $script:SetupAiInstallScriptsJson | ConvertFrom-Json
        if ($null -eq $state) { return @() }
        if ($null -ne $state.PSObject.Properties['allowScripts']) {
            foreach ($entry in @($state.allowScripts)) {
                if ($null -eq $entry) { continue }
                if (-not ($Names -contains $entry.name)) { continue }
                $changes = @()
                if ($null -ne $entry.PSObject.Properties['changes']) { $changes = @($entry.changes) }
                if (@($changes | Where-Object { $_.change -eq 'pending' }).Count -gt 0) { $pending += $entry.name }
            }
        }
        $script:SetupAiInstallScriptsStateOk = $true
        return $pending
    } catch {
        return @()
    }
}

# True when this npm enforces the npm 12 install-script gate. Probes the subcommand
# instead of trusting a version number: npm < 12, and any other package manager pi can
# be configured with, does not implement it.
function Test-NpmInstallScriptsSupport {
    param([string]$Phase)
    return [bool](Invoke-Step -Phase $Phase -Optional -Verify -Action { npm install-scripts --help | Out-Null })
}

function Approve-NpmInstallScripts {
    param([string]$Dir, [string]$Phase = "pi-npm")
    $pkgJson = Join-Path $Dir "package.json"
    # No project here means no pi package was ever installed into this root.
    if (-not (Test-Path -LiteralPath $pkgJson -PathType Leaf)) { return }
    if (-not (Test-Cmd npm)) {
        Write-Log WARN $Phase "npm_missing" "npm is unavailable; dependency install scripts cannot be approved" 0 "dir=$Dir"
        return
    }
    if (-not (Test-NpmInstallScriptsSupport -Phase $Phase)) {
        Write-Log INFO $Phase "install_scripts_unsupported" "This npm does not implement install-scripts; dependency install-script approval skipped" 0 "dir=$Dir"
        return
    }
    # The packages whose blocked install scripts the toolchain depends on; one that
    # is not installed in this root is a skip, never an error.
    $present = @()
    foreach ($pkg in $Npm12InstallScriptPackages) {
        if (Test-Path -LiteralPath (Join-Path $Dir "node_modules/$pkg/package.json") -PathType Leaf) { $present += $pkg }
    }
    if ($present.Count -eq 0) {
        Write-Log INFO $Phase "install_scripts_none_installed" "None of the install-script packages are installed; nothing to approve" 0 "dir=$Dir"
        return
    }
    # Approve every installed target and THEN run its script: approval alone does
    # not re-run a script that was blocked at install time (npm treats the package
    # as already installed), and skipping that would make a failed build permanent.
    # Re-running it is idempotent.
    foreach ($pkg in $present) {
        # Approval is a policy change and stays optional: a package that refuses it is
        # still covered by the rebuild check below.
        # --no-allow-scripts-pin approves the package by name, so the policy keeps
        # covering the versions pi installs later; npm collapses an existing pinned
        # entry for the same package into it.
        $null = Invoke-Step -Phase $Phase -Optional -Action { npm install-scripts approve --no-allow-scripts-pin $pkg --prefix $Dir }
        # The rebuild is load-bearing: a blocked postinstall can be the step that installs
        # a required artifact (gentle-pi ships its review binary this way), so a failure
        # here fails the run instead of degrading to a warning.
        # --foreground-scripts keeps build output and errors in the log.
        $null = Invoke-Step -Phase $Phase -Action { npm rebuild $pkg --foreground-scripts --prefix $Dir }
    }
    # An exit code is not proof that the artifact exists, so the load-bearing one is read
    # from disk: gentle-pi's postinstall is what installs the review binary.
    $gentlePiDir = Join-Path $Dir "node_modules/gentle-pi"
    if (Test-Path -LiteralPath $gentlePiDir -PathType Container) {
        $reviewBinary = @(Get-ChildItem -LiteralPath (Join-Path $gentlePiDir ".gentle-ai") -Recurse -File -Filter "gentle-ai*" -ErrorAction SilentlyContinue)
        if ($reviewBinary.Count -eq 0) {
            Write-Log ERROR $Phase "review_binary_missing" "gentle-pi review binary missing after its install scripts ran" 1 "dir=$Dir;expected=$gentlePiDir/.gentle-ai/*/gentle-ai*"
            throw "gentle-pi review binary missing after rebuild"
        }
        Write-Log INFO $Phase "review_binary_verified" "gentle-pi review binary present after the rebuild" 0 "binary=$($reviewBinary[0].FullName)"
    }
    # Verify by re-reading npm's own state: nothing we approved may still be pending.
    $pending = @(Get-PendingInstallScripts -Dir $Dir -Phase $Phase -Names $present)
    if (-not $script:SetupAiInstallScriptsStateOk) {
        # Fail closed: without npm's own state there is no proof the blocked scripts ran,
        # and reporting success would ship an unverified install.
        Write-Log ERROR $Phase "install_scripts_state_unreadable" "Could not re-read the npm install-script state to verify approval" 1 "dir=$Dir"
        throw "npm install-script state unreadable; approval could not be verified"
    }
    if ($pending.Count -gt 0) {
        Write-Log ERROR $Phase "install_scripts_unverified" "npm still reports install scripts as unapproved after approve" 1 "dir=$Dir;packages=$($pending -join ',')"
        throw "npm still reports install scripts as unapproved: $($pending -join ',')"
    }
    Write-Log INFO $Phase "install_scripts_approved" "Dependency install scripts approved and executed" 0 "dir=$Dir;packages=$($present -join ',')"
}

# Raw probe for the transient-rename marker: $true when the file exists and contains
# the marker. Never logs and never throws; callers decide what a miss means.
function Test-TransientRenameMarker {
    param([string]$IoJs)
    if (-not (Test-Path -LiteralPath $IoJs -PathType Leaf)) { return $false }
    try {
        return [bool](Select-String -LiteralPath $IoJs -SimpleMatch $PiWorkflowsRetryMarker -Quiet)
    } catch {
        # An unreadable artifact cannot be proven either; treat it as a miss.
        return $false
    }
}

# Prove an installed atomic-write module carries the transient-rename retry.
# Returns $false with a WARN when it cannot be proven, so callers decide the fallback.
function Assert-TransientRenameRetry {
    param([string]$IoJs, [string]$Phase, [string]$Context)

    if (-not (Test-Path -LiteralPath $IoJs -PathType Leaf)) {
        Write-Log WARN $Phase "retry_probe_missing" "Atomic-write module not found; cannot prove the transient-rename retry" 0 "path=$IoJs;context=$Context"
        return $false
    }
    if (-not (Test-TransientRenameMarker -IoJs $IoJs)) {
        Write-Log WARN $Phase "retry_missing" "Artifact has no transient-rename retry; EPERM-prone state writes stay unfixed" 0 "path=$IoJs;context=$Context;remedy=reinstall the latest pi-extensible-workflows release"
        return $false
    }
    Write-Log INFO $Phase "retry_verified" "Transient-rename retry present in the loaded artifact" 0 "path=$IoJs;context=$Context"
    return $true
}

# Prove every installed workflow copy carries the transient-rename retry
# AND the selected version. A copy counts only when anchored by its exact
# package.json path; a root without one holds no installed copy here, so it
# neither proves nor fails the check. Throws when any installed copy lacks
# io.js, the marker, or the expected version; a version mismatch is
# reported with root, expected and actual before throwing.
function Verify-PiWorkflowsRetry {
    param([string]$ExpectedVersion, [string[]]$Roots)

    $checked = 0
    $proven = 0
    foreach ($root in $Roots) {
        $rootPkg = Join-Path $root "node_modules\pi-extensible-workflows\package.json"
        if (-not (Test-Path -LiteralPath $rootPkg -PathType Leaf)) { continue }
        $checked++
        $actual = ''
        try { $actual = [string]((Get-Content -Raw -LiteralPath $rootPkg | ConvertFrom-Json).version) } catch { $actual = '' }
        if ($actual -cne $ExpectedVersion) {
            Write-Log ERROR "pi-workflows" "version_mismatch" "Installed pi-extensible-workflows version mismatch" 1 "root=$root;expected=$ExpectedVersion;actual=$actual"
            throw "Installed pi-extensible-workflows version mismatch (root=$root expected=$ExpectedVersion actual=$actual)"
        }
        $rootIo = Join-Path $root "node_modules\pi-extensible-workflows\dist\src\io.js"
        if (Assert-TransientRenameRetry -IoJs $rootIo -Phase "pi-workflows" -Context "root=$root") { $proven++ }
    }
    if ($proven -ne $checked) {
        Write-Log ERROR "pi-workflows" "retry_unproven" "An installed workflow artifact lacks the transient-rename retry" 1 "checked=$checked;proven=$proven;remedy=reinstall the latest pi-extensible-workflows release"
        throw "An installed workflow artifact lacks the transient-rename retry"
    }
    return $true
}

# Derive the id of a Pi package source, so a manifest line can be recognised
# as the workflow package the pi-workflows module owns. Identity comparisons
# for the readback check live in Get-PiPackageIdentity. An npm spec keeps its
# scope (the scope is part of the identity: @other/pi-extensible-workflows is
# not pi-extensible-workflows) and its bare form, so only the npm form of the
# owned package collides with the owned id. Git and local sources keep their
# full normalized identity (prefix + source with ref and .git stripped, git
# lowercased, leading ~ expanded, trailing slashes stripped), matching
# Get-PiPackageIdentity, so an unrelated source that merely shares the
# basename is never mistaken for the owned package (#188). A bare @scope/name
# has no npm: prefix, so it stays a local path, as Get-PiPackageIdentity
# treats it.
function Get-PiPackageId {
    param([string]$Spec)
    $spec = ([string]$Spec).Trim()
    # Windows counterpart of a POSIX path: a local source recorded by pi may use
    # backslashes on either side, so the id must not depend on the separator.
    $spec = $spec.Replace('\', '/')
    $kind = 'local'
    if ($spec.StartsWith('npm:', [StringComparison]::Ordinal)) {
        $kind = 'npm'
        $spec = $spec.Substring(4)
    } elseif ($spec.StartsWith('git:', [StringComparison]::Ordinal)) {
        $kind = 'git'
        $spec = $spec.Substring(4)
    } elseif ($spec.StartsWith('github:', [StringComparison]::Ordinal)) {
        $kind = 'git'
        $spec = $spec.Substring(7)
    }
    $hash = $spec.IndexOf('#')
    if ($hash -ge 0) { $spec = $spec.Substring(0, $hash) }
    if ($spec.EndsWith('.git', [StringComparison]::Ordinal)) { $spec = $spec.Substring(0, $spec.Length - 4) }
    # Strip a trailing @ref/@version, but keep a leading @scope.
    $at = $spec.LastIndexOf('@')
    if ($at -gt 0 -and $spec[$at - 1] -ne '/') { $spec = $spec.Substring(0, $at) }
    while ($spec.Length -gt 1 -and $spec.EndsWith('/', [StringComparison]::Ordinal)) { $spec = $spec.Substring(0, $spec.Length - 1) }
    if ($kind -eq 'npm') { return $spec }
    if ($kind -eq 'git') { return 'git:' + $spec.ToLowerInvariant() }
    if ($spec -eq '~') {
        $spec = $HOME.Replace('\', '/')
    } elseif ($spec.StartsWith('~/', [StringComparison]::Ordinal)) {
        $spec = $HOME.Replace('\', '/') + $spec.Substring(1)
    }
    return 'local:' + $spec
}

# Prove pi recorded a package by reading back pi's own registry, not by trusting
# the install command we just ran.
function Get-PiPackageIdentity {
    param([string]$Spec, [string]$BaseDir)
    $spec = ([string]$Spec).Trim()
    # Identity keeps scope and owner: comparing basenames made `npm:@scope/pkg`
    # match `npm:pkg`, and two `git:host/owner/repo` sources with the same repo name
    # match each other.
    if ($spec.StartsWith('npm:', [StringComparison]::Ordinal)) {
        $spec = $spec.Substring(4)
        $at = $spec.LastIndexOf('@')
        if ($at -gt 0) { $spec = $spec.Substring(0, $at) }
        return "npm:$spec"
    }
    if ($spec.StartsWith('git:', [StringComparison]::Ordinal)) {
        $spec = $spec.Substring(4)
        $hash = $spec.IndexOf('#')
        if ($hash -ge 0) { $spec = $spec.Substring(0, $hash) }
        if ($spec.EndsWith('.git', [StringComparison]::Ordinal)) { $spec = $spec.Substring(0, $spec.Length - 4) }
        $at = $spec.LastIndexOf('@')
        if ($at -gt 0) { $spec = $spec.Substring(0, $at) }
        return "git:$spec"
    }
    # Local sources may be recorded relative to the agent directory.
    # A leading ~ is the user profile, not a directory named "~" under the agent dir.
    if ($spec -eq '~' -or $spec.StartsWith('~/') -or $spec.StartsWith('~\')) {
        $spec = Join-Path $HOME $spec.Substring(1).TrimStart([char]'\', [char]'/')
    }
    $full = if ([System.IO.Path]::IsPathRooted($spec)) { [System.IO.Path]::GetFullPath($spec) } else { [System.IO.Path]::GetFullPath((Join-Path $BaseDir $spec)) }
    return "local:" + $full.ToLowerInvariant()
}

# Exact registered sources whose identity equals $Spec's (issue #103). A missing
# settings.json is an empty registry; an unreadable or malformed one throws, so every
# caller fails closed. Mirrors pi_package_node `matches` in setup-ai.sh.
function Get-PiPackageMatches {
    param([string]$Spec)
    $settings = Join-Path $PiAgentDir "settings.json"
    if (-not (Test-Path -LiteralPath $settings)) { return @() }
    $parsed = Get-Content -Raw -LiteralPath $settings -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $entries = @()
    if ($null -ne $parsed -and $null -ne $parsed.PSObject.Properties['packages']) {
        if ($null -eq $parsed.packages) { return @() }
        if ($parsed.packages -isnot [array]) { throw "pi settings.json packages is not an array ($settings)" }
        $entries = @($parsed.packages)
    }
    $want = Get-PiPackageIdentity -Spec $Spec -BaseDir $PiAgentDir
    $found = @()
    foreach ($entry in $entries) {
        $source = if ($entry -is [string]) { $entry } elseif ($null -ne $entry -and $null -ne $entry.PSObject.Properties['source']) { $entry.source } else { $null }
        if ($source -isnot [string] -or -not $source.Trim()) { throw "pi settings.json holds a package entry without a source ($settings)" }
        if ((Get-PiPackageIdentity -Spec $source -BaseDir $PiAgentDir) -ieq $want) { $found += $source }
    }
    return $found
}

# Receipts live under setup-ai's own state directory, named by the sha256 of the
# lower-case identity, so setup-ai.sh computes the same name.
function Get-PiPackageReceiptPath {
    param([string]$Spec)
    if (-not $env:LOCALAPPDATA) { return $null }
    $identity = (Get-PiPackageIdentity -Spec $Spec -BaseDir $PiAgentDir).ToLowerInvariant()
    $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($identity))).ToLowerInvariant()
    return Join-Path $env:LOCALAPPDATA 'setup-ai' 'ownership' 'pi-packages' "$digest.json"
}

# A link under setup-ai's own state directory could make a receipt claim, or clobber,
# a file outside it.
function Test-PiPackageReceiptLocation {
    param([string]$Path)
    $directory = Split-Path -Parent $Path
    $ownership = Split-Path -Parent $directory
    foreach ($item in @((Split-Path -Parent $ownership), $ownership, $directory, $Path)) {
        if (-not (Test-Path -LiteralPath $item)) { continue }
        $info = Get-Item -Force -LiteralPath $item
        if ($info.LinkType -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $false }
        if ($info.PSIsContainer -eq ($item -eq $Path)) { return $false }
    }
    return $true
}

# One answer for install verification: State is absent | unowned | owned | blocked.
# Mirrors pi_package_ownership_state in setup-ai.sh.
function Get-PiPackageOwnershipState {
    param([string]$Spec)
    $result = { param($State, $Source = '', $Reason = '') [pscustomobject]@{ State = $State; Source = $Source; Reason = $Reason } }
    try { $registered = @(Get-PiPackageMatches -Spec $Spec) } catch { return & $result 'blocked' '' 'Pi settings unreadable or malformed' }
    if ($registered.Count -eq 0) { return & $result 'absent' }
    $path = Get-PiPackageReceiptPath -Spec $Spec
    if (-not $path -or -not (Test-PiPackageReceiptLocation -Path $path)) { return & $result 'blocked' '' 'ownership receipt path unsafe' }
    if (-not (Test-Path -LiteralPath $path)) { return & $result 'unowned' }
    if ($registered.Count -gt 1) { return & $result 'blocked' '' 'duplicate registrations' }
    $want = Get-PiPackageIdentity -Spec $Spec -BaseDir $PiAgentDir
    try {
        $receipt = Get-Content -Raw -LiteralPath $path -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $valid = $receipt.schemaVersion -eq 1 -and $receipt.identity -ieq $want -and $receipt.source -is [string] -and
            ((Get-PiPackageIdentity -Spec $receipt.source -BaseDir $PiAgentDir) -ieq $want) -and
            $receipt.agentDir -ieq [IO.Path]::GetFullPath($PiAgentDir)
    } catch {
        $valid = $false
    }
    if (-not $valid) { return & $result 'blocked' '' 'ownership receipt invalid' }
    if ($receipt.source -cne $registered[0]) { return & $result 'blocked' '' 'registration changed since setup-ai installed it' }
    return & $result 'owned' $receipt.source
}

# Publish without overwriting a receipt setup-ai cannot verify. A valid receipt for
# this identity with a stale source is replaced: the only caller proved this exact
# registration absent before installing it, so the new source is the one just created.
# A foreign or corrupt receipt is kept byte-identical, and the caller's ownership
# check decides whether the result vouches for this registration.
function Write-PiPackageReceipt {
    param([string]$Spec, [string]$Source)
    $path = Get-PiPackageReceiptPath -Spec $Spec
    if (-not $path -or -not (Test-PiPackageReceiptLocation -Path $path)) { return $false }
    try {
        $json = [ordered]@{
            schemaVersion = 1
            identity = (Get-PiPackageIdentity -Spec $Spec -BaseDir $PiAgentDir).ToLowerInvariant()
            source = $Source
            agentDir = [IO.Path]::GetFullPath($PiAgentDir)
        } | ConvertTo-Json -Compress
    } catch {
        return $false
    }
    if (Test-Path -LiteralPath $path) {
        $receipt = $null
        try {
            $receipt = Get-Content -Raw -LiteralPath $path -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            $want = Get-PiPackageIdentity -Spec $Spec -BaseDir $PiAgentDir
            $valid = $receipt.schemaVersion -eq 1 -and $receipt.identity -ieq $want -and $receipt.source -is [string] -and
                ((Get-PiPackageIdentity -Spec $receipt.source -BaseDir $PiAgentDir) -ieq $want) -and
                $receipt.agentDir -ieq [IO.Path]::GetFullPath($PiAgentDir)
        } catch {
            $valid = $false
        }
        if (-not $valid -or $receipt.source -ceq $Source) { return $true }
        $tmp = Join-Path (Split-Path -Parent $path) ([IO.Path]::GetRandomFileName())
        try {
            [IO.File]::WriteAllText($tmp, $json)
            if (-not (Test-PiPackageReceiptLocation -Path $path)) { Remove-Item -LiteralPath $tmp -Force; return $false }
            Move-Item -LiteralPath $tmp -Destination $path -Force -ErrorAction Stop
            return $true
        } catch {
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
            return $false
        }
    }
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
        if (-not (Test-PiPackageReceiptLocation -Path $path)) { return $false }
        # Without -Force, New-Item refuses to replace a file created in the meantime.
        New-Item -ItemType File -Path $path -Value $json -ErrorAction Stop | Out-Null
        return $true
    } catch {
        return $false
    }
}

# Own only a registration this exact install created: absent before, installed, and
# read back as exactly one entry. A pre-existing, upgraded or duplicated one is never
# claimed, and a registration whose receipt cannot be verified stays in place.
function Install-PiPackageOwned {
    param([string]$Phase, [string]$Spec)
    try {
        $before = @(Get-PiPackageMatches -Spec $Spec)
    } catch {
        Write-Log ERROR $Phase "settings_unreadable" "pi settings.json could not be parsed; cannot prove the package was absent before install" 1 "spec=$Spec;settings=$(Join-Path $PiAgentDir 'settings.json')"
        throw "pi settings.json could not be parsed before installing $Spec"
    }
    $null = Invoke-Step -Phase $Phase -Action { pi install $Spec }
    Assert-PiPackageRegistered -Phase $Phase -Spec $Spec
    if ($before.Count -gt 0) {
        Write-Log INFO $Phase "pi_registration_unowned" "The package was registered before this install; setup-ai does not claim it" 0 "spec=$Spec"
        return
    }
    $after = @(Get-PiPackageMatches -Spec $Spec)
    if ($after.Count -ne 1) {
        Write-Log ERROR $Phase "pi_registration_ambiguous" "pi settings.json does not hold exactly one entry for the package; ownership not recorded" 1 "spec=$Spec;settings=$(Join-Path $PiAgentDir 'settings.json')"
        throw "pi settings.json does not hold exactly one entry for $Spec"
    }
    $state = if (Write-PiPackageReceipt -Spec $Spec -Source $after[0]) { Get-PiPackageOwnershipState -Spec $Spec } else { $null }
    if ($null -eq $state -or $state.State -ne 'owned' -or $state.Source -cne $after[0]) {
        Write-Log ERROR $Phase "pi_receipt_unverified" "Could not publish a verified ownership receipt; the registration stays and uninstall will not remove it" 1 "spec=$Spec;receipt=$(Get-PiPackageReceiptPath -Spec $Spec)"
        throw "Could not publish a verified ownership receipt for $Spec"
    }
    Write-Log INFO $Phase "pi_registration_owned" "Ownership receipt published for the registration this install created" 0 "spec=$Spec;source=$($after[0])"
}

function Assert-PiPackageRegistered {
    param([string]$Phase, [string]$Spec)
    $settings = Join-Path $PiAgentDir "settings.json"

    if (-not (Test-Path -LiteralPath $settings -PathType Leaf)) {
        Write-Log ERROR $Phase "settings_missing" "pi settings.json not found; cannot verify installed packages" 1 "path=$settings"
        throw "pi settings.json not found ($settings)"
    }
    try {
        $found = @(Get-PiPackageMatches -Spec $Spec).Count -gt 0
    } catch {
        # An unparsable registry cannot prove the registration: fail closed
        # instead of reporting the package as missing.
        Write-Log ERROR $Phase "settings_unreadable" "pi settings.json could not be parsed; cannot prove the package state" 1 "path=$settings"
        throw "pi settings.json could not be parsed ($settings)"
    }
    if ($found) {
        Write-Log INFO $Phase "package_registered" "pi registered the package" 0 "spec=$Spec"
        return
    }
    Write-Log ERROR $Phase "package_not_registered" "pi did not register the package in settings.json" 1 "spec=$Spec;settings=$settings"
    throw "pi did not register the package in settings.json ($Spec)"
}

# Resolve the Pi package manifest. Order: explicit override, then the Pi config
# repo (~/.pi/agent usually symlinks into a dotenv checkout), then a profile kept
# next to the installer. Returns the chosen path, or $null when none exists.
function Get-PiPackagesManifest {
    $candidates = @($PiPackagesFile, (Join-Path $PiAgentDir "pi-packages.txt"), (Join-Path $ScriptDir "pi-packages.txt"))
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate }
    }
    return $null
}

# ==============================================================================
# Module registry
# ==============================================================================

$ModuleOrder = @('base','node','bun','toon','lea','graphify','llmlingua','pi','ai-memory','skillopt-sleep','go','ee','skills','herdr','claude-code','codex','antigravity','opencode','gentle-ai','dotenv','lazyvim','pi-packages','pi-workflows','cockpit','cliproxyapi','remote','extras')
# The launcher passes this ordered selection through -Only for the Gentle AI preset.
$GentleAiPreset = @('base','node','pi','pi-workflows','gentle-ai')

$ModuleDesc = [ordered]@{
    'base'         = 'System packages (build tools, git, gh, python, neovim, jq, imagemagick, go, clipboard)'
    'node'         = 'Node.js 22+ + pinned npm (nvm on Unix, winget on Windows)'
    'bun'          = 'Bun runtime'
    'toon'         = 'TOON CLI converter (installed; verify: toon --version)'
    'lea'          = 'LEA context encoder (installed vendored module; verify: node -e encodeLEA)'
    'graphify'     = 'graphify code knowledge graph and MCP server (uv tool install graphifyy[mcp]; verify: graphify --version)'
    'llmlingua'    = 'LLMLingua CPU library only (installed uv venv; verify: Python import)'
    'pi'           = 'pi.dev coding agent CLI'
    'lazyvim'      = 'Neovim x86_64 tarball and LazyVim starter (headless sync)'
    'pi-packages'  = 'Extra Pi packages from a declarative manifest (pi-packages.txt)'
    'go'           = 'Go toolchain'
    'dotenv'       = 'darkrei08/pi-dotenv config (clones + syncs pi/agent config; Linux also runs setup_env.sh)'
    'ai-memory'    = 'ai-memory-kit aimem CLI and templates'
    'skillopt-sleep' = 'SkillOpt-Sleep runtime for recurring-task mining and gated skill evolution (optional)'
    'ee'           = 'Engineering Excellence skill (npx skills add, all detected agents)'
    'skills'       = 'Upstream agent skills (herdr, grilling, research, typescript-advanced, show-me, archify, ...) via npx skills add'
    'pi-workflows' = 'pi-extensible-workflows (published release + npm 12 remote sources for pi installs)'
    'herdr'        = 'herdr terminal multiplexer'
    'claude-code'  = 'Anthropic Claude Code CLI'
    'gentle-ai'    = 'gentle-ai / gga ecosystem configurator (per-agent select + MCP) + gentle-pi'
    'codex'        = 'OpenAI Codex CLI'
    'antigravity'  = 'Google Antigravity CLI (agy)'
    'opencode'     = 'opencode agent CLI (opencode-ai)'
    'cockpit'      = 'cockpit-tools desktop GUI app (optional, CC BY-NC-SA)'
    'cliproxyapi'  = 'CLIProxyAPI + CPA Usage Keeper: local Docker Compose stack (default), or a remote client (CLIPROXYAPI_MODE=remote), or disabled (optional, opt-in)'
    'remote'       = 'setup-ai-remote SSH management CLI (pinned release download, SHA-256 + attestation verified; verify: setup-ai-remote version)'
    'extras'       = 'Optional shared Taste, Humanizer, HeroUI, Emil design, MJML email, and Impeccable skills'
}
$ModuleOptional = @{ 'skillopt-sleep' = $true; 'toon' = $true; 'lea' = $true; 'graphify' = $true; 'llmlingua' = $true; 'cockpit' = $true; 'cliproxyapi' = $true; 'remote' = $true; 'extras' = $true }

# ==============================================================================
# Modules
# ==============================================================================

function Set-KeyboardLayouts {
    # Windows ships a single input language; typing Italian accents or US punctuation then
    # fails or silently swaps layouts mid-word. Keep both available without touching the
    # current default (the first entry stays active).
    $required = @('en-US', 'it-IT')
    try {
        $list = Get-WinUserLanguageList
        $tags = @($list | ForEach-Object { $_.LanguageTag })
        $missing = @($required | Where-Object { $tags -notcontains $_ })
        if ($missing.Count -eq 0) {
            Write-Log INFO "base" "already_present" "Input languages en-US and it-IT available"
            return
        }
        foreach ($tag in $missing) { $list.Add($tag) }
        Set-WinUserLanguageList -LanguageList $list -Force
        Write-Log INFO "base" "step_ok" ("Input languages added: " + ($missing -join ', ')) 0 "added=$($missing -join ',')"
    } catch {
        Write-Log WARN "base" "keyboard_layouts_unavailable" ("Could not set input languages: " + $_.Exception.Message)
    }
}

function Mod-Base {
    Write-Log INFO "base" "start" "Core dev tools (winget)"
    Set-KeyboardLayouts
    Install-Winget -Id "Git.Git" -Phase "base"
    Install-Winget -Id "GitHub.cli" -Phase "base"
    Install-Winget -Id "Python.Python.3.12" -Phase "base"
    Install-Winget -Id "Neovim.Neovim" -Phase "base"
    # Parity with the advertised description and the Bash base module.
    Install-Winget -Id "jqlang.jq" -Phase "base"
    Install-Winget -Id "ImageMagick.ImageMagick" -Phase "base"
    Install-Winget -Id "GoLang.Go" -Phase "base"
    # Search and shell tooling the agent relies on (parity with the Bash base module).
    Install-Winget -Id "BurntSushi.ripgrep.MSVC" -Phase "base"
    Install-Winget -Id "junegunn.fzf" -Phase "base"
    Install-Winget -Id "koalaman.shellcheck" -Phase "base"
    # Build tools (parity with build-essential): VS Build Tools + C++ workload.
    if (-not (Test-Cmd winget)) { throw "winget not available; cannot install build tools" }
    $vsId = "Microsoft.VisualStudio.2022.BuildTools"
    $vsWhere = if (${env:ProgramFiles(x86)}) {
        Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    } else {
        $null
    }
    $workloadPresent = $false
    if ($vsWhere -and (Test-Path $vsWhere)) {
        $script:SetupAiVsInstallPath = ""
        $probeOk = Invoke-Step -Phase "base" -Optional -Verify -Action {
            $script:SetupAiVsInstallPath = (& $vsWhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath).Trim()
        }
        $workloadPresent = $probeOk -and [bool]$script:SetupAiVsInstallPath
    }
    if (-not $workloadPresent) {
        Invoke-Step -Phase "base" -Action {
            winget install -e --id $vsId --force --accept-package-agreements --accept-source-agreements `
                --override "--quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
        }
    } else {
        Write-Log INFO "base" "already_present" "Visual Studio C++ workload already installed"
    }
    if (-not $vsWhere -or -not (Test-Path $vsWhere)) {
        throw "Visual Studio Installer vswhere.exe not found; cannot verify C++ workload"
    }
    Invoke-Step -Phase "base" -Verify -Action {
        $script:SetupAiVsInstallPath = (& $vsWhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath).Trim()
    }
    if (-not $script:SetupAiVsInstallPath) {
        throw "Visual Studio C++ workload missing after Build Tools installation"
    }
    Update-SessionPath
}

function Mod-Node {
    Write-Log INFO "node" "start" "Node.js"
    # Upgrade only when the current runtime is below the workflow minimum; a
    # current WinGet package otherwise returns a non-zero "no update" status.
    # A runtime that already meets the minimum is enough, whichever package
    # provides it: the pinned MSI refuses to install beside an existing Node
    # (LaunchCondition, MSI 1603), which failed the whole module.
    if (Test-NodeMinimum) {
        Write-Log INFO "node" "already_present" "Node.js $script:SetupAiNodeVersionProbe meets the minimum"
    } else {
        Install-Winget -Id "OpenJS.NodeJS.22" -Phase "node" -Upgrade
    }
    Update-SessionPath
    # winget's PATH refresh can still lag; add the default install dir directly.
    $nodeDir = Join-Path $env:ProgramFiles "nodejs"
    if ((-not (Test-Cmd node)) -and (Test-Path (Join-Path $nodeDir "node.exe"))) {
        $env:Path = "$nodeDir;$env:Path"
    }
    if (-not (Test-Cmd node)) {
        throw "node not found on PATH after install"
    }
    if (-not (Test-Cmd npm)) {
        throw "npm not found on PATH after Node.js install"
    }
    # SEC-05: pinned npm (not the latest dist-tag); readback fails closed on drift.
    # Dry-run plans the install only - the pinned binary does not exist yet to read back.
    Invoke-Step -Phase "node" -Action { npm install -g "npm@$NpmVersion" }
    if (-not $DryRun) {
        Invoke-Step -Phase "node" -Verify -Action { $script:SetupAiNpmVersionReadback = (npm --version | Out-String).Trim() }
        if ($script:SetupAiNpmVersionReadback -cne $NpmVersion) {
            Write-Log ERROR "node" "version_mismatch" "Installed npm version does not match the pin" 1
            throw "Installed npm version '$script:SetupAiNpmVersionReadback' does not match the pin '$NpmVersion'"
        }
    }
    Assert-NodeMinimum
}

function Mod-Bun {
    Write-Log INFO "bun" "start" "Bun"
    if (Test-Cmd bun) {
        Invoke-Step -Phase "bun" -Verify -Action { bun --version }
        # Parity with mod_bun (sh): a pre-existing bun still proves the pin.
        $bunVersionActual = ((bun --version).Trim() -replace '^v', '')
        # #231: pin is 'bun-v1.4.5' (installer arg form) but `bun --version` prints '1.4.5'.
        if ($bunVersionActual -cne (($BunVersion -replace '^bun-', '') -replace '^v', '')) {
            Write-Log ERROR "bun" "version_mismatch" "Installed Bun version does not match the pin" 1
            throw "Installed Bun version '$bunVersionActual' does not match the pin '$BunVersion'"
        }
        Write-Log INFO "bun" "already_present" "bun already installed"
        return
    }
    Install-PinnedRemoteScript -Phase "bun" -Url "https://bun.sh/install.ps1" -Sha256 $BunInstallSha256 -Mode Iex -ScriptArguments @{ Version = $BunVersion }
    # #229: the installer updates the User PATH registry, not this process; re-read
    # it (same pattern as Mod-Pi) or Test-Cmd reports a false install_missing.
    Update-SessionPath
    if (Test-Cmd bun) {
        $bunVersionActual = ((bun --version).Trim() -replace '^v', '')
        # #231: pin is 'bun-v1.4.5' (installer arg form) but `bun --version` prints '1.4.5'.
        if ($bunVersionActual -cne (($BunVersion -replace '^bun-', '') -replace '^v', '')) {
            Write-Log ERROR "bun" "version_mismatch" "Installed Bun version does not match the pin" 1
            throw "Installed Bun version '$bunVersionActual' does not match the pin '$BunVersion'"
        }
        Invoke-Step -Phase "bun" -Verify -Action { bun --version }
        Write-Log INFO "bun" "installed" "bun available after remote installer"
    } else {
        Write-Log ERROR "bun" "install_missing" "bun not found on PATH after remote installer" 1
        throw "bun not found on PATH after remote installer"
    }
}

function Mod-Toon {
    $phase = 'toon'
    Write-Log INFO $phase 'start' 'TOON CLI'
    if (-not (Test-Cmd bun)) { throw 'bun not found; TOON requires Bun' }
    $script:SetupAiToonVersion = ''
    if (Test-Cmd toon) {
        $verified = Invoke-Step -Phase $phase -Optional -Verify -Action { $script:SetupAiToonVersion = (toon --version).Trim() }
        if ($verified -and $script:SetupAiToonVersion -eq $ToonVersion) {
            Write-Log INFO $phase 'already_present' "TOON CLI $ToonVersion already installed"
            return
        }
    }
    Invoke-Step -Phase $phase -Action { bun add --global --exact "$ToonPackage@$ToonVersion" }
    $script:SetupAiToonVersion = ''
    Invoke-Step -Phase $phase -Verify -Action { $script:SetupAiToonVersion = (toon --version).Trim() }
    if ($script:SetupAiToonVersion -ne $ToonVersion) { throw "TOON CLI version mismatch after installation (expected $ToonVersion, got $($script:SetupAiToonVersion))" }
    Write-Log INFO $phase 'verified' "TOON CLI $ToonVersion installed"
}

function Mod-Lea {
    $phase = 'lea'
    Write-Log INFO $phase 'start' 'LEA context encoder'
    $source = Join-Path $ScriptDir 'vendor\wz-ai-context-formats.cjs'
    $targetDir = $LeaPrefix
    $target = Join-Path $targetDir 'wz-ai-context-formats.cjs'
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Vendored LEA source missing: $source" }
    New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
    Invoke-Step -Phase $phase -Action { Copy-Item -LiteralPath $source -Destination $target -Force }
    Invoke-Step -Phase $phase -Verify -Action {
        node -e 'const formats = require(process.argv[1]); const output = formats.encodeLEA({sources: {S1: "fixture"}, evidence: [{id: "E1", source: "S1", content: "ok"}]}); if (!output.includes("### SOURCE DICTIONARY") || !output.includes("| E1 | [S1] | ok |")) process.exit(1)' $target
    }
    Write-Log INFO $phase 'verified' 'Vendored LEA formatter installed and verified' 0 "path=$target"
}

function Mod-Graphify {
    $phase = 'graphify'
    Write-Log INFO $phase 'start' 'graphify code knowledge graph'
    Ensure-Uv
    $script:SetupAiGraphifyVersion = ''
    # uv tool install is idempotent: an existing graphifyy environment is resolved
    # in place, so a second run upgrades instead of failing.
    # The mcp extra is required: graphify-mcp ships without it and dies at startup
    # with ModuleNotFoundError, so the plain package installs a broken server.
    Invoke-Step -Phase $phase -Action { & uv tool install 'graphifyy[mcp]' }
    Invoke-Step -Phase $phase -Verify -Action { $script:SetupAiGraphifyVersion = (graphify --version).Trim() }
    if (-not $script:SetupAiGraphifyVersion) { throw 'graphify --version printed nothing after installation' }
    if (-not (Test-Cmd graphify-mcp)) { throw 'graphify-mcp not found on PATH after uv tool install graphifyy[mcp]' }
    # The binary exists even without the extra, so presence proves nothing: the
    # server itself aborts on `import mcp`. Verify the import in the tool env.
    $graphifyVenv = Join-Path (uv tool dir) 'graphifyy'
    $graphifyPython = @(
        (Join-Path $graphifyVenv 'bin/python'),
        (Join-Path $graphifyVenv 'Scripts/python.exe')
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $graphifyPython) { throw "graphify tool environment not found under $graphifyVenv" }
    Invoke-Step -Phase $phase -Verify -Action { & $graphifyPython -c 'import mcp' }
    Write-Log INFO $phase 'verified' 'graphify CLI and MCP server verified' 0 "version=$($script:SetupAiGraphifyVersion)"
}

function Mod-Llmlingua {
    $phase = 'llmlingua'
    Write-Log INFO $phase 'start' 'LLMLingua'
    Ensure-Uv
    $spec = @("llmlingua==$LlmlinguaVersion", "torch==$LlmlinguaTorchVersion")
    $venv = Join-Path $LlmlinguaPrefix 'venv'
    $python = Join-Path $venv 'Scripts\python.exe'
    New-Item -ItemType Directory -Force -Path $LlmlinguaPrefix | Out-Null
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
        if ((Test-Path -LiteralPath $venv -PathType Container) -and (Test-Path -LiteralPath (Join-Path $venv 'pyvenv.cfg') -PathType Leaf) -and (-not (Get-Item -LiteralPath $venv -Force).LinkType) -and (Select-String -LiteralPath (Join-Path $venv 'pyvenv.cfg') -Pattern '^uv = ' -Quiet)) {
            # Partial venv (uv-created pyvenv.cfg without python): uv venv
            # refuses to reuse the existing directory, so recreate it with
            # --clear. Ownership: the prefix is setup-ai's own state dir
            # (~/.local/share/setup-ai/llmlingua by default); overriding
            # LLMLINGUA_PREFIX delegates that venv directory to this
            # module. The cfg `uv =` line proves uv created the venv, and
            # this branch is unreachable while python exists, so a working
            # user venv is never cleared. A non-venv directory never is.
            Invoke-Step -Phase $phase -Action { uv venv --clear --python $LlmlinguaPythonVersion $venv }
        } else {
            Invoke-Step -Phase $phase -Action { uv venv --python $LlmlinguaPythonVersion $venv }
        }
    }
    $verifyCode = "from importlib.metadata import version; from llmlingua import PromptCompressor; import torch; assert version('llmlingua') == '$LlmlinguaVersion'; assert torch.__version__ == '$LlmlinguaTorchVersion'; assert PromptCompressor.__name__ == 'PromptCompressor'; assert not torch.cuda.is_available(); print(torch.__version__)"
    $script:SetupAiLlmlinguaRuntime = ''
    if (Test-Path -LiteralPath $python -PathType Leaf) {
        $verified = Invoke-Step -Phase $phase -Optional -Verify -Action {
            $script:SetupAiLlmlinguaRuntime = (& $python -c $verifyCode)
        }
        if ($verified) {
            Write-Log INFO $phase 'runtime_verified' 'Existing CPU-only LLMLingua environment verified' 0 "python=$python;version=$LlmlinguaVersion;torch=$LlmlinguaTorchVersion"
            return
        }
    }
    $script:SetupAiLlmlinguaPlan = ''
    Invoke-Step -Phase $phase -Verify -Action {
        $script:SetupAiLlmlinguaPlan = (uv pip install --dry-run --python $python --index-url $LlmlinguaCpuIndexUrl --extra-index-url $LlmlinguaPypiIndexUrl --index-strategy unsafe-best-match @spec 2>&1 | Out-String)
    }
    if ($script:SetupAiLlmlinguaPlan -match '(?m)^\s*\+\s+(nvidia-|cuda-)' -or $script:SetupAiLlmlinguaPlan -notmatch [regex]::Escape("+ torch==$LlmlinguaTorchVersion")) {
        throw "Refusing LLMLingua install because uv did not resolve the pinned CPU-only torch wheel; no download started (version $LlmlinguaVersion; torch $LlmlinguaTorchVersion)"
    }
    Invoke-Step -Phase $phase -Action { uv pip install --python $python --index-url $LlmlinguaCpuIndexUrl --extra-index-url $LlmlinguaPypiIndexUrl --index-strategy unsafe-best-match @spec }
    Invoke-Step -Phase $phase -Verify -Action { & $python -c $verifyCode }
    Write-Log INFO $phase 'verified' 'Installed and verified CPU-only LLMLingua without a compressor model' 0 "python=$python;version=$LlmlinguaVersion;torch=$LlmlinguaTorchVersion"
}

function Get-ToolPathDirectories {
    # Directories the tools put on PATH themselves, which a registry rebuild drops:
    # npm's prefix holds the CLI shims, Git's usr\bin holds `sh` for those shims.
    $dirs = @()
    if ($env:ProgramFiles) {
        $dirs += (Join-Path $env:ProgramFiles 'nodejs')
        $dirs += (Join-Path $env:ProgramFiles 'Git\usr\bin')
        $dirs += (Join-Path $env:ProgramFiles 'Git\bin')
    }
    if ($env:APPDATA) { $dirs += (Join-Path $env:APPDATA 'npm') }
    return $dirs
}

function Merge-PathEntry {
    param([string]$PathList, [string]$Directory)
    # Returns the new list, or $null when nothing changes. Pure, so the behaviour is
    # testable on platforms without a User PATH scope.
    if (-not $Directory) { return $null }
    $entries = @($PathList -split ';' | Where-Object { $_ })
    if ($entries -contains $Directory) { return $null }
    return (@($entries) + $Directory) -join ';'
}

function Add-UserPathDirectory {
    param([string]$Directory)
    # Persist, because a registry rebuild and the next session would otherwise drop
    # the directory an installer added for itself (agy, for example, only warns).
    if (-not $Directory -or -not (Test-Path -LiteralPath $Directory)) { return }
    $merged = Merge-PathEntry -PathList ([Environment]::GetEnvironmentVariable('Path','User')) -Directory $Directory
    if ($null -eq $merged) { return }
    [Environment]::SetEnvironmentVariable('Path', $merged, 'User')
}

function Add-ToolDirectoriesToPath {
    param([string[]]$Directory)
    foreach ($dir in ($Directory | Where-Object { $_ })) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        # Append, never prepend: Git usr\bin ships a GNU tar that reads "C:\..." as a
        # remote host, so it must stay behind the tar.exe in System32.
        if (($env:Path -split ';') -notcontains $dir) { $env:Path = "$env:Path;$dir" }
    }
}

function Mod-Pi {
    Write-Log INFO "pi" "start" "pi.dev CLI"
    # Establish the same extension/skill roots as Bash even when pi is already installed.
    New-Item -ItemType Directory -Force -Path $PiExtDir | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $PiAgentDir "skills") | Out-Null
    New-Item -ItemType Directory -Force -Path $PiNpmDir | Out-Null
    # pi's managed npm root is where `pi install` and `pi update --extensions` land.
    # npm 12 refuses URL/tarball dependencies in that root unless it opts in, so
    # configure it as soon as the root exists - independent of any workflow module.
    Enable-NpmRemoteSources -Dir $PiNpmDir
    if (Test-Cmd pi) { Write-Log INFO "pi" "already_present" "pi already installed"; return }
    Install-PinnedRemoteScript -Phase "pi" -Url "https://pi.dev/install.ps1" -Sha256 $PiInstallSha256 -Mode File
    Update-SessionPath
    if (Test-Cmd pi) {
        Write-Log INFO "pi" "installed" "pi available after remote installer"
    } else {
        Write-Log ERROR "pi" "install_missing" "pi not found on PATH after remote installer" 1
        throw "pi not found on PATH after remote installer"
    }
}

function Mod-Go {
    Write-Log INFO "go" "start" "Go toolchain"
    if (Test-Cmd go) {
        Invoke-Step -Phase "go" -Verify -Action { go version }
        Write-Log INFO "go" "already_present" "Go already installed"
        return
    }
    Install-Winget -Id "GoLang.Go" -Phase "go"
    Update-SessionPath
    if (Test-Cmd go) {
        Write-Log INFO "go" "installed" "Go available after PATH refresh"
    } else {
        throw "Go not on PATH after install"
    }
}

function Get-DotenvSettingsEntrySource {
    param($Entry)
    if ($null -eq $Entry) { return '' }
    if ($Entry -is [string]) { return [string]$Entry }
    if ($null -ne $Entry.PSObject.Properties['source']) { return [string]$Entry.source }
    return ''
}

function Merge-DotenvSettingsEntry {
    param($SourceEntry, $TargetEntry)
    $srcIsObj = $null -ne $SourceEntry -and $SourceEntry -isnot [string]
    $dstIsObj = $null -ne $TargetEntry -and $TargetEntry -isnot [string]
    if ($srcIsObj -and $dstIsObj) {
        foreach ($prop in $TargetEntry.PSObject.Properties) {
            if ($null -eq $SourceEntry.PSObject.Properties[$prop.Name]) {
                $SourceEntry | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value
            }
        }
        return $SourceEntry
    }
    if ($dstIsObj) { return $TargetEntry }
    return $SourceEntry
}

function Merge-DotenvSettings {
    # Ownership-aware merge for the shared settings.json: dotenv owns config
    # keys, but packages registered at runtime (gentle-ai module, pi itself,
    # the operator) must survive the sync. Top-level keys: source wins;
    # target-only keys preserved. Packages: union by canonical identity;
    # shared identities keep target-only selectors (e.g. extensions filters).
    param([string]$SourcePath, [string]$TargetPath)
    $src = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($SourcePath))
    $dst = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($TargetPath))
    $targetCanonical = $dst | ConvertTo-Json -Depth 100 -Compress
    $merged = $dst
    foreach ($prop in $src.PSObject.Properties) {
        if ($prop.Name -eq 'packages') { continue }
        if ($null -ne $merged.PSObject.Properties[$prop.Name]) { $merged.$($prop.Name) = $prop.Value }
        else { $merged | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value }
    }
    $preserved = 0
    if ($null -ne $src.PSObject.Properties['packages'] -and $src.packages -is [array]) {
        $dstPkgs = @()
        if ($null -ne $dst.PSObject.Properties['packages'] -and $null -ne $dst.packages) { $dstPkgs = @($dst.packages) }
        $byId = [ordered]@{}
        foreach ($entry in @($src.packages)) {
            $id = Get-PiPackageIdentity -Spec (Get-DotenvSettingsEntrySource $entry) -BaseDir $PiAgentDir
            $byId[$id] = $entry
        }
        foreach ($entry in $dstPkgs) {
            $id = Get-PiPackageIdentity -Spec (Get-DotenvSettingsEntrySource $entry) -BaseDir $PiAgentDir
            if ($byId.Contains($id)) { $byId[$id] = Merge-DotenvSettingsEntry -SourceEntry $byId[$id] -TargetEntry $entry }
            else { $byId[$id] = $entry; $preserved++ }
        }
        if ($null -ne $merged.PSObject.Properties['packages']) { $merged.packages = @($byId.Values) }
        else { $merged | Add-Member -NotePropertyName 'packages' -NotePropertyValue @($byId.Values) }
    }
    $text = $merged | ConvertTo-Json -Depth 100
    $changed = (($merged | ConvertTo-Json -Depth 100 -Compress) -cne $targetCanonical)
    return [pscustomobject]@{ Changed = $changed; Text = $text; Preserved = $preserved }
}

function Mod-Dotenv {
    $phase = "dotenv"
    $repo = if ($env:DOTENV_REPO) { $env:DOTENV_REPO.Trim() } else { "https://github.com/darkrei08/pi-dotenv.git" }
    if ($DryRun) {
        Write-Log INFO $phase "dry_run" "clone pi-dotenv and sync pi/agent config into $PiAgentDir" 0 "repo=$repo;dir=$DotenvDir"
        return
    }
    if (-not (Test-Cmd git)) { throw "git not found; dotenv cannot clone pi-dotenv" }
    if (Test-Path -LiteralPath (Join-Path $DotenvDir ".git") -PathType Container) {
        Write-Log INFO $phase "repository_exists" "Existing pi-dotenv checkout preserved" 0 "dir=$DotenvDir"
    } else {
        Invoke-Step -Phase $phase -Action { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $DotenvDir) | Out-Null }
        try {
            Invoke-Step -Phase $phase -Action { git clone -- $repo $DotenvDir }
        } catch {
            Write-Log ERROR $phase "clone_failed" "Failed to clone pi-dotenv into $DotenvDir" 1 "repo=$repo;dir=$DotenvDir"
            throw
        }
    }
    $sourceRoot = Join-Path $DotenvDir "pi\agent"
    if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) {
        Write-Log ERROR $phase "source_missing" "pi/agent config missing in dotenv checkout" 1 "path=$sourceRoot"
        throw "pi/agent config missing in dotenv checkout ($sourceRoot)"
    }
    $relativeFiles = @()
    foreach ($name in @('settings.json', 'pi-packages.txt')) {
        if (Test-Path -LiteralPath (Join-Path $sourceRoot $name) -PathType Leaf) { $relativeFiles += $name }
    }
    $sourceExtensions = Join-Path $sourceRoot "extensions"
    if (Test-Path -LiteralPath $sourceExtensions -PathType Container) {
        foreach ($dir in @(Get-ChildItem -LiteralPath $sourceExtensions -Directory)) {
            if (Test-Path -LiteralPath (Join-Path $dir.FullName "config.json") -PathType Leaf) {
                $relativeFiles += (Join-Path (Join-Path "extensions" $dir.Name) "config.json")
            }
        }
    }
    if ($relativeFiles.Count -eq 0) {
        Write-Log WARN $phase "no_config_files" "No pi/agent config files found in dotenv checkout" 0 "path=$sourceRoot"
        return
    }
    New-Item -ItemType Directory -Force -Path $PiAgentDir | Out-Null
    $agentItem = Get-Item -LiteralPath $PiAgentDir -Force
    if ($agentItem.LinkType) {
        $resolvedAgent = if ($agentItem.Target) { [IO.Path]::GetFullPath([string]$agentItem.Target[0]) } else { '' }
        $resolvedSource = [IO.Path]::GetFullPath($sourceRoot)
        if ($resolvedAgent -cne $resolvedSource) {
            Write-Log ERROR $phase "target_is_link" "Pi agent dir is a link outside the dotenv checkout, refusing to sync" 1 "path=$PiAgentDir"
            throw "Pi agent dir is a link outside the dotenv checkout ($PiAgentDir)"
        }
    }
    $changed = $false
    foreach ($relative in $relativeFiles) {
        $source = Join-Path $sourceRoot $relative
        $target = Join-Path $PiAgentDir $relative
        $parentDir = Split-Path -Parent $target
        $cursor = $parentDir
        $agentRoot = $PiAgentDir.TrimEnd('\', '/')
        while ($cursor.Length -gt $agentRoot.Length) {
            $cursorItem = $null
            try { $cursorItem = Get-Item -LiteralPath $cursor -Force -ErrorAction Stop } catch { $cursorItem = $null }
            if ($null -eq $cursorItem) { break }
            if ($cursorItem.LinkType -or ($cursorItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                Write-Log ERROR $phase "target_is_link" "Dotenv config parent is a link, refusing to sync through it" 1 "path=$relative"
                throw "Dotenv config parent is a link ($cursor)"
            }
            $cursor = Split-Path -Parent $cursor
        }
        $targetItem = $null
        try { $targetItem = Get-Item -LiteralPath $target -Force -ErrorAction Stop } catch { $targetItem = $null }
        if ($null -ne $targetItem -and ($targetItem.LinkType -or ($targetItem.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            Write-Log ERROR $phase "target_is_link" "Dotenv config target is a link, refusing to sync over it" 1 "path=$relative"
            throw "Dotenv config target is a link ($target)"
        }
        if (Test-Path -LiteralPath $target -PathType Container) {
            Write-Log ERROR $phase "target_not_file" "Dotenv config target is a directory, refusing to sync over it" 1 "path=$relative"
            throw "Dotenv config target is a directory ($target)"
        }
        if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
            Copy-Item -LiteralPath $source -Destination $target
            if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash) {
                throw "Dotenv sync verification failed: $relative"
            }
            Write-Log INFO $phase "copied" "Copied dotenv config file" 0 "path=$relative"
            $changed = $true
            continue
        }
        $sourceHash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
        $targetHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
        if ($sourceHash -eq $targetHash) {
            Write-Log INFO $phase "already_in_sync" "Dotenv config file already in sync" 0 "path=$relative"
            continue
        }
        if ($relative -eq 'settings.json') {
            try {
                $merge = Merge-DotenvSettings -SourcePath $source -TargetPath $target
            } catch {
                Write-Log ERROR $phase "settings_merge_failed" "Could not merge dotenv settings.json; live file left unchanged: $($_.Exception.Message)" 1 "path=$relative"
                throw "Dotenv settings merge failed: $relative"
            }
            if (-not $merge.Changed) {
                Write-Log INFO $phase "already_in_sync" "Dotenv config file already in sync" 0 "path=$relative"
                continue
            }
            $backup = "$target.bak.$RunId"
            Copy-Item -LiteralPath $target -Destination $backup
            Write-Log INFO $phase "backed_up" "Backed up overwritten dotenv config file" 0 "path=$relative;backup=$backup"
            $tmp = "$target.setup-ai.tmp"
            $replaceBackup = "$target.setup-ai.bak"
            try {
                [System.IO.File]::WriteAllText($tmp, $merge.Text)
                $null = [System.IO.File]::ReadAllText($tmp) | ConvertFrom-Json
                [System.IO.File]::Replace($tmp, $target, $replaceBackup)
            } catch {
                Write-Log ERROR $phase "settings_merge_failed" "Could not write merged settings.json: $($_.Exception.Message)" 1 "path=$relative"
                throw "Dotenv settings merge failed: $relative"
            } finally {
                foreach ($stale in @($tmp, $replaceBackup)) {
                    if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force -ErrorAction SilentlyContinue }
                }
            }
            Write-Log INFO $phase "merged" "Merged dotenv settings.json preserving runtime registrations" 0 "path=$relative;preserved=$($merge.Preserved)"
            $changed = $true
            continue
        }
        $backup = "$target.bak.$RunId"
        Copy-Item -LiteralPath $target -Destination $backup
        Write-Log INFO $phase "backed_up" "Backed up overwritten dotenv config file" 0 "path=$relative;backup=$backup"
        Copy-Item -LiteralPath $source -Destination $target -Force
        if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash) {
            throw "Dotenv sync verification failed: $relative"
        }
        Write-Log INFO $phase "copied" "Copied dotenv config file" 0 "path=$relative"
        $changed = $true
    }
    if ($changed) {
        Write-Log INFO $phase "synced" "Dotenv config synced into $PiAgentDir" 0 "files=$($relativeFiles.Count)"
    } else {
        Write-Log INFO $phase "already_in_sync" "Dotenv config already in sync" 0 "files=$($relativeFiles.Count)"
    }
}

function Mod-AiMemory {
    $phase = "ai-memory"
    Write-Log INFO $phase "start" "ai-memory-kit"
    $aimemRef = if ($env:AIMEM_REF) { $env:AIMEM_REF.Trim() } else { "v0.1.0" }
    # SEC-04 pin: verify the downloaded installer SHA-256 before patching/executing it.
    $aimemInstallSha256 = if ($env:AIMEM_INSTALL_SHA256) { $env:AIMEM_INSTALL_SHA256.Trim() } else { "9bfc75eb5d64d2c5844bd685f4fa73c64cff1d3edd46b0d604d00efa385992c7" }
    $aimemVersion = if ($env:AIMEM_VERSION) { $env:AIMEM_VERSION.Trim().TrimStart('v') } else { "0.1.0" }
    $aimemPrefix = if ($env:AIMEM_PREFIX) { $env:AIMEM_PREFIX.Trim() } else { Join-Path $HOME ".local" }
    $aimemBin = Join-Path $aimemPrefix "bin\aimem"
    $aimemCmd = Join-Path $aimemPrefix "bin\aimem.cmd"
    $aimemTemplates = Join-Path $aimemPrefix "share\ai-memory-kit\templates"
    $needsRepair = -not (Test-Path -LiteralPath $aimemBin -PathType Leaf) -or -not (Test-Path -LiteralPath $aimemCmd -PathType Leaf) -or -not (Test-Path -LiteralPath $aimemTemplates -PathType Container)
    if (-not $needsRepair) {
        $script:SetupAiAiMemoryProbe = ''
        $probeOk = Invoke-Step -Phase $phase -Optional -Verify -Action {
            $script:SetupAiAiMemoryProbe = (& $aimemCmd version 2>&1 | Out-String).Trim()
        }
        $probe = $script:SetupAiAiMemoryProbe
        $needsRepair = -not $probeOk -or $probe -ne "aimem $aimemVersion"
        if (-not $needsRepair) {
            Write-Log INFO $phase "already_present" "ai-memory-kit $aimemVersion already installed" 0 "bin=$aimemBin;cmd=$aimemCmd"
            return
        }
        Write-Log INFO $phase "repair_required" "ai-memory-kit version differs from the pinned version; repairing" 0 "expected=$aimemVersion;actual=$probe"
    } else {
        Write-Log INFO $phase "install_required" "ai-memory-kit files are missing; installing" 0 "bin=$aimemBin;cmd=$aimemCmd"
    }
    $installer = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-aimem-" + [guid]::NewGuid().ToString("N") + ".ps1")
    try {
        Invoke-Step -Phase $phase -Action {
            Invoke-WebRequest -Uri "https://raw.githubusercontent.com/darkrei08/ai-memory-kit/$aimemRef/install.ps1" -OutFile $installer
            $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -cne $aimemInstallSha256.ToLowerInvariant()) {
                throw "ai-memory installer checksum mismatch (expected=$aimemInstallSha256;actual=$actual)"
            }
            $text = Get-Content -LiteralPath $installer -Raw
            $text = $text.Replace('/tar.gz/refs/heads/$Ref', '/tar.gz/$Ref')
            Set-Content -LiteralPath $installer -Value $text -Encoding utf8
        }
        $env:AIMEM_REF = $aimemRef
        $pwshPath = (Get-Process -Id $PID).Path
        Invoke-Step -Phase $phase -Action {
            & $pwshPath -NoProfile -ExecutionPolicy Bypass -File $installer -NoSkill -Prefix $aimemPrefix
        }
    } finally {
        if (Test-Path -LiteralPath $installer) {
            try {
                Remove-Item -LiteralPath $installer -Force -ErrorAction Stop
            } catch {
                Write-Log WARN $phase "cleanup_failed" "Could not remove temporary ai-memory installer: $($_.Exception.Message)"
            }
        }
    }
    if (-not (Test-Path -LiteralPath $aimemTemplates -PathType Container)) {
        throw "ai-memory-kit templates missing after installation: expected $aimemTemplates"
    }
    if (-not (Test-Path -LiteralPath $aimemBin -PathType Leaf) -or -not (Test-Path -LiteralPath $aimemCmd -PathType Leaf)) {
        throw "ai-memory-kit install incomplete: expected $aimemBin and $aimemCmd"
    }
    $script:SetupAiAiMemoryFinal = ''
    $finalOk = Invoke-Step -Phase $phase -Verify -Action {
        $script:SetupAiAiMemoryFinal = (& $aimemCmd version 2>&1 | Out-String).Trim()
    }
    $final = $script:SetupAiAiMemoryFinal
    if (-not $finalOk -or $final -ne "aimem $aimemVersion") {
        Write-Log ERROR $phase "version_mismatch" "ai-memory-kit version mismatch after repair" 1 "expected=aimem $aimemVersion;actual=$final"
        throw "ai-memory-kit version mismatch after repair"
    }
    Write-Log INFO $phase "verified" "ai-memory-kit $aimemVersion installed" 0 "bin=$aimemBin;cmd=$aimemCmd"
}

function Mod-SkillOptSleep {
    $phase = "skillopt-sleep"
    $repo = Join-Path $SkillOptHome "src"
    $python = Join-Path $SkillOptVenv "Scripts\python.exe"
    Write-Log INFO $phase "start" "SkillOpt-Sleep runtime"
    if ($DryRun) {
        Write-Log INFO $phase "plan" "Clone $SkillOptRepo#$SkillOptRef, create $SkillOptVenv, and install the fork in editable mode"
        return
    }
    if (-not (Test-Cmd git)) { throw "git is required for skillopt-sleep" }
    if (-not (Test-Cmd python)) { throw "python is required for skillopt-sleep" }
    New-Item -ItemType Directory -Force -Path $SkillOptHome | Out-Null
    $expected = ""
    if (-not (Test-Path -LiteralPath (Join-Path $repo ".git") -PathType Container)) {
        # --branch accepts only branch/tag names, so init+fetch the resolved ref
        # and detach at it (works for the default full-SHA pin too).
        Invoke-Step -Phase $phase -Action { git init -q $repo }
        Invoke-Step -Phase $phase -Action { git -C $repo fetch --depth 1 $SkillOptRepo $SkillOptRef }
        Invoke-Step -Phase $phase -Action { git -C $repo checkout -q --detach FETCH_HEAD }
        # Resolve from FETCH_HEAD: a branch-name override creates no local ref on
        # fetch, so <ref>^{commit} would not resolve locally on a fresh checkout.
        $expected = (git -C $repo rev-parse FETCH_HEAD | Out-String).Trim()
    }
    # SEC-01: verify the checkout against the pin before pip builds it (preserve an
    # existing checkout, never move it). HEAD alone is not enough: tracked edits
    # or untracked files would change what pip builds, so require a clean tree.
    $head = (git -C $repo rev-parse HEAD | Out-String).Trim()
    if (-not $expected) {
        $expected = (git -C $repo rev-parse --verify "$SkillOptRef^{commit}" | Out-String).Trim()
    }
    if ($head -cne $expected) { throw "SkillOpt checkout does not match the pin ($head)" }
    $treeStatus = (git -C $repo status --porcelain | Out-String).Trim()
    if ($treeStatus) { throw "SkillOpt checkout working tree is not clean at the pin" }
    if (-not (Test-Path -LiteralPath (Join-Path $repo "pyproject.toml") -PathType Leaf)) {
        throw "SkillOpt checkout has no pyproject.toml: $repo"
    }
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
        Invoke-Step -Phase $phase -Action { python -m venv $SkillOptVenv }
    }
    Invoke-Step -Phase $phase -Action { & $python -m pip install --disable-pip-version-check --upgrade --editable $repo }
    Invoke-Step -Phase $phase -Action { & $python -m skillopt_sleep --help }
    Write-Log INFO $phase "runtime_verified" "Verified SkillOpt-Sleep fork runtime" 0 "python=$python;repo=$repo;ref=$SkillOptRef"
}

function Mod-LazyVim {
    Write-Log INFO "lazyvim" "start" "Neovim + LazyVim"
    if (-not (Test-Cmd nvim)) {
        Install-Winget -Id "Neovim.Neovim" -Phase "lazyvim"
        Update-SessionPath
    }
    if (-not (Test-Cmd nvim)) { throw "nvim not found after winget install; lazyvim cannot be installed" }
    if (-not (Test-Cmd git)) { throw "git not found; lazyvim cannot be installed" }
    $configRoot = if ($env:XDG_CONFIG_HOME) { Join-Path $env:XDG_CONFIG_HOME "nvim" } else { Join-Path $env:LOCALAPPDATA "nvim" }
    if (Test-Path -LiteralPath $configRoot -PathType Container) {
        Write-Log INFO "lazyvim" "config_present" "Preserving the existing Neovim configuration" 0 "path=$configRoot"
        return
    }
    $stagedParent = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-nvim-" + [guid]::NewGuid().ToString("N"))
    $stagedConfig = Join-Path $stagedParent "nvim"
    try {
        Invoke-Step -Phase "lazyvim" -Action { New-Item -ItemType Directory -Force -Path $stagedParent | Out-Null }
        Invoke-Step -Phase "lazyvim" -Action { git clone --depth=1 https://github.com/LazyVim/starter $stagedConfig }
        Invoke-Step -Phase "lazyvim" -Action { Remove-Item -LiteralPath (Join-Path $stagedConfig ".git") -Recurse -Force }
        Invoke-Step -Phase "lazyvim" -Action {
            $previousAppName = $env:NVIM_APPNAME
            $previousConfigHome = $env:XDG_CONFIG_HOME
            $env:NVIM_APPNAME = "nvim"
            $env:XDG_CONFIG_HOME = $stagedParent
            try { nvim --headless "+Lazy! sync" +qa } finally {
                $env:NVIM_APPNAME = $previousAppName
                $env:XDG_CONFIG_HOME = $previousConfigHome
            }
        }
        Invoke-Step -Phase "lazyvim" -Action { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $configRoot) | Out-Null }
        Invoke-Step -Phase "lazyvim" -Action { Move-Item -LiteralPath $stagedConfig -Destination $configRoot }
    } finally {
        if (Test-Path -LiteralPath $stagedParent) {
            try {
                Remove-Item -LiteralPath $stagedParent -Recurse -Force -ErrorAction Stop
            } catch {
                Write-Log WARN "lazyvim" "cleanup_failed" "Could not remove temporary LazyVim staging directory: $($_.Exception.Message)"
            }
        }
    }
    $script:LazyVimCloned = $true
    if (-not (Test-Path -LiteralPath $configRoot -PathType Container)) {
        throw "LazyVim configuration was not created at $configRoot"
    }
    Write-Log INFO "lazyvim" "config_verified" "LazyVim starter cloned and synchronized headlessly" 0 "path=$configRoot"
}

function Mod-Ee {
    Write-Log INFO "engineering-excellence" "start" "Engineering Excellence"
    if (-not (Test-Cmd npx)) { throw "npx not found; engineering-excellence cannot be installed (install the node module first)" }
    $agents = Get-TargetSkillAgents
    Push-Location -LiteralPath $HOME
    try {
        Invoke-Step -Phase "engineering-excellence" -Action {
            $npxArgs = New-SkillInstallArguments -Source $EE_Slug -Skills $EE_Skill -Agent $agents
            npx @npxArgs
        }
    } finally { Pop-Location }
    Assert-SkillInstalledForAgents -Phase "engineering-excellence" -Skill $EE_Skill -Agents $agents
}

# Installs the shared skill stack via `npx skills add`; the upstream dotenv
# setup also installs its own copy on Linux, and both paths are idempotent.
function New-SkillInstallArguments {
    param([string]$Source, [string[]]$Skills, [string[]]$Agent)
    # PowerShell joins an array into ONE argument for a native command, and the CLI
    # then reads "triage grill-me ..." as a single skill name and matches nothing.
    # Splat the result so each skill name stays its own argument.
    $skillList = @($Skills | ForEach-Object { $_ -split '\s+' } | Where-Object { $_ })
    # Repeated --agent flags target every agent in ONE invocation (upstream
    # supported), so each source is fetched once instead of once per agent.
    $agentArgs = @($Agent | ForEach-Object { '--agent', $_ })
    return @('--yes', $SkillsCliSpec, 'add', $Source, '--skill') + $skillList + @('--global') + $agentArgs + @('--copy', '--yes')
}

function Mod-Skills {
    Write-Log INFO "skills" "start" "Agent skills (upstream stack)"
    if (-not (Test-Cmd npx)) { throw "npx not found; skills cannot be installed (install the node module first)" }
    $agents = Get-TargetSkillAgents
    foreach ($entry in ($SkillRegistry | Where-Object { $_.Module -eq 'skills' })) {
        $src = $entry.Source
        $skills = $entry.Skills
        # '*' means every detected agent; anything else is the entry's own list.
        $entryAgents = if ($entry.Agents -contains '*') { $agents } else { $entry.Agents }
        Push-Location -LiteralPath $HOME
        try {
            Invoke-Step -Phase "skills" -Action {
                $npxArgs = New-SkillInstallArguments -Source $src -Skills $skills -Agent $entryAgents
                npx @npxArgs
            }
        } finally { Pop-Location }
    }
    foreach ($skill in $UpstreamSkillNames) {
        Assert-SkillInstalledForAgents -Phase "skills" -Skill $skill -Agents $agents
    }
}

function Link-DotenvWorkflowExtensions {
    param(
        [Parameter(Mandatory=$true)][string]$SourceDir,
        [Parameter(Mandatory=$true)][string]$TargetDir,
        [Parameter(Mandatory=$true)][string]$SourceBarrel,
        [Parameter(Mandatory=$true)][string]$TargetBarrel
    )
    if ($DryRun) {
        Write-Log INFO "dotenv-workflows" "dry_run" "link $SourceDir -> $TargetDir"
        return
    }
    $parent = Split-Path -Parent $TargetDir
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $targetItem = Get-Item -LiteralPath $TargetDir -Force -ErrorAction SilentlyContinue
    if ($null -eq $targetItem) {
        New-Item -ItemType SymbolicLink -Path $TargetDir -Target $SourceDir -Force | Out-Null
    } elseif ($targetItem.LinkType -eq 'SymbolicLink') {
        $targetPath = [string]$targetItem.Target
        if (-not [IO.Path]::IsPathRooted($targetPath)) { $targetPath = Join-Path (Split-Path -Parent $TargetDir) $targetPath }
        $targetPath = [IO.Path]::GetFullPath($targetPath)
        $sourcePath = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $SourceDir -ErrorAction Stop).Path)
        if ($targetPath -ne $sourcePath) {
            Remove-Item -LiteralPath $TargetDir -Force
            New-Item -ItemType SymbolicLink -Path $TargetDir -Target $SourceDir -Force | Out-Null
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $TargetDir "develop-issues.ts"))) {
        Write-Log ERROR "dotenv-workflows" "symlink_verification_failed" "Failed to verify pi-ext-workflows target: $TargetDir" 1
        throw "Failed to verify pi-ext-workflows target: $TargetDir"
    }
    if (Test-Path -LiteralPath $SourceBarrel) {
        $barrelItem = Get-Item -LiteralPath $TargetBarrel -Force -ErrorAction SilentlyContinue
        if ($null -eq $barrelItem) {
            New-Item -ItemType SymbolicLink -Path $TargetBarrel -Target $SourceBarrel -Force | Out-Null
        } elseif ($barrelItem.LinkType -eq 'SymbolicLink') {
            $targetBarrelPath = [string]$barrelItem.Target
            if (-not [IO.Path]::IsPathRooted($targetBarrelPath)) { $targetBarrelPath = Join-Path (Split-Path -Parent $TargetBarrel) $targetBarrelPath }
            $targetBarrelPath = [IO.Path]::GetFullPath($targetBarrelPath)
            $sourceBarrelPath = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $SourceBarrel -ErrorAction Stop).Path)
            if ($targetBarrelPath -ne $sourceBarrelPath) {
                Remove-Item -LiteralPath $TargetBarrel -Force
                New-Item -ItemType SymbolicLink -Path $TargetBarrel -Target $SourceBarrel -Force | Out-Null
            }
        }
        if (-not (Test-Path -LiteralPath $TargetBarrel)) {
            Write-Log ERROR "dotenv-workflows" "barrel_verification_failed" "Failed to verify piextworkflows.ts target: $TargetBarrel" 1
            throw "Failed to verify piextworkflows.ts target: $TargetBarrel"
        }
    }
}

function Sync-PiWorkflowRegistrationPolicy {
    # Policy-aware readback of the PEW registration in settings.json. A
    # canonical-identity check alone cannot prove the floating channel: a
    # stale pinned entry satisfies it forever. Installer-owned entries
    # pinned at the just-resolved version migrate to the selected policy
    # form; user pins at other versions are preserved untouched.
    param([string]$ResolvedVersion, [bool]$Pinned)
    $settings = Join-Path $PiAgentDir "settings.json"
    $floating = "npm:pi-extensible-workflows"
    $pinnedSpec = "npm:pi-extensible-workflows@$ResolvedVersion"
    $desired = if ($Pinned) { $pinnedSpec } else { $floating }
    $result = [pscustomobject]@{ Changed = $false; Spec = $desired; Entries = 0; Satisfied = $false }
    if (-not (Test-Path -LiteralPath $settings -PathType Leaf)) {
        Write-Log WARN "pi-workflows" "policy_settings_missing" "pi settings.json not found; cannot verify PEW registration policy" 0 "settings=$settings"
        return $result
    }
    try {
        $parsed = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($settings))
    } catch {
        Write-Log ERROR "pi-workflows" "policy_settings_invalid" "Could not parse $settings while verifying PEW registration policy: $($_.Exception.Message)" 1 "settings=$settings"
        throw "PEW registration policy check failed: settings.json is malformed ($settings)"
    }
    if ($null -eq $parsed -or $null -eq $parsed.PSObject.Properties['packages'] -or $parsed.packages -isnot [array]) {
        Write-Log WARN "pi-workflows" "policy_no_packages" "pi settings.json has no packages array; cannot verify PEW registration policy" 0 "settings=$settings"
        return $result
    }
    $entrySource = {
        param($Entry)
        if ($null -eq $Entry) { return '' }
        if ($Entry -is [string]) { return [string]$Entry }
        if ($null -ne $Entry.PSObject.Properties['source']) { return [string]$Entry.source }
        return ''
    }
    $original = @($parsed.packages)
    $pewSources = @($original | ForEach-Object { & $entrySource $_ } | Where-Object {
        $_ -and ((Get-PiPackageIdentity -Spec $_ -BaseDir $PiAgentDir) -ceq 'npm:pi-extensible-workflows')
    })
    $result.Entries = $pewSources.Count
    $hasFloating = @($pewSources | Where-Object { $_ -ceq $floating }).Count -gt 0
    $hasPinnedResolved = @($pewSources | Where-Object { $_ -ceq $pinnedSpec }).Count -gt 0
    $result.Satisfied = if ($Pinned) { $hasPinnedResolved } else { $hasFloating }
    $newPackages = @()
    $converted = $false
    foreach ($entry in $original) {
        $source = & $entrySource $entry
        $identity = if ($source) { Get-PiPackageIdentity -Spec $source -BaseDir $PiAgentDir } else { '' }
        $isPew = $identity -ceq 'npm:pi-extensible-workflows'
        if ($isPew -and ($source -ceq $pinnedSpec) -and -not $Pinned) {
            if (-not $result.Satisfied -and -not $converted) {
                if ($entry -is [string]) { $newPackages += $floating } else { $copy = $entry; $copy.source = $floating; $newPackages += $copy }
                $converted = $true
            }
            continue
        }
        if ($isPew -and ($source -ceq $floating) -and $Pinned) {
            if (-not $result.Satisfied -and -not $converted) {
                if ($entry -is [string]) { $newPackages += $pinnedSpec } else { $copy = $entry; $copy.source = $pinnedSpec; $newPackages += $copy }
                $converted = $true
            }
            continue
        }
        $newPackages += $entry
    }
    $changed = $converted -or ($newPackages.Count -ne $original.Count)
    if ($changed) {
        $parsed.packages = $newPackages
        $text = $parsed | ConvertTo-Json -Depth 100
        $tmp = "$settings.setup-ai.tmp"
        $backup = "$settings.setup-ai.bak"
        try {
            [System.IO.File]::WriteAllText($tmp, $text)
            $null = [System.IO.File]::ReadAllText($tmp) | ConvertFrom-Json
            [System.IO.File]::Replace($tmp, $settings, $backup)
        } catch {
            Write-Log ERROR "pi-workflows" "policy_write_failed" "Could not update PEW registration policy in ${settings}: $($_.Exception.Message)" 1 "settings=$settings"
            throw "PEW registration policy update failed ($settings)"
        } finally {
            foreach ($stale in @($tmp, $backup)) {
                if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force -ErrorAction SilentlyContinue }
            }
        }
        Write-Log INFO "pi-workflows" "policy_migrated" "PEW registration migrated to $desired (resolved=$ResolvedVersion entries=$($pewSources.Count))" 0 "settings=$settings;spec=$desired"
        $result.Changed = $true
        $result.Satisfied = $true
    }
    if (-not $result.Satisfied) {
        Write-Log WARN "pi-workflows" "policy_unsatisfied" "PEW registration does not satisfy policy $desired; preserved as-is (user pin or no installer-owned entry)" 0 "settings=$settings;resolved=$ResolvedVersion"
    } else {
        Write-Log INFO "pi-workflows" "policy_verified" "PEW registration policy verified: spec=$desired resolved=$ResolvedVersion entries=$($pewSources.Count)" 0 "settings=$settings"
    }
    return $result
}

function Mod-PiWorkflows {
    Write-Log INFO "pi-workflows" "start" "pi-extensible-workflows"
    if (-not (Test-Cmd pi)) { throw "pi not found; pi-workflows cannot be installed" }
    if (-not (Test-Cmd npm)) { throw "npm not found; pi-workflows cannot be installed" }
    Assert-NodeMinimum
    # Configure npm before the first install: both roots are written below, and
    # `pi update --extensions` later reinstalls every configured package through the
    # managed root (parity with setup-ai.sh).
    Enable-NpmRemoteSources -Dir $PiNpmDir
    Enable-NpmRemoteSources -Dir $PiExtDir
    $ver = ""
    # Parity with setup-ai.sh: PI_WORKFLOW_VERSION wins when it is set, so a machine can
    # pin the published release without querying the registry.
    if ($env:PI_WORKFLOW_VERSION) {
        $ver = $env:PI_WORKFLOW_VERSION.Trim()
        $script:SetupAiWorkflowVersion = $ver
    }
    try {
        if (-not $ver) {
            Invoke-Step -Phase "pi-workflows" -Verify -Action {
                $script:SetupAiWorkflowVersion = (npm view pi-extensible-workflows version).Trim()
            }
            $ver = $script:SetupAiWorkflowVersion
        }
    } catch {
        throw "Could not resolve pi-extensible-workflows version: $($_.Exception.Message)"
    }
    if (-not $ver) { throw "Could not resolve pi-extensible-workflows version" }
    Write-Log INFO "pi-workflows" "version" "Version $ver"
    # Pi registration floats on the stable channel by default so `pi update`
    # can move it; only an explicit PI_WORKFLOW_VERSION env pin persists the
    # exact spec. $ver still pins the plain npm roots below (--save-exact)
    # for transaction reproducibility and readback verification.
    $piWorkflowSpec = if ($env:PI_WORKFLOW_VERSION) { "npm:pi-extensible-workflows@$ver" } else { "npm:pi-extensible-workflows" }
    # Prove what Pi recorded instead of trusting the command: the quality gate below only
    # inspects the separate extensions-root copy.
    Install-PiPackageOwned -Phase "pi-workflows" -Spec $piWorkflowSpec
    $null = Sync-PiWorkflowRegistrationPolicy -ResolvedVersion $ver -Pinned ([bool]$env:PI_WORKFLOW_VERSION)
    New-Item -ItemType Directory -Force -Path $PiExtDir | Out-Null
    # SEC-06: lifecycle scripts are enabled per-command below, never persisted in .npmrc.
    Push-Location $PiExtDir
    try {
        Invoke-Step -Phase "pi-workflows" -Action {
            npm install --save-exact --no-audit --no-fund --legacy-peer-deps --ignore-scripts=false "pi-extensible-workflows@$ver"
        }
    } finally { Pop-Location }

    # Verify the version that actually landed in THIS dir by reading its local
    # package.json directly. Do NOT use require.resolve: it ascends the tree and
    # can resolve a shadowing ancestor copy (false version_mismatch).
    $localPkg = Join-Path $PiExtDir "node_modules/pi-extensible-workflows/package.json"
    if (-not (Test-Path $localPkg)) {
        Write-Log ERROR "pi-workflows-node" "install_missing" "pi-extensible-workflows not installed in extensions dir ($localPkg)" 1
        throw "pi-extensible-workflows not installed in extensions dir ($localPkg)"
    } else {
        $installed = (Get-Content -Raw $localPkg | ConvertFrom-Json).version
        if ($installed -ne $ver) {
            Write-Log ERROR "pi-workflows-node" "version_mismatch" "Installed version mismatch (expected=$ver actual=$installed)" 1
            throw "Installed pi-extensible-workflows version mismatch (expected=$ver actual=$installed)"
        } else {
            Write-Log INFO "pi-workflows-node" "module_resolved" "Installed $installed in $localPkg"
        }
    }

    $dotenvExtDir = Join-Path $DotenvDir "pi\agent\extensions\pi-ext-workflows"
    $dotenvBarrel = Join-Path $DotenvDir "pi\agent\extensions\piextworkflows.ts"
    if (Test-Path -LiteralPath $dotenvExtDir -PathType Container) {
        Enable-NpmRemoteSources -Dir $dotenvExtDir
        # SEC-06: lifecycle scripts per-command below, not persisted in .npmrc.
        Push-Location $dotenvExtDir
        try {
            Invoke-Step -Phase "dotenv-workflows" -Action {
                npm install --save-exact --no-audit --no-fund --legacy-peer-deps --ignore-scripts=false "pi-extensible-workflows@$ver"
            }
        } finally { Pop-Location }

        $dotenvPkg = Join-Path $dotenvExtDir "node_modules/pi-extensible-workflows/package.json"
        if (-not (Test-Path -LiteralPath $dotenvPkg -PathType Leaf)) {
            Write-Log ERROR "dotenv-workflows" "install_missing" "pi-extensible-workflows not installed in dotenv extensions dir ($dotenvPkg)" 1
            throw "pi-extensible-workflows not installed in dotenv extensions dir ($dotenvPkg)"
        }
        $dotenvInstalled = (Get-Content -Raw -LiteralPath $dotenvPkg | ConvertFrom-Json -ErrorAction Stop).version
        if ($dotenvInstalled -ne $ver) {
            Write-Log ERROR "dotenv-workflows" "version_mismatch" "Installed dotenv workflow version mismatch (expected=$ver actual=$dotenvInstalled)" 1
            throw "Installed dotenv workflow version mismatch (expected=$ver actual=$dotenvInstalled)"
        }
        Write-Log INFO "dotenv-workflows" "module_verified" "Verified installed dotenv workflow package" 0 "path=$dotenvPkg"

        # Link workflow extensions and barrel into live PI_EXTENSIONS_DIR so pi loads developIssues.
        Link-DotenvWorkflowExtensions `
            -SourceDir $dotenvExtDir `
            -TargetDir (Join-Path $PiExtDir "pi-ext-workflows") `
            -SourceBarrel $dotenvBarrel `
            -TargetBarrel (Join-Path $PiExtDir "piextworkflows.ts")
    }

    # Prove the artifacts pi will load carry the transient-rename retry. Reading the installed
    # files - not the install command - is the only proof of which builds were loaded; every
    # installed copy must prove it, because pi may load any of these roots. Uninstalled roots
    # do not count.
    $null = Verify-PiWorkflowsRetry -ExpectedVersion $ver -Roots @($PiExtDir, $dotenvExtDir, $PiNpmDir)
}

# --- pi-packages ------------------------------------------------------------
# Declarative Pi packages: the manifest resolved by Get-PiPackagesManifest lists one
# source per line, so a NEW machine gets every extension the toolchain needs
# without hand-editing ~/.pi/agent/settings.json. Supported sources are whatever
# `pi install` accepts: `npm:<pkg>[@<version>]`,
# `git:<host>/<owner>/<repo>[@<ref>]`, or a local path. Blank lines and `#`
# comments are ignored, and every install is verified by reading pi's own
# settings.json back. pi-extensible-workflows is skipped here on purpose: the
# pi-workflows module owns that package (published release).
function Mod-PiPackages {
    Write-Log INFO "pi-packages" "start" "pi-packages"
    if (-not (Test-Cmd pi)) { throw "pi not found; pi-packages cannot be installed" }
    if (-not (Test-Cmd node)) { throw "node not found; pi-packages needs node to verify pi settings" }

    # Manifest entries are arbitrary sources, so the managed root must already
    # tolerate remote (URL/tarball) dependencies before the first install.
    Enable-NpmRemoteSources -Dir $PiNpmDir

    $manifest = Get-PiPackagesManifest
    if (-not $manifest) {
        $override = if ($PiPackagesFile) { $PiPackagesFile } else { "<unset>" }
        $configManifest = Join-Path $PiAgentDir "pi-packages.txt"
        $profileManifest = Join-Path $ScriptDir "pi-packages.txt"
        Write-Log INFO "pi-packages" "manifest_absent" "No Pi package manifest; nothing extra to install" 0 "override=$override;config=$configManifest;profile=$profileManifest"
        return
    }
    Write-Log INFO "pi-packages" "manifest_loaded" "Pi package manifest found" 0 "manifest=$manifest"

    $installed = 0
    $skipped = 0
    $workflowId = Get-PiPackageId -Spec 'npm:pi-extensible-workflows'
    foreach ($rawLine in (Get-Content -LiteralPath $manifest)) {
        # Strip a trailing comment, then trim surrounding whitespace only; internal
        # whitespace stays invalid input.
        $line = ($rawLine -split '#', 2)[0].Trim()
        if (-not $line) { continue }

        if ((Get-PiPackageId -Spec $line) -eq $workflowId) {
            Write-Log WARN "pi-packages" "workflow_owned_elsewhere" "Skipping pi-extensible-workflows; the pi-workflows module owns that package" 0 "spec=$line"
            $skipped++
            continue
        }

        Install-PiPackageOwned -Phase "pi-packages" -Spec $line
        $installed++
    }

    Write-Log INFO "pi-packages" "manifest_applied" "Pi package manifest applied" 0 "installed=$installed;skipped=$skipped;manifest=$manifest"
}

function Mod-Herdr {
    Write-Log INFO "herdr" "start" "herdr"
    if (Test-Cmd herdr) {
        Invoke-Step -Phase "herdr" -Verify -Action { herdr --version }
        Write-Log INFO "herdr" "already_present" "herdr already installed"
        return
    }
    Install-PinnedRemoteScript -Phase "herdr" -Url $HerdrInstall -Sha256 $HerdrInstallSha256 -Mode Iex
    # #229: see Mod-Bun — refresh the living PATH from the registry before probing.
    Update-SessionPath
    if (Test-Cmd herdr) {
        Write-Log INFO "herdr" "installed" "herdr available after remote installer"
    } else {
        Write-Log ERROR "herdr" "install_missing" "herdr not found on PATH after remote installer" 1
        throw "herdr not found on PATH after remote installer"
    }
}

function Mod-ClaudeCode {
    Write-Log INFO "claude-code" "start" "Claude Code CLI"
    if (-not (Test-Cmd claude)) {
        if (-not (Test-Cmd npm)) { throw "claude not found and npm is unavailable" }
        $allowScripts = @()
        if (Test-NpmInstallScriptsSupport -Phase "claude-code") {
            $allowScripts = @('--allow-scripts=@anthropic-ai/claude-code')
        }
        # SEC-05: pin the fallback too (mirror opencode SEC-02); readback below
        # fails closed on drift.
        Invoke-Step -Phase "claude-code" -Action { npm install -g "@anthropic-ai/claude-code@$ClaudeCodeNpmVersion" @allowScripts }
        Update-SessionPath
        if (-not (Test-Cmd claude)) {
            Write-Log ERROR "claude-code" "install_missing" "claude not found on PATH after npm install" 1
            throw "claude not found on PATH after npm install"
        }
        Invoke-Step -Phase "claude-code" -Verify -Action { $script:SetupAiClaudeVersionReadback = (claude --version | Out-String).Trim() }
        $claudeVersionMatch = [regex]::Match($script:SetupAiClaudeVersionReadback, '\d+\.\d+\.\d+')
        $claudeVersionActual = if ($claudeVersionMatch.Success) { $claudeVersionMatch.Value } else { '' }
        if ($claudeVersionActual -cne $ClaudeCodeNpmVersion) {
            Write-Log ERROR "claude-code" "version_mismatch" "Installed Claude Code version does not match the pin" 1
            throw "Installed Claude Code version '$script:SetupAiClaudeVersionReadback' does not match the pin '$ClaudeCodeNpmVersion'"
        }
    } else {
        Write-Log INFO "claude-code" "already_present" "Claude Code already installed"
    }

    Invoke-Step -Phase "claude-code" -Verify -Action { claude --version }
}

# Environment ownership is receipt-backed. A value that predates setup-ai, or whose
# receipt no longer matches it, is user state and stays in place.
function Get-SetupAiUserEnvironmentValue {
    param([string]$Name)
    return [Environment]::GetEnvironmentVariable($Name, 'User')
}

function Set-SetupAiUserEnvironmentValue {
    param([string]$Name, [AllowNull()][string]$Value)
    [Environment]::SetEnvironmentVariable($Name, $Value, 'User')
}

function Get-SetupAiEnvironmentReceiptPath {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) { return $null }
    $file = switch ($Name) {
        'OPENCODE_PI_BIN' { 'opencode-pi-bin.json' }
        default { return $null }
    }
    return Join-Path (Join-Path (Join-Path $env:LOCALAPPDATA 'setup-ai') 'ownership') $file
}

function Test-SetupAiEnvironmentReceiptLocation {
    param([string]$Name)
    $root = $env:LOCALAPPDATA
    $path = Get-SetupAiEnvironmentReceiptPath -Name $Name
    if (-not $root -or -not $path) { return $false }
    $ownership = Join-Path (Join-Path $root 'setup-ai') 'ownership'
    $expected = Join-Path $ownership ([IO.Path]::GetFileName($path))
    try {
        if ([IO.Path]::GetFullPath($path) -ine [IO.Path]::GetFullPath($expected)) { return $false }
        foreach ($item in @($root, (Split-Path -Parent $ownership), $ownership, $path)) {
            if (-not (Test-Path -LiteralPath $item)) { continue }
            $info = Get-Item -Force -LiteralPath $item -ErrorAction Stop
            if (($info.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
            if ($item -ne $path -and -not $info.PSIsContainer) { return $false }
            if ($item -eq $path -and $info.PSIsContainer) { return $false }
        }
        return $true
    } catch { return $false }
}

function Get-SetupAiEnvironmentReceiptState {
    param([string]$Name)
    $path = Get-SetupAiEnvironmentReceiptPath -Name $Name
    if (-not $path -or -not (Test-SetupAiEnvironmentReceiptLocation -Name $Name)) {
        return [pscustomobject]@{ Safe = $false; Exists = $false; Valid = $false; Receipt = $null }
    }
    if (-not (Test-Path -LiteralPath $path)) {
        return [pscustomobject]@{ Safe = $true; Exists = $false; Valid = $false; Receipt = $null }
    }
    try {
        $receipt = Get-Content -Raw -LiteralPath $path -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $valid = $receipt -is [pscustomobject] -and $receipt.SchemaVersion -eq 1 -and
            $receipt.Scope -ceq 'User' -and $receipt.Name -ceq $Name -and
            $receipt.Value -is [string] -and -not [string]::IsNullOrWhiteSpace($receipt.Value)
        return [pscustomobject]@{ Safe = $true; Exists = $true; Valid = [bool]$valid; Receipt = $(if ($valid) { $receipt } else { $null }) }
    } catch {
        return [pscustomobject]@{ Safe = $true; Exists = $true; Valid = $false; Receipt = $null }
    }
}

function Write-SetupAiEnvironmentReceipt {
    param([string]$Name, [string]$Value)
    $path = Get-SetupAiEnvironmentReceiptPath -Name $Name
    if (-not $path -or [string]::IsNullOrWhiteSpace($Value)) { return $false }
    $state = Get-SetupAiEnvironmentReceiptState -Name $Name
    if (-not $state.Safe -or $state.Exists) { return $false }
    $stream = $null
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) -ErrorAction Stop | Out-Null
        if (-not (Test-SetupAiEnvironmentReceiptLocation -Name $Name)) { return $false }
        $json = [pscustomobject]@{ SchemaVersion = 1; Scope = 'User'; Name = $Name; Value = $Value } | ConvertTo-Json -Compress
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
        $stream.Dispose(); $stream = $null
        $written = Get-SetupAiEnvironmentReceiptState -Name $Name
        return $written.Valid -and $written.Receipt.Value -ceq $Value
    } catch { return $false }
    finally { if ($null -ne $stream) { $stream.Dispose() } }
}

function Get-SetupAiEnvironmentInventoryStatus {
    param([string]$Name)
    if (-not (Get-SetupAiEnvironmentReceiptPath -Name $Name)) {
        if ($null -eq (Get-SetupAiUserEnvironmentValue -Name $Name)) { return [pscustomobject]@{ State = 'absent'; Message = 'absent; setup-ai has no ownership receipt for this legacy value.' } }
        return [pscustomobject]@{ State = 'protected'; Message = 'protected; setup-ai has no ownership receipt for this legacy value.' }
    }
    $state = Get-SetupAiEnvironmentReceiptState -Name $Name
    if (-not $state.Safe) { return [pscustomobject]@{ State = 'protected'; Message = 'protected; environment receipt path is unsafe.' } }
    if (-not $state.Exists) {
        if ($null -eq (Get-SetupAiUserEnvironmentValue -Name $Name)) { return [pscustomobject]@{ State = 'absent'; Message = 'absent.' } }
        return [pscustomobject]@{ State = 'protected'; Message = 'protected; User environment value has no setup-ai ownership receipt.' }
    }
    if (-not $state.Valid) { return [pscustomobject]@{ State = 'protected'; Message = 'protected; environment ownership receipt is missing or invalid.' } }
    $current = Get-SetupAiUserEnvironmentValue -Name $Name
    if ($current -ceq $state.Receipt.Value) { return [pscustomobject]@{ State = 'receipt-backed'; Message = 'receipt-backed User environment value; removable with -Yes.' } }
    if ($null -eq $current) { return [pscustomobject]@{ State = 'protected'; Message = 'protected; receipt-backed User environment value is already absent.' } }
    return [pscustomobject]@{ State = 'protected'; Message = 'protected; User environment value changed after setup-ai recorded it.' }
}

function Remove-SetupAiEnvironment {
    param([string]$Name, [switch]$Confirmed)
    if (-not $Confirmed) { return $false }
    $script:SetupAiEnvironmentRemovalFailed = $false
    $path = Get-SetupAiEnvironmentReceiptPath -Name $Name
    $mutationStarted = $false
    try {
        if (-not (Test-SetupAiEnvironmentReceiptLocation -Name $Name)) { return $false }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
        $receiptBefore = [IO.File]::ReadAllText($path)
        $state = Get-SetupAiEnvironmentReceiptState -Name $Name
        if (-not $state.Safe -or -not $state.Valid) { return $false }
        $value = $state.Receipt.Value
        if ([IO.File]::ReadAllText($path) -cne $receiptBefore) { return $false }
        if ((Get-SetupAiUserEnvironmentValue -Name $Name) -cne $value) { return $false }
        $mutationStarted = $true
        Set-SetupAiUserEnvironmentValue -Name $Name -Value $null
        if ($null -ne (Get-SetupAiUserEnvironmentValue -Name $Name)) { throw "User environment readback still contains $Name." }
        if ([IO.File]::ReadAllText($path) -cne $receiptBefore) { throw 'Environment receipt changed during removal.' }
        [IO.File]::Delete($path)
        if (Test-Path -LiteralPath $path) { throw 'Environment receipt remains after deletion.' }
        return $true
    } catch {
        $script:SetupAiEnvironmentRemovalFailed = $true
        $errorMessage = $_.Exception.Message
        if ($mutationStarted) {
            try { Set-SetupAiUserEnvironmentValue -Name $Name -Value $value }
            catch { Write-Log ERROR "uninstall" "environment_rollback_failed" "Failed to restore the User environment value after an incomplete receipt-backed removal" 1 "name=$Name" }
        }
        Write-Log ERROR "uninstall" "environment_removal_failed" "Receipt-backed User environment removal failed: $errorMessage" 1 "name=$Name"
        return $false
    }
}

function Get-OpenCodeUserEnvironmentValue {
    param([string]$Name = 'OPENCODE_PI_BIN')
    Get-SetupAiUserEnvironmentValue -Name $Name
}
function Set-OpenCodeUserEnvironmentValue {
    param([string]$Name = 'OPENCODE_PI_BIN', [AllowNull()][string]$Value)
    Set-SetupAiUserEnvironmentValue -Name $Name -Value $Value
}
function Get-OpenCodeEnvReceiptState { Get-SetupAiEnvironmentReceiptState -Name 'OPENCODE_PI_BIN' }
function Write-OpenCodeEnvReceipt { param([string]$Value) Write-SetupAiEnvironmentReceipt -Name 'OPENCODE_PI_BIN' -Value $Value }
function Get-OpenCodeEnvInventoryStatus { Get-SetupAiEnvironmentInventoryStatus -Name 'OPENCODE_PI_BIN' }
function Remove-OpenCodeUserEnvironment { param([switch]$Confirmed) Remove-SetupAiEnvironment -Name 'OPENCODE_PI_BIN' -Confirmed:$Confirmed }

# An earlier setup-ai version persisted GENTLE_PI_QUIET_TOOLS=0 next to
# pi-hashline-edit-pro. Unlike Bash, Windows has no ownership receipt for that legacy
# value, so preserve both User and process state instead of guessing ownership.
function Report-StaleQuietToolsSwitch {
    if ($null -ne (Get-SetupAiUserEnvironmentValue -Name 'GENTLE_PI_QUIET_TOOLS') -or
        $null -ne $env:GENTLE_PI_QUIET_TOOLS) {
        Write-Log WARN "gentle-ai" "quiet_tools_switch_protected" "Preserved GENTLE_PI_QUIET_TOOLS because setup-ai has no ownership receipt for the legacy Windows value" 0
    }
}

function Remove-StaleRpivQuestionExtension {
    $settings = Join-Path $PiAgentDir "settings.json"
    if (-not (Test-Path -LiteralPath $settings -PathType Leaf)) { return }
    $bytes = [System.IO.File]::ReadAllBytes($settings)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $utf8 = New-Object System.Text.UTF8Encoding($hasBom)
    $offset = if ($hasBom) { 3 } else { 0 }
    $raw = $utf8.GetString($bytes, $offset, $bytes.Length - $offset)

    $hasGentle = $false
    $rpivEntries = @()
    try {
        $parsed = ConvertFrom-Json -InputObject $raw
        foreach ($entry in @($parsed.packages)) {
            if ($null -eq $entry) { continue }
            $isString = $entry -is [string]
            $source = if ($isString) { $entry } elseif ($null -ne $entry.PSObject.Properties['source']) { [string]$entry.source } else { '' }
            if ($source -cmatch '^npm:gentle-pi(@.*)?$') { $hasGentle = $true }
            if ($source -cmatch '^npm:@juicesharp/rpiv-ask-user-question(@.*)?$') { $rpivEntries += @{ Value = $entry; IsString = $isString } }
        }
    } catch {
        Write-Log WARN "gentle-ai" "rpiv_question_conflict_unrepaired" "Could not parse $settings while checking for the stale rpiv ask_user_question extension" 0 "settings=$settings"
        return
    }
    if (-not $hasGentle -or $rpivEntries.Count -eq 0) { return }
    if ($rpivEntries.Count -ne 1 -or -not $rpivEntries[0].IsString) {
        Write-Log WARN "gentle-ai" "rpiv_question_conflict_unrepaired" "The stale rpiv ask_user_question extension conflicts with gentle-pi; settings.json was not changed because its package entry is ambiguous" 0 "settings=$settings;package=npm:@juicesharp/rpiv-ask-user-question"
        return
    }

    $entryMatch = [regex]::Matches($raw, '(?m)^([ \t]*)"npm:@juicesharp/rpiv-ask-user-question(?:@[^\"]*)?"([ \t]*)(,?)[ \t]*(\r?)$')
    if ($entryMatch.Count -ne 1) {
        Write-Log WARN "gentle-ai" "rpiv_question_conflict_unrepaired" "The stale rpiv ask_user_question extension conflicts with gentle-pi; settings.json was unchanged because its entry could not be removed safely" 0 "settings=$settings;package=npm:@juicesharp/rpiv-ask-user-question"
        return
    }
    $updated = $raw.Remove($entryMatch[0].Index, $entryMatch[0].Length)
    if ([string]::IsNullOrEmpty($entryMatch[0].Groups[3].Value)) {
        $prefix = $updated.Substring(0, $entryMatch[0].Index)
        $prefix = [regex]::Replace($prefix, '(?m),([ \t]*\r?\n[ \t]*)$', '$1')
        $updated = $prefix + $updated.Substring($entryMatch[0].Index)
    }
    $tmp = "$settings.setup-ai.tmp"
    $backup = "$settings.setup-ai.bak"
    try {
        [System.IO.File]::WriteAllText($tmp, $updated, $utf8)
        $null = [System.IO.File]::ReadAllText($tmp, $utf8) | ConvertFrom-Json
        [System.IO.File]::Replace($tmp, $settings, $backup)
    } catch {
        Write-Log ERROR "gentle-ai" "rpiv_question_conflict_unrepaired" "Could not remove the stale rpiv ask_user_question extension from ${settings}: $($_.Exception.Message)" 1 "settings=$settings;package=npm:@juicesharp/rpiv-ask-user-question"
        throw "Could not repair the stale rpiv ask_user_question extension in $settings"
    } finally {
        foreach ($stale in @($tmp, $backup)) {
            if (Test-Path -LiteralPath $stale) {
                try { Remove-Item -LiteralPath $stale -Force -ErrorAction Stop }
                catch { Write-Log WARN "gentle-ai" "quiet_tools_temp_left" "Could not remove a temporary file next to settings.json" 0 "path=$stale" }
            }
        }
    }
    Write-Log INFO "gentle-ai" "rpiv_question_extension_removed" "Removed the obsolete rpiv ask_user_question extension because gentle-pi now provides the same tool" 0 "settings=$settings;package=npm:@juicesharp/rpiv-ask-user-question"
}

# gentle-pi's quiet-tools re-registers the built-in read/edit/grep/... tools, and pi
# aborts at startup ("Tool <name> conflicts") when a second installed extension
# registers one of the same names. pi-tool-display does exactly that, and so does the
# dropped pi-hashline-edit-pro still registered on machines upgraded from an older
# install. Newer gentle-pi releases also own ask_user_question, so remove the
# obsolete standalone rpiv extension when it is still registered beside it.
# gentle-pi has no per-registrant switch, so the repair is its object entry
# in settings.json with both of its own registrants excluded. Loading extensions
# without a model call is impossible, so the collision is detected statically and the
# entry rewritten as raw text, which leaves the rest of the file's formatting
# untouched.
function Repair-QuietToolsConflict {
    Report-StaleQuietToolsSwitch

    $settings = Join-Path $PiAgentDir "settings.json"
    if (-not (Test-Path -LiteralPath $settings -PathType Leaf)) { return }
    Remove-StaleRpivQuestionExtension

    # Read the bytes explicitly, so the text can be written back with the same
    # encoding: UTF-8, with a byte-order mark only when the file already has one.
    $bytes = [System.IO.File]::ReadAllBytes($settings)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $utf8 = New-Object System.Text.UTF8Encoding($hasBom)
    $offset = 0
    if ($hasBom) { $offset = 3 }
    $raw = $utf8.GetString($bytes, $offset, $bytes.Length - $offset)

    # One alternation, both identities: pi-tool-display registers read/bash/find/
    # grep/ls, pi-hashline-edit-pro was that name's owner before it was dropped.
    $shadow = ''
    if ($raw -cmatch '"npm:(pi-tool-display|pi-hashline-edit-pro)(@[^"]*)?"') { $shadow = $Matches[1] }
    if (-not $shadow) { return }

    $remediation = '{"source":"npm:gentle-pi","extensions":["-extensions/quiet-tools.ts","-extensions/pi-pretty.ts"]}'

    # Which edit is safe is a structural question, so parse the JSON for it; the edit
    # itself stays textual to preserve formatting.
    $state = 'invalid'
    try {
        $parsed = ConvertFrom-Json -InputObject $raw
        $gentle = @()
        if ($null -ne $parsed -and $null -ne $parsed.PSObject.Properties['packages']) {
            foreach ($entry in @($parsed.packages)) {
                if ($null -eq $entry) { continue }
                $isString = $entry -is [string]
                $source = if ($isString) { $entry } elseif ($null -ne $entry.PSObject.Properties['source']) { [string]$entry.source } else { '' }
                if (-not $source) { continue }
                if ((Get-PiPackageIdentity -Spec $source -BaseDir $PiAgentDir) -ine 'npm:gentle-pi') { continue }
                $extensions = if (-not $isString -and $null -ne $entry.PSObject.Properties['extensions']) { @($entry.extensions) } else { @() }
                $gentle += @{ Kind = $(if ($isString) { 'string' } else { 'object' }); Extensions = $extensions }
            }
        }
        $exclusions = @('-extensions/quiet-tools.ts', '-extensions/pi-pretty.ts')
        if ($gentle.Count -eq 0) { $state = 'absent' }
        elseif ($gentle.Count -gt 1) { $state = 'ambiguous' }
        elseif ($gentle[0].Kind -eq 'string') { $state = 'string' }
        elseif (@($exclusions | Where-Object { $gentle[0].Extensions -notcontains $_ }).Count -eq 0) { $state = 'guarded' }
        else { $state = 'ambiguous' }
    } catch {
        $state = 'invalid'
    }
    if ($state -eq 'absent' -or $state -eq 'guarded') { return }
    if ($state -ne 'string') {
        # Never claim a repair we did not make: an entry that cannot be rewritten
        # safely (duplicate, unparseable or compact JSON) is reported with the exact
        # JSON the user has to put in its place.
        Write-Log WARN "gentle-ai" "quiet_tools_conflict_unrepaired" "$shadow re-registers a built-in tool name, so pi aborts at startup until gentle-pi excludes its own registrants; replace the gentle-pi entry in $settings with the JSON below" 0 "expected=$remediation;settings=$settings"
        return
    }

    # The single plain entry is the only text that changes; indentation, trailing
    # comma and line ending follow the original line. The replacement is staged as a
    # sibling of its target, so the final Replace is atomic and a failed write can
    # never leave an unusable settings.json behind.
    $entryMatch = [regex]::Matches($raw, '(?m)^([ \t]*)"npm:gentle-pi"([ \t]*)(,?)[ \t]*(\r?)$')
    if ($entryMatch.Count -ne 1) {
        Write-Log WARN "gentle-ai" "quiet_tools_conflict_unrepaired" "$shadow re-registers a built-in tool name, so pi aborts at startup until gentle-pi excludes its own registrants; $settings is unchanged, replace the gentle-pi entry with the JSON below" 0 "expected=$remediation;settings=$settings"
        return
    }
    $indent = $entryMatch[0].Groups[1].Value
    $comma = $entryMatch[0].Groups[3].Value
    $lineEnding = if ($raw.Contains("`r`n")) { "`r`n" } else { "`n" }
    $block = @(
        "$indent{"
        "$indent  `"source`": `"npm:gentle-pi`","
        "$indent  `"extensions`": ["
        "$indent    `"-extensions/quiet-tools.ts`","
        "$indent    `"-extensions/pi-pretty.ts`""
        "$indent  ]"
        "$indent}$comma"
    ) -join $lineEnding
    $block += $entryMatch[0].Groups[4].Value
    $updated = $raw.Remove($entryMatch[0].Index, $entryMatch[0].Length).Insert($entryMatch[0].Index, $block)

    $tmp = "$settings.setup-ai.tmp"
    $backup = "$settings.setup-ai.bak"
    try {
        [System.IO.File]::WriteAllText($tmp, $updated, $utf8)
        # Verify the staged file before it replaces anything.
        $null = [System.IO.File]::ReadAllText($tmp, $utf8) | ConvertFrom-Json
        # The atomic swap on Windows, which also keeps the destination's attributes;
        # the backup it writes is removed below.
        [System.IO.File]::Replace($tmp, $settings, $backup)
    } catch {
        Write-Log ERROR "gentle-ai" "quiet_tools_conflict_unrepaired" "Could not replace $settings with the repaired copy: $($_.Exception.Message); pi keeps aborting at startup until gentle-pi excludes -extensions/quiet-tools.ts and -extensions/pi-pretty.ts" 1 "settings=$settings"
        throw "Could not repair the gentle-pi entry in $settings"
    } finally {
        foreach ($stale in @($tmp, $backup)) {
            if (Test-Path -LiteralPath $stale) {
                try {
                    Remove-Item -LiteralPath $stale -Force -ErrorAction Stop
                } catch {
                    Write-Log WARN "gentle-ai" "quiet_tools_temp_left" "Could not remove a temporary file next to settings.json" 0 "path=$stale"
                }
            }
        }
    }
    Write-Log INFO "gentle-ai" "quiet_tools_conflict_repaired" "$shadow re-registers one of the built-in tool names gentle-pi's quiet tools own; repair applied with -extensions/quiet-tools.ts and -extensions/pi-pretty.ts excluded" 0 "settings=$settings"
}

# Verify the settings pi loads at startup after the quiet-tools repair. `pi list`
# resolves settings and the registered packages, then exits, so it works without a
# terminal. pi 1.x starts the TUI for a bare `pi` and never returns when stdin is
# not a TTY, which turned this check into a 120 second timeout on every fresh
# Windows profile. PI_OFFLINE=1 keeps it free of network and model calls.
function Test-PiStartup {
    $piCommand = @(Get-Command -Name pi -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1)
    if ($piCommand.Count -eq 0) {
        Write-Log INFO "gentle-ai" "pi_startup_skipped" "pi is not on PATH; startup verification skipped"
        return
    }
    $piPath = [string]$piCommand[0].Path

    $timeoutText = if ($env:PI_STARTUP_TIMEOUT) { $env:PI_STARTUP_TIMEOUT } else { '120' }
    [int]$timeoutSeconds = 0
    if (-not [int]::TryParse($timeoutText, [Globalization.NumberStyles]::Integer, [Globalization.CultureInfo]::InvariantCulture, [ref]$timeoutSeconds) -or $timeoutSeconds -le 0) {
        Write-Log ERROR "gentle-ai" "pi_startup_failed" "PI_STARTUP_TIMEOUT must be a positive integer" 1 "timeout=$timeoutText;settings=$(Join-Path $PiAgentDir 'settings.json')"
        throw "PI_STARTUP_TIMEOUT must be a positive integer"
    }

    $settings = Join-Path $PiAgentDir "settings.json"
    $logPath = Join-Path ([System.IO.Path]::GetTempPath()) "setup-ai-pi-startup-$PID-$([guid]::NewGuid().ToString('N')).log"
    $job = $null
    $lines = @()
    $returnCode = 1
    try {
        # Start-Job gives pi a non-interactive worker, but Windows cannot guarantee
        # that Stop-Job kills native children pi spawned after the timeout.
        $job = Start-Job -ArgumentList $piPath -ScriptBlock {
            param([string]$PiPath)
            $ErrorActionPreference = 'Continue'
            $PSNativeCommandUseErrorActionPreference = $false
            $env:PI_OFFLINE = '1'
            try {
                $captured = @(& $PiPath list 2>&1 | ForEach-Object { [string]$_ })
            } catch {
                return [pscustomobject]@{
                    Kind = 'pi-startup-result'
                    ExitCode = 127
                    Lines = @("pi startup launch failed: $($_.Exception.Message)")
                }
            }
            $nativeExitCode = $LASTEXITCODE
            if ($null -eq $nativeExitCode -or $nativeExitCode -isnot [int]) {
                $captured += 'pi startup returned no known exit status'
                $code = 127
            } else {
                $code = [int]$nativeExitCode
            }
            [pscustomobject]@{ Kind = 'pi-startup-result'; ExitCode = $code; Lines = $captured }
        }
        $completed = Wait-Job -Job $job -Timeout $timeoutSeconds
        if ($null -eq $completed) {
            $null = Stop-Job -Job $job -ErrorAction SilentlyContinue
            $returnCode = 124
            $lines = @("pi startup verification timed out after $timeoutSeconds seconds")
        } else {
            $received = @(Receive-Job -Job $job -ErrorAction SilentlyContinue)
            $result = @($received | Where-Object { $_.Kind -eq 'pi-startup-result' } | Select-Object -First 1)
            if ($result.Count -eq 0) {
                $lines = @('pi startup job returned no result')
                $returnCode = 1
            } else {
                $lines = @($result[0].Lines | ForEach-Object { [string]$_ })
                $returnCode = [int]$result[0].ExitCode
            }
        }
    } finally {
        if ($null -ne $job) {
            if ($job.State -eq 'Running') { $null = Stop-Job -Job $job -ErrorAction SilentlyContinue }
            Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        }
    }

    [System.IO.File]::WriteAllLines($logPath, [string[]]$lines, [System.Text.UTF8Encoding]::new($false))
    $firstError = @($lines | Where-Object { $_ -match 'Error:|conflicts' } | Select-Object -First 1)
    $diagnostic = if ($firstError.Count -gt 0) { [string]$firstError[0] } else { 'none' }
    if ($returnCode -eq 0) {
        Write-Log INFO "gentle-ai" "pi_startup_verified" "pi loaded its settings and packages" 0 "log=$logPath;settings=$settings"
        return
    }
    Write-Log ERROR "gentle-ai" "pi_startup_failed" "pi startup verification failed" $returnCode "diagnostic=$diagnostic;log=$logPath;settings=$settings"
    throw "pi startup verification failed (return code $returnCode; first error line: $diagnostic; log: $logPath)"
}

# Reinstates the Gentle AI ecosystem configurator (sibling of mod_gentle_ai in
# setup-ai.sh). `gentle-ai install` is the per-agent/per-IDE selector that also
# wires each selected agent's MCP servers, so tools appear under /mcp. The
# configurator is a CORE step: it always runs (interactively with a console, or
# non-interactively over the detected agents in CI/pipes) and a failure fails
# the module. For pi we additionally guarantee + verify the first-class
# gentle-pi harness. Retired pi-mcp-adapter is pruned (Pi >=0.99.0 ships
# built-in MCP; upstream gentle-ai retires it the same way). Idempotent.
function Test-GentleAiProfilePath {
    # The configurator hands paths to Git bash, which reads a quote as syntax and a
    # space as a separator, then fails to find install.sh with exit 127.
    if (-not $env:USERPROFILE) { return $true }
    return -not ($env:USERPROFILE -match '[''"\s]')
}

function Remove-RetiredPiMcpAdapter {
    # Upstream parity: gentle-ai retires pi-mcp-adapter because Pi >=0.99.0
    # ships built-in MCP support and an installed adapter shadows it. Prune
    # string and object package forms from settings.json; malformed JSON is
    # reported and left unchanged. Unrelated keys and MCP servers preserved.
    $settings = Join-Path $PiAgentDir "settings.json"
    if (-not (Test-Path -LiteralPath $settings -PathType Leaf)) { return }
    try {
        $parsed = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($settings))
    } catch {
        Write-Log WARN "gentle-ai" "pi_mcp_adapter_prune_skipped" "Could not parse $settings while pruning the retired pi-mcp-adapter; left unchanged" 0 "settings=$settings"
        return
    }
    if ($null -eq $parsed -or $null -eq $parsed.PSObject.Properties['packages'] -or $null -eq $parsed.packages) { return }
    $packages = @($parsed.packages)
    $kept = @($packages | Where-Object {
        if ($null -eq $_) { return $false }
        $source = if ($_ -is [string]) { [string]$_ } elseif ($null -ne $_.PSObject.Properties['source']) { [string]$_.source } else { '' }
        $source -cnotmatch '^npm:pi-mcp-adapter(@.*)?$'
    })
    if ($kept.Count -eq $packages.Count) { return }
    $parsed.packages = $kept
    $updated = $parsed | ConvertTo-Json -Depth 100
    $tmp = "$settings.setup-ai.tmp"
    $backup = "$settings.setup-ai.bak"
    try {
        [System.IO.File]::WriteAllText($tmp, $updated)
        $null = [System.IO.File]::ReadAllText($tmp) | ConvertFrom-Json
        [System.IO.File]::Replace($tmp, $settings, $backup)
    } catch {
        Write-Log WARN "gentle-ai" "pi_mcp_adapter_prune_failed" "Could not prune the retired pi-mcp-adapter from ${settings}: $($_.Exception.Message)" 0 "settings=$settings;package=npm:pi-mcp-adapter"
        return
    } finally {
        foreach ($stale in @($tmp, $backup)) {
            if (Test-Path -LiteralPath $stale) {
                try { Remove-Item -LiteralPath $stale -Force -ErrorAction Stop }
                catch { Write-Log WARN "gentle-ai" "quiet_tools_temp_left" "Could not remove a temporary file next to settings.json" 0 "path=$stale" }
            }
        }
    }
    Write-Log INFO "gentle-ai" "pi_mcp_adapter_pruned" "Removed the retired pi-mcp-adapter from pi settings (Pi >=0.99.0 ships built-in MCP)" 0 "settings=$settings;package=npm:pi-mcp-adapter;removed=$(($packages.Count - $kept.Count))"
}

function Mod-GentleAi {
    Write-Log INFO "gentle-ai" "start" "gentle-ai"

    # Repair the harmful quiet-tools switch and the pi settings entry BEFORE anything
    # that can fail: the repair needs nothing from the installer (it only removes the
    # exact shell-profile lines this installer writes and edits settings.json), while a
    # failed `gentle-ai install` used to skip it and leave the switch behind, making a
    # failed run permanently worse than a run that never happened (issue #61).
    Repair-QuietToolsConflict

    # The per-agent selector and the pi harness both require the gentle-ai CLI
    # itself; a legacy standalone gga is NOT enough, so install whenever the
    # gentle-ai CLI is missing even if an old gga is on PATH.
    Resolve-GentleAiCli
    $gentleAiCliStale = $false
    if (Test-Cmd gentle-ai) {
        $script:GentleAiCliVersion = ''
        Invoke-Step -Phase "gentle-ai" -Optional -Verify -Action {
            $cliLines = @(& gentle-ai --version 2>&1)
            $script:GentleAiCliVersion = if ($cliLines.Count -gt 0) { [string]$cliLines[0] } else { '' }
        }
        $cliVersionLine = [string]$script:GentleAiCliVersion
        # Minimum-compatible policy: installed CLI must be >= the pinned ref
        # version (full semver, not just major). Newer same-major is accepted.
        $refParts = @(0, 0, 0)
        if ($GentleAiRef -match '^v(\d+)\.(\d+)\.(\d+)') { $refParts = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
        $cliParts = @(0, 0, 0)
        if ($cliVersionLine -match '(\d+)\.(\d+)\.(\d+)') { $cliParts = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
        $cliBelowRef = ($cliParts[0] -lt $refParts[0]) -or (($cliParts[0] -eq $refParts[0]) -and (($cliParts[1] -lt $refParts[1]) -or (($cliParts[1] -eq $refParts[1]) -and ($cliParts[2] -lt $refParts[2]))))
        if ($refParts[0] -gt 0 -and ($cliParts[0] -eq 0 -or $cliBelowRef)) {
            $gentleAiCliStale = $true
            Write-Log WARN "gentle-ai" "cli_below_policy" "gentle-ai CLI '$cliVersionLine' is below the pinned version $GentleAiRef or unprobeable; refreshing via the pinned installer before the configurator runs" 0 "path=$((Get-Command gentle-ai).Source)"
        }
    }
    if (-not (Test-Cmd gentle-ai) -or $gentleAiCliStale) {
        # Vendor's official Windows method installs to GOBIN or GOPATH\bin.
        Install-GentleAiPinned
        Update-SessionPath
        if ($gentleAiCliStale) {
            # A stale binary elsewhere on PATH must not shadow the refresh:
            # prefer the installer's own bin directories for this session.
            $candidateDirs = @($env:GOBIN) + @($env:GOPATH -split [IO.Path]::PathSeparator | Where-Object { $_ } | ForEach-Object { Join-Path $_ "bin" })
            if ($env:USERPROFILE) { $candidateDirs += Join-Path $env:USERPROFILE "go\bin" }
            foreach ($directory in $candidateDirs) {
                if ($directory -and (Test-Path -LiteralPath (Join-Path $directory "gentle-ai.exe") -PathType Leaf)) {
                    $env:Path = "$directory;$env:Path"
                    break
                }
            }
        }
    }

    Resolve-GentleAiCli
    if (-not (Test-Cmd gentle-ai)) {
        Write-Log ERROR "gentle-ai" "install_missing" "gentle-ai CLI not found on PATH after remote installer" 1
        throw "gentle-ai CLI not found on PATH after remote installer"
    }
    Write-Log INFO "gentle-ai" "cli_resolved" "gentle-ai CLI resolved at $((Get-Command gentle-ai).Source)" 0 ""
    Invoke-Step -Phase "gentle-ai" -Verify -Action { & gentle-ai --version }
    # Fail closed if a stale binary still shadows the refresh: the resolved
    # CLI must meet the pinned ref major before the configurator runs.
    $script:GentleAiCliVersion = ''
    Invoke-Step -Phase "gentle-ai" -Optional -Verify -Action {
        $cliLines = @(& gentle-ai --version 2>&1)
        $script:GentleAiCliVersion = if ($cliLines.Count -gt 0) { [string]$cliLines[0] } else { '' }
    }
    $finalParts = @(0, 0, 0)
    if ([string]$script:GentleAiCliVersion -match '(\d+)\.(\d+)\.(\d+)') { $finalParts = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
    $refPartsNow = @(0, 0, 0)
    if ($GentleAiRef -match '^v(\d+)\.(\d+)\.(\d+)') { $refPartsNow = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
    $finalBelowRef = ($finalParts[0] -lt $refPartsNow[0]) -or (($finalParts[0] -eq $refPartsNow[0]) -and (($finalParts[1] -lt $refPartsNow[1]) -or (($finalParts[1] -eq $refPartsNow[1]) -and ($finalParts[2] -lt $refPartsNow[2]))))
    if ($refPartsNow[0] -gt 0 -and ($finalParts[0] -eq 0 -or $finalBelowRef)) {
        Write-Log ERROR "gentle-ai" "cli_below_policy_after_refresh" "gentle-ai CLI '$($script:GentleAiCliVersion)' is still below the pinned version $GentleAiRef after refresh; refusing to run the configurator on a stale CLI" 1 "path=$((Get-Command gentle-ai).Source)"
        throw "gentle-ai CLI still below the pinned version after refresh ($($script:GentleAiCliVersion))"
    }

    # The configurator downloads the engram binary through the GitHub API. Unauthenticated
    # that is the same 60-requests-per-hour-per-IP quota that already broke this ecosystem
    # twice (issue #60: "download engram binary: fetch latest engram version: GitHub API
    # returned HTTP 403"). The binary reads GITHUB_TOKEN/GH_TOKEN, so pass whichever token
    # this machine has; without one the call stays unauthenticated and the upstream error
    # is reported as before.
    $ghToken = Get-GitHubToken
    $hadPrevGithubToken = Test-Path Env:GITHUB_TOKEN
    $prevGithubToken = if ($hadPrevGithubToken) { $env:GITHUB_TOKEN } else { $null }
    $hadPrevGhToken = Test-Path Env:GH_TOKEN
    $prevGhToken = if ($hadPrevGhToken) { $env:GH_TOKEN } else { $null }
    if ($ghToken) {
        Write-Log INFO "gentle-ai" "github_token_forwarded" "Forwarding a GitHub token to the gentle-ai configurator for its API calls"
    } else {
        Write-Log INFO "gentle-ai" "github_token_absent" "No GitHub token available; the configurator's GitHub API calls stay unauthenticated"
    }

    # Detect the agents/IDEs present on this machine using gentle-ai's harness names.
    $detectedAgents = Get-GentleAiTargetAgents

    # Per-agent / per-IDE selection + MCP wiring, owned by gentle-ai. This is a
    # core step and must actually run: with a real console we launch the
    # interactive selector (run directly - Invoke-Step pipes output and would
    # hide the prompts); otherwise we run it non-interactively over the detected
    # agents so CI/pipes never hang. A failure fails the module.
    $configuratorInteractive = (-not $Yes -and [Environment]::UserInteractive -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected)
    $agentsCsv = ($detectedAgents -join ',')
    $configuratorOutput = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-gentle-ai-" + [guid]::NewGuid().ToString('N') + ".log")
    $configuratorRetryDelays = @(15, 45)
    $configuratorRetryAttempt = 0
    $configuratorRateLimitExhausted = $false
    $configuratorQuotaConfirmed = $false
    $configuratorInterrupted = $false
    $configuratorRc = 0
    $configuratorStepsFailed = $script:StepsFailed
    $configuratorStepFailStep = $script:StepFailStep
    $configuratorStepFailReturnCode = $script:StepFailReturnCode
    $configuratorLastErrorStep = $script:LastErrorStep
    $configuratorLastErrorReturnCode = $script:LastErrorReturnCode
    $configuratorRetrySleepFailed = $false
    # Start-Sleep throws without exposing a native exit code; keep this fallback in sync with setup-ai.sh.
    $configuratorRetrySleepFallbackReturnCode = 1
    $configuratorRetrySleepReturnCode = 0
    if ($configuratorInteractive) {
        Write-Log INFO "gentle-ai" "configurator_start" "Launching gentle-ai install (choose agents/IDEs + MCP)"
    } else {
        Write-Log INFO "gentle-ai" "configurator_noninteractive" "No console; installing gentle-ai for detected agents" 0 "agents=$agentsCsv"
    }
    if (-not (Test-GentleAiProfilePath)) {
        Write-Log ERROR "gentle-ai" "configurator_unsafe_profile" "The gentle-ai configurator cannot run when the user profile path contains a quote, apostrophe, or space" 1 "profile=$env:USERPROFILE"
        throw "gentle-ai install cannot run with a quote, apostrophe, or space in the user profile path: $env:USERPROFILE"
    }
    # Assign immediately before the protected region so no later setup step can leak it (SEC-07).
    if ($ghToken) {
        $env:GITHUB_TOKEN = $ghToken
        $env:GH_TOKEN = $ghToken
    }
    try {
        while ($true) {
            $configuratorRc = 0
            $configuratorSignature = ''
            if ($configuratorInteractive) {
                # The selector must see the real console; capturing it would hide or buffer its prompts.
                try {
                    & gentle-ai install --scope global
                    $configuratorRc = $LASTEXITCODE
                } catch {
                    $configuratorRc = if ($LASTEXITCODE) { [int]$LASTEXITCODE } else { 1 }
                }
                $configuratorSignature = 'interactive selector failure (output not captured)'
            } else {
                try {
                    Invoke-Step -Phase "gentle-ai" -CaptureOutput $configuratorOutput -Action { & gentle-ai install --scope global --agents $agentsCsv }
                } catch {
                    $nativeExitCode = $global:LASTEXITCODE
                    $configuratorRc = if ($null -ne $nativeExitCode -and [int]$nativeExitCode -ne 0) { [int]$nativeExitCode } else { 1 }
                }
                if ($configuratorRc -ne 0 -and (Test-Path -LiteralPath $configuratorOutput)) {
                    $configuratorOutputText = Get-Content -Raw -LiteralPath $configuratorOutput
                    if ($configuratorOutputText -match '(?i)(HTTP 403.*GitHub API|GitHub API.*HTTP 403)') {
                        $configuratorSignature = 'HTTP 403 + GitHub API download path'
                        $configuratorQuotaConfirmed = $true
                    }
                }
            }

            if ($configuratorRc -eq 0) {
                if ($configuratorRetryAttempt -gt 0) {
                    $script:StepsFailed = $configuratorStepsFailed
                    $script:StepFailStep = $configuratorStepFailStep
                    $script:StepFailReturnCode = $configuratorStepFailReturnCode
                    $script:LastErrorStep = $configuratorLastErrorStep
                    $script:LastErrorReturnCode = $configuratorLastErrorReturnCode
                    Write-Log INFO "gentle-ai" "configurator_recovered" "gentle-ai configurator recovered after retry" 0 "attempts=$configuratorRetryAttempt"
                }
                break
            }
            if ($configuratorRc -eq 130 -or $configuratorRc -eq 143) {
                $configuratorInterrupted = $true
                Write-Log INFO "gentle-ai" "configurator_retry_skipped" "No retry attempted because the gentle-ai configurator run was interrupted" $configuratorRc "return_code=$configuratorRc;reason=$configuratorSignature"
                break
            }
            if (-not $configuratorSignature) { break }
            if ($configuratorRetryAttempt -ge $configuratorRetryDelays.Count) {
                $configuratorRateLimitExhausted = $true
                break
            }
            $configuratorRetryAttempt++
            $configuratorBackoff = $configuratorRetryDelays[$configuratorRetryAttempt - 1]
            $configuratorRetryMessage = if ($configuratorQuotaConfirmed) {
                "Retrying gentle-ai configurator after confirmed rate-limit signature"
            } else {
                "Retrying gentle-ai configurator after observed selector failure"
            }
            Write-Log INFO "gentle-ai" "configurator_retry" "$configuratorRetryMessage (attempt $configuratorRetryAttempt/2; waiting ${configuratorBackoff}s)" 0 "attempt=$configuratorRetryAttempt;reason=$configuratorSignature;backoff_seconds=$configuratorBackoff"
            try {
                Start-Sleep -Seconds $configuratorBackoff
            } catch {
                $configuratorRetrySleepFailed = $true
                $configuratorRetrySleepReturnCode = $configuratorRetrySleepFallbackReturnCode
                Write-Log ERROR "gentle-ai" "configurator_retry_sleep_failed" "Could not wait before retrying the gentle-ai configurator" $configuratorRetrySleepReturnCode "attempt=$configuratorRetryAttempt;backoff_seconds=$configuratorBackoff;observed_return_code=$configuratorRc"
                break
            }
        }
    } finally {
        # The credential lives in this process's environment only for the configurator call (SEC-07, parity with bash).
        if ($ghToken) {
            if ($hadPrevGithubToken) { $env:GITHUB_TOKEN = $prevGithubToken } else { Remove-Item Env:GITHUB_TOKEN -ErrorAction SilentlyContinue }
            if ($hadPrevGhToken) { $env:GH_TOKEN = $prevGhToken } else { Remove-Item Env:GH_TOKEN -ErrorAction SilentlyContinue }
        }
        if (Test-Path -LiteralPath $configuratorOutput) {
            try {
                Remove-Item -LiteralPath $configuratorOutput -Force -ErrorAction Stop
            } catch {
                Write-Log WARN "gentle-ai" "configurator_output_cleanup_failed" "Could not remove the configurator output capture" 0 "path=$configuratorOutput;error=$($_.Exception.Message)"
            }
        }
    }
    if ($configuratorRc -ne 0) {
        if ($configuratorRetrySleepFailed) {
            $configuratorFailure = "gentle-ai install failed: retry backoff sleep failed (fallback return code=$configuratorRetrySleepReturnCode); configurator selector return code=$configuratorRc"
        } elseif ($configuratorInterrupted) {
            $configuratorFailure = "gentle-ai install interrupted (rc=$configuratorRc); no retry was attempted because the run was interrupted"
        } elseif ($configuratorRateLimitExhausted -and $configuratorQuotaConfirmed) {
            $configuratorFailure = "gentle-ai install failed: anonymous GitHub API quota exhausted; remedies: run 'gh auth login', or export GITHUB_TOKEN/GH_TOKEN"
        } elseif ($configuratorInteractive) {
            $configuratorFailure = "gentle-ai install failed: the interactive gentle-ai selector exited non-zero (rc=$configuratorRc) and its output was not captured because the selector owns the TTY"
        } else {
            $configuratorFailure = "gentle-ai install failed: the non-interactive gentle-ai configurator exited non-zero (rc=$configuratorRc); no HTTP 403 + GitHub API signature was observed in captured output"
        }
        Write-Log ERROR "gentle-ai" "configurator_failed" $configuratorFailure $configuratorRc
        throw $configuratorFailure
    }
    Write-Log INFO "gentle-ai" "configurator_done" "gentle-ai install completed"

    # Guarantee pi reads gentle-ai in its MCP list (/mcp): install the first-class
    # gentle-pi harness, prune the retired pi-mcp-adapter (built-in MCP since
    # Pi 0.99.0), then verify the exact target file.
    if (Test-Cmd pi) {
        Install-PiPackageOwned -Phase "gentle-ai" -Spec "npm:gentle-pi"
        # Ensure the project marker exists even for -Only gentle-ai before the
        # npm 12 approval/rebuild check (issue #49).
        Enable-NpmRemoteSources -Dir $PiNpmDir
        # Approve/rebuild gentle-pi's blocked npm 12 install scripts now, in the
        # managed Pi root, so its package-local RDD review binary exists even if a
        # later module fails before the final convergence pass runs.
        Approve-NpmInstallScripts -Dir $PiNpmDir -Phase "gentle-ai"
        Remove-RetiredPiMcpAdapter
        $piSettings = Join-Path $PiAgentDir "settings.json"
        try {
            Assert-PiPackageRegistered -Phase "gentle-ai" -Spec "npm:gentle-pi"
            Write-Log INFO "gentle-ai" "pi_enabled" "gentle-pi registered in pi (verify: /mcp, /gentle-ai:status)"
        } catch {
            Write-Log ERROR "gentle-ai" "pi_enable_failed" "gentle-pi not present in pi settings after install ($piSettings)" 1
            throw "gentle-pi not present in pi settings after install"
        }
    }

    Repair-QuietToolsConflict
    Test-PiStartup

    @"
  gentle-ai next steps (run yourself, per project):
    1) Set your API keys
    2) Run your selected agent
    3) Try: /sdd-new my-feature   (in pi: /gentle-ai:status, /gentleman:models, /mcp)
  GGA (per project):  gga init  then  gga install
"@ | Tee-Object -FilePath $HumanLog -Append | Out-Host
}

function Mod-Codex {
    Write-Log INFO "codex" "start" "Codex CLI"
    if (Test-Cmd codex) { Write-Log INFO "codex" "already_present" "codex already installed"; return }
    # The vendor installer reads CODEX_NON_INTERACTIVE and skips its "Start Codex
    # now?" prompt; without it an unattended run waits on stdin.
    $previousCodexNonInteractive = $env:CODEX_NON_INTERACTIVE
    $previousCodexRelease = $env:CODEX_RELEASE
    $env:CODEX_NON_INTERACTIVE = "1"
    $env:CODEX_RELEASE = $CodexVersion
    try {
        Install-PinnedRemoteScript -Phase "codex" -Url $CodexInstall -Sha256 $CodexInstallSha256 -Mode Iex
    } finally {
        $env:CODEX_NON_INTERACTIVE = $previousCodexNonInteractive
        $env:CODEX_RELEASE = $previousCodexRelease
    }
    # #229: see Mod-Bun — refresh the living PATH from the registry before probing.
    Update-SessionPath
    if (Test-Cmd codex) {
        $codexVersionActual = (codex --version | Out-String).Trim()
        if ($codexVersionActual -match '([0-9]+\.[0-9]+\.[0-9]+)') { $codexVersionActual = $Matches[1] }
        if ($codexVersionActual -cne $CodexVersion) {
            Write-Log ERROR "codex" "version_mismatch" "Installed Codex version does not match the pin" 1
            throw "Installed Codex version '$codexVersionActual' does not match the pin '$CodexVersion'"
        }
        Write-Log INFO "codex" "installed" "codex available after remote installer"
    } else {
        Write-Log ERROR "codex" "install_missing" "codex not found on PATH after remote installer" 1
        throw "codex not found on PATH after remote installer"
    }
}

function Mod-Antigravity {
    Write-Log INFO "antigravity" "start" "Antigravity CLI"
    # The installer writes %LOCALAPPDATA%\agy\bin and only warns that the directory is
    # missing from PATH, so claim it before the presence check and before verifying.
    Add-UserPathDirectory -Directory (Join-Path $env:LOCALAPPDATA 'agy\bin')
    Update-SessionPath
    if (Test-Cmd agy) { Write-Log INFO "antigravity" "already_present" "agy already installed"; return }
    Install-PinnedRemoteScript -Phase "antigravity" -Url "https://antigravity.google/cli/install.ps1" -Sha256 $AntigravityInstallSha256 -Mode Iex
    Add-UserPathDirectory -Directory (Join-Path $env:LOCALAPPDATA 'agy\bin')
    Update-SessionPath
    if (Test-Cmd agy) {
        Write-Log INFO "antigravity" "installed" "agy available after remote installer"
    } else {
        Write-Log ERROR "antigravity" "install_missing" "agy not found on PATH after remote installer" 1
        throw "agy not found on PATH after remote installer"
    }
}

# opencode-pi spawns the CLI with child_process.spawn and no shell, so a Windows
# .cmd/.ps1 shim is not executable for it: Node reports `spawn opencode ENOENT`
# even though `opencode --version` works in a terminal. Resolve the native
# launcher behind the shim and hand it to the extension via OPENCODE_PI_BIN.
function Get-OpenCodeNativeBin {
    foreach ($cmd in @(Get-Command opencode -All -ErrorAction SilentlyContinue)) {
        $path = $cmd.Source
        if (-not $path) { continue }
        $ext = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
        if (($ext -eq '.cmd') -or ($ext -eq '.bat')) {
            $native = Join-Path (Split-Path -Parent $path) 'node_modules\opencode-ai\bin\opencode.exe'
            if (Test-Path $native -PathType Leaf) { return $native }
            continue
        }
        if (($ext -eq '.exe') -and (Test-Path $path -PathType Leaf)) { return $path }
    }
    return $null
}

# Probe what opencode-pi will run: no shell, OPENCODE_PI_BIN first, then PATH.
# $null means node is missing, so the spawn path could not be proven either way.
function Test-OpenCodeSpawn {
    param([string]$Bin = "")
    if (-not (Test-Cmd node)) { return $null }
    $probe = 'const {spawnSync}=require("node:child_process");' +
        'const r=spawnSync(process.env.OPENCODE_PI_SPAWN_PROBE||"opencode",["--version"],{stdio:"ignore"});' +
        'process.exit(!r.error && r.status===0 ? 0 : 1)'
    $env:OPENCODE_PI_SPAWN_PROBE = $Bin
    $ok = $false
    # A nonzero exit may surface as a thrown NativeCommandExitException (the script
    # sets PSNativeCommandUseErrorActionPreference) or as $LASTEXITCODE; both fail.
    try {
        & node -e $probe | Out-Null
        $ok = ($LASTEXITCODE -eq 0)
    } catch { $ok = $false }
    Remove-Item Env:OPENCODE_PI_SPAWN_PROBE -ErrorAction SilentlyContinue
    return $ok
}

function Set-OpenCodePiBin {
    # Never replace a User-scope value that was present before this run.
    $userValueBefore = Get-OpenCodeUserEnvironmentValue -Name 'OPENCODE_PI_BIN'
    if ($null -ne $userValueBefore) {
        if (-not $env:OPENCODE_PI_BIN) { $env:OPENCODE_PI_BIN = $userValueBefore }
        Write-Log INFO "opencode" "pi_bin_preserved" "Preserved the pre-existing User OPENCODE_PI_BIN value" 0 "bin=$userValueBefore"
        return
    }
    # What a fresh pi session resolves: explicit process override, else bare PATH.
    $effective = $env:OPENCODE_PI_BIN
    if (-not $effective) { $effective = 'opencode' }
    $spawnable = Test-OpenCodeSpawn -Bin $effective
    if ($spawnable -eq $true) {
        Write-Log INFO "opencode" "spawn_ok" "opencode is spawnable without a shell (opencode-pi requirement)" 0 "bin=$effective"
        return
    }
    if ($null -eq $spawnable) {
        Write-Log WARN "opencode" "spawn_unverified" "node not found; cannot verify the opencode-pi spawn path" 0
        return
    }
    $native = Get-OpenCodeNativeBin
    if (-not $native) {
        Write-Log WARN "opencode" "spawn_unresolved" "opencode is not spawnable without a shell and no native launcher sits behind the shims" 0
        return
    }
    if ((Test-OpenCodeSpawn -Bin $native) -ne $true) {
        Write-Log WARN "opencode" "spawn_failed" "the resolved opencode launcher is not spawnable without a shell" 0 "bin=$native"
        return
    }
    Set-OpenCodeUserEnvironmentValue -Name 'OPENCODE_PI_BIN' -Value $native
    if ((Get-OpenCodeUserEnvironmentValue -Name 'OPENCODE_PI_BIN') -cne $native) {
        throw 'OPENCODE_PI_BIN User environment readback did not match the native launcher.'
    }
    $env:OPENCODE_PI_BIN = $native
    $receiptState = Get-OpenCodeEnvReceiptState
    if ($receiptState.Valid -and $receiptState.Receipt.Value -ceq $native) {
        Write-Log INFO "opencode" "ownership_receipt_preserved" "Preserved the existing setup-ai OpenCode environment ownership receipt" 0 "bin=$native"
    } elseif (-not $receiptState.Exists -and (Write-OpenCodeEnvReceipt -Value $native)) {
        Write-Log INFO "opencode" "ownership_receipt_written" "Recorded fresh ownership of the User OPENCODE_PI_BIN value" 0 "bin=$native"
    } else {
        Write-Log WARN "opencode" "ownership_receipt_skipped" "Could not record ownership of OPENCODE_PI_BIN; the User environment value remains protected" 0 "bin=$native"
    }
    Write-Log INFO "opencode" "pi_bin_set" "OPENCODE_PI_BIN points opencode-pi at the native launcher" 0 "bin=$native"
}

function Mod-Opencode {
    Write-Log INFO "opencode" "start" "opencode"
    # opencode-ai ships a 479-byte stub at bin/opencode.exe and its postinstall is what
    # installs the real launcher. npm 12 blocks that script, and the stub then prints
    # "opencode-ai's postinstall script was not run" and exits 1, so installing without
    # the approval would report success for a CLI that never works. `npm
    # install-scripts approve` cannot be used here: it refuses global installs (the
    # policy lives in a project package.json), while --allow-scripts is the form npm
    # itself documents for `npm install -g`.
    # npm stays required for the install and the repair only: an opencode that another
    # package manager already installed needs neither, and the check below is what proves it.
    $npmAvailable = Test-Cmd npm
    $allowScripts = @()
    if ($npmAvailable -and (Test-NpmInstallScriptsSupport -Phase "opencode")) { $allowScripts = @('--allow-scripts=opencode-ai') }
    $opencodeInstalledThisRun = $false
    $opencodePresent = $false
    if (Test-Cmd opencode) {
        # A shim on PATH is not proof it executes (a stale shim can point at a
        # missing binary); only a successful version probe earns already_present.
        $opencodePresent = [bool](Invoke-Step -Phase "opencode" -Optional -Verify -Action { opencode --version })
    }
    if ($opencodePresent) {
        Write-Log INFO "opencode" "already_present" "opencode already installed"
    } else {
        $opencodeInstalledThisRun = $true
        if (-not $npmAvailable) {
            throw "npm not found; opencode cannot be installed"
        }
        # SEC-02 parity with setup-ai.sh: the npm install is the only ps1
        # opencode path, so it carries the pin (${OpencodeVersion}) instead of
        # resolving latest; readback below fails closed on drift.
        Invoke-Step -Phase "opencode" -Action { npm install -g "opencode-ai@$OpencodeVersion" @allowScripts }
        # npm writes the shim into the user PATH; refresh this session so the
        # verification below sees it without a new shell (parity with setup-ai.sh).
        Update-SessionPath
        if (-not (Test-Cmd opencode)) {
            Write-Log ERROR "opencode" "install_missing" "opencode not found on PATH after npm install" 1
            throw "opencode not found on PATH after npm install"
        }
        # SEC-02: no version readback here - a stub left by a blocked
        # postinstall exits 1 under $PSNativeCommandUseErrorActionPreference
        # and would abort before the npm rebuild repair below can run. The
        # pin check sits after rebuild + final CLI verification, where the
        # stub is already proven gone.
    }
    # Repair an install the blocked postinstall left on the stub: reinstalling does not
    # re-run it (npm treats the package as already installed), which is why an earlier
    # run's broken opencode would otherwise stay broken. Optional because an opencode
    # that comes from another package manager has nothing to rebuild; the CLI check below
    # is the gate that decides.
    if ($npmAvailable) {
        $null = Invoke-Step -Phase "opencode" -Optional -Action { npm rebuild -g opencode-ai @allowScripts --foreground-scripts }
    }
    # The stub exits 1 with its own message, so the exit code of the CLI - not the
    # existence of the shim - is what proves the real launcher is installed.
    $null = Invoke-Step -Phase "opencode" -Verify -Action { opencode --version }
    # SEC-02 post-repair readback (see install branch): only now, after rebuild
    # fixed any stub, can --version output be trusted to prove the pin. Scoped
    # to installs from this run, mirroring mod_opencode (sh): a pre-existing
    # opencode from another installer keeps the already_present contract on
    # both sides instead of failing on a pin it never claimed.
    if ($opencodeInstalledThisRun) {
        $opencodeVersionActual = (opencode --version | Out-String).Trim()
        if ($opencodeVersionActual -match '([0-9]+\.[0-9]+\.[0-9]+)') { $opencodeVersionActual = $Matches[1] }
        if ($opencodeVersionActual -cne $OpencodeVersion) {
            Write-Log ERROR "opencode" "version_mismatch" "Installed opencode version does not match the pin" 1
            throw "Installed opencode version '$opencodeVersionActual' does not match the pin '$OpencodeVersion'"
        }
    }
    Set-OpenCodePiBin
    @"
  OpenCode Go (paid) is hosted-model access; after install run: opencode auth login
  The SAME key works in pi.dev - add a custom provider (baseUrl https://opencode.ai/zen/v1,
  api openai-completions) or run /provider add. Docs: https://pi.dev/docs/latest/custom-provider
"@ | Tee-Object -FilePath $HumanLog -Append | Out-Host
}

function Mod-Cockpit {
    Write-Log INFO "cockpit" "start" "cockpit-tools (GUI)"
    Write-Log INFO "cockpit" "license_notice" "cockpit-tools is a desktop GUI app under CC BY-NC-SA 4.0"
    try {
        # SEC-03: pinned release + exact expected .msi asset; SHA-256 verified
        # before msiexec. A mismatch fails closed into the WARN path below.
        $cockpitVersion = $CockpitRef.TrimStart('v')
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/jlcodes99/cockpit-tools/releases/tags/$CockpitRef" -Headers (Get-GitHubApiHeaders)
        $asset = $rel.assets | Where-Object { $_.name -ceq "Cockpit.Tools_${cockpitVersion}_x64_en-US.msi" } | Select-Object -First 1
        if (-not $asset) { Write-Log WARN "cockpit" "no_msi" "No pinned .msi asset in release $CockpitRef; download manually"; return }
        # SEC-13: the local filename is built from the expected literal, never
        # from the wire-provided $asset.name (path separators in a crafted
        # release asset name must not redirect the download).
        $expectedMsiName = "Cockpit.Tools_${cockpitVersion}_x64_en-US.msi"
        $msi = Join-Path $env:TEMP $expectedMsiName
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $msi
        $msiHash = (Get-FileHash -LiteralPath $msi -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($msiHash -cne $CockpitMsiSha256) {
            throw "Cockpit .msi SHA-256 does not match the pin (expected $CockpitMsiSha256, got $msiHash)"
        }
        Invoke-Step -Phase "cockpit" -Optional -Action {
            $process = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qb" -Wait -PassThru
            if ($process.ExitCode -ne 0) { throw "msiexec exited with code $($process.ExitCode)" }
        }
    } catch {
        Write-Log WARN "cockpit" "failed" "$($_.Exception.Message)"
    }
}

# --- setup-ai-remote (opt-in) ------------------------------------------------
# Mirror of mod_remote in setup-ai.sh (REL-07): pinned standalone release,
# SHA-256 verified against release-manifest.json plus a build attestation
# for that exact digest (REST attestations-by-digest), installed to
# ~/.local/bin/setup-ai-remote.exe. Fail closed via throw (the module
# dispatcher records the failure and continues with the remaining modules).
function Mod-Remote {
    Write-Log INFO "remote" "start" "setup-ai-remote (SSH management CLI)"
    $repo = 'darkrei08/setup-ai'
    $version = if ($env:SETUPAI_REMOTE_VERSION) { $env:SETUPAI_REMOTE_VERSION } else { '0.1.0' }
    $tag = "remote-v$version"
    $archMap = @{ 'AMD64' = 'amd64'; 'ARM64' = 'arm64' }
    $goarch = $archMap[$env:PROCESSOR_ARCHITECTURE]
    if (-not $goarch) { throw "setup-ai-remote has no build for architecture $($env:PROCESSOR_ARCHITECTURE)" }
    $asset = "setup-ai-remote-windows-$goarch.exe"
    $destDir = Join-Path $HOME '.local\bin'
    $dest = Join-Path $destDir 'setup-ai-remote.exe'
    # Never hash/copy through a reparse point at the destination: Get-FileHash
    # and Copy-Item -Force would follow it and clobber the link target.
    # Get-Item -Force (not Test-Path) so dangling links are still inspected.
    $destItem = $null
    try { $destItem = Get-Item -LiteralPath $dest -Force -ErrorAction Stop } catch { $destItem = $null }
    if ($null -ne $destItem -and (($destItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
        throw "Refusing to install over reparse-point destination $dest"
    }
    foreach ($parentDir in @((Join-Path $HOME '.local'), $destDir)) {
        $parentItem = $null
        try { $parentItem = Get-Item -LiteralPath $parentDir -Force -ErrorAction Stop } catch { $parentItem = $null }
        if ($null -ne $parentItem -and (($parentItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
            throw "Refusing to install under reparse-point directory $parentDir"
        }
    }
    if ($DryRun) {
        Write-Log INFO 'remote' 'plan' "Download $tag $asset, verify SHA-256 + attestation, install into $destDir"
        return
    }
    $base = "https://github.com/$repo/releases/download/$tag"
    $manifest = Invoke-RestMethod -Uri "$base/release-manifest.json"
    $entry = $manifest.artifacts | Where-Object { $_.artifact -ceq $asset } | Select-Object -First 1
    if (-not $entry) { throw "No $asset entry in release-manifest.json for $tag" }
    # Cryptographic attestation check for one downloaded/installed file.
    function Test-RemoteAttestation {
        param([string]$TargetFile)
        # Attestation (fail closed): cryptographic verification via
        # `gh attestation verify` (gh >= 2.62; the base module installs a
        # current gh first). No unsigned-payload fallback: matching fields in
        # an unverified bundle is not verification, so a missing or too-old
        # gh aborts the module instead of installing.
        $ghAttestation = $false
        if (Get-Command gh -ErrorAction SilentlyContinue) {
            try {
                gh attestation verify --help 2>$null | Out-Null
                $ghAttestation = ($LASTEXITCODE -eq 0)
            } catch { $ghAttestation = $false }
        }
        if (-not $ghAttestation) { throw "gh with attestation support (>= 2.62) is required to verify $asset; install aborted" }
        # gh attestation verify needs API auth; pass the token via the
        # environment (never argv/logs).
        $attToken = Get-GitHubToken
        if (-not $attToken) { throw "No GitHub token available for gh attestation verify (set GITHUB_TOKEN or gh auth login); install aborted" }
        $savedGhToken = $env:GH_TOKEN
        try {
            $env:GH_TOKEN = $attToken
            gh attestation verify $TargetFile --repo $repo --signer-workflow "$repo/.github/workflows/remote-release.yml" 2>&1 | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "gh attestation verify rejected $asset" }
        } finally { $env:GH_TOKEN = $savedGhToken }
    }
    # Idempotent fast path: skip only when the installed bytes hash to the
    # manifest SHA-256 (never trust a self-reported version string).
    if (Test-Path -LiteralPath $dest) {
        $existingHash = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($existingHash -ceq $entry.sha256) {
            Test-RemoteAttestation -TargetFile $dest
            Write-Log INFO "remote" "already_installed" "setup-ai-remote $version already installed (SHA-256 matches manifest; attestation verified)" 0 "path=$dest"
            Add-UserPathDirectory -Directory $destDir
            if (($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') }) -notcontains $destDir) { $env:Path = "$destDir;$env:Path" }
            return
        }
    }
    # Unique temp directory (never a predictable shared-TEMP path a
    # pre-existing file/reparse point could squat); local filename is the
    # expected literal, never wire-provided data.
    $tmpDir = Join-Path $env:TEMP ("setup-ai-remote-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmpDir | Out-Null
    $tmp = Join-Path $tmpDir $asset
    Invoke-WebRequest -Uri "$base/$asset" -OutFile $tmp
    $hash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -cne $entry.sha256) { throw "setup-ai-remote SHA-256 mismatch (expected $($entry.sha256), got $hash)" }
    Test-RemoteAttestation -TargetFile $tmp
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    Copy-Item -LiteralPath $tmp -Destination $dest -Force
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    # Persist to the User PATH (same helper as agy): a session-only PATH entry
    # would leave `setup-ai-remote` unresolvable in every new terminal.
    Add-UserPathDirectory -Directory $destDir
    if (($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') }) -notcontains $destDir) { $env:Path = "$destDir;$env:Path" }
    $verified = (& $dest version | Out-String).Trim()
    if ($verified -cne "remote $version+$($manifest.commit)") {
        throw "Installed binary version stamp mismatch (expected remote $version+$($manifest.commit), got $verified)"
    }
    Write-Log INFO "remote" "installed" "setup-ai-remote $version installed and verified" 0 "path=$dest"
}

# Legacy task cleanup is uninstall-only; retain its receipt checks, never its installer.
$RotatorTaskMarkerPrefix = "setup-ai-rotator-task-v1"

function Get-RotatorTaskFingerprint {
    param($Task)
    $normalize = {
        param($value)
        if ($null -eq $value -or "$value" -eq "") { return "" }
        if ($value -is [TimeSpan]) { return [System.Xml.XmlConvert]::ToString($value) }
        $text = "$value".Trim()
        if ($text -like "P*") { return $text }
        try { return ([datetime]$text).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") } catch { return $text }
    }
    $actionsPart = @($Task.Actions) | ForEach-Object { @("$($_.Execute)", "$($_.Arguments)", "$($_.WorkingDirectory)") }
    $triggersPart = @($Task.Triggers) | ForEach-Object {
        $rep = $_.Repetition
        # Only logon triggers carry UserId; a time trigger's CIM instance has no such property,
        # and StrictMode throws on a missing one.
        $triggerUser = if ($_.PSObject.Properties['UserId']) { "$($_.UserId)" } else { "" }; if ($triggerUser -notmatch '\\' -and $env:USERDOMAIN) { $triggerUser = "$env:USERDOMAIN\$triggerUser" }
        $repPart = if ($rep) { @((& $normalize $rep.Interval), (& $normalize $rep.Duration), [bool]$rep.StopAtDurationEnd) } else { @('', '', $false) }
        @(
            "$($_.CimClass.CimClassName)", [bool]$_.Enabled, $triggerUser.ToLowerInvariant(),
            (& $normalize $_.StartBoundary), (& $normalize $_.EndBoundary), $repPart
        )
    }
    $principal = $Task.Principal
    $principalUser = "$($principal.UserId)"; if ($principalUser -notmatch '\\' -and $env:USERDOMAIN) { $principalUser = "$env:USERDOMAIN\$principalUser" }
    $principalPart = @($principalUser.ToLowerInvariant(), "$($principal.LogonType)", "$($principal.RunLevel)")
    $settings = $Task.Settings; $idle = $settings.IdleSettings
    $idlePart = @((& $normalize $idle.IdleDuration), [bool]$idle.RestartOnIdle, [bool]$idle.StopOnIdleEnd, (& $normalize $idle.WaitTimeout))
    # Get-ScheduledTask exposes the inverse names on its CIM readback object; the fake
    # uses the constructor names, so normalize both to the same semantic values.
    $allowStartOnBattery = if ($settings.PSObject.Properties['DisallowStartIfOnBatteries']) {
        -not [bool]$settings.DisallowStartIfOnBatteries
    } elseif ($settings.PSObject.Properties['AllowStartIfOnBatteries']) {
        [bool]$settings.AllowStartIfOnBatteries
    } else { $false }
    $dontStopOnBattery = if ($settings.PSObject.Properties['StopIfGoingOnBatteries']) {
        -not [bool]$settings.StopIfGoingOnBatteries
    } elseif ($settings.PSObject.Properties['DontStopIfGoingOnBatteries']) {
        [bool]$settings.DontStopIfGoingOnBatteries
    } else { $false }
    $settingsPart = @(
        [bool]$settings.Enabled, "$($settings.MultipleInstances)", (& $normalize $settings.ExecutionTimeLimit),
        $allowStartOnBattery, $dontStopOnBattery,
        [bool]$settings.Hidden, $settings.Priority, [bool]$settings.WakeToRun, $idlePart
    )
    # JSON-encoded as one array-of-arrays -- including task name/path -- rather than
    # delimiter-joined text, so a "|" or ";" inside a user-controlled value can never be
    # mistaken for a field boundary.
    $canonical = (@("$($Task.TaskName)", "$($Task.TaskPath)", $actionsPart, $triggersPart, $principalPart, $settingsPart) | ConvertTo-Json -Depth 6 -Compress)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($canonical)
        return [System.BitConverter]::ToString($sha256.ComputeHash($bytes)).Replace("-", "").Substring(0, 16).ToLowerInvariant()
    } finally {
        $sha256.Dispose()
    }
}

# Only "no such task" (the CIM query's not-found error id, as Windows reports it, or HRESULT
# 0x80070002) means absent; any other query failure is rethrown, so ownership decisions never
# run on an unreadable scheduler.

function Get-RotatorTask {
    try { Get-ScheduledTask -TaskName "tuxevil-rotator" -ErrorAction Stop }
    catch {
        if ($_.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound_TaskName,*' -and $_.Exception.HResult -ne -2147024894) { throw }
    }
}

# Read back the marker and fingerprint embedded in a scheduled task's description. Returns
# $null when the receipt is missing or malformed; callers treat that the same as "not ours"
# and leave the task untouched rather than guess at ownership.

function Get-RotatorTaskReceipt {
    param($Task)
    if (-not $Task -or -not $Task.PSObject.Properties['Description'] -or -not $Task.Description) { return $null }
    if ($Task.Description -notmatch '\[(?<marker>[\w.-]+):fp=(?<fp>[0-9a-f]{16})\]\s*$') { return $null }
    return [pscustomobject]@{ Marker = $Matches.marker; Fingerprint = $Matches.fp }
}

# Installer-owned means: this installer's marker family, and a receipt that still matches the task.

function Test-RotatorTaskOwned {
    param($Task)
    $receipt = Get-RotatorTaskReceipt -Task $Task
    return [bool]($receipt -and $receipt.Marker -like "$RotatorTaskMarkerPrefix-*" -and $receipt.Fingerprint -eq (Get-RotatorTaskFingerprint -Task $Task))
}

# Roll back a task this run registered moments ago. Fails closed: the current task is
# re-queried and its receipt must still carry both this attempt's marker and expected fingerprint.

function Remove-LegacyRotatorTask {
    $task = Get-RotatorTask
    if (-not $task -or -not (Test-RotatorTaskOwned -Task $task)) { return $false }
    Unregister-ScheduledTask -TaskName "tuxevil-rotator" -Confirm:$false -ErrorAction Stop
    return $true
}

function Test-DirectoryContentEqual {
    param([string]$Left, [string]$Right)
    $leftRoot = [IO.Path]::GetFullPath($Left).TrimEnd([char[]]@('\','/'))
    $rightRoot = [IO.Path]::GetFullPath($Right).TrimEnd([char[]]@('\','/'))
    $leftDirs = @(Get-ChildItem -LiteralPath $leftRoot -Recurse -Directory -Force | ForEach-Object { $_.FullName.Substring($leftRoot.Length + 1) } | Sort-Object)
    $rightDirs = @(Get-ChildItem -LiteralPath $rightRoot -Recurse -Directory -Force | ForEach-Object { $_.FullName.Substring($rightRoot.Length + 1) } | Sort-Object)
    if (@(Compare-Object $leftDirs $rightDirs).Count -gt 0) { return $false }
    # The top-level setup-ai ownership marker is not upstream content (diff -x .setup-ai-owned in Bash).
    $leftFiles = @(Get-ChildItem -LiteralPath $leftRoot -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($leftRoot.Length + 1) } | Where-Object { $_ -ne '.setup-ai-owned' } | Sort-Object)
    $rightFiles = @(Get-ChildItem -LiteralPath $rightRoot -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($rightRoot.Length + 1) } | Where-Object { $_ -ne '.setup-ai-owned' } | Sort-Object)
    if (@(Compare-Object $leftFiles $rightFiles).Count -gt 0) { return $false }
    foreach ($file in $leftFiles) {
        if ((Get-FileHash -LiteralPath (Join-Path $leftRoot $file)).Hash -ne (Get-FileHash -LiteralPath (Join-Path $rightRoot $file)).Hash) { return $false }
    }
    return $true
}

function Install-ExtrasSkill {
    param([string]$Source, [string]$Skill, [string]$Agent)
    $stageHome = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-extras-" + [guid]::NewGuid().ToString('N'))
    $staged = Join-Path $stageHome ".agents\\skills\\$Skill"
    $canonical = Join-Path $HOME '.agents\\skills'
    $target = Join-Path $canonical $Skill
    $oldHome = $env:HOME; $oldProfile = $env:USERPROFILE
    try {
        New-Item -ItemType Directory -Force -Path $stageHome | Out-Null
        $env:HOME = $stageHome; $env:USERPROFILE = $stageHome
        try {
            Push-Location -LiteralPath $stageHome
            try { Invoke-Step -Phase 'extras' -Action { npx --yes $SkillsCliSpec add $Source --skill $Skill --global --agent $Agent --copy --yes } }
            finally { Pop-Location }
        } finally { $env:HOME = $oldHome; $env:USERPROFILE = $oldProfile }
        if (-not (Test-Path -LiteralPath (Join-Path $staged 'SKILL.md') -PathType Leaf)) { throw "Staged $Skill has no SKILL.md ($staged)" }
        if (Test-Path -LiteralPath $canonical) {
            $rootItem = Get-Item -Force -LiteralPath $canonical
            if ($rootItem.LinkType -or -not $rootItem.PSIsContainer) { throw "Preserving unverified canonical skills root ($canonical)" }
        }
        New-Item -ItemType Directory -Force -Path $canonical | Out-Null
        if (Test-Path -LiteralPath $target) {
            $item = Get-Item -Force -LiteralPath $target
            if ($item.LinkType -or -not $item.PSIsContainer -or -not (Test-DirectoryContentEqual $staged $target)) { Write-Log WARN 'extras' 'skill_conflict_preserved' "Preserving existing conflicting skill; skipping this skill and its links ($target)"; $script:ExtrasSkillPreserved = $true; return }
            return
        }
        Invoke-Step -Phase 'extras' -Action { Copy-Item -LiteralPath $staged -Destination $target -Recurse }
        if (-not (Test-Path -LiteralPath (Join-Path $target 'SKILL.md') -PathType Leaf) -or -not (Test-DirectoryContentEqual $staged $target)) { throw "Copied skill differs from staged source ($target)" }
    } finally {
        $env:HOME = $oldHome; $env:USERPROFILE = $oldProfile
        if (Test-Path -LiteralPath $stageHome) { Remove-Item -LiteralPath $stageHome -Recurse -Force -ErrorAction Stop }
    }
}

function Link-ExtrasSkill {
    param([string]$Skill)
    $canonical = Join-Path $HOME ".agents\\skills\\$Skill"
    if (-not (Test-Path -LiteralPath (Join-Path $canonical 'SKILL.md') -PathType Leaf)) {
        throw "Canonical skill is missing ($canonical)"
    }
    $roots = @(
        (Join-Path $HOME '.claude\\skills'), (Join-Path $HOME '.codex\\skills'),
        (Join-Path $HOME '.config\\opencode\\skills'), (Join-Path $HOME '.gemini\\skills'),
        (Join-Path $HOME '.gemini\\antigravity-cli\\skills')
    )
    foreach ($root in $roots) {
        $target = Join-Path $root $Skill
        if (Test-Path -LiteralPath $target) {
            $item = Get-Item -Force -LiteralPath $target
            if ($item.LinkType) {
                #NOTE: Resolve-Path keeps a junction's own path on Windows, so compare the target the link stores.
                try {
                    $linkTarget = @($item.Target) | ForEach-Object { $_.TrimEnd('\') }
                    $canonicalTarget = (Resolve-Path -LiteralPath $canonical -ErrorAction Stop).Path.TrimEnd('\')
                } catch {
                    throw "Could not resolve existing skill link ($target)"
                }
                if ($linkTarget -notcontains $canonicalTarget) { Write-Log WARN 'extras' 'skill_link_conflict_preserved' "Preserving existing conflicting skill link; skipping this harness root ($target)"; continue }
            } elseif (-not $item.PSIsContainer -or -not (Test-DirectoryContentEqual $canonical $target)) {
                Write-Log WARN 'extras' 'skill_link_conflict_preserved' "Preserving existing conflicting skill copy; skipping this harness root ($target)"; continue
            }
        } else {
            New-Item -ItemType Directory -Force -Path $root | Out-Null
            Invoke-Step -Phase 'extras' -Action { New-Item -ItemType Junction -Path $target -Target $canonical | Out-Null }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $target 'SKILL.md') -PathType Leaf)) { throw "Skill is not reachable from harness root ($target)" }
    }
}

# Ownership markers hold exactly one line, byte-identical to the Bash marker.
function Test-ExtrasMarker {
    param([string]$Marker, [string]$Expected)
    $item = Get-Item -Force -LiteralPath $Marker -ErrorAction SilentlyContinue
    return [bool]($item -and -not $item.LinkType -and -not $item.PSIsContainer -and [IO.File]::ReadAllText($Marker) -ceq "$Expected`n")
}

# A global package is verified only as a real directory whose package.json names it exactly.
# With -ExpectedVersion the installed version must equal the SEC-05 pin too.
function Test-ExtrasNpmPackage {
    param([string]$Package, [string]$PackageDir, [string]$ExpectedVersion = '')
    if ($Package.StartsWith('@')) {
        $scope = Get-Item -Force -LiteralPath (Split-Path -Parent $PackageDir) -ErrorAction SilentlyContinue
        if (-not $scope -or $scope.LinkType -or -not $scope.PSIsContainer) { return $false }
    }
    $item = Get-Item -Force -LiteralPath $PackageDir -ErrorAction SilentlyContinue
    $packageJson = Join-Path $PackageDir 'package.json'
    $packageJsonItem = Get-Item -Force -LiteralPath $packageJson -ErrorAction SilentlyContinue
    if (-not $item -or $item.LinkType -or -not $item.PSIsContainer -or
        -not $packageJsonItem -or $packageJsonItem.LinkType -or
        ($packageJsonItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $false }
    try {
        $parsed = Get-Content -Raw -LiteralPath $packageJson | ConvertFrom-Json
        if ($parsed.name -cne $Package) { return $false }
        return (-not $ExpectedVersion -or $parsed.version -ceq $ExpectedVersion)
    } catch { return $false }
}

# Only a package this run installed gets the ownership marker; an existing one is verified and left unowned.
# SEC-05: -ExpectedVersion is the pin; an existing install at another version fails closed.
function Install-ExtrasGlobalPackage {
    param([string]$Package, [string]$ExpectedVersion)
    $npmRoot = (npm root -g | Out-String).Trim()
    $packageDir = Join-Path $npmRoot ($Package.Replace('/', [IO.Path]::DirectorySeparatorChar))
    $marker = Join-Path $packageDir '.setup-ai-owned'
    $expected = "setup-ai extras npm-global $Package"
    if (Get-Item -Force -LiteralPath $packageDir -ErrorAction SilentlyContinue) {
        if (-not (Test-ExtrasNpmPackage -Package $Package -PackageDir $packageDir -ExpectedVersion $ExpectedVersion)) { throw "Preserving an existing global package whose identity or pinned version could not be verified ($packageDir; expected $ExpectedVersion)" }
        Write-Log INFO 'extras' 'package_preserved' 'Existing global package verified and left in place' 0 "path=$packageDir"
        return
    }
    Invoke-Step -Phase 'extras' -Action { npm install -g "$Package@$ExpectedVersion" }
    if (-not (Test-ExtrasNpmPackage -Package $Package -PackageDir $packageDir -ExpectedVersion $ExpectedVersion)) { throw "Installed global package identity or pinned version could not be verified ($packageDir; expected $ExpectedVersion)" }
    [IO.File]::WriteAllText($marker, "$expected`n")
    if (-not (Test-ExtrasMarker -Marker $marker -Expected $expected)) { throw "Global package ownership marker could not be verified ($marker)" }
    Write-Log INFO 'extras' 'package_verified' 'Global package installed and marked as setup-ai-owned' 0 "path=$packageDir"
}

function Install-CliAnything {
    $repo = Join-Path ([IO.Path]::GetTempPath()) ("setup-ai-cli-anything-" + [guid]::NewGuid().ToString('N'))
    $source = Join-Path $repo '.pi-extension\cli-anything'
    $target = Join-Path $PiExtDir 'cli-anything'
    $marker = Join-Path $target '.setup-ai-owned'
    $expected = "setup-ai extras CLI-Anything $CliAnythingRef"
    try {
        Invoke-Step -Phase 'extras' -Action { git init -q $repo }
        Invoke-Step -Phase 'extras' -Action { git -C $repo fetch --depth 1 https://github.com/HKUDS/CLI-Anything.git $CliAnythingRef }
        Invoke-Step -Phase 'extras' -Action { git -C $repo checkout -q --detach FETCH_HEAD }
        $head = (git -C $repo rev-parse HEAD | Out-String).Trim()
        if ($head -cne $CliAnythingRef) { throw "CLI-Anything checkout does not match the pin ($head)" }
        if (-not (Test-Path -LiteralPath $source -PathType Container)) { throw "Pinned Pi extension assets are missing ($source)" }
        $existing = Get-Item -Force -LiteralPath $target -ErrorAction SilentlyContinue
        if ($existing) {
            $preserved = $true
            if ($existing.LinkType -or -not $existing.PSIsContainer) { $preserved = $false }
            foreach ($resource in @('index.ts','HARNESS.md','commands','guides','templates','scripts')) {
                $sourcePath = Join-Path $source $resource
                $targetPath = Join-Path $target $resource
                $sourceExists = Test-Path -LiteralPath $sourcePath
                $targetExists = Test-Path -LiteralPath $targetPath
                if ($sourceExists -ne $targetExists) {
                    $preserved = $false
                    continue
                }
                if (-not $sourceExists) { continue }
                $sourceItem = Get-Item -Force -LiteralPath $sourcePath
                $targetItem = Get-Item -Force -LiteralPath $targetPath
                if ($sourceItem.PSIsContainer -ne $targetItem.PSIsContainer -or
                    ($sourceItem.PSIsContainer -and -not (Test-DirectoryContentEqual $sourcePath $targetPath)) -or
                    (-not $sourceItem.PSIsContainer -and (Get-FileHash -LiteralPath $sourcePath).Hash -cne (Get-FileHash -LiteralPath $targetPath).Hash)) {
                    $preserved = $false
                }
            }
            if (-not $preserved) { throw "Preserving an unverified CLI-Anything directory ($target)" }
            Write-Log INFO 'extras' 'cli_anything_preserved' 'CLI-Anything already matches the pin' 0 "path=$target"
            return
        }
        New-Item -ItemType Directory -Force -Path $PiExtDir | Out-Null
        Invoke-Step -Phase 'extras' -Action { Copy-Item -LiteralPath $source -Destination $target -Recurse }
        if (-not (Test-DirectoryContentEqual $source $target)) { throw "Copied Pi extension differs from the pinned source ($target)" }
        [IO.File]::WriteAllText($marker, "$expected`n")
        if (-not (Test-ExtrasMarker -Marker $marker -Expected $expected)) { throw "CLI-Anything ownership marker could not be verified ($marker)" }
        Write-Log INFO 'extras' 'cli_anything_installed' 'CLI-Anything Pi extension installed at the pin' 0 "path=$target;ref=$CliAnythingRef"
    } finally {
        if (Test-Path -LiteralPath $repo) { Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction Stop }
    }
}

function Mod-Extras {
    Write-Log INFO 'extras' 'start' 'Optional shared skills and tools'
    $tools = if ($ExtrasOnly) { @('npx') } else { @('npx', 'npm', 'git') }
    foreach ($tool in $tools) {
        if (-not (Test-Cmd $tool)) { throw "$tool not found; extras cannot be installed" }
    }
    foreach ($entry in ($SkillRegistry | Where-Object { $_.Module -eq 'extras' -and (-not $ExtrasOnly -or $ExtrasOnly -ccontains $_.Id) })) {
        foreach ($skill in $entry.Skills) {
            # Flag, not return value: Invoke-Step output flows through this
            # function's pipeline, so a numeric sentinel would false-positive.
            $script:ExtrasSkillPreserved = $false
            foreach ($agent in $entry.Agents) { Install-ExtrasSkill -Source $entry.Source -Skill $skill -Agent $agent | Out-Null }
            $preserved = $script:ExtrasSkillPreserved
            if ($preserved) {
                Write-Log WARN 'extras' 'skill_link_skipped' "Skipping links for preserved conflicting skill ($skill)"
            } else {
                Link-ExtrasSkill -Skill $skill
            }
        }
    }
    # -Extras narrows the module to the chosen registry entries.
    if ($ExtrasOnly) { return }
    # SEC-05: pinned npx tools with fail-closed version readbacks. Both CLIs
    # answer --version with their npm package version (impeccable shim prints
    # pkg.version; hyperframes root --version prints the package version).
    Invoke-Step -Phase 'extras' -Action { npx --yes "impeccable@$ImpeccableVersion" install -y "--providers=claude,codex,opencode,gemini,antigravity,pi" --scope=global --no-hooks }
    if (-not $DryRun) {
        Invoke-Step -Phase 'extras' -Verify -Action { $script:SetupAiImpeccableReadback = (& npx --yes "impeccable@$ImpeccableVersion" --version | Out-String).Trim() }
        $impeccableMatch = [regex]::Match($script:SetupAiImpeccableReadback, '\d+\.\d+\.\d+')
        $impeccableActual = if ($impeccableMatch.Success) { $impeccableMatch.Value } else { '' }
        if ($impeccableActual -cne $ImpeccableVersion) {
            Write-Log ERROR 'extras' 'version_mismatch' 'Impeccable version readback does not match the pin' 1
            throw "Impeccable version readback '$script:SetupAiImpeccableReadback' does not match the pin '$ImpeccableVersion'"
        }
    }
    # Redirected stdin, like </dev/null in Bash: the update never waits on a prompt.
    Invoke-Step -Phase 'extras' -Action { '' | npx --yes "hyperframes@$HyperframesVersion" skills update }
    if (-not $DryRun) {
        Invoke-Step -Phase 'extras' -Verify -Action { $script:SetupAiHyperframesReadback = (& npx --yes "hyperframes@$HyperframesVersion" --version | Out-String).Trim() }
        $hyperframesMatch = [regex]::Match($script:SetupAiHyperframesReadback, '\d+\.\d+\.\d+')
        $hyperframesActual = if ($hyperframesMatch.Success) { $hyperframesMatch.Value } else { '' }
        if ($hyperframesActual -cne $HyperframesVersion) {
            Write-Log ERROR 'extras' 'version_mismatch' 'HyperFrames version readback does not match the pin' 1
            throw "HyperFrames version readback '$script:SetupAiHyperframesReadback' does not match the pin '$HyperframesVersion'"
        }
    }
    Install-ExtrasGlobalPackage -Package 'typescript-express-starter' -ExpectedVersion $TypescriptExpressStarterVersion
    Install-ExtrasGlobalPackage -Package '@alibaba-group/open-code-review' -ExpectedVersion $OpenCodeReviewVersion
    Install-CliAnything
}

function Mod-Cliproxyapi {
    $phase = 'cliproxyapi'
    Write-Log INFO $phase 'start' 'CLIProxyAPI + CPA Usage Keeper'
    # Three modes: local starts the stack below, remote only points the Pi provider at an
    # existing instance (another machine's stack, see cliproxy-stack docs/remote-clients.md),
    # disabled leaves the machine untouched.
    $mode = if ($env:CLIPROXYAPI_MODE) { $env:CLIPROXYAPI_MODE } else { 'local' }
    switch ($mode) {
        'disabled' {
            Write-Log INFO $phase 'module_disabled' 'CLIPROXYAPI_MODE=disabled; nothing was configured or started'
            return
        }
        'remote' {
            $baseUrl = $env:CLIPROXYAPI_BASE_URL
            $clientFile = Join-Path $PiAgentDir 'cliproxyapi.json'
            if (-not $baseUrl) {
                Write-Log ERROR $phase 'remote_url_missing' 'CLIPROXYAPI_MODE=remote needs CLIPROXYAPI_BASE_URL (for example http://100.95.65.95:8317)' 1
                throw 'CLIPROXYAPI_MODE=remote needs CLIPROXYAPI_BASE_URL'
            }
            $uri = $null
            if (-not [uri]::TryCreate($baseUrl, [System.UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -notin @('http', 'https')) {
                Write-Log ERROR $phase 'remote_url_invalid' 'CLIPROXYAPI_BASE_URL must be an absolute http or https URL' 1
                throw 'CLIPROXYAPI_BASE_URL must be an absolute http or https URL'
            }
            # SEC-08: plain http carries the apiKey in cleartext; allow only validated loopback/private/CGNAT IPs or exact localhost/::1.
            if ($uri.Scheme -eq 'http') {
                $h = $uri.Host.ToLowerInvariant().Trim('[', ']')
                $isPrivate = $false
                if ($h -eq 'localhost' -or $h -eq '::1') { $isPrivate = $true }
                elseif ($h -match '^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})$') {
                    $o = @($Matches[1], $Matches[2], $Matches[3], $Matches[4] | ForEach-Object { [int]$_ })
                    if ($o[0] -le 255 -and $o[1] -le 255 -and $o[2] -le 255 -and $o[3] -le 255) {
                        $isPrivate = ($o[0] -eq 127 -or $o[0] -eq 10 -or ($o[0] -eq 192 -and $o[1] -eq 168) -or ($o[0] -eq 172 -and $o[1] -ge 16 -and $o[1] -le 31) -or ($o[0] -eq 100 -and $o[1] -ge 64 -and $o[1] -le 127))
                    }
                }
                if (-not $isPrivate) {
                    Write-Log ERROR $phase 'remote_url_insecure_http' 'CLIPROXYAPI_BASE_URL uses plain http to a non-private host; use https or a loopback/private/tailnet address' 1
                    throw 'CLIPROXYAPI_BASE_URL uses plain http to a non-private host; use https or a loopback/private/tailnet address'
                }
            }
            if ($uri.UserInfo -or $uri.Query -or $uri.Fragment) {
                Write-Log ERROR $phase 'remote_url_invalid' 'CLIPROXYAPI_BASE_URL must not embed credentials, a query or a fragment' 1
                throw 'CLIPROXYAPI_BASE_URL must not embed credentials, a query or a fragment'
            }
            # Normalized: scheme://host:port plus a path without its final slash.
            $baseUrl = $uri.GetLeftPart([System.UriPartial]::Authority) + $uri.AbsolutePath.TrimEnd('/')
            if ($DryRun) {
                Write-Log INFO $phase 'dry_run_plan' "Would set baseUrl=$baseUrl in $clientFile; no Docker and no local stack"
                return
            }
            # The client key stays where it is: this only rewrites baseUrl, never the apiKey.
            if (-not (Test-Path -LiteralPath $clientFile -PathType Leaf)) {
                Write-Log WARN $phase 'client_config_missing' "No $clientFile; the Pi provider is not configured and nothing was installed"
                $script:PostInstallActions += "cliproxyapi: create $clientFile as {`"baseUrl`": `"$baseUrl`", `"apiKey`": `"<client key from the server's access.api-keys>`"} (no local stack was started)"
                return
            }
            try {
                # Follow a linked configuration so the link survives; write next to the real file.
                $target = $clientFile
                $item = Get-Item -LiteralPath $clientFile -Force
                if ($item.LinkTarget -and $item.PSObject.Methods['ResolveLinkTarget']) {
                    $target = $item.ResolveLinkTarget($true).FullName
                }
                $originalHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
                $raw = Get-Content -LiteralPath $target -Raw
                try { $config = $raw | ConvertFrom-Json } catch { throw 'the file is not valid JSON' }
                if ($null -eq $config -or $config -is [array] -or $config -isnot [pscustomobject]) { throw 'the file must contain a JSON object' }
                # Decode every key token as JSON does, so an escaped spelling ("\u0062aseUrl") counts
                # as the same key. Nested keys are counted too: rejecting is the safe direction here.
                $keyTokens = [regex]::Matches($raw, '"((?:[^"\\]|\\.)*)"\s*:') | ForEach-Object {
                    try { '"' + $_.Groups[1].Value + '"' | ConvertFrom-Json } catch { $_.Groups[1].Value }
                }
                foreach ($key in 'baseUrl', 'apiKey') {
                    # ConvertFrom-Json silently keeps the last duplicate; fail closed instead.
                    if (@($keyTokens | Where-Object { $_ -eq $key }).Count -gt 1) { throw "duplicate or ambiguous `"$key`" property" }
                }
                if ($config.apiKey -isnot [string] -or [string]::IsNullOrWhiteSpace($config.apiKey)) { throw 'apiKey must be a non-empty string' }
                if (-not $config.PSObject.Properties['baseUrl']) { throw 'baseUrl is missing' }
                if ($config.baseUrl -isnot [string]) { throw 'baseUrl must be a string' }
                $targetItem = Get-Item -LiteralPath $target -Force
                if ($targetItem.IsReadOnly) { throw 'the file is read-only' }
                $config.baseUrl = $baseUrl
                $json = $config | ConvertTo-Json -Depth 100
                $temp = Join-Path (Split-Path -Parent $target) ('.' + (Split-Path -Leaf $target) + '.' + [guid]::NewGuid().ToString('N') + '.tmp')
                try {
                    # Empty file first, then the original ACL or mode, then the content: the key is
                    # never written into a file with the default permissions.
                    New-Item -ItemType File -Path $temp | Out-Null
                    if ($env:OS -eq 'Windows_NT') {
                        Set-Acl -LiteralPath $temp -AclObject (Get-Acl -LiteralPath $target)
                    } elseif ($PSVersionTable.PSVersion.Major -ge 6) {
                        [System.IO.File]::SetUnixFileMode($temp, [System.IO.File]::GetUnixFileMode($target))
                    }
                    [System.IO.File]::WriteAllText($temp, $json + "`n", (New-Object System.Text.UTF8Encoding($false)))
                    # Compare-and-swap: another writer must not be silently overwritten.
                    if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $originalHash) {
                        throw 'the file changed while it was being updated'
                    }
                    Move-Item -LiteralPath $temp -Destination $target -Force
                } finally {
                    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
                }
            } catch {
                Write-Log ERROR $phase 'client_config_invalid' "Could not update $clientFile; it keeps its previous content: $($_.Exception.Message)" 1
                throw
            }
            Write-Log INFO $phase 'client_configured' 'Pi provider points at the remote CLIProxyAPI' 0 "base_url=$baseUrl;file=$clientFile"
            # Metadata-only reachability probe; the model catalog needs the key and stays manual.
            if (Test-Cmd curl) {
                try {
                    Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 -Uri "$baseUrl/healthz" | Out-Null
                    Write-Log INFO $phase 'remote_reachable' 'Remote CLIProxyAPI answered /healthz' 0 "base_url=$baseUrl"
                } catch {
                    Write-Log WARN $phase 'remote_unreachable' 'Remote CLIProxyAPI did not answer /healthz; the configuration was still written'
                }
            }
            $script:PostInstallActions += "cliproxyapi: verify the catalog with curl -fsS -H 'Authorization: Bearer <client key>' '$baseUrl/v1/models?client_version=pi' (metadata only, no inference)"
            return
        }
        'local' { }
        default {
            Write-Log ERROR $phase 'mode_invalid' 'CLIPROXYAPI_MODE must be local, remote or disabled' 1 "value=$mode"
            throw 'CLIPROXYAPI_MODE must be local, remote or disabled'
        }
    }
    # Never read another person's stack by default: templates are seeded into a user-owned directory.
    $composeDir = if ($env:CLIPROXYAPI_DIR) { $env:CLIPROXYAPI_DIR } else { Join-Path $HOME '.config\setup-ai\cliproxyapi' }
    $composeFile = Join-Path $composeDir 'docker-compose.yml'
    # local = config.yaml + keeper.env files; gitstore = .env pointing at the user's private Git repo.
    # An existing directory that only has .env (for example a cliproxy-stack checkout) is gitstore.
    $storage = $env:CLIPROXYAPI_STORAGE
    if (-not $storage) {
        $storage = if ((Test-Path -LiteralPath (Join-Path $composeDir '.env') -PathType Leaf) -and -not (Test-Path -LiteralPath (Join-Path $composeDir 'config.yaml') -PathType Leaf)) { 'gitstore' } else { 'local' }
    }
    switch ($storage) {
        'local' { $templates = @('docker-compose.yml', 'config.example.yaml', 'keeper.env.example'); $targets = @('docker-compose.yml', 'config.yaml', 'keeper.env') }
        'gitstore' { $templates = @('docker-compose.yml', '.env.example'); $targets = @('docker-compose.yml', '.env') }
        default {
            Write-Log ERROR $phase 'storage_invalid' 'CLIPROXYAPI_STORAGE must be local or gitstore' 1 "value=$storage"
            throw 'CLIPROXYAPI_STORAGE must be local or gitstore'
        }
    }
    $configFiles = @($targets | Where-Object { $_ -ne 'docker-compose.yml' } | ForEach-Object { Join-Path $composeDir $_ })

    # Seed only what is missing; existing files are never overwritten. Seeded files keep example
    # placeholders, so nothing starts until the user replaces them.
    $seeded = $false
    for ($i = 0; $i -lt $targets.Count; $i++) {
        $target = Join-Path $composeDir $targets[$i]
        if (-not (Test-Path -LiteralPath $target)) {
            $source = Join-Path $ScriptDir "templates\cliproxyapi\$storage\$($templates[$i])"
            $isCredentialFile = $targets[$i] -ne 'docker-compose.yml'
            Invoke-Step -Phase $phase -Action {
                New-Item -ItemType Directory -Path $composeDir -Force | Out-Null
                Copy-Item -LiteralPath $source -Destination $target
            }
            # Mirrors Bash chmod 600: drop inherited ACLs so only the current user can read credential files.
            if ($isCredentialFile) {
                if (Test-Cmd icacls) {
                    Invoke-Step -Phase $phase -Action { icacls $target /inheritance:r /grant:r "${env:USERNAME}:(R,W)" }
                } else {
                    Write-Log WARN $phase 'permissions_unrestricted' 'icacls is unavailable; the credential file keeps inherited permissions' 0 "path=$target"
                }
            }
            $seeded = $true
        }
    }
    # Seeding skips anything that exists, so a directory here would otherwise reach Compose.
    foreach ($name in $targets) {
        $path = Join-Path $composeDir $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            Write-Log ERROR $phase 'config_not_file' "$name must be a regular file; nothing was started" 1 "path=$path"
            throw "$name must be a regular file"
        }
    }
    if ($seeded) {
        Write-Log WARN $phase 'configuration_seeded' "Example $storage templates were copied; setup-ai does not create credentials" 0 "directory=$composeDir"
        $script:PostInstallActions += "cliproxyapi: replace every REPLACE_WITH value in $($configFiles -join ', '), then rerun setup-ai -Only cliproxyapi (default layout is local files; set CLIPROXYAPI_STORAGE=gitstore to keep settings and accounts in your own private Git repo instead)"
        return
    }
    if (-not (Test-Cmd docker)) {
        Write-Log WARN $phase 'docker_missing' 'Docker is required for CLIProxyAPI + CPA Usage Keeper; nothing was started'
        $script:PostInstallActions += "cliproxyapi: install Docker Desktop/Engine, configure $($configFiles -join ', '), then rerun setup-ai -Only cliproxyapi"
        return
    }
    if (-not (Invoke-Step -Phase $phase -Optional -Verify -Action { docker compose version })) {
        Write-Log WARN $phase 'compose_missing' 'Docker Compose v2 is required for CLIProxyAPI + CPA Usage Keeper; nothing was started'
        $script:PostInstallActions += "cliproxyapi: install Docker Compose v2, configure $($configFiles -join ', '), then rerun setup-ai -Only cliproxyapi"
        return
    }
    $gateFiles = @('config.yaml', 'keeper.env', '.env') | ForEach-Object {
        $candidate = Join-Path $composeDir $_
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { (Resolve-Path -LiteralPath $candidate).Path }
    }
    if (Select-String -LiteralPath $gateFiles -Pattern 'REPLACE_WITH|replace-with|YOUR_USER|^(LOGIN_PASSWORD|KEEPER_LOGIN_PASSWORD|CPA_MANAGEMENT_KEY|GITSTORE_GIT_TOKEN)\s*=\s*$' -CaseSensitive -Quiet) {
        Write-Log WARN $phase 'configuration_placeholder' 'CLIProxyAPI and Keeper still contain example credentials; nothing was started' 0 "directory=$composeDir"
        $script:PostInstallActions += "cliproxyapi: replace example values in $($configFiles -join ', '), then rerun setup-ai -Only cliproxyapi"
        return
    }
    Invoke-Step -Phase $phase -Action { docker compose --project-directory $composeDir -f $composeFile config -q }
    $runningServicesFile = [IO.Path]::GetTempFileName()
    try {
        # Compose names the project after the directory, so an upstream CLIProxyAPI checkout
        # shares it. Never let `up -d` recreate containers started from another directory.
        # Normalize only path spellings (duplicate separators, separator kind,
        # trailing separator) on both sides, mirroring compose_path_key in
        # setup-ai.sh; the recorded directory is not re-resolved here.
        $toComposeKey = { param($p) $n = $p -replace '\\', '/'; if ($n.StartsWith('//')) { '//' + (($n.TrimStart('/')) -replace '/+', '/').TrimEnd('/') } else { ($n -replace '/+', '/').TrimEnd('/') } }
        $composeAbs = (Resolve-Path -LiteralPath $composeDir).Path
        $composeKey = & $toComposeKey $composeAbs
        Invoke-Step -Phase $phase -Verify -Action { docker compose --project-directory $composeDir -f $composeFile ps -a -q } -CaptureOutput $runningServicesFile
        $projectIds = @(Get-Content -LiteralPath $runningServicesFile | Where-Object { $_ })
        if ($projectIds.Count -gt 0) {
            Invoke-Step -Phase $phase -Verify -Action { docker inspect --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' @projectIds } -CaptureOutput $runningServicesFile
            $foreignDirs = @(Get-Content -LiteralPath $runningServicesFile | Where-Object { $_ -and ((& $toComposeKey $_) -ne $composeKey) })
            if ($foreignDirs.Count -gt 0) {
                Write-Log ERROR $phase 'project_conflict' 'A Compose project with this name was started from another directory; refusing to recreate its containers' 1 "expected=$composeAbs;found=$($foreignDirs -join ',')"
                throw 'Compose project name is used by containers started from another directory'
            }
        }
        Invoke-Step -Phase $phase -Action { docker compose --project-directory $composeDir -f $composeFile up -d }
        Invoke-Step -Phase $phase -Verify -Action { docker compose --project-directory $composeDir -f $composeFile ps --status running --services } -CaptureOutput $runningServicesFile
        $runningServices = @(Get-Content -LiteralPath $runningServicesFile | Where-Object { $_ })
        if ($runningServices -notcontains 'cli-proxy-api' -or $runningServices -notcontains 'cpa-usage-keeper') {
            Write-Log ERROR $phase 'stack_not_running' 'CLIProxyAPI and CPA Usage Keeper are not both running' 1
            throw 'CLIProxyAPI and CPA Usage Keeper are not both running'
        }
    } finally {
        try {
            Remove-Item -LiteralPath $runningServicesFile -Force -ErrorAction Stop
        } catch {
            Write-Log WARN $phase 'cleanup_failed' "Could not remove the temporary Compose status file: $($_.Exception.Message)" 0 "path=$runningServicesFile"
        }
    }
    Write-Log INFO $phase 'stack_started' 'CLIProxyAPI and CPA Usage Keeper are running' 0 'api=http://127.0.0.1:8317;keeper=http://127.0.0.1:8080'
    @"
  CLIProxyAPI management: http://127.0.0.1:8317/management.html
  CPA Usage Keeper dashboard: http://127.0.0.1:8080
  Add provider accounts in CLIProxyAPI, then refresh Pi's dynamic cliproxyapi catalog.
"@ | Tee-Object -FilePath $HumanLog -Append | Out-Host
}

$ModuleFn = @{
    'base' = ${function:Mod-Base}; 'node' = ${function:Mod-Node}; 'bun' = ${function:Mod-Bun}
    'toon' = ${function:Mod-Toon}; 'lea' = ${function:Mod-Lea}; 'graphify' = ${function:Mod-Graphify}; 'llmlingua' = ${function:Mod-Llmlingua}
    'pi' = ${function:Mod-Pi}; 'ai-memory' = ${function:Mod-AiMemory}; 'skillopt-sleep' = ${function:Mod-SkillOptSleep}; 'pi-packages' = ${function:Mod-PiPackages}; 'go' = ${function:Mod-Go}; 'dotenv' = ${function:Mod-Dotenv}; 'lazyvim' = ${function:Mod-LazyVim}; 'ee' = ${function:Mod-Ee}
    'skills' = ${function:Mod-Skills}
    'pi-workflows' = ${function:Mod-PiWorkflows}; 'herdr' = ${function:Mod-Herdr}; 'claude-code' = ${function:Mod-ClaudeCode}
    'gentle-ai' = ${function:Mod-GentleAi}
    'codex' = ${function:Mod-Codex}; 'antigravity' = ${function:Mod-Antigravity}
    'opencode' = ${function:Mod-Opencode}; 'cockpit' = ${function:Mod-Cockpit}; 'cliproxyapi' = ${function:Mod-Cliproxyapi}; 'remote' = ${function:Mod-Remote}
    'extras' = ${function:Mod-Extras}
}

# ==============================================================================
# CLI / selection
# ==============================================================================

function Show-List {
    Write-Host "AI Dev Suite $ScriptVersion - modules (core = installed by default):`n"
    foreach ($m in $ModuleOrder) {
        $tag = if ($ModuleOptional.ContainsKey($m)) { "optional" } else { "core    " }
        "{0,-10} {1,-14} {2}" -f "[$tag]", $m, $ModuleDesc[$m] | Write-Host
    }
    Write-Host "`nPresets: gentle-ai = $($GentleAiPreset -join ',')"
    Write-Host "Use: -Only csv | -Extras ids | -All | -Verbose | (default = core)"
}

function Show-Help {
    # Print the comment header between <# and #>, not a fixed line count: a growing
    # usage block must never leak the param() block into -Help.
    $lines = @(Get-Content -LiteralPath $ScriptPath)
    $first = [array]::IndexOf($lines, '<#')
    $last = [array]::IndexOf($lines, '#>')
    if ($first -ge 0 -and $last -gt $first) {
        $lines[($first + 1)..($last - 1)] | ForEach-Object { $_ }
    }
    Show-List
}

function Resolve-Selection {
    $requested = @()
    if ($ExtrasSpecified) {
        if ($All) { Write-Log ERROR "selection" "invalid_extras" "-Extras cannot be combined with -All." 2; exit 2 }
        $ids = @($Extras -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        foreach ($id in $ids) {
            if (-not ($SkillRegistry | Where-Object { $_.Module -eq 'extras' -and $_.Id -ceq $id })) {
                Write-Log ERROR "selection" "invalid_extras" "Unknown extras entry: $id" 2; exit 2
            }
        }
        if ($ids.Count -eq 0) { Write-Log ERROR "selection" "invalid_extras" "-Extras requires a non-empty comma-separated entry list." 2; exit 2 }
        $script:ExtrasOnly = $ids
    }
    if ($All) {
        $requested = $ModuleOrder
    } elseif ($OnlySpecified) {
        if ([string]::IsNullOrWhiteSpace($Only)) {
            Write-Log ERROR "selection" "invalid_only" "-Only requires a non-empty comma-separated module list." 2
            exit 2
        }
        foreach ($r in ($Only -split ',')) {
            $r = $r.Trim()
            if (-not $r) { continue }
            if (-not $ModuleDesc.Contains($r)) { Write-Log ERROR "selection" "invalid_only" "Unknown module: $r" 2; exit 2 }
            $requested += $r
        }
        if ($requested.Count -eq 0) {
            Write-Log ERROR "selection" "invalid_only" "-Only requires a non-empty comma-separated module list." 2
            exit 2
        }
        if ($script:ExtrasOnly.Count -gt 0) { $requested += 'extras' }
    } elseif ($script:ExtrasOnly.Count -gt 0) {
        $requested = @('extras')
    } else {
        $requested = $ModuleOrder | Where-Object { -not $ModuleOptional.ContainsKey($_) }
    }
    # Order by ModuleOrder so dependencies run first.
    return $ModuleOrder | Where-Object { $requested -contains $_ }
}

function Assert-EngramMcpConvergence {
    # LC-05: under Pi >=0.99.0 built-in MCP the retired pi-mcp-adapter must
    # be absent (it shadows native MCP); gentle-engram (native memory) must
    # be registered exactly once; an existing mcp.json must stay readable
    # with its servers preserved. Server names only — never secrets.
    $settings = Join-Path $PiAgentDir "settings.json"
    try {
        $parsed = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($settings))
    } catch {
        throw "gate: could not parse pi settings for Engram/MCP convergence ($settings): $($_.Exception.Message)"
    }
    $packages = if ($null -ne $parsed -and $null -ne $parsed.PSObject.Properties['packages']) { @($parsed.packages) } else { @() }
    $sources = @($packages | ForEach-Object {
        if ($null -eq $_) { '' } elseif ($_ -is [string]) { [string]$_ } elseif ($null -ne $_.PSObject.Properties['source']) { [string]$_.source } else { '' }
    } | Where-Object { $_ })
    $engramCount = @($sources | Where-Object { (Get-PiPackageIdentity -Spec $_ -BaseDir $PiAgentDir) -ceq 'npm:gentle-engram' }).Count
    if ($engramCount -ne 1) {
        throw "gate: gentle-engram must be registered exactly once in pi settings (found $engramCount): $settings"
    }
    Write-Log INFO "quality" "engram_unique" "gentle-engram registered exactly once in pi settings" 0 "count=1"
    $piVersion = ''
    try {
        $versionLines = @(& pi --version 2>&1)
        if ($versionLines.Count -gt 0) { $piVersion = [string]$versionLines[0] }
    } catch { $piVersion = '' }
    $nativeMcp = $false
    if ($piVersion -match '(\d+)\.(\d+)\.(\d+)') {
        $nativeMcp = ([int]$Matches[1] -gt 0) -or ([int]$Matches[2] -ge 99)
    }
    $adapterCount = @($sources | Where-Object { (Get-PiPackageIdentity -Spec $_ -BaseDir $PiAgentDir) -ceq 'npm:pi-mcp-adapter' }).Count
    if ($nativeMcp) {
        if ($adapterCount -gt 0) {
            throw "gate: retired pi-mcp-adapter is still registered but pi $piVersion ships built-in MCP (the adapter shadows it); remove it from $settings"
        }
        Write-Log INFO "quality" "native_mcp_verified" "pi-mcp-adapter absent under built-in MCP" 0 "pi_version=$piVersion;adapter_count=0"
    } else {
        Write-Log WARN "quality" "native_mcp_unverified" "Pi version '$piVersion' not proven >=0.99.0; retired-adapter absence not enforced (legacy compatibility)" 0 "adapter_count=$adapterCount"
    }
    $mcpPath = Join-Path $PiAgentDir "mcp.json"
    if (Test-Path -LiteralPath $mcpPath -PathType Leaf) {
        try {
            $mcp = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($mcpPath))
        } catch {
            throw "gate: pi mcp.json is malformed ($mcpPath): $($_.Exception.Message)"
        }
        $serverNames = @()
        if ($null -ne $mcp -and $null -ne $mcp.PSObject.Properties['mcpServers'] -and $null -ne $mcp.mcpServers) {
            $serverNames = @($mcp.mcpServers.PSObject.Properties.Name)
        }
        Write-Log INFO "quality" "mcp_config_preserved" "pi mcp.json readable; servers preserved" 0 "servers=$($serverNames -join ',')"
    }
}

function Invoke-QualityGates {
    param([string[]]$Selected)
    $script:CurrentModule = 'quality'
    Write-Log INFO "quality" "start" "Running quality gates"

    if ($Selected -contains 'node' -or $Selected -contains 'pi-workflows') {
        Assert-NodeMinimum
    }
    if ($Selected -contains 'node') {
        Invoke-Step -Phase "quality" -Verify -Action { node --version }
        Invoke-Step -Phase "quality" -Verify -Action { npm --version }
    }
    if ($Selected -contains 'bun') {
        if (-not (Test-Cmd bun)) { throw "bun quality gate could not find bun" }
        Invoke-Step -Phase "quality" -Verify -Action { bun --version }
    }
    if ($Selected -contains 'pi') {
        if (-not (Test-Cmd pi)) { throw "pi quality gate could not find pi" }
        Invoke-Step -Phase "quality" -Verify -Action { pi --no-extensions --version }
    }
    if ($Selected -contains 'claude-code') {
        if (-not (Test-Cmd claude)) { throw "claude-code quality gate could not find claude" }
        Invoke-Step -Phase "quality" -Verify -Action { claude --version }
    }
    if ($Selected -contains 'lazyvim') {
        if (-not (Test-Cmd nvim)) { throw "lazyvim quality gate could not find nvim" }
        if ($script:LazyVimCloned) {
            Invoke-Step -Phase "quality" -Verify -Action { nvim --headless "+Lazy! sync" +qa }
        } else {
            Invoke-Step -Phase "quality" -Verify -Action { nvim --version }
        }
    }
    if ($Selected -contains 'pi-workflows') {
        $workflowPkg = Join-Path $PiExtDir "node_modules/pi-extensible-workflows/package.json"
        if (-not (Test-Path $workflowPkg)) {
            throw "pi-extensible-workflows package.json missing from extensions dir ($workflowPkg)"
        }
        $workflowVersion = (Get-Content -Raw $workflowPkg | ConvertFrom-Json).version
        Write-Log INFO "quality" "workflow_package_verified" "Verified pi-extensible-workflows package" 0 "path=$workflowPkg;version=$workflowVersion"
    }
    $targetAgents = Get-TargetSkillAgents
    if ($Selected -contains 'ee') {
        Assert-SkillInstalledForAgents -Phase "quality" -Skill $EE_Skill -Agents $targetAgents
        Write-Log INFO "quality" "ee_gate_passed" "Engineering Excellence verified for every targeted agent"
    }
    if ($Selected -contains 'skills') {
        foreach ($sk in $UpstreamSkillNames) {
            Assert-SkillInstalledForAgents -Phase "quality" -Skill $sk -Agents $targetAgents
        }
        Write-Log INFO "quality" "skills_gate_passed" "All upstream skills verified for every targeted agent"
    }
    if ($Selected -contains 'gentle-ai') {
        # The module requires the gentle-ai CLI specifically; a legacy standalone
        # gga cannot prove the per-agent/MCP configuration ran.
        if (-not (Test-Cmd gentle-ai)) {
            throw "gentle-ai quality gate could not find the gentle-ai CLI on PATH"
        }
        if (Test-Cmd pi) {
            $piSettings = Join-Path $PiAgentDir "settings.json"
            try {
                Assert-PiPackageRegistered -Phase "quality" -Spec "npm:gentle-pi"
            } catch {
                throw "gentle-pi not registered in pi settings ($piSettings)"
            }
            Assert-EngramMcpConvergence
            Write-Log INFO "quality" "gentle_ai_gate_passed" "gentle-ai verified (CLI present; gentle-pi registered in pi)"
        } else {
            # No pi on PATH: pi MCP wiring is genuinely not applicable, so do not
            # claim it was registered.
            Write-Log INFO "quality" "gentle_ai_gate_passed" "gentle-ai CLI verified; pi not present, so pi MCP wiring was not required"
        }
    }
    Write-Log INFO "quality" "gates_done" "Quality gates completed for selected modules"
}

function Get-WindowsModuleInventory {
    param([string]$ModuleName)
    $items = @()
    switch ($ModuleName) {
        'toon' {
            $items += [pscustomobject]@{
                Module = 'toon'
                Resource = 'TOON CLI'
                Classification = 'protected'
                Reason = 'Bun-managed global CLI is protected'
            }
        }
        'lea' {
            $present = Test-Path -LiteralPath $LeaPrefix -PathType Container
            $items += [pscustomobject]@{
                Module = 'lea'
                Resource = $LeaPrefix
                Classification = if ($present) { 'protected' } else { 'absent' }
                Reason = if ($present) { 'setup-ai-owned LEA path is inventory-only on Windows' } else { 'LEA path not present' }
            }
        }
        'graphify' {
            $items += [pscustomobject]@{
                Module = 'graphify'
                Resource = 'graphify CLI and MCP server'
                Classification = 'protected'
                Reason = 'uv-tool-managed CLI environment is not setup-ai-owned'
            }
        }
        'llmlingua' {
            $present = Test-Path -LiteralPath $LlmlinguaPrefix -PathType Container
            $items += [pscustomobject]@{
                Module = 'llmlingua'
                Resource = $LlmlinguaPrefix
                Classification = if ($present) { 'protected' } else { 'absent' }
                Reason = if ($present) { 'setup-ai-owned LLMLingua path is inventory-only on Windows' } else { 'LLMLingua path not present' }
            }
        }
        'skillopt-sleep' {
            $present = Test-Path -LiteralPath $SkillOptHome -PathType Container
            $items += [pscustomobject]@{
                Module = 'skillopt-sleep'
                Resource = 'SkillOpt-Sleep runtime'
                Classification = if ($present) { 'protected' } else { 'absent' }
                Reason = if ($present) { 'user-owned runtime files are protected' } else { 'runtime directory not present' }
            }
        }
        'opencode' {
            $status = Get-OpenCodeEnvInventoryStatus
            $items += [pscustomobject]@{
                Module = 'opencode'
                Resource = 'User OPENCODE_PI_BIN'
                Classification = $status.State
                Reason = $status.Message
            }
            $items += [pscustomobject]@{
                Module = 'opencode'
                Resource = 'OpenCode CLI binary and config'
                Classification = 'protected'
                Reason = 'vendor-managed CLI and user configurations are protected'
            }
        }
        'gentle-ai' {
            $status = Get-SetupAiEnvironmentInventoryStatus -Name 'GENTLE_PI_QUIET_TOOLS'
            $items += [pscustomobject]@{
                Module = 'gentle-ai'
                Resource = 'User GENTLE_PI_QUIET_TOOLS'
                Classification = $status.State
                Reason = $status.Message
            }
            $items += [pscustomobject]@{
                Module = 'gentle-ai'
                Resource = 'Gentle AI CLI and skills'
                Classification = 'protected'
                Reason = 'vendor-managed CLI and skill tree are protected'
            }
        }
        'rotator' {
            try {
                $task = Get-RotatorTask
                if (-not $task) {
                    $items += [pscustomobject]@{
                        Module = 'rotator'
                        Resource = 'tuxevil-rotator scheduled task'
                        Classification = 'absent'
                        Reason = 'scheduled task not present'
                    }
                } elseif (Test-RotatorTaskOwned -Task $task) {
                    $items += [pscustomobject]@{
                        Module = 'rotator'
                        Resource = 'tuxevil-rotator scheduled task'
                        Classification = 'receipt-backed'
                        Reason = 'receipt-verified legacy task; removable with -Yes'
                    }
                } else {
                    $items += [pscustomobject]@{
                        Module = 'rotator'
                        Resource = 'tuxevil-rotator scheduled task'
                        Classification = 'protected'
                        Reason = 'task present but not verified as setup-ai-owned; protected'
                    }
                }
            } catch {
                $items += [pscustomobject]@{
                    Module = 'rotator'
                    Resource = 'tuxevil-rotator scheduled task'
                    Classification = 'protected'
                    Reason = "legacy task ownership could not be verified; protected ($($_.Exception.Message))"
                }
            }
        }
        'pi' {
            $items += [pscustomobject]@{
                Module = 'pi'
                Resource = 'Pi global root and configuration'
                Classification = 'protected'
                Reason = 'shared Pi runtime, models, auth, and session history are protected'
            }
        }
        'pi-packages' {
            $items += [pscustomobject]@{
                Module = 'pi-packages'
                Resource = 'Pi settings packages'
                Classification = 'protected'
                Reason = 'global settings.json package registrations are protected'
            }
        }
        'base' {
            $items += [pscustomobject]@{
                Module = 'base'
                Resource = 'WinGet base packages (git)'
                Classification = 'protected'
                Reason = 'WinGet packages are inventory-only and vendor-managed'
            }
        }
        'node' {
            $items += [pscustomobject]@{
                Module = 'node'
                Resource = 'Node.js runtime'
                Classification = 'protected'
                Reason = 'WinGet package is inventory-only and vendor-managed'
            }
        }
        'bun' {
            $items += [pscustomobject]@{
                Module = 'bun'
                Resource = 'Bun runtime'
                Classification = 'protected'
                Reason = 'vendor-managed runtime binary is protected'
            }
        }
        'go' {
            $items += [pscustomobject]@{
                Module = 'go'
                Resource = 'Go SDK'
                Classification = 'protected'
                Reason = 'WinGet package is inventory-only and vendor-managed'
            }
        }
        'lazyvim' {
            $items += [pscustomobject]@{
                Module = 'lazyvim'
                Resource = 'Neovim and LazyVim user config'
                Classification = 'protected'
                Reason = 'user editor configuration and plugins are protected'
            }
        }
        'ee' {
            $items += [pscustomobject]@{
                Module = 'ee'
                Resource = 'Engineering Excellence skills'
                Classification = 'protected'
                Reason = 'shared skill tree is protected'
            }
        }
        'skills' {
            $items += [pscustomobject]@{
                Module = 'skills'
                Resource = 'Shared agent skills'
                Classification = 'protected'
                Reason = 'shared skills registry is protected'
            }
        }
        'pi-workflows' {
            $items += [pscustomobject]@{
                Module = 'pi-workflows'
                Resource = 'Pi workflow extensions'
                Classification = 'protected'
                Reason = 'shared workflow packages and roles are protected'
            }
        }
        'herdr' {
            $items += [pscustomobject]@{
                Module = 'herdr'
                Resource = 'Herdr terminal manager'
                Classification = 'protected'
                Reason = 'vendor-managed terminal binary and configs are protected'
            }
        }
        'claude-code' {
            $items += [pscustomobject]@{
                Module = 'claude-code'
                Resource = 'Claude Code CLI'
                Classification = 'protected'
                Reason = 'vendor-managed CLI and auth tokens are protected'
            }
        }
        'codex' {
            $items += [pscustomobject]@{
                Module = 'codex'
                Resource = 'Codex CLI'
                Classification = 'protected'
                Reason = 'vendor-managed CLI is protected'
            }
        }
        'antigravity' {
            $items += [pscustomobject]@{
                Module = 'antigravity'
                Resource = 'Antigravity CLI'
                Classification = 'protected'
                Reason = 'vendor-managed CLI is protected'
            }
        }
        'cockpit' {
            $items += [pscustomobject]@{
                Module = 'cockpit'
                Resource = 'Cockpit MSI and service'
                Classification = 'protected'
                Reason = 'MSI package and service data are protected'
            }
        }
        'cliproxyapi' {
            $items += [pscustomobject]@{
                Module = 'cliproxyapi'
                Resource = 'CLIProxyAPI stack'
                Classification = 'protected'
                Reason = 'proxy binary, keys, and configurations are protected'
            }
        }
        'ai-memory' {
            $items += [pscustomobject]@{
                Module = 'ai-memory'
                Resource = 'AI memory kit repository'
                Classification = 'protected'
                Reason = 'persistent memory databases and vectors are protected'
            }
        }
        'extras' {
            $items += [pscustomobject]@{
                Module = 'extras'
                Resource = 'Developer tools and skills'
                Classification = 'protected'
                Reason = 'user tools and extensions are protected'
            }
        }
        'dotenv' {
            $items += [pscustomobject]@{
                Module = 'dotenv'
                Resource = 'pi-dotenv config files'
                Classification = 'protected'
                Reason = 'synced pi/agent config in ~/.pi/agent is protected user configuration'
            }
        }
        default {
            $items += [pscustomobject]@{
                Module = $ModuleName
                Resource = $ModuleName
                Classification = 'unknown'
                Reason = 'unrecognized module state'
            }
        }
    }
    return $items
}

function Invoke-WindowsEnvironmentUninstall {
    $requested = @()
    if ($All -or (-not $OnlySpecified)) {
        $requested = @($ModuleOrder)
        if ($requested -notcontains 'rotator') { $requested += 'rotator' }
    } else {
        foreach ($name in ($Only -split ',')) {
            $name = $name.Trim()
            if (-not $name) { continue }
            if (-not $ModuleDesc.Contains($name) -and $name -cne 'rotator') {
                Write-Host "ERROR: Unknown module: $name" -ForegroundColor Red
                return 2
            }
            $requested += $name
        }
        if ($requested.Count -eq 0) {
            Write-Host 'ERROR: -Only requires a non-empty comma-separated module list.' -ForegroundColor Red
            return 2
        }
    }

    Write-Host 'Uninstall inventory (Windows resources):'
    $failed = $false
    foreach ($module in $requested) {
        $inv = Get-WindowsModuleInventory -ModuleName $module
        foreach ($item in $inv) {
            $tag = switch ($item.Classification) {
                'receipt-backed' { '[removable]' }
                'protected'      { '[protected]' }
                'absent'         { '[absent]' }
                default          { '[unknown]' }
            }
            Write-Host "  $tag $($item.Module) :: $($item.Resource) - $($item.Reason)"
        }
        if ($Yes -and (-not $DryRun)) {
            switch ($module) {
                'opencode' {
                    if (Remove-OpenCodeUserEnvironment -Confirmed:$Yes) {
                        Write-Host '  -> removed: User OPENCODE_PI_BIN environment value'
                    } elseif ($script:SetupAiEnvironmentRemovalFailed) {
                        Write-Host '  -> ERROR: User OPENCODE_PI_BIN removal failed; ownership receipt preserved.'
                        $failed = $true
                    }
                }
                'rotator' {
                    try {
                        if (Remove-LegacyRotatorTask) {
                            Write-Host '  -> removed: receipt-verified tuxevil-rotator scheduled task'
                        }
                    } catch {
                        Write-Host "  -> ERROR: legacy task removal failed: $($_.Exception.Message)" -ForegroundColor Red
                        $failed = $true
                    }
                }
            }
        }
    }
    if ($Yes -and (-not $DryRun)) {
        if ($failed) { Write-Host 'Removal requested (-Yes), but one or more receipt-backed values could not be removed.' }
        else { Write-Host 'Removal requested (-Yes); only exact receipt-backed values were eligible and removed.' }
    } else {
        Write-Host 'Inventory only; pass -Yes without -DryRun to request removal of removable resources.'
    }
    return $(if ($failed) { 1 } else { 0 })
}

# ==============================================================================
# Main
# ==============================================================================

if ($Uninstall -and $ExtrasSpecified) { Write-Log ERROR "selection" "invalid_extras" "-Extras cannot be combined with -Uninstall." 2; exit 2 }
if ($Uninstall) { exit (Invoke-WindowsEnvironmentUninstall) }

New-Item -ItemType File -Force -Path $HumanLog | Out-Null
New-Item -ItemType File -Force -Path $JsonlLog | Out-Null

if ($Help) { Show-Help; exit 0 }
if ($List) { Show-List; exit 0 }

Write-Log INFO "bootstrap" "start" "AI Dev Suite (Windows) started" 0 "script_version=$ScriptVersion"

$selected = Resolve-Selection
$script:SelectedModules = @($selected)
$script:RunActive = $true
Write-Log INFO "bootstrap" "modules_selected" "Modules queued" 0 ("modules=" + ($selected -join ' '))

$script:FailedModules = @()
$script:SucceededModules = @()
$moduleTotal = @($selected).Count
$moduleIndex = 0
Write-Host ""
Write-Host ("Installation plan: {0} module(s)" -f $moduleTotal) -ForegroundColor White
Write-Host ("  {0}" -f ($selected -join '  ')) -ForegroundColor Gray

if ($DryRun) {
    foreach ($m in $selected) {
        $script:CurrentModule = $m
        Write-ModuleBanner -Index ([array]::IndexOf($selected, $m) + 1) -Total $moduleTotal -Name $m
        Write-Log INFO $m "dry_run_plan" "Dry run: module planning completed without mutations" 0 "module=$m"
        Write-Host ("  PLAN  {0} planned" -f $m) -ForegroundColor Magenta
    }
    Write-Log INFO "bootstrap" "dry_run_completed" "Dry run completed; nothing was installed or written" 0
    Write-Host "DRY RUN: nothing was installed, nothing was written; re-run without -DryRun to apply" -ForegroundColor Magenta
    Write-RunSummary -Selected $script:SelectedModules -Succeeded $script:SucceededModules -FailedModules $script:FailedModules -ExitCode 0 -DryRun
    if ($DryRunRoot) { Remove-Item -LiteralPath $DryRunRoot -Recurse -Force -ErrorAction SilentlyContinue }
    exit 0
}

if (-not ('SetupAiInterrupt' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class SetupAiInterrupt {
    public static volatile bool Interrupted;
    public static void OnSignal(PosixSignalContext ctx) { ctx.Cancel = true; Interrupted = true; }
}
'@
}
try {
    [System.Runtime.InteropServices.PosixSignalRegistration]::Create(
        [System.Runtime.InteropServices.PosixSignal]::SIGINT,
        [System.Delegate]::CreateDelegate([System.Action[System.Runtime.InteropServices.PosixSignalContext]], [SetupAiInterrupt].GetMethod('OnSignal'))) | Out-Null
} catch {
    # A host without a console cannot deliver the signal; record the degraded
    # interruption handling instead of swallowing the registration failure.
    Write-Log WARN "bootstrap" "interrupt_handler_unavailable" `
        "Ctrl+C cannot be intercepted on this host; the run will end without an interrupted summary" 0 `
        "error=$($_.Exception.Message)"
}
foreach ($m in $selected) {
    if (Test-Interrupted) { break }
    $moduleIndex++
    $script:CurrentModule = $m
    Write-ModuleBanner -Index $moduleIndex -Total $moduleTotal -Name $m
    try { & $ModuleFn[$m]; $script:SucceededModules += $m; Write-Host ("  OK  {0} completed" -f $m) -ForegroundColor Green }
    catch {
        $script:FailedModules += $m
        Write-Log ERROR "modules" "module_failed" "Module $m failed: $($_.Exception.Message); continuing with the remaining modules" 1
        # Continue past the failure: modules check their own prerequisites, so
        # one failed module must not skip the rest of the plan. The run still
        # reports failure at the end via $script:FailedModules.
    }
}

# The in-flight module is the one that was running when the signal arrived; the
# phase reassignments below must not rewrite it in the summary.
if ((Test-Interrupted) -and -not $script:InterruptModule) { $script:InterruptModule = $script:CurrentModule }

# npm 12 install-script approval can only name an installed package, so converge
# after the modules that install pi packages and before the gates that use them.
$script:CurrentModule = 'pi-npm'
if (-not (Test-Interrupted) -and -not $script:FailedModules -and ($selected -contains 'pi' -or $selected -contains 'pi-packages' -or $selected -contains 'gentle-ai' -or $selected -contains 'pi-workflows')) {
    try {
        Approve-NpmInstallScripts -Dir $PiNpmDir
    } catch {
        $script:FailedModules += 'pi-npm'
        Write-Log ERROR "pi-npm" "install_scripts_unverified" $_.Exception.Message 1
    }
}

# Skip quality gates when a module already failed (Bash aborts before them).
if (-not (Test-Interrupted) -and -not $script:FailedModules) {
    try {
        Invoke-QualityGates -Selected $selected
    } catch {
        $script:FailedModules += 'quality'
        Write-Log ERROR "quality" "gates_failed" $_.Exception.Message 1
    }
}

# Report
$script:CurrentModule = 'report'
$reportNode = if (Test-Cmd node) { Get-ReportCommandValue -Command "node" -Arguments @("--version") } else { "n/a" }
$reportNpm = if (Test-Cmd npm) { Get-ReportCommandValue -Command "npm" -Arguments @("--version") } else { "n/a" }
$reportGo = if (Test-Cmd go) { Get-ReportCommandValue -Command "go" -Arguments @("version") } else { "n/a" }
$reportBun = if (Test-Cmd bun) { Get-ReportCommandValue -Command "bun" -Arguments @("--version") } else { "n/a" }
@"
# AI Dev Suite - Engineering Report (Windows)

**Script version:** $ScriptVersion
**Run ID:** $RunId
**Selected modules:** $($selected -join ' ')
**Failed modules:** $(if ($script:FailedModules) { $script:FailedModules -join ' ' } else { 'none' })

## Versions
- Node: $reportNode
- npm:  $reportNpm
- Go:   $reportGo
- Bun:  $reportBun
- pi:   $(if (Test-Cmd pi) { 'installed' } else { 'n/a' })

Logs: $HumanLog ; $JsonlLog
"@ | Set-Content -Path $ReportFile

Write-Host "`n============================================================" -ForegroundColor Green
Write-Host " AI Dev Suite (Windows) setup finished" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "Modules : $($selected -join ' ')"
$interruptedTarget = if ($script:InterruptModule) { $script:InterruptModule } else { $script:CurrentModule }
$exitCode = 0
if (Test-Interrupted) {
    Write-Host "Interrupted: $($script:InterruptSignal)" -ForegroundColor Yellow
    Write-Log ERROR "bootstrap" "run_interrupted" "Run interrupted by Ctrl+C" 130 "signal=$($script:InterruptSignal);module=$($interruptedTarget)"
    $exitCode = 130
} elseif ($script:FailedModules) {
    Write-Host "Failed  : $($script:FailedModules -join ' ')" -ForegroundColor Yellow
    Write-Log ERROR "bootstrap" "completed_with_failures" "Setup finished with failed modules or quality gates" 1 "failed=$($script:FailedModules -join ',')"
    $exitCode = 1
} else {
    Write-Log INFO "bootstrap" "completed" "Setup completed successfully" 0
}
# The summary is the terminal record of the run, as it is in setup-ai.sh.
$failedForSummary = @($script:FailedModules)
if ($script:Interrupted -and $interruptedTarget -and ($failedForSummary -notcontains $interruptedTarget)) {
    $failedForSummary += $interruptedTarget
}
Write-RunSummary -Selected $script:SelectedModules -Succeeded $script:SucceededModules -FailedModules $failedForSummary -ExitCode $exitCode
Write-Host "Report  : $ReportFile"
if ($exitCode -eq 0) {
    Write-Host "`nNext: open a new terminal so PATH updates apply."
    foreach ($action in $script:PostInstallActions) {
        Write-Host "Then : $action"
    }
}
exit $exitCode
