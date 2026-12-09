<#
.SYNOPSIS
    Read-only FSLogix health check for an AVD session host.

.DESCRIPTION
    Reports the installed FSLogix version, the effective profile settings (policy and local
    keys), whether the profile share is reachable, which FSLogix virtual disks are attached,
    and the last error lines from the FSLogix Profile log. Makes no changes.

.PARAMETER ProfileShare
    UNC path of the profile share to test, for example \\stprofiles.file.core.windows.net\profiles

.PARAMETER Last
    Number of ERROR/WARN lines to show from the newest Profile log. Default 20.

.EXAMPLE
    .\Get-FSLogixHealth.ps1 -ProfileShare '\\stprofiles.file.core.windows.net\profiles' -Last 40

.NOTES
    Run as administrator on the session host.
#>
[CmdletBinding()]
param(
    [string] $ProfileShare,
    [int] $Last = 20
)

function Get-RegValues([string] $Path) {
    if (Test-Path $Path) {
        $item = Get-ItemProperty -Path $Path
        $item.PSObject.Properties |
            Where-Object { $_.Name -notlike 'PS*' } |
            ForEach-Object { [pscustomobject]@{ Key = $Path; Name = $_.Name; Value = ($_.Value -join ';') } }
    }
}

Write-Host "== FSLogix version" -ForegroundColor Cyan
$apps = Get-ItemProperty 'HKLM:\SOFTWARE\FSLogix\Apps' -ErrorAction SilentlyContinue
if ($apps) { "InstallVersion : $($apps.InstallVersion)" } else { 'FSLogix not installed' }
Get-Service frxsvc, frxccds -ErrorAction SilentlyContinue | Select-Object Name, Status, StartType | Format-Table -AutoSize

Write-Host "== Profile settings (policy keys override local keys)" -ForegroundColor Cyan
$settings = @()
$settings += Get-RegValues 'HKLM:\SOFTWARE\Policies\FSLogix\Profiles'
$settings += Get-RegValues 'HKLM:\SOFTWARE\FSLogix\Profiles'
$settings += Get-RegValues 'HKLM:\SOFTWARE\Policies\FSLogix\ODFC'
$settings += Get-RegValues 'HKLM:\SOFTWARE\FSLogix\ODFC'
if ($settings) { $settings | Format-Table -AutoSize } else { 'No FSLogix profile settings found' }

$odfc = $settings | Where-Object { $_.Key -like '*ODFC' -and $_.Name -eq 'Enabled' -and $_.Value -eq '1' }
if ($odfc) { Write-Warning 'An ODFC container is enabled in addition to the profile container.' }

if ($ProfileShare) {
    Write-Host "== Share reachability" -ForegroundColor Cyan
    $server = ($ProfileShare -split '\\')[2]
    $tnc = Test-NetConnection -ComputerName $server -Port 445 -WarningAction SilentlyContinue
    "TCP 445 to $server : $($tnc.TcpTestSucceeded)"
    "Test-Path $ProfileShare : $(Test-Path $ProfileShare)"
    Get-SmbConnection -ErrorAction SilentlyContinue | Where-Object ServerName -like "$server*" |
        Select-Object ServerName, ShareName, UserName, Dialect | Format-Table -AutoSize
}

Write-Host "== Attached FSLogix / file-backed virtual disks" -ForegroundColor Cyan
Get-Disk | Where-Object BusType -eq 'File Backed Virtual' |
    Select-Object Number, FriendlyName, OperationalStatus, IsReadOnly, @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}} |
    Format-Table -AutoSize

Write-Host "== Latest Profile log errors" -ForegroundColor Cyan
$logDir = 'C:\ProgramData\FSLogix\Logs\Profile'
$log = Get-ChildItem $logDir -Filter *.log -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($log) {
    "Log: $($log.FullName)"
    Select-String -Path $log.FullName -Pattern '\[ERROR|\[WARN' | Select-Object -Last $Last | ForEach-Object { $_.Line }
} else { "No logs in $logDir" }
