#requires -version 5.1
# gameflix Windows launcher, counterpart of retroarch.sh / retroarch.end.
param([Parameter(ValueFromRemainingArguments=$true)][string[]]$PlayArgs)

$ErrorActionPreference = 'Stop'

# ---- Configuration (override via environment variables) ---------------------
$RomsDir   = if ($env:GAMEFLIX_ROMS)  { $env:GAMEFLIX_ROMS }  else { Join-Path $env:USERPROFILE 'share\roms' }
$BiosDir   = if ($env:GAMEFLIX_BIOS)  { $env:GAMEFLIX_BIOS }  else { Join-Path $env:USERPROFILE 'share\bios' }
$MountDir  = if ($env:GAMEFLIX_MOUNT) { $env:GAMEFLIX_MOUNT } else { Join-Path $env:TEMP 'gameflix-iso' }
$TsvUrl    = if ($env:GAMEFLIX_TSV)   { $env:GAMEFLIX_TSV }   else { 'https://wizzardsk.github.io/launch.tsv' }
$CacheDir  = Join-Path $env:LOCALAPPDATA 'gameflix'
$MameHash  = if ($env:GAMEFLIX_MAMEHASH) { $env:GAMEFLIX_MAMEHASH } else { '' }  # optional MAME hash dir
# $RetroArch / $CoresDir are resolved below (PATH + common install paths).

# ---- Logging + error surfacing (the bootstrap runs us in a hidden window) ----
New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
$LogFile = Join-Path $CacheDir 'launch.log'
try { Start-Transcript -Path $LogFile -Append | Out-Null } catch {}
function Show-Error([string]$msg) {
  Write-Host $msg
  try { (New-Object -ComObject WScript.Shell).Popup($msg, 0, 'gameflix', 0x10) | Out-Null } catch {}
}
trap {
  Show-Error ("gameflix could not launch the game:`n`n{0}`n`nFull log: {1}" -f $_, $LogFile)
  try { Stop-Transcript | Out-Null } catch {}
  exit 1
}

# ---- Helpers ----------------------------------------------------------------

# A toast with a progress bar while something downloads (the launcher runs in a hidden window); nothing where WinRT toasts are unavailable
$ProgressPreference = 'SilentlyContinue'
$GfToastWatch = {
  param($Path, $Url, $Auth, $Stop)
  $app = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
  for ($i = 0; $i -lt 10 -and -not $Stop.Done; $i++) { Start-Sleep -Milliseconds 100 }
  if ($Stop.Done) { return }
  try {
    $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $name = [uri]::UnescapeDataString((($Url -split '\?')[0] -split '/')[-1])
    $total = 0L
    try {
      $rq = [System.Net.HttpWebRequest]::Create($Url); $rq.Method = 'HEAD'; $rq.Timeout = 20000
      if ($Auth) { $rq.Headers['Authorization'] = $Auth }
      $rs = $rq.GetResponse(); $total = $rs.ContentLength; $rs.Close()
    } catch { }
    $esc = [System.Security.SecurityElement]::Escape("Downloading $name")
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml("<toast><visual><binding template=`"ToastGeneric`"><text>gameflix</text><text>$esc</text><progress value=`"{value}`" valueStringOverride=`"{size}`" status=`"{status}`"/></binding></visual><audio silent=`"true`"/></toast>")
    $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
    $toast.Tag = 'download'; $toast.Group = 'gameflix'
    $notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($app)
    $seq = 0; $shown = $false
    while (-not $Stop.Done) {
      $have = 0L
      foreach ($p in @($Path, "$Path.part")) { if (Test-Path -LiteralPath $p) { $have = [math]::Max($have, (Get-Item -LiteralPath $p).Length) } }
      $data = New-Object Windows.UI.Notifications.NotificationData
      $data.SequenceNumber = [uint32](++$seq)
      if ($have -eq 0) { $data.Values['value'] = 'indeterminate'; $data.Values['size'] = ''; $data.Values['status'] = 'Connecting ...' }
      elseif ($total -gt 0) { $data.Values['value'] = ([double]$have / $total).ToString([cultureinfo]::InvariantCulture); $data.Values['size'] = ('{0:N1} of {1:N1} MB' -f ($have / 1MB), ($total / 1MB)); $data.Values['status'] = ('{0} %' -f [int](100 * $have / $total)) }
      else { $data.Values['value'] = 'indeterminate'; $data.Values['size'] = ('{0:N1} MB' -f ($have / 1MB)); $data.Values['status'] = 'Downloading ...' }
      if (-not $shown) { $toast.Data = $data; $notifier.Show($toast); $shown = $true } else { $null = $notifier.Update($data, 'download', 'gameflix') }
      for ($i = 0; $i -lt 10 -and -not $Stop.Done; $i++) { Start-Sleep -Milliseconds 100 }
    }
    if ($shown) { [Windows.UI.Notifications.ToastNotificationManager]::History.Remove('download', 'gameflix', $app) }
  } catch { }
}
function Start-GfProgress([string]$Path, [string]$Url, [string]$Auth) {
  try {
    $stop = [hashtable]::Synchronized(@{ Done = $false })
    $ps = [PowerShell]::Create().AddScript($GfToastWatch).AddArgument($Path).AddArgument($Url).AddArgument($Auth).AddArgument($stop)
    return @{ PS = $ps; Stop = $stop; Handle = $ps.BeginInvoke() }
  } catch { return $null }
}
function Stop-GfProgress($h) {
  if (-not $h) { return }
  try { $h.Stop.Done = $true; $null = $h.Handle.AsyncWaitHandle.WaitOne(3000); $h.PS.Dispose() } catch { }
}
# Invoke-WebRequest with -OutFile shows the toast; everything else passes through
function Invoke-WebRequest {
  $out = $null; $uri = $null; $auth = $null
  for ($i = 0; $i -lt $args.Count - 1; $i++) {
    switch -regex ([string]$args[$i]) {
      '^-OutFile:?$' { $out = [string]$args[$i + 1] }
      '^-Uri:?$'     { $uri = [string]$args[$i + 1] }
      '^-Headers:?$' { if ($args[$i + 1] -is [hashtable]) { $auth = $args[$i + 1]['Authorization'] } }
    }
  }
  $h = if ($out -and $uri) { Start-GfProgress $out $uri $auth } else { $null }
  try { Microsoft.PowerShell.Utility\Invoke-WebRequest @args } finally { Stop-GfProgress $h }
}
# curl.exe with -o shows the toast; $LASTEXITCODE stays curl's
function Invoke-GfCurl([string]$Exe, [object[]]$CurlArgs) {
  $out = $null; $uri = $null; $auth = $null
  for ($i = 0; $i -lt $CurlArgs.Count; $i++) {
    $a = [string]$CurlArgs[$i]
    if ($a -eq '-o' -and $i + 1 -lt $CurlArgs.Count) { $out = [string]$CurlArgs[$i + 1] }
    elseif ($a -eq '-H' -and $i + 1 -lt $CurlArgs.Count -and ([string]$CurlArgs[$i + 1]) -like 'Authorization:*') { $auth = ([string]$CurlArgs[$i + 1]).Substring(14).Trim() }
    elseif ($a -match '^https?://') { $uri = $a }
  }
  $h = if ($out -and $uri) { Start-GfProgress $out $uri $auth } else { $null }
  try { & $Exe @CurlArgs } finally { Stop-GfProgress $h }
}

# PATH as the registry has it. We are started by the play:// handler, i.e. by explorer.exe, whose environment is a snapshot taken at logon
function Get-RegistryPath {
  $dirs = @()
  foreach ($k in @('HKCU:\Environment',
                   'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment')) {
    try { $v = (Get-ItemProperty -LiteralPath $k -Name Path -ErrorAction Stop).Path } catch { continue }
    if ($v) { $dirs += ([Environment]::ExpandEnvironmentVariables($v) -split ';') }
  }
  return @($dirs | ForEach-Object { $_.Trim().Trim('"') } | Where-Object { $_ })
}

# Expand relative install paths against every attached drive, so an emulator on D:\ (or a portable one on a USB stick) is found just like one on C:\.
function Get-DriveCandidates([string[]]$relative) {
  $out = @()
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if (-not $d.IsReady) { continue }
    if ($d.DriveType -ne [IO.DriveType]::Fixed -and $d.DriveType -ne [IO.DriveType]::Removable) { continue }
    foreach ($r in $relative) { $out += (Join-Path $d.RootDirectory.FullName $r) }
  }
  return $out
}

# Find an executable: honour an explicit override, then PATH, then candidate paths.
function Find-Exe([string]$override, [string]$onPath, [string[]]$candidates) {
  if ($override) { return $override }
  $c = Get-Command $onPath -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  foreach ($d in (Get-RegistryPath)) {
    try { $p = Join-Path $d $onPath } catch { continue }   # skip malformed PATH entries
    try { if (Test-Path -LiteralPath $p) { return $p } } catch { continue }
  }
  foreach ($p in $candidates) { if ($p -and (Test-Path $p)) { return $p } }
  return $null
}

# Split a bash-style command string into argv, honouring single quotes (used for MAME -autoboot_command 'LOAD\n' etc.).
function Split-Command([string]$cmd) {
  $out = @(); $cur = ''; $inq = $false; $has = $false
  for ($i = 0; $i -lt $cmd.Length; $i++) {
    $c = $cmd[$i]
    if ($c -eq "'") { $inq = -not $inq; $has = $true; continue }
    if (-not $inq -and $c -eq ' ') { if ($has) { $out += $cur; $cur = ''; $has = $false }; continue }
    $cur += $c; $has = $true
  }
  if ($has) { $out += $cur }
  return ,$out
}

# URL-encode like the bash urlenc(): keep / a-z A-Z 0-9 . _ ~ -
function Url-Enc([string]$s) {
  $sb = [System.Text.StringBuilder]::new()
  foreach ($b in [System.Text.Encoding]::UTF8.GetBytes($s)) {
    $c = [char]$b
    if ($c -match '[/a-zA-Z0-9._~-]') { [void]$sb.Append($c) }
    else { [void]$sb.AppendFormat('%{0:X2}', $b) }
  }
  $sb.ToString()
}

# Read Internet Archive S3 credentials from rclone.conf, if present.
function Get-IaAuth {
  $candidates = @(
    (Join-Path $env:APPDATA 'rclone\rclone.conf'),
    (Join-Path $env:USERPROFILE '.config\rclone\rclone.conf')
  )
  foreach ($conf in $candidates) {
    if (-not (Test-Path $conf)) { continue }
    $in = $false; $key = ''; $sec = ''
    foreach ($line in Get-Content $conf) {
      if ($line -match '^\[archive\]') { $in = $true; continue }
      if ($line -match '^\[')          { $in = $false; continue }
      if ($in -and $line -match '^\s*access_key_id\s*=\s*(.+?)\s*$')     { $key = $Matches[1] }
      if ($in -and $line -match '^\s*secret_access_key\s*=\s*(.+?)\s*$') { $sec = $Matches[1] }
    }
    if ($key -and $sec) { return "LOW ${key}:${sec}" }
  }
  return ''
}

# Fetch the platform->core/ext/src table, with a local cache fallback for offline use.
function Get-LaunchTable {
  New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
  $cache = Join-Path $CacheDir 'launch.tsv'
  try {
    Invoke-WebRequest -UseBasicParsing -Uri $TsvUrl -OutFile $cache -TimeoutSec 20
  } catch {
    if (-not (Test-Path $cache)) { throw "Cannot fetch $TsvUrl and no cached copy: $_" }
  }
  $rows = @()
  foreach ($line in Get-Content -LiteralPath $cache) {
    if (-not $line) { continue }
    $f = $line -split "`t", 4
    if ($f.Count -lt 1 -or -not $f[0]) { continue }
    $rows += [pscustomobject]@{
      Key  = $f[0]
      Core = if ($f.Count -gt 1) { $f[1] } else { '' }
      Ext  = if ($f.Count -gt 2) { $f[2] } else { '' }
      Src  = if ($f.Count -gt 3) { $f[3] } else { '' }
    }
  }
  return $rows
}

# ---- 1. Resolve the play:// argument to a local path ------------------------
$arg = if ($PlayArgs) { $PlayArgs[0] } else { '' }
if (-not $arg) { Write-Error 'No play:// URL supplied.'; exit 1 }
if ($arg -match '^play://') { $arg = $arg -replace '^play://', '' }
$arg = [uri]::UnescapeDataString($arg)          # %XX -> chars

# arg is now like /platform/folder/rom (forward slashes). Build matching key and local path.
$relUrl   = $arg.TrimStart('/')                 # platform/folder/rom
$matchKey = '/' + $relUrl                        # /platform/folder/rom  (substring-matched against keys)
$local    = Join-Path $RomsDir ($relUrl -replace '/', '\')

# ---- 2. Look up core/ext/src ------------------------------------------------
$table = Get-LaunchTable
$entry = $null
foreach ($row in $table) { if ($matchKey.Contains($row.Key)) { $entry = $row; break } }
if (-not $entry) { Write-Error "No launch mapping found for $matchKey"; exit 1 }
$core = $entry.Core
# Atari VCS (2021) store games are Linux x86-64 programs or packages for emulators, set up by the Linux launcher (retroarch.sh) only.
if ($core -eq 'atarivcs') { Write-Error "Atari VCS (2021) games run with the Linux launcher only"; exit 1 }
$ext  = $entry.Ext
$src  = $entry.Src

# A Sega Lindbergh game, once unpacked, is the folder beside where its zip was (see below): not fetched again
$lindberghDir = if ($core -eq 'linuxloader_libretro' -and $local -like '*.zip') { $local -replace '\.zip$', '' } else { '' }
# an eXoWin3x or eXoWin9x game too (see below)
$exoWin9x = $src -like '*exowin9x*'
$exoWinDir = if (($src -like '*exowin3x*' -or $exoWin9x) -and $local -like '*.zip') { $local -replace '\.zip$', '' } else { '' }
# The zip stays and is mounted; its folder holds only the conf and the game's differencing disk (eXoWin9x) or C:'s overlay (eXoWin3x)
$exoWin9xOld = $exoWin9x -and $exoWinDir -and [bool](Get-ChildItem -LiteralPath $exoWinDir -Directory -ErrorAction SilentlyContinue |
  Get-ChildItem -Filter '*.vhd' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
$exoWin3xOld = -not $exoWin9x -and $exoWinDir -and [bool](Get-ChildItem -LiteralPath $exoWinDir -Directory -ErrorAction SilentlyContinue |
  Where-Object Name -ne 'gameflix-overlay' | Select-Object -First 1)
$exoWinOld = $exoWin9xOld -or $exoWin3xOld
$exoUnpacked = $exoWinOld

# ---- 3. Download the ROM on demand ------------------------------------------
if ($src -and -not (Test-Path -LiteralPath $local) -and -not ($lindberghDir -and (Test-Path -LiteralPath $lindberghDir)) -and -not $exoUnpacked -and $src -notlike '*atari-falcon_202301*' -and $src -notlike '*/atari-tt/*') {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $local) | Out-Null
  # inner = relUrl minus the first two segments (platform/folder)
  $parts = $relUrl.Split('/')
  $inner = if ($parts.Count -gt 2) { ($parts[2..($parts.Count-1)] -join '/') } else { $parts[-1] }
  $url   = $src + (Url-Enc $inner)
  Write-Host "Fetching $(Split-Path -Leaf $local) ..."
  $auth = Get-IaAuth
  $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
  $ok = $false
  $leaf = Split-Path -Leaf $local
  if ($leaf -notmatch '\.' -and $src -match 'mame-software-list-chds') {
    # A CHD software-list entry is a folder holding the disc or disk images (cd32/abreed3d/alien breed 3d (europe).chd)
    New-Item -ItemType Directory -Force -Path $local | Out-Null
    $headers = @{}; if ($auth) { $headers['Authorization'] = $auth }
    try { $listing = (Invoke-WebRequest -UseBasicParsing -Uri "$url/" -Headers $headers -TimeoutSec 60).Content } catch { $listing = '' }
    foreach ($href in ([regex]::Matches($listing, 'href="([^"/?]*\.chd)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)) {
      $chd = Join-Path $local ([uri]::UnescapeDataString($href))
      Write-Host "Fetching $leaf\$(Split-Path -Leaf $chd) ..."
      if ($curl) {
        $cargs = @('-sfL', '--location-trusted', '-o', $chd, "$url/$href")
        if ($auth) { $cargs = @('-H', "Authorization: $auth") + $cargs }
        Invoke-GfCurl $curl.Source $cargs
        if ($LASTEXITCODE -eq 0) { $ok = $true } else { Remove-Item -LiteralPath $chd -Force -ErrorAction SilentlyContinue }
      } else {
        try { Invoke-WebRequest -UseBasicParsing -Uri "$url/$href" -Headers $headers -OutFile $chd; $ok = $true } catch { }
      }
    }
    if (-not $ok) { Remove-Item -LiteralPath $local -Recurse -Force -ErrorAction SilentlyContinue; Write-Error "Download failed: $url/"; exit 1 }
  } elseif ($curl) {
    $cargs = @('-sfL', '--location-trusted', '-o', $local, $url)
    if ($auth) { $cargs = @('-H', "Authorization: $auth") + $cargs }
    Invoke-GfCurl $curl.Source $cargs
    $ok = ($LASTEXITCODE -eq 0)
  } else {
    try {
      $headers = @{}; if ($auth) { $headers['Authorization'] = $auth }
      Invoke-WebRequest -UseBasicParsing -Uri $url -Headers $headers -OutFile $local
      $ok = $true
    } catch { $ok = $false }
  }
  if (-not $ok) {
    if (Test-Path -LiteralPath $local) { Remove-Item -LiteralPath $local -Force }
    Write-Error "Download failed: $url"; exit 1
  }
}

# The files a cue sheet or an .m3u playlist names (a game's .bin tracks, the discs of a PSX game) and a PSX disc's subchannel data (Game.sbi)
if ($src -and (Test-Path -LiteralPath $local -PathType Leaf)) {
  $parts = $relUrl.Split('/')
  $inner = if ($parts.Count -gt 2) { ($parts[2..($parts.Count-1)] -join '/') } else { $parts[-1] }
  $idir  = if ($inner.Contains('/')) { $inner.Substring(0, $inner.LastIndexOf('/') + 1) } else { '' }
  $ldir  = Split-Path -Parent $local
  $curl  = Get-Command curl.exe -ErrorAction SilentlyContinue
  $auth  = Get-IaAuth
  $fetchPart = {
    param($rel, $quiet)
    $to = Join-Path $ldir ($rel -replace '/', '\')
    if (Test-Path -LiteralPath $to) { return $to }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
    if (-not $quiet) { Write-Host "Fetching $rel ..." }
    $u = $src + (Url-Enc ($idir + $rel))
    if ($curl) {
      $cargs = @('-sfL', '--location-trusted', '-o', $to, $u)
      if ($auth) { $cargs = @('-H', "Authorization: $auth") + $cargs }
      Invoke-GfCurl $curl.Source $cargs
      if ($LASTEXITCODE -ne 0) { Remove-Item -LiteralPath $to -Force -ErrorAction SilentlyContinue }
    } else {
      $headers = @{}; if ($auth) { $headers['Authorization'] = $auth }
      try { Invoke-WebRequest -UseBasicParsing -Uri $u -Headers $headers -OutFile $to } catch { Remove-Item -LiteralPath $to -Force -ErrorAction SilentlyContinue }
    }
    if (Test-Path -LiteralPath $to) { return $to }
    if (-not $quiet) { Write-Host "Download failed: $rel" }
    return $null
  }
  $queue = [System.Collections.Generic.List[string]]::new(); $queue.Add($local)
  for ($n = 0; $n -lt $queue.Count -and $n -lt 64; $n++) {
    $f = $queue[$n]
    $refs = @()
    if ($f -match '\.cue$') {
      $refs = Get-Content -LiteralPath $f | ForEach-Object {
        if ($_ -match '^\s*FILE\s+"([^"]+)"') { $Matches[1] } elseif ($_ -match '^\s*FILE\s+(\S+)') { $Matches[1] } }
    } elseif ($f -match '\.m3u$') {
      $refs = Get-Content -LiteralPath $f | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') } | ForEach-Object { $_.Trim() }
    }
    foreach ($ref in $refs) {
      $ref = $ref -replace '\\', '/'
      if (-not $ref -or $ref.StartsWith('/') -or $ref.Contains('..') -or $ref.Contains(':')) { continue }
      $got = & $fetchPart $ref $false
      if ($got) { $queue.Add($got) }
    }
    if ($relUrl -like 'psx/*' -and $f -match '\.(chd|cue|bin|iso|img|pbp)$') {
      [void](& $fetchPart ([IO.Path]::GetFileNameWithoutExtension($f) + '.sbi') $true)
    }
  }
}

# Sega Hikaru (odin_libretro): a clone's set holds only what differs from its parent (airtrixo, sgnascaro)
if ($core -like 'odin_libretro*' -and $src -and $local -like '*.zip') {
  $parent = @{ 'airtrixo' = 'airtrix'; 'sgnascaro' = 'sgnascar' }[[IO.Path]::GetFileNameWithoutExtension($local)]
  $plocal = if ($parent) { Join-Path (Split-Path -Parent $local) "$parent.zip" } else { $null }
  if ($parent -and -not (Test-Path -LiteralPath $plocal)) {
    $auth = Get-IaAuth
    $headers = @{}; if ($auth) { $headers['Authorization'] = $auth }
    Write-Host "Fetching $parent.zip (the parent set) ..."
    try { Invoke-WebRequest -UseBasicParsing -Uri "$src$parent.zip" -Headers $headers -OutFile $plocal } catch { Remove-Item -LiteralPath $plocal -Force -ErrorAction SilentlyContinue }
  }
}

# Sega Naomi GD-ROM games: flycast, as MAME, finds the disc in a folder named after the game beside its zip
if ($src -match '/sega-naomi-naomi2/' -and $local -like '*.zip') {
  $game  = [IO.Path]::GetFileNameWithoutExtension($local)
  $gddir = Join-Path (Split-Path -Parent $local) $game
  if (-not (Get-ChildItem -LiteralPath $gddir -Filter *.chd -ErrorAction SilentlyContinue)) {
    $gdbase = ($src -replace '/sega-naomi-naomi2/.*$', '/sega-naomi-naomi2/') + (Url-Enc $game) + '/'
    $auth = Get-IaAuth
    $headers = @{}; if ($auth) { $headers['Authorization'] = $auth }
    try { $listing = (Invoke-WebRequest -UseBasicParsing -Uri $gdbase -Headers $headers -TimeoutSec 60).Content } catch { $listing = '' }
    foreach ($href in ([regex]::Matches($listing, 'href="([^"/?]*\.chd)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)) {
      New-Item -ItemType Directory -Force -Path $gddir | Out-Null
      $chd = Join-Path $gddir ([uri]::UnescapeDataString($href))
      Write-Host "Fetching $game\$(Split-Path -Leaf $chd) ..."
      try { Invoke-WebRequest -UseBasicParsing -Uri "$gdbase$href" -Headers $headers -OutFile $chd } catch { Remove-Item -LiteralPath $chd -Force -ErrorAction SilentlyContinue }
    }
  }
}

# ---- 4. Mount / extract CD images -------------------------------------------
# A .cue/.gdi image references separate track files, so the emulator needs the whole archive visible.
$rom = $local
# Atari Falcon Archive: a game is a folder of the zip; its files (falcon_files.tsv on the site) become drive C of hatariB, run by an .m3u's #AUTO (as gameflix_falcon)
if ($src -like '*atari-falcon_202301*' -or $src -like '*/atari-tt/*') {
  $lst = Join-Path $CacheDir 'falcon_files.tsv'
  if (-not (Test-Path -LiteralPath $lst) -or ((Get-Item -LiteralPath $lst).LastWriteTime -lt (Get-Date).AddDays(-7))) {
    try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -OutFile $lst -Uri 'https://wizzardsk.github.io/falcon_files.tsv' } catch { }
  }
  $parts = $relUrl.Split('/')
  $key = $src.TrimEnd('/').Split('/')[-1] + '/' + ($parts[2..($parts.Count-1)] -join '/')
  $row = if (Test-Path -LiteralPath $lst) { Get-Content -LiteralPath $lst | Where-Object { ($_ -split "`t")[0] -eq $key } | Select-Object -First 1 }
  if (-not $row) { Write-Error "$key is not in falcon_files.tsv"; exit 1 }
  $cols = $row -split "`t"
  $gem = Join-Path $local 'C.gem'
  if (-not (Test-Path -LiteralPath $gem)) {
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    foreach ($f in ($cols[2] -split '\|')) {
      $to = Join-Path (Join-Path $local 'C') ($f -replace '/', '\')
      if ((Test-Path -LiteralPath $to) -and (Get-Item -LiteralPath $to).Length -gt 0) { continue }
      New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
      Write-Host "Fetching $($parts[-1])/$f ..."
      $u = $src + (Url-Enc (($parts[2..($parts.Count-1)] -join '/') + '/' + $f))
      if ($curl) { Invoke-GfCurl $curl.Source @('-sfL', '--retry', '3', '-o', $to, $u); $okf = ($LASTEXITCODE -eq 0) }
      else { try { Invoke-WebRequest -UseBasicParsing -Uri $u -OutFile $to; $okf = $true } catch { $okf = $false } }
      if (-not $okf) { Remove-Item -LiteralPath $to -Force -ErrorAction SilentlyContinue; Write-Error "Download failed: $f"; exit 1 }
    }
    New-Item -ItemType File -Force -Path $gem | Out-Null
  }
  $name = $parts[-1]
  $rom = Join-Path $local "$name.m3u"
  $prog = $cols[1]; $gemName = 'C.gem'
  if ($prog -like '*/*') { $gemName = 'C\' + ($prog.Substring(0, $prog.LastIndexOf('/')) -replace '/', '\') + '.gem'; New-Item -ItemType File -Force -Path (Join-Path $local $gemName) | Out-Null }
  Set-Content -LiteralPath $rom -Value @('#EXTM3U', ('#AUTO:C:\' + $prog.Split('/')[-1]), $gemName)
}
$script:MountBackend = ''   # 'pfm' | 'ratarmount' | ''
$script:MountTarget  = ''

function Get-Tool($names) {
  foreach ($n in $names) { $c = Get-Command $n -ErrorAction SilentlyContinue; if ($c) { return $c } }
  return $null
}

# 7-Zip: the installed one, else 7z.exe + 7z.dll (they read .7z, .rar and zip) downloaded once from the gameflix repo into the cache. 7za.exe
function Get-SevenZip {
  $t = Get-Tool @('7z.exe')
  if ($t) { return $t }
  foreach ($d in @("$env:ProgramFiles\7-Zip", "${env:ProgramFiles(x86)}\7-Zip")) {
    if ($d -and (Test-Path (Join-Path $d '7z.exe'))) { return Get-Command (Join-Path $d '7z.exe') }
  }
  $bin = Join-Path $CacheDir 'bin'
  $exe = Join-Path $bin '7z.exe'
  if (-not (Test-Path $exe) -or -not (Test-Path (Join-Path $bin '7z.dll'))) {
    New-Item -ItemType Directory -Force -Path $bin | Out-Null
    try {
      foreach ($f in @('7z.dll', '7z.exe')) {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -OutFile (Join-Path $bin "$f.part") `
          -Uri "https://raw.githubusercontent.com/WizzardSK/gameflix/main/bin/windows-x64/$f"
        Move-Item -Force (Join-Path $bin "$f.part") (Join-Path $bin $f)
      }
    } catch { }
  }
  if (Test-Path $exe) { return Get-Command $exe }
  return Get-Tool @('7za.exe')
}

# Mount $local's contents as a browsable folder; return the root dir, or $null.
function Mount-Archive {
  $pfm = Get-Tool @('pfm.exe', 'pfm')
  if ($pfm) {
    & $pfm.Source mount $local | Out-Null
    $script:MountBackend = 'pfm'; $script:MountTarget = $local
    return $local                       # Pismo overlays the file path as a folder
  }
  $ratar = Get-Command ratarmount -ErrorAction SilentlyContinue
  if ($ratar) {
    & ratarmount -u $MountDir 2>$null
    New-Item -ItemType Directory -Force -Path $MountDir | Out-Null
    & ratarmount $local $MountDir
    $script:MountBackend = 'ratarmount'; $script:MountTarget = $MountDir
    return $MountDir
  }
  return $null
}

function Dismount-Archive {
  switch ($script:MountBackend) {
    'pfm'        { $t = Get-Tool @('pfm.exe', 'pfm'); if ($t) { & $t.Source unmount $script:MountTarget 2>$null } }
    'ratarmount' { & ratarmount -u $script:MountTarget 2>$null }
  }
  $script:MountBackend = ''
}

# 7-Zip fallback: extract the whole archive to a cached folder; return it or $null.
function Expand-Archive7z {
  $sevenzip = Get-SevenZip
  if (-not $sevenzip) { return $null }
  $dir  = Join-Path $MountDir ([IO.Path]::GetFileNameWithoutExtension($local))
  $done = Join-Path $dir '.gameflix-done'
  if (-not (Test-Path $done)) {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    & $sevenzip.Source x -y "-o$dir" $local | Out-Null
    New-Item -ItemType File -Force -Path $done | Out-Null
  }
  return $dir
}

# The disc image to start out of an opened archive: the list's own type first, then the usual ones in order of preference, then the largest file.
function Find-Image([string]$root, [string]$want) {
  $files = @(Get-ChildItem -Path $root -Recurse -File -ErrorAction SilentlyContinue)
  foreach ($e in @($want, 'cue', 'gdi', 'm3u', 'ccd', 'chd', 'cdi', 'iso', 'bin', 'img')) {
    if (-not $e) { continue }
    $f = $files | Where-Object { $_.Extension -eq ".$e" } | Sort-Object FullName | Select-Object -First 1
    if ($f) { return $f.FullName }
  }
  $f = $files | Sort-Object Length -Descending | Select-Object -First 1
  if ($f) { return $f.FullName }
  return $null
}

if ($ext -and $local -notmatch '\.(zip|rar|7z)$') {
  $rom = $local   # not an archive after all (3DS .cci); the core takes it as it is
} elseif ($ext) {
  $root = Mount-Archive
  if (-not $root) { $root = Expand-Archive7z }
  if (-not $root) { Write-Error 'Need Pismo File Mount (pfm), 7-Zip (7z.exe), or ratarmount to open CD images.'; exit 1 }
  $found = Find-Image $root $ext
  if ($found) { $rom = $found }
  # ScummVM detects the game in the folder of the file it is given: a file straight inside the game's folder, never one from a subfolder of it
  if ($core -like 'scummvm_libretro*') {
    $f = Get-ChildItem -Path $root -Recurse -Depth 1 -File -ErrorAction SilentlyContinue |
      Sort-Object @{ e = { ($_.FullName.Substring($root.Length).TrimStart('\', '/') -split '[\\/]').Count } },
                  @{ e = { $_.Length }; Descending = $true } | Select-Object -First 1
    if ($f) { $rom = $f.FullName }
  }
} elseif ($local -match '\.(rar|7z)$') {
  $root = Mount-Archive
  if (-not $root) { $root = Expand-Archive7z }
  if (-not $root) { Write-Error 'Need Pismo File Mount (pfm), 7-Zip (7z.exe), or ratarmount to open .rar and .7z archives.'; exit 1 }
  # A title of many files (Wii U NUS) is started from its folder; a single image (a No-Intro DS .7z) is handed over itself.
  $rom = $root
  $files = @(Get-ChildItem -Path $root -Recurse -File -ErrorAction SilentlyContinue)
  if ($files.Count -eq 1) { $rom = $files[0].FullName }
}

# Sega Lindbergh (linuxloader_libretro).
if ($lindberghDir) {
  if (-not (Test-Path -LiteralPath $lindberghDir)) {
    Write-Host "Unpacking $(Split-Path -Leaf $local) ..."
    $part = "$lindberghDir.part"
    Remove-Item -LiteralPath $part -Recurse -Force -ErrorAction SilentlyContinue
    $sevenzip = Get-SevenZip
    if ($sevenzip) { & $sevenzip.Source x -y "-o$part" $local | Out-Null; $ok = ($LASTEXITCODE -eq 0) }
    else { try { Expand-Archive -LiteralPath $local -DestinationPath $part -Force; $ok = $true } catch { $ok = $false } }
    if (-not $ok) { Remove-Item -LiteralPath $part -Recurse -Force -ErrorAction SilentlyContinue; Write-Error "Could not unpack $local"; exit 1 }
    Move-Item -LiteralPath $part -Destination $lindberghDir
    Remove-Item -LiteralPath $local -Force   # unpacked, the zip is only a second copy (up to 6 GB)
  }
  $best = $null
  foreach ($f in Get-ChildItem -LiteralPath $lindberghDir -Recurse -File -ErrorAction SilentlyContinue) {
    if ($f.Length -le 100KB) { continue }
    if ($f.FullName -match '[\\/](lib|lib32|lost\+found)[\\/]') { continue }
    if ($f.Name -match '\.(so|ko)$|\.so\.|test') { continue }
    $b = New-Object byte[] 17
    try { $fs = [IO.File]::OpenRead($f.FullName); $n = $fs.Read($b, 0, 17); $fs.Close() } catch { continue }
    # the ELF magic, 32-bit (EI_CLASS 1), an executable (e_type 2)
    if ($n -lt 17 -or $b[0] -ne 0x7f -or $b[1] -ne 0x45 -or $b[2] -ne 0x4c -or $b[3] -ne 0x46 -or $b[4] -ne 1 -or $b[16] -ne 2) { continue }
    if (-not $best -or $f.Length -gt $best.Length) { $best = $f }
  }
  if (-not $best) { Write-Error "No Lindbergh game program found in $lindberghDir"; exit 1 }
  Write-Host "Lindbergh program: $($best.FullName.Substring($lindberghDir.Length + 1))"
  $rom = $best.FullName
}

# Windows 3.x games from eXoWin3x, in the DOSBox-X core.
if ($exoWinDir) {
  $exoRoot = $exoWinDir
  if (-not $exoWinOld) {
    # mounted (Pismo, ratarmount) or unpacked into the mount folder, not beside the zip
    $exoRoot = Mount-Archive
    if (-not $exoRoot) { $exoRoot = Expand-Archive7z }
    if (-not $exoRoot) {
      $exoRoot = Join-Path $MountDir ([IO.Path]::GetFileNameWithoutExtension($local))
      if (-not (Test-Path -LiteralPath (Join-Path $exoRoot '.gameflix-done'))) {
        Expand-Archive -LiteralPath $local -DestinationPath $exoRoot -Force
        New-Item -ItemType File -Force -Path (Join-Path $exoRoot '.gameflix-done') | Out-Null
      }
    }
    New-Item -ItemType Directory -Force -Path $exoWinDir | Out-Null
  }
  $top = Get-ChildItem -LiteralPath $exoRoot -Directory | Select-Object -First 1
  if (-not $top) { Write-Error "No game folder in $exoRoot"; exit 1 }
  $conf = Join-Path $exoWinDir 'gameflix-dosbox.conf'
  if ($exoWin9x) {
    # Windows 95/98 games from eXoWin9x in the DOSBox-X core
    $exoBase = Join-Path $env:LOCALAPPDATA 'gameflix\eXoWin9x'
    $baseDisks = @{
      'w98-c.vhd' = @(1640769394, 1782090774, 396591616); 'w98-c-net.vhd' = @(1353870470, 1497314868, 394493952)
      'w98-c-net2.vhd' = @(1497314941, 1640769326, 392396288); 'win95dx8.vhd' = @(1782090845, 1932357669, 264308224)
      'win98chinese.vhd' = @(1932357744, 2048314995, 273129984); 'win98jap.vhd' = @(2048315066, 2231365705, 469918720)
    }
    function Get-Win9xBase([string]$file) {
      if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -gt 0) { return }
      $d = $baseDisks[(Split-Path -Leaf $file).ToLower()]
      if (-not $d) { Write-Error "Unknown eXoWin9x base disk $file"; exit 1 }
      Write-Host "Fetching the Windows base disk $(Split-Path -Leaf $file) ($([int]($d[2] / 1MB)) MB) ..."
      New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file) | Out-Null
      $part = "$file.part"
      try {
        $req = [Net.HttpWebRequest]::Create('https://archive.org/download/exowin9x-full/eXoWin9x/eXo/util/utilWin9x.zip')
        $req.AddRange([long]$d[0], [long]$d[1])
        $resp = $req.GetResponse()
        $inflate = New-Object IO.Compression.DeflateStream($resp.GetResponseStream(), [IO.Compression.CompressionMode]::Decompress)
        $out = [IO.File]::Create($part)
        try { $inflate.CopyTo($out) } finally { $out.Close(); $inflate.Close(); $resp.Close() }
        if ((Get-Item -LiteralPath $part).Length -ne $d[2]) { throw 'size' }
        Move-Item -LiteralPath $part -Destination $file -Force
      } catch {
        Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
        Write-Error "Could not fetch the base disk $(Split-Path -Leaf $file)"; exit 1
      }
    }
    if (-not (Test-Path -LiteralPath $conf)) {
      $year = Split-Path -Leaf (Split-Path -Parent $exoWinDir)
      if ($year -match '(\d{4})$') { $year = $Matches[1] }   # the list's folder: "eXoWin9x 1994"
      Write-Host "Fetching Play.conf of $($top.Name) ..."
      $url = "https://archive.org/download/exowin9x-full/eXoWin9x/Content/%21Win9Xmetadata.zip/eXo/eXoWin9x/%21win9x/$year/$([uri]::EscapeDataString($top.Name))/Play.conf"
      $text = $null
      try { $text = (Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 60).Content } catch { }
      if (-not $text) { Write-Error "$($top.Name) has no Play.conf: it runs in 86Box or PCBox, not DOSBox-X"; exit 1 }
      # every .\eXoWin9x\<year>\... and .\emulators\... path, quoted or not
      $gameRoot = $exoRoot
      $text = [regex]::Replace($text, '"\.\\(eXoWin9x|emulators)\\([^"]*)"|\.\\(eXoWin9x|emulators)\\(\S*)', {
        param($m)
        $kind = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[3].Value }
        $rel = if ($m.Groups[2].Success) { $m.Groups[2].Value } else { $m.Groups[4].Value }
        $rel = $rel.Trim() -replace '/', '\'
        if ($kind -ieq 'emulators') { $p = Join-Path $exoBase "emulators\$rel" }
        else { $p = Join-Path $gameRoot ($rel -replace '^[^\\]*\\', '') }   # past the year
        '"' + $p + '"'
      }, 'IgnoreCase')
      # the game's disk in the mount: a differencing disk beside the zip on it, made once (vhdmake without -f keeps one that is there)
      if ($exoRoot -ne $exoWinDir) {
        $text = [regex]::Replace($text, '(?m)^(\s*imgmount\s+\S+\s+)"([^"]*\.vhd)"', {
          param($m)
          $parent = $m.Groups[2].Value
          if (-not $parent.StartsWith($exoRoot, [StringComparison]::OrdinalIgnoreCase)) { return $m.Value }
          $child = Join-Path $exoWinDir (Split-Path -Leaf $parent)
          "vhdmake -l `"$parent`" `"$child`"`n" + $m.Groups[1].Value + '"' + $child + '"'
        }, 'IgnoreCase')
      }
      [IO.File]::WriteAllText($conf, ($text -replace "`r", ''))
    }
    foreach ($m in [regex]::Matches([IO.File]::ReadAllText($conf), '"([^"]*\\parent\\[^"]*\.vhd)"', 'IgnoreCase')) { Get-Win9xBase $m.Groups[1].Value }
    $core = 'dosbox_libretro'
    $rom = $conf
  }
  elseif (-not (Test-Path -LiteralPath $conf)) {
    Write-Host "Fetching dosbox.conf of $($top.Name) ..."
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    $curlUrl = "https://archive.org/download/exowin3x_202107/Content/%21Win3Xmetadata.zip/eXo/eXoWin3x/%21win3x/$([uri]::EscapeDataString($top.Name))/dosbox.conf"
    $text = $null
    if ($curl) { $text = (& $curl.Source -sfL --retry 3 $curlUrl) -join "`n"; if ($LASTEXITCODE -ne 0) { $text = $null } }
    else { try { $text = (Invoke-WebRequest -UseBasicParsing -Uri $curlUrl -TimeoutSec 60).Content } catch { } }
    if (-not $text) { Write-Error "No dosbox.conf for $($top.Name)"; exit 1 }
    # every .\eXoWin3x\... path, quoted or not; Windows matches case itself
    $root = $exoRoot
    $text = [regex]::Replace($text, '"\.\\eXoWin3x\\([^"]*)"|\.\\eXoWin3x\\(\S*)', {
      param($m)
      $rel = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
      '"' + (Join-Path $root $rel).TrimEnd('\') + '"'
    }, 'IgnoreCase')
    if ($exoRoot -ne $exoWinDir) {
      # C: from the read-only mount: an overlay takes the writes
      $ov = Join-Path $exoWinDir 'gameflix-overlay'
      $text = [regex]::Replace($text, '(?m)^(\s*@?mount\s+c\s+"[^"]*".*)$', {
        param($m)
        $m.Groups[1].Value.TrimEnd("`r") + "`nmount -t overlay c `"$ov`""
      }, 'IgnoreCase')
      # C: as a disk image: a copy beside the zip, written to
      $text = [regex]::Replace($text, '(?m)^(\s*@?imgmount\s+c\s+)"([^"]*)"', {
        param($m)
        $img = $m.Groups[2].Value
        if (-not $img.StartsWith($exoRoot, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $img -PathType Leaf)) { return $m.Value }
        $copy = Join-Path $exoWinDir (Split-Path -Leaf $img)
        if (-not (Test-Path -LiteralPath $copy)) { Copy-Item -LiteralPath $img -Destination $copy }
        $m.Groups[1].Value + '"' + $copy + '"'
      }, 'IgnoreCase')
    }
    [IO.File]::WriteAllText($conf, ($text -replace "`r", ''))
  }
  if (-not $exoWin9x) {
    New-Item -ItemType Directory -Force -Path (Join-Path $exoWinDir 'gameflix-overlay') | Out-Null
    $core = 'dosbox_libretro'
    $rom = $conf
  }
}

# ---- Resolve emulator executables (PATH + common Windows install locations) -
function J($a, $b) { if ($a) { Join-Path $a $b } else { $null } }
$pf = ${env:ProgramFiles}; $pfx8 = ${env:ProgramFiles(x86)}
$RetroArch = Find-Exe $env:GAMEFLIX_RETROARCH 'retroarch.exe' (@(
  (J $env:LOCALAPPDATA 'Programs\RetroArch\retroarch.exe'),
  (J $pf   'RetroArch\retroarch.exe'),
  (J $pfx8 'RetroArch\retroarch.exe'),
  (J $pfx8 'Steam\steamapps\common\RetroArch\retroarch.exe')
) + (Get-DriveCandidates @(
  'RetroArch-Win64\retroarch.exe',
  'RetroArch\retroarch.exe',
  'Games\RetroArch\retroarch.exe',
  'Emulators\RetroArch\retroarch.exe',
  'SteamLibrary\steamapps\common\RetroArch\retroarch.exe'
)))
# RetroArch itself, when none is installed: the libretro buildbot's nightly
$RaHome = Join-Path $env:LOCALAPPDATA 'Programs\RetroArch'
$RaMark = Join-Path $RaHome 'gameflix-nightly.txt'
function Install-RetroArchNightly([bool]$update) {
  $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'x86') { 'x86' } else { 'x86_64' }
  $url = "https://buildbot.libretro.com/nightly/windows/$arch/RetroArch.7z"
  $remote = $null
  try { $remote = [string](Invoke-WebRequest -UseBasicParsing -Method Head -Uri $url -TimeoutSec 60).Headers['Last-Modified'] } catch { }
  if ($update) {
    if (-not $remote -or (Get-Content -LiteralPath $RaMark -ErrorAction SilentlyContinue) -eq $remote) { return }
    if (Get-Process retroarch -ErrorAction SilentlyContinue) { return }   # one instance at a time
    Write-Host 'Updating RetroArch (nightly) from the libretro buildbot ...'
  } else {
    Write-Host 'Downloading RetroArch (nightly) from the libretro buildbot ...'
  }
  $sz = Get-SevenZip
  if (-not $sz) { throw "No 7-Zip to unpack RetroArch with; install RetroArch, or 7-Zip." }
  $tmp = Join-Path $env:TEMP "gameflix-retroarch-$PID"
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  try {
    $z = Join-Path $tmp 'RetroArch.7z'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $z -TimeoutSec 1800
    & $sz.Source x -y -bd "-o$tmp" $z | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "7-Zip could not unpack $url" }
    $src = Get-ChildItem -LiteralPath $tmp -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'retroarch.exe') } | Select-Object -First 1
    if (-not $src) { throw "No retroarch.exe in $url" }
    New-Item -ItemType Directory -Force -Path $RaHome | Out-Null
    Copy-Item -Path (Join-Path $src.FullName '*') -Destination $RaHome -Recurse -Force
    if ($remote) { Set-Content -LiteralPath $RaMark -Value $remote }
  } catch {
    if (-not $update) { throw "RetroArch is not installed and the libretro buildbot's could not be set up ($($_.Exception.Message)); install RetroArch." }
    Write-Host "RetroArch update skipped: $($_.Exception.Message)"
  } finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
}
$raExe = Join-Path $RaHome 'retroarch.exe'
if ($RetroArch -and (Test-Path -LiteralPath $RaMark) -and
          [string]::Equals([IO.Path]::GetFullPath($RetroArch), [IO.Path]::GetFullPath($raExe), [StringComparison]::OrdinalIgnoreCase)) {
  $chk = Join-Path $env:TEMP 'gameflix-retroarch-check'
  if (-not (Test-Path -LiteralPath $chk) -or (Get-Item -LiteralPath $chk).LastWriteTime -lt (Get-Date).AddDays(-1)) {
    Set-Content -LiteralPath $chk -Value '' -ErrorAction SilentlyContinue
    Install-RetroArchNightly $true
  }
}
$CoresDir = if ($env:GAMEFLIX_CORES) { $env:GAMEFLIX_CORES }
            elseif ($RetroArch)      { Join-Path (Split-Path -Parent $RetroArch) 'cores' }
            else                     { Join-Path $env:APPDATA 'RetroArch\cores' }

# Resolve the core .dll for a libretro core: fetch it from the libretro buildbot if missing
function Resolve-LibretroCore([string]$name) {
  # none installed: the buildbot's nightly (only for a libretro core, so a standalone emulator's game does not fetch it)
  if (-not $RetroArch -and -not $env:GAMEFLIX_RETROARCH) {
    Install-RetroArchNightly $false
    if (Test-Path -LiteralPath $raExe) {
      $script:RetroArch = $raExe
      if (-not $env:GAMEFLIX_CORES) { $script:CoresDir = Join-Path $RaHome 'cores' }
    }
  }
  if (-not $RetroArch) { throw "retroarch.exe not found. Install RetroArch, add it to PATH, or set the GAMEFLIX_RETROARCH environment variable." }
  $dll = Join-Path $CoresDir "$name.dll"
  # Cores the buildbot did not build come from the releases of their forks.
  $barch = if ($env:PROCESSOR_ARCHITECTURE -eq 'x86') { 'x86' } else { 'x86_64' }
  $bbzip = "https://buildbot.libretro.com/nightly/windows/$barch/latest/$name.dll.zip"
  $onBuildbot = {
    try { Invoke-WebRequest -UseBasicParsing -Method Head -Uri $bbzip -TimeoutSec 30 | Out-Null; $true } catch { $false }
  }
  $rel = switch ($name) { 'flashem_libretro' { 'https://github.com/WizzardSK/flashem-libretro/releases/latest/download' } 'eka2l1_libretro' { 'https://github.com/WizzardSK/eka2l1-libretro/releases/latest/download' } 'csp_libretro' { 'https://github.com/WizzardSK/csp-libretro/releases/latest/download' } 'gsplus_libretro' { 'https://github.com/WizzardSK/gsplus-libretro/releases/download/libretro-latest' } 'livadix_libretro' { 'https://github.com/WizzardSK/livadix-libretro/releases/download/libretro-latest' } 'portux_libretro' { 'https://github.com/WizzardSK/portux-libretro/releases/download/libretro-latest' } 'oricutron_libretro' { 'https://github.com/WizzardSK/oricutron-libretro/releases/download/libretro-latest' } 'dosbox_libretro' { 'https://github.com/WizzardSK/dosboxx-libretro/releases/latest/download' } default { $null } }
  if (Test-Path $dll) {
    # A fork's core is not in RetroArch's Online Updater, so nothing else would replace it
    if ($rel) {
      $stamp = Join-Path $env:TEMP "gameflix-corecheck-$name"
      if (-not (Test-Path $stamp) -or (Get-Item $stamp).LastWriteTime -lt (Get-Date).AddDays(-1)) {
        Set-Content -LiteralPath $stamp -Value '' -ErrorAction SilentlyContinue
        $tmp = "$dll.new"
        try {
          $since = (Get-Item $dll).LastWriteTimeUtc.ToString('r')
          if (& $onBuildbot) {
            # The buildbot's build, when it is newer than the copy here (a fork's copy is replaced by it the first time)
            $zip = Join-Path $env:TEMP "$name.dll.zip"
            $unz = Join-Path $env:TEMP "gameflix-core-$name"
            try {
              Invoke-WebRequest -UseBasicParsing -Uri $bbzip -OutFile $zip -TimeoutSec 600 -Headers @{ 'If-Modified-Since' = $since }
              Expand-Archive -LiteralPath $zip -DestinationPath $unz -Force
              Move-Item -LiteralPath (Join-Path $unz "$name.dll") -Destination $dll -Force
              Write-Host "Updated core $name from the libretro buildbot"
            } catch { } finally {
              Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
              Remove-Item -LiteralPath $unz -Recurse -Force -ErrorAction SilentlyContinue
            }
            return $dll
          }
          Invoke-WebRequest -UseBasicParsing -Uri "$rel/${name}_windows-x86_64.dll" -OutFile $tmp -TimeoutSec 600 -Headers @{ 'If-Modified-Since' = $since }
          if ((Test-Path $tmp) -and (Get-Item $tmp).Length -gt 0) {
            Move-Item -LiteralPath $tmp -Destination $dll -Force
            Invoke-WebRequest -UseBasicParsing -Uri "$rel/$name.info" -OutFile (Join-Path $CoresDir "$name.info") -TimeoutSec 60 -ErrorAction SilentlyContinue
            Write-Host "Updated core $name from $rel"
          }
        } catch { } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
      }
    }
    return $dll
  }
  if ($rel -and -not (& $onBuildbot)) {
    Write-Host "Fetching core $name from $rel ..."
    try {
      New-Item -ItemType Directory -Force -Path $CoresDir | Out-Null
      Invoke-WebRequest -UseBasicParsing -Uri "$rel/${name}_windows-x86_64.dll" -OutFile $dll -TimeoutSec 600
      Invoke-WebRequest -UseBasicParsing -Uri "$rel/$name.info" -OutFile (Join-Path $CoresDir "$name.info") -TimeoutSec 60 -ErrorAction SilentlyContinue
    } catch { Write-Host "Download failed: $_"; Remove-Item -LiteralPath $dll -Force -ErrorAction SilentlyContinue }
    if (Test-Path $dll) { return $dll }
    throw "Core '$name' could not be fetched from $rel."
  }
  Write-Host "Fetching core $name ($barch) from the libretro buildbot ..."
  $zip = Join-Path $env:TEMP "$name.dll.zip"
  try {
    New-Item -ItemType Directory -Force -Path $CoresDir | Out-Null
    Invoke-WebRequest -UseBasicParsing -Uri $bbzip -OutFile $zip -TimeoutSec 600
    Expand-Archive -LiteralPath $zip -DestinationPath $CoresDir -Force
  } catch {
    Write-Host "Buildbot download failed: $_"
  } finally {
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
  }
  if (Test-Path $dll) { return $dll }
  $stem = $name -replace '_libretro$', ''
  $alt = Get-ChildItem -Path $CoresDir -Filter "$stem*_libretro.dll" -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($alt) { Write-Host "Core $name unavailable; using $($alt.BaseName) instead"; return $alt.FullName }
  throw "Core '$name' is not installed and the buildbot download failed; in RetroArch open Online Updater > Core Downloader and install '$name', or set GAMEFLIX_CORES to your cores folder."
}

# RetroArch's system directory: where the mame_libretro core keeps its support data (mame\hash, mame\bios, mame\roms).
function Get-RetroArchSystemDir {
  $raDir = if ($RetroArch) { Split-Path -Parent $RetroArch } else { $null }
  foreach ($cfg in @((J $raDir 'retroarch.cfg'), (J $env:APPDATA 'RetroArch\retroarch.cfg'))) {
    if (-not $cfg -or -not (Test-Path -LiteralPath $cfg)) { continue }
    $m = Select-String -LiteralPath $cfg -Pattern '^\s*system_directory\s*=\s*"?([^"]*?)"?\s*$' | Select-Object -First 1
    if (-not $m) { continue }
    $v = $m.Matches[0].Groups[1].Value
    if (-not $v -or $v -eq 'default') { continue }
    if ($v -match '^:[\\/]?(.*)$' -and $raDir) { $v = Join-Path $raDir $Matches[1] }
    if (Test-Path -LiteralPath $v) { return $v }
  }
  foreach ($d in @((J $raDir 'system'), (J $env:APPDATA 'RetroArch\system'))) {
    if ($d -and (Test-Path -LiteralPath $d)) { return $d }
  }
  return (J $raDir 'system')
}

# VTech V.Flash (flashem_libretro): a boot ROM in system\flashem, 70004.bin (German) or vflash_us.bin (US)
function Install-NGageFirmware {
  $dir = Join-Path (Get-RetroArchSystemDir) 'eka2l1'
  if (Test-Path (Join-Path $dir 'devices.yml')) { return }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  Write-Host "Fetching the N-Gage QD firmware ..."
  $tmp = Join-Path $env:TEMP ('gameflix-ngage-' + [guid]::NewGuid())
  try {
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $zip = Join-Path $tmp 'fw.zip'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://archive.org/download/n-gage-rom-eka-2-l-1-windows-x-86-64/N-GageROM%20%2B%20EKA2L1-Windows-x86_64.zip' -OutFile $zip -TimeoutSec 900
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    Copy-Item -Recurse -Force (Join-Path $tmp 'N-GageROM\Data\drives'), (Join-Path $tmp 'N-GageROM\Data\roms') $dir
    Copy-Item -Force (Join-Path $tmp 'N-GageROM\devices.yml') (Join-Path $dir 'devices.yml')
  } catch { Write-Host "Could not fetch the N-Gage firmware - install a device into $dir yourself" }
  finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}

# Nokia Symbian^3 (eka2l1_libretro): the Nokia C7-00's firmware (ROM + RPKG, from the EKA2L1 ROM collection on archive.org) into system\eka2l1\firmware.
function Install-SymbianFirmware {
  $fw = Join-Path (Join-Path (Get-RetroArchSystemDir) 'eka2l1') 'firmware'
  $dir = Join-Path $fw 'C7-00'
  if ((Test-Path (Join-Path $dir 'C7.rom')) -and (Test-Path (Join-Path $dir 'C7.RPKG'))) { return }
  $list = Join-Path $fw 'installed.txt'
  if ((Test-Path $list) -and (Select-String -Path $list -Pattern '^C7\.rom ' -Quiet)) { return }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  Write-Host "Fetching the Nokia C7-00 firmware (116 MB) ..."
  $tmp = Join-Path $env:TEMP ('gameflix-c7-' + [guid]::NewGuid())
  try {
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $arc = Join-Path $tmp 'c7.7z'
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 1800 -OutFile $arc -Uri 'https://archive.org/download/images-1_202601/Symbian%20OS%20rom.zip/Symbian%20OS%20rom%20dump%20%28for%20eka2l1%20emulator%29%2FSymbian%5E3%20Anna%20Belle%2FC7-00%20%28Symbian%5E3%29.7z'
    $sz = Get-SevenZip
    if (-not $sz) { throw 'no 7-Zip' }
    & $sz.Source e -y -bd "-o$dir" $arc 'C7-00 (Symbian^3)\C7.rom' 'C7-00 (Symbian^3)\C7.RPKG' | Out-Null
    if (-not (Test-Path (Join-Path $dir 'C7.RPKG'))) { throw 'not unpacked' }
  } catch {
    Remove-Item -Force (Join-Path $dir 'C7.rom'), (Join-Path $dir 'C7.RPKG') -ErrorAction SilentlyContinue
    Write-Host "Could not fetch the Nokia C7-00 firmware - put C7.rom and C7.RPKG into $dir yourself"
  }
  finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}

# Oricutron (oricutron_libretro <machine>): the machine's ROMs from its MAME set into system\oricutron\roms, and the machine in the content's own options file (as the bash launcher)
function Set-OricGame([string]$machine, [string]$rom) {
  $set = switch ($machine) { 'telestrat' { 'telstrat' } 'pravetz' { 'prav8d' } 'oric1' { 'oric1' } default { 'orica' } }
  $names = switch ($machine) { 'telestrat' { @('telmon24.rom', 'teleass.rom', 'hyperbas.rom') } 'pravetz' { @('pravetzt.rom') } 'oric1' { @('basic10.rom') } default { @('basic11b.rom') } }
  $dir = Join-Path (Get-RetroArchSystemDir) 'oricutron\roms'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  if ($names | Where-Object { -not (Test-Path (Join-Path $dir $_)) }) {
    Write-Host "Fetching the $machine ROMs ..."
    $zipPath = Join-Path $env:TEMP ('gameflix-oric-' + [guid]::NewGuid() + '.zip')
    try {
      Add-Type -AssemblyName System.IO.Compression.FileSystem
      Invoke-WebRequest -UseBasicParsing -Uri (Get-MameSysUrl $set) -OutFile $zipPath -TimeoutSec 300
      $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
      try { foreach ($n in $names) { [IO.Compression.ZipFileExtensions]::ExtractToFile(($zip.Entries | Where-Object { $_.Name -eq $n } | Select-Object -First 1), (Join-Path $dir $n), $true) } }
      finally { $zip.Dispose() }
    } catch { Write-Host "Could not fetch the $machine ROMs - put them in $dir yourself" }
    finally { Remove-Item -Force $zipPath -ErrorAction SilentlyContinue }
  }
  $optDir = Join-Path (Split-Path -Parent (Get-RetroArchSystemDir)) 'config\Oricutron'
  $opt = Join-Path $optDir ([IO.Path]::GetFileNameWithoutExtension($rom) + '.opt')
  if (-not (Test-Path -LiteralPath $opt)) {
    New-Item -ItemType Directory -Force -Path $optDir | Out-Null
    $lines = @("oricutron_machine = `"$machine`"")
    if ((Split-Path -Leaf $rom) -like 'Cross Chase *') { $lines += 'oricutron_dpad = "ijkl"' }
    Set-Content -LiteralPath $opt -Value $lines
  }
}

# Common Source Code Project (csp_libretro <machine>)
function Install-CspRoms([string]$machine) {
  # "member>NAME" pairs split by '|'; "NAME@2048" keeps the second 2 KB (Pasopia 7's font is the upper half of its 4 KB chip); a member may end in *
  $pairs = switch ($machine) {
    'pasopia'  { 'tbasic.rom>TBASIC.ROM|5t_2716.ic79>FONT.ROM' }
    'pasopia7' { 'basic.rom>BASIC.ROM|bios.rom>BIOS.ROM|2732.ic146>FONT.ROM@2048' }
    'multi8'   { 'basic.rom>BASIC.ROM|font.rom>FONT.ROM|kanji.rom>KANJI.ROM' }
    'pc8201'   { '3256a41-3b1*>IPL.ROM' }
    'mz80b'    { 'ipl.rom>IPL.ROM|mzfont.rom>FONT.ROM' }
    'fp1100'   { 'basic.rom>BASIC.ROM|sub1.rom>SUB1.ROM|sub2.rom>SUB2.ROM|sub3.rom>SUB3.ROM' }
    'familybasic' { '' }
    default { return }
  }
  $dir = Join-Path (Get-RetroArchSystemDir) "csp\$machine"
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $tmp = Join-Path $env:TEMP ('gameflix-csp-' + [guid]::NewGuid())
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if ($machine -eq 'familybasic') {
      if (Test-Path (Join-Path $dir 'BASIC_V3.NES')) { return }
      Write-Host "Fetching Family BASIC V3 ..."
      $zipPath = Join-Path $tmp 'f.zip'
      if (-not (Get-IaFile 'https://archive.org/download/ni-roms/roms/Nintendo%20-%20Nintendo%20Entertainment%20System%20%28Headered%29.zip/Family%20BASIC%20V3%20%28Japan%29.zip' $zipPath)) { throw 'download' }
      $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
      try {
        $ent = $zip.Entries | Where-Object { $_.Name -like '*.nes' } | Select-Object -First 1
        [IO.Compression.ZipFileExtensions]::ExtractToFile($ent, (Join-Path $dir 'BASIC_V3.NES'), $true)
        Copy-Item -Force (Join-Path $dir 'BASIC_V3.NES') (Join-Path $dir 'BASIC.NES')
      } finally { $zip.Dispose() }
      return
    }
    $list = $pairs -split '\|'
    $missing = $list | Where-Object { -not (Test-Path (Join-Path $dir (($_ -split '>')[1] -replace '@.*$', ''))) }
    if (-not $missing) { return }
    Write-Host "Fetching the $machine ROMs ..."
    $zipPath = Join-Path $tmp 'r.zip'
    Invoke-WebRequest -UseBasicParsing -Uri (Get-MameSysUrl $machine) -OutFile $zipPath -TimeoutSec 300
    $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
      foreach ($pair in $list) {
        $member, $name = $pair -split '>'
        $skip = 0
        if ($name -match '^(.*)@(\d+)$') { $name = $Matches[1]; $skip = [int]$Matches[2] }
        $ent = $zip.Entries | Where-Object { $_.FullName -like $member } | Select-Object -First 1
        $ms = New-Object IO.MemoryStream
        $st = $ent.Open(); try { $st.CopyTo($ms) } finally { $st.Dispose() }
        $bytes = $ms.ToArray()
        if ($skip) { $bytes = $bytes[$skip..($skip + $skip - 1)] }
        [IO.File]::WriteAllBytes((Join-Path $dir $name), [byte[]]$bytes)
      }
    } finally { $zip.Dispose() }
  } catch { Write-Host "Could not fetch the $machine ROMs - put them in $dir yourself" }
  finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}

# Returns the content to start: Family BASIC gets a copy of its tape.
function Set-CspGame([string]$machine, [string]$rom) {
  $extra = @(); $type = @()
  switch ($machine) {
    'pasopia'  { $maker = 'TOSHIBA'; $label = 'TOSHIBA PASOPIA'
                 # T-BASIC asks how many files first; RUN typed while CLOAD reads the tape waits in the keyboard buffer
                 $type = @('@700', '0', '@1000', 'CLOAD', '@1300', 'RUN') }
    'pasopia7' { $maker = 'TOSHIBA'; $label = 'TOSHIBA PASOPIA 7'
                 $type = @('@1000', '0', '@1300', '0', '@1600', 'CLOAD', '!wait', 'RUN') }
    'multi8'   { $maker = 'MITSUBISHI'; $label = 'MITSUBISHI Electric MULTI 8'
                 # CLOAD wants the name a .cas holds after its ten sync bytes
                 $fname = ''
                 $b = if ($rom -match '\.cas$') { [IO.File]::ReadAllBytes($rom) } else { $null }
                 if ($b -and $b[0] -eq 0xd3 -and $b[1] -eq 0xd3) {
                   $fname = ((-join ($b[10..15] | ForEach-Object { [char]$_ })) -replace '[^A-Za-z0-9 ]', '').ToLower()
                 }
                 $type = @('@300', "CLOAD`"$fname`"", '!wait', 'RUN') }
    'pc8201'   { $maker = 'NEC'; $label = 'NEC PC-8201'
                 $type = @('@300', '', '@500', 'RUN"CAS:"') }   # the menu's first entry is BASIC
    'mz80b'    { $maker = 'SHARP'; $label = 'SHARP MZ-80B' }   # the IPL loads the tape
    'fp1100'   { $maker = 'CASIO'; $label = 'CASIO FP-1100'
                 $type = @('@300', 'RUN"CAS0:"') }
    'familybasic' {
      $maker = 'Nintendo'; $label = 'Nintendo Family BASIC'
      $extra = @('csp_familybasic_boot_mode = "BASIC V3"')
      # The TOSEC tapes (8-bit WAVs) have the opposite polarity to the one the Famicom keyboard reads
      $cspRom = [IO.Path]::ChangeExtension($rom, '.csp.wav')
      if (-not (Test-Path -LiteralPath $cspRom)) {
        $bytes = [IO.File]::ReadAllBytes($rom)
        if ([BitConverter]::ToUInt16($bytes, 34) -eq 8) { for ($i = 44; $i -lt $bytes.Length; $i++) { $bytes[$i] = 255 - $bytes[$i] } }
        [IO.File]::WriteAllBytes($cspRom, $bytes)
      }
      $rom = $cspRom
      # no motor control: LOAD, then Play, then RUN once the tape has played
      $type = @('@40', 'LOAD', '@60', '!play', '!wait', 'RUN')
    }
    default { return $rom }
  }
  if ($rom -notmatch '\.(wav|cas|cmt|mzt)$') { $type = @() }   # disks start by themselves
  $optDir = Join-Path (Split-Path -Parent (Get-RetroArchSystemDir)) 'config\Common Source Code Project'
  New-Item -ItemType Directory -Force -Path $optDir | Out-Null
  $opt = Join-Path $optDir ([IO.Path]::GetFileNameWithoutExtension($rom) + '.opt')
  Set-Content -LiteralPath $opt -Encoding ASCII -Value (@("csp_maker = `"$maker`"", "csp_machine_$($maker.ToLower()) = `"$label`"") + $extra)
  Remove-Item -LiteralPath "$rom.autotype" -Force -ErrorAction SilentlyContinue
  if ($type.Count) { Set-Content -LiteralPath "$rom.autotype" -Encoding ASCII -Value $type }
  return $rom
}

# GP2X, Wiz, Caanoo and OpenPandora (portux_libretro)
function Install-GphFirmware([string]$local) {
  $old = Join-Path (Get-RetroArchSystemDir) 'magiceyes'; $new = Join-Path (Get-RetroArchSystemDir) 'portux'   # the core's former name
  if ((Test-Path -LiteralPath $old) -and -not (Test-Path -LiteralPath $new)) { Move-Item -LiteralPath $old -Destination $new }
  $cfg = Join-Path (Split-Path -Parent (Get-RetroArchSystemDir)) 'config'; $oldCfg = Join-Path $cfg 'magiceyes'; $newCfg = Join-Path $cfg 'Portux'
  if ((Test-Path -LiteralPath $oldCfg) -and -not (Test-Path -LiteralPath $newCfg)) {
    Move-Item -LiteralPath $oldCfg -Destination $newCfg
    Get-ChildItem -LiteralPath $newCfg -Filter *.opt | ForEach-Object { (Get-Content -LiteralPath $_.FullName) -replace '^magiceyes_', 'portux_' | Set-Content -LiteralPath $_.FullName }
  }
  $base = Join-Path (Get-RetroArchSystemDir) 'portux'
  $dir = Join-Path $base 'firmware'
  $url = $null; $eabiFile = 'rootfs-eabi\lib\ld-linux.so.3'
  if ($local -match '\\pandora\\') { $name = 'OpenPandora SuperZaxxon 1.76'; $f = 'SuperZaxxon176.zip'; $have = Join-Path $dir 'fw\pandora\usr\lib'; $url = "https://archive.org/download/openpandora-superzaxxon-firmware/$f"; $eabi = $true; $eabiFile = 'rootfs-eabi\pandora\libSDL-1.2.so.0' }
  elseif ($local -match '\\webos\\') { $name = 'webOS 3.0.5 (HP TouchPad Doctor)'; $f = 'webosdoctorp305hstnhwifi.jar'; $have = Join-Path $dir 'fw\webos\lib\ld-linux.so.3'; $url = "https://archive.org/download/webOSDoctors/$f"; $eabi = $true; $eabiFile = 'rootfs-eabi\pandora\libpdl.so' }
  elseif ($local -match '\\wiz\\') { $name = 'Wiz 1.1.0'; $f = 'Wiz_1.1.0_090617.zip'; $have = Join-Path $dir 'fw\wiz\lib'; $path = "wiz%2Fuploads%2FHome%2FWIZ%20-%20Firmwares%2F$f"; $eabi = $true }
  elseif ($local -match '\\gcw0\\') { $name = 'GCW Zero (OpenDingux rescue CD)'; $f = 'opendingux-rescue-cd-v0.3.iso'; $have = Join-Path $dir 'fw\gcw0\lib\ld-uClibc.so.0'; $url = "https://archive.org/download/opendingux-rescue-cd-v0.3/$f"; $eabi = $false }
  elseif ($local -match '\\retrofw\\') { $name = 'RetroFW 2.3'; $f = 'retrofw-2.3-rootfs.squashfs'; $have = Join-Path $dir 'fw\retrofw\lib\ld-uClibc.so.0'; $url = 'https://github.com/retrofw/retrofw.github.io/releases/download/v2.3/rootfs.squashfs'; $eabi = $false }
  elseif ($local -match '\\rs90\\') { $name = 'OpenDingux 2022 (RS-90)'; $f = 'rs90-update-2022-09-21.opk'; $have = Join-Path $dir 'fw\rs90\run\udev\data\c13:64'; $url = "https://github.com/OpenDingux/buildroot/releases/download/od-2022.09.22/$f"; $eabi = $false }
  elseif ($local -match '\\funkey\\') { $name = 'FunKey-OS 2.3.0 SDK'; $f = 'FunKey-sdk-2.3.0.tar.gz'; $have = Join-Path $dir 'fw\funkey\lib\ld-musl-armhf.so.1'; $url = "https://github.com/FunKey-Project/FunKey-OS/releases/download/FunKey-OS-2.3.0/$f"; $eabi = $false }
  elseif ($local -match '\\miyoo\\') { $name = 'MiyooCFW'; $f = 'miyoocfw-rootfs.tar.xz'; $have = Join-Path $dir 'fw\miyoo\lib\ld-uClibc.so.0'; $url = 'https://raw.githubusercontent.com/MiyooCFW/sdcard/fb3b56c071e432e99381b9369e7c35d264bc4390/rootfs.tar.xz'; $eabi = $false }
  elseif ($local -match '\\dingoo\\') { $name = 'Dingux'; $f = 'Dingux Filesystem and GMENU2X setup pack.zip'; $have = Join-Path $dir 'fw\dingux\lib\ld-uClibc.so.0'; $path = 'dingoo%2Fuploads%2FHome%2FDingoo%20-%20Applications%2FSystem%20Apps%2FDingux%20Filesystem%20and%20GMENU2X%20setup%20pack.zip'; $eabi = $false }
  elseif ($local -match '\\caanoo\\') { $name = 'Caanoo 1.6.1'; $f = 'v1.6.1_rev167_caanoo.zip'; $have = Join-Path $dir 'fw\caanoo\lib'; $path = "caanoo%2Fuploads%2FHome%2FCaanoo%20-%20Firmwares%2F$f"; $eabi = $true }
  else { $name = 'GP2X F100 4.0.0'; $f = 'F100_4.0.0_080307.zip'; $have = Join-Path $base 'rootfs\lib\ld-linux.so.2'; $path = "gp2x%2Fuploads%2FHome%2Fgp2x%20-%20Firmwares%2F$f"; $eabi = $false }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  # LeapFrog Didj: the system packages of its 1.32 update, which the core installs into fw\didj
  if ($local -match '\\didj\\') {
    $name = 'LeapFrog Didj'; $eabi = $true; $eabiFile = 'rootfs-eabi\didj\libopengles_lite.so'
    if (-not (Test-Path (Join-Path $dir 'fw\didj\Didj\Base\bin\RealAppManager'))) { foreach ($p in '0003-000001','0004-000001','0005-000003','0006-000005','0007-000006','0008-000007','0009-000008','000A-000001','000B-000004','000C-000002') {
      $f = "DIDJ-0x000E$p.lfp"; $zip = Join-Path $dir $f
      if (Test-Path $zip) { continue }
      Write-Host "Fetching the Didj firmware ($f) ..."
      try { Invoke-WebRequest -UseBasicParsing -Uri "https://archive.org/download/didjfirmware132/$f" -OutFile "$zip.part" -TimeoutSec 600; Move-Item -Force "$zip.part" $zip }
      catch { Remove-Item -Force "$zip.part" -ErrorAction SilentlyContinue; Write-Host "Could not fetch $f - Didj games need it in $dir" }
    } }
  }
  # Leapster Explorer: Firmware Base.lfp and the two language packs, which the core installs into fw\lexplorer
  if ($local -match '\\lexplorer\\') {
    $name = 'Leapster Explorer'; $eabi = $true; $eabiFile = 'rootfs-eabi\didj\libopengles_lite.so'
    if (-not (Test-Path (Join-Path $dir 'fw\lexplorer\LF\Bulk\LanguagePack_en\meta.inf'))) { foreach ($f in 'Firmware Base.lfp','Language Pack.lf2','Language Pack EN.lf2') {
      $zip = Join-Path $dir $f
      if (Test-Path $zip) { continue }
      Write-Host "Fetching the Leapster Explorer firmware ($f) ..."
      try { Invoke-WebRequest -UseBasicParsing -Uri ("https://archive.org/download/didj-leapsterexplorer-leappadexplorer/EnglishLeapsterExplorer/" + $f.Replace(' ', '%20')) -OutFile "$zip.part" -TimeoutSec 900; Move-Item -Force "$zip.part" $zip }
      catch { Remove-Item -Force "$zip.part" -ErrorAction SilentlyContinue; Write-Host "Could not fetch $f - Leapster Explorer games need it in $dir" }
    } }
  }
  # LeapPad Explorer: FW Base.lfp, the two language packs, the keyboard widget and the video titles' movie player into firmware\lpad, which the core installs into fw\lpad
  if ($local -match '\\lpad\\') {
    $name = 'LeapPad Explorer'; $eabi = $true; $eabiFile = 'rootfs-eabi\didj\libopengles_lite.so'
    $lp = Join-Path $dir 'lpad'; New-Item -ItemType Directory -Force -Path $lp | Out-Null
    $lpFiles = @(); if (-not (Test-Path (Join-Path $dir 'fw\lpad\LF\Bulk\LanguagePack_en\meta.inf'))) { $lpFiles = @('FW Base.lfp','Language Pack.lf2','Language Pack EN.lf2','Keyboard Widget.lf2') }
    if (-not (Test-Path (Join-Path $dir 'fw\lpad\LF\Bulk\ProgramFiles\XMV\meta.inf'))) { $lpFiles += 'Video Player (XMV).lf2' }
    if ($lpFiles.Count) { foreach ($f in $lpFiles) {
      $zip = Join-Path $lp $f
      if (Test-Path $zip) { continue }
      Write-Host "Fetching the LeapPad Explorer firmware ($f) ..."
      try { Invoke-WebRequest -UseBasicParsing -Uri ("https://archive.org/download/didj-leapsterexplorer-leappadexplorer/EnglishLeapPad1Explorer/" + $f.Replace(' ', '%20')) -OutFile "$zip.part" -TimeoutSec 900; Move-Item -Force "$zip.part" $zip }
      catch { Remove-Item -Force "$zip.part" -ErrorAction SilentlyContinue; Write-Host "Could not fetch $f - LeapPad Explorer games need it in $lp" }
    } }
  }
  # LeapPad2: its Firmware Base (PAD2-0x00220004-001000.lfp) into firmware\lpad2, which the core installs into fw\lpad2; the critical folders no dumped set has the core makes itself
  if ($local -match '\\lpad2\\') {
    $name = 'LeapPad2'; $eabi = $true; $eabiFile = 'rootfs-eabi\didj\libopengles_lite.so'
    $lp = Join-Path $dir 'lpad2'; New-Item -ItemType Directory -Force -Path $lp | Out-Null
    $f = 'PAD2-0x00220004-001000.lfp'; $zip = Join-Path $lp $f
    if (-not (Test-Path (Join-Path $dir 'fw\lpad2\LF\Base\bin\AppManager')) -and -not (Test-Path $zip)) {
      Write-Host "Fetching the LeapPad2 firmware ($f) ..."
      try { Invoke-WebRequest -UseBasicParsing -Uri "https://archive.org/download/LF-Firmware-Collection/$f" -OutFile "$zip.part" -TimeoutSec 900; Move-Item -Force "$zip.part" $zip }
      catch { Remove-Item -Force "$zip.part" -ErrorAction SilentlyContinue; Write-Host "Could not fetch $f - LeapPad2 games need it in $lp" }
    }
  }
  $zip = Join-Path $dir $f
  if ($local -notmatch '\\didj\\' -and $local -notmatch '\\lexplorer\\' -and $local -notmatch '\\lpad\\' -and $local -notmatch '\\lpad2\\' -and -not (Test-Path $have) -and -not (Test-Path $zip)) {
    Write-Host "Fetching the $name firmware ..."
    try {
      if (-not $url) { $url = "https://archive.org/download/openhandhelds032019/openhandhelds.zip/openhandhelds%2Fdl.openhandhelds.org%2F$path" }
      Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile "$zip.part" -TimeoutSec 1800
      Move-Item -Force "$zip.part" $zip
    } catch {
      Remove-Item -Force "$zip.part" -ErrorAction SilentlyContinue
      Write-Host "Could not fetch the $name firmware - dynamically linked games need $zip"
    }
  }
  # GP2X games started by a script on a runtime from the SD card (Python, JamVM, Fenix): its zip into firmware\, the core unpacks it into fw\gp2x-sd
  if ($local -match '\\gp2x\\' -and (Test-Path -LiteralPath $local)) {
    $g = ''
    try {
      Add-Type -AssemblyName System.IO.Compression.FileSystem
      $za = [IO.Compression.ZipFile]::OpenRead($local)
      foreach ($e in $za.Entries) { if ($e.Name -match '\.gpe$') { $r = New-Object IO.StreamReader($e.Open()); $g += $r.ReadToEnd(); $r.Close() } }
      $za.Dispose()
    } catch { }
    $rts = @()
    if ($g -match 'python' -and -not (Test-Path (Join-Path $dir 'fw\gp2x-sd\python\python'))) { $rts += 'python-gp2x-2.2.4.zip' }
    if ($g -match 'jamvm' -and -not (Test-Path (Join-Path $dir 'fw\gp2x-sd\jamvm\bin\jamvm'))) { $rts += 'java-GP2X-Runtime-1.0b2.0.zip' }
    if ($g -match 'fxi' -and -not (Test-Path (Join-Path $dir 'fw\gp2x-sd\fenix\runtime\fxi'))) { $rts += 'fenixb6.zip' }
    foreach ($p in $rts) {
      $zp = Join-Path $dir $p
      if ((Test-Path -LiteralPath $zp) -and (Get-Item -LiteralPath $zp).Length -gt 0) { continue }
      Write-Host "Fetching the GP2X runtime $p ..."
      try {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        Invoke-WebRequest -UseBasicParsing -Uri ("https://archive.org/download/openhandhelds032019/openhandhelds.zip/openhandhelds%2Fdl.openhandhelds.org%2Fgp2x%2Fuploads%2FHome%2Fgp2x%20-%20Development%2FUtilities%2F" + $p) -OutFile "$zp.part" -TimeoutSec 900
        Move-Item -Force "$zp.part" $zp
      } catch { Remove-Item -Force "$zp.part" -ErrorAction SilentlyContinue; Write-Host "Could not fetch $p - the game needs it in $dir" }
    }
  }
  if ($eabi -and -not (Test-Path (Join-Path $base $eabiFile))) {
    Write-Host "Fetching the EABI runtime for $name games ..."
    $tmp = Join-Path $env:TEMP ('gameflix-eabi-' + [guid]::NewGuid() + '.zip')
    try {
      Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/WizzardSK/portux-libretro/releases/download/libretro-latest/portux_rootfs-eabi.zip' -OutFile $tmp -TimeoutSec 600
      Expand-Archive -LiteralPath $tmp -DestinationPath $base -Force
    } catch { Write-Host "Could not fetch the EABI runtime - $name games need $base\rootfs-eabi" }
    finally { Remove-Item -Force $tmp -ErrorAction SilentlyContinue }
  }
  # webOS: the Palm Pre device and the screen rotation per app (webos_opts.tsv, as the bash launcher)
  if ($local -match '\\webos\\') {
    $lst = Join-Path $CacheDir 'webos_opts.tsv'
    if (-not (Test-Path -LiteralPath $lst) -or ((Get-Item -LiteralPath $lst).LastWriteTime -lt (Get-Date).AddDays(-7))) {
      try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -OutFile $lst -Uri 'https://wizzardsk.github.io/webos_opts.tsv' } catch { }
    }
    $optDir = Join-Path (Split-Path -Parent (Get-RetroArchSystemDir)) 'config\Portux'
    $opt = Join-Path $optDir ([IO.Path]::GetFileNameWithoutExtension($local) + '.opt')
    $leaf = Split-Path -Leaf $local
    $row = if (Test-Path -LiteralPath $lst) { Get-Content -LiteralPath $lst | Where-Object { ($_ -split "`t")[0] -eq $leaf } | Select-Object -First 1 }
    if ($row -and -not (Test-Path -LiteralPath $opt)) {
      New-Item -ItemType Directory -Force -Path $optDir | Out-Null
      Set-Content -LiteralPath $opt -Value ((($row -split "`t", 2)[1]) -split '\|')
    }
  }
}

# Bandai Pippin (livadix_libretro): the console's ROMs in system\livadix, as gameflix_pippin_rom in retroarch.end
function Install-PippinRom {
  $dir = Join-Path (Get-RetroArchSystemDir) 'livadix'
  if ((Test-Path (Join-Path $dir 'pippin-dev.rom')) -and ((Test-Path (Join-Path $dir 'pippin.rom')) -or (Test-Path (Join-Path $dir '341s0254.u4')))) { return }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  Write-Host "Fetching the Pippin ROMs ..."
  $tmp = Join-Path $env:TEMP ('gameflix-pippin-' + [guid]::NewGuid())
  try {
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $zip = Join-Path $tmp 'r.zip'
    Invoke-WebRequest -UseBasicParsing -Uri (Get-MameSysUrl 'pippin') -OutFile $zip -TimeoutSec 300
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    Copy-Item -Force (Join-Path $tmp '341s025?.u?') $dir
    Copy-Item -Force (Get-ChildItem -LiteralPath $tmp -Filter '*gm flash*.rom' | Select-Object -First 1).FullName (Join-Path $dir 'pippin-dev.rom')
  } catch { Write-Host "Could not fetch the Pippin ROMs - put pippin.rom (Kinka 1.0) or pippin-dev.rom in $dir yourself" }
  finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}

# Macintosh CDs (livadix_libretro macintosh_auto), as gameflix_livadix_mac in retroarch.end
function Set-LivadixMac([string]$machine, [string]$rom) {
  $sys = Get-RetroArchSystemDir
  $dir = Join-Path $sys 'livadix'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $ok = $true
  $tmp = Join-Path $env:TEMP ('gameflix-mac-' + [guid]::NewGuid())
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  try {
    foreach ($m in @(@('ff7439ee.rom', 'macqd605', 'ff7439ee.bin', 'Quadra 605', $false), @('9feb69b3.rom', 'pmac6100', '9feb69b3.rom', 'Power Macintosh 6100', $true))) {
      $target = Join-Path $dir $m[0]
      if (Test-Path -LiteralPath $target) { continue }
      Write-Host "Fetching the $($m[3]) ROM ..."
      $zip = Join-Path $tmp 'r.zip'
      try {
        Invoke-WebRequest -UseBasicParsing -Uri (Get-MameSysUrl $m[1]) -OutFile $zip -TimeoutSec 300
        $x = Join-Path $tmp $m[1]
        Expand-Archive -LiteralPath $zip -DestinationPath $x -Force
        Copy-Item -Force (Get-ChildItem -LiteralPath $x -Recurse -Filter $m[2] | Select-Object -First 1).FullName $target
      } catch {
        Write-Host "Could not fetch the ROM - put $($m[0]) in $dir yourself"
        if ($m[4]) { $ok = $false }
      }
    }
    $g3 = Join-Path $dir '78f57389.rom'
    if (-not (Test-Path -LiteralPath $g3)) {
      Write-Host "Fetching the Power Macintosh G3 ROM ..."
      $f = Join-Path $tmp 'g3.rom'
      if ((Get-IaFile 'https://archive.org/download/macroms/Mac_ROMs.zip/Mac_ROMs%2FPowerPC%2FOld%20World%2FPower%20Macintosh%20G3%2F1997-11%20-%2078F57389%20-%20Power%20Mac%20G3%20%28v3%29.ROM' $f) -and (Get-Item -LiteralPath $f).Length -eq 4194304) { Move-Item -Force -LiteralPath $f $g3 }
    }
    $chd = Join-Path $dir 'macintosh.chd'
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'macintosh.img')) -and -not (Test-Path -LiteralPath $chd)) {
      Write-Host "Fetching the System 7.5.5 hard disk ..."
      if (Get-IaFile 'https://archive.org/download/mame-software-list-chds-2/mac_hdd/mac755/mac755.chd' "$chd.part") { Move-Item -Force -LiteralPath "$chd.part" $chd }
      else { Write-Host "Could not fetch the hard disk - put a raw image with a System as macintosh.img in $dir yourself"; $ok = $false }
    }
  } finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
  # the disc's own options: made from the core's with the automatic machine; one that names a machine already (the user's pick) keeps it
  $optDir = Join-Path (Split-Path -Parent $sys) 'config\Livadix'
  New-Item -ItemType Directory -Force -Path $optDir | Out-Null
  $opt = Join-Path $optDir ([IO.Path]::GetFileNameWithoutExtension($rom) + '.opt')
  if (Test-Path -LiteralPath $opt) { $lines = @(Get-Content -LiteralPath $opt) }
  else {
    $from = Join-Path $optDir 'Livadix.opt'
    $lines = @(if (Test-Path -LiteralPath $from) { Get-Content -LiteralPath $from | Where-Object { $_ -notmatch '^livadix_machine\s*=' } })
  }
  if (-not ($lines | Where-Object { $_ -match '^livadix_machine\s*=' })) { $lines += 'livadix_machine = "macintosh_auto"' }
  Set-Content -LiteralPath $opt -Encoding ASCII -Value $lines
  return $ok
}

# Fukutake StudyBox (mesen2_libretro): the cassette deck's BIOS as system\StudyBox.bin, out of No-Intro's StudyBox set (256 KB, no header).
function Install-StudyBoxBios {
  $dir = Get-RetroArchSystemDir
  $bin = Join-Path $dir 'StudyBox.bin'
  if (Test-Path $bin) { return }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('gf' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  try {
    Write-Host "Fetching the StudyBox BIOS ..."
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zipPath = Join-Path $tmp 'b.zip'
    if (-not (Get-IaFile 'https://archive.org/download/ni-roms/roms/Fukutake%20Publishing%20-%20StudyBox.zip/%5BBIOS%5D%20StudyBox%20%28Japan%29%20%28Unl%29.zip' $zipPath)) { throw 'download' }
    $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
      $ent = $zip.Entries | Where-Object { $_.Name -like '*.nes' } | Select-Object -First 1
      if (-not $ent -or $ent.Length -ne 262144) { throw 'not the BIOS' }
      [IO.Compression.ZipFileExtensions]::ExtractToFile($ent, $bin, $true)
    } finally { $zip.Dispose() }
  } catch {
    Remove-Item -Force $bin -ErrorAction SilentlyContinue
    Write-Host "Could not fetch the StudyBox BIOS - put StudyBox.bin in $dir yourself"
  } finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}

function Install-VFlashBios {
  $dir = Join-Path (Get-RetroArchSystemDir) 'flashem'
  if ((Test-Path (Join-Path $dir '70004.bin')) -or (Test-Path (Join-Path $dir 'vflash_us.bin'))) { return }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  Write-Host "Fetching the V.Flash boot ROM (US) ..."
  try {
    Invoke-WebRequest -UseBasicParsing -Uri 'https://archive.org/download/vtech-vflash-nor-dump/A29L160ATV%40TSOP48.BIN' -OutFile (Join-Path $dir 'vflash_us.bin') -TimeoutSec 300
  } catch { Write-Host "Could not fetch the boot ROM - put 70004.bin or vflash_us.bin in $dir yourself" }
}

# Download $url to $out, with the Internet Archive session when rclone has one.
function Get-IaFile([string]$url, [string]$out) {
  $auth = Get-IaAuth
  $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
  if ($curl) {
    $cargs = @('-sfL', '--location-trusted', '-o', $out, $url)
    if ($auth) { $cargs = @('-H', "Authorization: $auth") + $cargs }
    Invoke-GfCurl $curl.Source $cargs
    if ($LASTEXITCODE -eq 0) { return $true }
  } else {
    try {
      $headers = @{}; if ($auth) { $headers['Authorization'] = $auth }
      Invoke-WebRequest -UseBasicParsing -Uri $url -Headers $headers -OutFile $out
      return $true
    } catch { }
  }
  Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
  return $false
}

# PlayStation 3 (rpcs3_libretro): a Redump disc image is encrypted
function Install-Ps3Key([string]$image) {
  $sysDir = Get-RetroArchSystemDir
  if (-not $sysDir) { return }
  $name = [IO.Path]::GetFileNameWithoutExtension($image)
  $dir = Join-Path $sysDir 'rpcs3\data\redump'
  if ((Test-Path -LiteralPath (Join-Path $dir "$name.key")) -or (Test-Path -LiteralPath (Join-Path $dir "$name.dkey"))) { return }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $zip = [IO.Path]::GetTempFileName()
  Write-Host "Fetching the disc key of $name ..."
  $url = 'https://archive.org/download/sony-playstation-3-disc-keys-dkey-euler-collection/' + (Url-Enc "$name.zip")
  if (Get-IaFile $url $zip) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
      $entry = $archive.Entries | Where-Object { $_.Name -match '\.d?key$' } | Select-Object -First 1
      if ($entry) {
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $dir ($name + [IO.Path]::GetExtension($entry.Name))), $true)
      }
    } finally { $archive.Dispose() }
  } else {
    Write-Host "No disc key found for $name - the core needs it in $dir\$name.dkey"
  }
  Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
}

# mame_deps.tsv (made by scripts/gen_mame_deps.py)
function Get-MameDeps([string]$driver, [int]$col) {
  New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
  $deps = Join-Path $CacheDir 'mame_deps.tsv'
  if (-not (Test-Path -LiteralPath $deps) -or (Get-Item -LiteralPath $deps).LastWriteTime -lt (Get-Date).AddDays(-30)) {
    try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -OutFile $deps -Uri 'https://wizzardsk.github.io/mame_deps.tsv' } catch { }
  }
  if (Test-Path -LiteralPath $deps) {
    foreach ($line in Get-Content -LiteralPath $deps) {
      $f = $line -split "`t"
      if ($f[0] -eq $driver) { if ($f.Count -ge $col) { return @($f[$col - 1] -split ' ' | Where-Object { $_ }) } else { return @() } }
    }
  }
  if ($col -eq 2) { return @($driver) } else { return @() }
}

# Fetch the MAME system ROM sets a driver needs into $BiosDir; sets RetroArch's system dirs already hold are left alone.
$MameSysBase = 'https://archive.org/download/mame-roms-non-merged/MAME%20ROMs%20%28non-merged%29'
function Get-MameSysUrl([string]$set) {
  $set = $set -replace '\.zip$', ''
  New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
  $t = Join-Path $CacheDir 'mame_latest.tsv'
  if (-not (Test-Path -LiteralPath $t) -or (Get-Item -LiteralPath $t).LastWriteTime -lt (Get-Date).AddDays(-30)) {
    try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -OutFile $t -Uri 'https://wizzardsk.github.io/mame_latest.tsv' } catch { }
  }
  if (Test-Path -LiteralPath $t) {
    foreach ($line in [IO.File]::ReadLines($t)) {
      $f = $line -split "`t"
      if ($f[0] -eq $set) { return "$MameSysBase%20$([uri]::EscapeDataString($f[1]))/$set.zip" }
    }
  }
  return "$MameSysBase/$set.zip"
}
function Install-MameBios([string]$driver) {
  if (-not $driver -or $driver -match '^-') { return }
  New-Item -ItemType Directory -Force -Path $BiosDir | Out-Null
  $sysDir = Get-RetroArchSystemDir
  $recentFile = Join-Path $BiosDir '.gameflix-0289'
  $recent = if (Test-Path -LiteralPath $recentFile) { @(Get-Content -LiteralPath $recentFile) } else { @() }
  foreach ($set in (Get-MameDeps $driver 2)) {
    $zip = Join-Path $BiosDir "$set.zip"
    if ((Test-Path -LiteralPath $zip) -and ($recent -contains $set)) { continue }
    if ($sysDir -and ((Test-Path -LiteralPath (Join-Path $sysDir "mame\bios\$set.zip")) -or (Test-Path -LiteralPath (Join-Path $sysDir "mame\roms\$set.zip")))) { continue }
    Write-Host "Fetching MAME system ROMs $set.zip ..."
    $part = Join-Path $BiosDir ".$set.zip.part"
    if (Get-IaFile (Get-MameSysUrl $set) $part) {
      Move-Item -LiteralPath $part -Destination $zip -Force
      Add-Content -LiteralPath $recentFile -Value $set
      continue
    }
    if (Test-Path -LiteralPath $zip) { continue }
    if (-not (Get-IaFile "https://archive.org/download/mame-merged/mame-merged/$set.zip" $zip)) {
      Write-Host "No MAME system ROMs $set.zip in the MAME sets; continuing"
    }
  }
}

# eXoAppleIIGS (apple2gs, list eXo), as gameflix_exoiigs in retroarch.end
function Install-ExoIIgs([string]$zip) {
  $game = $zip -replace '\.zip$', ''
  # unpacked once beside the zip (kept, so it is not fetched again)
  if (-not (Get-ChildItem -LiteralPath $game -Directory -ErrorAction SilentlyContinue)) {
    Expand-Archive -LiteralPath $zip -DestinationPath $game -Force
  }
  $top = Get-ChildItem -LiteralPath $game -Directory | Select-Object -First 1
  if (-not $top) { throw "No game folder in $zip" }
  $cfg = Join-Path $game 'gameflix-exo.txt'
  if (-not (Test-Path -LiteralPath $cfg)) {
    Write-Host "Fetching the disk setup of $($top.Name) ..."
    $meta = "https://archive.org/download/eXoAppleIIGS/Content/%21AppleIIGSmetadata.zip/eXo%2FeXoAppleIIGS%2F%21appleiigs%2F$([uri]::EscapeDataString($top.Name))"
    foreach ($name in 'exception.bat', 'config.txt', 'config1.txt') {
      $part = "$cfg.part"
      if ((Get-IaFile "$meta%2F$name" $part) -and (Select-String -LiteralPath $part -Pattern '^(SET DISK1=|s[5-7]d[1-4] *=)' -Quiet)) {
        Move-Item -LiteralPath $part -Destination $cfg -Force; break
      }
      Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path -LiteralPath $cfg)) { throw "No disk setup for $($top.Name) in the eXo metadata" }
  }
  $files = @(Get-ChildItem -LiteralPath $top.FullName -File)
  $hard = @($null, $null); $flop = @($null, $null, $null, $null)
  foreach ($line in Get-Content -LiteralPath $cfg) {
    $kind = ''; $idx = 0; $want = ''
    if ($line -match '^SET\s+DISK([1-3])=(.+)$') {
      $want = $Matches[2].Trim()
      if ($Matches[1] -eq '3') { $kind = 'f'; $idx = 2 } else { $kind = 'h'; $idx = [int]$Matches[1] - 1 }
    } elseif ($line -match '^s([5-7])d([1-2])\s*=\s*(.+)$') {
      $want = ($Matches[3].Trim().Trim('"') -split '[\\/]')[-1]
      $d = [int]$Matches[2]
      switch ($Matches[1]) { '7' { $kind = 'h'; $idx = $d - 1 } '5' { $kind = 'f'; $idx = $d + 1 } '6' { $kind = 'f'; $idx = $d - 1 } }
    }
    if (-not $kind) { continue }
    $f = $files | Where-Object { $_.Name -ieq $want } | Select-Object -First 1
    if (-not $f) { continue }
    if ($kind -eq 'h') { $hard[$idx] = $f.FullName } else { $flop[$idx] = $f.FullName }
  }
  $words = @('apple2gs', '-ramsize', '8M', '-gameio', 'joy')
  if ($hard[0] -or $hard[1]) {
    Install-MameBios 'a2cffa2'
    $words += @('-sl7', 'cffa2')
    for ($i = 0; $i -lt 2; $i++) {
      $h = $hard[$i]; if (-not $h) { continue }
      if ($h -match '\.po$') {
        $hdv = $h -replace '\.po$', '.hdv'
        if (-not (Test-Path -LiteralPath $hdv)) { Copy-Item -LiteralPath $h -Destination $hdv }
        $h = $hdv
      }
      $words += @("-hard$($i + 1)", $h)
    }
  }
  for ($i = 0; $i -lt 4; $i++) { if ($flop[$i]) { $words += @("-flop$($i + 1)", $flop[$i]) } }
  if ($words.Count -le 5) { throw "No disk of $($top.Name) found" }
  return ,$words
}

# A game eXo starts in GSplus runs in the GSplus core, which reads the GSplus config.txt itself (as gameflix_exoiigs_gsplus in retroarch.end)
function Install-ExoIIgsGsplus([string]$zip) {
  $null = Install-ExoIIgs $zip
  $game = $zip -replace '\.zip$', ''
  $cfg = Join-Path $game 'gameflix-exo.txt'
  if (Select-String -LiteralPath $cfg -Pattern '^SET DISK1=' -Quiet) { return $null }
  $top = Get-ChildItem -LiteralPath $game -Directory | Select-Object -First 1
  $kegs = Join-Path $top.FullName ($top.Name + '.kegs')
  [IO.File]::WriteAllText($kegs, ([IO.File]::ReadAllText($cfg) -replace "`r", ''))
  $sys = Get-RetroArchSystemDir
  if (-not $sys) { throw 'RetroArch system folder not found' }
  $gs = Join-Path $sys 'gsplus'
  New-Item -ItemType Directory -Force -Path $gs | Out-Null
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $read = {
    param($set, $name)
    $z = [IO.Compression.ZipFile]::OpenRead((Join-Path $BiosDir "$set.zip"))
    try {
      $e = $z.GetEntry($name); if (-not $e) { return $null }
      $ms = New-Object IO.MemoryStream; $st = $e.Open(); $st.CopyTo($ms); $st.Dispose()
      return ,$ms.ToArray()
    } finally { $z.Dispose() }
  }
  $r3 = Join-Path $gs 'ROM.03'
  if (-not (Test-Path -LiteralPath $r3)) {
    Install-MameBios 'apple2gs'
    $a = & $read 'apple2gs' '341-0728'; $b = & $read 'apple2gs' '341-0748'
    if ($a -and $b) {
      $o = New-Object byte[] 262144
      [Array]::Copy($a, 0, $o, 0, 131072)
      [Array]::Copy($b, 65536, $o, 131072, 65536)
      [Array]::Copy($b, 0, $o, 196608, 65536)
      [IO.File]::WriteAllBytes($r3, $o)
    }
  }
  $r1 = Join-Path $gs 'ROM.01'
  if (-not (Test-Path -LiteralPath $r1)) {
    Install-MameBios 'apple2gsr1'
    $a = & $read 'apple2gsr1' '342-0077-b'
    if ($a) { [IO.File]::WriteAllBytes($r1, $a) }
  }
  if (-not (Test-Path -LiteralPath $r3) -and -not (Test-Path -LiteralPath $r1)) { throw "No Apple IIgs ROM for GSplus in $gs" }
  return $kegs
}


# Software named in the core arguments rather than picked on the page
function Install-MameSoftware([string[]]$words) {
  $chdDirs = @()
  $prev = ''
  for ($i = 1; $i -lt $words.Count; $i++) {
    $w = $words[$i]; $list = ''; $item = ''
    if ($w -match '^([a-z0-9_]+):([a-z0-9_]+)$') { $list = $Matches[1]; $item = $Matches[2] }
    elseif ($w -match '^[a-z0-9_]+$' -and ($i -eq 1 -or $prev -match '^-(cart|cass|flop|hard|cdrm|cdrom|rom|memc|utap|quik)\d*$')) { $item = $w }
    $prev = $w
    if (-not $item) { continue }
    $lists = if ($list) { @($list) } else { @(Get-MameDeps $words[0] 3) }
    $got = $false
    foreach ($l in $lists) {
      $dest = Join-Path $BiosDir $l
      if (Test-Path -LiteralPath (Join-Path $dest "$item.zip")) { $got = $true; break }
      if (Test-Path -LiteralPath (Join-Path $dest $item)) { $got = $true; $chdDirs += "$l/$item"; break }
      New-Item -ItemType Directory -Force -Path $dest | Out-Null
      if (Get-IaFile "https://archive.org/download/mame-sl/mame-sl/$l.zip/$l/$item.zip" (Join-Path $dest "$item.zip")) {
        Write-Host "Fetched MAME software ${l}:$item"; $got = $true; break
      }
      $headers = @{}; $auth = Get-IaAuth; if ($auth) { $headers['Authorization'] = $auth }
      try { $listing = (Invoke-WebRequest -UseBasicParsing -Uri "https://archive.org/download/mame-software-list-chds-2/$l/$item/" -Headers $headers -TimeoutSec 60).Content } catch { continue }
      foreach ($href in ([regex]::Matches($listing, 'href="([^"/?]*\.chd)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)) {
        New-Item -ItemType Directory -Force -Path (Join-Path $dest $item) | Out-Null
        $chd = Join-Path (Join-Path $dest $item) ([uri]::UnescapeDataString($href))
        Write-Host "Fetching MAME software ${l}:$item ($(Split-Path -Leaf $chd)) ..."
        if (Get-IaFile "https://archive.org/download/mame-software-list-chds-2/$l/$item/$href" $chd) { $got = $true }
      }
      if ($got) { $chdDirs += "$l/$item"; break }
    }
    if (-not $got) { Write-Host "MAME software $w not found in the software-list sets; continuing" }
  }
  return ,$chdDirs
}

# The CHD sets on the Internet Archive are older than the core
function Repair-ChdName([string]$dir, [string]$list, [string]$item, [string]$hashDir) {
  if (-not $hashDir -or -not (Test-Path -LiteralPath $dir)) { return }
  $xml = Join-Path $hashDir "$list.xml"
  if (-not (Test-Path -LiteralPath $xml)) { return }
  $text = Get-Content -LiteralPath $xml -Raw
  $m = [regex]::Match($text, '<software name="' + [regex]::Escape($item) + '"[\s\S]*?</software>')
  if (-not $m.Success) { return }
  $want = @([regex]::Matches($m.Value, '<disk name="([^"]*)"') | ForEach-Object { $_.Groups[1].Value })
  if ($want.Count -ne 1) { return }
  $target = Join-Path $dir "$($want[0]).chd"
  if (Test-Path -LiteralPath $target) { return }
  $have = @(Get-ChildItem -LiteralPath $dir -Filter '*.chd' -File)
  if ($have.Count -ne 1) { return }
  # a hard link costs no space; a copy where the file system has none
  try { New-Item -ItemType HardLink -Path $target -Target $have[0].FullName -ErrorAction Stop | Out-Null }
  catch { Copy-Item -LiteralPath $have[0].FullName -Destination $target }
}

# MAME-SL sources are named after the MAME software list they hold: .../mame-sl/mame-sl/neogeo.zip/neogeo/ -> the "neogeo" list.
function Get-SoftlistName([string]$src) {
  if ($src -match '/mame-sl/([^/]+)\.zip/') { return [uri]::UnescapeDataString($Matches[1]) }
  return ''
}

# A software-list launch ("aes -cart mslug") only resolves if MAME can read the list XML. mame_libretro looks for it in <system>\mame\hash
function ConvertTo-LuaString([string]$v) { return $v.Replace('\', '\\').Replace('"', '\"') }
function Write-MameLua([string]$name, [string]$out, [string]$spec) {
  $dir = Join-Path $CacheDir 'lua'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $f = Join-Path $dir "$name.lua"
  if (-not (Test-Path -LiteralPath $f) -or ((Get-Item -LiteralPath $f).LastWriteTime -lt (Get-Date).AddDays(-7))) {
    try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 -OutFile $f -Uri "https://wizzardsk.github.io/lua/$name.lua" } catch { }
  }
  if (-not (Test-Path -LiteralPath $f)) { return $false }
  $body = [IO.File]::ReadAllText($f)
  $body = $body.Replace('@GAME@', (ConvertTo-LuaString $LuaGame)).Replace('@HASH@', (ConvertTo-LuaString $LuaHash)).Replace('@ITEM@', (ConvertTo-LuaString $LuaItem))
  if ($spec -and $name -eq 'rk') {
    # GO|T: the run command and when I is typed
    $p = $spec.Split('|')
    $body = $body.Replace('@GO@', $p[0]).Replace('@T@', $(if ($p.Count -gt 1 -and $p[1]) { $p[1] } else { '4' }))
  } elseif ($spec) {
    $p = $spec.Split('|')
    $get = { param($i, $d) if ($p.Count -gt $i -and $p[$i] -ne '') { $p[$i] } else { $d } }
    # Lua strings: the escapes stay, a quote is escaped
    $body = $body.Replace('@PREFIX@', (& $get 7 '').Replace('"', '\"'))
    $body = $body.Replace('@MODE@', (& $get 6 ''))
    $body = $body.Replace('@PRE@', (& $get 0 '').Replace('"', '\"'))
    $body = $body.Replace('@POST@', (& $get 1 '').Replace('"', '\"'))
    $body = $body.Replace('@BOOT@', (& $get 5 '').Replace('"', '\"'))
    $body = $body.Replace('@T@', (& $get 2 '4')).Replace('@WAIT@', (& $get 3 '0')).Replace('@GAP@', (& $get 4 '0'))
  }
  [IO.File]::WriteAllText($out, $body)
  return $true
}

function Install-MameHash([string]$list) {
  if (-not $list) { return '' }
  $hashDir = $MameHash
  if (-not $hashDir) {
    $sys = Get-RetroArchSystemDir
    if (-not $sys) { return '' }
    $hashDir = Join-Path $sys 'mame\hash'
  }
  $xml = Join-Path $hashDir "$list.xml"
  if (Test-Path -LiteralPath $xml) { return $hashDir }
  try {
    New-Item -ItemType Directory -Force -Path $hashDir | Out-Null
    Write-Host "Fetching MAME software list $list.xml ..."
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -OutFile $xml `
      -Uri "https://raw.githubusercontent.com/libretro/mame/master/hash/$list.xml"
  } catch {
    Write-Host "Could not fetch the $list software list: $_"
    Remove-Item -LiteralPath $xml -Force -ErrorAction SilentlyContinue
  }
  if (Test-Path -LiteralPath $xml) { return $hashDir }
  return ''
}

Write-Host "core=$core ext=$ext rom=$rom"
Write-Host "retroarch=$RetroArch cores=$CoresDir"

# ---- 5. Launch --------------------------------------------------------------
try {
  # eXoAppleIIGS: the games eXo starts in GSplus go to the GSplus core
  if ($core -match '(^|\s)-gameflix_exoiigs(\s|$)' -and $local -like '*.zip') {
    $exoKegs = Install-ExoIIgsGsplus $local
    if ($exoKegs) { $core = 'gsplus_libretro'; $rom = $exoKegs }
  }
  $coreTokens = Split-Command $core
  $coreName   = if ($coreTokens.Count -gt 0) { $coreTokens[0] } else { '' }

  if ($coreName -eq 'mame_libretro') {
    # MAME via the libretro core: hand it a .cmd file holding the full command line.
    $rompath = ''
    if (-not $ext) {
      $rompath = (Split-Path -Parent $local) + ';' + $BiosDir
      if ($src -match 'tosec|ni-roms|redump|memorex') {
        # A plain image (TOSEC, No-Intro, Redump), not a MAME set: MAME needs its path, and it cannot open an image inside a zip.
        $rom = $local
        if ($local -match '\.zip$') {
          $root = Mount-Archive
          if (-not $root) { $root = Expand-Archive7z }
          if (-not $root) {
            $root = Join-Path $MountDir ([IO.Path]::GetFileNameWithoutExtension($local))
            if (-not (Test-Path -LiteralPath (Join-Path $root '.gameflix-done'))) {
              Expand-Archive -LiteralPath $local -DestinationPath $root -Force
              New-Item -ItemType File -Force -Path (Join-Path $root '.gameflix-done') | Out-Null
            }
          }
          $rom = (Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.Name -ne '.gameflix-done' } | Sort-Object Length -Descending | Select-Object -First 1).FullName
        }
      } else {
        $rom = [IO.Path]::GetFileNameWithoutExtension($local)   # a set MAME finds by its short name
      }
    } else {
      # The image comes out of the mounted archive; system ROMs stay in $BiosDir.
      $rompath = $BiosDir
    }
    if ($local -match '\\model1\\' -or $local -match '\\model2\\' -or $local -match '\\model3\\') {
      $rompath = (Split-Path -Parent $local) + ';' + (Join-Path $RomsDir 'mame\MAME') + ';' + $BiosDir
    }
    $mameArgs = ($core -replace '^mame_libretro\s*', '')
    # The start script, out of the arguments MAME gets (Write-MameLua)
    $luaName = ''; $luaSpec = ''; $luaNoMedia = $false
    # -gameflix_nomedia: the start script puts the program into memory itself, so the image is not given to a device (MAME would refuse a .bas)
    if ($mameArgs -match '(^|\s)-gameflix_nomedia(\s|$)') { $luaNoMedia = $true; $mameArgs = $mameArgs.Replace($Matches[0], ' ') }
    # -gameflix_slname: the entry goes by its list's name (famibox:1943), as the machine searches a list of its own first that has the same short name
    if ($mameArgs -match '(^|\s)-gameflix_slname(\s|$)') {
      $mameArgs = $mameArgs.Replace($Matches[0], ' ')
      $slName = Get-SoftlistName $src
      if ($slName -and $rom -notmatch '[\\/]') { $rom = "${slName}:$rom" }
    }
    # -gameflix_exoiigs: an eXoAppleIIGS game, its disks named by eXo's setup
    $exoWords = $null
    if ($mameArgs -match '(^|\s)-gameflix_exoiigs(\s|$)') { $exoWords = Install-ExoIIgs $local; $luaNoMedia = $true; $mameArgs = 'apple2gs' }
    # -gameflix_pad N: a disk image cut off after its last used sector
    if ($mameArgs -match '(^|\s)-gameflix_pad\s+(\d+)') {
      $padTo = [int]$Matches[2]; $mameArgs = $mameArgs.Replace($Matches[0], ' ')
      $have = [IO.File]::ReadAllBytes($rom)
      if ($have.Length -lt $padTo) {
        $full = New-Object byte[] $padTo
        [Array]::Copy($have, $full, $have.Length)
        for ($i = $have.Length; $i -lt $padTo; $i++) { $full[$i] = 0xE5 }
        $rom = Join-Path (Split-Path -Parent $local) ([IO.Path]::GetFileNameWithoutExtension($rom) + '.img')
        [IO.File]::WriteAllBytes($rom, $full)
      }
    }
    # A SmartMedia card (GP32's -memc) is opened for writing: an image in the mounted archive is copied beside the downloaded zip once, as in retroarch.end
    if ($mameArgs -match '(^|\s)-memc(\s|$)' -and $rom -and (Test-Path -LiteralPath $rom -PathType Leaf) -and $rom.StartsWith($MountDir)) {
      $rw = Join-Path (Split-Path -Parent $local) ([IO.Path]::GetFileName($rom))
      if (-not (Test-Path -LiteralPath $rw)) { Copy-Item -LiteralPath $rom -Destination $rw }
      $rom = $rw
    }
    if ($mameArgs -match "(^|\s)-gameflix_tape\s+'([^']*)'") {
      $luaName = 'tape'; $luaSpec = $Matches[2]; $mameArgs = $mameArgs.Replace($Matches[0], ' ')
    } elseif ($mameArgs -match '(^|\s)-gameflix_rk\s+(be|le)(:(\d+))?') {
      # A Radio-86RK family tape: G and the start address in its first two bytes (big-endian, little-endian on Specialist / Partner .rks)
      $luaName = 'rk'; $mameArgs = $mameArgs.Replace($Matches[0], ' ')
      $rkLe = $Matches[2] -eq 'le'; $rkT = if ($Matches[4]) { $Matches[4] } else { '4' }
      $go = 'G0'
      try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($local)
        $st = $zip.Entries[0].Open(); $b0 = $st.ReadByte(); $b1 = $st.ReadByte(); $st.Close(); $zip.Dispose()
        if ($b1 -ge 0) { $go = 'G{0:X4}' -f $(if ($rkLe) { $b1 * 256 + $b0 } else { $b0 * 256 + $b1 }) }
      } catch { }
      $luaSpec = "$go|$rkT"
    } elseif ($mameArgs -match '(^|\s)-gameflix_lua\s+(\S+)') {
      $luaName = $Matches[2]; $mameArgs = $mameArgs.Replace($Matches[0], ' ')
    }
    # -gameflix_compat 'M=super80m,V=super80v,...': the machine the software list names for the entry in its compatibility feature (as in retroarch.end)
    $compatMap = $null
    if ($mameArgs -match "(^|\s)-gameflix_compat\s+'([^']*)'") {
      $compatMap = $Matches[2]; $mameArgs = $mameArgs.Replace($Matches[0], ' ')
    }
    $words = Split-Command $mameArgs
    if ($exoWords) { $words = $exoWords }
    if ($compatMap -and $words.Count -gt 0) {
      $clist = Get-SoftlistName $src
      $cxml = if ($clist) { Install-MameHash $clist } else { $null }
      if ($cxml -and (Test-Path -LiteralPath $cxml)) {
        $citem = [IO.Path]::GetFileNameWithoutExtension($rom)
        $x = [IO.File]::ReadAllText($cxml)
        $at = $x.IndexOf("<software name=`"$citem`"")
        if ($at -ge 0) {
          $end = $x.IndexOf('</software>', $at); if ($end -lt 0) { $end = $x.Length }
          $m = [regex]::Match($x.Substring($at, $end - $at), 'name="compatibility" value="([^"]*)"')
          if ($m.Success) {
            $have = ',' + $m.Groups[1].Value + ','
            foreach ($pair in $compatMap -split ',') {
              $kv = $pair -split '=', 2
              if ($have.Contains(',' + $kv[0] + ',')) { $words[0] = $kv[1]; break }
            }
          }
        }
      }
    }
    $driver = if ($words.Count -gt 0) { $words[0] } else { '' }
    Install-MameBios $driver
    # A Model 1 board takes the ROMs of its I/O, link and display devices from sets of their own.
    if ($local -match '\\model1\\') {
      foreach ($set in 'model1io', 'model1io2', 'm1comm', 'hd44780', 'hd44780u') { Install-MameBios $set }
    }
    $chdDirs = Install-MameSoftware $words
    # Software-list games need the list XML in the core's hash dir.
    $lists = @(Get-MameDeps $driver 3)
    $list = Get-SoftlistName $src
    if ($list) { $lists += $list }
    foreach ($l in ($lists | Select-Object -Unique)) { $h = Install-MameHash $l; if ($h) { $MameHash = $h } }
    if ((Test-Path -LiteralPath $local -PathType Container) -and $src -match '/mame-software-list-chds[^/]*/([^/]+)/') {
      Repair-ChdName $local $Matches[1] (Split-Path -Leaf $local) $MameHash
    }
    foreach ($d in $chdDirs) { Repair-ChdName (Join-Path $BiosDir $d) ($d -split '/')[0] ($d -split '/')[1] $MameHash }
    $base = [IO.Path]::GetFileNameWithoutExtension($rom)
    # The table quotes arguments for a shell ("-autoboot_command 'LOAD ""\n'")
    $line = ''
    foreach ($w in $words) {
      if ($w -match '[\s"]') { $w = '"' + ($w -replace '"', '\x22') + '"' }
      $line += "$w "
    }
    if (-not $luaNoMedia) { $line += "`"$rom`"" }
    # -rompath, not -rp: current cores (0.28x) no longer merge a "-rp" path into their own rompath, so the system ROMs were never found.
    if ($rompath) {
      $sysDir = Get-RetroArchSystemDir
      if ($sysDir) { $rompath += ';' + (Join-Path $sysDir 'mame\bios') + ';' + (Join-Path $sysDir 'mame\roms') }
      $line += " -rompath `"$rompath`""
    }
    if ($MameHash) { $line += " -hashpath `"$MameHash`"" }
    $line += " -skip_gameinfo -snapname `"$base`""
    $dll = Resolve-LibretroCore 'mame_libretro'
    $cmdFile = [IO.Path]::GetTempFileName() + '.cmd'
    # The start script goes beside the .cmd file: the core puts the content folder in front of an argument with a dot, so it is named without a path.
    $luaFile = ''; $luaImg = ''
    if ($luaName) {
      $luaFile = $cmdFile -replace '\.cmd$', '.lua'
      # The script's image: the plain image itself, or a software-list entry's first file (not its notes or pictures) taken out of the zip
      $LuaGame = $rom; $LuaItem = [IO.Path]::GetFileNameWithoutExtension($rom); $LuaHash = ''
      if ($rom -notmatch '[\\/]' -and $local -match '\.zip$') {
        try {
          Add-Type -AssemblyName System.IO.Compression.FileSystem
          $zip = [IO.Compression.ZipFile]::OpenRead($local)
          $ent = $zip.Entries | Where-Object { $_.Name -and $_.Name -notmatch '\.(txt|nfo|diz|jpe?g|png|gif|pdf|html?|xml)$' } | Select-Object -First 1
          if ($ent) {
            $luaImg = $cmdFile -replace '\.cmd$', [IO.Path]::GetExtension($ent.Name)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($ent, $luaImg, $true)
            $LuaGame = $luaImg
          }
          $zip.Dispose()
        } catch { }
      }
      if ($list -and $MameHash -and (Test-Path -LiteralPath (Join-Path $MameHash "$list.xml"))) { $LuaHash = Join-Path $MameHash "$list.xml" }
      if (Write-MameLua $luaName $luaFile $luaSpec) {
        $line += " -autoboot_script `"$(Split-Path -Leaf $luaFile)`""
      } else { $luaFile = '' }
    }
    Set-Content -LiteralPath $cmdFile -Value $line -Encoding ASCII
    # Launch from RetroArch's own directory so the mame_libretro core finds its support data (hash/, artwork, plugins) -- relative to cwd
    $RetroArchDir = Split-Path -Parent $RetroArch
    Start-Process -FilePath $RetroArch -ArgumentList "-L `"$dll`" `"$cmdFile`"" -WorkingDirectory $RetroArchDir -Wait
    Remove-Item -LiteralPath $cmdFile -Force -ErrorAction SilentlyContinue
    if ($luaFile) { Remove-Item -LiteralPath $luaFile -Force -ErrorAction SilentlyContinue }
    if ($luaImg) { Remove-Item -LiteralPath $luaImg -Force -ErrorAction SilentlyContinue }
  }
  elseif ($core -like '*libretro*') {
    if ($local -match '\\ps3\\') { Install-Ps3Key $rom }
    $dll = Resolve-LibretroCore $coreName
    if ($coreName -eq 'flashem_libretro') { Install-VFlashBios }
    if ($coreName -eq 'portux_libretro') { Install-GphFirmware $local }
    if ($coreName -eq 'mesen2_libretro' -and $local -match '\\studybox\\') { Install-StudyBoxBios }
    if ($coreName -eq 'eka2l1_libretro') { if ($local -match '\\symbian\\') { Install-SymbianFirmware } else { Install-NGageFirmware } }
    if ($coreName -eq 'livadix_libretro' -and $coreTokens.Count -gt 1) {
      if (-not (Set-LivadixMac $coreTokens[1] $rom)) { throw 'The Macintosh is missing a file, see above.' }
    }
    elseif ($coreName -eq 'livadix_libretro') {
      Install-PippinRom
      # The CHD list's entry is a folder (MAME's software list): the disc in it
      if (Test-Path -LiteralPath $rom -PathType Container) {
        $chd = Get-ChildItem -LiteralPath $rom -Filter *.chd -File | Sort-Object Name | Select-Object -First 1
        if ($chd) { $rom = $chd.FullName }
      }
    }
    if ($coreName -eq 'oricutron_libretro' -and $coreTokens.Count -gt 1) { Set-OricGame $coreTokens[1] $rom }
    if ($coreName -eq 'csp_libretro' -and $coreTokens.Count -gt 1) {
      Install-CspRoms $coreTokens[1]
      $rom = Set-CspGame $coreTokens[1] $rom
    }
    # hatariB: a program (.prg/.tos) becomes drive C, run by an .m3u's #AUTO; the machine per list (Falcon, TT, STE), as the bash launcher
    if ($coreName -eq 'hatarib_libretro') {
      if ($rom -match '\.(prg|tos)$') {
        $hd = $rom -replace '\.[^.\\]+$', '.hd'; $run = 'RUN.' + ($matches[1].ToUpper())
        New-Item -ItemType Directory -Force -Path (Join-Path $hd 'C') | Out-Null
        Copy-Item -LiteralPath $rom -Destination (Join-Path $hd "C\$run") -Force
        New-Item -ItemType File -Force -Path (Join-Path $hd 'C.gem') | Out-Null
        $m3u = Join-Path $hd ([IO.Path]::GetFileNameWithoutExtension($rom) + '.m3u')
        Set-Content -LiteralPath $m3u -Value @('#EXTM3U', "#AUTO:C:\$run", 'C.gem')
        $rom = $m3u
      }
      $hbOpt = if ($local -match '\\falcon\\TT') { @('hatarib_machine = "4"', 'hatarib_tos = "<etos1024k>"', 'hatarib_memory = "10240"', 'hatarib_monitor = "2"') }
        elseif ($local -match '\\falcon\\') { @('hatarib_machine = "5"', 'hatarib_tos = "<etos1024k>"', 'hatarib_memory = "14336"', 'hatarib_monitor = "2"') }
        elseif ($local -match '\\atariste\\') { @('hatarib_machine = "2"', 'hatarib_tos = "<etos192uk>"', 'hatarib_memory = "4096"') }
        else { @('hatarib_tos = "<etos1024k>"') }
      $optDir = Join-Path (Split-Path -Parent (Get-RetroArchSystemDir)) 'config\hatarib'
      $opt = Join-Path $optDir ([IO.Path]::GetFileNameWithoutExtension($rom) + '.opt')
      if (-not (Test-Path -LiteralPath $opt)) { New-Item -ItemType Directory -Force -Path $optDir | Out-Null; Set-Content -LiteralPath $opt -Value $hbOpt }
    }
    & $RetroArch -L $dll $rom
  }
  elseif ($core) {
    $rest = if ($coreTokens.Count -gt 1) { $coreTokens[1..($coreTokens.Count-1)] } else { @() }
    if (-not (Get-Command $coreName -ErrorAction SilentlyContinue) -and -not (Test-Path $coreName)) {
      throw "Emulator '$coreName' not found on PATH. Install it or add it to PATH."
    }
    & $coreName @rest $rom
  }
  else {
    Write-Error "No emulator core defined for $matchKey"; exit 1
  }
}
finally {
  Dismount-Archive
}
try { Stop-Transcript | Out-Null } catch {}
