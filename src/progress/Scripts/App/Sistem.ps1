# The app's Sistem page (dot-sourced by UI.ps1): this PC at a glance, then what the setup changed, read live now.
# Only reads; a value the setup would have set differently is marked, so a change made later (an update, another tool)
# shows up here.

$script:PageXaml['Sistem'] = @'
        <Grid x:Name="PageSistem" Margin="8,0,26,18" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
          <DockPanel Margin="2,4,0,14">
            <Button x:Name="SyRefresh" DockPanel.Dock="Right" Style="{StaticResource Soft}" Content="Yenile" VerticalAlignment="Center"/>
            <StackPanel>
              <TextBlock Text="Sistem" Style="{StaticResource PageTitle}"/>
              <TextBlock Text="Bu bilgisayar ve kurulumun yaptığı ayarlar, şu anki halleriyle." Style="{StaticResource PageSub}"/>
            </StackPanel>
          </DockPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,0,-14,0" Padding="0,0,14,0">
            <StackPanel>
              <Border Style="{StaticResource Glass}" Padding="22,18,22,8">
                <UniformGrid x:Name="SyInfo" Columns="3"/>
              </Border>
              <DockPanel Margin="2,22,2,10">
                <TextBlock x:Name="SyLastRun" DockPanel.Dock="Right" FontSize="12" Foreground="#7A8087"/>
                <TextBlock Text="KURULUMUN AYARLARI" Style="{StaticResource Section}"/>
              </DockPanel>
              <TextBlock x:Name="SyLoading" Text="Okunuyor…" Foreground="#7A8087" Margin="2,4,0,0"/>
              <UniformGrid x:Name="SyChecks" Columns="2" Margin="-5,0"/>
            </StackPanel>
          </ScrollViewer>
        </Grid>
'@

function Initialize-Sistem {
    $ui.SyRefresh.Add_Click({ Update-Sistem })
}
function Enter-Sistem([switch]$First) {
    if (-not $First) { return }
    $ui.SyLoading.Visibility = 'Visible'
    Invoke-Later { Update-Sistem }
}

# one cell of the PC card: a small caption, the value, a quieter line under it
function New-InfoCell([string]$Caption, [string]$Value, [string]$Sub) {
    $sp = New-Object Windows.Controls.StackPanel; $sp.Margin = Th 0 0 18 14
    $c = New-Object Windows.Controls.TextBlock; $c.Text = $Caption; $c.FontSize = 11; $c.FontWeight = 'SemiBold'; $c.Foreground = Br '#7A8087'
    $v = New-Object Windows.Controls.TextBlock; $v.Text = $(if ($Value) { $Value } else { '—' }); $v.FontSize = 14; $v.FontWeight = 'SemiBold'; $v.Margin = Th 0 5 0 0
    $v.TextTrimming = 'CharacterEllipsis'; $v.ToolTip = $Value
    [void]$sp.Children.Add($c); [void]$sp.Children.Add($v)
    if ($Sub) {
        $s = New-Object Windows.Controls.TextBlock; $s.Text = $Sub; $s.FontSize = 12; $s.Foreground = Br '#9AA0A6'; $s.Margin = Th 0 2 0 0; $s.TextTrimming = 'CharacterEllipsis'; $s.ToolTip = $Sub
        [void]$sp.Children.Add($s)
    }
    $sp
}
# one setting: a mark (as the setup left it / changed since / only information), its name, what it is now, a chip
function New-CheckRow($Check) {
    $b = New-Object Windows.Controls.Border
    $b.Style = $win.FindResource('Glass'); $b.CornerRadius = New-Object Windows.CornerRadius 14; $b.Padding = Th 14 9 14 9; $b.Margin = Th 5 0 5 8
    $dp = New-Object Windows.Controls.DockPanel
    # the mark sits on the name's line: at the top beside a detail, in the middle without one
    $mark = New-Object Windows.Controls.Grid; $mark.Width = 26
    if ($Check.Detail) { $mark.VerticalAlignment = 'Top'; $mark.Margin = Th 0 2 0 0 } else { $mark.VerticalAlignment = 'Center' }
    [void]$mark.Children.Add((New-StepIcon $(switch ($Check.Kind) { 'ok' { 'Pass' } 'warn' { 'Fail' } default { 'Info' } })))
    if ($Check.Kind -eq 'warn') { $mark.Children[0].Stroke = Br '#78C6F0'; $mark.Children[0].Data = [Windows.Media.Geometry]::Parse('M 7,2 V 8.5 M 7,11.5 V 12') }
    [Windows.Controls.DockPanel]::SetDock($mark, 'Left')
    $chip = New-Chip $Check.Value $(switch ($Check.Kind) { 'ok' { 'ok' } 'warn' { 'warn' } default { 'info' } })
    $chip.Margin = Th 10 0 0 0
    [Windows.Controls.DockPanel]::SetDock($chip, 'Right')
    $txt = New-Object Windows.Controls.StackPanel; $txt.VerticalAlignment = 'Center'
    $n = New-Object Windows.Controls.TextBlock; $n.Text = $Check.Name; $n.FontSize = 13.5; $n.Foreground = Br '#E3E6E9'
    [void]$txt.Children.Add($n)
    if ($Check.Detail) {
        $d = New-Object Windows.Controls.TextBlock; $d.Text = $Check.Detail; $d.FontSize = 12; $d.Foreground = Br '#858B92'; $d.TextWrapping = 'Wrap'; $d.Margin = Th 0 2 0 0
        [void]$txt.Children.Add($d)
    }
    [void]$dp.Children.Add($mark); [void]$dp.Children.Add($chip); [void]$dp.Children.Add($txt)
    $b.Child = $dp
    $b
}

# NVIDIA's own version number from the Windows driver version (32.0.15.9140 -> 591.40)
function ConvertTo-NvidiaVersion([string]$Version) {
    $d = $Version -replace '\D', ''
    if ($d.Length -lt 5) { return $Version }
    $n = $d.Substring($d.Length - 5)
    "$([int]$n.Substring(0, 3)).$($n.Substring(3))"
}
function Get-PcInfo {
    $cells = @()
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
        $boot = (Get-Date) - $os.LastBootUpTime
        $up = if ($boot.TotalDays -ge 1) { "$([int][math]::Floor($boot.TotalDays)) gün $($boot.Hours) sa" } else { "$($boot.Hours) sa $($boot.Minutes) dk" }
        $cells += , @('WINDOWS', ($os.Caption -replace '^Microsoft ', ''), "$($cv.DisplayVersion) · $($cv.CurrentBuild).$($cv.UBR) · $up açık")
    }
    catch { $cells += , @('WINDOWS', '', '') }
    try {
        $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
        # "AMD Ryzen 7 9800X3D 8-Core Processor" -> "AMD Ryzen 7 9800X3D" (the cores are on the line under it)
        $cpuName = ($cpu.Name -replace '\(R\)|\(TM\)|\b\d+-Core\b|\bProcessor\b|\bCPU\b|with Radeon.*$|@.*$', '' -replace '\s+', ' ').Trim()
        $cells += , @('İŞLEMCİ', $cpuName,"$($cpu.NumberOfCores) çekirdek · $($cpu.NumberOfLogicalProcessors) iş parçacığı")
    }
    catch { $cells += , @('İŞLEMCİ', '', '') }
    try {
        $mods = @(Get-CimInstance Win32_PhysicalMemory)
        $gb = [math]::Round(($mods | Measure-Object Capacity -Sum).Sum / 1GB)
        $speed = ($mods | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
        $cells += , @('BELLEK', "$gb GB", "$($mods.Count) modül$(if ($speed) { " · $speed MT/s" })")
    }
    catch { $cells += , @('BELLEK', '', '') }
    try {
        $gpu = @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -like 'PCI\*' }) | Select-Object -First 1
        $ver = if ($gpu.PNPDeviceID -like 'PCI\VEN_10DE*') { 'sürücü ' + (ConvertTo-NvidiaVersion $gpu.DriverVersion) } else { 'sürücü ' + $gpu.DriverVersion }
        $cells += , @('EKRAN KARTI', $gpu.Name, $ver)
        $script:SyDisplayMode = if ($gpu.CurrentHorizontalResolution) { "$($gpu.CurrentHorizontalResolution) × $($gpu.CurrentVerticalResolution) · $($gpu.CurrentRefreshRate) Hz" } else { '' }
    }
    catch { $cells += , @('EKRAN KARTI', '', '') }
    try {
        $id = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop | Where-Object Active | Select-Object -First 1
        $name = -join ($id.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })
        $make = -join ($id.ManufacturerName | Where-Object { $_ } | ForEach-Object { [char]$_ })
        $cells += , @('MONİTÖR', $(if ($make -and $name -notmatch "^$make") { "$make $name" } else { $name }), $script:SyDisplayMode)
    }
    catch { $cells += , @('MONİTÖR', '', $script:SyDisplayMode) }
    try {
        $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
        $cells += , @('SİSTEM DİSKİ', "$([math]::Round($c.FreeSpace / 1GB)) GB boş", "$([math]::Round($c.Size / 1GB)) GB içinde · $env:SystemDrive")
    }
    catch { $cells += , @('SİSTEM DİSKİ', '', '') }
    , $cells
}
# what the setup set, as it is now. Want: what the last full setup's mode would have left (off / store / xbox);
# without a setup run every row is only information
function Get-SetupChecks([string]$Apps) {
    $has = [bool]$Apps
    $list = @()
    # power plan
    $plan = ''
    # by its GUID (Power-Plan.ps1 always makes 99999999-...): the name was "cullewie powerplan" before CULLEWIE999
    $ours = $false
    try { $out = (& "$env:SystemRoot\System32\powercfg.exe" /getactivescheme) -join ' '; if ($out -match '\(([^)]+)\)') { $plan = $Matches[1] }; $ours = $out -match '99999999-9999-9999-9999-999999999999' } catch { }
    $list += [pscustomobject]@{ Name = 'Güç planı'; Value = $(if ($plan) { $plan } else { 'okunamadı' })
        Kind = $(if ($ours) { 'ok' } elseif ($has) { 'warn' } else { 'info' })
        Detail = $(if ($ours) { 'Düşük gecikme için kurulumun planı etkin.' } else { 'Kurulumun planı (CULLEWIE999) etkin değil.' }) }
    # Timer Resolution
    $svc = Get-Service -Name 'Set Timer Resolution Service' -ErrorAction SilentlyContinue
    $list += [pscustomobject]@{ Name = 'Timer Resolution'
        Value = $(if (-not $svc) { 'kurulu değil' } elseif ($svc.Status -eq 'Running') { 'çalışıyor' } else { 'durmuş' })
        Kind = $(if ($svc -and $svc.Status -eq 'Running') { 'ok' } elseif ($has) { 'warn' } else { 'info' })
        Detail = $(if ($svc) { "Hizmet, başlangıç: $(@{ Automatic = 'otomatik'; Manual = 'elle'; Disabled = 'kapalı' }[[string]$svc.StartType])." } else { 'Zamanlayıcı çözünürlüğünü sabitleyen hizmet.' }) }
    # Windows Update
    $wu = Get-Service -Name wuauserv -ErrorAction SilentlyContinue
    $wuText = if (-not $wu) { 'yok' } else { @{ Disabled = 'kapalı'; Manual = 'elle'; Automatic = 'açık' }[[string]$wu.StartType] }
    $wuWant = if ($Apps -eq 'off') { 'Disabled' } elseif ($has) { 'Manual' } else { '' }
    $list += [pscustomobject]@{ Name = 'Windows Update'; Value = $wuText
        Kind = $(if (-not $wuWant) { 'info' } elseif ($wu -and [string]$wu.StartType -eq $wuWant) { 'ok' } else { 'warn' })
        Detail = $(if ($Apps -eq 'off') { 'All-in, güncellemeleri kapatır.' } elseif ($has) { 'Yalnızca aylık güncelleme; yeni Windows sürümü ve sürücü gelmez.' } else { '' }) }
    # Microsoft Store, Xbox
    $store = [bool](Get-AppxPackage -Name Microsoft.WindowsStore -ErrorAction SilentlyContinue)
    $xbox = [bool](Get-AppxPackage -Name Microsoft.GamingApp -ErrorAction SilentlyContinue)
    $list += [pscustomobject]@{ Name = 'Microsoft Store'; Value = $(if ($store) { 'kurulu' } else { 'kaldırılmış' })
        Kind = $(if (-not $has) { 'info' } elseif ($store -eq ($Apps -ne 'off')) { 'ok' } else { 'warn' }); Detail = '' }
    $list += [pscustomobject]@{ Name = 'Xbox uygulaması'; Value = $(if ($xbox) { 'kurulu' } else { 'kaldırılmış' })
        Kind = $(if (-not $has) { 'info' } elseif ($xbox -eq ($Apps -eq 'xbox')) { 'ok' } else { 'warn' }); Detail = '' }
    # Defender (the setup keeps real-time protection on)
    $rt = $null
    try { $rt = (Get-MpComputerStatus -ErrorAction Stop).RealTimeProtectionEnabled } catch { }
    $list += [pscustomobject]@{ Name = 'Defender gerçek zamanlı koruma'; Value = $(if ($null -eq $rt) { 'okunamadı' } elseif ($rt) { 'açık' } else { 'kapalı' })
        Kind = $(if ($rt) { 'ok' } elseif ($has) { 'warn' } else { 'info' }); Detail = 'Kurulum Defender''ı hafifletir ama korumayı açık bırakır.' }
    # digital vibrance, kept by the sign-in task
    $task = Get-ScheduledTask -TaskName 'cullewie-vibrance' -ErrorAction SilentlyContinue
    $lvl = if ($task -and ([string]$task.Actions[0].Arguments -match '-Level (\d+)')) { $Matches[1] } else { '' }
    $list += [pscustomobject]@{ Name = 'Dijital canlılık'; Value = $(if ($lvl) { "%$lvl" } else { 'varsayılan' }); Kind = 'info'
        Detail = $(if ($lvl) { 'Her oturum açılışında yeniden uygulanır.' } else { 'Sürücünün kendi değeri; Ekran sayfasından değişir.' }) }
    # transparency (Tweaks.ps1 turns it off)
    $tp = (Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name EnableTransparency -ErrorAction SilentlyContinue).EnableTransparency
    $list += [pscustomobject]@{ Name = 'Saydamlık efektleri'; Value = $(if ($tp -eq 0) { 'kapalı' } else { 'açık' })
        Kind = $(if ($tp -eq 0) { 'ok' } elseif ($has) { 'warn' } else { 'info' }); Detail = 'Masaüstü efektleri, kurulumda kapatılır.' }
    , $list
}
function Update-Sistem {
    $ui.SyInfo.Children.Clear()
    foreach ($c in (Get-PcInfo)) { [void]$ui.SyInfo.Children.Add((New-InfoCell $c[0] $c[1] $c[2])) }
    $last = @(Get-Runs | Where-Object { $_.ModeKey -like 'full-*' }) | Select-Object -First 1
    $apps = if ($last) { $last.ModeKey.Substring(5) } else { '' }
    $ui.SyLastRun.Text = if ($last) { "Son kurulum: $(Format-When $last.Start) · $($last.Mode)" } else { 'Bu bilgisayarda kurulum çalışmamış' }
    $ui.SyChecks.Children.Clear()
    foreach ($c in (Get-SetupChecks $apps)) { [void]$ui.SyChecks.Children.Add((New-CheckRow $c)) }
    $ui.SyLoading.Visibility = 'Collapsed'
}
function Show-SistemSnapshot { Update-Sistem; Save-Shot '04-sistem.png' }
