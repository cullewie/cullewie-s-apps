# Read-only check of a finished setup (main release 7ee435e): every registry value Tweaks and Defender write, the
# .reg files left in ProgramData\Cullewie\Work, the AMD Software settings and the GPUs. Changes nothing.
# Results: %TEMP%\cullewie-check\check.log. Run: irm <raw url of this file> | iex
$b='https://raw.githubusercontent.com/cullewie/cullewie-s-apps'; $d="$env:TEMP\cullewie-check"; New-Item -ItemType Directory $d -Force | Out-Null
$global:CullewieResultsLog="$d\check.log"; Remove-Item $global:CullewieResultsLog -ErrorAction SilentlyContinue
. ([ScriptBlock]::Create((Invoke-WebRequest "$b/59fc354/src/progress/Scripts/Windows/Results.ps1" -UseBasicParsing).Content))
foreach ($f in 'Tweaks','Defender') {
  $global:CullewieResultsSource=$f
  $t=(Invoke-WebRequest "$b/7ee435e/src/progress/Scripts/Windows/$f.ps1" -UseBasicParsing).Content
  $ast=[Management.Automation.Language.Parser]::ParseInput($t,[ref]$null,[ref]$null)
  foreach ($c in $ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-Reg'},$true)) {
    $p=@{}; $e=$c.CommandElements
    for ($i=1;$i -lt $e.Count-1;$i++) { if ($e[$i] -is [Management.Automation.Language.CommandParameterAst]) { try { $p[$e[$i].ParameterName]=$e[$i+1].SafeGetValue() } catch { } } }
    if ($p.Path -and $p.Name -and $p.ContainsKey('Value')) { Test-RegValue $p.Path $p.Name $p.Value }
  }
  $t -split "`n" | Where-Object { $_ -match 'reg add' -and $_ -notmatch '\$' } | ForEach-Object { Test-RegAddCommand $_ }
}
$global:CullewieResultsSource='regfile'
Get-ChildItem "$env:ProgramData\Cullewie\Work\*.reg" | ForEach-Object { $x=Get-Content $_.FullName -Raw; if ($x -notmatch 'HKEY_LOCAL_MACHINE\\Settings') { Test-RegText $_.BaseName $x } }
$global:CullewieResultsSource='AMD'
foreach ($n in 'AutoUpdate=0','SystemTray=false','RSXBrowserUnavailable=true','AllowWebContent=false','CN_Hide_Toast_Notification=true','AnimationEffect=false') { $k,$v=$n -split '='; Test-RegValue 'HKCU:\Software\AMD\CN' $k $(if ($v -match '^\d+$') {[uint32]$v} else {$v}) }
Test-RegValue 'HKCU:\Software\AMD\AIM' 'LaunchBugTool' 0; Test-RegValue 'HKCU:\Software\AMD\DVR' 'HotkeysDisabled' 1; Test-RegValue 'HKCU:\Software\AMD\DVR' 'ShowRSOverlay' 'false'
$cls='HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
foreach ($a in Get-ChildItem $cls -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' -and (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).ProviderName -match 'Advanced Micro Devices' }) {
  $id=$a.PSChildName; Write-Result 'INFO' "AMD adapter $id" (Get-ItemProperty $a.PSPath).DriverDesc
  Test-RegValue $a.PSPath 'KMD_DeLagEnabled' 1 "$id Anti-Lag"
  Test-RegValue $a.PSPath 'IsAutoDefault' ([byte[]](0,0,0,0)) "$id IsAutoDefault"
  Test-RegValue $a.PSPath 'IsComponentControl' ([byte[]](15,0,0,0)) "$id IsComponentControl"
  foreach ($u in Get-ChildItem $a.PSPath -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq 'UMD' }) {
    Test-RegValue $u.PSPath 'VSyncControl' ([byte[]](0x30,0x00)) "$id VSync off"; Test-RegValue $u.PSPath 'TFQ' ([byte[]](0x32,0x00)) "$id Texture quality"
    Test-RegValue $u.PSPath 'Tessellation' ([byte[]](0x31,0x00)) "$id Tessellation"; Test-RegValue $u.PSPath 'Tessellation_OPTION' ([byte[]](0x32,0x00)) "$id Tessellation mode" }
  foreach ($w in Get-ChildItem $a.PSPath -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq 'power_v1' }) { Test-RegValue $w.PSPath 'abmlevel' ([byte[]](0,0,0,0)) "$id Vari-Bright off" }
}
Get-CimInstance Win32_VideoController | ForEach-Object { Write-Result 'INFO' "GPU $($_.Name)" "driver $($_.DriverVersion), $($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution) $($_.CurrentRefreshRate) Hz, status $($_.Status)" }
$r=Import-Csv $global:CullewieResultsLog -Delimiter "`t" -Header t,src,state,what,detail
$r | Group-Object src,state | Select-Object Count,Name | Format-Table -AutoSize | Out-String | Write-Host
$r | Where-Object { $_.state -ne 'OK' } | ForEach-Object { "$($_.src) $($_.state) $($_.what) = $($_.detail)" }
