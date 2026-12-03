# The setup's logic without a window: the run log, the checks, this PC's parts and the summary. Used by Web.ps1
# (the HTML window); every function only reads, nothing here changes the PC.
$ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$work = Join-Path $env:ProgramData 'Cullewie\Work'
$statusPath = Join-Path $work 'ui-status.txt'
$doneTask = 'cullewie-done'
$inv = [Globalization.CultureInfo]::InvariantCulture
$tr = [Globalization.CultureInfo]'tr-TR'
$script:LogRoot = Join-Path $env:ProgramData 'Cullewie\Logs'
# ---------- run log ----------
function ConvertTo-StepFileName([string]$Step) { $Step -creplace '[^A-Za-z0-9-]', '-' }
# reads a file another process still writes (the transcript of the running step)
function Read-Shared([string]$Path) {
    try {
        $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        try { (New-Object IO.StreamReader($fs, $true)).ReadToEnd() } finally { $fs.Close() }
    }
    catch { '' }
}
function Read-Tail([string]$Path, [int]$Max = 400) {
    $lines = @((Read-Shared $Path) -split "`r?`n")
    ($lines | Select-Object -Last $Max) -join "`r`n"
}
# the run in progress: its folder, its steps.log lines, the step running now (file name form), and ui-status.txt
function Get-RunState([string]$Root, [string]$StatusPath) {
    $state = [pscustomobject]@{ Run = $null; Lines = @(); Running = ''; RunningLog = ''; Status = '' }
    if ($StatusPath -and (Test-Path -LiteralPath $StatusPath)) { $state.Status = (Read-Shared $StatusPath).Trim() }
    $pointer = Join-Path $Root 'current.txt'
    if (-not (Test-Path -LiteralPath $pointer)) { return $state }
    $run = (Read-Shared $pointer).Trim()
    if (-not $run -or -not (Test-Path -LiteralPath $run)) { return $state }
    $state.Run = $run
    $state.Lines = @((Read-Shared (Join-Path $run 'steps.log')) -split "`r?`n" | Where-Object { $_ -match "`t" })
    $files = @(Get-ChildItem -LiteralPath $run -Filter '??-*.log' -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($files.Count) {
        $last = $files[-1]
        $name = $last.BaseName.Substring(3)
        $started = @($files | Where-Object { $_.BaseName.Substring(3) -eq $name }).Count
        $finished = @($state.Lines | Where-Object { (ConvertTo-StepFileName (($_ -split "`t")[1])) -eq $name }).Count
        if ($started -gt $finished) { $state.Running = $name }
        $state.RunningLog = $last.FullName
    }
    $state
}
# the steps a mode goes through, in order: Key = the step name in steps.log, Label = what the window shows
function Get-ExpectedSteps([string]$Mode, [string]$Apps, [string]$Gpu) {
    if ($Mode -eq 'vanilla') { return @([pscustomobject]@{ Key = 'Back to Windows defaults (vanilla)'; Label = 'Windows varsayılanlarına dönüş' }) }
    $list = [ordered]@{}
    $list['Windows Update'] = 'Windows güncellemeleri'
    if ($Gpu) { $list['DDU (driver cleanup)'] = 'Hazırlık: sürücü temizliği' }
    $list['Defender Optimize'] = 'Hazırlık: Defender'
    $list['Restart (safe mode)'] = 'Güvenli modda yeniden başlatma'
    if ($Gpu) { $list['DDU'] = 'DDU: eski sürücü temizliği' }
    $list['Defender (safe mode)'] = 'Güvenli modda Defender'
    $list['Restart (after safe mode)'] = 'Yeniden başlatma'
    $list['Internet'] = 'İnternet bağlantısı'
    if ($Gpu -eq 'nvidia') { $list['NVIDIA Driver'] = 'NVIDIA sürücüsü'; $list['NVIDIA Settings (profile, P0, refresh rate)'] = 'NVIDIA ayarları' }
    elseif ($Gpu -eq 'amd') { $list['AMD Driver'] = 'AMD sürücüsü'; $list['AMD Settings (Adrenalin, refresh rate)'] = 'AMD ayarları' }
    else { $list['Highest Refresh Rate'] = 'En yüksek yenileme hızı' }
    $list['Power Plan On'] = 'Güç planı'
    $list['Timer Resolution On'] = 'Timer Resolution'
    $list['Windows Tweaks (apps, widgets, Copilot, settings)'] = 'Windows ayarları'
    if ($Apps -in 'store', 'xbox') { $list['Microsoft Store / Xbox apps'] = 'Store / Xbox uygulamaları' }
    $list['Display: full-screen scaling and vibrance'] = 'Ölçekleme: Monitör'
    $list['Services Off'] = 'Hizmetler'
    $list['Restart (final)'] = 'Son yeniden başlatma'
    foreach ($k in $list.Keys) { [pscustomobject]@{ Key = $k; Label = $list[$k] } }
}
# every step name the window knows, in Turkish (the log keeps the English ones)
function Get-StepLabel([string]$Key) {
    if (-not $script:StepLabels) {
        $script:StepLabels = @{ 'Restart (updates)' = 'Güncellemeler için yeniden başlatma'
                                'Ready' = 'Hazır'; 'start' = 'Başladı'; 'resume' = 'Devam etti' }
        foreach ($e in @(Get-ExpectedSteps 'full' 'xbox' 'nvidia') + @(Get-ExpectedSteps 'full' 'off' 'amd') + @(Get-ExpectedSteps 'full' 'off' '') + @(Get-ExpectedSteps 'vanilla' 'off' '')) {
            $script:StepLabels[$e.Key] = $e.Label
        }
    }
    if ($script:StepLabels.ContainsKey($Key)) { $script:StepLabels[$Key] } else { $Key }
}
# one row per expected step (Wait / Run / Pass / Fail), then every other step the log names
function Get-StepRows([object[]]$Expected, [string[]]$Lines, [string]$Running) {
    $results = [ordered]@{}
    foreach ($l in $Lines) {
        $f = $l -split "`t"
        if ($f.Count -lt 3 -or $f[1] -in 'start', 'resume') { continue }
        $results[$f[1]] = if ($f[2] -eq 'FAIL') { 'Fail' } else { 'Pass' }
    }
    foreach ($e in $Expected) {
        $state = if ($results.Contains($e.Key)) { $results[$e.Key] } elseif ($Running -and (ConvertTo-StepFileName $e.Key) -eq $Running) { 'Run' } else { 'Wait' }
        [pscustomobject]@{ Label = $e.Label; State = $state; Key = $e.Key }
    }
    $known = @($Expected | ForEach-Object Key)
    foreach ($k in $results.Keys) { if ($known -notcontains $k) { [pscustomobject]@{ Label = (Get-StepLabel $k); State = $results[$k]; Key = $k } } }
}
# the Launcher's messages are English (the console keeps them); the window shows the known ones in Turkish
function ConvertTo-TurkishStatus([string]$Text) {
    if ($Text -match 'waiting for a restart') { return 'Windows, güncellemeleri bitirmek için yeniden başlatma bekliyor. Bilgisayarı bir kez normal şekilde yeniden başlat, sonra kurulumu yeniden çalıştır.' }
    if ($Text -match 'No internet connection') { return 'İnternet bağlantısı yok (5 dakika beklendi). Bağlantıyı kontrol edip kurulumu yeniden çalıştır.' }
    if ($Text -match 'safe boot') { return 'Güvenli mod açılamadı, kurulum durdu. Hiçbir şey değiştirilmedi.' }
    if ($Text -match 'NVIDIA model name') { return 'Ekran kartının modeli kaydedilemedi, kurulum durdu.' }
    if ($Text -match '^DDU did not complete') { return 'DDU sürücü temizliğini bitiremedi; NVIDIA kurulumu durduruldu.' }
    if ($Text -match '^(.+) did not complete\. Full setup stopped') { return "'$(Get-StepLabel $Matches[1])' adımı tamamlanamadı, kurulum durdu. Ayrıntılar kayıtta." }
    $Text
}
$modeNames = @{ 'full-off' = 'All-in'; 'full-store' = 'Only Store Mode'; 'full-xbox' = 'Xbox & Store'; 'vanilla' = 'Vanilla Mode'; 'guided' = 'Yalnız sürücü'; 'live' = 'Canlı kurulum' }
$script:LogRoot = Join-Path $env:ProgramData 'Cullewie\Logs'
# one run folder (Logs\yyyyMMdd-HHmmss-<mode>): when, which mode, how it ended
#   Kind: ok (finished), fail (finished with failed steps / stopped), run (the current run, not finished), part (left unfinished)
function Get-RunSummary([string]$Dir) {
    $leaf = Split-Path $Dir -Leaf
    $m = [regex]::Match($leaf, '^(\d{8}-\d{6})-(.+)$')
    if (-not $m.Success) { return $null }
    $start = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($m.Groups[1].Value, 'yyyyMMdd-HHmmss', $inv, 'None', [ref]$start)) { return $null }
    $lines = @((Read-Shared (Join-Path $Dir 'steps.log')) -split "`r?`n" | Where-Object { $_ -match "`t" })
    $names = @($lines | ForEach-Object { ($_ -split "`t")[1] })
    $fails = @($lines | Where-Object { ($_ -split "`t")[2] -eq 'FAIL' })
    $steps = @($lines | Where-Object { ($_ -split "`t")[2] -in 'PASS', 'FAIL' })
    $modeKey = $m.Groups[2].Value
    $current = ''
    try { $current = (Read-Shared (Join-Path $script:LogRoot 'current.txt')).Trim() } catch { }
    $finished = ($names -contains 'Ready') -or ($modeKey -eq 'vanilla' -and ($names -contains 'Back to Windows defaults (vanilla)'))
    $stopped = [bool]($names | Where-Object { $_ -like 'Setup stopped*' })
    $kind, $text = if ($stopped) { 'fail', 'durdu' }
                   elseif ($finished -and $fails.Count) { 'fail', "$($fails.Count) adım hata verdi" }
                   elseif ($finished) { 'ok', 'tamamlandı' }
                   elseif ($current -eq $Dir) { 'run', 'sürüyor' }
                   else { 'part', 'yarım kaldı' }
    [pscustomobject]@{ Dir = $Dir; Start = $start; ModeKey = $modeKey; Mode = $(if ($modeNames.ContainsKey($modeKey)) { $modeNames[$modeKey] } else { $modeKey })
                       Lines = $lines; Steps = $steps.Count; Fails = $fails.Count; Kind = $kind; Result = $text }
}
function Get-Runs {
    if (-not (Test-Path -LiteralPath $script:LogRoot)) { return @() }
    @(Get-ChildItem -LiteralPath $script:LogRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending |
        ForEach-Object { Get-RunSummary $_.FullName } | Where-Object { $_ })
}
function Format-When([datetime]$When) { $When.ToString('d MMMM yyyy, HH:mm', $tr) }

function Get-Gpu {
    try {
        $ids = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { [string]$_.PNPDeviceID })
        if ($ids -match 'VEN_10DE') { return 'nvidia' }
        if ($ids -match 'VEN_1002') { return 'amd' }
    }
    catch { }
    ''
}

# what each step says on the card while it runs, and its icon ($script:Icons); r = which of the 3 restarts it is
$script:StepInfo = @{
    'Windows Update' = @('Bekleyen Windows güncellemeleri indiriliyor ve kuruluyor.', 'refresh', 0)
    'DDU (driver cleanup)' = @('Eski sürücü temizliği için hazırlık yapılıyor.', 'shield', 0)
    'Defender Optimize' = @('Defender ayarları güvenli mod için hazırlanıyor.', 'shield', 0)
    'Restart (safe mode)' = @('Bilgisayar güvenli modda yeniden başlatılıyor. Uygulama kendiliğinden açılacak.', 'power', 1)
    'DDU' = @('Eski ekran kartı sürücüsü siliniyor.', 'trash', 0)
    'Defender (safe mode)' = @('Defender ayarları değiştiriliyor.', 'shield', 0)
    'Restart (after safe mode)' = @('Bilgisayar normal Windows modunda yeniden başlatılıyor.', 'power', 2)
    'Internet' = @('İnternet bağlantısı bekleniyor.', 'wifi', 0)
    'NVIDIA Driver' = @('En güncel NVIDIA sürücüsü gereksiz bileşenler olmadan kuruluyor.', 'download', 0)
    'NVIDIA Settings (profile, P0, refresh rate)' = @('Oyun profili uygulanıyor ve ekran kartı yüksek performansa ayarlanıyor.', 'sliders', 0)
    'AMD Driver' = @('En güncel AMD sürücüsü kuruluyor.', 'download', 0)
    'AMD Settings (Adrenalin, refresh rate)' = @('Ekran kartı ayarları uygulanıyor.', 'sliders', 0)
    'Highest Refresh Rate' = @('Monitör en yüksek yenileme hızına ayarlanıyor.', 'monitor', 0)
    'Power Plan On' = @('Performans odaklı güç planı etkinleştiriliyor; uyku ve ekran kapanması kapatılıyor.', 'bolt', 0)
    'Timer Resolution On' = @("Windows zamanlayıcısını 0,5 ms'de tutan hizmet kuruluyor.", 'clock', 0)
    'Windows Tweaks (apps, widgets, Copilot, settings)' = @('Windows özellikleri, gizlilik ve görünüm ayarları uygulanıyor.', 'windows', 0)
    'Microsoft Store / Xbox apps' = @('Microsoft Store ve Xbox bileşenleri kuruluyor.', 'bag', 0)
    'Display: full-screen scaling and vibrance' = @('Ölçekleme ayarı uygulanıyor.', 'monitor', 0)
    'Services Off' = @('Gereksiz Windows hizmetleri kapatılıyor.', 'services', 0)
    'Restart (final)' = @('Bilgisayar son kez yeniden başlatılıyor.', 'power', 3)
    'Back to Windows defaults (vanilla)' = @('Windows ayarları varsayılan durumuna döndürülüyor.', 'undo', 0)
}

# the checks run one after another, each row turns from "Kontrol ediliyor" to its result
function Get-CheckResult([string]$Key) {
    switch ($Key) {
        'admin' { if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { @('ok', 'Hazır', $null) } else { @('fail', 'Yok', 'Pencereyi yönetici olarak aç.') } }
        'net' { $ok = $false; try { $ok = (New-Object Net.NetworkInformation.Ping).Send('1.1.1.1', 1500).Status -eq 'Success' } catch { }
                if ($ok) { @('ok', 'Bağlı', $null) } else { @('fail', 'Bağlı değil', 'İnternete bağlan, sonra yeniden dene.') } }
        'win' { $b = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
                $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
                $name = ([string]$cv.ProductName) -replace 'Windows 10', 'Windows 11'
                if ($b -ge 22000) { @('ok', 'Uygun', "$name $($cv.DisplayVersion) · derleme $b") } else { @('fail', 'Uygun değil', "Windows 11 gerekli (derleme $b).") } }
        'power' { $bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
                  if (-not $bat.Count) { @('ok', 'Hazır', 'Masaüstü bilgisayar; pil yok.') } elseif (@($bat | Where-Object { $_.BatteryStatus -eq 2 }).Count) { @('ok', 'Hazır', 'Şarja takılı.') } else { @('warn', 'Takılı değil', 'Kurulum boyunca şarja takılı tut.') } }
        default { @('warn', 'Bilgi', $null) }
    }
}

function Get-Specs {
    $list = @()
    try { $c = Get-CimInstance Win32_Processor | Select-Object -First 1; $list += ,@('cpu', 'İşlemci', ("$(($c.Name -replace '\s+\d+-Core Processor', '').Trim()) · $($c.NumberOfCores) çekirdek")) } catch { }
    try { $v = @(Get-CimInstance Win32_VideoController); $g = $v | Where-Object { $_.PNPDeviceID -match 'VEN_10DE|VEN_1002' } | Select-Object -First 1; if (-not $g) { $g = $v | Select-Object -First 1 }
          $list += ,@('gpu', 'Ekran kartı', [string]$g.Name) } catch { }
    try { $ram = (Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum; $list += ,@('ram', 'Bellek', ("{0} GB" -f [math]::Round($ram / 1GB))) } catch { }
    try { $b = Get-CimInstance Win32_BaseBoard; $list += ,@('board', 'Anakart', [string]$b.Product) } catch { }
    try { $m = Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentHorizontalResolution } | Select-Object -First 1
          $list += ,@('monitor', 'Monitör', ("{0} × {1} · {2} Hz" -f $m.CurrentHorizontalResolution, $m.CurrentVerticalResolution, $m.CurrentRefreshRate)) } catch { }
    try { $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'; $list += ,@('windows', 'Windows', ((([string]$cv.ProductName) -replace 'Windows 10', 'Windows 11') + ' ' + $cv.DisplayVersion)) } catch { }
    $list
}

function Get-DisplaySummary {
    $s = $script:EkSaved
    if (-not $s) { return @('Ölçekleme: Monitör.') }
    $mode = @('En boy oranı', 'Tam ekran', 'Ölçekleme yok', 'Tamsayı')[$s.Mode]
    $who = if ($s.Who -eq 'Ekran') { 'Monitör' } else { 'Ekran kartı' }
    @("Ölçekleme: $mode, $who yapıyor.",
      ('Aydınlık %' + [int]$s.B + ' · kontrast %' + [int]$s.C + ' · gama ' + $s.G.ToString('0.00', $inv) + ' · canlılık %' + [int]$s.V + '.'))
}
function Get-SummaryGroups {
    if ($script:Mode -eq 'vanilla') { return ,@(,@('undo', 'Varsayılan ayarlar', @('Windows ayarları varsayılan durumuna döndürüldü.', 'Kaldırılan uygulamalar geri yüklendi.', 'Ekran kartı sürücüsü olduğu gibi kaldı.'))) }
    $hz = ''; try { $hz = [string](Get-CimInstance Win32_VideoController | Where-Object { $_.CurrentRefreshRate -gt 1 } | Select-Object -First 1).CurrentRefreshRate } catch { }
    $gpuLine = switch ($script:Gpu) { 'nvidia' { 'NVIDIA sürücüsü kuruldu; oyun profili uygulandı.' } 'amd' { 'AMD sürücüsü kuruldu; ayarları uygulandı.' } default { 'Ekran kartı sürücüsüne dokunulmadı.' } }
    $svc = switch ($script:Apps) {
        'xbox' { @('Windows Update yalnızca aylık güncellemeyi alıyor.', 'Store ve Xbox bileşenleri kuruldu.', 'Gereksiz hizmetler kapatıldı.') }
        'store' { @('Windows Update yalnızca aylık güncellemeyi alıyor.', 'Microsoft Store kullanılabilir durumda.', 'Xbox kaldırıldı.') }
        default { @('Windows Update, arka plan indirme ve Teslim İyileştirme kapatıldı.', 'Store ve Xbox kaldırıldı.', 'Gereksiz hizmetler kapatıldı.') }
    }
    @(
        ,@('windows', 'Windows özellikleri', @("Widget'lar, Copilot ve reklamlar kapatıldı.", 'Telemetri ve öneriler kapatıldı.', "Edge'in arka plan özellikleri kapatıldı.", 'Koyu tema ve Gezgin düzeni uygulandı.')),
        ,@('shield', 'Güvenlik ve kurtarma', @('Defender hafifletildi; gerçek zamanlı koruma açık.', 'Sistem Geri Yükleme ve BitLocker kapatıldı.')),
        ,@('pad', 'Oyun ayarları', @('Oyun Modu açıldı, oyun kaydı kapatıldı.', 'GPU zamanlaması açıldı.', 'Fare ivmesi ve bellek sıkıştırma kapatıldı.')),
        ,@('monitor', 'Ekran kartı ve monitör', (@($gpuLine) + $(if ($hz) { @("Monitör $hz Hz.") } else { @() }) + @(Get-DisplaySummary))),
        ,@('bolt', 'Performans ve güç', @('Performans odaklı güç planı etkin.', 'USB ve PCIe güç tasarrufu kapatıldı.', 'Uyku ve hızlı başlatma kapatıldı.', 'Zamanlayıcı hizmeti açılışta çalışıyor.')),
        ,@('grid', 'Hizmetler ve uygulamalar', $svc)
    )
}
