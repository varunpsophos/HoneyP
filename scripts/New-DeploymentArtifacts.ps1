<#
.SYNOPSIS
    Reads profile/customer-profile.json and writes repo-root .env + terraform/customer.auto.tfvars.json.

.DESCRIPTION
    Every customer differs — keep one JSON profile per engagement and regenerate local artifacts.
    Run from repo root or pass -RepoRoot.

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

$dc = $d.dockerCompose
$tf = $d.terraformAws

$envLines = @(
    "# Generated from $ProfilePath — do not commit real customer .env",
    "HONEYPOT_SSH_HOST_PORT=$($dc.sshHostPort)",
    "HONEYPOT_WEB_HOST_PORT=$($dc.webHostPort)",
    "HONEYPOT_WEB_CONTAINER_PORT=$($dc.webContainerPort)"
)

$envPath = Join-Path $RepoRoot ".env"
$envLines -join "`n" | Set-Content -LiteralPath $envPath -Encoding UTF8 -NoNewline:$false
Write-Host "Wrote $envPath" -ForegroundColor Green

$tfvars = [ordered]@{
    region                     = $tf.region
    name_prefix                = $tf.name_prefix
    vpc_cidr                   = $tf.vpc_cidr
    public_subnet_cidr         = $tf.public_subnet_cidr
    siem_cidr                  = $tf.siem_cidr
    ingress_cidrs              = @($tf.ingress_cidrs)
    unrestricted_egress_cidrs  = @($tf.unrestricted_egress_cidrs)
    tags                       = $(if ($tf.tags) { $tf.tags } else { @{} })
}

$tfvarsPath = Join-Path $RepoRoot "terraform/customer.auto.tfvars.json"
$tfvarsJson = $tfvars | ConvertTo-Json -Depth 10
Set-Content -LiteralPath $tfvarsPath -Value $tfvarsJson -Encoding UTF8
Write-Host "Wrote $tfvarsPath" -ForegroundColor Green

$s = $d.sophos
if ($s) {
    $hints = $s.xdrFieldHints
    $dst = "destination.ip"
    $src = "source.ip"
    $pcl = "process.command_line"
    $etNet = "network_connection"
    $etProc = "process"
    if ($hints) {
        if ($hints.networkDestinationIp) { $dst = [string]$hints.networkDestinationIp }
        if ($hints.networkSourceIp) { $src = [string]$hints.networkSourceIp }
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

    $lines = @(
        "# Generated from customer profile — adapt field names to your Sophos schema if alerts misfire.",
        ""
    )
    if ($honeypotList.Count -gt 0) {
        $lines += "# Internal hosts connecting toward honeypot ranges"
        $lines += "event.type:$etNet AND ${dst}:($hp)$notScan"
        $lines += ""
    }
    $lines += "# Process activity referencing canary filename"
    $lines += "event.type:$etProc AND ${pcl}:*$canary*"
    $lines += ""
    if ($honeypotList.Count -gt 0 -and $corpList.Count -gt 0) {
        $lines += "# Pivot attempt: traffic leaving honeypot ranges toward corp"
        $lines += "${src}:($hp) AND ${dst}:($corp)"
    }
    elseif ($honeypotList.Count -eq 0) {
        $lines += "# (Optional: set deployment.sophos.honeypotSubnetsForQuery for network/pivot queries.)"
    }

    $acctList = @($s.honeyAccountsForQuery)
    if ($acctList.Count -gt 0) {
        $acct = ($acctList | ForEach-Object { "`"$_`"" }) -join ' OR '
        $lines += ""
        $lines += "# Honey AD / identity names (if ingested into XDR)"
        $lines += "# target.user.name:($acct)"
    }

    $xdrPath = Join-Path $RepoRoot "sophos/xdr-queries.generated.txt"
    $lines -join "`n" | Set-Content -LiteralPath $xdrPath -Encoding UTF8
    Write-Host "Wrote $xdrPath" -ForegroundColor Green
}
