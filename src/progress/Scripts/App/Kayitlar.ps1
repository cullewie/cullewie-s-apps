# The app's Kayıtlar page (dot-sourced by UI.ps1): every setup run (C:\ProgramData\Cullewie\Logs\<time>-<mode>: steps.log
# and one NN-<step>.log per step).
# Only reads.

$script:PageXaml['Kayitlar'] = @'
        <Grid x:Name="PageKayitlar" Margin="8,0,26,18" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
          <DockPanel Margin="2,4,0,14">
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
              <Button x:Name="KtRefresh" Style="{StaticResource Soft}" Content="Yenile" Margin="0,0,8,0"/>
              <Button x:Name="KtFolder" Style="{StaticResource Soft}" Content="Klasörü aç"/>
            </StackPanel>
            <StackPanel>
              <TextBlock Text="Kayıtlar" Style="{StaticResource PageTitle}"/>
              <TextBlock Text="Her kurulumun adımları, çıktılarıyla." Style="{StaticResource PageSub}"/>
            </StackPanel>
          </DockPanel>
          <Grid Grid.Row="1">
            <Grid.ColumnDefinitions><ColumnDefinition Width="262"/><ColumnDefinition Width="16"/><ColumnDefinition/></Grid.ColumnDefinitions>
            <Border Style="{StaticResource Glass}" Padding="6,8,4,8">
              <ListBox x:Name="KtRuns" Style="{StaticResource PickList}"/>
            </Border>
            <TextBlock x:Name="KtEmpty" Grid.Column="2" Text="Bu bilgisayarda henüz kayıt yok." Foreground="#7A8087" Margin="2,0,0,0" Visibility="Collapsed"/>
            <Grid x:Name="KtDetail" Grid.Column="2">
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="1.1*"/></Grid.RowDefinitions>
              <DockPanel Margin="2,0,0,10">
                <ContentControl x:Name="KtChip" DockPanel.Dock="Right" VerticalAlignment="Center"/>
                <StackPanel>
                  <TextBlock x:Name="KtTitle" FontSize="16" FontWeight="SemiBold"/>
                  <TextBlock x:Name="KtMeta" FontSize="12" Foreground="#858B92" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
              </DockPanel>
              <Border Grid.Row="1" Style="{StaticResource Glass}" Padding="6,6,4,6">
                <ListBox x:Name="KtSteps" Style="{StaticResource PickList}"/>
              </Border>
              <Border Grid.Row="2" Background="#59000000" BorderBrush="#1AFFFFFF" BorderThickness="1" CornerRadius="14" Margin="0,10,0,0" Padding="14,10,8,8">
                <DockPanel>
                  <TextBlock x:Name="KtLogName" DockPanel.Dock="Top" Style="{StaticResource Section}" Margin="0,0,0,6" TextTrimming="CharacterEllipsis"/>
                  <TextBox x:Name="KtLog" Background="Transparent" BorderThickness="0" Foreground="#B4BAC0" FontFamily="Cascadia Mono, Consolas" FontSize="12"
                           IsReadOnly="True" TextWrapping="NoWrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" CaretBrush="Transparent">
                    <TextBox.Resources><SolidColorBrush x:Key="{x:Static SystemColors.ControlBrushKey}" Color="Transparent"/></TextBox.Resources>
                  </TextBox>
                </DockPanel>
              </Border>
            </Grid>
          </Grid>
        </Grid>
'@

function New-KtListItem([string]$Title, [string]$Sub, [string]$ChipText, [string]$ChipKind, $Tag) {
    $item = New-Object Windows.Controls.ListBoxItem
    $g = New-Object Windows.Controls.DockPanel
    $chip = New-Chip $ChipText $ChipKind; $chip.Margin = Th 8 0 0 0
    [Windows.Controls.DockPanel]::SetDock($chip, 'Right')
    $sp = New-Object Windows.Controls.StackPanel
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $Title; $t.FontSize = 13; $t.FontWeight = 'SemiBold'; $t.TextTrimming = 'CharacterEllipsis'
    $s = New-Object Windows.Controls.TextBlock; $s.Text = $Sub; $s.FontSize = 12; $s.Foreground = Br '#858B92'; $s.Margin = Th 0 2 0 0; $s.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($t); [void]$sp.Children.Add($s)
    [void]$g.Children.Add($chip); [void]$g.Children.Add($sp)
    $item.Content = $g; $item.Tag = $Tag
    $item
}
function Update-Kayitlar {
    $keep = if ($script:OpenRun) { $script:OpenRun } elseif ($ui.KtRuns.SelectedItem) { $ui.KtRuns.SelectedItem.Tag.Key } else { '' }
    $script:OpenRun = $null
    $entries = @()
    foreach ($r in (Get-Runs)) { $entries += [pscustomobject]@{ Key = $r.Dir; Kind = 'run'; Start = $r.Start; Data = $r } }
    $entries = @($entries | Sort-Object Start -Descending)
    $ui.KtRuns.Items.Clear()
    $pick = $null
    foreach ($e in $entries) {
        $r = $e.Data
        $item = New-KtListItem (Format-When $r.Start) "$($r.Mode) · $($r.Steps) adım" $r.Result $r.Kind $e
        [void]$ui.KtRuns.Items.Add($item)
        if (-not $pick -and $e.Key -eq $keep) { $pick = $item }
    }
    $has = $entries.Count -gt 0
    $ui.KtEmpty.Visibility = if ($has) { 'Collapsed' } else { 'Visible' }
    $ui.KtDetail.Visibility = if ($has) { 'Visible' } else { 'Collapsed' }
    if ($has) {
        if (-not $pick) { $pick = $ui.KtRuns.Items[0] }
        $ui.KtRuns.SelectedItem = $null; $ui.KtRuns.SelectedItem = $pick
        $ui.KtRuns.ScrollIntoView($pick)
    }
}
# one step row: its mark, its name, when it ended and how long it took
function New-KtStepItem([string]$State, [string]$Label, [string]$When, [string]$Took, $Tag) {
    $item = New-Object Windows.Controls.ListBoxItem; $item.Padding = Th 0 0 0 0
    $dp = New-Object Windows.Controls.DockPanel
    $h = New-Object Windows.Controls.Grid; $h.Width = 24; $h.VerticalAlignment = 'Center'; [void]$h.Children.Add((New-StepIcon $State))
    [Windows.Controls.DockPanel]::SetDock($h, 'Left')
    $r = New-Object Windows.Controls.TextBlock; $r.Style = $win.FindResource('Mono'); $r.FontSize = 11.5; $r.Foreground = Br '#7A8087'; $r.VerticalAlignment = 'Center'
    $r.Text = (@($When, $Took) | Where-Object { $_ }) -join '  ·  '
    [Windows.Controls.DockPanel]::SetDock($r, 'Right')
    $l = New-Object Windows.Controls.TextBlock; $l.Text = $Label; $l.TextTrimming = 'CharacterEllipsis'; $l.VerticalAlignment = 'Center'; $l.Margin = Th 0 0 10 0; $l.ToolTip = $Label
    $l.Foreground = switch ($State) { 'Fail' { $script:red } 'Info' { Br '#9AA0A6' } default { Br '#E3E6E9' } }
    [void]$dp.Children.Add($h); [void]$dp.Children.Add($r); [void]$dp.Children.Add($l)
    $item.Content = $dp; $item.Tag = $Tag
    $item
}
function Show-KtEntry($Entry) {
    $ui.KtSteps.Items.Clear(); $ui.KtLog.Text = ''; $ui.KtLogName.Text = ''
    if (-not $Entry) { return }
    $r = $Entry.Data
    $ui.KtTitle.Text = "$($r.Mode) kurulumu"
    $first = $null; $last = $null
    $times = @($r.Lines | ForEach-Object { $t = [datetime]::MinValue; if ([datetime]::TryParse(($_ -split "`t")[0], $inv, 'None', [ref]$t)) { $t } })
    if ($times.Count) { $first = $times[0]; $last = $times[-1] }
    $took = if ($first -and $last -and $last -gt $first) { $span = $last - $first; if ($span.TotalHours -ge 1) { "$([int][math]::Floor($span.TotalHours)) sa $($span.Minutes) dk sürdü" } else { "$([int][math]::Ceiling($span.TotalMinutes)) dk sürdü" } } else { '' }
    $ui.KtMeta.Text = (@((Format-When $r.Start), $took, (Split-Path $r.Dir -Leaf)) | Where-Object { $_ }) -join ' · '
    $ui.KtChip.Content = New-Chip $r.Result $r.Kind
    # each step's own log: NN-<step>.log, the k-th file of a name for its k-th line (a step can run twice)
    $files = @(Get-ChildItem -LiteralPath $r.Dir -Filter '??-*.log' -ErrorAction SilentlyContinue | Sort-Object Name)
    $seen = @{}
    $pick = $null; $lastStep = $null
    foreach ($line in $r.Lines) {
        $f = $line -split "`t"
        if ($f.Count -lt 3 -or $f[1] -in 'start', 'resume') { continue }
        $key = ConvertTo-StepFileName $f[1]
        $seen[$key] = 1 + [int]$seen[$key]
        $log = @($files | Where-Object { $_.BaseName.Substring(3) -eq $key }) | Select-Object -Skip ($seen[$key] - 1) -First 1
        $when = ''; $t = [datetime]::MinValue
        if ([datetime]::TryParse($f[0], $inv, 'None', [ref]$t)) { $when = $t.ToString('HH:mm') }
        $dur = if ($f.Count -ge 5 -and $f[4] -and $f[4] -ne '00:00') { $f[4] } else { '' }
        $state = switch ($f[2]) { 'PASS' { 'Pass' } 'FAIL' { 'Fail' } default { 'Info' } }
        $item = New-KtStepItem $state (Get-StepLabel $f[1]) $when $dur ([pscustomobject]@{ Label = (Get-StepLabel $f[1]); Log = $(if ($log) { $log.FullName } else { '' }) })
        [void]$ui.KtSteps.Items.Add($item)
        if ($state -eq 'Fail' -and -not $pick) { $pick = $item }
        if ($log) { $lastStep = $item }
    }
    # the boots of the run (restarts, safe mode) are their own log
    $boots = Join-Path $r.Dir 'boots.log'
    if (Test-Path -LiteralPath $boots) { [void]$ui.KtSteps.Items.Add((New-KtStepItem 'Info' 'Açılışlar (boots.log)' '' '' ([pscustomobject]@{ Label = 'Açılışlar'; Log = $boots }))) }
    # opens on the first failed step, otherwise on the last step that has its own log
    if (-not $pick) { $pick = $lastStep }
    if (-not $pick -and $ui.KtSteps.Items.Count) { $pick = $ui.KtSteps.Items[0] }
    if ($pick) { $ui.KtSteps.SelectedItem = $pick; $ui.KtSteps.ScrollIntoView($pick) }
}
function Show-KtStepLog($Item) {
    if (-not $Item -or -not $Item.Tag) { return }
    $ui.KtLogName.Text = ([string]$Item.Tag.Label).ToUpper($tr)
    $ui.KtLog.Text = if ($Item.Tag.Log) { (Read-Tail $Item.Tag.Log 2000).Trim() } else { 'Bu adımın ayrı bir kaydı yok.' }
    $ui.KtLog.ScrollToHome()
}

function Initialize-Kayitlar {
    $ui.KtRuns.Add_SelectionChanged({ if ($ui.KtRuns.SelectedItem) { Show-KtEntry $ui.KtRuns.SelectedItem.Tag } })
    $ui.KtSteps.Add_SelectionChanged({ if ($ui.KtSteps.SelectedItem -and $ui.KtSteps.SelectedItem.Tag) { Show-KtStepLog $ui.KtSteps.SelectedItem } })
    $ui.KtRefresh.Add_Click({ Update-Kayitlar })
    $ui.KtFolder.Add_Click({
        $e = if ($ui.KtRuns.SelectedItem) { $ui.KtRuns.SelectedItem.Tag } else { $null }
        if (-not $e) { Open-Folder $script:LogRoot }
        else { Open-Folder $e.Key }
    })
}
# read again on every visit: a run may have moved on since
function Enter-Kayitlar([switch]$First) { Invoke-Later { Update-Kayitlar } }
function Show-KayitlarSnapshot {
    Update-Kayitlar; Save-Shot '09-kayitlar.png'
    $run = @($ui.KtRuns.Items | Where-Object { $_.Tag.Kind -eq 'run' }) | Select-Object -First 1
    if ($run) { $ui.KtRuns.SelectedItem = $run; Save-Shot '10-kayitlar-kurulum.png' }
}
