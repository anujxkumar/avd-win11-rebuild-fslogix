<#
.SYNOPSIS
    Mounts an FSLogix profile VHD(X) read-only (or dismounts it) so user data can be copied back.

.DESCRIPTION
    Use on a host in drain mode, with the user signed out everywhere. The container is attached
    read-only so it is not changed. Prints the drive letter of the profile volume.

.PARAMETER Path
    Full UNC path of the .vhd or .vhdx file.

.PARAMETER Dismount
    Detach the disk instead of attaching it.

.EXAMPLE
    .\Mount-ProfileReadOnly.ps1 -Path '\\stprofiles.file.core.windows.net\profiles\jdoe_S-1-5-21-...\Profile_jdoe.vhdx'
    .\Mount-ProfileReadOnly.ps1 -Path '<same path>' -Dismount
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Path,
    [switch] $Dismount
)

if (-not (Test-Path $Path)) { throw "Not found or no access: $Path" }

if ($Dismount) {
    Dismount-DiskImage -ImagePath $Path | Out-Null
    "Detached $Path"
    return
}

$img = Mount-DiskImage -ImagePath $Path -Access ReadOnly -NoDriveLetter -PassThru
$disk = $img | Get-Disk
$part = $disk | Get-Partition | Where-Object { $_.Type -ne 'Reserved' } | Sort-Object Size -Descending | Select-Object -First 1

# assign a free drive letter
$used = (Get-Volume).DriveLetter
$letter = [char[]](68..90) | Where-Object { $_ -notin $used } | Select-Object -First 1
$part | Add-PartitionAccessPath -AccessPath "$($letter):\" -ErrorAction Stop

"Mounted read-only as $($letter):"
"User folders are under $($letter):\Profile\ (Desktop, Documents, Favorites, ...)"
"Copy example: robocopy '$($letter):\Profile\Desktop' 'C:\Temp\Restore\Desktop' /E /COPY:DAT /R:1 /W:1"
"Dismount when done: .\Mount-ProfileReadOnly.ps1 -Path '$Path' -Dismount"
