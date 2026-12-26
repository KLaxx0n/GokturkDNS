# GöktürkDNS

Windows için geliştirilmiş, modern arayüzlü, hafif ve açık kaynaklı **DNS ve DNS-over-HTTPS (DoH)** yönetim aracı.

Tek tıkla güvenli veya reklam engelleyici DNS sunucularına geçiş yapabilir, canlı ağ gecikmesini (ping, jitter, paket kaybı) grafik üzerinden takip edebilir ve istediğiniz zaman tek tuşla önceki DNS ayarlarınıza geri dönebilirsiniz.

---

## Özellikler

- **Tek Tıkla Bağlan / Kes:** Aktif ağ bağdaştırıcısını otomatik algılar; bağlantıyı kestiğinizde önceki DNS ayarınızı (veya DHCP otomatiğini) geri yükler.
- **Discord ve Roblox Erişimi:** Bağlıyken bu sitelerin ilk TLS paketini bölerek site adına bakan engeli aşar. Uygulama açık kalmalıdır; pencereyi kapatınca bildirim alanında çalışmaya devam eder.
- **DNS over HTTPS (DoH) Desteği:** Windows'un desteklediği sistemlerde DNS sorgularını şifreler.
- **Hazır DNS Sunucuları:**
  - **Cloudflare** (`1.1.1.1`, `1.0.0.1`) — Filtresiz
  - **Google** (`8.8.8.8`, `8.8.4.4`) — Filtresiz
  - **Cloudflare Güvenlik** (`1.1.1.2`, `1.0.0.2`) — Zararlı site koruması
  - **Quad9** (`9.9.9.9`, `149.112.112.112`) — Zararlı site koruması
  - **AdGuard** (`94.140.14.14`, `94.140.15.15`) — Reklam ve zararlı site engelleme
- **Canlı Analiz ve Hız Testi:** Tüm sunucuların gecikme sürelerini ölçer, anlık ping, jitter, paket kaybı ve DNS çözümleme süresini grafikle gösterir.
- **Hızlı Ayarlar:** Reklam engelleme, zararlı site koruması, DoH, açılışta otomatik bağlanma, pencereyi üstte tutma ve tek tıkla DNS sıfırlama.

---

## Nasıl İndirilir ve Çalıştırılır?

### Yöntem 1: ZIP Olarak İndirme (En Kolay)

1. Bu sayfanın sağ üstündeki yeşil **`<> Code`** butonuna tıklayın.
2. Açılan menüden **`Download ZIP`** seçeneğine tıklayın.
3. İndirilen `.zip` dosyasını sağ tıklayıp **Tümünü Ayıkla** diyerek bir klasöre çıkartın.
4. Klasörün içindeki **`GöktürkDNS.cmd`** dosyasına çift tıklayın.
5. Windows yönetici izni (UAC) istediğinde **Evet** diyerek onaylayın.

### Yöntem 2: Git ile İndirme

```powershell
git clone https://github.com/KLaxx0n/GokturkDNS.git
cd GokturkDNS
.\GöktürkDNS.cmd
```

---

## Gereksinimler

- **İşletim Sistemi:** Windows 10 / Windows 11
- **Yetki:** DNS ayarlarını değiştirebilmek için Yönetici (Administrator) izni gerektirir (başlatıcı otomatik olarak ister).
- **DoH Desteği:** Windows 11 veya DoH (`Set-DnsClientDohServerAddress`) destekleyen güncel Windows 10 sürümleri.

---

## Proje Dosyaları

| Dosya | Açıklama |
| :--- | :--- |
| `GöktürkDNS.cmd` | `GöktürkDNS.exe`'yi başlatır, yoksa önce derler |
| `Derle.ps1` | `GöktürkDNS.exe`'yi Windows'un kendi C# derleyicisiyle üretir |
| `Uygulama.cs` | Exe girişi, Windows vekil ayarı ve çökme koruması |
| `Motor.cs` | Engel aşma motoru ve gecikme ölçümleri |
| `DnsTusu.ps1` | Ana uygulama akışı, arayüz olayları ve canlı gecikme ölçümleri |
| `DnsCore.ps1` | DNS okuma/değiştirme, DoH yapılandırması ve yedekleme mantığı |
| `Arayuz.xaml` | WPF arayüz tasarımı |
| `GokturkDNS.ico` | Uygulama simgesi |

---

## Bilgilendirme

- **DoH bir VPN değildir:** Yalnızca DNS sorgularını şifreler; IP adresinizi gizlemez ve diğer ağ trafiğinizi şifrelemez.
- **Kayıt Defteri:** Uygulama, önceki DNS ayarınızı geri yükleyebilmek ve tercihlerinizi saklamak için `HKLM:\SOFTWARE\DnsTusu` anahtarını kullanır. Engel aşma açıkken Windows vekil ayarını geçici olarak `127.0.0.1`'e çevirir ve Roblox adreslerini yerel motora yönlendiren bir DNS kuralı (NRPT, `GokturkDNS` etiketli) ekler; kapanınca ikisini de geri alır. Ayarlardaki **Sıfırla** butonu ile bu yedeği temizleyip DNS'i otomatiğe döndürebilirsiniz.
