<p align="center"><img src="img/banner.webp" width="840" alt="cullewie's apps"></p>

Format sonrası Windows 11'i oyuna hazırlar ve uygulamalarını kurar. Windows ve ekran kartı bölümü, [cullewie's progress](https://github.com/cullewie/cullewie-s-progress)'in All-in modudur.

<p align="center"><img src="img/uygulamalar.webp" width="760" alt="Uygulama penceresi: NVIDIA sürücüsü, Chrome, TeamSpeak, Steam, Spotify, FACEIT AC ve DDU"></p>

## Kurulum

PowerShell'i **yönetici olarak** aç ve çalıştır:

```powershell
iwr https://raw.githubusercontent.com/cullewie/cullewie-s-apps/main/IWR.ps1 -useb | iex
```

1. Pencere bilgisayarını ve yapılacakları gösterir. Kurulum 15 saniye sonra kendiliğinden başlar.
2. Bilgisayar birkaç kez yeniden başlar. Her açılışta Windows'a giriş yap, kurulum kaldığı yerden sürer.
3. Windows bölümü bitince uygulama penceresi açılır. **Kur** seçilenleri kurar, **Geç** hiçbirini kurmaz.
4. En sonda kurulum özeti gelir.

Kurulum Microsoft Store'u ve Xbox'ı kaldırır, Windows Update'i kapatır. Bütün değişiklikler: [Ne değişir](https://github.com/cullewie/cullewie-s-progress#ne-değişir).

### Yalnız uygulama penceresi

Windows kurulumunu başlatmaz, yalnız uygulama penceresini kurar ve açar:

```powershell
$AppsOnly = 1; iwr https://raw.githubusercontent.com/cullewie/cullewie-s-apps/main/IWR.ps1 -useb | iex
```

## Uygulama penceresi

Başlat menüsünde **cullewie's apps** adıyla durur.

| Düğme | İşlevi |
|---|---|
| **Kur** | Seçilen uygulamaları kurar veya günceller |
| **Güncellemeleri denetle** | NVIDIA sürücüsünün, TeamSpeak'in ve DDU'nun yeni sürümünü arar |
| **Bilgisayar** | Donanımı, BIOS bilgisini ve kurulumun yaptığı ayarların şu anki halini gösterir |
| **Ekran ayarları** | Ölçekleme ve renk ayarlarını açar (NVIDIA veya AMD ekran kartı) |
| **Tema** | Masaüstünü, kilit ekranını ve hesap resmini seçilen renge çevirir |

Kurulan uygulamalar: Google Chrome, TeamSpeak 6, Steam, Spotify, FACEIT Anti-Cheat ve DDU. Hepsi üreticinin sunucusundan iner. Dijital imzası tutmayan dosya çalıştırılmaz.

**Bilgisayar** ekranı, ROG STRIX X870-A GAMING WIFI anakartta (BIOS 2503 ve 2604) RAM, FCLK, voltaj, zamanlama ve PBO ayarlarını da gösterir. Okunamayan değer görünmez, nedeni kayıtlarla geliştiriciye gönderilir.

### Tema

<p align="center"><img src="img/tema.webp" width="760" alt="Tema renkleri: turuncu, turkuaz, su yeşili, koyu yeşil"></p>

Resimler [logo](https://github.com/cullewie/logo) deposundan iner.

### NVIDIA sürücüsü

Yeni sürücü çıkınca sağ altta bir bildirim açılır. Güncelleme seçilince bilgisayar güvenli modda yeniden başlar ve eski sürücü silinir. Oturum açılınca yeni sürücü kurulur, oyun profili ve ekran ayarları yeniden uygulanır.

## Lisans

[MIT](LICENSE)
