#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot '../skills/windows-pc-doctor/scripts'
. (Join-Path $root 'Timeline.ps1')
function Assert-Result($Condition, $Name) {
    if (-not $Condition) { throw "FAIL: $Name" }
    "PASS: $Name"
}
function New-Signal($Ms,$Source,$Id,$Data='',$Level=2) {
    ConvertTo-PcSignal ([pscustomobject]@{
        TimeCreated = ([datetime]'2024-01-01').AddMilliseconds($Ms)
        ProviderName = $Source
        Id = $Id
        Level = $Level
        Properties = @([pscustomobject]@{Value=$Data})
    })
}
function New-Removal($Ms) { New-Signal $Ms 'Microsoft-Windows-Kernel-PnP' 1010 'DISPLAY\TEST\private' }
function New-Alert($Ms) { New-Signal $Ms 'nvlddmkm' 14 }
$a = New-Removal 0
$b = New-Alert 70
$c = New-Removal 4000
$d = New-Alert 4136
$pairs = @(Get-PcDisplayPairs @($d,$b,$c,$a))
Assert-Result ($pairs.Count -eq 2 -and $pairs[0].DeltaMs -eq 70 -and $pairs[1].DeltaMs -eq 136) 'sort and pair two incidents'
Assert-Result (@(Get-PcDisplayPairs @($a,$b,$d)).Count -eq 1) 'no duplicate pairing'
Assert-Result (@(Get-PcDisplayPairs @($a,$d)).Count -eq 0) 'outside time window'
Assert-Result (@(Get-PcDisplayPairs @($b,$c)).Count -eq 0) 'driver event before removal'
Assert-Result (@(Get-PcDisplayPairs @()).Count -eq 0) 'empty log'
$boot = New-Signal 20 'Microsoft-Windows-Kernel-General' 12
Assert-Result (@(Get-PcDisplayPairs @($a,$boot,$b)).Count -eq 0) 'no pairing across reboot'
Assert-Result ($null -eq (New-Signal 0 'Microsoft-Windows-Kernel-PnP' 1010 'SWD\Audio')) 'ignore other devices'
Assert-Result ($null -eq (New-Signal 0 'nvlddmkm' 14 '' 4)) 'ignore informational events'
Assert-Result ($null -eq (New-Signal 0 'Application Error' 1000 'private.exe')) 'ignore unrelated app'
Assert-Result ((New-Signal 0 'volmgr' 162).Kind -eq 'DumpCreated') 'successful dump is not a disk fault'
Assert-Result ((New-Signal 0 'Microsoft-Windows-WER-SystemErrorReporting' 1001 '0x0000007e (private)').Detail -eq '0x0000007e') 'stop code only'
Assert-Result (($a | ConvertTo-Json) -notmatch 'private') 'omit device identifiers'
$scriptPath = Join-Path $root 'Get-PcEvidence.ps1'
$badRange = $false
try { & $scriptPath -Since '2024-02-01' -Until '2024-01-01' } catch { $badRange = $_.Exception.Message -like 'Use an increasing*' }
Assert-Result $badRange 'reject invalid date ranges'
# Mock collection so the test never reads host data.
function Get-CimInstance { throw 'private detail' }
function Get-WinEvent { throw 'private detail' }
$raw = & $scriptPath -Mode Display
$r = $raw | ConvertFrom-Json
Assert-Result ($r.Coverage.OS -like 'unavailable:*' -and $r.Coverage.SystemAlerts -like 'unavailable:*' -and $raw -notmatch 'private detail') 'denied is not healthy and errors are redacted'
Assert-Result ($r.DisplayPairs.Count -eq 0 -and $r.Timeline.Count -eq 0) 'empty arrays survive JSON'
