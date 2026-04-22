<#
.SYNOPSIS
    Deploys canary file paths, registry seed, and optional database-decoy files — driven by parameters or customer profile.

.PARAMETER ProfilePath
    Path to customer profile; uses deployment.endpoint.* when individual parameters are omitted.

.NOTES
    Deploy via Intune/SCCM as SYSTEM where possible. Desktop bait follows deployDesktopBait from profile unless overridden.
#>

[CmdletBinding()]
param(
    [string] $ProfilePath,
    [string] $CompanyFolderName,
    [string] $CanarySubfolder,
    [string] $CanaryFileName,
    [string] $RegistryKeyRelative,
    [bool] $DeployDesktopBait = $false,
    [string] $DesktopBaitFileName
)

$ErrorActionPreference = 'Stop'

$ep = $null
if ($ProfilePath) {
    if (-not (Test-Path -LiteralPath $ProfilePath)) {
        throw "Profile not found: $ProfilePath"
    }
    $prof = Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $ep = $prof.deployment.endpoint
    if (-not $ep) {
        throw "deployment.endpoint missing in profile."
    }
    if (-not $CompanyFolderName) { $CompanyFolderName = [string]$ep.companyFolderName }
    if (-not $CanarySubfolder) { $CanarySubfolder = [string]$ep.canarySubfolder }
    if (-not $CanaryFileName) { $CanaryFileName = [string]$ep.canaryFileName }
    if (-not $RegistryKeyRelative) { $RegistryKeyRelative = [string]$ep.registryKeyRelative }
    if (-not $PSBoundParameters.ContainsKey('DeployDesktopBait')) {
        if ($ep.PSObject.Properties.Name -contains 'deployDesktopBait') {
            $DeployDesktopBait = [bool]$ep.deployDesktopBait
        }
    }
    if (-not $DesktopBaitFileName) { $DesktopBaitFileName = [string]$ep.desktopBaitFileName }
}

if (-not $CompanyFolderName) { $CompanyFolderName = "Company" }
if (-not $CanarySubfolder) { $CanarySubfolder = "Canary" }
if (-not $CanaryFileName) { $CanaryFileName = "Finance_Q1_Salaries.zip.txt" }
if (-not $RegistryKeyRelative) { $RegistryKeyRelative = "Canary" }
if (-not $DesktopBaitFileName) { $DesktopBaitFileName = "VPN_Client_Backup_OLD.zip.readme.txt" }

$CanaryDir = Join-Path (Join-Path $env:ProgramData $CompanyFolderName) $CanarySubfolder
New-Item -Path $CanaryDir -ItemType Directory -Force | Out-Null

$CanaryFile = Join-Path $CanaryDir $CanaryFileName
@(
    "CANARY — not real data. ID=$(New-Guid)"
    "Contact security if accessed outside authorized testing."
) | Set-Content -Path $CanaryFile -Encoding ASCII

if ($DeployDesktopBait -and $env:USERNAME -ne 'SYSTEM' -and $env:USERPROFILE) {
    $DesktopBait = Join-Path $env:USERPROFILE "Desktop\$DesktopBaitFileName"
    $desktopDir = Split-Path $DesktopBait -Parent
    if (Test-Path $desktopDir) {
        "CANARY desktop bait" | Set-Content -Path $DesktopBait -Encoding ASCII -ErrorAction SilentlyContinue
    }
}

if ($ep -and $ep.PSObject.Properties.Name -contains 'databaseHoneyArtifacts' -and $ep.databaseHoneyArtifacts) {
    $root = Join-Path $env:ProgramData $CompanyFolderName
    foreach ($a in @($ep.databaseHoneyArtifacts)) {
        $rel = ([string]$a.relativePath) -replace '/', [IO.Path]::DirectorySeparatorChar
        $dest = Join-Path $root $rel
        $dir = Split-Path $dest -Parent
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        Set-Content -LiteralPath $dest -Value ([string]$a.contents) -Encoding UTF8
    }
    Write-Host "Database honey artifacts written under $root" -ForegroundColor Green
}

$RegPath = "HKLM:\SOFTWARE\$CompanyFolderName\$RegistryKeyRelative"
New-Item -Path $RegPath -Force | Out-Null
New-ItemProperty -Path $RegPath -Name "Seed" -Value (New-Guid).Guid -PropertyType String -Force | Out-Null

Write-Host "Canary deployed: $CanaryFile" -ForegroundColor Green
