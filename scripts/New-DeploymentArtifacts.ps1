<#
.SYNOPSIS
    Reads profile/customer-profile.json and writes local artifacts (.env, Terraform tfvars, CoreDNS, compose helper, XDR snippets).

.PARAMETER ProfilePath
    Path to customer profile JSON (copy from profile/customer-profile.example.json).

.PARAMETER RepoRoot
    Root folder containing docker-compose.yml and terraform/. Default: parent of scripts/.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $ProfilePath,
    [string] $RepoRoot = ""
)

$ErrorActionPreference = 'Stop'

if (-not $RepoRoot) {
    $RepoRoot = Split-Path $PSScriptRoot -Parent
}

$profile = Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
$d = $profile.deployment
if (-not $d) {
    throw "profile.deployment missing — use profile/customer-profile.example.json as a template."
}

function Ensure-Dir([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

$dc = $d.dockerCompose
if (-not $dc) {
    throw "deployment.dockerCompose missing."
}

$tierA = $d.tierA

# ----- .env (core + Tier A tiers) -----
$envLines = [System.Collections.Generic.List[string]]::new()
$envLines.Add("# Generated from $ProfilePath — do not commit")
$envLines.Add("HONEYPOT_SSH_HOST_PORT=$($dc.sshHostPort)")
$envLines.Add("HONEYPOT_WEB_HOST_PORT=$($dc.webHostPort)")
$envLines.Add("HONEYPOT_WEB_CONTAINER_PORT=$($dc.webContainerPort)")

$composeProfiles = [System.Collections.Generic.List[string]]::new()

if ($tierA -and $tierA.smbHoneypot -and [bool]$tierA.smbHoneypot.enabled) {
    $smb = $tierA.smbHoneypot
    $share = [string]$smb.shareName
    $browse = if ($smb.shareSpecBrowse) { [string]$smb.shareSpecBrowse } else { 'yes' }
    $ro = if ($smb.shareSpecReadOnly) { [string]$smb.shareSpecReadOnly } else { 'no' }
    $guest = if ($smb.shareSpecGuestOk) { [string]$smb.shareSpecGuestOk } else { 'no' }
    $users = if ($smb.shareSpecUsersList) { [string]$smb.shareSpecUsersList } else { [string]$smb.username }
    $spec = "$share;/share;$browse;$ro;$guest;$users"
    $envLines.Add("HONEYPOT_SMB_HOST_PORT=$([int]$smb.hostPort)")
    $envLines.Add("HONEYPOT_SMB_USER=$([string]$smb.username)")
    $envLines.Add("HONEYPOT_SMB_PASSWORD=$([string]$smb.password)")
    $envLines.Add('HONEYPOT_SMB_SHARE_SPEC=' + $spec)
    if ($smb.composeProfile) { $composeProfiles.Add([string]$smb.composeProfile) }
}

if ($tierA -and $tierA.dnsSinkhole -and [bool]$tierA.dnsSinkhole.enabled) {
    $dns = $tierA.dnsSinkhole
    $envLines.Add("HONEYPOT_DNS_HOST_PORT=$([int]$dns.hostPort)")
    if ($dns.composeProfile) { $composeProfiles.Add([string]$dns.composeProfile) }
}

if ($tierA -and $tierA.rdpTcpTrap -and [bool]$tierA.rdpTcpTrap.enabled) {
    $rdp = $tierA.rdpTcpTrap
    $envLines.Add("HONEYPOT_RDP_HOST_PORT=$([int]$rdp.hostPort)")
    if ($rdp.composeProfile) { $composeProfiles.Add([string]$rdp.composeProfile) }
}

if ($tierA -and $tierA.ldapHoneyPot -and [bool]$tierA.ldapHoneyPot.enabled) {
    $lad = $tierA.ldapHoneyPot
    $envLines.Add("HONEYPOT_LDAP_HOST_PORT=$([int]$lad.hostPort)")
    $envLines.Add("HONEYPOT_LDAP_ROOT=$([string]$lad.ldapRoot)")
    $envLines.Add("HONEYPOT_LDAP_ADMIN_USER=$([string]$lad.adminUsername)")
    $envLines.Add("HONEYPOT_LDAP_ADMIN_PASSWORD=$([string]$lad.adminPassword)")
    $envLines.Add("HONEYPOT_LDAP_USERS=$([string]$lad.bindUsersCsv)")
    $envLines.Add("HONEYPOT_LDAP_PASSWORDS=$([string]$lad.bindPasswordsCsv)")
    if ($lad.composeProfile) { $composeProfiles.Add([string]$lad.composeProfile) }
}

$envPath = Join-Path $RepoRoot ".env"
$envLines | Set-Content -LiteralPath $envPath -Encoding UTF8
Write-Host "Wrote $envPath" -ForegroundColor Green

# ----- CoreDNS -----
if ($tierA -and $tierA.dnsSinkhole -and [bool]$tierA.dnsSinkhole.enabled) {
    $dns = $tierA.dnsSinkhole
    $corednsDir = Join-Path $RepoRoot "generated/coredns"
    Ensure-Dir $corednsDir

    $fwds = @($dns.upstreamForwarders) -join ' '
    if (-not $fwds.Trim()) { $fwds = '8.8.8.8 8.8.4.4' }

    $coreLines = [System.Collections.Generic.List[string]]::new()
    $coreLines.Add('# Generated — CoreDNS')
    $coreLines.Add(".:53 {")
    $coreLines.Add("    forward . $fwds")
    $coreLines.Add("    log")
    $coreLines.Add("    errors")
    $coreLines.Add("}")

    $zones = @()
    if ($dns.authoritativeZones) {
        $zones = @($dns.authoritativeZones)
    }
    foreach ($z in $zones) {
        $zone = [string]$z.zone
        $coreLines.Add("$zone:53 {")
        $coreLines.Add("    hosts {")
        foreach ($r in @($z.records)) {
            $line = '        {0} {1}' -f [string]$r.ipv4, [string]$r.fqdn
            $coreLines.Add($line)
        }
        $coreLines.Add("    }")
        $coreLines.Add("}")
    }

    $corePath = Join-Path $corednsDir "Corefile"
    $coreLines | Set-Content -LiteralPath $corePath -Encoding UTF8
    Write-Host "Wrote $corePath" -ForegroundColor Green
}

# ----- Docker compose helper (Tier A profiles) -----
$runPath = Join-Path $RepoRoot "generated/run-extended-compose.sh"
Ensure-Dir (Split-Path $runPath -Parent)
if ($composeProfiles.Count -gt 0) {
    $uniq = $composeProfiles | Select-Object -Unique
    $profArgs = ($uniq | ForEach-Object { "--profile $_" }) -join ' '
    $scriptContent = @(
        '#!/bin/sh',
        'set -e',
        'cd "$(dirname "$0")/.."',
        "docker compose -f docker-compose.yml -f docker-compose.tiers.yml $profArgs up -d --build",
        ''
    ) -join "`n"
    Set-Content -LiteralPath $runPath -Value $scriptContent -Encoding UTF8
    Write-Host "Wrote $runPath (chmod +x if needed)" -ForegroundColor Green

    $ps1Path = Join-Path $RepoRoot "generated/run-extended-compose.ps1"
    $ps1 = @(
        '$ErrorActionPreference = "Stop"',
        "Set-Location (Split-Path `$PSScriptRoot -Parent)",
        "& docker compose -f docker-compose.yml -f docker-compose.tiers.yml $profArgs up -d --build"
    ) -join "`n"
    Set-Content -LiteralPath $ps1Path -Value $ps1 -Encoding UTF8
    Write-Host "Wrote $ps1Path" -ForegroundColor Green
}

# ----- Terraform -----
$tf = $d.terraformAws
$tfvars = [ordered]@{
    region                    = $tf.region
    name_prefix               = $tf.name_prefix
    vpc_cidr                  = $tf.vpc_cidr
    public_subnet_cidr        = $tf.public_subnet_cidr
    siem_cidr                 = $tf.siem_cidr
    ingress_cidrs             = @($tf.ingress_cidrs)
    unrestricted_egress_cidrs = @($tf.unrestricted_egress_cidrs)
    tags                      = $(if ($tf.tags) { $tf.tags } else { @{} })
}

$tfvarsPath = Join-Path $RepoRoot "terraform/customer.auto.tfvars.json"
$tfvars | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $tfvarsPath -Encoding UTF8
Write-Host "Wrote $tfvarsPath" -ForegroundColor Green

# ----- XDR queries -----
$s = $d.sophos
if ($s) {
    $hints = $s.xdrFieldHints
    $dst = "destination.ip"
    $src = "source.ip"
    $dp = "destination.port"
    $pcl = "process.command_line"
    $etNet = "network_connection"
    $etProc = "process"
    if ($hints) {
        if ($hints.networkDestinationIp) { $dst = [string]$hints.networkDestinationIp }
        if ($hints.networkSourceIp) { $src = [string]$hints.networkSourceIp }
        if ($hints.networkDestinationPort) { $dp = [string]$hints.networkDestinationPort }
        if ($hints.processCommandLine) { $pcl = [string]$hints.processCommandLine }
        if ($hints.eventTypeNetwork) { $etNet = [string]$hints.eventTypeNetwork }
        if ($hints.eventTypeProcess) { $etProc = [string]$hints.eventTypeProcess }
    }

    $honeypotList = @($s.honeypotSubnetsForQuery)
    $corpList = @($s.corpSubnetsForQuery)
    $hp = ($honeypotList | ForEach-Object { "`"$_`"" }) -join ' OR '
    $corp = ($corpList | ForEach-Object { "`"$_`"" }) -join ' OR '
    $scanners = @($s.allowlistScannerIps)
    $notScan = ""
    if ($scanners.Count -gt 0) {
        $sn = ($scanners | ForEach-Object { "`"$_`"" }) -join ' OR '
        $notScan = " AND NOT ${src}:($sn)"
    }

    $canary = if ($s.canaryFilenameSubstring) { [string]$s.canaryFilenameSubstring } else { "CANARY_FILENAME" }
    $incPorts = $true
    if ($s.PSObject.Properties.Name -contains 'includeProtocolPortQueries') {
        $incPorts = [bool]$s.includeProtocolPortQueries
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('# Generated from customer profile — tune field names in Sophos Live Discover.')
    $lines.Add('')

    if ($honeypotList.Count -gt 0) {
        $lines.Add('# Connections toward honeypot subnets (any port)')
        $lines.Add("event.type:$etNet AND ${dst}:($hp)$notScan")
        $lines.Add('')

        if ($incPorts) {
            $lines.Add('# SMB (TCP 445) toward honeypot ranges')
            $lines.Add("event.type:$etNet AND ${dp}:445 AND ${dst}:($hp)$notScan")
            $lines.Add('')
            $lines.Add('# RDP (TCP 3389) toward honeypet ranges — include if you expose RDP decoys')
            $lines.Add("event.type:$etNet AND ${dp}:3389 AND ${dst}:($hp)$notScan")
            $lines.Add('')
            $lines.Add('# LDAP (TCP 389) toward honeypot ranges — map 1389→389 if DNAT wraps')
            $lines.Add("event.type:$etNet AND (${dp}:389 OR ${dp}:1389) AND ${dst}:($hp)$notScan")
            $lines.Add('')
            $lines.Add('# DNS (UDP/TCP 53) toward honeypot ranges — internal resolvers forwarding to decoy DNS')
            $lines.Add("event.type:$etNet AND ${dp}:53 AND ${dst}:($hp)$notScan")
            $lines.Add('')
        }
    }

    $lines.Add('# Process activity referencing canary filename')
    $lines.Add("event.type:$etProc AND ${pcl}:*$canary*")
    $lines.Add('')

    if ($honeypotList.Count -gt 0 -and $corpList.Count -gt 0) {
        $lines.Add('# Pivot attempt: traffic leaving honeypot ranges toward corp')
        $lines.Add("${src}:($hp) AND ${dst}:($corp)")
        $lines.Add('')
    }

    $acctList = @($s.honeyAccountsForQuery)
    if ($acctList.Count -gt 0) {
        $acct = ($acctList | ForEach-Object { "`"$_`"" }) -join ' OR '
        $lines.Add('# Honey AD / identity names (if ingested)')
        $lines.Add("# target.user.name:($acct)")
    }

    $xdrPath = Join-Path $RepoRoot "sophos/xdr-queries.generated.txt"
    $lines | Set-Content -LiteralPath $xdrPath -Encoding UTF8
    Write-Host "Wrote $xdrPath" -ForegroundColor Green
}
