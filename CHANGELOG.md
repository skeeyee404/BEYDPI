# Değişiklik Günlüğü

## [2.4.0] - 2026-12-21

- Windows kurulumunda ağ bağdaştırıcısının DNS ayarı korunur. Cloudflare seçeneği Ayarlar bölümünde kalır.
- Ağ değiştiğinde Windows üzerinde BEYDPI kendi DNS önbelleğini temizler.
- Discord güncellemelerinde hızlı bağlantı sıfırlamaları ve uzun zaman aşımları ayrı ele alınır. Parçalı TLS başlangıç mesajları işlenir.
- Windows tanısı, yerel proxy ile doğrudan HTTPS sonuçlarını karşılaştırır. Güncelleme listesi isteği sistemin TLS ayarını kullanır.
- Linux motorunda ilk TLS hata yanıtının başarılı sayılması düzeltildi.
- macOS paketleri ayrı beta kanalında kalır.

Vodafone ve Linyit hatlarında masaüstü istemcisinin açılışı henüz doğrulanmadı.

## [macOS 2.4.0-beta.1] - 2026-12-21

- Apple Silicon ve Intel için ayrı DMG paketleri, SwiftUI arayüzü ve menü çubuğu eklendi.
- Discord ve Roblox seçimi, 19 bağlantı yöntemi, HTTPS testi ve Discord tanı özeti eklendi.
- Oturum açılışında uygulamayı açma, sürüm kontrolü ve yönlendirme temizleme seçenekleri eklendi.
- Paylaşılan Linux ve macOS motoru ilk TLS yanıtında hata uyarısını başarılı bağlantı saymıyor.

## [2.3.4] - 2026-12-21

- Windows otomatik modunda Discord güncellemesi sırasında TLS kesilirse proxy, DNS yanıtında varsa ikinci adresi aynı yöntemle dener. Son çalışan adresi önceliklendirir.
- Güncelleme isteği artık 19 ayrı ön testin tamamlanmasını beklemez.
- Bağlantı testi Windows kararlı sürümünün güncelleme listesini kontrol eder. Discord tanısı son beş dakikadaki güncelleyici ve proxy olaylarını yerel saatte gösterir.
- İlk adresin bağlantıyı sıfırladığı senaryo yerel testlere eklendi.

## [2.3.3] - 2026-12-21

### Düzeltilenler
- Windows Discord güncelleme bağlantılarında ilk TLS kaydından sonra kesilen yanıtlar için yöntem seçimi iyileştirildi. Sunucunun başlangıç yanıtı istemciye iletilmeden önce kontrol edilir.
- TLS denemelerinin hata nedenleri günlüğe eklenir. TLS 1.2 ve 1.3 için yerel testler eklendi.
- Vodafone AS8386 üzerinde istemci açılışı henüz doğrulanmadı.

## [2.3.2] - 2026-12-21

### Düzeltilenler
- Windows masaüstü güncelleyicisinin "updates.discord.com" ve "*.dl2.discordapp.net" uçları için TLS/HTTP doğrulamasına dayalı ayrı yöntem sıralaması eklendi.
- Geçici bağlantı hatalarının yöntemleri kalıcı olarak devre dışı bırakması önlendi. Ağ değişince güncelleme profilleri temizlenir.
- İkinci doğrulamayı geçemeyen yöntem artık başarılı kabul edilmiyor.

## [2.3.1] - 2026-12-21

### Yeni
- 📡 **`tlsrecmid` ve `tlsrec2` eklendi (toplam 19 yöntem):** Hiperonline ve sıkı DPI hatları için SNI ortasından (`tlsrecmid`) ve 5. bayttan (`tlsrec2`) iki TLS kaydına bölme yöntemleri eklendi (Windows ve Linux).

### Düzeltilenler
- **Vodafone Net `AS15924` için `tlsrec` önceliği (`StrategyScore`):** Eski `idx * 60` puanlaması indeks 13'teki `tlsrec` (82 ms) yerine `oob` (86 ms) seçtiriyordu. Yeni puanlama OOB'siz çalışan yöntemleri (ör. `splitsni`, `split2`, `tlsrec`) önceliklendirir; böylece hem Cloudflare hem Google Cloud (`stable.dl2.discordapp.net`) uyumu sağlanır.
- **`HostDead` döngü hatası giderildi:** `updates.discord.com` gibi bir adreste `oob` bağlantı sonrası kesildiğinde `Handle()` içindeki yedek döngü artık `IsDeadForHost()` kontrolü yaparak aynı yöntemi tekrar denemiyor.
- **Google Cloud yedek listesi genişletildi:** `*.dl2.discordapp.net` OOB'siz yedek listesine `tlsrec`, `tlsrecmid`, `tlsrec2`, `disordertls`, `recfrag`, `multi` eklendi.

## [2.3.0] - 2026-12-21

### Yeni
- ☁️ **Otomatik güvenli Cloudflare sistem DNS (`1.1.1.1` / `1.0.0.1` + Windows 11 şifreli DoH):**
  - Kurulum (`install`) aktif ağ bağdaştırıcısını otomatik olarak **Cloudflare DNS** (`1.1.1.1`, `1.0.0.1` + IPv6 varsa `2606:4700:4700::1111` / `::1001`) ve Windows 11 şifreli DoH (`AutoUpgrade`) ayarına geçirir.
  - **Otomatik geri alma:** Değişiklikten hemen sonra `Resolve-DnsName` ile doğrulama yapılır; operatör `1.1.1.1`'i engelliyorsa internet kesilmesin diye önceki DNS/DHCP ayarına otomatik dönülür.
  - **Ayarlar & Konsol kontrolü:** Arayüzde **Ayarlar → Sistem DNS (Cloudflare 1.1.1.1)** kartından tek tıkla açıp kapatabilirsin; `BEYDPI.bat konsol` menüsüne **`[9] Cloudflare DNS`** eklendi.
  - **Temiz kaldırma (`uninstall`):** Önceki DNS ayarını (`beydpi-sysdns.json` yedeğinden) veya otomatik DHCP'yi geri yükler.
  - İstemeyenler için `beydpi.ps1 -Action install -SkipSystemDns` seçeneği eklendi.

### Düzeltilenler
- `BEYDPI.bat konsol` içindeki `:yontem` menüsündeki eski `fake`/`mix` girdileri güncel 17 yöntemle eşitlendi.

## [2.2.0] - 2026-12-21

### Yeni
- 🚀 **Gerçek ByeDPI/Zapret motoru (17 çalışan yöntem):** Windows 11'de `%0` çalışan kırık `TransmitFile` / `fake*` / `mix*` yöntemleri kaldırıldı (artık `%TEMP%` geçici dosya ve 2-slot darboğazı yok). Yerine gerçek `hufrea/byedpi` (`send_oob`: tek `MSG_OOB` paketi + `'a'`) ve Vodafone topluluk profilleri eklendi:
  - `splitsni`, `split2` (hem Cloudflare hem Google Cloud'da çalışan en hızlı yöntemler)
  - `oob2` (`-o1`), `oob` (`-o1+s`), `oobmid`
  - `oobdis` (`-o1+s -d3+s`, Vodafone profili)
  - `disoob` (`-q1`), `disoobsni` (`-q1+s`)
  - `splitdis` (`-s1 -d2+s`), `oobtls` (`--tlsrec 1+s --oob 1+s`)
  - `disordersni`, `disordertls`, `disorder`, `tlsrec`, `recfrag`, `multi`, `frag`
- 🐧 **Linux / Fedora motoru (`linux/beydpi.py`):** Aynı 17 stratejiyle güncellendi.

### Düzeltilenler
- **Google Cloud (`stable.dl2.discordapp.net`) OOB uyumsuzluğu çözüldü:** Discord masaüstü güncelleyicisinin bağlandığı Google Cloud (`34.126.226.51`) tüm TCP `URG`/`OOB` yöntemlerini reddettiği için `splitsni` / `split2` en başa alındı; `BuildOrder()` ve `Diagnose()` içinde `*.dl2.discordapp.net` için otomatik OOB'siz yedek deneme eklendi.
- **Bağlantı testi doğrulaması:** `updates.discord.com` ve `stable.dl2.discordapp.net` artık `Bağlantı testi` uç noktalarında da doğrulanıyor (9/9 Discord + Roblox).

## [2.1.3] - 2026-12-21

### Düzeltilenler
- **TLS 1.3 ile yöntem testi (`Probe`):** `Bağlantı testi` ve açılış kontrolü (`Tune`) artık TLS 1.2'ye zorlamak yerine **TLS 1.3** (`Tls13 | Tls12`) kullanıyor. Vodafone Net gibi TLS 1.2 açık sunucu sertifikasını okuyan DPI'larda testin tüm yöntemlere yanlışlıkla "geçemedi" demesi giderildi.
- **Alan adı bazlı başarısız yöntem atlama (`HostDead`):** Örneğin `updates.discord.com` `oob` ile bağlantı sonrası kesilirse bir sonraki denemede aynı yöntemde dönmek yerine otomatik olarak `split2`, `splitsni`, `disordersni` gibi sıradaki yönteme geçer.

## [2.1.2] - 2026-12-21

### Düzeltilenler
- **Discord masaüstü istemcisi ("Update Failed"):** `updates.discord.com`'un yönlendirdiği `stable.dl2.discordapp.net`, `canary.dl2.discordapp.net`, `ptb.dl2.discordapp.net`, `dl2.discordapp.net` ve `router.discordapp.net` alan adları `hosts` listesine eklendi (hem Windows hem Linux). Tarayıcıda Discord açılırken masaüstü uygulamasının güncelleme indirmesinin takılması giderildi.

## [2.1.1] - 2026-12-21

### Yeni
- 📡 **`split2` ve `splitsni` yöntemleri (toplam 21 yöntem):** Vodafone Net (`AS8386` / `AS15924`) için `zapret --dpi-desync=multisplit` karşılığı olan `split2` (2. bayttan TCP bölme) ve `splitsni` (2. bayt + SNI ortasından 3 TCP parçası) eklendi (Linux sürümüne de eklendi).

### Düzeltilenler
- **Bağlantı sonrası DPI kesintisi tespiti:** `ServerHello` (`0x16`) geldikten hemen sonra DPI bağlantıyı keserse (`Discord Update Failed` döngüsü), proxy artık o yönteme takılı kalmayıp `FailStreak` artırır ve sonraki bağlantıda sıradaki yöntemi dener.
- **`Tune()` yedek IP denemesi:** Açılışta ilk IP'de tüm yöntemler başarısız olursa varsa ikinci IP üzerinden tekrar dener.

## [2.1.0] - 2026-12-21

### Yeni
- 🐧 **Fedora ve Linux desteği ([`linux/`](linux/README.md)):** Windows'taki aynı sıfır-bağımlılıklı mantıkla çalışan **Python 3** motoru (`linux/beydpi.py`) ve tek komutluk kurulum betiği (`linux/beydpi.sh`) eklendi.
  - **Fedora SELinux uyumlu:** `/etc/hosts` dosyasını yerinde güncelleyerek `net_conf_t` etiketini korur.
  - **`systemd` servisi:** `beydpi.service` olarak arka planda ve sistem açılışında otomatik çalışır.
  - **9 şifreli DNS (DoH + Quad9 9953) + 9 DPI atlatma yöntemi:** `oob2`, `oob`, `disordersni`, `disordertls`, `disorder`, `tlsrec`, `recfrag`, `multi`, `frag` ve `./beydpi.sh test` bağlantı testi.

## [2.0.1] - 2026-12-21

### Yeni
- 📡 **8 yeni DPI atlatma yöntemi (toplam 19 yöntem):**
  - `disordersni`: Alan adının 1. harfine kadar `TTL=1` ile düşürülür; alan adının devamı DPI'ya önce ulaşır (Vodafone için).
  - `disordertls`: `tlsrec` + `disordersni` (iki TLS kaydı, ilk kayıt `TTL=1` ile düşürülüp ters sırayla gider).
  - `fake4`, `fake6`, `fake7`: `TTL=4`, `TTL=6`, `TTL=7` sahte paket seçenekleri (mevcut `fake3`, `fake`, `fake8` yanına).
  - `mix4`, `mix6`, `mix7`: `TTL=4`, `TTL=6`, `TTL=7` `mix` seçenekleri.

### Düzeltilenler
- **Daha hızlı sahte paket (TCP Fast Retransmit):** `fake*` ve `mix*` yöntemlerinde son 3 bayt 1'er baytlık ayrı parçalarla gönderilerek sunucudan 3 DupACK tetiklenir ve gerçek paket anında yeniden iletilir.
- **Paralel testte `TransmitFile` sınırı:** Windows aynı anda en fazla 2 `TransmitFile` çağrısını desteklediği için `ProbeAll` artık `fake*` ve `mix*` yöntemlerini 2'şerli işçi kuyruğuyla dener; `fake` bekleme süresi artırıldı.

## [2.0.0] - 2026-12-20

### Yeni
- 📡 **Vodafone Net ve Vodafone Mobil desteği:** 5 yeni atlatma yöntemi eklendi (`disorder`, `fake`, `fake8`, `fake3`, `mix`) — toplam **11 yöntem**.
  - `fake` / `fake8` / `fake3`: Önce düşük TTL'li sahte bir ClientHello gönderir; DPI sahte pakete izin verirken gerçek paket sunucuya ulaşır (Vodafone Net vb.).
  - `disorder`: Paketin başını ters sırayla ulaştırır (Vodafone Mobil vb.).
  - `mix`: `fake`, `disorder` ve `tlsrec` bir arada.
- ⚡ **Paralel yöntem öğrenme:** Otomatik mod artık tüm yöntemleri aynı anda dener ve sertifikası doğrulanmış gerçek bağlantı kurabilen en hızlı yöntemi **~2,5 saniyede** bulup kaydeder.
- 🌐 **Cloudflare öncelikli şifreli DNS (NRPT kuralı):** Kurulum, Windows'un NRPT özelliğiyle sadece Discord ve Roblox DNS sorgularını BEYDPI'nin yerel şifreli DNS sunucusuna (`127.53.53.53`) yönlendirir. Diğer sitelere ve sistem DNS ayarına dokunmaz.
  - Cloudflare (`1.1.1.1`, `1.0.0.1`, `162.159.36.1`, `162.159.46.1`), Google (`8.8.8.8`, `8.8.4.4`), AdGuard (`94.140.14.140`) ve Quad9 (`9.9.9.10:9953`, `149.112.112.10:9953`) olmak üzere **9 şifreli DNS (DoH)** sunucusu. Vodafone'da `1.1.1.1` veya AdGuard engellense bile otomatik yedeğe geçer.
  - Antivirüs `hosts` dosyasını kilitlese bile DNS kuralı sayesinde kurulum tamamlanabilir.
- 🖥️ **Yeni 5 sayfalı arayüz:** Sol menülü yeni koyu tema tasarım: **Durum**, **Bağlantı testi**, **Günlük**, **Ayarlar**, **Yardım**.
- 🩺 **Tek tuşla Bağlantı testi:** Tüm DNS sunucularını, 11 atlatma yöntemini ve Discord/Roblox uç noktalarını ~10-15 saniyede test eder; en uygun yöntemi kaydeder ve IP adresi içermeyen raporu tek tıkla kopyalamanı veya GitHub'da sorun bildirmeni sağlar.
- 📋 **Gelişmiş Günlük ekranı:** Renkli durum simgeleri, saat damgası, başarılı/sorunlu bağlantı özeti, **Sadece sorunları göster** filtresi ve tek tıkla kopyalama.
- 🔔 **Yeni sürüm bildirimi:** Açılışta GitHub'daki son sürümü kontrol eder; güncelleme varsa sol altta bildirim butonu çıkar.

### Düzeltilenler
- **`oob2` yeni varsayılan:** Kaspersky HTTPS taraması ve Roblox sertifika doğrulama hatalarına (`TlsVerificationFail`) takılmayan `oob2` varsayılan yöntem oldu.
- **DNS ve ilk öğrenme hızı:** Var olmayan alan adlarında gereksiz DNS beklemesi kaldırıldı; ilk yöntem öğrenmesi 9,7 sn'den ~2,5 sn'ye indirildi.
- **Antivirüs dayanıklılığı:** `hosts` dosyası korumalıysa net yönlendirme verilir; DNS kuralı çalışıyorsa kurulum bloke olmadan tamamlanır.

## [1.4.0] - 2026-11-20

### Yeni
- ⚡ **`oob` yöntemi (yeni varsayılan):** Alan adının ortasına TCP acil verisi (OOB) ile 1 bayt eklenir; sunucu
  baytı atar, DPI alan adını yanlış okur. Test edilen operatörde `tlsrec`, `multi` ve `recfrag` engellenince
  96/96 denemede ~0,25 saniyede bağlandı. Yedek olarak `oob2` da eklendi.
- 🔌 **İnternet gidip gelince otomatik toparlanma:** Sunucuya hiç ulaşılamıyorsa bu internet kesintisi sayılır,
  yöntem değiştirilmez. Kayıtlı IP'ler çalışmazsa taze DNS sorgusuyla hemen tekrar denenir. Wi-Fi/modem
  değişikliği algılanır ve en hızlı yöntem tekrar denenir.
- DNS kayıtları diske yazılır. Süresi dolan kayıt beklemeden kullanılır ve arka planda yenilenir.
- 🔒 Proxy sadece Discord ve Roblox adreslerine aracılık eder. Yerel/özel ağ adresi dönen DNS cevapları reddedilir.

### Düzeltilenler
- **Yavaşlama:** İnternet kesintisi sırasında tüm yöntemler başarısız sayılıyor ve proxy en yavaş yöntem `frag`'a
  geçip öyle kalıyordu. Artık bir yöntem en az iki kez gerçekten engellenmeden değiştirilmez. Daha yavaş bir
  yöntem öğrenildiyse 10 dakikada bir en hızlısı tekrar denenir.
- **Resim / dosya gönderememe:** Discord'un yükleme sunucusu (`storage.googleapis.com`) engelli olmadığı halde
  proxy'den geçiyordu ve kesintilerde yüklemeler düşüyordu. Artık doğrudan gider.
- Bağlantı başına bekleme 16 saniyeden en fazla ~6 saniyeye indi (cevap bekleme 4 → 3 sn, DNS 3 → 2,5 sn).
- Proxy çökerse veya 443 portu geçici olarak meşgulse kendini yeniden başlatır.

## [1.3.0] - 2026-11-07

### Yeni
- 🖱️ **Arayüz:** `BEYDPI.bat`'a çift tıklayınca numaralı menü yerine butonlu, koyu temalı bir pencere açılır.
  Canlı durum kartı (çalışıyor / eksik / kurulu değil), servis seçimi, Kur / Başlat / Durdur / Kaldır butonları,
  gelişmiş ayarlarda yöntem seçimi ve log, işlem çıktısı paneli. Çakışan program ve antivirüs engeli için
  açıklamalı uyarı pencereleri.
- Arayüz Windows'un kendi WPF bileşeniyle yazıldı; yine `.exe`/`.dll` yok.
- Eski yazı menüsü `BEYDPI.bat konsol` ile kullanılmaya devam edebilir.

## [1.2.0] - 2026-11-07

### Yeni
- 🌐 **Otomatik mod (varsayılan):** 4 atlatma yöntemi (`tlsrec`, `multi`, `recfrag`, `frag`). Bir yöntem cevap
  almazsa bağlantı sıradaki yöntemle tekrar denenir; işe yarayan kaydedilir ve sonraki açılışlarda doğrudan
  kullanılır. Farklı operatörlerin farklı DPI cihazlarına uyum için.
- 🧹 **Çakışan program kontrolü:** Kurulum GoodbyeDPI, zapret, DPIscord, SpoofDPI, ByeDPI, GreenTunnel, PowerTunnel
  ve WinDivert sürücülerini tespit eder, uyarır ve onay verilirse durdurur. Durum ekranında da uyarı gösterilir.
- `hosts` içinde başka araçlardan kalmış Discord/Roblox satırları temizlenir.
- Ön kontroller: Windows sürümü, PowerShell kısıtlaması, 443 portu.
- `[6] Yöntem seç`: gelişmiş kullanıcılar için yöntemi elle sabitleme.

### Değişenler
- Şifreli DNS 6 sunucuya çıkarıldı (Cloudflare, Google, AdGuard) ve RFC 8484 standart formatına geçildi.
  3 saniye zaman aşımı; hepsi erişilemezse son bilinen IP kullanılır.
- Sunucunun birden fazla IP'si varsa yeniden denemede farklı IP kullanılır.
- `frag` yöntemi artık sadece alan adı bitene kadar parçalar (eskisinden çok daha hızlı).

## [1.1.0] - 2026-11-07

### Yeni
- 🎮 **Roblox desteği.** Roblox'un site, giriş, API ve oyuna katılma bağlantıları (62 alan adı) artık açılıyor.
  Roblox da Discord gibi SNI tabanlı engellendiği için aynı yöntem kullanılır.
- **`[7] Servis seç`:** Discord + Roblox, sadece Discord veya sadece Roblox.
- Durum ekranında kurulu servisler gösteriliyor.

### Değişenler
- İlk kurulum varsayılan olarak Discord + Roblox kurar. `[1] Kur / Onar` mevcut servis seçimini korur.
- v1.0.0 kurulumları otomatik olarak "Discord" olarak tanınır.
- Servis seçimi değişmedikçe `hosts` dosyasına dokunulmaz (antivirüs duraklatmaya gerek kalmaz).

## [1.0.0] - 2026-11-07

İlk sürüm.

### Özellikler
- Yerel SNI proxy: TLS ClientHello'yu SNI'nin ortasından iki TLS kaydına bölerek DPI'yi atlatır (`tlsrec` modu).
- Yedek mod: ClientHello'yu küçük TCP parçalarına bölerek gönderir (`frag` modu).
- Gerçek IP adresleri için şifreli DNS (DoH): Cloudflare 1.1.1.1 / 1.0.0.1, Google 8.8.8.8.
- Sadece Discord alan adlarını `hosts` ile yönlendirir; diğer trafiğe dokunmaz.
- Oturum açılışında pencere açmadan otomatik başlatma (Görev Zamanlayıcı + `conhost --headless`).
- Tek menülü `.bat`: kur, kaldır, başlat, durdur, log.
- Antivirüs `hosts` dosyasını koruyorsa anlaşılır hata mesajı verir; `hosts` zaten doğruysa dosyaya dokunmaz.

[2.3.4]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.3.4
[2.3.3]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.3.3
[2.3.2]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.3.2
[2.3.1]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.3.1
[2.3.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.3.0
[2.2.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.2.0
[2.1.3]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.1.3
[2.1.2]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.1.2
[2.1.1]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.1.1
[2.1.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.1.0
[2.0.1]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.0.1
[2.0.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v2.0.0
[1.4.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v1.4.0
[1.3.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v1.3.0
[1.2.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v1.2.0
[1.1.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v1.1.0
[1.0.0]: https://github.com/skeeyee404/BEYDPI/releases/tag/v1.0.0
