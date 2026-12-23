# Access review

- Generated (UTC): 2026-12-23 08:53
- Directory source: snapshot file directory.json
- Run mode: DryRun
- Findings describe the directory **as it is now**. Nothing was changed.
- Findings: High 6, Medium 2, Low 5, Info 1

## Findings

| Severity | ISO 27001:2022 | Account | Finding |
|---|---|---|---|
| High | A.5.18 | breakglass01@nordlicht.example | Holds directory role 'Global Administrator': confirm it is still justified |
| High | A.5.15 | elif.yilmaz@nordlicht.example | Access outside role 'HumanResources': SG-Finance-ERP |
| High | A.5.18 | lukas.hoffmann@nordlicht.example | Leaver still member of: SG-Finance-ERP |
| High | A.5.15 | mira.schulz@nordlicht.example | Access outside role 'SystemAdmin': SG-ServiceDesk-Tools |
| High | A.5.18 | tobias.krueger@nordlicht.example | Leaver account is still enabled |
| High | A.5.18 | tobias.krueger@nordlicht.example | Leaver still member of: SG-AllStaff, SG-Sales-CRM, SG-VPN, DL-Sales-News |
| Medium | A.5.16 | sofia.wagner@nordlicht.example | Active in HR but account is disabled |
| Medium | A.5.16 | svc.scanner@nordlicht.example | No HR record: identity has no owner (service, shared, guest or orphaned account?) |
| Low | A.5.16 | Anna Becker (E1009) | Active in HR with no account |
| Low | A.5.16 | Jonas Weber (E1002) | Active in HR with no account |
| Low | A.5.16 | Jürgen Weiß (E1008) | Active in HR with no account |
| Low | A.5.15 | mira.schulz@nordlicht.example | Group not covered by the role matrix: SG-Football-Club |
| Low | A.5.18 | mira.schulz@nordlicht.example | Missing access for role 'SystemAdmin': SG-Server-Admins |
| Info | A.5.16 | breakglass01@nordlicht.example | Protected (break-glass) account: excluded from automation, review by hand |

## Planned actions (not executed)

| Employee | Account | Action | Detail | Result |
|---|---|---|---|---|
| E1002 | jonas.weber@nordlicht.example | CreateUser | Service Desk Technician, IT | Planned  |
| E1002 | jonas.weber@nordlicht.example | AddToGroup | SG-AllStaff | Planned  |
| E1002 | jonas.weber@nordlicht.example | AddToGroup | SG-ServiceDesk-Tools | Planned  |
| E1002 | jonas.weber@nordlicht.example | AddToGroup | SG-VPN | Planned  |
| E1003 | mira.schulz@nordlicht.example | UpdateUser | System Administrator, IT | Planned  |
| E1003 | mira.schulz@nordlicht.example | RemoveFromGroup | SG-ServiceDesk-Tools | Planned  |
| E1003 | mira.schulz@nordlicht.example | AddToGroup | SG-Server-Admins | Planned  |
| E1004 | tobias.krueger@nordlicht.example | DisableUser | Leaver | Planned  |
| E1004 | tobias.krueger@nordlicht.example | RevokeSessions | Leaver | Planned  |
| E1004 | tobias.krueger@nordlicht.example | RemoveFromGroup | SG-AllStaff | Planned  |
| E1004 | tobias.krueger@nordlicht.example | RemoveFromGroup | SG-Sales-CRM | Planned  |
| E1004 | tobias.krueger@nordlicht.example | RemoveFromGroup | SG-VPN | Planned  |
| E1004 | tobias.krueger@nordlicht.example | Manual | Remove from 'DL-Sales-News' by hand (dynamic, mail-enabled, role-assignable or synced group) | NeedsReview  |
| E1005 | elif.yilmaz@nordlicht.example | RemoveFromGroup | SG-Finance-ERP | Planned  |
| E1006 | lukas.hoffmann@nordlicht.example | RevokeSessions | Leaver | Planned  |
| E1006 | lukas.hoffmann@nordlicht.example | RemoveFromGroup | SG-Finance-ERP | Planned  |
| E1007 | sofia.wagner@nordlicht.example | Manual | Active in HR but account is disabled (rehire?): review and enable by hand | NeedsReview  |
| E1008 | juergen.weiss@nordlicht.example | CreateUser | Service Desk Technician, IT | Planned  |
| E1008 | juergen.weiss@nordlicht.example | AddToGroup | SG-AllStaff | Planned  |
| E1008 | juergen.weiss@nordlicht.example | AddToGroup | SG-ServiceDesk-Tools | Planned  |
| E1008 | juergen.weiss@nordlicht.example | AddToGroup | SG-VPN | Planned  |
| E1009 | anna.becker2@nordlicht.example | CreateUser | Sales Representative, Sales | Planned  |
| E1009 | anna.becker2@nordlicht.example | AddToGroup | SG-AllStaff | Planned  |
| E1009 | anna.becker2@nordlicht.example | AddToGroup | SG-Sales-CRM | Planned  |

## Reviewer sign-off

| Account | Enabled | HR status / role | Groups | Directory roles | Keep / change | Reviewer | Date |
|---|---|---|---|---|---|---|---|
| anna.becker@nordlicht.example | yes | Active / Finance | SG-AllStaff, SG-Finance-ERP |  | | | |
| breakglass01@nordlicht.example | yes | no HR record |  | Global Administrator | | | |
| elif.yilmaz@nordlicht.example | yes | Active / HumanResources | SG-AllStaff, SG-HR-Records, SG-Finance-ERP |  | | | |
| lukas.hoffmann@nordlicht.example | no | Leaver / Finance | SG-Finance-ERP |  | | | |
| mira.schulz@nordlicht.example | yes | Active / SystemAdmin | SG-AllStaff, SG-ServiceDesk-Tools, SG-VPN, SG-Football-Club |  | | | |
| sofia.wagner@nordlicht.example | no | Active / Sales |  |  | | | |
| svc.scanner@nordlicht.example | yes | no HR record | SG-Server-Admins |  | | | |
| tobias.krueger@nordlicht.example | yes | Leaver / Sales | SG-AllStaff, SG-Sales-CRM, SG-VPN, DL-Sales-News |  | | | |

## Control mapping (ISO/IEC 27001:2022 Annex A)

This report is supporting evidence for an access review. It does not show that a control is effective or that anything is certified.

| Control | What the tool contributes | Not covered |
|---|---|---|
| A.5.15 Access control | Role matrix defines access per role; findings list access outside it | The access control policy itself, application-level permissions, segregation of duties |
| A.5.16 Identity management | One account per HR employee ID; lifecycle driven by HR status; accounts without an HR record are listed | Non-human identity ownership, identity proofing of joiners |
| A.5.17 Authentication information | New accounts get a random password that is never logged or shown, and must be changed at first sign-in | Secure delivery to the joiner, MFA registration, password policy |
| A.5.18 Access rights | Grant, change and removal by role; leavers disabled, sessions revoked, groups removed; this sign-off table | Approval workflow, licences, mailboxes, devices, access outside Entra ID |
