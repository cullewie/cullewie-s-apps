# The app's Ekran page (dot-sourced by UI.ps1), in place of NVIDIA Control Panel's display pages.
#   scaling        NvAPI_DISP_SetDisplayConfig: the mode and who scales (NV_SCALING, table below); the driver updates
#                  Windows' own Scaling value itself. "Override the games' mode" is not on this page: it lives in
#                  ScalingConfig (DisplayDatabase\<monitor>, byte 11), which only SYSTEM may write (NVIDIA Control Panel)
#   brightness, contrast, gamma   NVIDIA Control Panel's own values (HKCU ...\NVTweak\Devices\<id>\Color: 100 = default,
#                  one unit = 2.5 %; gamma x100), applied when NVDisplay.ContainerLocalSystem starts again. The rows
#                  move 1 % and show the unit NVIDIA will apply next to the picked percent
#   digital vibrance  NvAPI_SetDVCLevelEx, 0..100 % like NVIDIA Control Panel; the driver forgets it at restart, so the
#                  sign-in task cullewie-vibrance sets it again (Vibrance.ps1)
# Every change is read back from the driver after it is written. A scaling change is undone unless it is kept within
# 15 seconds (a mode the display cannot show must not leave it black).

$script:PageXaml['Ekran'] = @'
        <Grid x:Name="PageEkran" Margin="8,0,26,18" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <StackPanel Margin="2,4,0,16">
            <TextBlock x:Name="EkTitle" Text="Ekran" Style="{StaticResource PageTitle}"/>
            <TextBlock x:Name="EkMonitor" Text="NVIDIA Denetim Masası'nın ekran ayarları, sürücüye yazılıp geri okunarak." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <TextBlock x:Name="EkLoading" Grid.Row="1" Text="Sürücüden okunuyor…" Foreground="#7A8087" Margin="2,0,0,0"/>
          <Border x:Name="EkEmpty" Grid.Row="1" Style="{StaticResource Glass}" Padding="22,18" VerticalAlignment="Top" Visibility="Collapsed">
            <StackPanel>
              <TextBlock Text="NVIDIA ekran kartı bulunamadı" FontSize="15" FontWeight="SemiBold"/>
              <TextBlock x:Name="EkEmptyText" Style="{StaticResource Hint}" Margin="0,6,0,0" FontSize="12.5"
                         Text="Bu sayfa NVIDIA sürücüsüyle çalışır. AMD kartlarda renk canlılığı kurulumun son adımında ayarlanır."/>
            </StackPanel>
          </Border>
          <Grid x:Name="EkBody" Grid.Row="1" Visibility="Collapsed">
            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="24"/><ColumnDefinition/></Grid.ColumnDefinitions>
            <StackPanel>
              <TextBlock Text="ÖLÇEKLEME" Style="{StaticResource Section}" Margin="2,0,0,8"/>
              <UniformGrid x:Name="EkTiles" Columns="2" Margin="-4,0">
                <RadioButton x:Name="EkT0" Style="{StaticResource Tile}" GroupName="ekmode">
                  <StackPanel>
                    <Border Width="92" Height="52" Background="#050505" CornerRadius="3"><Rectangle Width="69" Height="52" Fill="{StaticResource Frame}"/></Border>
                    <TextBlock Text="En boy oranı" FontSize="12" HorizontalAlignment="Center" Margin="0,8,0,0"/>
                  </StackPanel>
                </RadioButton>
                <RadioButton x:Name="EkT1" Style="{StaticResource Tile}" GroupName="ekmode">
                  <StackPanel>
                    <Border Width="92" Height="52" Background="#050505" CornerRadius="3"><Rectangle Width="92" Height="52" Fill="{StaticResource Frame}"/></Border>
                    <TextBlock Text="Tam ekran" FontSize="12" HorizontalAlignment="Center" Margin="0,8,0,0"/>
                  </StackPanel>
                </RadioButton>
                <RadioButton x:Name="EkT2" Style="{StaticResource Tile}" GroupName="ekmode">
                  <StackPanel>
                    <Border Width="92" Height="52" Background="#050505" CornerRadius="3"><Rectangle Width="61" Height="46" Fill="{StaticResource Frame}"/></Border>
                    <TextBlock Text="Ölçekleme yok" FontSize="12" HorizontalAlignment="Center" Margin="0,8,0,0"/>
                  </StackPanel>
                </RadioButton>
                <RadioButton x:Name="EkT3" Style="{StaticResource Tile}" GroupName="ekmode">
                  <StackPanel>
                    <Border Width="92" Height="52" Background="#050505" CornerRadius="3"><Rectangle Width="61" Height="46" Fill="{StaticResource Frame}"/></Border>
                    <TextBlock Text="Tamsayı" FontSize="12" HorizontalAlignment="Center" Margin="0,8,0,0"/>
                  </StackPanel>
                </RadioButton>
              </UniformGrid>
              <TextBlock x:Name="EkModeHint" Style="{StaticResource Hint}" Margin="2,8,2,0"/>
              <Grid Margin="0,18,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel VerticalAlignment="Center" Margin="2,0,14,0">
                  <TextBlock Text="Ölçeklemeyi kim yapıyor?" Foreground="#E3E6E9"/>
                  <TextBlock x:Name="EkWhoHint" Style="{StaticResource Hint}" Margin="0,3,0,0"/>
                </StackPanel>
                <Border Grid.Column="1" CornerRadius="17" Background="#40000000" BorderBrush="{StaticResource GlassRim}" BorderThickness="1" Padding="3" VerticalAlignment="Center">
                  <StackPanel Orientation="Horizontal">
                    <RadioButton x:Name="EkWGpu" Style="{StaticResource Seg}" GroupName="ekwho" Content="Ekran kartı"/>
                    <RadioButton x:Name="EkWDisp" Style="{StaticResource Seg}" GroupName="ekwho" Content="Monitör"/>
                  </StackPanel>
                </Border>
              </Grid>
            </StackPanel>
            <StackPanel Grid.Column="2">
              <TextBlock Text="RENK" Style="{StaticResource Section}" Margin="2,0,0,8"/>
              <TextBlock x:Name="EkColorHint" Style="{StaticResource Hint}" Margin="2,0,2,10" Visibility="Collapsed"/>
              <StackPanel x:Name="EkColorRows" Margin="0,4,0,0"/>
              <TextBlock Text="− / +, tekerlek ya da ok tuşu: tek adım · Shift + sürükle: hassas · çift tık: varsayılan" Foreground="#62686F" FontSize="11.5" Margin="4,6,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </Grid>

          <Border x:Name="EkFooter" Grid.Row="2" Style="{StaticResource Glass}" CornerRadius="20" Padding="18,6,6,6" Visibility="Collapsed">
            <DockPanel>
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                <Button x:Name="EkRevert" Style="{StaticResource Ghost}" Content="Geri al" Margin="0,0,6,0"/>
                <Button x:Name="EkApply" Style="{StaticResource Primary}" Content="Uygula"/>
                <Button x:Name="EkDone" Style="{StaticResource RimGo}" Content="Devam" Margin="8,0,0,0" MinWidth="110" Visibility="Collapsed"/>
              </StackPanel>
              <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                <Ellipse x:Name="EkDirtyDot" Width="7" Height="7" Fill="#78C6F0" Margin="2,0,9,0" VerticalAlignment="Center"/>
                <TextBlock x:Name="EkChanges" VerticalAlignment="Center"/>
              </StackPanel>
            </DockPanel>
          </Border>

          <!-- the steps of Uygula, then the scaling question -->
          <Grid x:Name="EkSheet" Grid.RowSpan="3" Background="#B30B0C0E" Margin="-8,0,-26,-18" Visibility="Collapsed">
            <Border Width="360" CornerRadius="20" Background="#F21B1D21" BorderBrush="{StaticResource GlassRim}" BorderThickness="1" Padding="22,20" VerticalAlignment="Center">
              <Grid>
                <StackPanel x:Name="EkStepsPanel">
                  <TextBlock x:Name="EkStepsTitle" Text="Uygulanıyor" FontSize="15" FontWeight="SemiBold"/>
                  <StackPanel x:Name="EkSteps" Margin="0,14,0,0"/>
                  <ProgressBar x:Name="EkStepBar" Style="{StaticResource Thin}" Minimum="0" Maximum="1" Value="0" Margin="0,14,0,0"/>
                  <Button x:Name="EkStepsClose" Style="{StaticResource Primary}" Content="Kapat" HorizontalAlignment="Right" Margin="0,18,0,0" Visibility="Collapsed"/>
                </StackPanel>
                <StackPanel x:Name="EkConfirmPanel" Visibility="Collapsed">
                  <TextBlock Text="Görüntü düzgün mü?" FontSize="15" FontWeight="SemiBold"/>
                  <TextBlock Style="{StaticResource Hint}" Margin="0,6,0,0" Text="Ölçekleme değişti. Onaylamazsan eski ayara dönülecek."/>
                  <TextBlock x:Name="EkCountdown" Margin="0,14,0,0" FontFamily="Cascadia Mono, Consolas" FontSize="12.5" Foreground="#C9CDD2"/>
                  <ProgressBar x:Name="EkCdBar" Style="{StaticResource Thin}" Minimum="0" Maximum="150" Value="150" Margin="0,8,0,0"/>
                  <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
                    <Button x:Name="EkConfirmRevert" Style="{StaticResource Ghost}" Content="Geri al" Margin="0,0,6,0"/>
                    <Button x:Name="EkKeep" Style="{StaticResource Primary}" Content="Koru"/>
                  </StackPanel>
                </StackPanel>
              </Grid>
            </Border>
          </Grid>
        </Grid>
'@

# ---------- what is where ----------
# mode: 0 aspect ratio, 1 full screen, 2 no scaling, 3 integer. NV_SCALING by mode and who scales (nvapi.h: *_TO_NATIVE
# = the GPU scales to the native timing, *_TO_CLOSEST = the closest timing the display takes, the display scales the rest)
$EkCodeOf = @{ '0|GPU' = 5; '0|Ekran' = 6; '1|GPU' = 2; '1|Ekran' = 1; '2|GPU' = 3; '2|Ekran' = 7; '3|GPU' = 8 }
$EkFromCode = @{ 5 = @(0, 'GPU'); 6 = @(0, 'Ekran'); 2 = @(1, 'GPU'); 1 = @(1, 'Ekran'); 3 = @(2, 'GPU'); 7 = @(2, 'Ekran'); 8 = @(3, 'GPU') }
$EkBrightNames = '3538946', '3538947', '3538948'   # red, green, blue: NVIDIA Control Panel writes the same value to all three
$EkContrastNames = '3538949', '3538950', '3538951'
$EkGammaNames = '3538952', '3538953', '3538954'
$EkColorService = 'NVDisplay.ContainerLocalSystem'
$EkVibranceTask = 'cullewie-vibrance'
# brightness and contrast move in 1 % steps, but NVIDIA keeps them as whole units of 2.5 % (100 = 50 %): the unit
# nearest to a percent is what the driver applies. The percent picked here is kept (HKCU\Software\cullewie\Panel) and
# shown again as long as NVIDIA's value is still its unit; changed elsewhere, NVIDIA's own value is shown
$EkPanelKey = 'HKCU:\Software\cullewie\Panel'
$script:EkDefs = @(
    @{ Key = 'B'; Label = 'Aydınlık';         Min = 0.0;  Max = 100.0; Def = 50.0; Step = 1.0;  Dec = $false; Unit = $true }
    @{ Key = 'C'; Label = 'Kontrast';         Min = 0.0;  Max = 100.0; Def = 50.0; Step = 1.0;  Dec = $false; Unit = $true }
    @{ Key = 'G'; Label = 'Gama';             Min = 0.30; Max = 2.80;  Def = 1.00; Step = 0.01; Dec = $true }
    @{ Key = 'V'; Label = 'Dijital canlılık'; Min = 0.0;  Max = 100.0; Def = 50.0; Step = 1.0;  Dec = $false }
)
$script:EkRows = @{}

# the monitor in use: its name, the DisplayDatabase key NVIDIA keeps for it (named after its EDID id and serial)
function Get-EkMonitor {
    $m = [pscustomobject]@{ Name = 'Ekran'; Mode = ''; ScalingKey = $null }
    try {
        $id = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop | Where-Object Active | Select-Object -First 1
        if ($id) {
            $name = -join ($id.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })
            $make = -join ($id.ManufacturerName | Where-Object { $_ } | ForEach-Object { [char]$_ })
            if ($name) { $m.Name = $(if ($make -and $name -notmatch "^$make") { "$make $name" } else { $name }) }
            $pnp = ($id.InstanceName -split '\\')[1]
            $serial = -join ($id.SerialNumberID | Where-Object { $_ } | ForEach-Object { [char]$_ })
            $keys = @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\State\DisplayDatabase' -ErrorAction SilentlyContinue |
                Where-Object { $_.PSChildName -like "$pnp*" -and $null -ne (Get-ItemProperty $_.PSPath -Name ScalingConfig -ErrorAction SilentlyContinue) })
            $hit = @($keys | Where-Object { $serial -and $_.PSChildName -like "*$serial*" }) + $keys | Select-Object -First 1
            if ($hit) {
                $b = (Get-ItemProperty $hit.PSPath -Name ScalingConfig).ScalingConfig
                if ($b.Length -ge 13 -and $b[0] -eq 0xDB) { $m.ScalingKey = $hit.PSPath }
            }
        }
    }
    catch { }
    try {
        # the NVIDIA card's mode, else the AMD card's (Web.ps1's display step works with both)
        $vc = @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -match '^PCI\\VEN_(10DE|1002)&' -and $_.CurrentHorizontalResolution }) |
            Sort-Object { $_.PNPDeviceID -notlike 'PCI\VEN_10DE&*' } | Select-Object -First 1
        if ($vc) { $m.Mode = "$($vc.CurrentHorizontalResolution) × $($vc.CurrentVerticalResolution) · $($vc.CurrentRefreshRate) Hz" }
    }
    catch { }
    $m
}
# NVIDIA Control Panel's color values; $null when it never saved any (its device id is not known before that)
function Get-EkColorKey {
    Get-ChildItem 'HKCU:\Software\NVIDIA Corporation\Global\NVTweak\Devices' -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.PSPath 'Color' } | Where-Object { Test-Path $_ } | Select-Object -First 1
}
function Read-EkDword([string]$Key, [string]$Name, [int]$Default) {
    $v = (Get-Item $Key).GetValue($Name)
    if ($null -eq $v) { $Default } else { [int]$v }
}
function ConvertTo-ColorUnit([double]$Percent) { [int][math]::Round(100 + ($Percent - 50) * 0.4) }
function ConvertFrom-ColorUnit([int]$Unit) { 50.0 + ($Unit - 100) * 2.5 }
function Read-EkColor {
    $b = Read-EkDword $script:EkColorKey $EkBrightNames[0] 100
    $c = Read-EkDword $script:EkColorKey $EkContrastNames[0] 100
    $g = Read-EkDword $script:EkColorKey $EkGammaNames[0] 100
    $r = @{ B = ConvertFrom-ColorUnit $b; C = ConvertFrom-ColorUnit $c; G = $g / 100.0 }
    $kept = Get-ItemProperty $EkPanelKey -ErrorAction SilentlyContinue
    foreach ($p in @(@('B', 'Brightness', $b), @('C', 'Contrast', $c))) {
        $v = if ($kept) { $kept.($p[1]) } else { $null }
        if ($null -ne $v -and [int]$v -ge 0 -and [int]$v -le 100 -and (ConvertTo-ColorUnit ([int]$v)) -eq $p[2]) { $r[$p[0]] = [double][int]$v }
    }
    $r
}
# the override switch, as NVIDIA Control Panel saved it: byte 11 of ScalingConfig. Only SYSTEM may write that key
# (administrators read it), so the page shows the switch and leaves changing it to NVIDIA Control Panel
function Get-EkScalingBytes { if ($script:EkMonitorInfo.ScalingKey) { [byte[]](Get-ItemProperty $script:EkMonitorInfo.ScalingKey -Name ScalingConfig).ScalingConfig } else { $null } }
# everything as the driver has it now
function Read-EkState {
    $s = @{ Mode = 1; Who = 'GPU'; Code = -1; Override = $false; B = 50.0; C = 50.0; G = 1.0; V = 50.0 }
    $script:EkHas = @{ Scaling = $false; Override = $false; Color = $false; Vibrance = $false }
    try {
        $s.Code = [NvPanel]::GetScaling()
        if ($EkFromCode.ContainsKey($s.Code)) { $s.Mode = $EkFromCode[$s.Code][0]; $s.Who = $EkFromCode[$s.Code][1] }
        $script:EkHas.Scaling = $true
    }
    catch { }
    $bytes = Get-EkScalingBytes
    if ($bytes) { $s.Override = $bytes[10] -eq 1; $script:EkHas.Override = $true }
    $script:EkColorKey = Get-EkColorKey
    if ($script:EkColorKey) {
        $c = Read-EkColor
        $s.B = $c.B; $s.C = $c.C; $s.G = $c.G
        $script:EkHas.Color = $true
    }
    try {
        $v = [NvPanel]::GetVibrance()
        if ($v[0] -eq 0) { $s.V = [double]$v[1]; $script:EkHas.Vibrance = $true }
    }
    catch { }
    $s
}

# ---------- color rows: the row itself is the slider ----------
function Update-EkRow($r) {
    $d = $r.Def; $w = $r.Track.ActualWidth
    $r.Val.Text = if ($d.Dec) { $r.Value.ToString('0.00', $inv) } else { '%' + $r.Value.ToString('0.#', $tr) }
    $r.Dot.Visibility = if ([math]::Abs($r.Value - $script:EkSaved[$d.Key]) -gt 1e-9) { 'Visible' } else { 'Collapsed' }
    if ($d.Unit) {
        # what NVIDIA will really apply, when it is not the picked percent
        $applied = ConvertFrom-ColorUnit (ConvertTo-ColorUnit $r.Value)
        $r.Note.Text = if ([math]::Abs($applied - $r.Value) -gt 1e-9) { 'NVIDIA: %' + $applied.ToString('0.#', $tr) } else { '' }
    }
    if ($w -le 0) { return }
    $x = ($r.Value - $d.Min) / ($d.Max - $d.Min) * $w
    $dx = ($d.Def - $d.Min) / ($d.Max - $d.Min) * $w
    $r.Fill.Width = [math]::Max(0.0, $x)
    $r.Tick.Margin = Th $dx 0 0 0
    $r.Line.Margin = Th ([math]::Max(0.0, [math]::Min($w - 2.0, $x - 1.0))) 0 0 0
}
# bounds always as [double]: [math]::Min(1, 0.62) picks Min(int, int) in PowerShell and gives 1
function Set-EkRowValue($r, [double]$v, [switch]$Quiet) {
    $d = $r.Def
    $v = [math]::Max([double]$d.Min, [math]::Min([double]$d.Max, $v))
    $v = [math]::Round([double]$d.Min + [math]::Round(($v - $d.Min) / $d.Step) * $d.Step, 2)   # whole steps only
    $r.Value = $v; Update-EkRow $r
    if (-not $Quiet) { Update-EkState }
}
function Set-EkFromMouse($r, [double]$px) {
    $w = $r.Track.ActualWidth; if ($w -le 0) { return }
    $t = [math]::Max(0.0, [math]::Min(1.0, $px / $w))
    Set-EkRowValue $r ([double]$r.Def.Min + $t * ($r.Def.Max - $r.Def.Min))
}
function Step-EkRow([string]$Key, [double]$Count) { $r = $script:EkRows[$Key]; Set-EkRowValue $r ($r.Value + $Count * $r.Def.Step) }
function New-EkRows {
    $ui.EkColorRows.Children.Clear(); $script:EkRows = @{}
    foreach ($d in $script:EkDefs) {
        $b = New-Object Windows.Controls.Border
        $b.Height = 42; $b.CornerRadius = New-Object Windows.CornerRadius 21; $b.Background = $win.FindResource('GlassFill'); $b.BorderBrush = $win.FindResource('GlassRim')
        $b.BorderThickness = Th 1 1 1 1; $b.Margin = Th 0 0 0 8; $b.Cursor = [Windows.Input.Cursors]::SizeWE
        $b.Focusable = $true; $b.FocusVisualStyle = $null; $b.ClipToBounds = $true; $b.Tag = $d.Key
        $g = New-Object Windows.Controls.Grid
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::Auto
        $g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition)); $g.ColumnDefinitions.Add($c1)
        $trk = New-Object Windows.Controls.Grid; $trk.ClipToBounds = $true
        $fill = New-Object Windows.Shapes.Rectangle; $fill.HorizontalAlignment = 'Left'; $fill.Fill = $win.FindResource('LiquidFill')
        $tick = New-Object Windows.Shapes.Rectangle; $tick.HorizontalAlignment = 'Left'; $tick.Width = 1; $tick.Height = 14; $tick.Fill = Br '#40FFFFFF'
        $line = New-Object Windows.Shapes.Rectangle; $line.HorizontalAlignment = 'Left'; $line.Width = 2; $line.Fill = $yellow
        $glow = New-Object Windows.Media.Effects.DropShadowEffect; $glow.Color = [Windows.Media.Color]::FromRgb(245, 196, 0); $glow.BlurRadius = 10; $glow.ShadowDepth = 0; $glow.Opacity = 0.8; $line.Effect = $glow
        $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'; $sp.Margin = Th 18 0 0 0; $sp.VerticalAlignment = 'Center'; $sp.IsHitTestVisible = $false
        $lab = New-Object Windows.Controls.TextBlock; $lab.Text = $d.Label; $lab.Foreground = Br '#D3D7DB'
        $dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 6; $dot.Height = 6; $dot.Fill = $yellow; $dot.Margin = Th 8 1 0 0; $dot.VerticalAlignment = 'Center'
        $note = New-Object Windows.Controls.TextBlock; $note.Foreground = Br '#6E747B'; $note.FontSize = 11.5; $note.Margin = Th 10 1 0 0; $note.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($lab); [void]$sp.Children.Add($dot); [void]$sp.Children.Add($note)
        foreach ($c in $fill, $tick, $line, $sp) { [void]$trk.Children.Add($c) }
        $ctl = New-Object Windows.Controls.Border; $ctl.BorderBrush = Br '#1FFFFFFF'; $ctl.BorderThickness = Th 1 0 0 0
        $ctl.Background = [Windows.Media.Brushes]::Transparent; $ctl.Padding = Th 4 0 8 0; $ctl.Cursor = [Windows.Input.Cursors]::Arrow
        [Windows.Controls.Grid]::SetColumn($ctl, 1)
        $val = New-Object Windows.Controls.TextBlock; $val.VerticalAlignment = 'Center'; $val.TextAlignment = 'Center'; $val.Width = 52
        $val.FontFamily = $mono; $val.FontSize = 12.5
        $minus = New-Object Windows.Controls.Primitives.RepeatButton; $minus.Style = $win.FindResource('Step'); $minus.Content = '−'; $minus.Tag = $d.Key
        $plus = New-Object Windows.Controls.Primitives.RepeatButton; $plus.Style = $win.FindResource('Step'); $plus.Content = '+'; $plus.Tag = $d.Key
        $minus.Add_Click({ param($s, $e) Step-EkRow $s.Tag -1 })
        $plus.Add_Click({ param($s, $e) Step-EkRow $s.Tag 1 })
        $right = New-Object Windows.Controls.StackPanel; $right.Orientation = 'Horizontal'; $right.VerticalAlignment = 'Center'
        foreach ($c in $minus, $val, $plus) { [void]$right.Children.Add($c) }
        $ctl.Child = $right
        [void]$g.Children.Add($trk); [void]$g.Children.Add($ctl)
        $b.Child = $g
        $script:EkRows[$d.Key] = @{ Def = $d; Border = $b; Track = $trk; Fill = $fill; Tick = $tick; Line = $line; Dot = $dot; Note = $note; Val = $val; Value = [double]$script:EkSaved[$d.Key] }

        $b.Add_MouseLeftButtonDown({ param($s, $e)
            $r = $script:EkRows[$s.Tag]; $p = $e.GetPosition($r.Track).X
            if ($p -gt $r.Track.ActualWidth) { return }          # the - / + part
            if ($e.ClickCount -eq 2) { Set-EkRowValue $r $r.Def.Def; return }
            [void]$s.Focus(); [void]$s.CaptureMouse()
            Set-EkFromMouse $r $p; $script:EkAcc = $r.Value; $script:EkLastX = $p })
        $b.Add_MouseMove({ param($s, $e)
            if (-not $s.IsMouseCaptured) { return }
            $r = $script:EkRows[$s.Tag]; $p = $e.GetPosition($r.Track).X; $d = $r.Def
            if ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift) {
                # fine: ten times slower, kept unrounded between moves
                $script:EkAcc += ($p - $script:EkLastX) / $r.Track.ActualWidth * ($d.Max - $d.Min) / 10.0
                $script:EkAcc = [math]::Max([double]$d.Min, [math]::Min([double]$d.Max, $script:EkAcc))
                Set-EkRowValue $r $script:EkAcc
            }
            else { Set-EkFromMouse $r $p; $script:EkAcc = $r.Value }
            $script:EkLastX = $p })
        $b.Add_MouseLeftButtonUp({ param($s, $e) $s.ReleaseMouseCapture() })
        $b.Add_MouseWheel({ param($s, $e) Step-EkRow $s.Tag ([math]::Sign($e.Delta)); $e.Handled = $true })
        $b.Add_KeyDown({ param($s, $e)
            $n = if ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift) { 10 } else { 1 }
            if ($e.Key -eq 'Left' -or $e.Key -eq 'Down') { Step-EkRow $s.Tag (-$n); $e.Handled = $true }
            elseif ($e.Key -eq 'Right' -or $e.Key -eq 'Up') { Step-EkRow $s.Tag $n; $e.Handled = $true } })
        $b.Add_GotKeyboardFocus({ param($s, $e) $s.BorderBrush = Br '#8CFFFFFF' })
        $b.Add_LostKeyboardFocus({ param($s, $e) $s.BorderBrush = $win.FindResource('GlassRim') })
        $b.Add_SizeChanged({ param($s, $e)
            # the fill stays inside the pill
            $s.Clip = New-Object Windows.Media.RectangleGeometry (New-Object Windows.Rect 0, 0, $s.ActualWidth, $s.ActualHeight), 21, 21
            Update-EkRow $script:EkRows[$s.Tag] })
        [void]$ui.EkColorRows.Children.Add($b)
    }
}

# ---------- state on screen ----------
function Get-EkMode { for ($i = 0; $i -lt 4; $i++) { if ($ui["EkT$i"].IsChecked) { return $i } }; 1 }
function Get-EkWho { if ($ui.EkWDisp.IsChecked) { 'Ekran' } else { 'GPU' } }
function Get-EkWanted {
    @{ Mode = Get-EkMode; Who = Get-EkWho; Override = $script:EkSaved.Override
       B = $script:EkRows.B.Value; C = $script:EkRows.C.Value; G = $script:EkRows.G.Value; V = $script:EkRows.V.Value }
}
function Test-EkDiff($a, $b, [string]$k) { if ($k -in 'B', 'C', 'G', 'V') { [math]::Abs([double]$a[$k] - [double]$b[$k]) -gt 1e-9 } else { $a[$k] -ne $b[$k] } }
function Test-EkScalingChanged($w) { (Test-EkDiff $w $script:EkSaved 'Mode') -or (Test-EkDiff $w $script:EkSaved 'Who') }
function Update-EkState {
    if (-not $script:EkSaved) { return }
    $mode = Get-EkMode
    # integer scaling is done by the GPU only
    $ui.EkWDisp.IsEnabled = $script:EkHas.Scaling -and $mode -ne 3
    if ($mode -eq 3 -and $ui.EkWDisp.IsChecked) { $ui.EkWGpu.IsChecked = $true }
    $who = Get-EkWho
    $ui.EkModeHint.Text = if (-not $script:EkHas.Scaling) { 'Ölçekleme sürücüden okunamadı; bu bölüm kapalı.' }
        elseif ($script:EkSaved.Code -ge 0 -and -not $EkFromCode.ContainsKey($script:EkSaved.Code) -and -not (Test-EkScalingChanged (Get-EkWanted))) { "Sürücü şu an bu listede olmayan bir ölçeklemede (kod $($script:EkSaved.Code))." }
        else { @(
            '4:3 görüntü korunur, iki yanda siyah bant kalır.',
            'Görüntü tüm ekranı doldurur; 4:3 oyunlar yatayda gerilir.',
            'Görüntü gerçek boyutunda ortada durur, çevresi siyah kalır.',
            'Görüntüyü yalnızca tam katlarla büyütür; sığmayan kısım siyah kalır.')[$mode] }
    $ui.EkWhoHint.Text = if ($mode -eq 3) { 'Tamsayı ölçeklemeyi yalnızca ekran kartı yapabilir.' }
        elseif ($who -eq 'Ekran') { 'Görüntüyü monitör kendi ölçekler.' }
        else { 'Görüntüyü ekran kartı ölçekler; sonuç her monitörde aynıdır.' }
    $w = Get-EkWanted; $n = 0
    foreach ($k in 'Mode', 'Who', 'Override', 'B', 'C', 'G', 'V') { if (Test-EkDiff $w $script:EkSaved $k) { $n++ } }
    if ($n -eq 0) {
        $ui.EkDirtyDot.Visibility = 'Collapsed'; $ui.EkChanges.Text = 'Tüm ayarlar uygulanmış'; $ui.EkChanges.Foreground = Br '#6E747B'
        $ui.EkRevert.Visibility = 'Collapsed'; $ui.EkApply.IsEnabled = $false
    }
    else {
        $busy = Test-SetupBusy
        $ui.EkDirtyDot.Visibility = 'Visible'
        $ui.EkChanges.Text = if ($busy) { 'Kurulum sürerken uygulanamaz' } elseif ($n -eq 1) { '1 değişiklik uygulanmadı' } else { "$n değişiklik uygulanmadı" }
        $ui.EkChanges.Foreground = Br '#D3D7DB'; $ui.EkRevert.Visibility = 'Visible'; $ui.EkApply.IsEnabled = -not $busy
    }
}
# the screen shows $State (the saved one, after a read or a revert)
function Show-EkState($State) {
    $script:EkLoadingState = $true
    $ui["EkT$($State.Mode)"].IsChecked = $true
    if ($State.Who -eq 'Ekran') { $ui.EkWDisp.IsChecked = $true } else { $ui.EkWGpu.IsChecked = $true }
    foreach ($k in 'B', 'C', 'G', 'V') { Set-EkRowValue $script:EkRows[$k] $State[$k] -Quiet }
    $script:EkLoadingState = $false
    Update-EkState
}
function Set-EkAvailability {
    $ui.EkTiles.IsEnabled = $script:EkHas.Scaling; $ui.EkWGpu.IsEnabled = $script:EkHas.Scaling
    foreach ($k in 'B', 'C', 'G') { $script:EkRows[$k].Border.IsEnabled = $script:EkHas.Color; $script:EkRows[$k].Border.Opacity = $(if ($script:EkHas.Color) { 1 } else { 0.4 }) }
    $script:EkRows.V.Border.IsEnabled = $script:EkHas.Vibrance; $script:EkRows.V.Border.Opacity = $(if ($script:EkHas.Vibrance) { 1 } else { 0.4 })
    if (-not $script:EkHas.Color) {
        $ui.EkColorHint.Text = 'Aydınlık, kontrast ve gama, NVIDIA Denetim Masası''nda bir kez renk ayarı kaydedilince açılır: Ekran > Masaüstü renk ayarlarını yap > Uygula.'
        $ui.EkColorHint.Visibility = 'Visible'
    }
}

# ---------- writing ----------
function Write-EkColor($w) {
    $vals = @{ B = ConvertTo-ColorUnit $w.B; C = ConvertTo-ColorUnit $w.C; G = [int][math]::Round($w.G * 100) }
    foreach ($n in $EkBrightNames) { Set-ItemProperty $script:EkColorKey -Name $n -Value $vals.B -Type DWord }
    foreach ($n in $EkContrastNames) { Set-ItemProperty $script:EkColorKey -Name $n -Value $vals.C -Type DWord }
    foreach ($n in $EkGammaNames) { Set-ItemProperty $script:EkColorKey -Name $n -Value $vals.G -Type DWord }
    Set-ItemProperty $script:EkColorKey -Name 'NvCplGammaSet' -Value 1 -Type DWord
    New-Item -Path $EkPanelKey -Force -ErrorAction SilentlyContinue | Out-Null
    Set-ItemProperty $EkPanelKey -Name Brightness -Value ([int]$w.B) -Type DWord
    Set-ItemProperty $EkPanelKey -Name Contrast -Value ([int]$w.C) -Type DWord
}
# the sign-in task keeps the level; at 50 % (the driver's default) it is not needed. Its script is a copy in a folder
# only administrators write (the task runs elevated)
function Save-EkVibranceTask([int]$Percent) {
    Unregister-ScheduledTask -TaskName $EkVibranceTask -Confirm:$false -ErrorAction SilentlyContinue
    if ($Percent -eq 50) { return }
    $dir = Join-Path $env:ProgramData 'cullewie'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $copy = Join-Path $dir 'Vibrance.ps1'
    Copy-Item -LiteralPath (Join-Path $script:AppRoot 'Scripts\App\Vibrance.ps1') -Destination $copy -Force
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$ps`" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$copy`" -Level $Percent"
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $EkVibranceTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
}
# writes the scaling as wanted; returns '' or the problem
function Write-EkScaling($w) {
    $code = $EkCodeOf["$($w.Mode)|$($w.Who)"]
    if (Test-EkScalingChanged $w) {
        $rc = [NvPanel]::SetScaling($code)
        if ($rc -ne 0) { return "Sürücü bu ölçeklemeyi kabul etmedi (NVAPI $rc)." }
        if ([NvPanel]::GetScaling() -ne $code) { return 'Sürücü ölçeklemeyi yazdı ama geri okununca farklı çıktı.' }
    }
    ''
}
function Undo-EkScaling {
    try { if ($script:EkSaved.Code -gt 0 -and [NvPanel]::GetScaling() -ne $script:EkSaved.Code) { [void][NvPanel]::SetScaling($script:EkSaved.Code) } } catch { }
}

# ---------- the steps of Uygula ----------
function Set-EkStep([int]$I, [string]$State, [string]$Note = '') {
    $s = $script:EkSteps[$I]; $s.Host.Children.Clear(); [void]$s.Host.Children.Add((New-StepIcon $State))
    $s.Text.Text = switch ($State) { 'done' { $s.Done } 'fail' { $(if ($Note) { $Note } else { $s.Doing.TrimEnd('…') + ': olmadı' }) } default { $s.Doing } }
    $s.Text.Foreground = switch ($State) { 'done' { Br '#A9AFB5' } 'fail' { $script:red } 'active' { Br '#F2F3F4' } default { Br '#6E747B' } }
}
function Initialize-EkSteps($List) {
    $ui.EkSteps.Children.Clear(); $script:EkSteps = @()
    foreach ($it in $List) {
        $dp = New-Object Windows.Controls.DockPanel; $dp.Margin = Th 0 0 0 9
        $h = New-Object Windows.Controls.Grid; $h.Width = 24; $h.HorizontalAlignment = 'Left'; $h.VerticalAlignment = 'Top'; $h.Margin = Th 0 2 0 0
        $t = New-Object Windows.Controls.TextBlock; $t.VerticalAlignment = 'Center'; $t.TextWrapping = 'Wrap'
        [Windows.Controls.DockPanel]::SetDock($h, 'Left'); [void]$dp.Children.Add($h); [void]$dp.Children.Add($t)
        [void]$ui.EkSteps.Children.Add($dp)
        $script:EkSteps += @{ Host = $h; Text = $t; Id = $it[0]; Doing = $it[1]; Done = $it[2] }
    }
    for ($i = 0; $i -lt $script:EkSteps.Count; $i++) { Set-EkStep $i 'pending' }
    $ui.EkStepBar.BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty, $null); $ui.EkStepBar.Value = 0
}
function Set-EkStepBar([double]$Frac) {
    $a = New-Object Windows.Media.Animation.DoubleAnimation $Frac, ([Windows.Duration][TimeSpan]::FromMilliseconds(250))
    $ui.EkStepBar.BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty, $a)
}
function Get-EkStepList($w) {
    $list = @()
    $colorChanged = (Test-EkDiff $w $script:EkSaved 'B') -or (Test-EkDiff $w $script:EkSaved 'C') -or (Test-EkDiff $w $script:EkSaved 'G')
    if (Test-EkScalingChanged $w) { $list += , @('scale', 'Ölçekleme yazılıyor…', 'Ölçekleme yazıldı') }
    if ($colorChanged) {
        $list += , @('color', 'Renk ayarları yazılıyor…', 'Renk ayarları yazıldı')
        $list += , @('service', 'NVIDIA servisi yeniden başlatılıyor…', 'NVIDIA servisi yeniden başladı')
    }
    # the service restart may bring back an older level, so vibrance is set after it whenever the service restarts
    if ((Test-EkDiff $w $script:EkSaved 'V') -or ($colorChanged -and $script:EkHas.Vibrance)) { $list += , @('vib', 'Dijital canlılık ayarlanıyor…', 'Dijital canlılık ayarlandı') }
    $list += , @('verify', 'Sürücüden geri okunuyor…', 'Değerler doğrulandı')
    , $list
}
# one step; '' = done, 'wait' = ask again on the next tick, anything else = the problem
function Invoke-EkStep([string]$Id) {
    $w = $script:EkWant
    switch ($Id) {
        'scale' { return (Write-EkScaling $w) }
        'color' {
            Write-EkColor $w
            $back = Read-EkColor
            if ((Test-EkDiff $back $w 'B') -or (Test-EkDiff $back $w 'C') -or (Test-EkDiff $back $w 'G')) { return 'Renk değerleri kayda yazılamadı.' }
            return ''
        }
        'service' {
            if (-not $script:EkSvc) {
                $script:EkSvc = Start-Process -FilePath $ps -ArgumentList @('-NoLogo', '-NoProfile', '-Command', "Restart-Service -Name $EkColorService -Force") -WindowStyle Hidden -PassThru
                return 'wait'
            }
            if (-not $script:EkSvc.HasExited) { return 'wait' }
            $script:EkSvc = $null
            if ((Get-Service $EkColorService -ErrorAction SilentlyContinue).Status -ne 'Running') { return 'NVIDIA servisi yeniden başlamadı.' }
            return ''
        }
        'vib' {
            $rc = [NvPanel]::SetVibrance([int]$w.V)
            if ($rc -ne 0) { return "Dijital canlılık ayarlanamadı (NVAPI $rc)." }
            try { Save-EkVibranceTask ([int]$w.V) } catch { return 'Dijital canlılık ayarlandı ama oturum açılışı görevi kurulamadı.' }
            return ''
        }
        'verify' {
            $now = Read-EkState
            $bad = @(foreach ($k in 'Mode', 'Who', 'Override', 'B', 'C', 'G', 'V') { if (Test-EkDiff $now $w $k) { $k } })
            $script:EkReadBack = $now
            if ($bad.Count) {
                $names = @{ Mode = 'ölçekleme modu'; Who = 'ölçeklemeyi yapan'; Override = 'geçersiz kılma'; B = 'aydınlık'; C = 'kontrast'; G = 'gama'; V = 'dijital canlılık' }
                return 'Geri okunan değer farklı: ' + (($bad | ForEach-Object { $names[$_] }) -join ', ') + '.'
            }
            return ''
        }
    }
}
function Show-EkConfirm {
    $ui.EkStepsPanel.Visibility = 'Collapsed'; $ui.EkConfirmPanel.Visibility = 'Visible'
    $script:EkLeft = 150
    $script:EkCd = New-Object Windows.Threading.DispatcherTimer; $script:EkCd.Interval = [TimeSpan]::FromMilliseconds(100)
    $script:EkCd.Add_Tick({
        $script:EkLeft--
        $ui.EkCountdown.Text = "$([math]::Ceiling($script:EkLeft / 10.0)) sn içinde eski ayara dönülecek"
        $ui.EkCdBar.Value = $script:EkLeft
        if ($script:EkLeft -le 0) { Close-EkConfirm $false }
    })
    $ui.EkCountdown.Text = '15 sn içinde eski ayara dönülecek'; $ui.EkCdBar.Value = 150; $script:EkCd.Start()
}
function Close-EkConfirm([bool]$Keep) {
    $script:EkCd.Stop(); $ui.EkSheet.Visibility = 'Collapsed'
    if ($Keep) { $script:EkSaved = $script:EkReadBack; Show-EkState $script:EkSaved; Show-Toast 'Uygulandı ve doğrulandı' }
    else {
        Undo-EkScaling
        $script:EkSaved = Read-EkState; Show-EkState $script:EkSaved
        Show-Toast 'Ölçekleme eski ayara döndü'
    }
}

# ---------- the page ----------
function Initialize-Ekran {
    foreach ($t in 'EkT0', 'EkT1', 'EkT2', 'EkT3', 'EkWGpu', 'EkWDisp') { $ui[$t].Add_Checked({ if (-not $script:EkLoadingState) { Update-EkState } }) }
    $ui.EkRevert.Add_Click({ Show-EkState $script:EkSaved })
    $ui.EkKeep.Add_Click({ Close-EkConfirm $true })
    $ui.EkConfirmRevert.Add_Click({ Close-EkConfirm $false })
    $ui.EkStepsClose.Add_Click({ $ui.EkSheet.Visibility = 'Collapsed' })
    $ui.EkApply.Add_Click({
        if (Test-SetupBusy) { return }
        if ($Demo) { Show-Toast 'Önizleme: hiçbir ayar yazılmadı'; return }
        $script:EkWant = Get-EkWanted
        # only a new mode or scaler changes the picture now, so only that asks "Görüntü düzgün mü?"
        $script:EkScalingChanged = Test-EkScalingChanged $script:EkWant
        $script:EkFailed = @()
        $script:EkSvc = $null
        Initialize-EkSteps (Get-EkStepList $script:EkWant)
        $ui.EkStepsTitle.Text = 'Uygulanıyor'; $ui.EkStepsClose.Visibility = 'Collapsed'
        $ui.EkStepsPanel.Visibility = 'Visible'; $ui.EkConfirmPanel.Visibility = 'Collapsed'; $ui.EkSheet.Visibility = 'Visible'
        $script:EkSi = 0; Set-EkStep 0 'active'
        $script:EkRun = New-Object Windows.Threading.DispatcherTimer; $script:EkRun.Interval = [TimeSpan]::FromMilliseconds(350)
        $script:EkRun.Add_Tick({
            $step = $script:EkSteps[$script:EkSi]
            $res = try { Invoke-EkStep $step.Id } catch { "Hata: $($_.Exception.Message)" }
            if ($res -eq 'wait') { return }
            if ($res) { Set-EkStep $script:EkSi 'fail' $res; $script:EkFailed += $step.Id } else { Set-EkStep $script:EkSi 'done' }
            $script:EkSi++
            Set-EkStepBar ($script:EkSi / $script:EkSteps.Count)
            if ($script:EkSi -lt $script:EkSteps.Count) { Set-EkStep $script:EkSi 'active'; return }
            $script:EkRun.Stop()
            if (-not $script:EkReadBack -or $script:EkFailed.Count) {
                # something did not take: show what the driver really has now
                if ($script:EkFailed -contains 'scale') { Undo-EkScaling }
                $script:EkSaved = Read-EkState; Show-EkState $script:EkSaved
                $ui.EkStepsTitle.Text = 'Bazı ayarlar uygulanamadı'; $ui.EkStepsClose.Visibility = 'Visible'
                return
            }
            Invoke-Later {
                if ($script:EkScalingChanged) { Show-EkConfirm }
                else { $ui.EkSheet.Visibility = 'Collapsed'; $script:EkSaved = $script:EkReadBack; Show-EkState $script:EkSaved; Show-Toast 'Uygulandı ve doğrulandı' }
            } 400
        })
        $script:EkReadBack = $null
        $script:EkRun.Start()
    })
}
function Enter-Ekran([switch]$First) {
    if ($First) { Invoke-Later { Read-EkPage } }
    elseif ($script:EkSaved) { Update-EkState }
}
# the first visit reads the driver: NVIDIA only, NVAPI (Vibrance.ps1) compiled once
function Read-EkPage {
    $ok = [bool](Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'PCI\VEN_10DE&*' }) -and (Test-Path "$env:SystemRoot\System32\nvapi64.dll")
    if ($ok) {
        try { . (Join-Path $script:AppRoot 'Scripts\App\Vibrance.ps1') } catch { $ok = $false; $ui.EkEmptyText.Text = "NVAPI yüklenemedi: $($_.Exception.Message)" }
    }
    $ui.EkLoading.Visibility = 'Collapsed'
    if (-not $ok) { $ui.EkEmpty.Visibility = 'Visible'; return }
    $script:EkMonitorInfo = Get-EkMonitor
    $ui.EkMonitor.Text = (@($script:EkMonitorInfo.Name, $script:EkMonitorInfo.Mode) | Where-Object { $_ }) -join ' · '
    $script:EkSaved = Read-EkState
    New-EkRows
    Set-EkAvailability
    $ui.EkBody.Visibility = 'Visible'; $ui.EkFooter.Visibility = 'Visible'
    Show-EkState $script:EkSaved
}
# reads only; the steps are drawn with made-up changes, nothing is written
function Show-EkranSnapshot {
    Read-EkPage
    Save-Shot '05-ekran.png'
    if (-not $script:EkSaved) { return }
    Step-EkRow 'B' 1; Step-EkRow 'V' 8; $ui.EkT0.IsChecked = $true
    Initialize-EkSteps (Get-EkStepList (Get-EkWanted)); Set-EkStep 0 'done'; Set-EkStep 1 'done'; Set-EkStep 2 'active'; $ui.EkStepBar.Value = 0.4
    $ui.EkSheet.Visibility = 'Visible'
    Save-Shot '06-ekran-uygula.png'
    $ui.EkSheet.Visibility = 'Collapsed'
}
