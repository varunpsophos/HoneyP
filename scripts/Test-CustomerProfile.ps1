<#
.SYNOPSIS
    Lightweight validation for customer-profile.json (Tier C — optional CI / pre-deploy gate).

.PARAMETER ProfilePath
    Path to profile JSON.

.PARAMETER Strict
    If set, exits with code 1 on warnings (use in pipelines).
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $ProfilePath,
    [switch] $Strict
)

$ErrorActionPreference = 'Stop'
$warnings = [System.Collections.Generic.List[string]]::new()
$errors = [System.Collections.Generic.List[string]]::new()

if (-not (Test-Path -LiteralPath $ProfilePath)) {
    Write-Error "Profile not found: $ProfilePath"
    exit 2
}

$p = Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
$d = $p.deployment
if (-not $d) {
    $errors.Add("deployment section missing")
}

function Test-CidrLike([string]$s) {
    return $s -match '^\d{1,3}(\.\d{1,3}){3}/\d{1,2}$'
}

if ($d -and $d.terraformAws -and $d.terraformAws.vpc_cidr) {
    $vpc = [string]$d.terraformAws.vpc_cidr
    if (-not (Test-CidrLike $vpc)) {
        $warnings.Add("terraformAws.vpc_cidr does not look like CIDR: $vpc")
    }
}

if ($p.discovery -and $p.discovery.network -and $p.discovery.network.segments) {
    foreach ($seg in @($p.discovery.network.segments)) {
        $cidr = [string]$seg.cidr
        if (-not (Test-CidrLike $cidr)) {
            $warnings.Add("discovery segment $($seg.name): cidr suspicious: $cidr")
        }
    }
}

$tierC = if ($d) { $d.tierC } else { $null }
$tierA = if ($d) { $d.tierA } else { $null }

if ($tierC -and $tierC.profileValidation) {
    $pv = $tierC.profileValidation
    $ports = @($pv.reservedHostPorts)
    $seen = @{}
    foreach ($po in $ports) {
        $k = "$po"
        if ($seen.ContainsKey($k)) {
            $warnings.Add("duplicate reservedHostPorts entry: $po")
        }
        $seen[$k] = $true
    }
}

if ($d -and $d.dockerCompose) {
    $dc = $d.dockerCompose
    $smbP = $null
    $dnsP = $null
    $rdpP = $null
    $ldapP = $null
    if ($tierA) {
        if ($tierA.smbHoneypot -and [bool]$tierA.smbHoneypot.enabled) { $smbP = [int]$tierA.smbHoneypot.hostPort }
        if ($tierA.dnsSinkhole -and [bool]$tierA.dnsSinkhole.enabled) { $dnsP = [int]$tierA.dnsSinkhole.hostPort }
        if ($tierA.rdpTcpTrap -and [bool]$tierA.rdpTcpTrap.enabled) { $rdpP = [int]$tierA.rdpTcpTrap.hostPort }
        if ($tierA.ldapHoneyPot -and [bool]$tierA.ldapHoneyPot.enabled) { $ldapP = [int]$tierA.ldapHoneyPot.hostPort }
    }
    $checkPorts = @{
        sshHostPort  = $dc.sshHostPort
        webHostPort  = $dc.webHostPort
        smbHostPort  = $smbP
        dnsHostPort  = $dnsP
        rdpHostPort  = $rdpP
        ldapHostPort = $ldapP
    }
    $vals = $checkPorts.GetEnumerator() | ForEach-Object { $_.Value } | Where-Object { $_ -ne $null }
    $grp = $vals | Group-Object
    foreach ($g in $grp) {
        if ($g.Count -gt 1) {
            $warnings.Add("duplicate listen port on host: $($g.Name) (check dockerCompose + tierA)")
        }
    }
}

if ($d -and $tierA -and $tierA.ldapHoneyPot -and [bool]$tierA.ldapHoneyPot.enabled) {
    $csvU = [string]$tierA.ldapHoneyPot.bindUsersCsv
    $csvP = [string]$tierA.ldapHoneyPot.bindPasswordsCsv
    $uc = ($csvU -split ',').Count
    $pc = ($csvP -split ',').Count
    if ($uc -ne $pc) {
        $warnings.Add("tierA.ldapHoneyPot: bindUsersCsv count ($uc) must match bindPasswordsCsv count ($pc)")
    }
}

if ($d -and $tierC -and $tierC.profileValidation -and [bool]$tierC.profileValidation.failOnCidrOverlap) {
    $tf = $d.terraformAws.vpc_cidr
    if ($tf -and $p.discovery.network.segments) {
        foreach ($seg in @($p.discovery.network.segments)) {
            if ([string]$seg.cidr -eq [string]$tf) {
                $warnings.Add("terraformAws.vpc_cidr equals discovery segment $($seg.name) — verify this is intentional (usually honeypot VPC should not equal corp LAN).")
            }
        }
    }
}

foreach ($w in $warnings) {
    Write-Warning $w
}
foreach ($e in $errors) {
    Write-Error $e
}

if ($errors.Count -gt 0) {
    exit 2
}
if ($Strict -and $warnings.Count -gt 0) {
    exit 1
}

Write-Host "Profile validation finished: $($warnings.Count) warning(s), $($errors.Count) error(s)." -ForegroundColor Green
