#Requires -Version 5.1
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Import-HrData {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Config)

    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
    if ($rows.Count -eq 0) { throw "HR file '$Path' has no rows." }

    $columns = 'EmployeeId', 'FirstName', 'LastName', 'Department', 'JobTitle', 'Role', 'Status'
    $missing = @($columns | Where-Object { $rows[0].PSObject.Properties.Name -notcontains $_ })
    if ($missing) { throw "HR file is missing column(s): $($missing -join ', ')" }

    # Every row is checked before anything is planned: one bad row stops the whole run.
    $problems = @()
    $seen = @{}
    $line = 1
    foreach ($row in $rows) {
        $line++
        foreach ($c in $columns) { $row.$c = "$($row.$c)".Trim() }
        if (-not $row.EmployeeId) { $problems += "line ${line}: empty EmployeeId" }
        elseif ($seen.ContainsKey($row.EmployeeId)) { $problems += "line ${line}: duplicate EmployeeId $($row.EmployeeId)" }
        $seen[$row.EmployeeId] = $true
        if (@('Active', 'Leaver') -notcontains $row.Status) { $problems += "line ${line}: Status must be Active or Leaver, got '$($row.Status)'" }
        if ($row.Status -eq 'Active') {
            if (-not $row.FirstName -or -not $row.LastName) { $problems += "line ${line}: FirstName and LastName are required" }
            if (-not $Config.roles.PSObject.Properties[$row.Role]) { $problems += "line ${line}: unknown Role '$($row.Role)'" }
        }
    }
    if ($problems) { throw "HR file rejected:`n  $($problems -join "`n  ")" }
    $rows
}

function Get-SnapshotState {
    param([Parameter(Mandatory)][string]$Path)
    Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Get-GraphState {
    $groups = @(Get-MgGroup -All -Property 'id,displayName,groupTypes,mailEnabled,isAssignableToRole,onPremisesSyncEnabled' | ForEach-Object {
            [pscustomobject]@{
                id             = $_.Id
                name           = $_.DisplayName
                dynamic        = @($_.GroupTypes) -contains 'DynamicMembership'
                mailEnabled    = [bool]$_.MailEnabled
                roleAssignable = [bool]$_.IsAssignableToRole
                onPremises     = [bool]$_.OnPremisesSyncEnabled
            }
        })
    $users = @(Get-MgUser -All -Property 'id,userPrincipalName,displayName,employeeId,accountEnabled,department,jobTitle' | ForEach-Object {
            $memberOf = @()
            $roles = @()
            # shortcut: one memberOf call per user; switch to Graph $batch beyond a few hundred users.
            foreach ($m in @(Get-MgUserMemberOf -UserId $_.Id -All)) {
                switch ($m.AdditionalProperties['@odata.type']) {
                    '#microsoft.graph.group' { $memberOf += $m.Id }
                    '#microsoft.graph.directoryRole' { $roles += $m.AdditionalProperties['displayName'] }
                }
            }
            [pscustomobject]@{
                id             = $_.Id
                upn            = $_.UserPrincipalName
                displayName    = $_.DisplayName
                employeeId     = $_.EmployeeId
                enabled        = [bool]$_.AccountEnabled
                department     = $_.Department
                jobTitle       = $_.JobTitle
                groups         = @($groups | Where-Object { $memberOf -contains $_.id } | ForEach-Object { $_.name })
                groupIds       = $memberOf
                directoryRoles = $roles
            }
        })
    [pscustomobject]@{ groups = $groups; users = $users }
}

function Get-ManagedGroupName {
    param([Parameter(Mandatory)]$Config)
    @($Config.roles.PSObject.Properties | ForEach-Object { $_.Value }) | Sort-Object -Unique
}

function Test-GroupWritable {
    # Graph cannot (or should not, unattended) change membership of these.
    param($Group)
    -not ($Group.dynamic -or $Group.mailEnabled -or $Group.roleAssignable -or $Group.onPremises)
}

function Test-ProtectedAccount {
    param($User, $Config)
    @($Config.protectedAccounts) -contains ($User.upn -split '@')[0]
}

function ConvertTo-UpnPart {
    param([string]$Name)
    $s = $Name.ToLowerInvariant()
    $german = @{ 0x00E4 = 'ae'; 0x00F6 = 'oe'; 0x00FC = 'ue'; 0x00DF = 'ss' }
    foreach ($code in $german.Keys) { $s = $s.Replace([string][char]$code, $german[$code]) }
    $s = $s.Normalize([Text.NormalizationForm]::FormD)
    $s -replace '[^a-z0-9-]', ''
}

function New-JmlPlan {
    <# Pure function: HR rows + role matrix + directory state -> ordered list of actions. Changes nothing. #>
    param(
        [Parameter(Mandatory)]$HrRows,
        [Parameter(Mandatory)]$State,
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$Domain
    )

    $managed = @(Get-ManagedGroupName $Config)
    $groupByName = @{}
    foreach ($g in $State.groups) {
        if ($managed -contains $g.name) {
            if ($groupByName.ContainsKey($g.name)) { throw "More than one group is called '$($g.name)'." }
            if (-not (Test-GroupWritable $g)) { throw "Managed group '$($g.name)' must be a plain cloud security group (not dynamic, mail-enabled, role-assignable or synced)." }
            $groupByName[$g.name] = $g
        }
    }
    $absent = @($managed | Where-Object { -not $groupByName.ContainsKey($_) })
    if ($absent) { throw "Group(s) in the role matrix do not exist in the directory: $($absent -join ', ')" }

    $byEmployeeId = @{}
    $takenUpn = @{}
    foreach ($u in $State.users) {
        $takenUpn[$u.upn.ToLowerInvariant()] = $true
        if ($u.employeeId) {
            if ($byEmployeeId.ContainsKey($u.employeeId)) { throw "Two accounts share employeeId $($u.employeeId)." }
            $byEmployeeId[$u.employeeId] = $u
        }
    }

    function New-Action($Row, $Type, $Upn, $UserId, $Target, $Detail) {
        [pscustomobject]@{ EmployeeId = $Row.EmployeeId; Type = $Type; Upn = $Upn; UserId = $UserId; Target = $Target; Detail = $Detail; Row = $Row }
    }

    foreach ($row in $HrRows) {
        $user = $byEmployeeId[$row.EmployeeId]

        if ($user -and (Test-ProtectedAccount $user $Config)) {
            New-Action $row 'Manual' $user.upn $user.id '' 'Protected account: never changed automatically'
            continue
        }

        if ($row.Status -eq 'Leaver') {
            if (-not $user) {
                New-Action $row 'Skip' '' '' '' 'Leaver has no account'
                continue
            }
            if ($user.enabled) { New-Action $row 'DisableUser' $user.upn $user.id '' 'Leaver' }
            # Repeated on every run: harmless, and it retries a revoke that failed earlier.
            New-Action $row 'RevokeSessions' $user.upn $user.id '' 'Leaver'
            foreach ($name in @($user.groups)) {
                $matching = @($State.groups | Where-Object { $_.name -eq $name -and @($user.groupIds) -contains $_.id })
                if (-not $matching) { $matching = @($State.groups | Where-Object { $_.name -eq $name }) }
                foreach ($g in $matching) {
                    if (Test-GroupWritable $g) { New-Action $row 'RemoveFromGroup' $user.upn $user.id $g.id $g.name }
                    else { New-Action $row 'Manual' $user.upn $user.id $g.id "Remove from '$($g.name)' by hand (dynamic, mail-enabled, role-assignable or synced group)" }
                }
            }
            foreach ($r in @($user.directoryRoles)) { New-Action $row 'Manual' $user.upn $user.id '' "Remove directory role '$r' by hand" }
            continue
        }

        $wanted = @($Config.roles.($row.Role))

        if (-not $user) {
            $local = "$(ConvertTo-UpnPart $row.FirstName).$(ConvertTo-UpnPart $row.LastName)"
            if ($local.StartsWith('.') -or $local.EndsWith('.')) { throw "Cannot build a sign-in name for employee $($row.EmployeeId)." }
            $upn = "$local@$Domain"
            $n = 1
            while ($takenUpn.ContainsKey($upn)) { $n++; $upn = "$local$n@$Domain" }
            $takenUpn[$upn] = $true
            New-Action $row 'CreateUser' $upn '' '' "$($row.JobTitle), $($row.Department)"
            foreach ($name in $wanted) { New-Action $row 'AddToGroup' $upn '' $groupByName[$name].id $name }
            continue
        }

        if (-not $user.enabled) {
            New-Action $row 'Manual' $user.upn $user.id '' 'Active in HR but account is disabled (rehire?): review and enable by hand'
            continue
        }

        if ($user.department -cne $row.Department -or $user.jobTitle -cne $row.JobTitle) {
            New-Action $row 'UpdateUser' $user.upn $user.id '' "$($row.JobTitle), $($row.Department)"
        }
        # Removals first, so a mover never holds old and new access at the same time.
        foreach ($name in @($user.groups)) {
            if ($managed -contains $name -and $wanted -notcontains $name) { New-Action $row 'RemoveFromGroup' $user.upn $user.id $groupByName[$name].id $name }
        }
        foreach ($name in $wanted) {
            if (@($user.groups) -notcontains $name) { New-Action $row 'AddToGroup' $user.upn $user.id $groupByName[$name].id $name }
        }
    }
}

function New-RandomPassword {
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!#$%*+-=?@'
    $all = -join $sets
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] 28
    $rng.GetBytes($bytes)
    $rng.Dispose()
    $chars = for ($i = 0; $i -lt 28; $i++) {
        $set = if ($i -lt $sets.Count) { $sets[$i] } else { $all }
        $set[$bytes[$i] % $set.Length]
    }
    -join $chars
}

function Write-AuditEntry {
    param([string]$Path, [string]$RunId, [string]$Mode, [string]$Operator, $Action, [string]$Result, [string]$ErrorText)
    $entry = [ordered]@{
        timeUtc    = [DateTime]::UtcNow.ToString('o')
        runId      = $RunId
        mode       = $Mode
        operator   = $Operator
        employeeId = $Action.EmployeeId
        action     = $Action.Type
        account    = $Action.Upn
        detail     = $Action.Detail
        result     = $Result
        error      = $ErrorText
    }
    $line = ($entry | ConvertTo-Json -Compress) + "`n"
    [IO.File]::AppendAllText($Path, $line, (New-Object Text.UTF8Encoding($false)))
}

function Invoke-GraphAction {
    param($Action, [hashtable]$NewIds)
    $id = $Action.UserId
    if (-not $id) { $id = $NewIds[$Action.EmployeeId] }
    $row = $Action.Row

    switch ($Action.Type) {
        'CreateUser' {
            $created = New-MgUser -AccountEnabled -DisplayName "$($row.FirstName) $($row.LastName)" `
                -GivenName $row.FirstName -Surname $row.LastName -UserPrincipalName $Action.Upn `
                -MailNickname ($Action.Upn -split '@')[0] -EmployeeId $row.EmployeeId `
                -Department $row.Department -JobTitle $row.JobTitle `
                -PasswordProfile @{ Password = (New-RandomPassword); ForceChangePasswordNextSignIn = $true }
            $NewIds[$Action.EmployeeId] = $created.Id
        }
        'UpdateUser' { Update-MgUser -UserId $id -Department $row.Department -JobTitle $row.JobTitle }
        'DisableUser' { Update-MgUser -UserId $id -AccountEnabled:$false }
        'RevokeSessions' { Revoke-MgUserSignInSession -UserId $id | Out-Null }
        'AddToGroup' { New-MgGroupMember -GroupId $Action.Target -DirectoryObjectId $id }
        'RemoveFromGroup' { Remove-MgGroupMemberByRef -GroupId $Action.Target -DirectoryObjectId $id }
        default { throw "Unknown action type '$($Action.Type)'." }
    }
}

function Invoke-JmlPlan {
    <# Writes every planned action to the audit log. Changes the directory only with -Apply. #>
    param(
        [object[]]$Plan = @(),
        [Parameter(Mandatory)][string]$AuditPath,
        [string]$Operator = 'offline',
        [switch]$Apply
    )
    $runId = [guid]::NewGuid().ToString()
    $mode = if ($Apply) { 'Apply' } else { 'DryRun' }
    $newIds = @{}
    $failed = @{}

    # Written before any change: if the log is not writable the run stops here.
    $start = [pscustomobject]@{ EmployeeId = ''; Type = 'RunStarted'; Upn = ''; Detail = "$(@($Plan).Count) planned action(s)" }
    Write-AuditEntry $AuditPath $runId $mode $Operator $start 'Info' ''

    foreach ($action in $Plan) {
        $errorText = ''
        if ($action.Type -eq 'Manual') { $result = 'NeedsReview' }
        elseif ($action.Type -eq 'Skip') { $result = 'Skipped' }
        elseif (-not $Apply) { $result = 'Planned' }
        elseif ($failed.ContainsKey($action.EmployeeId)) { $result = 'NotRun' }
        else {
            try {
                Invoke-GraphAction $action $newIds
                $result = 'Succeeded'
            }
            catch {
                $result = 'Failed'
                $errorText = $_.Exception.Message
                $failed[$action.EmployeeId] = $true
            }
        }
        Write-AuditEntry $AuditPath $runId $mode $Operator $action $result $errorText
        [pscustomobject]@{ EmployeeId = $action.EmployeeId; Type = $action.Type; Upn = $action.Upn; Detail = $action.Detail; Result = $result; Error = $errorText }
    }
}

function Get-AccessFinding {
    param([Parameter(Mandatory)]$HrRows, [Parameter(Mandatory)]$State, [Parameter(Mandatory)]$Config)

    $hr = @{}
    foreach ($row in $HrRows) { $hr[$row.EmployeeId] = $row }
    $managed = @(Get-ManagedGroupName $Config)
    $present = @{}

    function New-Finding($Severity, $Control, $Account, $Text) {
        [pscustomobject]@{ Severity = $Severity; Control = $Control; Account = $Account; Finding = $Text }
    }

    foreach ($u in $State.users) {
        $row = $null
        if ($u.employeeId) { $row = $hr[$u.employeeId]; $present[$u.employeeId] = $true }
        foreach ($r in @($u.directoryRoles)) { New-Finding 'High' 'A.5.18' $u.upn "Holds directory role '$r': confirm it is still justified" }

        if (Test-ProtectedAccount $u $Config) { New-Finding 'Info' 'A.5.16' $u.upn 'Protected (break-glass) account: excluded from automation, review by hand'; continue }
        if (-not $row) { New-Finding 'Medium' 'A.5.16' $u.upn 'No HR record: identity has no owner (service, shared, guest or orphaned account?)'; continue }

        if ($row.Status -eq 'Leaver') {
            if ($u.enabled) { New-Finding 'High' 'A.5.18' $u.upn 'Leaver account is still enabled' }
            if (@($u.groups).Count) { New-Finding 'High' 'A.5.18' $u.upn "Leaver still member of: $(@($u.groups) -join ', ')" }
            continue
        }

        if (-not $u.enabled) { New-Finding 'Medium' 'A.5.16' $u.upn 'Active in HR but account is disabled' }
        $wanted = @($Config.roles.($row.Role))
        foreach ($g in @($u.groups)) {
            if ($wanted -contains $g) { continue }
            if ($managed -contains $g) { New-Finding 'High' 'A.5.15' $u.upn "Access outside role '$($row.Role)': $g" }
            else { New-Finding 'Low' 'A.5.15' $u.upn "Group not covered by the role matrix: $g" }
        }
        foreach ($g in $wanted) {
            if ($u.enabled -and @($u.groups) -notcontains $g) { New-Finding 'Low' 'A.5.18' $u.upn "Missing access for role '$($row.Role)': $g" }
        }
    }
    foreach ($row in $HrRows) {
        if ($row.Status -eq 'Active' -and -not $present.ContainsKey($row.EmployeeId)) {
            New-Finding 'Low' 'A.5.16' "$($row.FirstName) $($row.LastName) ($($row.EmployeeId))" 'Active in HR with no account'
        }
    }
}

function ConvertTo-Cell { param($Value) ("$Value" -replace '\|', '\|' -replace '[\r\n]+', ' ') }

function New-AccessReviewReport {
    param(
        [Parameter(Mandatory)]$HrRows,
        [Parameter(Mandatory)]$State,
        [Parameter(Mandatory)]$Config,
        [object[]]$Results = @(),
        [Parameter(Mandatory)][string]$Path,
        [string]$Mode = 'DryRun',
        [string]$Source = ''
    )
    $order = @{ High = 0; Medium = 1; Low = 2; Info = 3 }
    $findings = @(Get-AccessFinding $HrRows $State $Config | Sort-Object { $order[$_.Severity] }, Account, Finding)
    $hr = @{}
    foreach ($row in $HrRows) { $hr[$row.EmployeeId] = $row }

    $out = New-Object Collections.Generic.List[string]
    $out.Add('# Access review')
    $out.Add('')
    $out.Add("- Generated (UTC): $([DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm'))")
    $out.Add("- Directory source: $Source")
    $out.Add("- Run mode: $Mode")
    if ($Mode -eq 'DryRun') { $out.Add('- Findings describe the directory **as it is now**. Nothing was changed.') }
    else { $out.Add('- Findings describe the directory **after** this run.') }
    $counts = @('High', 'Medium', 'Low', 'Info' | ForEach-Object { $s = $_; "$s $(@($findings | Where-Object { $_.Severity -eq $s }).Count)" })
    $out.Add("- Findings: $($counts -join ', ')")

    $out.Add(''); $out.Add('## Findings'); $out.Add('')
    if ($findings.Count) {
        $out.Add('| Severity | ISO 27001:2022 | Account | Finding |')
        $out.Add('|---|---|---|---|')
        foreach ($f in $findings) { $out.Add("| $($f.Severity) | $($f.Control) | $(ConvertTo-Cell $f.Account) | $(ConvertTo-Cell $f.Finding) |") }
    }
    else { $out.Add('None.') }

    $out.Add(''); $out.Add($(if ($Mode -eq 'DryRun') { '## Planned actions (not executed)' } else { '## Actions' })); $out.Add('')
    if (@($Results).Count) {
        $out.Add('| Employee | Account | Action | Detail | Result |')
        $out.Add('|---|---|---|---|---|')
        foreach ($r in $Results) { $out.Add("| $($r.EmployeeId) | $(ConvertTo-Cell $r.Upn) | $($r.Type) | $(ConvertTo-Cell $r.Detail) | $($r.Result) $(ConvertTo-Cell $r.Error) |") }
    }
    else { $out.Add('None: the directory already matches HR and the role matrix.') }

    $out.Add(''); $out.Add('## Reviewer sign-off'); $out.Add('')
    $out.Add('| Account | Enabled | HR status / role | Groups | Directory roles | Keep / change | Reviewer | Date |')
    $out.Add('|---|---|---|---|---|---|---|---|')
    foreach ($u in ($State.users | Sort-Object upn)) {
        $row = if ($u.employeeId) { $hr[$u.employeeId] }
        $status = if ($row) { "$($row.Status) / $($row.Role)" } else { 'no HR record' }
        $out.Add("| $(ConvertTo-Cell $u.upn) | $(if ($u.enabled) {'yes'} else {'no'}) | $(ConvertTo-Cell $status) | $(ConvertTo-Cell (@($u.groups) -join ', ')) | $(ConvertTo-Cell (@($u.directoryRoles) -join ', ')) | | | |")
    }

    $out.Add(''); $out.Add('## Control mapping (ISO/IEC 27001:2022 Annex A)'); $out.Add('')
    $out.Add('This report is supporting evidence for an access review. It does not show that a control is effective or that anything is certified.')
    $out.Add('')
    $out.Add('| Control | What the tool contributes | Not covered |')
    $out.Add('|---|---|---|')
    $out.Add('| A.5.15 Access control | Role matrix defines access per role; findings list access outside it | The access control policy itself, application-level permissions, segregation of duties |')
    $out.Add('| A.5.16 Identity management | One account per HR employee ID; lifecycle driven by HR status; accounts without an HR record are listed | Non-human identity ownership, identity proofing of joiners |')
    $out.Add('| A.5.17 Authentication information | New accounts get a random password that is never logged or shown, and must be changed at first sign-in | Secure delivery to the joiner, MFA registration, password policy |')
    $out.Add('| A.5.18 Access rights | Grant, change and removal by role; leavers disabled, sessions revoked, groups removed; this sign-off table | Approval workflow, licences, mailboxes, devices, access outside Entra ID |')
    $out.Add('')
    [IO.File]::WriteAllText($Path, ($out -join "`n"), (New-Object Text.UTF8Encoding($false)))
}

Export-ModuleMember -Function Import-HrData, Get-SnapshotState, Get-GraphState, New-JmlPlan, Invoke-JmlPlan, Get-AccessFinding, New-AccessReviewReport, ConvertTo-UpnPart, New-RandomPassword
