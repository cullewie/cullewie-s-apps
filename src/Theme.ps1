# The look the user picked in the apps window: one colour's desktop, lock screen and account picture (Apps.ps1 runs it).
#   -Color   turuncu, turkuaz, su-yesili or koyu-yesil
# The pictures come from github.com/cullewie/logo at a pinned commit, each checked against its SHA-256 below, into
# Program Files\cullewie\tema\<colour>: Explorer and the lock screen run without administrator rights, so they cannot read
# ProgramData\Cullewie.
#   desktop           the triangles picture stays on the desktop; the colour's other four are next to it in Settings >
#                     Personalization > Background, and all five are one theme in Settings > Personalization > Themes
#   lock screen       the colour's lock screen picture, for this user
#   account picture   the sizes Windows keeps, and the registry values that point to them; then the Start menu's process
#                     starts again, because it keeps showing the picture it read before
# Every part is read back after it is written; the results are in C:\ProgramData\Cullewie\Work\theme.log, which goes to the
# developer with the logs (Send-Logs.ps1). Prints the lines Apps.ps1 reads: "Tema indiriliyor...", "Tema kuruluyor...", "##step".
param([Parameter(Mandatory = $true)][ValidateSet('turuncu', 'turkuaz', 'su-yesili', 'koyu-yesil')][string]$Color)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$LogoRoot = 'https://raw.githubusercontent.com/cullewie/logo/c551c25c0f0c0045cbbc42de36f054692b1c8d86'
$ColorName = @{ 'turuncu' = 'Turuncu'; 'turkuaz' = 'Turkuaz'; 'su-yesili' = 'Su yeşili'; 'koyu-yesil' = 'Koyu yeşil' }[$Color]
# the desktop pictures in the order Settings shows them; the first one is the desktop
$Desktop = 'ucgen', 'ufak-doseme', 'altin-dikdortgen', 'buyuk-logo', 'buyuklu-kucuklu'
$Sha256 = @{
    'kilit/kilit-turuncu.png' = 'ebaea5a2a5e323725f0cfbbed75316f9316f0bb8f96a75791dceac5aa2235719'
    'profil/profil-turuncu.png' = 'eceb1db0dde660e367e655fd9726e9db9ee6da0438d3fc6ed86d3ed8ea1dce4b'
    'masaustu/ucgen-turuncu.png' = 'ce890151b2da1bdaf311b8f53f3077ac41d9fd0dacac2050ca8af579e83dfd6f'
    'masaustu/ufak-doseme-turuncu.png' = '3bdbfdfff9c1538cb66187cdcf34734e067bcfd3667eddb2cf6760017e31138d'
    'masaustu/altin-dikdortgen-turuncu.png' = '47a5685dc672397b05f7f34978cb669e06921c67c6b495d8de5ba11a17fa5fbc'
    'masaustu/buyuk-logo-turuncu.png' = '84c49e34c6e7553c0cf69ec325fec447b2c80380ab3ea67547ac5462ef0994b5'
    'masaustu/buyuklu-kucuklu-turuncu.png' = 'b84e75cbf4785ae5c2f80b7d6b49e760c795091de84c01c3d9807fe3ca74883c'
    'kilit/kilit-turkuaz.png' = '3cc1d65318500f9d91c14285afb5d5321a564409cd393d2dc37e34f4c9347700'
    'profil/profil-turkuaz.png' = '15d55069841e549b5ff945b5d6d7403298e62c4d418446c0a748428932f591f9'
    'masaustu/ucgen-turkuaz.png' = 'ebaf6a8c0d9bae513056fb0b6db412682ba071c9f2c9ac192f3b34c07bbd89ab'
    'masaustu/ufak-doseme-turkuaz.png' = '9bfcb7c9db3cf2c6e2705ff9926f1bc2653775732d421be80aa38dbfee199747'
    'masaustu/altin-dikdortgen-turkuaz.png' = 'cc13642d56d402e08fcb726cf1c30d909873d8e14d0c99c1500c0f07af9b30e5'
    'masaustu/buyuk-logo-turkuaz.png' = '406076860c7ec319fd187ceb1c34786f845f3066124c8af5d069e6b07b1e58f0'
    'masaustu/buyuklu-kucuklu-turkuaz.png' = 'f5f038ccdcfd5b6ea54f3618d90a35d0f80dbc298916b6c9ad0d2d9edb27f7ee'
    'kilit/kilit-su-yesili.png' = '4575a072cd06a6658ce96a4e0aa56158fd69ec98e24863d1ccff625e1c11c06a'
    'profil/profil-su-yesili.png' = '538b4714ad012f81a4ae67350b44d46663fd4f2ea440f97954142edd5c78da2a'
    'masaustu/ucgen-su-yesili.png' = 'e7238841f5ae306d101ba841d574f386ca715404b5382e929cb4ff6eb20dad78'
    'masaustu/ufak-doseme-su-yesili.png' = 'f8d56edff2a4f25af5df492e736b87259e37409e1bc5e6880d99ef6afa44f644'
    'masaustu/altin-dikdortgen-su-yesili.png' = '48a0a5c6705a26da630e19ba7c00d4aa7b2414cec16e2ee08dd06ce6bfb77cb3'
    'masaustu/buyuk-logo-su-yesili.png' = '1b1aa71a7373ba4c705e8630894b37e838c9a78c7c2115ce3f04b00671e933b2'
    'masaustu/buyuklu-kucuklu-su-yesili.png' = '6827bb7163dddd4d759d136fc0c42d2237c65dc625061af7cea5d0ff2994bc8e'
    'kilit/kilit-koyu-yesil.png' = 'dcb0d322a63aa4d790dc1215b7d9988d17f2e77b7981d6fda5f572b5e6aa008a'
    'profil/profil-koyu-yesil.png' = '9dc398d82b78238e731159e65d76adff4b6acf8ee43e12b02d43ba01cb482f72'
    'masaustu/ucgen-koyu-yesil.png' = '915a4c157eea20d1a232bc6195b93129043b71eaaf9f43e5c59bb976fad6cb61'
    'masaustu/ufak-doseme-koyu-yesil.png' = '50a97814077e17d5fd2c52275723577fe18ec0f149b3cc20f2bbc97945e665d0'
    'masaustu/altin-dikdortgen-koyu-yesil.png' = 'f450757b313d84e8701fc921402ab051c65ed82cbc2cafc5bc8a4456a2dccf09'
    'masaustu/buyuk-logo-koyu-yesil.png' = '4837ff7adcf5d770d5cdd48797d7c31d4c0ce010de89fdf02e6cd0cf26c3d425'
    'masaustu/buyuklu-kucuklu-koyu-yesil.png' = 'd25a31f488c683307d189e6cbd5c05d888c33754b90ca0a709443ef485cd5668'
}
$Dir = Join-Path $env:ProgramFiles "cullewie\tema\$Color"
$Work = Join-Path $env:ProgramData 'Cullewie\Work'
$desktopPaths = @($Desktop | ForEach-Object { Join-Path $Dir "masaustu\$_-$Color.png" })
$lockPath = Join-Path $Dir "kilit\kilit-$Color.png"
$picturePath = Join-Path $Dir "profil\profil-$Color.png"

# ---------- the pictures
function Test-Picture([string]$Path, [string]$Rel) { (Test-Path -LiteralPath $Path) -and (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $Sha256[$Rel] }
function Save-Pictures {
    $rels = @($Sha256.Keys | Where-Object { $_ -like "*-$Color.png" } | Sort-Object)
    $missing = @($rels | Where-Object { -not (Test-Picture (Join-Path $Dir ($_ -replace '/', '\')) $_) })
    if (-not $missing.Count) { return "$($rels.Count) görsel zaten vardı" }
    Write-Host 'Tema indiriliyor...'
    foreach ($rel in $missing) {
        $tmp = Join-Path $Work ('tema-' + [guid]::NewGuid().ToString('N') + '.png')
        try {
            Invoke-WebRequest -Uri "$LogoRoot/$rel" -UseBasicParsing -OutFile $tmp -TimeoutSec 120
            if (-not (Test-Picture $tmp $rel)) { throw "SHA-256 tutmadı: $rel" }
            $dest = Join-Path $Dir ($rel -replace '/', '\')
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
            # copied, not moved: a moved file keeps Work's permissions (administrators only)
            Copy-Item -LiteralPath $tmp -Destination $dest -Force
        }
        finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
    "$($missing.Count) görsel indirildi"
}

# ---------- the desktop
function Set-DesktopPicture {
    Add-Type -Namespace Cullewie -Name ThemeDesktop -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern bool SystemParametersInfo(int action, int param, string value, int flags);
[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern bool SystemParametersInfo(int action, int param, System.Text.StringBuilder value, int flags);
'@
    $cp = 'HKCU:\Control Panel\Desktop'
    # fill the screen; Windows keeps its own JPEG copy of the desktop picture: 100 keeps the logo's colour and edges
    Set-ItemProperty -LiteralPath $cp -Name 'WallpaperStyle' -Value '10' -Type String
    Set-ItemProperty -LiteralPath $cp -Name 'TileWallpaper' -Value '0' -Type String
    Set-ItemProperty -LiteralPath $cp -Name 'JPEGImportQuality' -Value 100 -Type DWord
    # a picture, not the setup's solid black (1); Settings > Background lists the BackgroundHistoryPath pictures
    $wp = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers'
    if (-not (Test-Path -LiteralPath $wp)) { New-Item -Path $wp -Force | Out-Null }
    Set-ItemProperty -LiteralPath $wp -Name 'BackgroundType' -Value 0 -Type DWord
    for ($i = 0; $i -lt $desktopPaths.Count; $i++) { Set-ItemProperty -LiteralPath $wp -Name "BackgroundHistoryPath$i" -Value $desktopPaths[$i] -Type String }
    # SPI_SETDESKWALLPAPER = 20, written to the profile and announced (SPIF_UPDATEINIFILE | SPIF_SENDCHANGE = 3)
    if (-not [Cullewie.ThemeDesktop]::SystemParametersInfo(20, 0, $desktopPaths[0], 3)) { throw "Windows hata kodu $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    # read back: SPI_GETDESKWALLPAPER = 0x73
    $now = New-Object Text.StringBuilder 520
    [void][Cullewie.ThemeDesktop]::SystemParametersInfo(0x73, $now.Capacity, $now, 0)
    if ($now.ToString() -ne $desktopPaths[0]) { throw "Windows başka bir resim bildiriyor: '$now'" }
    Split-Path -Leaf $now.ToString()
}
# the five pictures as one theme; choosing it in Settings changes the picture once a day, in dark mode with the setup's colours
function Save-ThemeFile {
    $themes = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Themes'
    New-Item -ItemType Directory -Force -Path $themes | Out-Null
    $file = Join-Path $themes "cullewie-$Color.theme"
    $lines = @('[Theme]', "DisplayName=cullewie $($ColorName.ToLower([Globalization.CultureInfo]'tr-TR'))", '',
        '[Control Panel\Desktop]', "Wallpaper=$($desktopPaths[0])", 'TileWallpaper=0', 'WallpaperStyle=10', 'Pattern=', '',
        '[Slideshow]', 'Interval=86400000', 'Shuffle=0', "ImagesRootPath=$(Join-Path $Dir 'masaustu')")
    for ($i = 0; $i -lt $desktopPaths.Count; $i++) { $lines += "Item${i}Path=$($desktopPaths[$i])" }
    $lines += @('', '[VisualStyles]', 'Path=%SystemRoot%\resources\Themes\Aero\Aero.msstyles', 'ColorStyle=NormalColor', 'Size=NormalSize',
        'AutoColorization=0', 'ColorizationColor=0XC4191919', 'SystemMode=Dark', 'AppMode=Dark', '', '[MasterThemeSelector]', 'MTSM=RJSPBS')
    Set-Content -LiteralPath $file -Value $lines -Encoding Unicode
    if (-not (Test-Path -LiteralPath $file)) { throw 'tema dosyası yazılamadı' }
    Split-Path -Leaf $file
}

# ---------- the lock screen (Windows.System.UserProfile.LockScreen; Settings can still change it)
function Set-LockPicture {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    [void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
    [void][Windows.System.UserProfile.LockScreen, Windows.System.UserProfile, ContentType = WindowsRuntime]
    # PowerShell 5.1 has no await: the WinRT operation as a .NET task
    $asTask = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 })
    $withResult = $asTask | Where-Object { $_.IsGenericMethod -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
    $noResult = $asTask | Where-Object { -not $_.IsGenericMethod -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } | Select-Object -First 1
    $open = $withResult.MakeGenericMethod([Windows.Storage.StorageFile]).Invoke($null, @([Windows.Storage.StorageFile]::GetFileFromPathAsync($lockPath)))
    if (-not $open.Wait(30000)) { throw 'resim 30 saniyede açılmadı' }
    $set = $noResult.Invoke($null, @([Windows.System.UserProfile.LockScreen]::SetImageFileAsync($open.Result)))
    if (-not $set.Wait(30000)) { throw 'Windows 30 saniyede yanıt vermedi' }
    $now = [Windows.System.UserProfile.LockScreen]::OriginalImageFile
    if (-not $now) { throw 'geri okunamadı' }
    # the same file, or Windows' own copy of it
    if ($now.LocalPath -ne $lockPath -and (Get-FileHash -LiteralPath $now.LocalPath -Algorithm SHA256).Hash -ne $Sha256["kilit/kilit-$Color.png"]) { throw "Windows başka bir resim bildiriyor: '$($now.LocalPath)'" }
    Split-Path -Leaf $now.LocalPath
}

# ---------- the account picture
function Set-AccountPicture {
    Add-Type -AssemblyName System.Drawing
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $folder = Join-Path $env:PUBLIC "AccountPictures\$sid"
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
    # a new name each time, as Windows does it: a picture under an old name can come from a cache
    $id = [guid]::NewGuid().ToString('B').ToUpperInvariant()
    $jpeg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
    $quality = New-Object Drawing.Imaging.EncoderParameters 1
    $quality.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]95)
    $values = [ordered]@{}
    $source = [Drawing.Image]::FromFile($picturePath)
    try {
        foreach ($size in 32, 40, 48, 64, 96, 192, 208, 240, 424, 448, 1080) {
            $bitmap = New-Object Drawing.Bitmap $size, $size, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
            $g = [Drawing.Graphics]::FromImage($bitmap)
            try {
                $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
                $g.DrawImage($source, 0, 0, $size, $size)
                $file = Join-Path $folder "$id-Image$size.jpg"
                $bitmap.Save($file, $jpeg, $quality)
                $values["Image$size"] = $file
            }
            finally { $g.Dispose(); $bitmap.Dispose() }
        }
    }
    finally { $source.Dispose() }

    $key = "SOFTWARE\Microsoft\Windows\CurrentVersion\AccountPicture\Users\$sid"
    $isSet = {
        $now = Get-ItemProperty -LiteralPath "HKLM:\$key" -ErrorAction SilentlyContinue
        $now -and -not @($values.Keys | Where-Object { $now.$_ -ne $values[$_] }).Count
    }
    $reg = Join-Path $Work 'account-picture.reg'
    $regExe = Join-Path $env:SystemRoot 'System32\reg.exe'
    $lines = @('Windows Registry Editor Version 5.00', '', "[HKEY_LOCAL_MACHINE\$key]") + @($values.Keys | ForEach-Object { '"{0}"="{1}"' -f $_, $values[$_].Replace('\', '\\') })
    Set-Content -LiteralPath $reg -Value $lines -Encoding Unicode
    try {
        [void](Start-Process -FilePath $regExe -ArgumentList "import `"$reg`"" -WindowStyle Hidden -Wait -PassThru)
        if (& $isSet) { return "$($values.Count) boyut, yönetici olarak yazıldı" }
        # Windows can keep this key for SYSTEM: the same file once more, by a task that runs as SYSTEM
        $task = 'cullewie-tema'
        $action = New-ScheduledTaskAction -Execute $regExe -Argument "import `"$reg`""
        $principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
        Register-ScheduledTask -TaskName $task -Action $action -Principal $principal -Force | Out-Null
        try {
            Start-ScheduledTask -TaskName $task
            $deadline = (Get-Date).AddSeconds(20)
            while (-not (& $isSet) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }
        }
        finally { Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue }
        if (-not (& $isSet)) { throw 'kayıt defterine yazılamadı' }
        "$($values.Count) boyut, SYSTEM olarak yazıldı"
    }
    finally { Remove-Item -LiteralPath $reg -Force -ErrorAction SilentlyContinue }
}

# a picture written straight to the registry reaches the Start menu only when its process starts; Windows starts the
# process again by itself
function Update-StartMenu {
    $old = @(Get-Process -Name StartMenuExperienceHost -ErrorAction SilentlyContinue)
    if (-not $old.Count) { return 'çalışmıyordu, açılınca yeni resmi okur' }
    # the handle, opened before the end, tells when a process has ended; the process list can name it a little longer
    foreach ($p in $old) { $null = $p.Handle }
    Stop-Process -Id $old.Id -Force -ErrorAction SilentlyContinue
    foreach ($p in $old) { if (-not $p.WaitForExit(10000)) { throw 'eski süreç kapanmadı' } }
    'yenilendi'
}

# ---------- all of it
New-Item -ItemType Directory -Force -Path $Work | Out-Null
try { Start-Transcript -Path (Join-Path $Work 'theme.log') -Force | Out-Null } catch { }
$failed = New-Object System.Collections.Generic.List[string]
function Invoke-Part([string]$Name, [scriptblock]$Do) {
    try { Write-Host "$Name`: uygulandı ($(& $Do))"; return }
    catch {
        # a WinRT or .NET call wraps the real reason
        $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
        Write-Host "$Name`: uygulanamadı: $($e.Message) (0x$('{0:X8}' -f $e.HResult), satır $($_.InvocationInfo.ScriptLineNumber))"
        $failed.Add($Name)
    }
}
Write-Host "Renk: $ColorName"
Invoke-Part 'Görseller' { Save-Pictures }
if (-not $failed.Count) {
    Write-Host 'Tema kuruluyor...'
    Invoke-Part 'Masaüstü' { Set-DesktopPicture }
    Invoke-Part 'Tema dosyası' { Save-ThemeFile }
    Invoke-Part 'Kilit ekranı' { Set-LockPicture }
    Invoke-Part 'Profil fotoğrafı' { Set-AccountPicture }
    Invoke-Part 'Başlat menüsü' { Update-StartMenu }
}
if ($failed.Count) { Write-Host "##step`tTema - hata`tFAIL`tUygulanamadı: $($failed -join ', ')" }
else { Write-Host "##step`tTema - kuruldu`tPASS`t$ColorName" }
try { Stop-Transcript | Out-Null } catch { }
if ($failed.Count) { exit 1 }
exit 0
