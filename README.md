# cullewie-s-apps

Windows 11'i formatladıktan sonra bilgisayarını oyun için hazırlayan ve uygulamalarını kuran kişisel kurulum aracım. Windows ve ekran kartı kısmı [cullewie-s-progress](https://github.com/cullewie/cullewie-s-progress)'in All-in modudur.

Başlat menüsünde **PowerShell**'e sağ tıkla, **Yönetici olarak çalıştır**'ı seç ve şu komutu yapıştır:

```powershell
iwr 'https://github.com/cullewie/cullewie-s-apps/raw/refs/heads/main/IWR.ps1' -useb | iex
```

Açılan pencere bilgisayarının özelliklerini ve yapılacakları gösterir. 15 saniye sonra kurulum kendiliğinden başlar.

Bilgisayar kurulum sırasında birkaç kez yeniden başlar. Her açılışta Windows'a giriş yapman yeterli. Windows kısmı bitince uygulama penceresi açılır ve eksik uygulamaları kurar. En sonda kurulum özeti gelir.

Kurulum bitince Microsoft Store kaldırılmış ve Windows Update kapatılmış olur.

## Uygulama penceresi

**cullewie's apps** penceresini sonradan Başlat menüsünden açabilirsin. Kurulu sürümleri gösterir, **Güncellemeleri denetle** ile yenilerini arar, seçtiklerini **Kur** ile kurar.

Windows kurulumu bu bilgisayarda zaten yapıldıysa yalnız uygulama penceresini kurabilirsin. Yönetici PowerShell'de şu komutu çalıştır:

```powershell
$AppsOnly = 1; iwr 'https://github.com/cullewie/cullewie-s-apps/raw/refs/heads/main/IWR.ps1' -useb | iex
```

Bu komut Windows kurulumunu başlatmaz. Uygulama penceresini ve Başlat menüsü kaydını kurar, pencereyi açar.

## Kayıtlar (log) geliştiriciye gider

Kurulum ve uygulama kurulumu çalışırken kayıtlar geliştiriciye otomatik gönderilir. Amaç hataları bulup düzeltmektir.

- **Ne zaman:** kurulumda her yeni adımda, kayıtlar değiştikçe en az dakikada bir ve özet ekranında. Uygulama penceresinde kurulum boyunca 30 saniyede bir ve kurulum sonunda. **Kayıtları gönder** butonu istendiği an gönderir.
- **Ne gider:** son iki kurulumun kayıtları (`C:\ProgramData\Cullewie\Logs`), çalışma kayıtları (`Cullewie\Work`), uygulama kurulum kayıtları, kısa bir sistem özeti (Windows sürümü, işlemci, ekran kartı, bellek, disk, Windows bileşen hizmetinin durumu) ve `CBS.log` dosyasının sonu.
- **Gizlenen:** kullanıcı adları, ad soyad, bilgisayar adı, hesap SID'leri ve e-posta adresleri, göndermeden önce `<user>`, `<pc>`, `<sid>` ve `<email>` ile değiştirilir.
- **Saklama:** her gönderim ayrı saklanır ve 180 gün sonra silinir. Kayıtları yalnız geliştirici okuyabilir.
- **Kapatmak için:** `C:\ProgramData\Cullewie\no-upload` adında boş bir dosya oluştur. Otomatik gönderim durur; buton çalışmaya devam eder.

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
