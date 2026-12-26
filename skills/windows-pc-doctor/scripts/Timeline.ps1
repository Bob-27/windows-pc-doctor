# PowerShell 5.1+. Keep only allowlisted facts. Never emit raw event text.
function ConvertTo-PcSignal {
    param($Record)
    $provider = $Record.ProviderName
    $id = [int]$Record.Id
    $detail = ''
    $kind = switch ("$provider/$id") {
        'Microsoft-Windows-Kernel-PnP/1010' {
            if ($Record.Properties.Count -lt 1 -or [string]$Record.Properties[0].Value -notmatch '^DISPLAY\\') { return }
            'MonitorRemoved'
        }
        'Application Error/1000' {
            if ($Record.Properties.Count -lt 1 -or $Record.Properties[0].Value -ne 'dwm.exe') { return }
            'DesktopCompositorCrash'
        }
        'Microsoft-Windows-WER-SystemErrorReporting/1001' {
            if ($Record.Properties.Count -and [string]$Record.Properties[0].Value -match '^(0x[0-9a-f]{8})\b') { $detail = $Matches[1] }
            'BugcheckReported'
        }
        'Microsoft-Windows-WER-SystemErrorReporting/1019' {
            if ($Record.Properties.Count -and [string]$Record.Properties[0].Value -match '^[a-z0-9_.-]{1,60}\.sys$') { $detail = [string]$Record.Properties[0].Value }
            'DriverMentioned'
        }
        'Microsoft-Windows-Kernel-Power/41' { 'UncleanBoot' }
        'EventLog/6008' { 'UnexpectedShutdownReported' }
        'Microsoft-Windows-Kernel-Power/42' { 'Sleep' }
        'Microsoft-Windows-Power-Troubleshooter/1' { 'Resume' }
        'Microsoft-Windows-Kernel-General/12' { 'WindowsStarted' }
        'Display/4101' { 'GraphicsRecovery' }
        'volmgr/161' { 'DumpWriteFailed' }
        'volmgr/162' { 'DumpCreated' }
        default {
            if ($provider -in @('nvlddmkm','amdkmdag','amdwddmg','igfx','igfxn') -and $Record.Level -in 1,2,3) { 'GraphicsWarningOrError' }
            elseif ($provider -eq 'Microsoft-Windows-WHEA-Logger') { 'HardwareEvent' }
            elseif ($provider -in @('disk','storahci','stornvme','Ntfs','Microsoft-Windows-Ntfs','volmgr') -and $Record.Level -in 1,2,3) { 'StorageEvent' }
            else { return }
        }
    }
    [pscustomobject]@{
        At = $Record.TimeCreated.ToUniversalTime().ToString('o')
        Kind = $kind
        Provider = $provider
        Id = $id
        Detail = $detail
    }
}

function Get-PcDisplayPairs {
    param([object[]]$Signals)
    $pending = $null
    foreach ($event in ($Signals | Sort-Object At)) {
        if ($event.Kind -in 'WindowsStarted','Sleep','Resume') { $pending = $null }
        if ($event.Kind -eq 'MonitorRemoved') { $pending = $event }
        if ($null -eq $pending -or $event.Kind -notin 'GraphicsWarningOrError','GraphicsRecovery') { continue }
        $delay = ([datetimeoffset]::Parse($event.At) - [datetimeoffset]::Parse($pending.At)).TotalMilliseconds
        if ($delay -ge 0 -and $delay -le 2000) {
            [pscustomobject]@{
                RemovalUtc = $pending.At
                DriverUtc = $event.At
                DeltaMs = [math]::Round($delay,3)
                DriverProvider = $event.Provider
                Id = $event.Id
            }
        }
        $pending = $null
    }
}
