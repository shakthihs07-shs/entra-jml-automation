# Access review from a live run

Written by `Invoke-Jml.ps1 -Live -Apply` on 24 December 2026 against a free Microsoft Entra test tenant that `Initialize-TestTenant.ps1` had filled with fictional people. Only the tenant ID, domain and the two admin account names were replaced.

| | Before the run | After the run |
|---|---|---|
| Findings | High 7, Medium 4, Low 5, Info 1 | High 2, Medium 4, Low 1, Info 1 |
| Changes | 22 planned | 22 succeeded, 0 failed |

A dry run straight afterwards planned only the repeated session revokes for the two leavers and the manual review for Sofia Wagner. The two remaining High findings are the tenant's own administrators.

- Generated (UTC): 2026-12-24 08:19
- Directory source: Microsoft Graph, tenant (removed)
- Run mode: Apply
- Findings describe the directory **after** this run.
- Findings: High 2, Medium 4, Low 1, Info 1

## Findings

| Severity | ISO 27001:2022 | Account | Finding |
|---|---|---|---|
| High | A.5.18 | admin-1@tenant.example | Holds directory role 'Global Administrator': confirm it is still justified |
| High | A.5.18 | admin-2@tenant.example | Holds directory role 'Global Administrator': confirm it is still justified |
| Medium | A.5.16 | admin-1@tenant.example | No HR record: identity has no owner (service, shared, guest or orphaned account?) |
| Medium | A.5.16 | sofia.wagner@tenant.example | Active in HR but account is disabled |
| Medium | A.5.16 | svc.scanner@tenant.example | No HR record: identity has no owner (service, shared, guest or orphaned account?) |
| Medium | A.5.16 | admin-2@tenant.example | No HR record: identity has no owner (service, shared, guest or orphaned account?) |
| Low | A.5.15 | mira.schulz@tenant.example | Group not covered by the role matrix: SG-Football-Club |
| Info | A.5.16 | breakglass01@tenant.example | Protected (break-glass) account: excluded from automation, review by hand |

## Actions

| Employee | Account | Action | Detail | Result |
|---|---|---|---|---|
| E1002 | jonas.weber@tenant.example | CreateUser | Service Desk Technician, IT | Succeeded  |
| E1002 | jonas.weber@tenant.example | AddToGroup | SG-AllStaff | Succeeded  |
| E1002 | jonas.weber@tenant.example | AddToGroup | SG-ServiceDesk-Tools | Succeeded  |
| E1002 | jonas.weber@tenant.example | AddToGroup | SG-VPN | Succeeded  |
| E1003 | mira.schulz@tenant.example | UpdateUser | System Administrator, IT | Succeeded  |
| E1003 | mira.schulz@tenant.example | RemoveFromGroup | SG-ServiceDesk-Tools | Succeeded  |
| E1003 | mira.schulz@tenant.example | AddToGroup | SG-Server-Admins | Succeeded  |
| E1004 | tobias.krueger@tenant.example | DisableUser | Leaver | Succeeded  |
| E1004 | tobias.krueger@tenant.example | RevokeSessions | Leaver | Succeeded  |
| E1004 | tobias.krueger@tenant.example | RemoveFromGroup | SG-AllStaff | Succeeded  |
| E1004 | tobias.krueger@tenant.example | RemoveFromGroup | SG-Sales-CRM | Succeeded  |
| E1004 | tobias.krueger@tenant.example | RemoveFromGroup | SG-VPN | Succeeded  |
| E1005 | elif.yilmaz@tenant.example | RemoveFromGroup | SG-Finance-ERP | Succeeded  |
| E1006 | lukas.hoffmann@tenant.example | RevokeSessions | Leaver | Succeeded  |
| E1006 | lukas.hoffmann@tenant.example | RemoveFromGroup | SG-Finance-ERP | Succeeded  |
| E1007 | sofia.wagner@tenant.example | Manual | Active in HR but account is disabled (rehire?): review and enable by hand | NeedsReview  |
| E1008 | juergen.weiss@tenant.example | CreateUser | Service Desk Technician, IT | Succeeded  |
| E1008 | juergen.weiss@tenant.example | AddToGroup | SG-AllStaff | Succeeded  |
| E1008 | juergen.weiss@tenant.example | AddToGroup | SG-ServiceDesk-Tools | Succeeded  |
| E1008 | juergen.weiss@tenant.example | AddToGroup | SG-VPN | Succeeded  |
| E1009 | anna.becker2@tenant.example | CreateUser | Sales Representative, Sales | Succeeded  |
| E1009 | anna.becker2@tenant.example | AddToGroup | SG-AllStaff | Succeeded  |
| E1009 | anna.becker2@tenant.example | AddToGroup | SG-Sales-CRM | Succeeded  |

## Reviewer sign-off

| Account | Enabled | HR status / role | Groups | Directory roles | Keep / change | Reviewer | Date |
|---|---|---|---|---|---|---|---|
| anna.becker@tenant.example | yes | Active / Finance | SG-AllStaff, SG-Finance-ERP |  | | | |
| anna.becker2@tenant.example | yes | Active / Sales | SG-AllStaff, SG-Sales-CRM |  | | | |
| breakglass01@tenant.example | yes | no HR record |  |  | | | |
| elif.yilmaz@tenant.example | yes | Active / HumanResources | SG-AllStaff, SG-HR-Records |  | | | |
| admin-1@tenant.example | yes | no HR record |  | Global Administrator | | | |
| jonas.weber@tenant.example | yes | Active / ServiceDesk | SG-AllStaff, SG-VPN, SG-ServiceDesk-Tools |  | | | |
| juergen.weiss@tenant.example | yes | Active / ServiceDesk | SG-AllStaff, SG-VPN, SG-ServiceDesk-Tools |  | | | |
| lukas.hoffmann@tenant.example | no | Leaver / Finance |  |  | | | |
| mira.schulz@tenant.example | yes | Active / SystemAdmin | SG-AllStaff, SG-Server-Admins, SG-VPN, SG-Football-Club |  | | | |
| sofia.wagner@tenant.example | no | Active / Sales |  |  | | | |
| svc.scanner@tenant.example | yes | no HR record | SG-Server-Admins |  | | | |
| admin-2@tenant.example | yes | no HR record |  | Global Administrator | | | |
| tobias.krueger@tenant.example | no | Leaver / Sales |  |  | | | |

## Control mapping (ISO/IEC 27001:2022 Annex A)

This report is supporting evidence for an access review. It does not show that a control is effective or that anything is certified.

| Control | What the tool contributes | Not covered |
|---|---|---|
| A.5.15 Access control | Role matrix defines access per role; findings list access outside it | The access control policy itself, application-level permissions, segregation of duties |
| A.5.16 Identity management | One account per HR employee ID; lifecycle driven by HR status; accounts without an HR record are listed | Non-human identity ownership, identity proofing of joiners |
| A.5.17 Authentication information | New accounts get a random password that is never logged or shown, and must be changed at first sign-in | Secure delivery to the joiner, MFA registration, password policy |
| A.5.18 Access rights | Grant, change and removal by role; leavers disabled, sessions revoked, groups removed; this sign-off table | Approval workflow, licences, mailboxes, devices, access outside Entra ID |
