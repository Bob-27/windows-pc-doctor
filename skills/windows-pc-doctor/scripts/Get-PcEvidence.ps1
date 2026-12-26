#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Quick','Display','Crash','Performance','Network','Security','Full')]
    [string]$Mode = 'Quick',
    [datetime]$Until = (Get-Date),
    [datetime]$Since = $Until.AddHours(-24),
    [ValidateRange(10,2000)][int]$Limit = 300
)
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
if ($Since -ge $Until -or ($Until - $Since).TotalDays -gt 31) { throw 'Use an increasing local time range of at most 31 days.' }
. (Join-Path $PSScriptRoot 'Timeline.ps1')
$sections = [ordered]@{}
$coverage = [ordered]@{}
function Read-PcSection {
    param([string]$Name, [scriptblock]$Query)
    try {
        $sections[$Name] = @(& $Query)
        if ($sections[$Name].Count) { $coverage[$Name] = 'ok' }
        else { $coverage[$Name] = 'empty' }
    } catch {
        $sections[$Name] = @()
        $coverage[$Name] = 'unavailable:' + $_.Exception.GetType().Name
    }
}
function Read-PcLog {
    param([string]$Name,[string]$Log,[hashtable]$Filter)
    $Filter.LogName = $Log
    $Filter.StartTime = $Since
    $Filter.EndTime = $Until
    try {
        $events = @(Get-WinEvent -FilterHashtable $Filter -MaxEvents ($Limit + 1) -ErrorAction Stop)
        $coverage[$Name] = if ($events.Count -gt $Limit) {'truncated'} else {'ok'}
        foreach ($record in ($events | Select-Object -First $Limit)) { ConvertTo-PcSignal $record }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { $coverage[$Name] = 'no-matches' }
        else { $coverage[$Name] = 'unavailable:' + $_.Exception.GetType().Name }
    }
}

Read-PcSection OS {
    Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,
        @{n='LastBootUtc';e={$_.LastBootUpTime.ToUniversalTime().ToString('o')}},
        @{n='FreeMemoryMiB';e={[math]::Round($_.FreePhysicalMemory/1024)}},
        @{n='TotalMemoryMiB';e={[math]::Round($_.TotalVisibleMemorySize/1024)}}
}
Read-PcSection Graphics {
    Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,Status,ConfigManagerErrorCode,
        CurrentHorizontalResolution,CurrentVerticalResolution,CurrentRefreshRate
}
if ($Mode -in 'Quick','Display','Full') {
    Read-PcSection Monitors {
        Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorConnectionParams |
            Select-Object Active,VideoOutputTechnology
    }
}
if ($Mode -in 'Quick','Performance','Full','Crash') {
    Read-PcSection CPU {
        Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors,LoadPercentage
    }
    Read-PcSection Firmware {
        Get-CimInstance Win32_BIOS | Select-Object Manufacturer,SMBIOSBIOSVersion
    }
    Read-PcSection Board {
        Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product
    }
    Read-PcSection Memory {
        Get-CimInstance Win32_PhysicalMemory | Select-Object Capacity,Speed,ConfiguredClockSpeed
    }
    Read-PcSection Disk {
        Get-PhysicalDisk | Select-Object MediaType,BusType,HealthStatus,Size
    }
    Read-PcSection Volumes {
        Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID,Size,FreeSpace
    }
}
if ($Mode -in 'Performance','Full') {
    Read-PcSection MemoryPressure {
        Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory |
            Select-Object AvailableMBytes,PercentCommittedBytesInUse,PagesInputPersec
    }
    Read-PcSection DiskActivity {
        Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" |
            Select-Object CurrentDiskQueueLength,DiskBytesPersec
    }
}
if ($Mode -in 'Network','Full') {
    Read-PcSection Network {
        Get-NetAdapter -Physical | Select-Object Status,LinkSpeed,MediaType,DriverVersion
    }
    Read-PcSection NetworkProfile {
        Get-NetConnectionProfile | Select-Object IPv4Connectivity,IPv6Connectivity
    }
    Read-PcSection DNS {
        Get-DnsClientServerAddress | Where-Object {$_.ServerAddresses.Count -gt 0} |
            Select-Object AddressFamily,@{n='ServerCount';e={$_.ServerAddresses.Count}}
    }
}
if ($Mode -in 'Security','Full') {
    Read-PcSection Defender {
        Get-MpComputerStatus | Select-Object AMServiceEnabled,AntivirusEnabled,RealTimeProtectionEnabled,
            AntivirusSignatureAge,QuickScanAge,FullScanAge
    }
    Read-PcSection Firewall {
        Get-NetFirewallProfile | Select-Object Name,Enabled
    }
}

$signals = @(
    if ($Mode -notin 'Network','Security') {
        Read-PcLog SystemAlerts System @{Level=1,2,3}
        Read-PcLog Lifecycle System @{Id=12,41,42,6008,1001,1019,4101,1;ProviderName=@(
            'Microsoft-Windows-Kernel-General','Microsoft-Windows-Kernel-Power',
            'Microsoft-Windows-Power-Troubleshooter','Microsoft-Windows-WER-SystemErrorReporting',
            'EventLog','Display')}
    }
    if ($Mode -in 'Quick','Display','Crash','Full') {
        Read-PcLog DeviceChanges 'Microsoft-Windows-Kernel-PnP/Device Management' @{Id=1010}
        Read-PcLog AppErrors Application @{Id=1000;ProviderName='Application Error'}
    }
)
# The same event can be found by both System queries.
$signals = @($signals | Sort-Object At,Provider,Id,Detail -Unique)
[pscustomobject]@{
    Schema = 1
    Mode = $Mode
    SnapshotUtc = [datetime]::UtcNow.ToString('o')
    SinceUtc = $Since.ToUniversalTime().ToString('o')
    UntilUtc = $Until.ToUniversalTime().ToString('o')
    Coverage = $coverage
    Snapshot = $sections
    Timeline = $signals
    DisplayPairs = @(Get-PcDisplayPairs -Signals $signals)
} | ConvertTo-Json -Depth 7
