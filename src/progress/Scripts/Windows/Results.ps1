# Result log for the setup steps: what a step asked for and what Windows holds afterwards.
# Dot-sourced by the setup scripts (also inside the safe-mode and TrustedInstaller scripts they write).
# Every check is one line in ProgramData\Cullewie\Work\results.log (tab separated):
#   time, script, OK | FAIL | ERROR | INFO, what, detail
# Logging never stops or changes a step: every error in here is swallowed, and no setting is written here.
#   Write-Result       one line
#   Test-RegValue      reads one registry value back and compares it (Set-Reg calls it)
#   Test-RegText       reads back every value and key in .reg text (Import-Reg calls it)
#   cmd                runs cmd.exe as before and logs the command with its exit code (reg delete: whether the target is gone)
#   Get-TrustedCommand wraps a TrustedInstaller command so it reports its errors and exit code into its done file
#   Write-TrustedResult logs what that done file says
#   Write-ErrorResults logs every error the script collected, also those hidden with -ErrorAction SilentlyContinue
if (-not $global:CullewieResultsLog) { $global:CullewieResultsLog = Join-Path $env:ProgramData 'Cullewie\Work\results.log' }
# $Error keeps only 256 entries by default; the scripts hide more than that
try { $global:MaximumErrorCount = 32768 } catch { }

function Write-Result([string]$State, [string]$What, [string]$Detail = '') {
    try {
        $src = if ($global:CullewieResultsSource) { $global:CullewieResultsSource } else { 'setup' }
        $line = "{0:yyyy-MM-ddTHH:mm:ss}`t{1}`t{2}`t{3}`t{4}" -f (Get-Date), $src, $State, ($What -replace '\s+', ' '), ($Detail -replace '\s+', ' ')
        $dir = Split-Path $global:CullewieResultsLog
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [IO.File]::AppendAllText($global:CullewieResultsLog, $line + "`r`n", (New-Object Text.UTF8Encoding($false)))
        if ($State -eq 'FAIL') { Write-Host "  NOT APPLIED: $What $Detail" -ForegroundColor Yellow }
    }
    catch { }
}

# a registry path in any of the forms the scripts use -> base key and sub key
function Get-RegParts([string]$Path) {
    $p = $Path -replace '^Microsoft\.PowerShell\.Core\\Registry::', '' -replace '^Registry::', ''
    $map = @{ 'HKLM' = 'LocalMachine'; 'HKEY_LOCAL_MACHINE' = 'LocalMachine'; 'HKCU' = 'CurrentUser'; 'HKEY_CURRENT_USER' = 'CurrentUser'
              'HKCR' = 'ClassesRoot'; 'HKEY_CLASSES_ROOT' = 'ClassesRoot'; 'HKU' = 'Users'; 'HKEY_USERS' = 'Users'; 'HKCC' = 'CurrentConfig'; 'HKEY_CURRENT_CONFIG' = 'CurrentConfig' }
    if ($p -notmatch '^([^:\\]+):?\\?(.*)$') { return $null }
    $hive = $map[$Matches[1].ToUpper()]
    if (-not $hive) { return $null }
    [pscustomobject]@{ Hive = $hive; Sub = $Matches[2].TrimEnd('\') }
}
function Open-RegRead([string]$Path) {
    $parts = Get-RegParts $Path
    if (-not $parts) { return $null }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]$parts.Hive, [Microsoft.Win32.RegistryView]::Default)
    if (-not $parts.Sub) { return $base }
    $base.OpenSubKey($parts.Sub, $false)
}
function Format-RegData($Data) {
    if ($null -eq $Data) { return '(none)' }
    if ($Data -is [byte[]]) { return (($Data | ForEach-Object { '{0:x2}' -f $_ }) -join ',') }
    if ($Data -is [string[]]) { return ($Data -join '|') }
    [string]$Data
}
# $Expected: $null = the value must not exist. Numbers are compared as unsigned 32/64-bit.
function Test-RegValue([string]$Path, [string]$Name, $Expected, [string]$Label = '') {
    try {
        $what = if ($Label) { $Label } else { "reg $Path\$Name" }
        $key = Open-RegRead $Path
        $vname = if ($Name -eq '(Default)' -or $Name -eq '@') { '' } else { $Name }
        $have = $null
        if ($key) { $have = $key.GetValue($vname, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames); $key.Close() }
        if ($null -eq $Expected) {
            if ($null -eq $have) { Write-Result 'OK' $what 'absent' } else { Write-Result 'FAIL' $what "should be absent, is $(Format-RegData $have)" }
            return
        }
        $ok = $false
        if ($null -eq $have) { $ok = $false }
        elseif ($Expected -is [byte[]] -or $have -is [byte[]]) { $ok = ((Format-RegData $have) -eq (Format-RegData ([byte[]]$Expected))) }
        elseif ($Expected -is [string[]] -or $have -is [string[]]) { $ok = ((Format-RegData $have) -eq (Format-RegData ([string[]]$Expected))) }
        elseif ($have -is [int] -or $have -is [long]) {
            $h = if ($have -is [int]) { [uint64]([uint32]([int64]$have -band [int64]4294967295)) } else { [uint64]([BitConverter]::ToUInt64([BitConverter]::GetBytes([int64]$have), 0)) }
            # a negative DWord asked for (-1) is stored as its unsigned form (4294967295)
            $e = $null
            try { $n = [int64]$Expected; $e = if ($n -lt 0 -and $have -is [int]) { [uint64]($n -band [int64]4294967295) } elseif ($n -lt 0) { [BitConverter]::ToUInt64([BitConverter]::GetBytes($n), 0) } else { [uint64]$n } } catch { }
            $ok = if ($null -ne $e) { $h -eq $e } else { [string]$have -eq [string]$Expected }
        }
        else { $ok = ([string]$have -eq [string]$Expected) }
        if ($ok) { Write-Result 'OK' $what (Format-RegData $have) } else { Write-Result 'FAIL' $what "wanted $(Format-RegData $Expected), is $(Format-RegData $have)" }
    }
    catch { Write-Result 'INFO' $(if ($Label) { $Label } else { "reg $Path\$Name" }) "not checked: $($_.Exception.Message)" }
}
function Test-RegKey([string]$Path, [bool]$Present, [string]$Label) {
    try {
        $key = Open-RegRead $Path
        $is = [bool]$key
        if ($key) { $key.Close() }
        if ($is -eq $Present) { Write-Result 'OK' $Label $(if ($Present) { 'present' } else { 'absent' }) }
        else { Write-Result 'FAIL' $Label $(if ($Present) { 'key missing' } else { 'key still there' }) }
    }
    catch { Write-Result 'INFO' $Label "not checked: $($_.Exception.Message)" }
}
# .reg data text -> value as the registry returns it ($null for a deletion, '?' when this type is not checked)
function ConvertFrom-RegData([string]$Data) {
    if ($Data -eq '-') { return $null }
    if ($Data -match '^"(.*)"$') { return ($Matches[1] -replace '\\"', '"' -replace '\\\\', '\') }
    if ($Data -match '^dword:([0-9a-fA-F]{1,8})$') { return [uint64][Convert]::ToUInt32($Matches[1], 16) }
    if ($Data -match '^hex(\(([0-9a-fA-F]+)\))?:(.*)$') {
        $type = if ($Matches[2]) { [Convert]::ToInt32($Matches[2], 16) } else { 3 }
        $hex = $Matches[3] -replace '[\s\\]', ''
        $bytes = [byte[]]@(if ($hex) { $hex.Split(',') | Where-Object { $_ } | ForEach-Object { [Convert]::ToByte($_, 16) } })
        switch ($type) {
            3 { return , $bytes }
            0 { return , $bytes }
            11 { if ($bytes.Count -ge 8) { return [BitConverter]::ToUInt64($bytes, 0) } else { return '?' } }
            4 { if ($bytes.Count -ge 4) { return [uint64][BitConverter]::ToUInt32($bytes, 0) } else { return '?' } }
            2 { return ([Text.Encoding]::Unicode.GetString($bytes).TrimEnd([char]0)) }
            7 { return , [string[]]@([Text.Encoding]::Unicode.GetString($bytes).TrimEnd([char]0).Split([char]0)) }
            default { return '?' }
        }
    }
    '?'
}
# every value and key a .reg text writes or deletes, read back; one line per value that does not hold, and a summary
function Test-RegText([string]$Label, [string]$Text) {
    try {
        $ok = 0; $bad = 0; $skip = 0; $key = $null; $deleted = $false
        # continuation lines (a value split with a trailing backslash) joined first
        $lines = ($Text -replace '\\\r?\n\s*', '') -split '\r?\n'
        foreach ($raw in $lines) {
            $line = $raw.Trim()
            if (-not $line -or $line.StartsWith(';') -or $line -like 'Windows Registry Editor*' -or $line -eq 'REGEDIT4') { continue }
            if ($line -match '^\[(-?)(.+)\]$') {
                $key = $Matches[2]; $deleted = ($Matches[1] -eq '-')
                if ($deleted) { $k = Open-RegRead $key; if ($k) { $k.Close(); $bad++; Write-Result 'FAIL' "$Label [$key]" 'key still there' } else { $ok++ } }
                continue
            }
            if (-not $key -or $deleted) { continue }
            if ($line -notmatch '^(@|"((?:[^"\\]|\\.)*)")=(.*)$') { continue }
            $name = if ($Matches[1] -eq '@') { '' } else { $Matches[2] -replace '\\"', '"' -replace '\\\\', '\' }
            $want = ConvertFrom-RegData $Matches[3]
            if ($want -is [string] -and $want -eq '?' -and $Matches[3] -ne '"?"') { $skip++; continue }
            $k = Open-RegRead $key
            $have = $null
            if ($k) { $have = $k.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames); $k.Close() }
            $match = $false
            if ($null -eq $want) { $match = ($null -eq $have) }
            elseif ($null -eq $have) { $match = $false }
            elseif ($have -is [int]) { $match = ([uint64]([uint32]([int64]$have -band [int64]4294967295)) -eq $want) }
            elseif ($have -is [long]) { $match = ([BitConverter]::ToUInt64([BitConverter]::GetBytes([int64]$have), 0) -eq $want) }
            else { $match = ((Format-RegData $have) -eq (Format-RegData $want)) }
            if ($match) { $ok++ }
            else {
                $bad++
                $wantText = if ($null -eq $want) { 'absent' } else { Format-RegData $want }
                Write-Result 'FAIL' "$Label [$key] $(if ($name) { $name } else { '@' })" "wanted $wantText, is $(Format-RegData $have)"
            }
        }
        $detail = "$ok of $($ok + $bad) values/keys hold" + $(if ($skip) { ", $skip of a type not checked" } else { '' })
        Write-Result $(if ($bad) { 'FAIL' } else { 'OK' }) "regfile $Label" $detail
    }
    catch { Write-Result 'INFO' "regfile $Label" "not checked: $($_.Exception.Message)" }
}

# cmd: the same cmd.exe call as before, then one line with the command and its exit code. $LASTEXITCODE stays what cmd returned.
function cmd {
    $exe = Join-Path $env:SystemRoot 'System32\cmd.exe'
    & $exe @args
    $code = $LASTEXITCODE
    # $global:CullewieResultsQuiet: a second pass of commands that Test-RegAddCommand reads back afterwards instead
    if ($global:CullewieResultsQuiet) { $global:LASTEXITCODE = $code; return }
    try {
        $text = (($args | ForEach-Object { [string]$_ }) -join ' ') -replace '^/c\s+', '' -replace '\s*>\s*nul\s*2>&1\s*$', '' -replace '\s*2>nul\s*$', ''
        if ($code -eq 0) { Write-Result 'OK' $text 'exit 0' }
        elseif ($text -match '^\s*"?reg(\.exe)?"?\s+delete\s+"([^"]+)"(\s+/v\s+"([^"]*)")?') {
            # reg delete gives 1 both for "not there" and for "access denied": look whether the target is gone
            $target = $Matches[2]; $value = $Matches[4]
            $k = Open-RegRead $target
            $gone = if (-not $k) { $true } elseif ($Matches[3]) { $null -eq $k.GetValue($value, $null) } else { $false }
            if ($k) { $k.Close() }
            if ($gone) { Write-Result 'OK' $text "exit $code, target not there" } else { Write-Result 'FAIL' $text "exit $code, target still there" }
        }
        elseif ($text -match '^\s*"?bcdedit(\.exe)?"?\s+/deletevalue\b' -and $code -eq 1) { Write-Result 'OK' $text 'exit 1 (value was not set)' }
        else { Write-Result 'FAIL' $text "exit $code" }
    }
    catch { }
    $global:LASTEXITCODE = $code
}

# powercfg: the same powercfg.exe call (its normal output returned as before), then one line for each call that changes
# something (set*valueindex, setactive, delete, duplicatescheme, changename, hibernate, ...) with its exit code and message
function powercfg {
    $exe = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    $out = @(& $exe @args 2>&1)
    $code = $LASTEXITCODE
    try {
        $verb = ([string]$args[0]).TrimStart('/', '-').ToLower()
        if ($verb -notin 'l', 'list', 'getactivescheme', 'q', 'query', 'a', 'availablesleepstates', 'aliases', 'energy', 'batteryreport') {
            $msg = (($out | ForEach-Object { [string]$_ }) -join ' ').Trim()
            if ($msg.Length -gt 200) { $msg = $msg.Substring(0, 200) + ' ...' }
            Write-Result $(if ($code -eq 0) { 'OK' } else { 'FAIL' }) ('powercfg ' + (($args | ForEach-Object { [string]$_ }) -join ' ')) ("exit $code" + $(if ($code -and $msg) { ": $msg" } else { '' }))
        }
    }
    catch { }
    $global:LASTEXITCODE = $code
    $out | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }
}

# a "reg add" command line (as the scripts write it, backticks included) -> the value it asks for, read back
function Test-RegAddCommand([string]$Command) {
    try {
        $t = $Command -replace '`', ''
        if ($t -notmatch 'reg(\.exe)?\s+add\s+"([^"]+)"\s+(/v\s+"([^"]*)"|/ve)\s+/t\s+(\w+)\s+/d\s+"([^"]*)"') { return }
        $key = $Matches[2]; $name = if ($Matches[3] -eq '/ve') { '(Default)' } else { $Matches[4] }; $type = $Matches[5].ToUpper(); $data = $Matches[6]
        $want = switch ($type) {
            'REG_DWORD' { [uint64]$(if ($data -like '0x*') { [Convert]::ToUInt32($data.Substring(2), 16) } else { [uint32]$data }) }
            'REG_QWORD' { [uint64]$(if ($data -like '0x*') { [Convert]::ToUInt64($data.Substring(2), 16) } else { [uint64]$data }) }
            'REG_BINARY' { , [byte[]]@(for ($i = 0; $i + 1 -lt $data.Length; $i += 2) { [Convert]::ToByte($data.Substring($i, 2), 16) }) }
            default { $data }
        }
        Test-RegValue $key $name $want "reg $key\$name"
    }
    catch { Write-Result 'INFO' $Command "not checked: $($_.Exception.Message)" }
}

# TrustedInstaller command -> the same command, then its errors and exit code written to $Done ("OK" or "FAIL ...").
# $Results: the path of this file, so the command's own cmd calls are logged too (left out when the file is not there).
function Get-TrustedCommand([string]$Command, [string]$Done, [string]$Results = '') {
    $load = if ($Results -and (Test-Path -LiteralPath $Results)) { ". '" + $Results.Replace("'", "''") + "'`n`$global:CullewieResultsSource = 'trusted'`n" } else { '' }
    $load + '$Error.Clear(); $global:LASTEXITCODE = 0' + "`n" + $Command + "`n" +
        '$r = @($Error | ForEach-Object { [string]$_ }); if ($LASTEXITCODE) { $r += "exit code $LASTEXITCODE" }' + "`n" +
        "Set-Content -LiteralPath '" + $Done.Replace("'", "''") + "' -Value `$(if (`$r.Count) { 'FAIL ' + ((`$r | Select-Object -Unique) -join ' | ') } else { 'OK' })"
}
function Write-TrustedResult([string]$Command, [string]$Done) {
    try {
        $what = 'trusted: ' + (($Command -replace '\s+', ' ').Trim())
        if ($what.Length -gt 300) { $what = $what.Substring(0, 300) + ' ...' }
        if (-not (Test-Path -LiteralPath $Done)) { Write-Result 'FAIL' $what 'did not finish in time'; return }
        $r = ([string](Get-Content -LiteralPath $Done -Raw -ErrorAction Stop)).Trim()
        if ($r -eq 'OK' -or $r -eq 'ok') { Write-Result 'OK' $what 'no error' } else { Write-Result 'FAIL' $what ($r -replace '^FAIL\s*', '') }
    }
    catch { }
}

# every error this script collected (also the hidden ones), with the script line; $Since: errors before this count are skipped
function Write-ErrorResults([int]$Since = 0) {
    try {
        $all = @($global:Error)
        [array]::Reverse($all)
        foreach ($e in ($all | Select-Object -Skip $Since)) {
            $at = ''
            try { if ($e.InvocationInfo -and $e.InvocationInfo.ScriptLineNumber) { $at = "line $($e.InvocationInfo.ScriptLineNumber): " + (($e.InvocationInfo.Line -replace '\s+', ' ').Trim()) } } catch { }
            if ($at.Length -gt 300) { $at = $at.Substring(0, 300) + ' ...' }
            Write-Result 'ERROR' $(if ($at) { $at } else { 'error' }) ([string]$e)
        }
    }
    catch { }
}
