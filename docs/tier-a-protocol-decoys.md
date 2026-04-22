# Tier A — Protocol decoys (SMB, DNS, RDP, LDAP, tokens)

Tier A adds **network-facing and internal-protocol** deception on top of the core SSH + web stack.

## What ships in this repo

| Capability | Implementation | Signal |
|------------|----------------|--------|
| **SMB** | `dperson/samba` in `docker-compose.tiers.yml` (profile `smb`) | Unexpected SMB to a host that only serves a decoy share |
| **DNS** | CoreDNS with a generated `generated/coredns/Corefile` (profile `dns`) | Clients resolving “internal” names you published only in decoy DNS |
| **RDP** | Minimal **TCP trap** (`containers/rdp-tcp-trap`) — logs connections; **not** a full RDP stack (profile `rdp`) | Anything hitting TCP/3389 on the listener IP |
| **LDAP** | `bitnami/openldap` with honey bind users from the profile (profile `ldap`) | Successful or attempted binds using **only** honey DNs/passwords |
| **Canary tokens** | **Documentation** in `deployment.tierA.canaryTokens` — use vendor DNS/web/token callbacks | Out-of-band callbacks when a link or token is loaded |

## How to enable

1. Set `deployment.tierA.*.enabled` and ports in **`profile/customer-profile.json`**.  
2. Run **`scripts/New-DeploymentArtifacts.ps1`**.  
3. Start extended stack:

```bash
chmod +x generated/run-extended-compose.sh
./generated/run-extended-compose.sh
```

Or use PowerShell: **`generated/run-extended-compose.ps1`**.

The helper includes **`--build`** so the RDP trap image builds once locally.

## Operational notes

- **SMB**: Default host port **1445→445** avoids binding privileged **445** on shared laptops. Use **445** on dedicated honeypot VMs if policy allows.  
- **DNS**: Container listens on **5353→53** by default so macOS/Linux root ports are avoided; point internal resolvers or conditional forwarders at this service only in lab/DMZ.  
- **RDP trap**: Expect RDP clients to **error**—you still get connection logs. For full protocol emulation use a dedicated commercial or research honeypot and swap the service.  
- **LDAP**: `bindUsersCsv` and `bindPasswordsCsv` must have **matching counts** (validated by `Test-CustomerProfile.ps1`). Never reuse these passwords in production LDAP.  
- **Canary tokens**: Prefer your org’s approved token vendor; record token IDs in your IR system, not in Git.

## Database / file decoys (endpoint)

`deployment.endpoint.databaseHoneyArtifacts` creates **fake connection strings** (e.g. JDBC) under `%ProgramData%\<Company>\...` via `endpoint-honeytokens.ps1`. Tune Sophos / DLP rules for unusual archive or exfil touching those paths.
