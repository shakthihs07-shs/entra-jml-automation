#Requires -Version 5.1
<#
.SYNOPSIS
  Fills an EMPTY TEST tenant with the fictional groups and accounts of data/directory.json. Dry run unless -Apply is given.
.EXAMPLE
  .\Initialize-TestTenant.ps1 -Domain x.onmicrosoft.com          # shows what would be created
.EXAMPLE
  .\Initialize-TestTenant.ps1 -Domain x.onmicrosoft.com -Apply   # creates it; safe to run again
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+\.onmicrosoft\.com$')][string]$Domain,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\Jml.psm1')
Import-Module Microsoft.Graph.Authentication, Microsoft.Graph.Users, Microsoft.Graph.Groups
$seed = Get-SnapshotState -Path (Join-Path $PSScriptRoot 'data\directory.json')

$scopes = @('User.Read.All', 'GroupMember.Read.All', 'Group.Read.All', 'RoleManagement.Read.Directory')
if ($Apply) { $scopes += 'User.ReadWrite.All', 'Group.ReadWrite.All' }
Connect-MgGraph -TenantId $Domain -Scopes $scopes -NoWelcome
$state = Get-GraphState

$seedUpns = @($seed.users | ForEach-Object { ($_.upn -split '@')[0] + "@$Domain" })
$others = @($state.users | Where-Object { $seedUpns -notcontains $_.upn })
# A fresh tenant holds one or two admins. More than that is somebody's real directory.
if ($others.Count -gt 5) { throw "This tenant has $($others.Count) other accounts, so it does not look like an empty test tenant. Nothing was changed." }

$groupIds = @{}
foreach ($g in $state.groups) { $groupIds[$g.name] = $g.id }
foreach ($g in $seed.groups) {
    if ($groupIds.ContainsKey($g.name)) { continue }
    if ($g.mailEnabled) { Write-Host "Skip group    $($g.name): Graph cannot create mail-enabled groups of this kind"; continue }
    Write-Host "Create group  $($g.name)"
    if ($Apply) { $groupIds[$g.name] = (New-MgGroup -DisplayName $g.name -MailNickname $g.name -SecurityEnabled -MailEnabled:$false).Id }
}

# All accounts before any membership: Entra needs a moment before a new account can be added to a group.
$userIds = @{}
foreach ($u in $state.users) { $userIds[$u.upn] = $u.id }
foreach ($u in $seed.users) {
    $upn = ($u.upn -split '@')[0] + "@$Domain"
    if ($userIds.ContainsKey($upn)) { continue }
    Write-Host "Create user   $upn$(if (-not $u.enabled) { ' (disabled)' })"
    if (-not $Apply) { continue }
    $new = @{
        DisplayName       = $u.displayName
        UserPrincipalName = $upn
        MailNickname      = ($upn -split '@')[0]
        AccountEnabled    = [bool]$u.enabled
        PasswordProfile   = @{ Password = (New-RandomPassword); ForceChangePasswordNextSignIn = $true }
    }
    foreach ($field in 'employeeId', 'department', 'jobTitle') { if ($u.$field) { $new[$field] = $u.$field } }
    $userIds[$upn] = (New-MgUser @new).Id
}

foreach ($u in $seed.users) {
    $upn = ($u.upn -split '@')[0] + "@$Domain"
    $has = @($state.users | Where-Object { $_.upn -eq $upn } | ForEach-Object { $_.groups })
    foreach ($name in $u.groups) {
        if ($has -contains $name -or ($seed.groups | Where-Object { $_.name -eq $name }).mailEnabled) { continue }
        Write-Host "Add to group  $upn -> $name"
        if ($Apply) { New-MgGroupMember -GroupId $groupIds[$name] -DirectoryObjectId $userIds[$upn] }
    }
}
Write-Host $(if ($Apply) { 'Done.' } else { 'Dry run: nothing was changed. Add -Apply to create this.' })
