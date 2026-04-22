<#
.SYNOPSIS
    Creates AD decoy OU, honey service-style user, and honey SPN — values driven by parameters or customer profile JSON.

.PARAMETER ProfilePath
    Path to customer profile (see profile/customer-profile.example.json). Uses deployment.activeDirectory.* when parameters are omitted.

.PARAMETER HoneyPassword
    Optional secure string; if omitted, uses Read-Host (or fails if NonInteractive).

.NOTES
    Run from Tier-0 / delegated OU admin on a DC or RSAT host. Vault all honey passwords; rotate on exposure.
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $ProfilePath,
    [string] $DomainDN,
    [string] $DecoyOuName,
    [string] $HoneySamAccountName,
    [string] $HoneySpnServiceClass,
    [string] $HoneySpnHost,
    [SecureString] $HoneyPassword
)

$ErrorActionPreference = 'Stop'

if ($ProfilePath) {
    if (-not (Test-Path -LiteralPath $ProfilePath)) {
        throw "Profile not found: $ProfilePath"
    }
    $prof = Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $ad = $prof.deployment.activeDirectory
    if (-not $ad) {
        throw "deployment.activeDirectory missing in profile."
    }
    if (-not $DomainDN) { $DomainDN = [string]$ad.domainDN }
    if (-not $DecoyOuName) { $DecoyOuName = [string]$ad.decoyOuName }
    if (-not $HoneySamAccountName) { $HoneySamAccountName = [string]$ad.honeySamAccountName }
    if (-not $HoneySpnServiceClass) { $HoneySpnServiceClass = [string]$ad.honeySpnServiceClass }
    if (-not $HoneySpnHost) { $HoneySpnHost = [string]$ad.honeySpnHost }
}

[bool] $PasswordNeverExpires = $false
if ($ProfilePath -and $ad -and $ad.PSObject.Properties.Name -contains 'passwordNeverExpires') {
    $PasswordNeverExpires = [bool]$ad.passwordNeverExpires
}

if (-not $DomainDN -or -not $DecoyOuName -or -not $HoneySamAccountName) {
    throw "Specify -ProfilePath or explicit -DomainDN, -DecoyOuName, and -HoneySamAccountName."
}

if (-not $HoneySpnServiceClass) { $HoneySpnServiceClass = "HTTP" }
if (-not $HoneySpnHost) {
    $HoneySpnHost = if ($env:USERDNSDOMAIN) { "fakeappsvc.$($env:USERDNSDOMAIN)" } else { throw "Set -HoneySpnHost or USERDNSDOMAIN." }
}

$OuDN = "OU=$DecoyOuName,$DomainDN"

if (-not $PSCmdlet.ShouldProcess($DomainDN, "Create honey OU and user")) {
    Write-Host "WhatIf / canceled." -ForegroundColor Yellow
    exit 0
}

if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    Write-Error "ActiveDirectory module required (RSAT or DC)."
}

Import-Module ActiveDirectory

if (-not $HoneyPassword) {
    $HoneyPassword = Read-Host "Enter long random honey password (store in vault after run)" -AsSecureString
}

if (-not (Get-ADOrganizationalUnit -Filter "distinguishedName -eq '$OuDN'" -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name $DecoyOuName -Path $DomainDN -ProtectedFromAccidentalDeletion $true
}

if (-not (Get-ADUser -Filter "SamAccountName -eq '$HoneySamAccountName'" -ErrorAction SilentlyContinue)) {
    $upnSuffix = $env:USERDNSDOMAIN
    if (-not $upnSuffix) { throw "Cannot build UPN: USERDNSDOMAIN empty." }

    New-ADUser -Name $HoneySamAccountName `
        -SamAccountName $HoneySamAccountName `
        -UserPrincipalName "$HoneySamAccountName@$upnSuffix" `
        -Path $OuDN `
        -AccountPassword $HoneyPassword `
        -Enabled $true `
        -PasswordNeverExpires:$PasswordNeverExpires `
        -ChangePasswordAtLogon:$false

    $spn = "$HoneySpnServiceClass/$HoneySpnHost"
    Set-ADUser -Identity $HoneySamAccountName -ServicePrincipalNames @{ Add = $spn }
}
else {
    Write-Warning "User $HoneySamAccountName already exists — skipping creation."
}

Write-Host "Honey objects ready. Monitor Kerberos / logon activity for $HoneySamAccountName (SPN: $HoneySpnServiceClass/$HoneySpnHost)." -ForegroundColor Green
