# Installs the agent VM's network fence as Hyper-V firewall rules. Needs an
# elevated shell; `agent-vm fence` starts one. The rules apply to every WSL
# distribution, because all of them share one VM, and they persist across
# restarts. They refuse new connections from WSL to everything that is not
# public, as pf does for the VM on the Mac.
#
# -Allow HOST:PORT[,PORT...] leaves those TCP ports of one private address
# open, for the credential proxy.
param(
  [string[]]$Allow = @(),
  [switch]$Remove,
  # Prints the blocked ranges without changing the firewall.
  [switch]$DryRun,
  [string]$Log
)
$ErrorActionPreference = 'Stop'
if ($Log) { Start-Transcript -Path $Log -Force | Out-Null }

try {
  # The VM creator ID of WSL.
  $wsl = '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}'
  $prefix = 'agent-vm-fence'
  $hostPrefix = 'agent-vm-hostfence'

  if (-not $DryRun) {
    # Host rules first: the Hyper-V list shows them too, merged in, and
    # refuses to remove them.
    Get-NetFirewallRule -Name "$hostPrefix-*", "$prefix-host*" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    Get-NetFirewallHyperVRule | Where-Object Name -like "$prefix-*" | Remove-NetFirewallHyperVRule
    Set-NetFirewallHyperVVMSetting -Name $wsl -LoopbackEnabled True
  }
  if ($Remove) {
    'Removed the agent VM fence.'
    return
  }

  # The Hyper-V rules do not cover connections to the PC's own addresses:
  # those arrive on WSL's virtual adapter, where the ordinary firewall
  # decides. WSL reaches Windows for DNS and port forwarding by other means.
  if (-not $DryRun) {
    $adapter = Get-NetAdapter -IncludeHidden -Name 'vEthernet (WSL*' | Select-Object -First 1
    if (-not $adapter) { throw 'No WSL network adapter; start a WSL distribution first.' }
    New-NetFirewallRule -Name "$hostPrefix-adapter" -DisplayName 'Agent VM fence: Windows from WSL' `
      -Direction Inbound -Action Block -InterfaceAlias $adapter.Name | Out-Null
    # WSL's NAT gives a connection to another of the PC's addresses that same
    # address as its source. Programs on Windows that connect to the PC's own
    # address take the loopback path, which the firewall does not filter, so
    # this refuses only the guests. The addresses are read now: after a change
    # of network, `agent-vm check` fails until the fence is installed again.
    $own = Get-NetIPAddress -AddressFamily IPv4 |
      Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and $_.InterfaceIndex -ne $adapter.ifIndex } |
      Select-Object -ExpandProperty IPAddress
    foreach ($address in $own) {
      New-NetFirewallRule -Name "$hostPrefix-$address" -DisplayName "Agent VM fence: $address from WSL" `
        -Direction Inbound -Action Block -LocalAddress $address -RemoteAddress $address | Out-Null
    }
  }

  function ConvertTo-UInt32([string]$Address) {
    $bytes = ([System.Net.IPAddress]::Parse($Address)).GetAddressBytes()
    [Array]::Reverse($bytes)
    [BitConverter]::ToUInt32($bytes, 0)
  }
  function ConvertTo-Address([uint32]$Value) {
    $bytes = [BitConverter]::GetBytes($Value)
    [Array]::Reverse($bytes)
    ([System.Net.IPAddress]::new($bytes)).ToString()
  }

  # Private, CGNAT and tailnet, link-local, multicast and broadcast.
  $private = '10.0.0.0/8', '100.64.0.0/10', '169.254.0.0/16', '172.16.0.0/12',
  '192.168.0.0/16', '224.0.0.0/4', '255.255.255.255/32'
  $ranges = @(foreach ($cidr in $private) {
    $address, $bits = $cidr.Split('/')
    $start = ConvertTo-UInt32 $address
    $size = [uint64]1 -shl (32 - [int]$bits)
    [pscustomobject]@{ First = [uint64]$start; Last = [uint64]$start + $size - 1 }
  })

  # A block rule wins over an allow rule, so an exception is a hole in the
  # blocked ranges, with its other ports blocked again below.
  $holes = @{}
  foreach ($entry in $Allow) {
    $name, $ports = $entry.Split(':')
    $address = [System.Net.Dns]::GetHostAddresses($name) |
      Where-Object AddressFamily -eq 'InterNetwork' | Select-Object -First 1
    if (-not $address) { throw "Cannot resolve $name" }
    $holes[$address.ToString()] = @($ports.Split(',') | ForEach-Object { [int]$_ } | Sort-Object)
  }
  foreach ($hole in $holes.Keys) {
    $point = [uint64](ConvertTo-UInt32 $hole)
    $ranges = @(foreach ($range in $ranges) {
      if ($point -lt $range.First -or $point -gt $range.Last) { $range; continue }
      if ($point -gt $range.First) { [pscustomobject]@{ First = $range.First; Last = $point - 1 } }
      if ($point -lt $range.Last) { [pscustomobject]@{ First = $point + 1; Last = $range.Last } }
    })
  }
  $blocked = foreach ($range in $ranges) {
    $first = ConvertTo-Address ([uint32]$range.First)
    $last = ConvertTo-Address ([uint32]$range.Last)
    if ($first -eq $last) { $first } else { "$first-$last" }
  }

  if ($DryRun) { $blocked; return }

  $common = @{ Direction = 'Outbound'; VMCreatorId = $wsl; Action = 'Block' }
  New-NetFirewallHyperVRule @common -Name "$prefix-private" `
    -DisplayName 'Agent VM fence: private networks' -RemoteAddresses $blocked | Out-Null

  # WSL's NAT network carries IPv4 only, but a mirrored network would not.
  $private6 = 'fc00::/7', 'fe80::/10', 'ff00::/8'
  foreach ($protocol in 'TCP', 'UDP') {
    New-NetFirewallHyperVRule @common -Name "$prefix-private6-$protocol" `
      -DisplayName "Agent VM fence: private IPv6 networks ($protocol)" `
      -Protocol $protocol -RemoteAddresses $private6 | Out-Null
  }

  $index = 0
  foreach ($hole in $holes.Keys) {
    $index++
    $closed = @()
    $next = 1
    foreach ($port in $holes[$hole]) {
      if ($port -gt $next) { $closed += "$next-$($port - 1)" }
      $next = $port + 1
    }
    if ($next -le 65535) { $closed += "$next-65535" }
    New-NetFirewallHyperVRule @common -Name "$prefix-hole$index-tcp" `
      -DisplayName "Agent VM fence: $hole except TCP $($holes[$hole] -join ', ')" `
      -Protocol TCP -RemoteAddresses $hole -RemotePorts $closed | Out-Null
    New-NetFirewallHyperVRule @common -Name "$prefix-hole$index-udp" `
      -DisplayName "Agent VM fence: $hole (UDP)" `
      -Protocol UDP -RemoteAddresses $hole | Out-Null
  }

  Get-NetFirewallHyperVRule | Where-Object Name -like "$prefix-*" |
    Format-List Name, DisplayName, Protocol, RemoteAddresses, RemotePorts
}
catch {
  "Fence failed: $_"
  exit 1
}
finally {
  if ($Log) { Stop-Transcript | Out-Null }
}
