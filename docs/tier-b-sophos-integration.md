# Tier B — Sophos alignment (logging contract & policy pack)

Tier B is mostly **design guidance** stored under `deployment.tierB` in the customer profile. It keeps firewall, endpoint, and XDR teams aligned without hard-coding tenant-specific Sophos IDs.

## Firewall logging contract

Use **`deployment.tierB.firewallLoggingContract`** as a checklist:

- Give each honeypot DNAT rule a stable **`decoy_id`** (matches profile / runbook).  
- Emit syslog/CEF with **`customer_id`**, **`nat_dst_ip`**, **`nat_dst_port`**, **`decoy_segment`**.  
- Forward to the same SIEM path used for Sophos Firewall integration so **correlation queries** can join DNAT hits with endpoint processes.

Goal: when XDR shows an internal host talking to a honeypot IP, your firewall row proves **which published service** was targeted.

## Sophos “policy pack”

Use **`deployment.tierB.sophosPolicyPack`** for naming conventions:

| Idea | Why |
|------|-----|
| **`deviceNamePrefix`** (e.g. `HP-`) | Quick eyeball in Central device lists |
| **`recommendedTags`** | Consistent filters for dashboards and automation |
| **`isolateEndpointOnHoneyTouch`** | Document intent: optionally drive **automatic isolation** when a corp endpoint touches a honeypot without an approved scanner role |

Implementation is **manual in Sophos Central** (policies differ per SKU). This repo does not call the Sophos API.

## XDR queries

`New-DeploymentArtifacts.ps1` adds **port-scoped** rows when `deployment.sophos.includeProtocolPortQueries` is true (SMB **445**, RDP **3389**, LDAP **389/1389**, DNS **53**). Adjust field names using `xdrFieldHints`, including **`networkDestinationPort`** where needed.
