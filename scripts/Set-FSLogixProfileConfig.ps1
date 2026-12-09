<#
.SYNOPSIS
    Writes the recommended FSLogix profile-container settings to HKLM:\SOFTWARE\FSLogix\Profiles.

.DESCRIPTION
    Use on the golden image (or a host) when FSLogix is configured locally rather than by GPO.
    Values follow Microsoft's "Configure profile containers" guidance. Supports -WhatIf.
    If FSLogix is configured by GPO, change the GPO instead: policy keys override these values.

.PARAMETER VHDLocations
    One or more SMB paths for the containers.

.PARAMETER SizeInMBs
    Maximum container size. Default 30000.

.PARAMETER BlockFailedLogins
    Also sets PreventLoginWithFailure and PreventLoginWithTempProfile to 1.

.EXAMPLE
    .\Set-FSLogixProfileConfig.ps1 -VHDLocations '\\stprofiles.file.core.windows.net\profiles-w11' -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string[]] $VHDLocations,
    [int] $SizeInMBs = 30000,
    [switch] $BlockFailedLogins
)

$path = 'HKLM:\SOFTWARE\FSLogix\Profiles'
if (-not (Test-Path 'HKLM:\SOFTWARE\FSLogix\Apps')) { throw 'FSLogix is not installed on this machine.' }
if (Test-Path 'HKLM:\SOFTWARE\Policies\FSLogix\Profiles') {
    Write-Warning 'FSLogix policy settings exist (HKLM:\SOFTWARE\Policies\FSLogix\Profiles). They override the values written here.'
}

$dword = [ordered]@{
    Enabled                              = 1
    DeleteLocalProfileWhenVHDShouldApply = 1
    FlipFlopProfileDirectoryName         = 1
    LockedRetryCount                     = 3
    LockedRetryInterval                  = 15
    ReAttachIntervalSeconds              = 15
    ReAttachRetryCount                   = 3
    ProfileType                          = 0
    SizeInMBs                            = $SizeInMBs
    PreventLoginWithFailure              = [int][bool]$BlockFailedLogins
    PreventLoginWithTempProfile          = [int][bool]$BlockFailedLogins
}

if ($PSCmdlet.ShouldProcess($path, 'Write FSLogix profile settings')) {
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
    foreach ($k in $dword.Keys) {
        New-ItemProperty -Path $path -Name $k -PropertyType DWord -Value $dword[$k] -Force | Out-Null
    }
    New-ItemProperty -Path $path -Name VHDLocations -PropertyType MultiString -Value $VHDLocations -Force | Out-Null
    New-ItemProperty -Path $path -Name VolumeType -PropertyType String -Value 'VHDX' -Force | Out-Null
}

Get-ItemProperty $path | Select-Object Enabled, VHDLocations, VolumeType, SizeInMBs, DeleteLocalProfileWhenVHDShouldApply,
    FlipFlopProfileDirectoryName, PreventLoginWithFailure, PreventLoginWithTempProfile
Write-Host 'Changing FlipFlopProfileDirectoryName on an existing share makes FSLogix look for different folder names (users get new profiles).' -ForegroundColor Yellow
