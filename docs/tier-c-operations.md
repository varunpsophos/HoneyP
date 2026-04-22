# Tier C — Rotation, KPIs, profile validation

## Rotation (`deployment.tierC.rotation`)

Use the JSON block as your **cadence checklist**, not an automated cron in this repo:

| Setting | Suggested use |
|---------|----------------|
| `canaryFilenameRotateDays` | Rename canary files / registry seed refresh |
| `honeyPasswordRotateDays` | Rotate SMB, LDAP honey, AD honey passwords |
| `notes` | Link to change tickets |

After rotation: rerun **`endpoint-honeytokens.ps1`**, **`ad-deception.ps1`** (or manual password set), **`New-DeploymentArtifacts.ps1`**, and redeploy compose where needed.

## KPIs (`deployment.tierC.kpis`)

Track in a spreadsheet or BI tool—optional automation via **Sophos Central reporting exports** or API where your contract allows:

- **Mean time to detect** on decoy touches (first log → confirmed alert).  
- **High-confidence honeypot alerts per week** (after tuning).  
- **Incidents where decoys fired before credential theft / lateral movement** (qualitative count).

`sophosCentralApiNotes` is a free-text reminder for your region / API variant.

## Profile validation

Run before CI or major deploy:

```powershell
.\scripts\Test-CustomerProfile.ps1 -ProfilePath .\profile\customer-profile.json
```

Add **`-Strict`** to fail pipelines on warnings.

Checks include:

- Terraform VPC CIDR shape  
- Discovery segment CIDR shape  
- Duplicate **listen ports** across core Compose + Tier A  
- LDAP CSV user vs password **count match**  
- Optional **CIDR equality** warning between Terraform VPC and a discovery segment (`failOnCidrOverlap`)
