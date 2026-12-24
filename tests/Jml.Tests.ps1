#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# The real Graph cmdlets are imported so that Mock checks our parameter names against them.
# Every one of them is mocked: these tests never contact Microsoft.

BeforeAll {
    Import-Module Microsoft.Graph.Authentication, Microsoft.Graph.Users, Microsoft.Graph.Users.Actions, Microsoft.Graph.Groups
    $script:Root = Split-Path $PSScriptRoot
    Import-Module (Join-Path $Root 'src\Jml.psm1') -Force

    $script:Config = Get-Content (Join-Path $Root 'config\roles.json') -Raw | ConvertFrom-Json
    $script:Hr = @(Import-HrData -Path (Join-Path $Root 'data\hr.csv') -Config $Config)

    function Get-State { Get-SnapshotState (Join-Path $Root 'data\directory.json') }
    function Get-Plan($state = (Get-State), $hr = $Hr) { @(New-JmlPlan -HrRows $hr -State $state -Config $Config -Domain 'nordlicht.example') }
    function Get-Steps($plan, $id) { @($plan | Where-Object EmployeeId -eq $id | ForEach-Object { "$($_.Type) $(if ($_.Type -like '*Group') { $_.Detail })".Trim() }) }
    function Write-Csv($name, $line) {
        $path = Join-Path $TestDrive $name
        Set-Content $path @('EmployeeId,FirstName,LastName,Department,JobTitle,Role,Status', $line) -Encoding UTF8
        $path
    }
}

Describe 'HR file validation' {
    It 'rejects <Name>' -ForEach @(
        @{ Name = 'an unknown role'; Line = 'E1,A,B,IT,T,Wizard,Active'; Message = '*unknown Role*' }
        @{ Name = 'an unknown status'; Line = 'E1,A,B,IT,T,Finance,Gone'; Message = '*Status must be*' }
        @{ Name = 'an empty employee ID'; Line = ',A,B,IT,T,Finance,Active'; Message = '*empty EmployeeId*' }
        @{ Name = 'a duplicate employee ID'; Line = "E1,A,B,IT,T,Finance,Active`nE1,C,D,IT,T,Finance,Active"; Message = '*duplicate EmployeeId*' }
    ) {
        $path = Write-Csv 'bad.csv' $Line
        { Import-HrData -Path $path -Config $Config } | Should -Throw -ExpectedMessage $Message
    }
}

Describe 'Sign-in names' {
    It 'transliterates umlauts and strips accents and punctuation' {
        ConvertTo-UpnPart ('J' + [char]0x00FC + 'rgen') | Should -Be 'juergen'
        ConvertTo-UpnPart ('Ren' + [char]0x00E9 + " O'Neil") | Should -Be 'reneoneil'
    }
    It 'adds a number when the name is taken' {
        (Get-Plan | Where-Object { $_.EmployeeId -eq 'E1009' -and $_.Type -eq 'CreateUser' }).Upn | Should -Be 'anna.becker2@nordlicht.example'
    }
}

Describe 'Planning' {
    BeforeAll { $script:Plan = Get-Plan }

    It 'creates a joiner with the groups of the role' {
        Get-Steps $Plan 'E1002' | Should -Be @('CreateUser', 'AddToGroup SG-AllStaff', 'AddToGroup SG-ServiceDesk-Tools', 'AddToGroup SG-VPN')
    }
    It 'removes old access before adding new access for a mover, and keeps unmanaged groups' {
        Get-Steps $Plan 'E1003' | Should -Be @('UpdateUser', 'RemoveFromGroup SG-ServiceDesk-Tools', 'AddToGroup SG-Server-Admins')
    }
    It 'disables, revokes, then removes groups for a leaver, and leaves mail groups to a human' {
        Get-Steps $Plan 'E1004' | Should -Be @('DisableUser', 'RevokeSessions', 'RemoveFromGroup SG-AllStaff', 'RemoveFromGroup SG-Sales-CRM', 'RemoveFromGroup SG-VPN', 'Manual')
    }
    It 'does nothing for an account that already matches' {
        Get-Steps $Plan 'E1001' | Should -BeNullOrEmpty
    }
    It 'never re-enables a disabled account on its own' {
        Get-Steps $Plan 'E1007' | Should -Be @('Manual')
    }
    It 'never touches accounts that HR does not know' {
        $Plan.Upn | Should -Not -Contain 'svc.scanner@nordlicht.example'
        $Plan.Upn | Should -Not -Contain 'breakglass01@nordlicht.example'
    }
    It 'does not change a protected account even if HR lists it as a leaver' {
        $state = Get-State
        ($state.users | Where-Object upn -like 'breakglass01@*').employeeId = 'E1004x'
        $row = [pscustomobject]@{ EmployeeId = 'E1004x'; Status = 'Leaver'; Role = ''; Department = ''; JobTitle = '' }
        @(Get-Plan $state @($row)).Type | Should -Be @('Manual')
    }
    It 'stops if a group in the role matrix is missing' {
        $state = Get-State
        $state.groups = @($state.groups | Where-Object name -ne 'SG-VPN')
        { Get-Plan $state } | Should -Throw -ExpectedMessage '*SG-VPN*'
    }
    It 'stops if a managed group is role-assignable' {
        $state = Get-State
        ($state.groups | Where-Object name -eq 'SG-Server-Admins').roleAssignable = $true
        { Get-Plan $state } | Should -Throw -ExpectedMessage '*SG-Server-Admins*'
    }
    It 'stops if two accounts share an employee ID' {
        $state = Get-State
        ($state.users | Where-Object upn -like 'svc.scanner@*').employeeId = 'E1001'
        { Get-Plan $state } | Should -Throw -ExpectedMessage '*share employeeId*'
    }
}

Describe 'Running the plan' {
    BeforeEach {
        Mock -ModuleName Jml New-MgUser { [pscustomobject]@{ Id = "new-$UserPrincipalName" } }
        Mock -ModuleName Jml Update-MgUser {}
        Mock -ModuleName Jml Revoke-MgUserSignInSession {}
        Mock -ModuleName Jml New-MgGroupMember {}
        Mock -ModuleName Jml Remove-MgGroupMemberByRef {}
        $script:Audit = Join-Path $TestDrive "$([guid]::NewGuid()).jsonl"
    }

    It 'calls nothing in a dry run and still logs every action' {
        $plan = Get-Plan
        $results = @(Invoke-JmlPlan -Plan $plan -AuditPath $Audit)

        foreach ($cmd in 'New-MgUser', 'Update-MgUser', 'Revoke-MgUserSignInSession', 'New-MgGroupMember', 'Remove-MgGroupMemberByRef') {
            Should -Invoke -ModuleName Jml $cmd -Times 0 -Exactly
        }
        $results.Result | Should -Not -Contain 'Succeeded'
        @(Get-Content $Audit).Count | Should -Be ($plan.Count + 1)
    }

    It 'makes the planned Graph calls with -Apply' {
        $results = @(Invoke-JmlPlan -Plan (Get-Plan) -AuditPath $Audit -Apply)

        $results.Result | Should -Not -Contain 'Failed'
        Should -Invoke -ModuleName Jml New-MgUser -Times 3 -Exactly
        Should -Invoke -ModuleName Jml Update-MgUser -Times 1 -Exactly -ParameterFilter { $UserId -eq 'u4' -and $PesterBoundParameters.ContainsKey('AccountEnabled') -and -not $AccountEnabled }
        Should -Invoke -ModuleName Jml Revoke-MgUserSignInSession -Times 1 -Exactly -ParameterFilter { $UserId -eq 'u4' }
        # A joiner's groups must use the id returned by New-MgUser.
        Should -Invoke -ModuleName Jml New-MgGroupMember -Times 1 -Exactly -ParameterFilter { $GroupId -eq 'g1' -and $DirectoryObjectId -eq 'new-jonas.weber@nordlicht.example' }
        Should -Invoke -ModuleName Jml Remove-MgGroupMemberByRef -Times 1 -Exactly -ParameterFilter { $GroupId -eq 'g5' -and $DirectoryObjectId -eq 'u5' }
    }

    It 'requires a password change at first sign-in and keeps the password out of the log' {
        $script:Passwords = @()
        Mock -ModuleName Jml New-MgUser {
            $global:JmlProfile = $PasswordProfile
            [pscustomobject]@{ Id = 'x' }
        }
        Invoke-JmlPlan -Plan @(Get-Plan | Where-Object EmployeeId -eq 'E1002') -AuditPath $Audit -Apply | Out-Null

        $global:JmlProfile.ForceChangePasswordNextSignIn | Should -BeTrue
        $global:JmlProfile.Password.Length | Should -Be 28
        (Get-Content $Audit -Raw).Contains($global:JmlProfile.Password) | Should -BeFalse
        Remove-Variable JmlProfile -Scope Global
    }

    It 'stops one person at the first failure but carries on with the others' {
        Mock -ModuleName Jml Revoke-MgUserSignInSession { throw 'Graph says no' } -ParameterFilter { $UserId -eq 'u4' }
        $results = @(Invoke-JmlPlan -Plan (Get-Plan) -AuditPath $Audit -Apply)

        ($results | Where-Object { $_.EmployeeId -eq 'E1004' -and $_.Type -eq 'RevokeSessions' }).Result | Should -Be 'Failed'
        ($results | Where-Object { $_.EmployeeId -eq 'E1004' -and $_.Type -eq 'RemoveFromGroup' }).Result | Should -Be @('NotRun', 'NotRun', 'NotRun')
        ($results | Where-Object { $_.EmployeeId -eq 'E1009' -and $_.Type -eq 'CreateUser' }).Result | Should -Be 'Succeeded'
        Get-Content $Audit -Raw | Should -Match 'Graph says no'
    }

    It 'changes nothing if the audit log cannot be written' {
        { Invoke-JmlPlan -Plan (Get-Plan) -AuditPath (Join-Path $TestDrive 'no\such\dir.jsonl') -Apply } | Should -Throw
        Should -Invoke -ModuleName Jml Update-MgUser -Times 0 -Exactly
    }
}

Describe 'Reading the tenant' {
    It 'turns Graph objects into the state the planner uses' {
        Mock -ModuleName Jml Get-MgGroup { [pscustomobject]@{ Id = 'g1'; DisplayName = 'SG-AllStaff'; GroupTypes = @(); MailEnabled = $false; IsAssignableToRole = $null; OnPremisesSyncEnabled = $null } }
        Mock -ModuleName Jml Get-MgUser { [pscustomobject]@{ Id = 'u1'; UserPrincipalName = 'a@b.example'; DisplayName = 'A'; EmployeeId = 'E1'; AccountEnabled = $true; Department = 'IT'; JobTitle = 'T' } }
        Mock -ModuleName Jml Get-MgUserMemberOf {
            [pscustomobject]@{ Id = 'g1'; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.group' } }
            [pscustomobject]@{ Id = 'r1'; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.directoryRole'; displayName = 'User Administrator' } }
        }
        $state = Get-GraphState
        $state.users[0].groups | Should -Be 'SG-AllStaff'
        $state.users[0].directoryRoles | Should -Be 'User Administrator'
        $state.groups[0].dynamic | Should -BeFalse
    }
}

Describe 'Access review' {
    BeforeAll { $script:Findings = @(Get-AccessFinding $Hr (Get-State) $Config) }

    It 'flags <Account>: <Like>' -ForEach @(
        @{ Account = 'tobias.krueger'; Like = 'Leaver account is still enabled'; Control = 'A.5.18' }
        @{ Account = 'lukas.hoffmann'; Like = 'Leaver still member of*'; Control = 'A.5.18' }
        @{ Account = 'elif.yilmaz'; Like = 'Access outside role*SG-Finance-ERP'; Control = 'A.5.15' }
        @{ Account = 'svc.scanner'; Like = 'No HR record*'; Control = 'A.5.16' }
        @{ Account = 'breakglass01'; Like = "Holds directory role 'Global Administrator'*"; Control = 'A.5.18' }
    ) {
        $hit = @($Findings | Where-Object { $_.Account -like "$Account@*" -and $_.Finding -like $Like })
        $hit.Count | Should -Be 1
        $hit[0].Control | Should -Be $Control
    }

    It 'writes a report with all four controls and a sign-off table' {
        $path = Join-Path $TestDrive 'review.md'
        New-AccessReviewReport -HrRows $Hr -State (Get-State) -Config $Config -Path $path
        $text = Get-Content $path -Raw
        foreach ($control in 'A.5.15', 'A.5.16', 'A.5.17', 'A.5.18') { $text | Should -BeLike "*| $control *" }
        $text | Should -BeLike '*## Reviewer sign-off*'
    }
}

Describe 'Entry script' {
    It 'dry-runs the sample data by default and writes report and log' {
        $out = Join-Path $TestDrive 'out'
        & (Join-Path $Root 'Invoke-Jml.ps1') -OutputDirectory $out 6>$null | Out-Null
        Join-Path $out 'access-review.md' | Should -Exist
        (Get-Content (Join-Path $out 'audit.jsonl') -Raw) | Should -Not -Match '"mode":"Apply"'
    }
    It 'runs when started with -File and no paths' {
        # Windows PowerShell 5.1 has no $PSScriptRoot in parameter defaults under -File.
        Copy-Item (Join-Path $Root 'Invoke-Jml.ps1'), (Join-Path $Root 'src'), (Join-Path $Root 'config'), (Join-Path $Root 'data') -Destination (New-Item -ItemType Directory (Join-Path $TestDrive 'copy')) -Recurse
        & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File (Join-Path $TestDrive 'copy\Invoke-Jml.ps1') | Out-Null
        $LASTEXITCODE | Should -Be 0
        Join-Path $TestDrive 'copy\output\access-review.md' | Should -Exist
    }
    It 'refuses -Apply without -Live' {
        { & (Join-Path $Root 'Invoke-Jml.ps1') -Apply } | Should -Throw -ExpectedMessage '*-Live*'
    }
}

Describe 'Live runs' {
    BeforeEach {
        Mock Connect-MgGraph {}
        Mock Get-MgContext { [pscustomobject]@{ Account = 'admin'; TenantId = 't' } }
        Mock New-MgGroup { [pscustomobject]@{ Id = "id-$DisplayName" } }
        Mock New-MgUser { [pscustomobject]@{ Id = "id-$UserPrincipalName" } }
        Mock New-MgGroupMember {}
        $script:Seed = Join-Path $Root 'Initialize-TestTenant.ps1'
        $script:Empty = [pscustomobject]@{ groups = @(); users = @([pscustomobject]@{ id = 'a'; upn = 'admin@x.onmicrosoft.com'; groups = @() }) }
    }
    It 'signs in to the tenant of -Domain, not to whichever one the browser picks' {
        Mock Get-GraphState { Get-State }
        & (Join-Path $Root 'Invoke-Jml.ps1') -Live -Domain 'x.onmicrosoft.com' -OutputDirectory (Join-Path $TestDrive 'live') 6>$null | Out-Null
        Should -Invoke Connect-MgGraph -Times 1 -Exactly -ParameterFilter { $TenantId -eq 'x.onmicrosoft.com' -and $Scopes -notcontains 'User.ReadWrite.All' }
    }
    It 'seeds nothing and asks for no write scope without -Apply' {
        Mock Get-GraphState { $Empty }
        & $Seed -Domain 'x.onmicrosoft.com' 6>$null
        Should -Invoke Connect-MgGraph -Times 1 -Exactly -ParameterFilter { $TenantId -eq 'x.onmicrosoft.com' -and -not ($Scopes -like '*ReadWrite*') }
        foreach ($cmd in 'New-MgGroup', 'New-MgUser', 'New-MgGroupMember') { Should -Invoke $cmd -Times 0 -Exactly }
    }
    It 'seeds groups, accounts and memberships with -Apply' {
        Mock Get-GraphState { $Empty }
        & $Seed -Domain 'x.onmicrosoft.com' -Apply 6>$null
        Should -Invoke New-MgGroup -Times 8 -Exactly
        Should -Invoke New-MgUser -Times 8 -Exactly
        Should -Invoke New-MgUser -Times 1 -Exactly -ParameterFilter { $UserPrincipalName -eq 'lukas.hoffmann@x.onmicrosoft.com' -and $EmployeeId -eq 'E1006' -and -not $AccountEnabled }
        Should -Invoke New-MgGroupMember -Times 14 -Exactly
        Should -Invoke New-MgGroupMember -Times 1 -Exactly -ParameterFilter { $GroupId -eq 'id-SG-Finance-ERP' -and $DirectoryObjectId -eq 'id-elif.yilmaz@x.onmicrosoft.com' }
    }
    It 'creates nothing on a second run' {
        Mock Get-GraphState { $s = Get-State; foreach ($u in $s.users) { $u.upn = $u.upn -replace 'nordlicht.example', 'x.onmicrosoft.com' }; $s }
        & $Seed -Domain 'x.onmicrosoft.com' -Apply 6>$null
        foreach ($cmd in 'New-MgGroup', 'New-MgUser', 'New-MgGroupMember') { Should -Invoke $cmd -Times 0 -Exactly }
    }
    It 'refuses a tenant that already has real people in it' {
        Mock Get-GraphState { [pscustomobject]@{ groups = @(); users = @(1..6 | ForEach-Object { [pscustomobject]@{ id = "$_"; upn = "p$_@x.onmicrosoft.com"; groups = @() } }) } }
        { & $Seed -Domain 'x.onmicrosoft.com' -Apply 6>$null } | Should -Throw -ExpectedMessage '*does not look like an empty test tenant*'
        Should -Invoke New-MgGroup -Times 0 -Exactly
    }
}
