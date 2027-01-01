# Only synthetic package state is used. No AppX, COM or driver actions.
$ErrorActionPreference='Stop'
. "$PSScriptRoot/../Start.ps1" -Action Plan
$script:events=@()
function Get-AppxPackage { $script:events+='query'; [pscustomobject]@{Name='Stub';Status='Ok'} }
function Show-Checks {
    $script:readSnapshot.Packages=@(Get-AppxPackage)
    if((Get-PhiPackages).Name -ne 'Stub'){throw 'Missing snapshot'}
}
function Show-WindowsSettings {param([switch]$ReportOnly)
    if(!$ReportOnly -or (Get-PhiPackages).Status -ne 'Ok'){throw 'Unexpected mutation'}
    throw 'Simulated access denied'
}
function Get-PhiHardware { [pscustomobject]@{Class='Win32_VideoController';Rows=@()} }
try {Invoke-PhiCheck} catch {if($_.Exception.Message -ne 'Simulated access denied'){throw}}
if ($null -ne $script:readSnapshot){throw 'Stale snapshot after error'}
$before=$script:events.Count
$null=Get-PhiPackages
if($script:events.Count -ne ($before+1)){throw 'Refresh missed'}
$rows=@(Get-AvailabilityRows ([ordered]@{'Phi Silica'='Failed: missing NPU';'WinML DirectML'='Failed: provider unavailable';'WinML CPU'='Passed';'Aion Preview'='Failed: access denied'}))
if ($rows.Count -ne 3 -or $rows[0].Usable -ne 'NO' -or $rows[1].Usable -ne 'YES' -or $rows[1].Runtime -notmatch 'CPU' -or $rows[1].Evidence -notmatch 'provider unavailable' -or $rows[2].Usable -ne 'NO'){ throw 'Provider evidence lost' }
$warnings=Show-WindowsAI ([pscustomobject]@{Services=@{};Managed=$true;Restart=$true;Build=26100}) 3>&1
if (($warnings -join ' ') -notmatch 'restart is pending' -or ($warnings -join ' ') -notmatch 'Management indicators'){ throw 'Missing restart or managed warning' }
function Test-AIRegistration {param($Name) return $true}
function Start-Process { throw 'Unexpected execution' }
Install-StoreProduct '9NHT9RB2F4HD' 'Microsoft.Copilot'
# Intercept the exact WinGet command name. The test never resolves a host executable.
& {
    $env:LOCALAPPDATA='Mock'
    $script:startCount=0
    function Test-AIRegistration {param($Name) return $false}
    function Test-Path {param($LiteralPath) return $true}
    function Join-Path {param($Path,$ChildPath) return 'Invoke-FakeWinget'}
    function Invoke-FakeWinget { $script:startCount++; $script:LASTEXITCODE=1; 'Store error 0x8a15005e' }
    function Start-Process {throw 'Simulated dialog blocked'}
    $warning=@()
    try { & { Install-StoreProduct "9NHT9RB2F4HD" "Microsoft.Copilot" } 3>&1 | ForEach-Object { $warning+=$_ } }
    catch {if($_.Exception.Message -notmatch 'Manual Store confirmation|Simulated dialog blocked|Store is missing') {throw}}
    if (($warning -join ' ') -notmatch 'Certificate checks remain enabled' -or $script:startCount -ne 1) {throw 'Certificate failure not preserved'}
}
