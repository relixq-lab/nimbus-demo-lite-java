<#
.SYNOPSIS
  nimbus-demo-lite-azure turnkey deployer for native Windows PowerShell (5.1+ or 7+).
  Needs JDK 21, Maven 3.9+, Terraform >= 1.6, and the Azure CLI (az).
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [switch]$Offline,
    [switch]$Yes,
    [string]$EnvFile = "",
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Commands
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version 2.0
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

$cmdList = New-Object System.Collections.Generic.List[string]
$argsIn = @()
if ($Commands) { $argsIn = @($Commands) }
for ($i = 0; $i -lt $argsIn.Count; $i++) {
    $a = $argsIn[$i]
    switch -Regex ($a) {
        '^--?offline$'  { $script:Offline = $true; continue }
        '^--?yes$|^-y$' { $script:Yes = $true; continue }
        '^--?env-file$' { $i++; $script:EnvFile = $argsIn[$i]; continue }
        default         { $cmdList.Add($a.ToLowerInvariant()) }
    }
}
if ($cmdList.Count -eq 0) { $cmdList.Add("help") }

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "  [ok] $msg" -ForegroundColor Green }
function Write-Warn2($msg){ Write-Host "  [warn] $msg" -ForegroundColor Yellow }
function Fail($msg)       { Write-Host "  [fail] $msg" -ForegroundColor Red; exit 1 }

function ConvertTo-WinPath([string]$p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return $p }
    $p = $p.Trim()
    if ($p -match '^~([\\/]|$)') { $p = $HOME + $p.Substring(1) }
    if ($p -match '^/mnt/([a-zA-Z])(/.*)?$') { $p = $Matches[1].ToUpper() + ':' + $Matches[2] }
    elseif ($p -match '^/([a-zA-Z])(/.*)?$') { $p = $Matches[1].ToUpper() + ':' + $Matches[2] }
    $p = $p -replace '/', '\'
    if ($p -match '^[A-Za-z]:$') { $p += '\' }
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $script:RepoRootResolved $p }
    try { $p = [System.IO.Path]::GetFullPath($p) } catch { }
    if ($p.Length -gt 3) { $p = $p.TrimEnd('\') }
    return $p
}
function ConvertTo-TfPath([string]$p) { return ($p -replace '\\', '/') }

$script:Cfg = [ordered]@{}
$script:RepoRootResolved = $ScriptDir

function Expand-Value([string]$v) {
    $evaluator = [System.Text.RegularExpressions.MatchEvaluator] {
        param($m)
        $k = $m.Groups[1].Value
        if ($script:Cfg.Contains($k)) { return [string]$script:Cfg[$k] }
        if ($k -eq 'HOME') { return $HOME }
        $ev = [Environment]::GetEnvironmentVariable($k)
        if ($ev) { return $ev }
        return ''
    }
    return [regex]::Replace($v, '\$\{([A-Za-z_][A-Za-z0-9_]*)\}', $evaluator)
}

function Read-EnvFile([string]$path) {
    $lines = [System.IO.File]::ReadAllLines($path)
    foreach ($raw in $lines) {
        $line = $raw.Trim()
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        if ($line -notmatch '^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { continue }
        $key = $Matches[1]; $rest = $Matches[2].Trim()
        if ($rest.StartsWith("'")) {
            $end = $rest.IndexOf("'", 1); if ($end -lt 0) { $end = $rest.Length }
            $val = $rest.Substring(1, [Math]::Max(0, $end - 1))
        } elseif ($rest.StartsWith('"')) {
            $end = $rest.IndexOf('"', 1); if ($end -lt 0) { $end = $rest.Length }
            $val = $rest.Substring(1, [Math]::Max(0, $end - 1))
        } else {
            $val = ($rest -replace '\s+#.*$', '').Trim()
        }
        $val = Expand-Value $val
        if ($key -eq 'REPO_ROOT') {
            if ([string]::IsNullOrWhiteSpace($val)) { $val = $ScriptDir }
            $val = ConvertTo-WinPath $val
            if (-not (Test-Path -LiteralPath $val)) {
                Write-Warn2 "REPO_ROOT '$val' not found; using script folder '$ScriptDir'"
                $val = $ScriptDir
            }
            $script:RepoRootResolved = $val
        }
        $script:Cfg[$key] = $val
    }
}

if ($EnvFile -eq "") {
    $EnvFile = Join-Path $ScriptDir "deploy.env"
    if (-not (Test-Path -LiteralPath $EnvFile)) {
        $EnvFile = Join-Path $ScriptDir "deploy.env.example"
        Write-Warn2 "deploy.env not found - using deploy.env.example (copy it to deploy.env and edit the <-- CHANGE lines)"
    }
}
if (-not (Test-Path -LiteralPath $EnvFile)) { Fail "Env file not found: $EnvFile" }
$EnvFile = (Resolve-Path -LiteralPath $EnvFile).Path
Read-EnvFile $EnvFile

function Get-Cfg([string]$k, [string]$default = "") {
    if ($script:Cfg.Contains($k) -and -not [string]::IsNullOrWhiteSpace([string]$script:Cfg[$k])) { return [string]$script:Cfg[$k] }
    return $default
}
function Get-Bool([string]$k, [bool]$default) {
    $v = (Get-Cfg $k "").ToLowerInvariant()
    if ($v -eq "") { return $default }
    return @("true", "1", "yes", "y", "on") -contains $v
}

$RepoRoot       = $script:RepoRootResolved
$InfraDir       = ConvertTo-WinPath (Get-Cfg "INFRA_DIR" (Join-Path $RepoRoot "infra"))
$AppsDir        = ConvertTo-WinPath (Get-Cfg "APPS_DIR" (Join-Path $RepoRoot "apps"))
$StateDir       = ConvertTo-WinPath (Get-Cfg "STATE_DIR" (Join-Path $RepoRoot ".state"))
$ArtifactsDir   = ConvertTo-WinPath (Get-Cfg "ARTIFACTS_DIR" (Join-Path $StateDir "artifacts"))
$BackendCfg     = Get-Cfg "TF_BACKEND_CONFIG" ""
if ($BackendCfg -ne "") { $BackendCfg = ConvertTo-WinPath $BackendCfg }
$TfVarsFile     = Join-Path $StateDir "terraform.tfvars.json"
$PlanFile       = Join-Path $StateDir "tfplan"
$StateFile      = Join-Path $StateDir "terraform.tfstate"
$AutoApprove    = $Yes -or (Get-Bool "AUTO_APPROVE" $false)
$AzureLocation  = Get-Cfg "AZURE_LOCATION" "eastus"
$SubscriptionId = Get-Cfg "AZURE_SUBSCRIPTION_ID" ""
$Prefix         = Get-Cfg "PROJECT_PREFIX" "nimbus-demo-lite"
$UniqueSuffix   = Get-Cfg "UNIQUE_SUFFIX" "demo2026"
$TfBin          = Get-Cfg "TERRAFORM_BIN" "terraform"
$AzBin          = Get-Cfg "AZ_BIN" "az"
if ($TfBin -ne "terraform") { $TfBin = ConvertTo-WinPath $TfBin }
if ($AzBin -ne "az") { $AzBin = ConvertTo-WinPath $AzBin }

$env:TF_DATA_DIR = Join-Path $StateDir ".terraform"
$env:TF_IN_AUTOMATION = "1"
if ($SubscriptionId -ne "" -and $SubscriptionId -ne "00000000-0000-0000-0000-000000000000") {
    $env:ARM_SUBSCRIPTION_ID = $SubscriptionId
}

function Invoke-Tool([string]$exe, [string[]]$toolArgs, [string]$cwd = $InfraDir) {
    Push-Location -LiteralPath $cwd
    try {
        & $exe @toolArgs
        $code = $LASTEXITCODE
    } finally { Pop-Location }
    if ($code -ne 0) { Fail "$exe $($toolArgs -join ' ') exited with code $code" }
}

function Test-Tool([string]$exe) { return [bool](Get-Command $exe -ErrorAction SilentlyContinue) }

function Invoke-BuildFunctions {
    Write-Step "build-functions (Maven Azure Functions package -> $ArtifactsDir\nimbus-azure-functions.zip)"
    New-Item -ItemType Directory -Force -Path $ArtifactsDir | Out-Null
    $webhooksDir = Join-Path $AppsDir "webhooks"
    if (-not (Test-Tool "mvn")) { Fail "Maven (mvn) not found. Install: winget install Apache.Maven" }
    $funcAppName = "$Prefix-func-$UniqueSuffix"
    Invoke-Tool "mvn" @("-q", "clean", "package", "-DskipTests", "-DfunctionAppName=$funcAppName") $webhooksDir
    $stagingDir = Join-Path $webhooksDir "target\azure-functions\$funcAppName"
    if (-not (Test-Path -LiteralPath $stagingDir)) { Fail "Expected Azure Functions staging folder not found at $stagingDir" }
    $zipDest = Join-Path $ArtifactsDir "nimbus-azure-functions.zip"
    if (Test-Path -LiteralPath $zipDest) { Remove-Item -LiteralPath $zipDest -Force }
    Compress-Archive -Path "$stagingDir\*" -DestinationPath $zipDest -Force
    Write-Ok "packaged $zipDest"
}

function Invoke-Preflight {
    Write-Step "preflight ($(if ($Offline) {'offline'} else {'live'}))"
    Write-Ok "env file  : $EnvFile"
    Write-Ok "REPO_ROOT : $RepoRoot"
    foreach ($pair in @(@("INFRA_DIR", $InfraDir), @("APPS_DIR", $AppsDir))) {
        if (-not (Test-Path -LiteralPath $pair[1])) { Fail "$($pair[0]) not found: $($pair[1])" }
        Write-Ok ("{0,-9} : {1}" -f $pair[0], $pair[1])
    }
    Write-Ok "STATE_DIR : $StateDir"
    if (-not (Test-Tool $TfBin)) { Fail "terraform not found. Install: winget install Hashicorp.Terraform" }
    $tfv = (& $TfBin version -json | ConvertFrom-Json).terraform_version
    if ([version]$tfv -lt [version]"1.6.0") { Fail "Terraform >= 1.6.0 required (found $tfv)" }
    Write-Ok "terraform $tfv"

    if (-not (Test-Path -LiteralPath (Join-Path $AppsDir "webhooks\pom.xml"))) { Fail "apps\webhooks\pom.xml missing under APPS_DIR" }
    $cidr = Get-Cfg "ALLOWED_CIDR" "0.0.0.0/0"
    if ($cidr -notmatch '^\d{1,3}(\.\d{1,3}){3}/\d{1,2}$') { Fail "ALLOWED_CIDR '$cidr' is not an IPv4 CIDR" }
    if ($cidr -eq "0.0.0.0/0") { Write-Warn2 "ALLOWED_CIDR is 0.0.0.0/0 - weak demo endpoints are open to the internet (synthetic data only)" }
    if ($Prefix -notmatch '^[a-z][a-z0-9-]{2,20}$') { Fail "PROJECT_PREFIX must be 3-21 chars of lowercase letters, digits, hyphens" }

    if ($Offline) { Write-Ok "offline mode: skipping Azure subscription checks"; return }

    if ($SubscriptionId -notmatch '^[0-9a-fA-F-]{36}$' -or $SubscriptionId -eq "00000000-0000-0000-0000-000000000000") {
        Fail "AZURE_SUBSCRIPTION_ID must be set to your real Azure Subscription GUID in deploy.env"
    }
    $email = Get-Cfg "OWNER_EMAIL" ""
    if ((Get-Bool "ENABLE_BUDGET" $true) -and ($email -eq "" -or $email -like "*@example.com")) {
        Fail "OWNER_EMAIL is empty or still the example.com sample"
    }
    if (-not (Test-Tool $AzBin)) { Fail "Azure CLI (az) not found. Install: winget install Microsoft.AzureCLI" }
    $actual = & $AzBin account show --query id -o tsv 2>&1
    if ($LASTEXITCODE -ne 0) { Fail "az account show failed. Run: az login`n$actual" }
    $actual = ([string]$actual).Trim()
    if ($actual -ne $SubscriptionId) {
        Fail "Active az subscription is $actual but AZURE_SUBSCRIPTION_ID is $SubscriptionId - run: az account set --subscription $SubscriptionId"
    }
    Write-Ok "Azure subscription $actual verified (location $AzureLocation)"
}

function Invoke-RenderVars {
    Write-Step "render-vars -> $TfVarsFile"
    New-Item -ItemType Directory -Force -Path $StateDir, $ArtifactsDir | Out-Null
    $budget = 50
    [void][double]::TryParse((Get-Cfg "MONTHLY_BUDGET_USD" "50"), [ref]$budget)
    $vars = [ordered]@{
        project_prefix         = $Prefix
        azure_location         = $AzureLocation
        azure_subscription_id  = $(if ($Offline) { "" } else { $SubscriptionId })
        owner_email            = Get-Cfg "OWNER_EMAIL" "ops@example.com"
        unique_suffix          = $UniqueSuffix
        vm_size                = Get-Cfg "VM_SIZE" "Standard_B2s"
        db_sku_name            = Get-Cfg "DB_SKU_NAME" "B_Standard_B1ms"
        enable_budget          = Get-Bool "ENABLE_BUDGET" $true
        monthly_budget_usd     = $budget
        allowed_cidr           = Get-Cfg "ALLOWED_CIDR" "0.0.0.0/0"
        enable_legacy_exposure = Get-Bool "ENABLE_LEGACY_EXPOSURE" $true
        pq_key_type            = Get-Cfg "PQ_KEY_TYPE" "oct-HSM"
        apps_dir               = ConvertTo-TfPath $AppsDir
        artifacts_dir          = ConvertTo-TfPath $ArtifactsDir
    }
    $json = $vars | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($TfVarsFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    Write-Ok "wrote $($vars.Count) variables"
}

function Invoke-Init([bool]$noBackend) {
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
    $a = @("init", "-input=false", "-no-color")
    if ($noBackend) { $a += "-backend=false" }
    elseif ($BackendCfg -ne "") { $a += @("-reconfigure", "-backend-config=$BackendCfg") }
    else { $a += @("-reconfigure", "-backend-config=path=$(ConvertTo-TfPath $StateFile)") }
    Invoke-Tool $TfBin $a
}

function Invoke-Validate {
    Write-Step "validate (terraform init -backend=false, fmt -check, validate)"
    Invoke-Init $true
    Invoke-Tool $TfBin @("fmt", "-check", "-recursive", "-diff")
    Write-Ok "terraform fmt -check"
    Invoke-Tool $TfBin @("validate", "-no-color")
    Write-Ok "terraform validate"
}

function Invoke-Plan {
    if ($Offline) { Fail "plan needs Azure access; drop -Offline" }
    Invoke-BuildFunctions
    Invoke-RenderVars
    Write-Step "plan"
    Invoke-Init $false
    Invoke-Tool $TfBin @("plan", "-input=false", "-var-file=$(ConvertTo-TfPath $TfVarsFile)", "-out=$(ConvertTo-TfPath $PlanFile)")
    Write-Ok "plan saved to $PlanFile"
}

function Invoke-Outputs {
    if ($Offline) { Fail "outputs reads state; drop -Offline" }
    Write-Step "outputs"
    Invoke-Init $false
    Invoke-Tool $TfBin @("output")
    $json = & $TfBin "-chdir=$InfraDir" output -json
    if ($LASTEXITCODE -eq 0) {
        [System.IO.File]::WriteAllText((Join-Path $StateDir "outputs.json"), ($json -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
        Write-Ok "saved $(Join-Path $StateDir 'outputs.json')"
    }
}

function Invoke-Deploy {
    if ($Offline) { Fail "deploy needs Azure access; drop -Offline" }
    Invoke-Preflight
    Invoke-BuildFunctions
    Invoke-RenderVars
    Write-Step "deploy (terraform apply)"
    Invoke-Init $false
    $a = @("apply", "-input=false", "-var-file=$(ConvertTo-TfPath $TfVarsFile)")
    if ($AutoApprove) { $a += "-auto-approve" }
    Invoke-Tool $TfBin $a
    Invoke-Outputs
    Write-Host ""
    Write-Host "Deployed to Azure. The Linux VM needs ~5 minutes after apply to install Docker and start Java containers." -ForegroundColor Green
}

function Invoke-Destroy {
    if ($Offline) { Fail "destroy needs Azure access; drop -Offline" }
    Invoke-Preflight
    Invoke-RenderVars
    if (-not $AutoApprove) {
        $answer = Read-Host "Type the project prefix '$Prefix' to DESTROY everything in subscription $SubscriptionId"
        if ($answer -ne $Prefix) { Fail "destroy cancelled" }
    }
    Write-Step "destroy (terraform destroy)"
    Invoke-Init $false
    Invoke-Tool $TfBin @("destroy", "-input=false", "-auto-approve", "-var-file=$(ConvertTo-TfPath $TfVarsFile)")
    Write-Ok "all Azure resources destroyed (state kept in $StateDir)"
}

function Show-Help {
    @"
nimbus-demo-lite-azure deployer (PowerShell)

Usage: .\deploy.ps1 [-Offline] [-Yes] [-EnvFile <path>] <command> [<command> ...]

Commands:
  preflight    check tools, paths and (unless -Offline) that az CLI matches AZURE_SUBSCRIPTION_ID
  render-vars  write STATE_DIR\terraform.tfvars.json from deploy.env
  validate     terraform init -backend=false + fmt -check + validate (no Azure needed)
  plan         build Azure Functions zip + terraform plan
  deploy       preflight + build + render-vars + terraform apply + outputs   (alias: all)
  outputs      print endpoints and save STATE_DIR\outputs.json
  destroy      terraform destroy (asks you to type the project prefix unless -Yes)
"@ | Write-Host
}

foreach ($c in $cmdList) {
    switch ($c) {
        "preflight"   { Invoke-Preflight }
        "render-vars" { Invoke-RenderVars }
        "validate"    { Invoke-Validate }
        "plan"        { Invoke-Plan }
        "deploy"      { Invoke-Deploy }
        "all"         { Invoke-Deploy }
        "apply"       { Invoke-Deploy }
        "outputs"     { Invoke-Outputs }
        "destroy"     { Invoke-Destroy }
        "help"        { Show-Help }
        default       { Show-Help; Fail "unknown command '$c'" }
    }
}
Write-Host "Done: $($cmdList -join ', ')" -ForegroundColor Green
