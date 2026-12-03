# cullewie-s-apps

Format sonrası tek komut: Windows'u oyun için hazırlar, ekran kartı sürücüsünü temiz kurar, sonra uygulamaları kurar. Kurulum, [cullewie-s-progress](https://github.com/cullewie/cullewie-s-progress)'in bu repodaki kopyasıdır (`progress` klasörü) ve yalnızca **All-in** çalışır.

Başlat menüsünde **PowerShell**'e sağ tıkla, **Yönetici olarak çalıştır**'ı seç ve şu komutu yapıştır:

```powershell
iwr 'https://github.com/cullewie/cullewie-s-apps/raw/refs/heads/main/IWR.ps1' -useb | iex
```

Pencere açılınca bilgisayarının özelliklerini, yapılacakları ve uygulamaların durumunu gösterir; 15 saniye sonra kendiliğinden başlar. Kurulum sonuna kadar kendi ilerler; her yeniden başlatmada oturum açman yeterli. Ekran ayarlarından sonra **cullewie's apps** penceresi açılır ve eksik uygulamaları kurar; o kapanınca özet en son gelir.

Pencereyi sonradan Başlat menüsündeki **cullewie's apps** ile açabilirsin: kurulu sürümleri gösterir, **Güncellemeleri denetle** ile yenilerini arar, seçtiklerini **Kur** ile kurar.

Bazı kurulumlar (örneğin Chrome) kapatılmış hizmetleri geri açabiliyor. Bu yüzden uygulamalardan önce her hizmetin başlangıç türü kaydedilir, sonra hepsi eski haline döndürülür.

All-in bitince Microsoft Store kaldırılmış, winget kilitlenmiş, Windows Update kapalı olur. Uygulamalar winget kullanmaz, doğrudan üreticinin sunucusundan iner.

## NVIDIA sürücüsü güncellemesi

Uygulamalar penceresinde NVIDIA sürücüsü de bir satırdır (yalnızca NVIDIA ekran kartında görünür). Seçilince yeni sürücü indirilir, bilgisayar güvenli modda açılır ve eski sürücü DDU ile kaldırılır; oturum açınca yeni sürücü temiz kurulur, oyun profili ve ekran ayarların yeniden yazılır.

Her oturum açılışında arka planda NVIDIA'nın sitesine bakılır (**cullewie-apps-check** görevi). Yeni sürücü varsa sağ altta küçük bir kutu açılır: **Aç** uygulamalar penceresini açar, **Sonra** kapatır.

## Kurulan uygulamalar

- Google Chrome
- TeamSpeak 6 (beta)
- Steam
- Spotify
- FACEIT Anti-Cheat
- DDU (Display Driver Uninstaller)
- AMD Chipset Software (sadece AMD işlemcide)

Hepsi üreticinin kendi sunucusundan, en güncel sürümüyle iner ve dijital imzası kontrol edilir. Zaten kurulu olanlar atlanır.

## Seçenekler

`Install.ps1` üç seçenek alır:

- `-List`: uygulamaları ve kurulu sürümlerini JSON olarak verir. Hiçbir şey indirmez ve kurmaz.
- `-Check`: `-List`'e ek olarak, bu betiğin güncellediği uygulamalar için üreticinin sayfasındaki en yeni sürümü yazar.
- `-Only <ad>`: yalnızca adı verilen uygulamaları kurar ya da günceller.

---

Lisans: [MIT](LICENSE).
