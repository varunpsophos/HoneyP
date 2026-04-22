# End user guide: how SophosHoneypot works

This document is for **security engineers, consultants, and IT staff** who will install, configure, and operate the toolkit. It explains the *idea* behind the project, *what each part does*, and *how to use it* without getting lost in file names.

For a short “install and run” path, start with the [README](README.md). Use *this* guide when you need the full picture or you are explaining the system to someone else.

---

## 1. What you are building (in plain terms)

**Deception** means putting out **bait** that real users and normal automation should never touch. If something *does* touch the bait—an SSH attempt to a fake server, a connection to a canary file, a logon for a “honey” service account—that is a **strong signal** to investigate, often before a real breach spreads.

**SophosHoneypot** is a small set of **scripts and templates** that help you:

1. Run **fake services** (honeypots) in Docker, in a way you can control with a **config file per customer**.  
2. Optionally create a **dedicated network enclave** in AWS (Terraform) so cloud honeypots are not mixed with production.  
3. Create **Active Directory** “tripwires” (a decoy user, a decoy SPN) that are real AD objects but not used by any real application.  
4. Drop **canary files and registry markers** on endpoints so your EDR/Sophos stack can alert when those paths are read or exfiltrated.  
5. Generate **starting-point queries** for Sophos **Live Discover / XDR** using *your* IP ranges and names—not generic examples from the internet.

The toolkit **does not** replace Sophos Central policies, firewall change control, or your incident response plan. It **automates the boring parts** (consistent naming, regenerated `.env` files, Terraform vars, draft queries) so each customer engagement stays consistent and reviewable.

---

## 2. The big picture: how the pieces fit together

Think of **one JSON file per customer** as the **single source of truth** for *technical* deployment settings:

```
customer-profile.json  (you create this from the example; not committed to Git)
        │
        ├── scripts/New-DeploymentArtifacts.ps1
        │         ├── writes .env              → Docker Compose picks up ports (core + Tier A)
        │         ├── writes terraform/customer.auto.tfvars.json  → Terraform
        │         ├── writes sophos/xdr-queries.generated.txt       → analysts / hunts
        │         ├── writes generated/coredns/Corefile          → CoreDNS (Tier A DNS)
        │         └── writes generated/run-extended-compose.*    → helper to start Tier A profiles
        │
        ├── scripts/ad-deception.ps1          → creates AD OU / user / SPN (reads profile)
        ├── scripts/endpoint-honeytokens.ps1 → canaries, registry, DB-decoy files (reads profile)
        └── scripts/Test-CustomerProfile.ps1 → optional validation (Tier C)

docker-compose.yml       → SSH + web honeypots (reads .env)

docker-compose.tiers.yml → SMB, DNS, RDP trap, LDAP (Compose profiles — optional)

terraform/               → optional isolated AWS VPC for honeypots

Sophos (Firewall / Endpoint / XDR) → you connect logs and alerts here in your tenant
```

**Discovery** vs **deployment** inside the profile:

| Section in `customer-profile.json` | Purpose |
|-----------------------------------|---------|
| **`discovery`** | Describes the customer’s world: identity (AD vs Entra), network layout, how many endpoints, which Sophos products they use, risk tolerance. Great for **documentation and design reviews**. The automation scripts **do not read this section today**—it is for humans and future tooling. |
| **`deployment`** | Values that **scripts and generators actually use**: domain DN, honey account name, honeypot subnets for queries, Docker ports, Terraform CIDRs, scanner IP allowlists, etc. |

Every time **deployment** changes (new VLAN, renamed honey account, new honeypot IP range), **regenerate** artifacts (`New-DeploymentArtifacts.ps1`) so Docker, Terraform, and XDR snippets stay in sync.

---

## 3. What each component does

### 3.1 Docker Compose (`docker-compose.yml`)

- Runs a **medium-interaction SSH honeypot** (Cowrie-based image) and a **minimal web echo** service.  
- **Published ports** (host side) come from **`.env`**, which you generate from the profile. That way Customer A can use 2222/8080 and Customer B can avoid clashes with existing services.

**Typical use:** honeypot VM or DMZ host with Docker; firewall DNAT from the internet or from a lab VLAN only where policy allows.

### 3.2 Terraform (`terraform/`)

- Provisions a **small, dedicated VPC** in AWS with a public subnet and a security group sized for honeypot-style ingress (e.g. 22, 80, 443).  
- **You** still deploy the actual honeypot workload (EC2, ECS, etc.)—this repo focuses on **network isolation**, not on baking a full AMI.

**Typical use:** cloud-hosted honeynet that must not peer casually into corporate RFC1918 networks.

### 3.3 Active Directory script (`scripts/ad-deception.ps1`)

- Creates an **OU** for decoys (name from profile).  
- Creates a **user** that looks like a service account (name from profile).  
- Assigns a **fake SPN** (e.g. `HTTP/fakeappsvc.customer.com`) so Kerberos-related abuse attempts can surface in DC logs and, if forwarded, in SIEM/XDR.

**Important:** The password you set is **only for this fake user**. It must **never** be valid on real apps or synced as a “real” credential.

### 3.4 Endpoint script (`scripts/endpoint-honeytokens.ps1`)

- Creates a **folder under ProgramData** with a **canary file** (misleading name is intentional—attackers search for juicy filenames).  
- Optionally drops a **desktop readme** bait (profile-controlled).  
- Writes a **GUID in the registry** under `HKLM\SOFTWARE\<YourCompany>\...` so inventory or custom detections can reference a stable marker.

**Typical use:** push via **Intune, SCCM, or GPO** so many endpoints get the same canary path for **correlation** in Sophos.

### 3.5 Sophos integration (your tenant)

This repository **does not log in to Sophos for you**. You (or your MDR provider) wire things up:

- **Firewall:** sessions or blocks involving honeypot **DNAT** addresses.  
- **Endpoint:** file, process, or network telemetry when a user or malware touches a canary path or talks to honeypot IPs.  
- **XDR / Live Discover:** paste or adapt lines from **`sophos/xdr-queries.generated.txt`**.

**Field names** in XDR queries (e.g. `destination.ip` vs something else) **vary by tenant and Sophos version**. The profile includes optional **`xdrFieldHints`** to get closer; always **spot-check** a query in the UI before you rely on it for alerting.

### 3.6 Optional tiers A–C (extended decoys and ops)

The profile can carry three optional **layers** under `deployment`:

| Tier | Purpose | Where it lives |
|------|---------|----------------|
| **A** | Extra protocol decoys: SMB share, CoreDNS sinkholes, RDP **TCP trap**, OpenLDAP honey binds, plus guidance for external canary tokens | [docs/tier-a-protocol-decoys.md](docs/tier-a-protocol-decoys.md) |
| **B** | Firewall **logging field** conventions and Sophos **naming / isolation** intent | [docs/tier-b-sophos-integration.md](docs/tier-b-sophos-integration.md) |
| **C** | Rotation cadence, KPI ideas, and **`Test-CustomerProfile.ps1`** validation | [docs/tier-c-operations.md](docs/tier-c-operations.md) |

Tier A containers are defined in **`docker-compose.tiers.yml`** and started with the **generated helper** after you run **`New-DeploymentArtifacts.ps1`**. Core SSH + web stay on **`docker compose up`** with **`docker-compose.yml`** only.

---

## 4. End-to-end workflow (recommended)

### First time on a new machine

1. Install **Docker** (with Compose), **PowerShell**, and optionally **Terraform** and **AWS credentials** if you use the cloud layout.  
2. Clone or copy this repository.  
3. Copy **`profile/customer-profile.example.json`** to **`profile/customer-profile.json`**.  
4. Edit **`customer-profile.json`** for **this** customer only.

### For each deployment / update

1. Fill or update **`deployment`** (and **`discovery`** for documentation).  
2. Optionally run **`Test-CustomerProfile.ps1`** to catch duplicate ports / bad CIDR shapes.  
3. Run **`New-DeploymentArtifacts.ps1`** against `customer-profile.json`.  
4. Apply **Terraform** if you use AWS (`terraform init` / `apply` from the `terraform/` folder).  
5. Start core honeypots: **`docker compose up -d`** from the repo root (after `.env` exists).  
6. If **Tier A** is enabled in the profile, run **`generated/run-extended-compose.sh`** (or **`.ps1`**) so SMB/DNS/RDP/LDAP profiles come up—**after** reviewing the generated compose command.  
7. Run **AD** and **endpoint** scripts where appropriate, with **`-ProfilePath`** pointing at the same JSON.  
8. In Sophos: **import/tune** generated XDR queries, attach **responses** (isolate, block IP, ticket to MDR) per your governance.  
9. **Change firewall / routing** so honeypots cannot pivot into production; allow only what you explicitly need (agent updates, syslog, etc.).

### When something changes mid-engagement

If any of these change, **edit the profile and regenerate** artifacts:

- Honeypot VLAN or IP range  
- Honey account name or SPN  
- Canary filename or folder name  
- Docker ports on the host  
- Terraform CIDRs or tags  

---

## 5. What “success” looks like operationally

- **Detection:** You see **focused** alerts when bad behavior hits decoys—not thousands of noisy events from normal scanning you did not tune out.  
- **Triage:** Your team knows **honeypot IP ranges**, **honey account names**, and **canary paths** so analysts do not confuse decoys with production.  
- **Containment:** Honeypot networks are **not** a launch pad into internal VLANs; responses (isolate, block, disable account) are **pre-agreed**.  
- **Maintenance:** After major exercises or incidents, you **rotate** canary names or honey passwords per your policy.

---

## 6. Safety rules (short list)

1. **Isolate honeynets**—dedicated VLAN or cloud VPC; deny east-west into production by default.  
2. **No real secrets** in canary files—only markers and contact text.  
3. **Honey credentials** never unlock production systems.  
4. **Review egress** from honeypots (Terraform template may start permissive—tighten before production).  
5. **Do not commit** `customer-profile.json`, `.env`, or generated tfvars to Git (they are gitignored for a reason).

---

## 7. Frequently asked questions

**Why one JSON file per customer?**  
So you never cross-wire subnets or account names between tenants. Everything generated for Docker, Terraform, and XDR comes from the same approved profile.

**Do I have to use every feature?**  
No. Many teams use **only Docker honeypots**, or **only endpoint canaries**, or **only AD honey users**. Enable what matches your risk and change window.

**Why regenerate XDR queries instead of hand-writing them?**  
Hand-written queries drift. Regeneration keeps **subnet lists** and **canary strings** aligned with `deployment.sophos` after you change the profile.

**Can I share my `customer-profile.json` in email or Slack?**  
Treat it like **sensitive infrastructure detail**—it describes your network layout and naming. Share through approved secure channels only.

---

## 8. Where to go next

- **[README.md](README.md)** — Quick start, clone instructions, publishing to GitHub.  
- **`profile/customer-profile.example.json`** — Annotate a copy into `customer-profile.json` for your environment.  
- **`sophos/xdr-queries.example.txt`** — Illustration only; rely on **`xdr-queries.generated.txt`** from your profile.  
- **[docs/tier-a-protocol-decoys.md](docs/tier-a-protocol-decoys.md)**, **[tier-b-sophos-integration.md](docs/tier-b-sophos-integration.md)**, **[tier-c-operations.md](docs/tier-c-operations.md)** — Tier A/B/C detail.

If you maintain this internally, consider a one-page **runbook** per customer listing: honeypot IPs, honey SAM name, canary paths, and on-call escalation—this guide stays generic; your runbook is specific.
