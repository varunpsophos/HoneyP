# SophosHoneypot

**Deception tooling that fits your customer—not the other way around.**

This repository helps you deploy honeypots, honeytokens, and Active Directory tripwires, then hook detections into **Sophos Central / XDR**. Every environment is different, so configuration lives in **one JSON profile per engagement**. Scripts generate the files Docker, Terraform, and analysts actually use.

**New here?** Read **[USER_GUIDE.md](USER_GUIDE.md)** for a full end-user explanation of how the pieces work together, what to deploy when, and how this fits into Sophos.

---

## Why this exists

Attackers probe SSH, RDP, web endpoints, shares, and identities. Low-noise **decoys** buy time and signal when someone touches something they should never find. This kit gives you:

- **Docker** honeypots (SSH + simple web listener) with ports driven by config  
- **Optional Tier A** extras in **`docker-compose.tiers.yml`**: SMB, CoreDNS decoy zones, **RDP TCP trap**, LDAP honey binds (plus canary-token guidance)  
- **Tier B / C** documentation for **firewall log contracts**, **Sophos policy naming**, **rotation/KPIs**, and **`Test-CustomerProfile.ps1`** validation  
- **Terraform** for an isolated AWS “honeynet-style” VPC pattern  
- **PowerShell** for AD honey objects, endpoint canaries, and fake DB connection bait  
- **Starter XDR queries** (including optional port-scoped rows) from *your* subnets—not generic examples  

Nothing here replaces your change-control, firewall policy, or MDR runbooks. It **does** give you repeatable artifacts you can review and ship safely.

---

## Before you start

You’ll get the most out of this if you have:

| You’ll need | Why |
|-------------|-----|
| **Docker** (Compose v2) | Run the honeypot containers locally or on a DMZ host |
| **PowerShell** (`pwsh` or Windows PowerShell) | Profile-driven scripts live here |
| **Terraform** (optional) | Only if you use the AWS layout |
| **Sophos Endpoint / Firewall / XDR access** | To tune alerts and field names in Live Discover |

**Important:** Do not reuse one customer’s profile for another. Subnets, honey account names, and Sophos query field names all change. The repo ships an **example** profile only; real profiles stay on disk and are **gitignored** so secrets don’t leak.

---

## Try it in a few minutes

### 1. Clone this repo

```bash
git clone https://github.com/YOUR_USERNAME/SophosHoneypot.git
cd SophosHoneypot
```

*(Replace the URL with yours after you publish—see [Publish to GitHub](#publish-to-github) below.)*

### 2. Create your customer profile

```bash
cp profile/customer-profile.example.json profile/customer-profile.json
```

Edit `customer-profile.json`:

- **`discovery`** — capture how the customer works (AD vs Entra, network shape, Sophos products). Great for documentation and design reviews; scripts don’t read this section automatically yet.
- **`deployment`** — the knobs that **do** drive automation: AD names, ports, Terraform CIDRs, honeypot IPs for queries, etc.

### 3. Generate config files from the profile

From the repo root (PowerShell):

```powershell
.\scripts\New-DeploymentArtifacts.ps1 -ProfilePath .\profile\customer-profile.json
```

That creates (locally, not safe to commit):

| Output | What it’s for |
|--------|----------------|
| `.env` | Docker Compose port variables (core + Tier A listeners when enabled) |
| `terraform/customer.auto.tfvars.json` | Terraform variables (auto-loaded) |
| `sophos/xdr-queries.generated.txt` | Paste/tune in Sophos Live Discover |
| `generated/coredns/Corefile` | CoreDNS zones when **Tier A DNS** is enabled |
| `generated/run-extended-compose.(sh|ps1)` | Starts **`docker-compose.tiers.yml`** with the right **`--profile`** flags |

### 4. Start the honeypots (optional smoke test)

```bash
docker compose up -d
```

Default ports are **2222** (SSH honeypot) and **8080** (web echo) if you skip the generator; with a generated `.env`, ports match your profile.

### 4b. Optional: Tier A protocol stack (SMB, DNS, RDP trap, LDAP)

If `deployment.tierA` has services **enabled** in your profile and you regenerated artifacts:

```bash
chmod +x generated/run-extended-compose.sh
./generated/run-extended-compose.sh
```

Or run **`generated/run-extended-compose.ps1`** on Windows. See **[docs/tier-a-protocol-decoys.md](docs/tier-a-protocol-decoys.md)** for behavior and ports (defaults avoid binding **53**/**445** on privileged macOS/Linux hosts).

### 5. Optional: AWS network shell

```bash
cd terraform
terraform init
terraform apply
```

Tighten egress in real life—don’t leave wide-open outbound on production honeypots.

### 6. Optional: AD and endpoints

```powershell
.\scripts\ad-deception.ps1 -ProfilePath .\profile\customer-profile.json
.\scripts\endpoint-honeytokens.ps1 -ProfilePath .\profile\customer-profile.json
```

Run AD scripts from a suitable admin context (Tier-0 / delegated OU). Endpoint script is typically deployed via Intune or similar.

---

## How the profile maps to tools (simple view)

Think of **`deployment`** as the remote control:

| Section | Points to |
|---------|-----------|
| `activeDirectory` | `scripts/ad-deception.ps1` |
| `endpoint` | `scripts/endpoint-honeytokens.ps1` |
| `dockerCompose` | `.env` → `docker-compose.yml` |
| `terraformAws` | `terraform/customer.auto.tfvars.json` |
| `sophos` | `sophos/xdr-queries.generated.txt` |
| `tierA` | `.env`, `generated/coredns/`, `generated/run-extended-compose.*`, `docker-compose.tiers.yml` |
| `tierB` | Documented playbook—firewall syslog fields + Sophos tagging intent (`docs/tier-b-sophos-integration.md`) |
| `tierC` | Rotation/KPI hints + `Test-CustomerProfile.ps1` (`docs/tier-c-operations.md`) |

`sophos.xdrFieldHints` helps generated queries match **your** tenant’s field names—they still vary by Sophos version, so plan a quick validation in Live Discover after the first alerts. Use **`includeProtocolPortQueries`** for SMB/RDP/LDAP/DNS predicates.

---

## What’s in the repo

| Path | Purpose |
|------|---------|
| `USER_GUIDE.md` | Full end-user explanation (concepts, workflow, FAQ) |
| `docs/tier-*.md` | Tier A/B/C reference (protocol decoys, Sophos ops, KPIs / validation) |
| `profile/customer-profile.example.json` | Safe template committed to Git |
| `scripts/New-DeploymentArtifacts.ps1` | Profile → `.env`, Terraform JSON, CoreDNS, compose helper, XDR text |
| `scripts/Test-CustomerProfile.ps1` | Optional profile validation (ports, CIDR shapes, LDAP CSV) |
| `docker-compose.yml` | Cowrie-style SSH + HTTP echo |
| `docker-compose.tiers.yml` | SMB, DNS, RDP trap, LDAP (Compose **profiles**) |
| `containers/rdp-tcp-trap/` | Minimal Python **TCP 3389** listener (build via compose `--build`) |
| `terraform/` | Minimal isolated VPC pattern for honeypots |
| `scripts/ad-deception.ps1` | Honey OU / user / SPN |
| `scripts/endpoint-honeytokens.ps1` | Canary files, registry marker, optional DB-decoy files |
| `.env.example` | Documents Compose variables |

Generated files (`customer-profile.json`, `.env`, etc.) are listed in `.gitignore`.

---

## Stay safe

- Put honeypots in a **dedicated VLAN or cloud VPC** with **no casual route** into production LANs.  
- **Block** outbound from honeynets toward internal RFC1918 except what you explicitly need (agents, syslog, etc.).  
- Honey credentials must **never** unlock real apps—only decoy objects.

---

## Publish to GitHub

If this folder isn’t a Git repo yet:

```bash
cd /path/to/SophosHoneypot
git init
git add .
git commit -m "Initial commit: Sophos-aligned deception toolkit"
```

**Option A — GitHub CLI** (install `gh`, run `gh auth login` once):

```bash
gh repo create SophosHoneypot --public --source=. --remote=origin --push
```

**Option B — GitHub website**

1. Create a **new empty** repository (no README) under your account.  
2. Then:

```bash
git remote add origin https://github.com/YOUR_USERNAME/SophosHoneypot.git
git branch -M main
git push -u origin main
```

Never push `customer-profile.json`, `.env`, or generated tfvars—they contain customer-specific detail and are ignored by default.

If **`git init` fails** inside some editors (sandboxed environments may block `.git/hooks`), run the same Git commands from **Terminal.app** or **iTerm** on your Mac.

---

## License

No license file is included by default. Add one (e.g. MIT) if you want others to reuse the tooling under clear terms.

---

Questions or improvements welcome via issues or PRs.
