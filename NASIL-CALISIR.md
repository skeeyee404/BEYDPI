# BEYDPI nasıl çalışır?

Bu doküman BEYDPI'nin arka planda tam olarak ne yaptığını adım adım anlatır. Kısa özet için
[README](README.md)'ye bakabilirsin.

- [1. Engel nasıl uygulanıyor?](#1-engel-nasıl-uygulanıyor)
- [2. BEYDPI engeli nasıl aşıyor?](#2-beydpi-engeli-nasıl-aşıyor)
- [3. Bir bağlantının yolculuğu](#3-bir-bağlantının-yolculuğu)
- [4. Kurulumda ne oluyor?](#4-kurulumda-ne-oluyor)
- [5. Bilgisayar açıldığında ne oluyor?](#5-bilgisayar-açıldığında-ne-oluyor)
- [6. Performans: bilgisayarı yorar mı?](#6-performans-bilgisayarı-yorar-mı)
- [7. Güvenlik: ne yapar, ne yapmaz?](#7-güvenlik-ne-yapar-ne-yapmaz)

---

## 1. Engel nasıl uygulanıyor?

Bir uygulama HTTPS ile bir sunucuya bağlanırken önce bir **TLS el sıkışması** yapılır. Bu el sıkışmanın ilk
paketi olan **ClientHello**, bağlanılmak istenen sitenin adını **SNI** (Server Name Indication) alanında
**şifrelenmemiş** olarak taşır:

```
TLS ClientHello
 ├─ Sürüm, rastgele sayı, şifreleme listesi ...
 └─ Uzantılar
     └─ server_name (SNI): "discord.com"   ← açık metin
```

Operatörün **DPI** (Derin Paket İnceleme) cihazı bu paketi okur. SNI alanında yasaklı bir ad görürse
(`discord.com`, `roblox.com` ...) bağlantıyı düşürür. Uygulama sonsuza kadar yanıt bekler.

Bunu BEYDPI geliştirilirken yaptığımız testlerle doğruladık:

| Test | Sonuç |
|---|---|
| Discord IP'sine `discord.com` adıyla bağlan | ❌ zaman aşımı |
| **Aynı IP'ye** başka bir adla bağlan | ✅ bağlanıyor |
| Başka bir IP'ye `discord.com` adıyla bağlan | ❌ zaman aşımı |

Yani engel **IP'ye göre değil, paketteki ada göre** uygulanıyor. Discord'da buna ek olarak operatör DNS'i yanlış
adres döndürüyor; Roblox'ta DNS doğru, sadece SNI engeli var.

## 2. BEYDPI engeli nasıl aşıyor?

DPI cihazları saniyede milyonlarca paketi incelemek zorunda oldukları için her bağlantının tamamını yeniden
birleştirip çözümleyemezler; genelde ilk paketi hızlıca tarayıp karar verirler. BEYDPI bundan faydalanır.

ClientHello'yu **SNI adının tam ortasından ikiye böler** ve iki ayrı **TLS kaydı** olarak, iki ayrı TCP paketiyle
gönderir:

```
Normal:     [ TLS kaydı: ...server_name="discord.com"... ]          → DPI "discord.com" görür → keser

BEYDPI:     [ TLS kaydı 1: ...server_name="d ]                      → DPI: tam ad yok
            [ TLS kaydı 2: iscord.com"...    ]                      → DPI: tam ad yok → geçirir
```

TLS standardı (RFC 8446) bir el sıkışma mesajının birden fazla kayda bölünmesine izin verir. Bu yüzden Discord ve
Roblox sunucuları iki parçayı sorunsuz birleştirir ve bağlantı normal şekilde kurulur. DPI cihazı ise iki parçanın
hiçbirinde tam adı göremez.

Bu yöntem testlerde **~250 ms**'de bağlantı kurdu. Bu, normal bir bağlantıyla aynı süre.

### Farklı operatörler: 11 yöntem ve paralel otomatik mod

Her operatör farklı bir DPI cihazı kullanabilir. Bazıları sadece ilk paketi okur, bazıları TLS kayıtlarını
birleştirip okur, bazıları sahte paketlerle (düşük TTL) veya ters sırayla gönderilen parçalarla aşılır. Bu yüzden
BEYDPI'de **11 yöntem** vardır:

| Yöntem | Paket nasıl gönderilir | Hangi DPI'ya karşı |
|---|---|---|
| `oob2` | Kaydın 1. baytından sonra **1 bayt TCP acil verisi** (URG) | Varsayılan, en hızlı; Kaspersky HTTPS taramasına da takılmaz |
| `oob` | Alan adının 1. harfinden sonra 1 bayt acil veri | Paketleri birleştirip okuyan DPI dahil |
| `disorder` | İlk 2 bayt TTL=1 ile düşürülür, Windows sonradan tekrar yollar (ters sıra) | **Vodafone Mobil** vb. hatlar |
| `fake` | Önce zararsız alan adlı **sahte ClientHello** (TTL=5), hemen ardından gerçeği | **Vodafone Net** vb. hatlar |
| `fake8` / `fake3` | `fake` ile aynı, operatör cihazı daha uzak (TTL=8) veya daha yakınsa (TTL=3) | Farklı ağ topolojileri |
| `mix` | `tlsrec` + `disorder` + `fake` bir arada | Birden fazla katman uygulayan DPI'lar |
| `tlsrec` | 2 TLS kaydı: `…d` + `iscord.com…` | Sadece tek kaydı okuyan DPI |
| `recfrag` | `tlsrec` + alan adı bölümü 1 baytlık TCP paketleri | TLS kayıtlarını birleştiren ama TCP'yi birleştirmeyen DPI |
| `multi` | Alan adı 3'er harflik kayıtlara: `…d` `isc` `ord` `.co` `m` `…` | İki kaydı birleştirebilen DPI |
| `frag` | Paketin başı 1 baytlık TCP parçaları | Sadece ilk TCP paketine bakan DPI (son çare) |

**Otomatik mod** (varsayılan) artık yöntemleri tek tek beklemek yerine **paralel** dener:

1. Proxy başladığında (veya ağ/operatör değiştiğinde) tüm yöntemleri aynı anda dener, gerçek ve sertifikası doğrulanmış
   bir bağlantı kurabilen **en hızlı** yöntemi (~2,5 saniyede) seçip `beydpi-strategy.txt` dosyasına kaydeder.
2. Çalışma sırasında bir yöntem engellenirse proxy aynı bağlantıyı sıradaki yöntemle tekrar dener.
3. Daha yavaş bir yöntem öğrenildiyse proxy belirli aralıklarla daha hızlı yöntemleri yeniden kontrol eder.

**İnternet kesintisi DPI ile karıştırılmaz.** Sunucuya TCP bağlantısı hiç kurulamıyorsa sorun yöntemde değil
ağdadır. Bu durumda proxy yöntem değiştirmez. Wi-Fi değişimi, modem yeniden başlaması gibi ağ değişiklikleri
algılanır ve öğrenilenler yenilenir.

**Cloudflare öncelikli şifreli DNS (NRPT + DoH):** Kurulum, Windows'un NRPT özelliğiyle yalnızca Discord ve Roblox
DNS sorgularını BEYDPI'nin yerel DNS sunucusuna (`127.53.53.53`) yönlendirir; sistemin genel DNS ayarına ve diğer
sitelere dokunmaz. Gerçek IP'ler **7 DoH ve 2 UDP** sunucusundan çözülür: Cloudflare (`1.1.1.1`, `1.0.0.1`,
`162.159.36.1`, `162.159.46.1`), Google (`8.8.8.8`, `8.8.4.4`), AdGuard (`94.140.14.140`) ve Quad9 (şifresiz UDP, `9.9.9.10:9953`,
`149.112.112.10:9953`). Vodafone gibi hatlarda `1.1.1.1` veya AdGuard engellense bile otomatik yedeğe geçer. Bulunan
IP'ler `beydpi-dns.txt` dosyasına önbelleklenir.

**Güvenlik:** Proxy sadece Discord ve Roblox alan adlarına aracılık eder, başka bir adres gelirse reddeder.
DNS cevabında yerel/özel ağ adresi (`10.x`, `192.168.x`, `127.x` vb.) gelirse kabul etmez.

### Neden diğer DPI araçlarıyla birlikte çalışmaz?

GoodbyeDPI ve zapret, WinDivert sürücüsüyle ağ kartından geçen paketleri yakalayıp değiştirir. BEYDPI'nin bölüp
gönderdiği paketler de o sürücüden geçer ve ikinci kez değiştirilir. Sonuç bozuk paketler ve kopan bağlantılardır.
Başka araçların `hosts` dosyasına eklediği Discord satırları da BEYDPI'nin yönlendirmesini ezer.

Bu yüzden `Kur / Onar` kurulumdan önce GoodbyeDPI, zapret (`winws`), DPIscord, SpoofDPI, ByeDPI, GreenTunnel,
PowerTunnel ve çalışan WinDivert sürücülerini arar. Bulursa uyarır ve onay verirsen durdurup otomatik başlamalarını
kapatır. `hosts` içindeki eski Discord/Roblox satırlarını da temizler (önce yedek alınır).

### Neden hosts + yerel proxy?

Paketi bölebilmek için bağlantının bir şekilde bizim elimizden geçmesi gerekiyor. Bunun iki yolu var:

| Yöntem | Kullanan | Dezavantajı |
|---|---|---|
| Ağ sürücüsü (WinDivert) ile tüm trafiği yakalamak | GoodbyeDPI, zapret | Sürücü kurulur, sistemin **tüm** trafiği incelenir |
| Uygulamaya DLL enjekte edip proxy'ye zorlamak | DPIscord | Uygulama dosyalarına müdahale edilir, sadece tek uygulama |
| **hosts ile sadece hedef adları yerel proxy'ye yönlendirmek** | **BEYDPI** | 443 portu boş olmalı |

BEYDPI üçüncü yolu seçer: Windows'un kendi `hosts` dosyası, **sadece** listedeki alan adlarını `127.0.0.1`'e
(bilgisayarın kendisine) yönlendirir. Böylece Discord, Roblox, tarayıcı ve güncelleyiciler gibi o adlara giden
**her program** otomatik olarak proxy'den geçer, başka hiçbir trafik geçmez.

## 3. Bir bağlantının yolculuğu

Discord açılıp `gateway.discord.gg` adresine bağlanmak istediğinde:

```
1. Discord       "gateway.discord.gg nerede?"
2. Windows       hosts dosyasına bakar → 127.0.0.1
3. Discord       127.0.0.1:443'e bağlanır, ClientHello gönderir
4. BEYDPI proxy  ClientHello'yu okur, SNI = "gateway.discord.gg"
5. BEYDPI proxy  Gerçek IP'yi sorar → https://1.1.1.1/dns-query (şifreli DNS)
                 → 162.159.130.234  (DNS kaydının süresi kadar önbellekte tutulur)
6. BEYDPI proxy  162.159.130.234:443'e bağlanır
7. BEYDPI proxy  ClientHello'yu öğrenilmiş yöntemle bölüp gönderir  ← DPI'nin atlatıldığı an
                 (cevap gelmezse sıradaki yöntemle tekrar dener)
8. Sonrası       Proxy iki taraf arasında baytları olduğu gibi aktarır.
                 Şifreli trafiği çözemez, okumaz, değiştirmez.
```

Proxy logunda (arayüzde **Günlük** sayfasında) bu şöyle görünür:

```
21:19:41 [+] Discord: discord.com bağlandı · oob2 · 138 ms
21:20:58 [+] Discord: media.discordapp.net bağlandı · oob2 · 146 ms
21:25:08 [+] Discord: gateway.discord.gg bağlandı · oob2 · 138 ms
```

> **Neden sertifika hatası olmuyor?** Proxy TLS'i sonlandırmaz, yani araya girip kendi sertifikasını sunmaz.
> Şifreleme doğrudan Discord/Roblox sunucusu ile senin uygulaman arasında kurulur, proxy sadece "kablo" görevi
> görür. Bu yüzden sertifika kurmaya gerek yoktur ve proxy trafiğin içeriğini göremez.

## 4. Kurulumda ne oluyor?

`Kur / Onar` sırasıyla şunları yapar:

0. **Ön kontroller:** Windows sürümü (10 1809+ / 11), PowerShell kısıtlaması, çakışan DPI programları
   (GoodbyeDPI, zapret vb.) ve 443 portunun boş olup olmadığı kontrol edilir. Sorun varsa Türkçe açıklamayla durur.
1. **hosts dosyası:** İlk değişiklikten önce yedek alınır (`hosts.beydpi.bak`). Ardından şu blok eklenir:
   ```
   # >>> BEYDPI BASLANGIC (otomatik - elle duzenlemeyin)
   # Servisler: Discord,Roblox
   127.0.0.1	discord.com
   127.0.0.1	gateway.discord.gg
   ...
   # <<< BEYDPI BITIS
   ```
   Başka araçlardan kalmış aynı alan adlarına ait satırlar silinir; dosyanın geri kalanına dokunulmaz. Blok zaten
   doğruysa dosya hiç yazılmaz.
2. **Zamanlanmış görev:** Görev Zamanlayıcı'ya `BEYDPI` adlı bir görev eklenir. Bu görev oturum açılışında
   çalışır, **yönetici yetkisi olmadan** normal kullanıcı olarak ve **pencere açmadan** (`conhost --headless`)
   başlar. Çökerse 1 dakika sonra kendini yeniden başlatır (en fazla 3 kez).
3. **Proxy başlatılır,** DNS önbelleği temizlenir, Discord yeniden açılır.

Yönetici izni sadece 1. ve 2. adımlar için (sistem dosyası ve görev kaydı) istenir. Proxy'nin kendisi yönetici
olarak **çalışmaz**.

`Kaldır` bunların hepsini geri alır: görev silinir, proxy durdurulur, hosts bloğu kaldırılır.

## 5. Bilgisayar açıldığında ne oluyor?

1. Oturum açarsın.
2. Görev Zamanlayıcı `BEYDPI` görevini başlatır.
3. `beydpi-proxy.ps1`, `beydpi-proxy.cs` dosyasını .NET derleyicisiyle belleğe derler (~1-2 saniye, diske exe
   yazılmaz) ve proxy'yi başlatır.
4. Proxy 127.0.0.1:443'te bekler. Bağlantı gelmedikçe **hiç CPU kullanmaz**.

Ekranda hiçbir pencere veya simge görünmez. Çalıştığını görmek istersen `BEYDPI.bat` durum ekranına ya da
Görev Yöneticisi → Ayrıntılar'daki `powershell.exe`'ye bakabilirsin.

## 6. Performans: bilgisayarı yorar mı?

**Hayır.** Aşağıdaki değerler 28 çekirdekli bir Windows 11 bilgisayarda gerçek ölçümlerdir:

| Durum | CPU | RAM |
|---|---|---|
| Boşta (bağlantı beklerken) | **%0** | ~7 MB fiziksel RAM |
| 1 saat normal Discord kullanımı | toplam **2,7 saniye** CPU (ortalama %0,0025) | ~7 MB fiziksel RAM |
| 100 eşzamanlı bağlantı | 0,5 saniye CPU, hepsi 2,8 saniyede başarılı | ~85 MB |
| 102 MB dosya indirme, tam hız | tüm işlemcinin **%0,28**'i | ~85 MB |

| Hız testi (102 MB Discord kurulum dosyası) | Hız |
|---|---|
| Doğrudan | 8,0 MB/sn |
| BEYDPI proxy üzerinden | 9,7 MB/sn |

Yani proxy hızı düşürmüyor; sınır internet hattının kendisi.

**Neden bu kadar hafif?**

- Proxy sadece bağlantının **ilk paketini** işler (birkaç yüz bayt). Sonrasında baytları hiçbir işlem yapmadan bir
  taraftan diğerine kopyalar.
- Şifreleme/şifre çözme **yapmaz**. CPU'yu en çok yoran şey budur ve BEYDPI'de yoktur.
- Bağlantı yokken iş parçacıkları uyur, sürekli çalışan bir döngü yoktur.
- Görüntülü sohbet, oyun içi ses ve Roblox oyun trafiği (UDP) proxy'den hiç geçmez.
- Windows boşta duran programın belleğini zamanla serbest bırakır. Görev Yöneticisi'nde "ayrılmış" bellek ~70 MB
  görünse de bunun büyük kısmı PowerShell/.NET çalışma ortamıdır ve fiziksel RAM'de yer kaplamaz.

**Ping'i etkiler mi?** Hayır. Proxy aynı bilgisayarda çalışır (127.0.0.1); araya eklenen gecikme mikrosaniye
düzeyindedir. VPN'den farklı olarak trafik başka bir ülkedeki sunucuya gitmez.

## 7. Güvenlik: ne yapar, ne yapmaz?

**Yapar:**

- `hosts` dosyasına sadece listedeki alan adları için `127.0.0.1` satırları ve Windows DNS istemcisine sadece bu servisler için NRPT kuralı (`127.53.53.53`) ekler.
- Gerçek IP adreslerini öğrenmek için Cloudflare, Google, AdGuard üzerinden DoH veya Quad9 üzerinden UDP sunucularına sorgu gönderir.
  Sorguda sadece alan adı bulunur (ör. `discord.com`).
- Arayüz açıldığında yeni sürüm olup olmadığını göstermek için GitHub Releases API'sinden yalnızca son sürüm numarasını okur (kişisel veri veya cihaz bilgisi göndermez).
- Kendi klasörüne `beydpi.log` (en fazla 512 KB), `beydpi-strategy.txt`, `beydpi-dns.txt` ve bağlantı testi çalıştırılırsa `beydpi-rapor.txt` yazar.
- Kurulumda GoodbyeDPI, zapret, SplitWire gibi çakışan programları **sadece sen onay verirsen** durdurur ve otomatik başlamalarını kapatır. Onları silmez.

**Yapmaz:**

- ❌ İnternetten dosya indirmez, otomatik güncelleme kurmaz, başka program çalıştırmaz.
- ❌ Şifreli trafiği çözmez, okumaz, kaydetmez, değiştirmez.
- ❌ Sürücü kurmaz, Discord/Roblox dosyalarına dokunmaz, DLL enjekte etmez.
- ❌ Kurulum genel DNS ayarını korur. Cloudflare sistem DNS seçeneğini Ayarlar’dan ayrıca açabilirsin.
- ❌ Hiçbir sunucuya veri, istatistik veya telemetri göndermez.
- ❌ Yönetici yetkisiyle sürekli çalışmaz (sadece kurulum/kaldırma anında).

Tüm kaynak kodu beş dosyadır. İstersen her satırını okuyabilirsin:
[`BEYDPI.bat`](BEYDPI.bat) · [`beydpi-gui.ps1`](beydpi-gui.ps1) · [`beydpi.ps1`](beydpi.ps1) · [`beydpi-proxy.ps1`](beydpi-proxy.ps1) ·
[`beydpi-proxy.cs`](beydpi-proxy.cs)

VirusTotal sonuçları ve dosya özetleri (SHA256) için [README → Güvenlik](README.md#guvenlik)'e bak.
