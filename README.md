# Joiner-mover-leaver automation for Microsoft Entra ID

[![CI](https://github.com/shakthihs07-shs/entra-jml-automation/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/shakthihs07-shs/entra-jml-automation/actions/workflows/ci.yml)

**[Sample access review](docs/sample-access-review.md)** · **[Live test result](docs/live-access-review.md)** · **[Portfolio](https://shakthihs07-shs.github.io/)**

<img src="docs/preview.png" alt="Sample dry run for a leaver: disable account, revoke sessions and remove 3 access groups are planned; the mail group needs a person" width="560">

*Summary of real output from the tool, on fictional sample data.*

PowerShell and the Microsoft Graph SDK. An HR CSV drives account creation, role-based group changes and offboarding, writes an audit log and produces an access review mapped to ISO/IEC 27001:2022 A.5.15 to A.5.18.

**All people, the company and the domain (`nordlicht.example`) are fictional.**

## What was and was not run

| | Status |
|---|---|
| Offline dry run on the sample data | Run |
| Pester tests (36), every Graph call mocked | Run, passing |
| Graph cmdlet and parameter names | Checked by mocking the real cmdlets of Microsoft.Graph 2.42.0 |
| **Live run on a real Entra tenant** (free test tenant, fictional people, Windows PowerShell 5.1) | **Run on 24 December 2026: 22 of 22 changes succeeded** ([report](docs/live-access-review.md)) |
| Sign-in, consent, permission scopes, adding a new account to groups straight after creating it | Worked in that run |
| Large directories, Graph throttling, a failure partway through a live run, mail-enabled groups | **Not tested live** |
| PowerShell 7 | Not run (developed and tested on Windows PowerShell 5.1) |

One run on a small test tenant shows that Entra accepts these calls. It is not a production deployment.

## Try it (no tenant, no Graph modules)

```powershell
.\Invoke-Jml.ps1
```

This reads `data/hr.csv` and the directory snapshot `data/directory.json`, changes nothing, and writes `output/access-review.md` and `output/audit.jsonl`. A generated example is in [docs/sample-access-review.md](docs/sample-access-review.md).

The sample data contains these cases:

| Person | Case | Planned result |
|---|---|---|
| Jonas Weber, Jürgen Weiß | Joiners (umlauts) | Account `juergen.weiss`, role groups |
| Anna Becker (second one) | Joiner with a taken name | `anna.becker2` |
| Mira Schulz | Mover: service desk to system admin | Old group removed first, then new one; a non-role group is left alone |
| Elif Yilmaz | Access creep | Extra Finance group removed |
| Tobias Krüger | Leaver | Disable, revoke sessions, remove groups; mail group flagged for manual removal |
| Lukas Hoffmann | Leaver already disabled, still in a group | Revoke, remove group |
| Sofia Wagner | Active in HR, account disabled | Flagged, not re-enabled |
| `svc.scanner`, `breakglass01` | No HR record | Reported, never touched |

## How it decides

- Accounts are matched to HR **by `employeeId` only**, never by name.
- A person is offboarded only by an explicit `Status=Leaver` row. A missing row changes nothing, so a truncated export cannot disable people.
- Movers lose only groups listed in [config/roles.json](config/roles.json). Leavers lose every group Graph can change.
- Dynamic, mail-enabled, role-assignable and synced groups, and directory roles, are flagged for a human.
- A bad HR row, a missing or unsuitable role group, or a duplicate `employeeId` stops the run before any change.
- Protected accounts (break-glass) are never changed.
- If an action fails, the rest of that person's actions are skipped (`NotRun`), other people continue, and the exit code is 1. Run again after fixing the cause.

## Running against a test tenant

Use a test tenant only. You need:

```powershell
Install-Module Microsoft.Graph.Authentication, Microsoft.Graph.Users, Microsoft.Graph.Users.Actions, Microsoft.Graph.Groups -Scope CurrentUser
```

1. Fill the empty tenant with the fictional groups and accounts of `data/directory.json`. Dry run first, then add `-Apply`. The script stops if the tenant holds more than five other accounts, and it leaves out the mail-enabled group.

```powershell
.\Initialize-TestTenant.ps1 -Domain yourtenant.onmicrosoft.com
```

2. Run the joiner-mover-leaver script. Dry run first, read the report, then apply:

```powershell
.\Invoke-Jml.ps1 -Live -Domain yourtenant.onmicrosoft.com
```

```powershell
.\Invoke-Jml.ps1 -Live -Domain yourtenant.onmicrosoft.com -Apply
```

Delegated scopes requested: `User.Read.All`, `GroupMember.Read.All`, `Group.Read.All`, `RoleManagement.Read.Directory`; `-Apply` adds `User.ReadWrite.All`, `User.EnableDisableAccount.All`, `User.RevokeSessions.All`, `GroupMember.ReadWrite.All`. The signed-in admin also needs a suitable Entra role (User Administrator for ordinary users). The seed script with `-Apply` asks for `User.ReadWrite.All` and `Group.ReadWrite.All` on top of the read scopes. Both scripts sign in to the tenant of `-Domain` only.

On Windows, Microsoft Graph PowerShell signs in through a Windows account window, not the browser. Run the scripts in a normal PowerShell window and finish the sign-in within about two minutes.

### Getting a tenant (checked December 2026, check again before relying on it)

- The script uses users, assigned security groups, disable and session revoke. The live run needed no P1 or P2 licence.
- Microsoft states that [only paid customers can create a new workforce tenant](https://learn.microsoft.com/en-us/entra/fundamentals/create-new-tenant) from the Entra admin center, and points others to an [Azure free account](https://azure.microsoft.com/en-us/pricing/purchase-options/azure-account), which asks for a payment card. The page does not say that the account comes with a free Entra tenant. The live run used the "Default Directory" of a personal Microsoft account, on Entra ID Free.
- The [Microsoft 365 developer sandbox](https://learn.microsoft.com/en-us/office/developer-program/microsoft-365-developer-program-faq) is limited to eligible members such as Visual Studio Professional or Enterprise subscribers.

## Limits

- Revoking sessions invalidates refresh tokens. An access token already issued can stay valid until it expires.
- Joiners get a random password that is never shown or stored; an admin has to reset it or use another secure hand-over on day one.
- No start or end dates: the CSV status is applied when the script runs.
- Not handled: licences, mailboxes, devices, on-premises AD, application accounts, approvals.
- The audit log is an append-only JSON Lines file by convention. It is not tamper-proof; a real deployment would send it to a protected log store.
- `output/` holds personal data in a real run. It is git-ignored.

## Tests

```powershell
Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck
```

```powershell
Invoke-Pester -Path tests
```

The tests also need the four Graph modules above, so that mocks are checked against the real cmdlets.

## Layout

| Path | Content |
|---|---|
| `Invoke-Jml.ps1` | Entry point; dry run unless `-Apply` |
| `Initialize-TestTenant.ps1` | Fills an empty test tenant with the fictional data; dry run unless `-Apply` |
| `src/Jml.psm1` | Validation, planning, execution, audit log, access review |
| `config/roles.json` | Role to group matrix, protected accounts |
| `data/` | Fictional HR export and directory snapshot |
| `tests/` | Pester tests |
