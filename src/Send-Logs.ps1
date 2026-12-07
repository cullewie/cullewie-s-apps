# cullewie: sends this PC's cullewie logs to the developer, so failed setups can be read without asking for files.
# The receiver is a Cloudflare Worker (worker/cullewie-logs.js in the repo) that keeps an upload 180 days; only the
# developer can read them back. What goes, in one zip: the two newest setup runs (C:\ProgramData\Cullewie\Logs), the
# setup's work logs (Cullewie\Work), the apps' install logs, a short system summary, the end of CBS.log and, once per
# session, the BIOS setting variables from UEFI NVRAM (Nvram.ps1; read only, never passwords, keys or the TPM).
# Before anything leaves the PC, user names, full names, the computer name, account SIDs and e-mail addresses are
# replaced with <user>, <pc>, <sid> and <email>.
#   -Kind apps|progress   who sends (stored with the upload)
#   -Version <text>       the release that sends (default: the apps manifest's hash, first 12 characters)
#   -Session <name>       a live upload of one setup run or apps install: every upload of it is kept as its own
#                         snapshot, listed together (log:<pc id>-<name>-<kind>-<time>); the pc id is a random number
#                         kept in C:\ProgramData\Cullewie\pc-id.txt
#   -IfChanged            nothing is sent when the logs are the same as at this session's last upload (the system
#                         summary and CBS.log are not compared: they change all the time)
#   -ResultPath <file>    also gets "ok <id>", "same" or "fail <message>"
#   -Auto                 an automatic upload: skipped when C:\ProgramData\Cullewie\no-upload exists
# Run by hand (as administrator): & "$env:ProgramData\Cullewie\Apps\Send-Logs.ps1" (one upload of its own)
param([ValidateSet('apps', 'progress')][string]$Kind = 'apps', [string]$Version = '', [string]$Session = '', [switch]$IfChanged,
      [string]$ResultPath = '', [switch]$Auto)

$ErrorActionPreference = 'Stop'
$Url = 'https://cullewie-logs.cullewie.workers.dev/upload'
$Root = Join-Path $env:ProgramData 'Cullewie'
$MaxZip = 4MB - 64KB

function Write-Result([string]$Text) {
    Write-Output $Text
    if ($ResultPath) { try { Set-Content -LiteralPath $ResultPath -Value $Text -Encoding UTF8 } catch { } }
}
if ($Auto -and (Test-Path -LiteralPath (Join-Path $Root 'no-upload'))) { Write-Result 'fail turned off (no-upload)'; exit 0 }

try {
    # ---------- what is masked ----------
    # names shorter than 3 letters are left alone (they would hit ordinary words); longer ones are matched as whole
    # words, case-insensitive from 5 letters on (the computer name shows up in upper and lower case)
    $skip = @('Public', 'Default', 'Default User', 'All Users', 'defaultuser0', 'Administrator', 'Guest', 'DefaultAccount',
        'WDAGUtilityAccount', 'SYSTEM', 'WORKGROUP', 'NT AUTHORITY', 'LOCAL SERVICE', 'NETWORK SERVICE',
        'cullewie')   # the tool's own name (task and folder names) stays readable even when an account has it
    $names = @{}
    function Add-Name([string]$Name, [string]$As) {
        $n = ([string]$Name).Trim()
        if ($n.Length -lt 3 -or $skip -contains $n -or $names.ContainsKey($n)) { return }
        $names[$n] = $As
    }
    Add-Name $env:COMPUTERNAME '<pc>'
    Add-Name $env:USERNAME '<user>'
    if ($env:USERDOMAIN -ne $env:COMPUTERNAME) { Add-Name $env:USERDOMAIN '<user>' }
    try { Get-ChildItem -LiteralPath (Join-Path $env:SystemDrive 'Users') -Directory -Force -ErrorAction Stop | ForEach-Object { Add-Name $_.Name '<user>' } } catch { }
    try {
        foreach ($u in @(Get-LocalUser -ErrorAction Stop)) {
            Add-Name $u.Name '<user>'
            if ($u.FullName) { Add-Name $u.FullName '<user>'; foreach ($w in ($u.FullName -split '\s+')) { if ($w.Length -ge 4) { Add-Name $w '<user>' } } }
        }
    }
    catch { }
    $rules = @(foreach ($n in ($names.Keys | Sort-Object Length -Descending)) {
        $opt = if ($n.Length -ge 5) { 'IgnoreCase' } else { 'None' }
        @{ Re = [regex]::new('(?<![\p{L}\p{N}])' + [regex]::Escape($n) + '(?![\p{L}\p{N}])', [Text.RegularExpressions.RegexOptions]$opt); To = $names[$n] }
    })
    $sid = [regex]::new('S-1-5-21(-\d+){3,4}')
    $mail = [regex]::new('[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}')
    function Hide-Private([string]$Text) {
        if (-not $Text) { return '' }
        $t = $sid.Replace($Text, 'S-1-5-21-<sid>')
        $t = $mail.Replace($t, '<email>')
        foreach ($r in $rules) { $t = $r.Re.Replace($t, $r.To) }
        $t
    }

    # ---------- the files ----------
    # the end of a file (a log still being written is read too), at most $Max bytes
    function Read-Tail([string]$Path, [int64]$Max) {
        $fs = New-Object IO.FileStream $Path, 'Open', 'Read', 'ReadWrite, Delete'
        try {
            $len = $fs.Length
            $head = New-Object byte[] 2; $n = $fs.Read($head, 0, 2)
            $enc = if ($n -eq 2 -and $head[0] -eq 0xFF -and $head[1] -eq 0xFE) { [Text.Encoding]::Unicode }
                   elseif ($n -eq 2 -and $head[0] -eq 0xFE -and $head[1] -eq 0xFF) { [Text.Encoding]::BigEndianUnicode }
                   else { [Text.Encoding]::UTF8 }
            $start = [int64]0
            if ($len -gt $Max) { $start = $len - $Max; if ($enc -ne [Text.Encoding]::UTF8) { $start -= $start % 2 } }
            [void]$fs.Seek($start, 'Begin')
            $sr = New-Object IO.StreamReader $fs, $enc, ($start -eq 0)
            $text = $sr.ReadToEnd()
            if ($start -gt 0) { "[... the first $start bytes are left out ...]`r`n" + $text } else { $text }
        }
        finally { $fs.Dispose() }
    }
    $items = New-Object System.Collections.Generic.List[object]
    function Add-File([string]$Name, [string]$Path, [int64]$Max = 512KB) {
        try { $items.Add(@{ Name = $Name; Text = (Read-Tail $Path $Max) }) } catch { $items.Add(@{ Name = $Name + '.error.txt'; Text = $_.Exception.Message }) }
    }
    $logs = Join-Path $Root 'Logs'
    foreach ($run in @(Get-ChildItem -LiteralPath $logs -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 2)) {
        foreach ($f in @(Get-ChildItem -LiteralPath $run.FullName -File -ErrorAction SilentlyContinue)) { Add-File "setup/$($run.Name)/$($f.Name)" $f.FullName }
    }
    $current = Join-Path $logs 'current.txt'
    if (Test-Path -LiteralPath $current) { Add-File 'setup/current.txt' $current }
    $work = Join-Path $Root 'Work'
    foreach ($f in @(Get-ChildItem -LiteralPath $work -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.log', '.txt', '.json' })) { Add-File "work/$($f.Name)" $f.FullName }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $work 'trusted-later') -File -ErrorAction SilentlyContinue)) { Add-File "work/trusted-later/$($f.Name)" $f.FullName 64KB }
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $env:ProgramData 'User\Work') -Filter 'live-setup-*.log' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 2)) { Add-File "work/$($f.Name)" $f.FullName }
    $apps = Join-Path $Root 'Apps'
    foreach ($f in @(Get-ChildItem -LiteralPath $apps -Filter 'install-*.log' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 3)) { Add-File "apps/$($f.Name)" $f.FullName }
    # what the apps window's installer and the NVIDIA update printed (Apps.ps1 keeps it in TEMP)
    foreach ($f in @(Get-ChildItem -LiteralPath $env:TEMP -Filter 'cullewie-apps-*.txt' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 3)) { Add-File "apps/$($f.Name)" $f.FullName 256KB }

    # the same logs as at this session's last upload: nothing to send
    $Session = $Session -replace '[^A-Za-z0-9._-]', ''
    $state = $null; $hash = ''
    if ($Session) {
        $uploads = Join-Path $Root 'Uploads'
        New-Item -ItemType Directory -Force -Path $uploads | Out-Null
        $state = Join-Path $uploads "$Session.hash"
        $sha = [Security.Cryptography.SHA256]::Create()
        $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((($items | ForEach-Object { $_.Name + "`n" + $_.Text }) -join "`n")))).Replace('-', '')
        if ($IfChanged -and (Test-Path -LiteralPath $state) -and (Get-Content -LiteralPath $state -Raw).Trim() -eq $hash) { Write-Result 'same'; exit 0 }
    }
    Add-File 'windows/CBS.log' (Join-Path $env:SystemRoot 'Logs\CBS\CBS.log') 1MB

    # ---------- the BIOS settings (UEFI NVRAM, read only) ----------
    # once per session (the first upload; every upload without -Session): the setting variables' bytes as hex, so the
    # developer can decode them with the BIOS dictionary of this board and version. Password, key, license and TPM
    # variables are never read (Nvram.ps1). A read error goes in bios/errors.txt.
    $biosMark = if ($Session) { Join-Path (Join-Path $Root 'Uploads') "$Session.bios" } else { '' }
    if (-not $biosMark -or -not (Test-Path -LiteralPath $biosMark)) {
        $biosErr = New-Object System.Collections.Generic.List[string]
        try {
            . (Join-Path $PSScriptRoot 'Nvram.ps1')
            $index = New-Object System.Collections.Generic.List[string]
            foreach ($v in @(Get-NvramSetupVars)) {
                $index.Add(("{0}`t{1}`t0x{2:X}`t{3}`t{4}" -f $v.Name, $v.Guid, $v.Attr, $(if ($v.Bytes) { $v.Bytes.Length } else { -1 }), $v.Error))
                if ($v.Bytes) { $items.Add(@{ Name = "bios/$($v.Name).hex"; Text = ([BitConverter]::ToString($v.Bytes) -replace '-', '') }) }
                else { $biosErr.Add("$($v.Name) $($v.Guid): $($v.Error)") }
            }
            $items.Add(@{ Name = 'bios/index.txt'; Text = ("name`tguid`tattributes`tsize`terror`r`n" + ($index -join "`r`n")) })
        }
        catch { $biosErr.Add($_.Exception.Message) }
        if ($biosErr.Count) { $items.Add(@{ Name = 'bios/errors.txt'; Text = ($biosErr -join "`r`n") }) }
    }

    # ---------- the system summary ----------
    if (-not $Version) { try { $Version = 'apps-' + (Get-Content -LiteralPath (Join-Path $apps 'manifest.sha256') -Raw).Trim().Substring(0, 12).ToLowerInvariant() } catch { $Version = 'unknown' } }
    $sys = New-Object System.Collections.Generic.List[string]
    function Add-Line([string]$Label, [scriptblock]$Value) { try { $sys.Add(('{0,-22} {1}' -f $Label, ((& $Value) -join ' | '))) } catch { $sys.Add(('{0,-22} error: {1}' -f $Label, $_.Exception.Message)) } }
    Add-Line 'sent' { '{0:yyyy-MM-ddTHH:mm:ss} (local), kind {1}, release {2}' -f (Get-Date), $Kind, $Version }
    Add-Line 'windows' { $o = Get-CimInstance Win32_OperatingSystem; $ubr = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR; '{0} {1}.{2}, installed {3:yyyy-MM-dd}, language {4}' -f $o.Caption, $o.BuildNumber, $ubr, $o.InstallDate, $o.OSLanguage }
    Add-Line 'last boot' { '{0:yyyy-MM-ddTHH:mm:ss} ({1})' -f (Get-CimInstance Win32_OperatingSystem).LastBootUpTime, (Get-CimInstance Win32_ComputerSystem).BootupState }
    Add-Line 'board' { $b = Get-CimInstance Win32_BaseBoard; '{0} {1} (rev {2})' -f $b.Manufacturer, $b.Product, $b.Version }
    Add-Line 'bios' { $b = Get-CimInstance Win32_BIOS; '{0} {1}, released {2:yyyy-MM-dd}, firmware {3}' -f $b.Manufacturer, $b.SMBIOSBIOSVersion, $b.ReleaseDate, $env:firmware_type }
    Add-Line 'cpu' { (Get-CimInstance Win32_Processor | ForEach-Object { $_.Name.Trim() }) }
    Add-Line 'gpu' { Get-CimInstance Win32_VideoController | ForEach-Object { '{0} (driver {1})' -f $_.Name, $_.DriverVersion } }
    Add-Line 'memory' { '{0:0.0} GB' -f ((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB) }
    Add-Line 'system drive' { $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"; '{0:0.0} GB free of {1:0.0} GB' -f ($d.FreeSpace / 1GB), ($d.Size / 1GB) }
    Add-Line 'reboot pending (CBS)' { Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' }
    Add-Line 'pending file renames' { [bool](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue) }
    Add-Line 'TrustedInstaller' { $s = Get-CimInstance Win32_Service -Filter "Name='TrustedInstaller'"; '{0}, start {1}, accepts stop {2}, pid {3}, path {4}' -f $s.State, $s.StartMode, $s.AcceptStop, $s.ProcessId, $s.PathName }
    Add-Line 'TiWorker' { $p = @(Get-Process TiWorker -ErrorAction SilentlyContinue); if ($p.Count) { $p | ForEach-Object { 'pid {0}, cpu {1:0.0} s, started {2:HH:mm:ss}' -f $_.Id, $_.CPU, $_.StartTime } } else { 'not running' } }
    Add-Line 'cullewie tasks' { Get-ScheduledTask -TaskName 'cullewie*' -ErrorAction SilentlyContinue | ForEach-Object { $i = $_ | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue; '{0} {1} last {2:yyyy-MM-dd HH:mm} result {3}' -f $_.TaskName, $_.State, $i.LastRunTime, $i.LastTaskResult } }
    Add-Line 'releases' { Get-ChildItem -LiteralPath (Join-Path $Root 'Releases') -Directory -ErrorAction SilentlyContinue | Sort-Object CreationTime | ForEach-Object { '{0} ({1:yyyy-MM-dd HH:mm})' -f $_.Name, $_.CreationTime } }
    Add-Line 'safe mode boot flag' { $b = & "$env:SystemRoot\System32\bcdedit.exe" /enum '{current}' 2>$null; if ($b -match 'safeboot') { 'set' } else { 'not set' } }
    Add-Line 'defender' { $m = Get-MpComputerStatus; 'realtime {0}, tamper protection {1}' -f $m.RealTimeProtectionEnabled, $m.IsTamperProtected }
    $items.Insert(0, @{ Name = 'system.txt'; Text = ($sys -join "`r`n") })

    # ---------- the zip (smaller pieces when it does not fit) ----------
    Add-Type -AssemblyName System.IO.Compression
    $utf8 = New-Object Text.UTF8Encoding($false)
    $bytes = $null
    for ($div = 1; $div -le 16; $div *= 2) {
        $ms = New-Object IO.MemoryStream
        $zip = New-Object IO.Compression.ZipArchive $ms, ([IO.Compression.ZipArchiveMode]::Create), $true
        foreach ($it in $items) {
            $text = Hide-Private $it.Text
            $keep = [int](512KB / $div); if ($it.Name -eq 'windows/CBS.log') { $keep = [int](1MB / $div) }
            if ($div -gt 1 -and $text.Length -gt $keep) { $text = "[... shortened ...]`r`n" + $text.Substring($text.Length - $keep) }
            # file names too: appearance-backup-<SID>.json
            $w = New-Object IO.StreamWriter ($zip.CreateEntry(((Hide-Private $it.Name) -replace '[<>]', '_'), [IO.Compression.CompressionLevel]::Optimal).Open()), $utf8
            $w.Write($text); $w.Dispose()
        }
        $zip.Dispose()
        $bytes = $ms.ToArray(); $ms.Dispose()
        if ($bytes.Length -le $MaxZip) { break }
    }
    if ($bytes.Length -gt $MaxZip) { throw "the logs are too large ($([int]($bytes.Length / 1KB)) KB)" }

    # ---------- the upload (the network may still be starting: three tries) ----------
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers = @{ 'X-Cullewie-Kind' = $Kind; 'X-Cullewie-Version' = ($Version -replace '[^A-Za-z0-9._-]', '') }
    if ($Session) {
        # this PC's random id: the sessions of one PC list together, and two PCs never share a session name
        $pcFile = Join-Path $Root 'pc-id.txt'
        $pc = if (Test-Path -LiteralPath $pcFile) { ((Get-Content -LiteralPath $pcFile -Raw).Trim() -replace '[^a-f0-9]', '') } else { '' }
        if ($pc.Length -ne 8) { $pc = -join ((1..8) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) }); Set-Content -LiteralPath $pcFile -Value $pc -Encoding ASCII }
        $headers['X-Cullewie-Session'] = "$pc-$Session"
    }
    $id = $null; $last = ''
    for ($try = 1; $try -le 3 -and -not $id; $try++) {
        try { $id = (Invoke-RestMethod -Uri $Url -Method Post -Body $bytes -ContentType 'application/zip' -Headers $headers -TimeoutSec 120 -UseBasicParsing).id }
        catch { $last = $_.Exception.Message; if ($try -lt 3) { Start-Sleep -Seconds (5 * $try) } }
    }
    if (-not $id) { throw "upload failed: $last" }
    if ($state) { try { Set-Content -LiteralPath $state -Value $hash -Encoding ASCII } catch { } }
    if ($biosMark) { try { Set-Content -LiteralPath $biosMark -Value $id -Encoding ASCII } catch { } }
    try { Add-Content -LiteralPath (Join-Path $Root 'uploads.txt') -Value ('{0:yyyy-MM-ddTHH:mm:ss} {1} {2} {3} KB' -f (Get-Date), $Kind, $id, [int]($bytes.Length / 1KB)) -Encoding UTF8 } catch { }
    Write-Result "ok $id"
}
catch { Write-Result "fail $($_.Exception.Message)"; exit 1 }
