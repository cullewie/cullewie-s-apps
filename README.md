# cullewie-s-apps

Windows 11'i formatladıktan sonra bilgisayarını oyun için hazırlayan ve uygulamalarını kuran kişisel kurulum aracım. Windows ve ekran kartı kısmı [cullewie-s-progress](https://github.com/cullewie/cullewie-s-progress)'in All-in modudur.

Başlat menüsünde **PowerShell**'e sağ tıkla, **Yönetici olarak çalıştır**'ı seç ve şu komutu yapıştır:

```powershell
iwr 'https://github.com/cullewie/cullewie-s-apps/raw/refs/heads/main/IWR.ps1' -useb | iex
```

Açılan pencere bilgisayarının özelliklerini ve yapılacakları gösterir. 15 saniye sonra kurulum kendiliğinden başlar.

Bilgisayar kurulum sırasında birkaç kez yeniden başlar. Her açılışta Windows'a giriş yapman yeterli. Windows kısmı bitince uygulama penceresi açılır. Uygulama kurmak isteğe bağlıdır: eksik olanlar seçili gelir, **Kur** seçilenleri kurar, **Geç** hiçbirini kurmaz. En sonda kurulum özeti gelir.

Kurulum bitince Microsoft Store kaldırılmış ve Windows Update kapatılmış olur.

## Uygulama penceresi

**cullewie's apps** penceresini sonradan Başlat menüsünden açabilirsin. Kurulu sürümleri gösterir, **Güncellemeleri denetle** ile yenilerini arar, seçtiklerini **Kur** ile kurar.

Windows kurulumu bu bilgisayarda zaten yapıldıysa yalnız uygulama penceresini kurabilirsin. Yönetici PowerShell'de şu komutu çalıştır:

```powershell
$AppsOnly = 1; iwr 'https://github.com/cullewie/cullewie-s-apps/raw/refs/heads/main/IWR.ps1' -useb | iex
```

Bu komut Windows kurulumunu başlatmaz. Uygulama penceresini ve Başlat menüsü kaydını kurar, pencereyi açar.

## Bilgisayar paneli

Uygulama penceresinde **Bilgisayar** butonu bu bilgisayarı gösterir:

- **Donanım:** Windows, işlemci, bellek, ekran kartı, monitör, sistem diski.
- **BIOS:** anakart, BIOS sürümü, UEFI, Secure Boot, TPM, sanallaştırma, bellek hızı.
- **BIOS ayarları:** RAM, FCLK, voltaj, zamanlamalar, PBO, SVM, CSM, Resize BAR. Yalnız ayar yerleri bilinen kartta görünür: şimdilik ROG STRIX X870-A GAMING WIFI, BIOS 2503 ve 2604 ([cs2-bios-settings](https://github.com/cullewie/cs2-bios-settings)).
- **Kurulumun ayarları:** güç planı, Timer Resolution, Windows Update, Store, Xbox, Defender, dijital canlılık, saydamlık. Şu anki halleriyle.

Okunamayan değer panelde görünmez. Nedeni kayıtlarla geliştiriciye gider. **Ekran ayarları** butonu da her zaman görünür. Yalnız NVIDIA ekran kartında çalışır.

## Kayıtlar (log) geliştiriciye gider

Kurulum ve uygulama kurulumu çalışırken kayıtlar geliştiriciye otomatik gönderilir. Amaç hataları bulup düzeltmektir.

- **Ne zaman:** kurulumda her yeni adımda, kayıtlar değiştikçe en az dakikada bir ve özet ekranında. Uygulama penceresinde kurulum boyunca 30 saniyede bir ve kurulum sonunda. Uygulama penceresinde **Bilgisayar** açılınca bir kez.
- **Ne gider:** son iki kurulumun kayıtları (`C:\ProgramData\Cullewie\Logs`), çalışma kayıtları (`Cullewie\Work`), uygulama kurulum kayıtları, kısa bir sistem özeti (Windows sürümü, işlemci, ekran kartı, bellek, disk, Windows bileşen hizmetinin durumu, anakart ve BIOS sürümü), `CBS.log` dosyasının sonu ve oturum başına bir kez BIOS ayarları: UEFI NVRAM'deki ayar değişkenlerinin ham baytları. Bunlar yalnız okunur. Parola, anahtar, lisans ve TPM değişkenleri hiç okunmaz.
- **Gizlenen:** kullanıcı adları, ad soyad, bilgisayar adı, hesap SID'leri ve e-posta adresleri, göndermeden önce `<user>`, `<pc>`, `<sid>` ve `<email>` ile değiştirilir.
- **Saklama:** her gönderim ayrı saklanır ve 180 gün sonra silinir. Kayıtları yalnız geliştirici okuyabilir.
- **Kapatmak için:** `C:\ProgramData\Cullewie\no-upload` adında boş bir dosya oluştur. Gönderim durur.

## NVIDIA sürücüsü güncellemesi

NVIDIA ekran kartın varsa listede ekran kartı sürücüsü de görünür. Seçince bilgisayar güvenli modda yeniden başlar ve eski sürücü tamamen silinir. Giriş yapınca yeni sürücü temiz kurulur, oyun profili ve ekran ayarların yeniden uygulanır.

Yeni NVIDIA sürücüsü çıkınca sağ altta bir bildirim açılır. **Aç** uygulama penceresini açar, **Sonra** bildirimi kapatır.

## Kurulan uygulamalar

- Google Chrome
- TeamSpeak 6 beta
- Steam
- Spotify
- FACEIT Anti-Cheat
- DDU
- AMD Chipset Software, yalnızca AMD işlemcide

Hepsi üreticinin kendi sunucusundan iner ve dijital imzası kontrol edilir. Zaten güncel olanlar yeniden kurulmaz.

---

Lisans: [MIT](LICENSE).
