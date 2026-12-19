<#
.SYNOPSIS
    Portable, locale-independent network latency, packet loss, DNS timing,
    live UDP probe, bufferbloat load, and Ethernet adapter verification harness.
    Auto-detects the active Ethernet adapter and default gateway on any Windows PC.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Label,

    [string]$AdapterName,
    [string]$Gateway,
    [string]$DnsTarget = '1.1.1.1',
    [string]$SecondaryDns = '8.8.8.8',
    [string]$UdpTarget = '1.1.1.1',
    [int]$UdpPort = 53,
    [string]$GameServer,
    [switch]$SkipLoad,
    [switch]$DualUpload,
    [string]$OutputDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path (Get-Location).Path 'logs'
}
if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$Inv = [System.Globalization.CultureInfo]::InvariantCulture

function Format-Num {
    param([AllowNull()]$Value, [int]$Decimals = 3)
    if ($null -eq $Value) { return 'N/A' }
    $fmt = if ($Decimals -le 0) { '0' } else { '0.' + ('0' * $Decimals) }
    return ([double]$Value).ToString($fmt, $Inv)
}

function Get-Percentile {
    param([double[]]$SortedValues, [double]$Percentile)
    if (-not $SortedValues -or $SortedValues.Count -eq 0) { return $null }
    $idx = [int][Math]::Ceiling(($Percentile / 100.0) * $SortedValues.Count) - 1
    if ($idx -lt 0) { $idx = 0 }
    if ($idx -ge $SortedValues.Count) { $idx = $SortedValues.Count - 1 }
    return [double]$SortedValues[$idx]
}

function Compute-RttStats {
    param([int]$Sent, [double[]]$Values)
    $received = if ($Values) { $Values.Count } else { 0 }
    $lossPct = if ($Sent -gt 0) { (($Sent - $received) / [double]$Sent) * 100.0 } else { 100.0 }

    if ($received -eq 0) {
        return [ordered]@{
            sent = $Sent; received = 0; loss_pct = [Math]::Round($lossPct, 2)
            min_ms = $null; avg_ms = $null; p95_ms = $null; max_ms = $null
            jitter_stdev_ms = $null; jitter_rfc3550_ms = $null
        }
    }

    $sorted = @($Values | Sort-Object)
    $sum = 0.0
    foreach ($v in $Values) { $sum += $v }
    $avg = $sum / [double]$received

    $stdev = 0.0
    if ($received -gt 1) {
        $sq = 0.0
        foreach ($v in $Values) { $d = $v - $avg; $sq += ($d * $d) }
        $stdev = [Math]::Sqrt($sq / [double]($received - 1))
    }

    $rfcJitter = 0.0
    if ($received -gt 1) {
        $rfcSum = 0.0
        for ($i = 1; $i -lt $received; $i++) { $rfcSum += [Math]::Abs($Values[$i] - $Values[$i - 1]) }
        $rfcJitter = $rfcSum / [double]($received - 1)
    }

    return [ordered]@{
        sent              = $Sent
        received          = $received
        loss_pct          = [Math]::Round($lossPct, 2)
        min_ms            = [Math]::Round($sorted[0], 3)
        avg_ms            = [Math]::Round($avg, 3)
        p95_ms            = [Math]::Round((Get-Percentile -SortedValues $sorted -Percentile 95), 3)
        max_ms            = [Math]::Round($sorted[$sorted.Count - 1], 3)
        jitter_stdev_ms   = [Math]::Round($stdev, 3)
        jitter_rfc3550_ms = [Math]::Round($rfcJitter, 3)
    }
}

# --- Auto-detect active default route, gateway, and Ethernet adapter ---
$defaultRoute = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
    Sort-Object -Property RouteMetric, InterfaceMetric |
    Select-Object -First 1

if ([string]::IsNullOrWhiteSpace($Gateway)) {
    if ($null -ne $defaultRoute -and -not [string]::IsNullOrWhiteSpace($defaultRoute.NextHop)) {
        $Gateway = $defaultRoute.NextHop
    } else {
        throw 'Could not auto-detect default gateway. Pass -Gateway <ip> explicitly.'
    }
}

$adapter = $null
if (-not [string]::IsNullOrWhiteSpace($AdapterName)) {
    $adapter = Get-NetAdapter -Name $AdapterName -ErrorAction Stop
} elseif ($null -ne $defaultRoute) {
    $adapter = Get-NetAdapter -InterfaceIndex $defaultRoute.InterfaceIndex -ErrorAction SilentlyContinue
}
if ($null -eq $adapter) {
    $adapter = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and $_.Virtual -eq $false } | Select-Object -First 1
}
if ($null -eq $adapter) {
    throw 'Could not auto-detect an active network adapter. Pass -AdapterName explicitly.'
}
$AdapterName = $adapter.Name

function Invoke-PingProbe {
    param([System.Net.NetworkInformation.Ping]$PingClient, [string]$Target, [int]$TimeoutMs = 1000)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $reply = $null
    try { $reply = $PingClient.Send($Target, $TimeoutMs) } catch { }
    $sw.Stop()
    $ok = ($null -ne $reply) -and ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success)
    return [pscustomobject]@{
        ok           = $ok
        rtt_ms       = if ($ok) { [double]$reply.RoundtripTime } else { $null }
        stopwatch_ms = if ($ok) { [double]$sw.Elapsed.TotalMilliseconds } else { $null }
    }
}

$script:UdpRng = [System.Random]::new()
function Invoke-UdpDnsProbe {
    param([string]$Target, [int]$Port = 53, [int]$TimeoutMs = 1000)
    $txid = New-Object byte[] 2
    $script:UdpRng.NextBytes($txid)
    $query = [byte[]]@(
        $txid[0], $txid[1], 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x07, 0x65, 0x78, 0x61, 0x6D, 0x70, 0x6C, 0x65,
        0x03, 0x63, 0x6F, 0x6D, 0x00, 0x00, 0x01, 0x00, 0x01
    )
    $udp = [System.Net.Sockets.UdpClient]::new()
    $udp.Client.ReceiveTimeout = $TimeoutMs
    $udp.Client.SendTimeout = $TimeoutMs
    $ok = $false
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $ep = [System.Net.IPEndPoint]::new([System.Net.IPAddress]::Parse($Target), $Port)
        [void]$udp.Send($query, $query.Length, $ep)
        $remote = [System.Net.IPEndPoint]::new([System.Net.IPAddress]::Any, 0)
        $resp = $udp.Receive([ref]$remote)
        $sw.Stop()
        if ($resp -and $resp.Length -ge 12 -and $resp[0] -eq $txid[0] -and $resp[1] -eq $txid[1]) {
            $ok = $true
        }
    } catch {
        $sw.Stop()
    } finally {
        $udp.Close()
        $udp.Dispose()
    }
    return [pscustomobject]@{ ok = $ok; rtt_ms = if ($ok) { [double]$sw.Elapsed.TotalMilliseconds } else { $null } }
}

function Measure-IdlePing {
    param([string]$Target, [int]$Count = 20, [int]$IntervalMs = 150)
    $ping = [System.Net.NetworkInformation.Ping]::new()
    $intVals = New-Object System.Collections.Generic.List[double]
    $swVals = New-Object System.Collections.Generic.List[double]
    try {
        for ($i = 0; $i -lt $Count; $i++) {
            $r = Invoke-PingProbe -PingClient $ping -Target $Target -TimeoutMs 1000
            if ($r.ok) {
                [void]$intVals.Add($r.rtt_ms)
                [void]$swVals.Add($r.stopwatch_ms)
            }
            if ($i -lt ($Count - 1)) { Start-Sleep -Milliseconds $IntervalMs }
        }
    } finally { $ping.Dispose() }
    return [ordered]@{
        target = $Target
        icmp   = Compute-RttStats -Sent $Count -Values $intVals.ToArray()
        sw     = Compute-RttStats -Sent $Count -Values $swVals.ToArray()
    }
}

function Measure-IdleUdp {
    param([string]$Target, [int]$Port = 53, [int]$Count = 15, [int]$IntervalMs = 150)
    $vals = New-Object System.Collections.Generic.List[double]
    for ($i = 0; $i -lt $Count; $i++) {
        $r = Invoke-UdpDnsProbe -Target $Target -Port $Port -TimeoutMs 1000
        if ($r.ok) { [void]$vals.Add($r.rtt_ms) }
        if ($i -lt ($Count - 1)) { Start-Sleep -Milliseconds $IntervalMs }
    }
    return [ordered]@{
        target = "${Target}:${Port}"
        udp    = Compute-RttStats -Sent $Count -Values $vals.ToArray()
    }
}

function Measure-Dns {
    param([string]$Server)
    $domains = @('cloudflare.com', 'google.com', 'github.com', 'example.com', 'wikipedia.org')
    $latencies = New-Object System.Collections.Generic.List[double]
    $failures = 0
    foreach ($d in $domains) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $null = Resolve-DnsName -Name $d -Server $Server -Type A -DnsOnly -NoHostsFile -ErrorAction Stop
            $sw.Stop()
            [void]$latencies.Add($sw.Elapsed.TotalMilliseconds)
        } catch {
            $sw.Stop()
            $failures++
        }
    }
    $avg = if ($latencies.Count -gt 0) { [Math]::Round((($latencies | Measure-Object -Average).Average), 3) } else { $null }
    $max = if ($latencies.Count -gt 0) { [Math]::Round((($latencies | Measure-Object -Maximum).Maximum), 3) } else { $null }
    return [ordered]@{ server = $Server; dns_avg_ms = $avg; dns_max_ms = $max; dns_failures = $failures }
}

function Start-CurlWorker {
    param([string]$Arguments)
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = 'curl.exe'
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $proc = [System.Diagnostics.Process]::new()
    $proc.StartInfo = $psi
    [void]$proc.Start()
    return $proc
}

function Invoke-LoadWithProbes {
    param(
        [string[]]$CurlArgsList,
        [int]$PacingMs = 200,
        [int]$MaxLoopMs = 6500,
        [switch]$IncludeUdp
    )
    $procs = @()
    foreach ($a in $CurlArgsList) { $procs += (Start-CurlWorker -Arguments $a) }

    $ping = [System.Net.NetworkInformation.Ping]::new()
    $gwInt = New-Object System.Collections.Generic.List[double]
    $gwSw = New-Object System.Collections.Generic.List[double]
    $extInt = New-Object System.Collections.Generic.List[double]
    $udpVals = New-Object System.Collections.Generic.List[double]
    $gwSent = 0; $extSent = 0; $udpSent = 0

    try {
        $totalSw = [System.Diagnostics.Stopwatch]::StartNew()
        while (($procs | Where-Object { -not $_.HasExited }).Count -gt 0 -and $totalSw.ElapsedMilliseconds -lt $MaxLoopMs) {
            $tick = [System.Diagnostics.Stopwatch]::StartNew()

            $gwSent++
            $g = Invoke-PingProbe -PingClient $ping -Target $Gateway -TimeoutMs 1000
            if ($g.ok) { [void]$gwInt.Add($g.rtt_ms); [void]$gwSw.Add($g.stopwatch_ms) }

            $extSent++
            $e = Invoke-PingProbe -PingClient $ping -Target $DnsTarget -TimeoutMs 1000
            if ($e.ok) { [void]$extInt.Add($e.rtt_ms) }

            if ($IncludeUdp) {
                $udpSent++
                $u = Invoke-UdpDnsProbe -Target $UdpTarget -Port $UdpPort -TimeoutMs 1000
                if ($u.ok) { [void]$udpVals.Add($u.rtt_ms) }
            }

            $tick.Stop()
            $rem = $PacingMs - [int]$tick.ElapsedMilliseconds
            if ($rem -gt 10) { Start-Sleep -Milliseconds $rem }
        }
    } finally {
        $ping.Dispose()
        $totalMbps = 0.0
        foreach ($p in $procs) {
            if (-not $p.HasExited) {
                if (-not $p.WaitForExit(1500)) { try { $p.Kill() } catch { } }
            }
            $out = $p.StandardOutput.ReadToEnd().Trim()
            $val = 0.0
            if ([double]::TryParse($out, [System.Globalization.NumberStyles]::Float, $Inv, [ref]$val)) {
                $totalMbps += ($val * 8.0 / 1000000.0)
            }
            $p.Dispose()
        }
    }

    $res = [ordered]@{
        throughput_mbps = [Math]::Round($totalMbps, 3)
        gateway_icmp    = Compute-RttStats -Sent $gwSent -Values $gwInt.ToArray()
        gateway_sw      = Compute-RttStats -Sent $gwSent -Values $gwSw.ToArray()
        external_icmp   = Compute-RttStats -Sent $extSent -Values $extInt.ToArray()
    }
    if ($IncludeUdp) {
        $res['external_udp'] = Compute-RttStats -Sent $udpSent -Values $udpVals.ToArray()
    }
    return $res
}

# --- 1. Adapter & Idle Bandwidth Check ---
$stats1 = Get-NetAdapterStatistics -Name $AdapterName
Start-Sleep -Seconds 2
$stats2 = Get-NetAdapterStatistics -Name $AdapterName
$deltaBytes = ($stats2.ReceivedBytes - $stats1.ReceivedBytes) + ($stats2.SentBytes - $stats1.SentBytes)
$idleKbps = [Math]::Round(($deltaBytes * 8.0 / 2.0 / 1000.0), 2)

$tcpConns = @(Get-NetTCPConnection -State Established,SynSent -ErrorAction SilentlyContinue)
$extTcp = @($tcpConns | Where-Object { $_.RemoteAddress -notin @('127.0.0.1', '::1', '0.0.0.0', '::') }).Count
$loopTcp = @($tcpConns | Where-Object { $_.RemoteAddress -in @('127.0.0.1', '::1') }).Count

# --- 2. Idle Latency, UDP & DNS ---
$idleGw = Measure-IdlePing -Target $Gateway -Count 20
$idleDns1 = Measure-IdlePing -Target $DnsTarget -Count 20
$idleDns2 = Measure-IdlePing -Target $SecondaryDns -Count 15
$idleGame = if (-not [string]::IsNullOrWhiteSpace($GameServer)) { Measure-IdlePing -Target $GameServer -Count 20 } else { $null }
$idleUdp = Measure-IdleUdp -Target $UdpTarget -Port $UdpPort -Count 15
$dnsCheck = Measure-Dns -Server $Gateway

# --- 3. Load Tests (Download & Upload Bufferbloat) ---
$dlLoad = $null
$ulLoad = $null
if (-not $SkipLoad) {
    $dlArgs = '-sS -o NUL --max-time 5 -w "%{speed_download}" "https://speed.cloudflare.com/__down?bytes=25000000"'
    $dlLoad = Invoke-LoadWithProbes -CurlArgsList @($dlArgs) -MaxLoopMs 6000

    $tempUpload = Join-Path ([System.IO.Path]::GetTempPath()) "eth_opt_ul_$([Guid]::NewGuid().ToString('N')).bin"
    try {
        $fs = [System.IO.File]::OpenWrite($tempUpload)
        try { $fs.SetLength(12MB) } finally { $fs.Close() }
        $ulArg = "-sS -o NUL --max-time 5 -w `"%{speed_upload}`" --data-binary `"@$tempUpload`" `"https://speed.cloudflare.com/__up`""
        $ulList = if ($DualUpload) { @($ulArg, $ulArg) } else { @($ulArg) }
        $ulLoad = Invoke-LoadWithProbes -CurlArgsList $ulList -MaxLoopMs 6000 -IncludeUdp
    } finally {
        if (Test-Path -LiteralPath $tempUpload) { Remove-Item -LiteralPath $tempUpload -Force -ErrorAction SilentlyContinue }
    }
}

$statsEnd = Get-NetAdapterStatistics -Name $AdapterName
$report = [ordered]@{
    label           = $Label
    timestamp_utc   = (Get-Date).ToUniversalTime().ToString('o')
    hostname        = $env:COMPUTERNAME
    adapter         = [ordered]@{
        name         = $adapter.Name
        description  = $adapter.InterfaceDescription
        status       = $adapter.Status.ToString()
        link_speed   = $adapter.LinkSpeed
        full_duplex  = $adapter.FullDuplex
        mac_address  = $adapter.MacAddress
        rx_errors    = $statsEnd.ReceivedPacketErrors
        tx_errors    = $statsEnd.OutboundPacketErrors
        rx_discards  = $statsEnd.ReceivedDiscardedPackets
        tx_discards  = $statsEnd.OutboundDiscardedPackets
        idle_2s_kbps = $idleKbps
        ext_tcp      = $extTcp
        loopback_tcp = $loopTcp
    }
    gateway         = $Gateway
    idle            = [ordered]@{
        gateway       = $idleGw
        dns_primary   = $idleDns1
        dns_secondary = $idleDns2
        game_server   = $idleGame
        udp           = $idleUdp
    }
    dns_check       = $dnsCheck
    download_load   = $dlLoad
    upload_load     = $ulLoad
}

$jsonPath = Join-Path $OutputDir "$Label.json"
$txtPath = Join-Path $OutputDir "$Label.txt"
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $jsonPath -Encoding UTF8

$lines = New-Object System.Collections.Generic.List[string]
[void]$lines.Add("=== Network Measurement: $Label ($($report.timestamp_utc)) ===")
[void]$lines.Add("Adapter : $($adapter.Name) ($($adapter.InterfaceDescription)) | $($adapter.Status) | $($adapter.LinkSpeed) | FullDuplex=$($adapter.FullDuplex)")
[void]$lines.Add("Errors  : RxErr=$($statsEnd.ReceivedPacketErrors) TxErr=$($statsEnd.OutboundPacketErrors) RxDisc=$($statsEnd.ReceivedDiscardedPackets) TxDisc=$($statsEnd.OutboundDiscardedPackets)")
[void]$lines.Add("Idle BW : $idleKbps kbps | ExtTCP=$extTcp | LoopbackTCP=$loopTcp | Gateway=$Gateway")
[void]$lines.Add("Idle GW : avg=$(Format-Num $idleGw.sw.avg_ms) ms max=$(Format-Num $idleGw.sw.max_ms) ms loss=$($idleGw.icmp.loss_pct)%")
[void]$lines.Add("Idle $DnsTarget : avg=$(Format-Num $idleDns1.icmp.avg_ms) ms p95=$(Format-Num $idleDns1.icmp.p95_ms) ms max=$(Format-Num $idleDns1.icmp.max_ms) ms sd=$(Format-Num $idleDns1.icmp.jitter_stdev_ms) ms loss=$($idleDns1.icmp.loss_pct)%")
[void]$lines.Add("Idle UDP ${UdpTarget}:${UdpPort} : avg=$(Format-Num $idleUdp.udp.avg_ms) ms p95=$(Format-Num $idleUdp.udp.p95_ms) ms max=$(Format-Num $idleUdp.udp.max_ms) ms loss=$($idleUdp.udp.loss_pct)%")
[void]$lines.Add("DNS @$Gateway : avg=$(Format-Num $dnsCheck.dns_avg_ms) ms max=$(Format-Num $dnsCheck.dns_max_ms) ms failures=$($dnsCheck.dns_failures)")
if ($null -ne $dlLoad) {
    [void]$lines.Add("DL Load : $($dlLoad.throughput_mbps) Mbps | GW=$(Format-Num $dlLoad.gateway_sw.avg_ms) ms (loss $($dlLoad.gateway_icmp.loss_pct)%) | $DnsTarget=$(Format-Num $dlLoad.external_icmp.avg_ms) ms max=$(Format-Num $dlLoad.external_icmp.max_ms) ms (loss $($dlLoad.external_icmp.loss_pct)%)")
}
if ($null -ne $ulLoad) {
    $ulMode = if ($DualUpload) { 'UL Dual' } else { 'UL Load' }
    [void]$lines.Add("$ulMode : $($ulLoad.throughput_mbps) Mbps | GW=$(Format-Num $ulLoad.gateway_sw.avg_ms) ms (loss $($ulLoad.gateway_icmp.loss_pct)%) | ICMP $DnsTarget=$(Format-Num $ulLoad.external_icmp.avg_ms) ms max=$(Format-Num $ulLoad.external_icmp.max_ms) ms (loss $($ulLoad.external_icmp.loss_pct)%) | UDP ${UdpTarget}:${UdpPort}=$(Format-Num $ulLoad.external_udp.avg_ms) ms p95=$(Format-Num $ulLoad.external_udp.p95_ms) ms max=$(Format-Num $ulLoad.external_udp.max_ms) ms (loss $($ulLoad.external_udp.loss_pct)%)")
}

$summary = ($lines -join [Environment]::NewLine)
$summary | Set-Content -LiteralPath $txtPath -Encoding UTF8
Write-Output $summary
