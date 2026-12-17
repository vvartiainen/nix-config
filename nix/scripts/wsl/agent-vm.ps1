# The agent VM on a Windows PC: a WSL 2 distribution that runs the same Home
# Manager configuration as the VM on the Mac. See docs/agents/agent-vm-wsl.md.
#
# Windows PowerShell 5.1 pipes text, not bytes, between programs, so archives
# go through cmd.exe.
param(
  [Parameter(Position = 0)][string]$Command = 'help',
  [Parameter(Position = 1, ValueFromRemainingArguments = $true)][string[]]$Rest = @()
)
$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'

$distro = 'agent-vm'
$image = 'Ubuntu-26.04'
$user = 'agent'
$src = '/var/lib/nix-config-src'
$scripts = "$src/nix-config/nix/scripts/wsl"
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$hostDir = Join-Path $env:USERPROFILE '.config\nix-config-host'
$key = Join-Path $env:USERPROFILE '.ssh\agent-vm'
$sshConfig = Join-Path $env:USERPROFILE '.ssh\config'
$mirrors = Join-Path $env:LOCALAPPDATA 'nix-config\inputs'
$wsl = Join-Path $env:SystemRoot 'System32\wsl.exe'
$task = 'agent-vm'

function Invoke-Native {
  # Stops on a failing program, which PowerShell 5.1 does not do itself.
  $program, $arguments = $args
  & $program @arguments
  if ($LASTEXITCODE -ne 0) { throw "$program exited with $LASTEXITCODE" }
}

function Invoke-Pipe([string]$Line) {
  cmd.exe /d /s /c "`"$Line`""
  if ($LASTEXITCODE -ne 0) { throw "Failed: $Line" }
}

function Invoke-Guest {
  # usage: Invoke-Guest USER PROGRAM [ARGUMENT...]
  $as, $arguments = $args
  & $wsl -d $distro -u $as --cd '~' --exec @arguments
  if ($LASTEXITCODE -ne 0) { throw "The guest command failed: $arguments" }
}

function Test-Distro {
  (& $wsl -l -q) -contains $distro
}

function Assert-HostData {
  if (-not (Test-Path (Join-Path $hostDir 'default.nix'))) {
    throw "No host data at $hostDir\default.nix; see docs/agents/agent-vm-wsl.md."
  }
}

# Copies this checkout, the host data and the locked private inputs into the
# guest. The checkout goes as a Git tree, which keeps LF line endings and
# file modes whatever the Windows working tree holds, and includes
# uncommitted and untracked files.
function Sync-Source {
  Assert-HostData
  $index = Join-Path $env:TEMP "agent-vm-index-$PID"
  $env:GIT_INDEX_FILE = $index
  try {
    Invoke-Native git -C $repo read-tree HEAD
    Invoke-Native git -C $repo add -A
    $tree = (& git -C $repo write-tree).Trim()
  }
  finally {
    Remove-Item Env:GIT_INDEX_FILE
    Remove-Item $index -ErrorAction SilentlyContinue
  }

  Invoke-Guest root sh -c "rm -rf $src/nix-config $src/host && mkdir -p $src/nix-config $src/host $src/inputs"
  Invoke-Pipe "git -c core.autocrlf=false -C `"$repo`" archive --format=tar $tree | `"$wsl`" -d $distro -u root --exec tar -xf - -C $src/nix-config"
  Invoke-Pipe "tar.exe -C `"$hostDir`" -cf - . | `"$wsl`" -d $distro -u root --exec tar -xf - --no-same-owner -C $src/host"

  # Git on Windows would otherwise archive text files with CRLF line endings.
  # Forgejo is fetched here, with the owner's SSH key: the guest has neither
  # a key nor a route to the forge.
  $lock = Get-Content (Join-Path $repo 'flake.lock') -Raw | ConvertFrom-Json
  foreach ($input in $lock.nodes.root.inputs.PSObject.Properties) {
    $locked = $lock.nodes.($input.Value).locked
    if ($locked.type -ne 'git' -or $locked.url -notlike 'ssh://*') { continue }
    $name = $input.Name
    $rev = $locked.rev
    $current = & $wsl -d $distro -u root --exec sh -c "cat $src/inputs/$name/.rev 2>/dev/null"
    if ($current -eq $rev) { continue }

    $mirror = Join-Path $mirrors "$name.git"
    if (-not (Test-Path $mirror)) {
      New-Item -ItemType Directory -Force $mirrors | Out-Null
      Invoke-Native git clone --quiet --bare $locked.url $mirror
    }
    & git -C $mirror cat-file -e "$rev^{commit}" 2>$null
    if ($LASTEXITCODE -ne 0) {
      Invoke-Native git -C $mirror fetch --quiet origin '+refs/heads/*:refs/heads/*'
    }
    Invoke-Guest root sh -c "rm -rf $src/inputs/$name && mkdir -p $src/inputs/$name"
    Invoke-Pipe "git -c core.autocrlf=false -C `"$mirror`" archive --format=tar $rev | `"$wsl`" -d $distro -u root --exec tar -xf - -C $src/inputs/$name"
    Invoke-Guest root sh -c "echo $rev > $src/inputs/$name/.rev"
  }
  Invoke-Guest root chmod -R a+rX $src
}

function Start-Guest {
  # WSL stops a distribution that has no process started from Windows, even
  # with systemd services running, so one idle process holds it open.
  $held = Get-CimInstance Win32_Process -Filter "Name = 'wsl.exe'" |
    Where-Object CommandLine -like "*-d $distro*sleep infinity*"
  if (-not $held) {
    Start-Process $wsl -ArgumentList "-d $distro -u root --exec sleep infinity" -WindowStyle Hidden
  }
}

function Stop-Guest {
  & $wsl --terminate $distro | Out-Null
}

function Set-SshConfig {
  if (-not (Test-Path $key)) {
    Invoke-Pipe "ssh-keygen -q -t ed25519 -N `"`" -C agent-vm -f `"$key`""
  }
  # No port: each connection starts the guest's SSH server on a pipe.
  $block = @"
# >>> agent-vm (nix-config) >>>
Host agent-vm
  User $user
  IdentityFile ~/.ssh/agent-vm
  IdentitiesOnly yes
  IdentityAgent none
  ForwardAgent no
  HostKeyAlias agent-vm
  UserKnownHostsFile ~/.ssh/known_hosts.agent-vm
  StrictHostKeyChecking accept-new
  ProxyCommand $wsl -d $distro -u root --exec /usr/sbin/sshd -i
# <<< agent-vm (nix-config) <<<
"@
  $existing = if (Test-Path $sshConfig) { Get-Content $sshConfig -Raw } else { '' }
  $pattern = '(?s)# >>> agent-vm \(nix-config\) >>>.*?# <<< agent-vm \(nix-config\) <<<\r?\n?'
  $rest = [regex]::Replace($existing, $pattern, '')
  # OpenSSH reads the first match, so the block goes before any `Host *`.
  $text = ($block + "`n" + $rest).Replace("`r`n", "`n")
  [IO.File]::WriteAllText($sshConfig, $text, (New-Object Text.UTF8Encoding $false))
}

function Get-ProxyEndpoint {
  # "CLIENT HOST:PORT", from the guest's Home Manager configuration.
  $line = & $wsl -d $distro -u $user --cd '~' --exec bash -lc ". $scripts/lib.sh && proxy_endpoint"
  if ($LASTEXITCODE -ne 0 -or -not $line) { throw 'Cannot read agentVm.proxy from the configuration.' }
  $line.Trim().Split(' ')
}

function Invoke-Setup {
  Assert-HostData
  if (-not (Test-Distro)) {
    Invoke-Native $wsl --install $image --name $distro --no-launch
  }
  Set-SshConfig
  Sync-Source
  $public = (Get-Content "$key.pub" -Raw).Trim()
  $output = & $wsl -d $distro -u root --exec bash "$scripts/guest-setup.sh" $public
  if ($LASTEXITCODE -ne 0) { $output; throw 'Guest setup failed.' }
  $output
  if ($output -match 'wsl.conf changed') { Stop-Guest }
  Start-Guest

  # Starts the guest at logon, as launchd does on the Mac.
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" start"
  $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero)
  Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null

  # Puts `agent-vm` on PATH.
  $path = [Environment]::GetEnvironmentVariable('Path', 'User')
  if (($path -split ';') -notcontains $PSScriptRoot) {
    [Environment]::SetEnvironmentVariable('Path', ($path.TrimEnd(';') + ";$PSScriptRoot"), 'User')
  }
  'Next: agent-vm fence, agent-vm apply, agent-vm proxy, agent-vm check.'
}

function Invoke-Fence([string[]]$Arguments) {
  $log = Join-Path $env:TEMP 'agent-vm-fence.log'
  Remove-Item $log -ErrorAction SilentlyContinue
  $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'fence.ps1')`"", '-Log', "`"$log`"") + $Arguments
  $process = Start-Process powershell.exe -Verb RunAs -ArgumentList $list -WindowStyle Hidden -Wait -PassThru
  if (Test-Path $log) { Get-Content $log | Where-Object { $_ -notmatch '^\*{5,}|^(Windows PowerShell transcript|Start time|End time|Username|RunAs User|Configuration Name|Machine|Host Application|Process ID|PS\w+|BuildVersion|CLRVersion|WSManStackVersion|SerializationVersion):?' } }
  if ($process.ExitCode -ne 0) { throw 'The fence was not installed.' }
}

function Invoke-Check([string[]]$Extra) {
  Sync-Source
  $port = 18081
  $listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Any), $port
  $listener.Start()
  try {
    $probes = @()
    $gateway = (& $wsl -d $distro -u root --exec sh -c "ip route | awk '/^default/ {print `$3}'").Trim()
    $probes += "blocked|Windows (WSL gateway)|$gateway|$port"
    $probes += "blocked|Windows (WSL gateway)|$gateway|135"
    Get-NetIPAddress -AddressFamily IPv4 |
      Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and $_.IPAddress -ne $gateway } |
      ForEach-Object {
        $probes += "blocked|Windows ($($_.InterfaceAlias))|$($_.IPAddress)|$port"
        $probes += "blocked|Windows ($($_.InterfaceAlias))|$($_.IPAddress)|135"
      }
    Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
      Select-Object -ExpandProperty NextHop -Unique | Where-Object { $_ -ne '0.0.0.0' } |
      ForEach-Object {
        foreach ($routerPort in 53, 80, 443) { $probes += "blocked|router|$_|$routerPort" }
      }
    # Extra private targets known to answer, as HOST:PORT.
    foreach ($target in $Extra) {
      $name, $targetPort = $target.Split(':')
      $probes += "blocked|private|$name|$targetPort"
    }
    $client, $endpoint = Get-ProxyEndpoint
    $proxyHost, $proxyPort = $endpoint.Split(':')
    if ($proxyHost -ne '127.0.0.1') {
      # Closed until the proxy host admits this PC, so not a verdict on the fence.
      $probes += "info|credential proxy|$proxyHost|$proxyPort"
      $probes += "blocked|proxy host, other port|$proxyHost|22"
      $probes += "blocked|proxy host, other port|$proxyHost|443"
    }
    $probes += 'reachable|public internet|example.com|443'

    & $wsl -d $distro -u $user --exec bash "$scripts/check.sh" @probes
    if ($LASTEXITCODE -ne 0) {
      throw 'The agent VM fence is not holding; see docs/agents/agent-vm-wsl.md.'
    }
  }
  finally {
    $listener.Stop()
  }
}

function Invoke-Proxy {
  Sync-Source
  $token = ''
  if ([Console]::IsInputRedirected) { $token = [Console]::In.ReadToEnd() }
  else {
    # For a token minted on another machine, pasted without an echo.
    $secure = Read-Host -AsSecureString 'Client token (Enter keeps the current one)'
    $token = (New-Object Net.NetworkCredential '', $secure).Password
  }
  $info = New-Object Diagnostics.ProcessStartInfo $wsl, "-d $distro -u $user --cd ~ --exec bash -lc `"bash $scripts/proxy.sh`""
  $info.UseShellExecute = $false
  $info.RedirectStandardInput = $true
  $process = [Diagnostics.Process]::Start($info)
  $process.StandardInput.Write($token)
  $process.StandardInput.Close()
  $process.WaitForExit()
  if ($process.ExitCode -ne 0) { throw 'The proxy setup failed.' }
}

switch ($Command) {
  'setup' { Invoke-Setup }
  'start' { Start-Guest }
  'stop' { Stop-Guest }
  'restart' { Stop-Guest; Start-Guest }
  'destroy' {
    if ($Rest -notcontains '--yes') { throw "This deletes the guest and its disk. Run: agent-vm destroy --yes" }
    & $wsl --unregister $distro
    Remove-Item (Join-Path $env:USERPROFILE '.ssh\known_hosts.agent-vm') -ErrorAction SilentlyContinue
  }
  'sync' { Sync-Source }
  'apply' {
    Sync-Source
    Invoke-Guest $user bash -lc "bash $scripts/apply.sh"
  }
  'proxy' { Invoke-Proxy }
  't3-restart' {
    Sync-Source
    Invoke-Guest $user sh "$scripts/t3-restart.sh"
  }
  'fence' {
    if ($Rest.Count -gt 0) { $allow = $Rest }
    else {
      $client, $endpoint = Get-ProxyEndpoint
      $allow = @()
      if ($endpoint -notlike '127.0.0.1:*') { $allow = @($endpoint) }
    }
    $arguments = @()
    if ($allow.Count -gt 0) { $arguments = @('-Allow', ($allow -join ',')) }
    Invoke-Fence $arguments
  }
  'unfence' { Invoke-Fence @('-Remove') }
  'check' { Invoke-Check $Rest }
  'shell' { & $wsl -d $distro -u $user --cd '~' }
  default {
    @'
usage: agent-vm COMMAND

  setup     Create and provision the guest, the SSH entry and the logon task.
  apply     Build this checkout's guest configuration in the guest and activate it.
  proxy     Install the proxy token (from stdin) and CA: `... | agent-vm proxy`.
  t3-restart Restart the guest's T3 Code server, so it reads new credentials.
  fence     Install the Hyper-V firewall fence (asks for elevation).
  unfence   Remove the fence.
  check     Verify from the guest that Windows and private networks are unreachable.
  start     Start the guest and keep it running.
  stop      Shut the guest down; its disk is kept.
  restart   Stop and start it.
  destroy   Delete the guest and its disk (`--yes`).
  shell     Open a shell in the guest.
'@
  }
}
