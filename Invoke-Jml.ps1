#Requires -Version 5.1
<#
.SYNOPSIS
  Joiner-mover-leaver run for Microsoft Entra ID. Dry run unless -Apply is given.
.EXAMPLE
  .\Invoke-Jml.ps1                                   # offline dry run on the sample data
.EXAMPLE
  .\Invoke-Jml.ps1 -Live -Domain x.onmicrosoft.com          # dry run that reads a tenant
.EXAMPLE
  .\Invoke-Jml.ps1 -Live -Domain x.onmicrosoft.com -Apply   # makes the changes
#>
[CmdletBinding()]
param(
    [string]$HrPath,
    [string]$RolesPath,
    [string]$SnapshotPath,
    [string]$OutputDirectory,
    [string]$Domain,
    [switch]$Live,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
# Not in param(): Windows PowerShell 5.1 has no $PSScriptRoot there under -File.
if (-not $HrPath) { $HrPath = Join-Path $PSScriptRoot 'data\hr.csv' }
if (-not $RolesPath) { $RolesPath = Join-Path $PSScriptRoot 'config\roles.json' }
if (-not $SnapshotPath) { $SnapshotPath = Join-Path $PSScriptRoot 'data\directory.json' }
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $PSScriptRoot 'output' }
if ($Apply -and -not $Live) { throw '-Apply needs -Live: a snapshot file cannot be changed.' }
if ($Live -and -not $Domain) { throw '-Live needs -Domain (a verified domain of the tenant).' }

Import-Module (Join-Path $PSScriptRoot 'src\Jml.psm1') -Force
$config = Get-Content -LiteralPath $RolesPath -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $Domain) { $Domain = $config.domain }
$hr = @(Import-HrData -Path $HrPath -Config $config)

if ($Live) {
    Import-Module Microsoft.Graph.Authentication, Microsoft.Graph.Users, Microsoft.Graph.Users.Actions, Microsoft.Graph.Groups
    $scopes = @('User.Read.All', 'GroupMember.Read.All', 'Group.Read.All', 'RoleManagement.Read.Directory')
    if ($Apply) { $scopes += 'User.ReadWrite.All', 'User.EnableDisableAccount.All', 'User.RevokeSessions.All', 'GroupMember.ReadWrite.All' }
    Connect-MgGraph -TenantId $Domain -Scopes $scopes -NoWelcome
    $context = Get-MgContext
    $operator = $context.Account
    $source = "Microsoft Graph, tenant $($context.TenantId)"
    $state = Get-GraphState
}
else {
    $operator = "$env:USERNAME (offline)"
    $source = "snapshot file $(Split-Path $SnapshotPath -Leaf)"
    $state = Get-SnapshotState -Path $SnapshotPath
}

$null = New-Item -ItemType Directory -Force -Path $OutputDirectory
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$audit = Join-Path $OutputDirectory 'audit.jsonl'
$report = Join-Path $OutputDirectory 'access-review.md'

$plan = @(New-JmlPlan -HrRows $hr -State $state -Config $config -Domain $Domain)
$results = @(Invoke-JmlPlan -Plan $plan -AuditPath $audit -Operator $operator -Apply:$Apply)

if ($Apply) { $state = Get-GraphState }
$mode = if ($Apply) { 'Apply' } else { 'DryRun' }
New-AccessReviewReport -HrRows $hr -State $state -Config $config -Results $results -Path $report -Mode $mode -Source $source

$results | Format-Table EmployeeId, Type, Upn, Detail, Result -AutoSize -Wrap | Out-Host
Write-Host "Mode: $mode"
Write-Host "Report: $report"
Write-Host "Audit log: $audit"
if (@($results | Where-Object { $_.Result -eq 'Failed' }).Count) { exit 1 }
