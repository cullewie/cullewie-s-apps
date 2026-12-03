# cullewie-s-apps

Format sonrası tek komut: önce [cullewie-s-progress](https://github.com/cullewie/cullewie-s-progress)'in **All-in** kurulumunu kendiliğinden yapar, sonra uygulamaları kurar.

Başlat menüsünde **PowerShell**'e sağ tıkla, **Yönetici olarak çalıştır**'ı seç ve şu komutu yapıştır:

```powershell
iwr 'https://github.com/cullewie/cullewie-s-apps/raw/refs/heads/main/IWR.ps1' -useb | iex
```

All-in mod sormadan başlar ve kendi penceresinde sonuna kadar ilerler; her yeniden başlatmada oturum açman yeterli. All-in tamamen bitip bilgisayar son kez yeniden başladıktan sonra, oturum açınca **cullewie's apps** penceresi açılır ve eksik ya da güncellenecek uygulamaları kendiliğinden kurar. Bunu kendi oturum açma görevi yapar (**cullewie-apps**); işi bitince kendini siler.

Pencereyi sonradan Başlat menüsündeki **cullewie's apps** ile açabilirsin: kurulu sürümleri gösterir, **Güncellemeleri denetle** ile yenilerini arar, seçtiklerini **Kur** ile kurar.

Bazı kurulumlar (örneğin Chrome) kapatılmış hizmetleri geri açabiliyor. Bu yüzden uygulamalardan önce her hizmetin başlangıç türü kaydedilir, sonra hepsi eski haline döndürülür.

All-in bitince Microsoft Store kaldırılmış, winget kilitlenmiş, Windows Update kapalı olur. Uygulamalar winget kullanmaz, doğrudan üreticinin sunucusundan iner.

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
