<div align="center">

# 🛡️ GöktürkDNS

**Windows için modern, hafif ve açık kaynaklı DNS, DoH ve Ağ İzleme Aracı**

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%2F%2011-0078D6?style=for-the-badge&logo=windows)](https://github.com/KLaxx0n/GokturkDNS)
[![Tech](https://img.shields.io/badge/C%23%20%2B%20WPF%20%2B%20PowerShell-.NET%204.x-512BD4?style=for-the-badge)](https://github.com/KLaxx0n/GokturkDNS)
[![DoH](https://img.shields.io/badge/DNS%20over%20HTTPS-Destekli-2DE0C4?style=for-the-badge)](https://github.com/KLaxx0n/GokturkDNS)

Tek tıkla güvenli veya reklam engelleyici DNS sunucularına geçin, canlı ağ gecikmesini (Ping, Jitter, Paket Kaybı) grafik üzerinden takip edin ve istediğiniz an tek tuşla önceki DNS ayarlarınıza geri dönün.

[İndirme ve Kurulum](#-indirme-ve-çalıştırma) • [Özellikler](#-öne-çıkan-özellikler) • [DNS Sunucuları](#-hazır-dns-sunucuları) • [Derleme](#yöntem-3-kaynak-koddan-kendiniz-derleyin) • [SSS](#-sıkça-sorulan-sorular)

</div>

---

## ✨ Öne Çıkan Özellikler

- **Tek Tıkla Bağlan / Kes:** Aktif internet bağdaştırıcısını otomatik algılar; bağlantıyı kestiğinizde önceki statik DNS ayarınızı veya DHCP otomatiğini eksiksiz geri yükler.
- **DNS over HTTPS (DoH) Desteği:** Windows'un desteklediği sürümlerde DNS sorgularını şifreleyerek ağ dinlemelerine karşı koruma sağlar.
- **Discord ve Roblox Erişimi:** Bağlıyken ilgili trafiğin ilk TLS paketini işleyerek site adına bakan engelleri aşar. Pencere kapatıldığında bildirim alanında (system tray) çalışmaya devam eder.
- **Canlı Ağ Analizi ve Grafik:** Anlık **Ping**, **Jitter**, **Paket Kaybı** ve **DNS Çözümleme Süresi** ölçümlerini gerçek zamanlı grafikle sunar.
- **Sunucu Hız Testi:** Tüm tanımlı DNS sunucularının yanıt sürelerini ölçerek en hızlı sunucuyu seçmenize yardımcı olur.
- **Hızlı Güvenlik Anahtarları:** Tek tıkla reklam engelleme, zararlı site koruması, DoH, açılışta otomatik bağlanma, pencereyi üstte tutma ve DNS sıfırlama.
- **Harici Bağımlılık Yok:** .NET Framework 4.x ve Windows bileşenleri dışında hiçbir üçüncü parti kurulum gerektirmez.

---

## 🌐 Hazır DNS Sunucuları

| Sunucu | IPv4 Adresleri | DoH (Şifreli DNS) | Reklam Engelleme | Zararlı Site Koruması |
| :--- | :--- | :---: | :---: | :---: |
| **Cloudflare** | `1.1.1.1`, `1.0.0.1` | ✅ | ❌ | ❌ |
| **Google** | `8.8.8.8`, `8.8.4.4` | ✅ | ❌ | ❌ |
| **Cloudflare Güvenlik** | `1.1.1.2`, `1.0.0.2` | ✅ | ❌ | ✅ |
| **Quad9** | `9.9.9.9`, `149.112.112.112` | ✅ | ❌ | ✅ |
| **AdGuard** | `94.140.14.14`, `94.140.15.15` | ✅ | ✅ | ✅ |

---

## 📥 İndirme ve Çalıştırma

### Yöntem 1: ZIP Olarak İndirme (En Kolay)

1. Sayfanın sağ üstündeki yeşil **`<> Code`** butonuna tıklayın.
2. **`Download ZIP`** seçeneği ile arşivi indirin.
3. İndirilen `.zip` dosyasına sağ tıklayıp **Tümünü Ayıkla** diyerek bir klasöre çıkartın.
4. Klasördeki **`GöktürkDNS.exe`** (veya **`GöktürkDNS.cmd`**) dosyasına çift tıklayın.
5. Windows yönetici izni (UAC) istediğinde **Evet** diyerek onaylayın.

### Yöntem 2: Git ile İndirme

```powershell
git clone https://github.com/KLaxx0n/GokturkDNS.git
cd GokturkDNS
.\GöktürkDNS.exe
```

### Yöntem 3: Kaynak Koddan Kendiniz Derleyin

Projede harici Visual Studio veya .NET SDK kurulumuna gerek yoktur; `Derle.ps1` Windows'un dahili C# derleyicisini (`csc.exe`) kullanarak tüm kaynakları tek bir `.exe` dosyasında birleştirir:

```powershell
.\Derle.ps1
```

---

## 📋 Sistem Gereksinimleri

- **İşletim Sistemi:** Windows 10 veya Windows 11
- **Yetki:** Ağ bağdaştırıcısı DNS ayarlarını değiştirmek için **Yönetici (Administrator)** izni (manifest üzerinden otomatik istenir)
- **DoH Desteği:** `Set-DnsClientDohServerAddress` komutunu destekleyen Windows 11 veya güncel Windows 10 sürümleri

---

## 📁 Proje Mimarisi

| Dosya | Açıklama |
| :--- | :--- |
| `GöktürkDNS.exe` | Derlenmiş, tek tıkla çalıştırılabilir ana uygulama |
| `GöktürkDNS.cmd` | `GöktürkDNS.exe` yoksa `Derle.ps1` ile derleyip başlatan yardımcı betik |
| `Derle.ps1` | Windows dahili C# derleyicisiyle (`csc.exe`) kaynakları tek `.exe` olarak paketler |
| `Uygulama.cs` | Uygulama giriş noktası, vekil sunucu yönetimi, bildirim alanı ve çökme koruması |
| `Motor.cs` | Ağ gecikmesi ölçümleri ve trafik işleme motoru |
| `DnsTusu.ps1` | WPF arayüz olayları, canlı grafik çizimi ve kullanıcı tercihleri |
| `DnsCore.ps1` | DNS okuma/değiştirme, DoH yapılandırması ve yedekleme/geri yükleme mantığı |
| `Arayuz.xaml` | Modern koyu temalı WPF kullanıcı arayüzü |
| `Uygulama.manifest` | Yönetici izni (UAC) ve DPI farkındalığı yapılandırması |
| `GokturkDNS.ico` | Uygulama simgesi |

---

## 🔒 Güvenlik, Gizlilik ve Sistem Değişiklikleri

- **Sıfır Kişisel Veri / Telemetri:** Uygulama hiçbir kullanıcı verisi toplamaz, dış sunuculara log veya analitik göndermez.
- **DoH Bir VPN Değildir:** DNS over HTTPS yalnızca alan adı (DNS) sorgularını şifreler; IP adresinizi gizlemez ve genel internet trafiğinizi şifrelemez.
- **Kayıt Defteri ve Ağ Ayarları:**
  - Önceki DNS ayarınızı ve uygulama tercihlerinizi saklamak için yalnızca `HKLM:\SOFTWARE\DnsTusu` anahtarı kullanılır.
  - Bağlıyken Windows vekil ayarı geçici olarak `127.0.0.1` üzerine alınır ve `GokturkDNS` etiketli yerel DNS kuralı (NRPT) eklenir; uygulama kapatıldığında veya bağlantı kesildiğinde tüm geçici ayarlar otomatik olarak geri alınır.
  - **Ayarlar → Sıfırla** butonu ile kayıtlı yedek temizlenip DNS tamamen otomatiğe (DHCP) döndürülebilir.

---

## ❓ Sıkça Sorulan Sorular

<details>
<summary><strong>Windows "Bilgisayarınızı korudu" (SmartScreen) uyarısı çıkarsa ne yapmalıyım?</strong></summary>

İndirilen açık kaynak uygulamalar dijital imza taşımadığı için Windows SmartScreen uyarı gösterebilir. **Ek bilgi → Yine de çalıştır** seçeneğini kullanabilir veya **Yöntem 3** ile `.\Derle.ps1` çalıştırarak `.exe` dosyasını kendi bilgisayarınızda doğrudan kaynak koddan derleyebilirsiniz.

</details>

<details>
<summary><strong>Uygulama neden yönetici izni istiyor?</strong></summary>

Windows'ta ağ bağdaştırıcılarının DNS ayarlarını değiştirmek, DoH kuralları eklemek ve sistem düzeyinde DNS önbelleğini temizlemek yalnızca Yönetici (Administrator) yetkisiyle yapılabilir.

</details>

<details>
<summary><strong>Kendi eski DNS ayarlarıma nasıl dönerim?</strong></summary>

Ana ekrandaki **Kes** butonuna bastığınızda uygulama bağlantı öncesi DNS ayarınızı otomatik geri yükler. Tamamen modemin/DHCP'nin verdiği varsayılan DNS'e dönmek için **Ayarlar → Sıfırla** butonunu kullanabilirsiniz.

</details>
