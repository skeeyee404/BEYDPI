# BEYDPI for macOS · 2.4.0-beta.1

macOS 13 Ventura ve üzerini hedefler. Apple Silicon ve Intel paketleri macOS 15 üzerinde otomatik testlerden geçer. Bu ilk beta için gerçek Discord ve Roblox istemcileriyle farklı operatörlerde geri bildirim bekliyoruz.

## Kurulum

1. Apple menüsünden **Bu Mac Hakkında** ekranını aç. Apple M serisi için [Apple Silicon](https://github.com/skeeyee404/BEYDPI/releases/download/macos-2.4.0-beta.1/BEYDPI-macOS-arm64.dmg), Intel için [Intel](https://github.com/skeeyee404/BEYDPI/releases/download/macos-2.4.0-beta.1/BEYDPI-macOS-x86_64.dmg) paketini seç.
2. Yalnızca [resmî sürüm sayfasındaki](https://github.com/skeeyee404/BEYDPI/releases/tag/macos-2.4.0-beta.1) dosyaları kullan. DMG ve SHA256SUMS.txt aynı klasördeyken Terminal’de o klasörde `shasum -a 256 BEYDPI-macOS-*.dmg` çalıştırıp sonucunu listedeki ilgili satırla karşılaştır.
3. DMG’yi açıp **BEYDPI** uygulamasını **Uygulamalar** klasörüne sürükle. DMG’yi çıkar. Uygulamayı Uygulamalar klasöründen aç.
4. **Bağlantı** ekranında Discord veya Roblox’u seç. **Otomatik** ile **Başlat**’a bas. macOS yönetici onayı ister. **Çalışıyor** görünce Discord veya Roblox’u tamamen kapatıp yeniden aç.

**İlk açılış** — Beta yerel (ad hoc) imzalıdır. Apple Developer ID imzası ve noter onayı bulunmadığından Gatekeeper açılışı engelleyebilir. Sistem güvenliğini kapatma. Kaynağı doğrulayamıyorsan çalıştırma.

## Kullanım

- Menü çubuğundan başlatabilir, durdurabilir veya uygulamadan çıkabilirsin. Oturum açılışında uygulamayı açma seçeneği yönetici iznini otomatik vermez.
- **Tanı ve günlük → Bağlantı testi** seçilen servisler için 19 yöntemi dener. Discord için updates.discord.com, Roblox için www.roblox.com üzerinde doğrulanmış TLS ve HTTP yanıtı arar. Hata kodu içeren bir HTTP yanıtı da sunucuya ulaşıldığını gösterir. Bu test güncellemenin tamamlandığını veya hesabına giriş yapılabildiğini kanıtlamaz. Ortak bir yöntem bulunursa otomatik mod için kaydeder. Uygulamak için durdurup yeniden başlat.
- **Discord tanısı** son beş dakikadaki okunabilen kayıtları saat, kaynak ve olay türüyle özetler. Discord sürümüne göre günlük konumu veya biçimi değişebilir. Otomatik gönderim yoktur. Paylaşmadan önce özeti incele. Ham günlük, hesap bilgisi veya oturum anahtarı paylaşma.
- **Ayarlar** bölümünden GitHub sürüm kontrolünü açıp kapatabilirsin. Yeni paketi elle indir. Değiştirmeden önce uygulamayı durdurup menüden çık.

## Sistem değişiklikleri ve kaldırma

Sistem DNS ayarı korunur. Motor seçili alan adlarını HTTPS üzerinden çözer. Sistem Ruby’si yerel 127.0.0.1:443 portunu açıp normal kullanıcı yetkileriyle çalışan motora devreder. Port başka bir uygulamadaysa başlatma başarısız olur. Seçili adresler için /private/etc/hosts dosyasına eklenen BEYDPI-MAC satırları Mac’teki tüm kullanıcıları etkiler.

Durdurduktan sonra birkaç saniye bekle. Beklenmedik kapanma veya elektrik kesintisinden sonra gerekirse **Ayarlar → Kalan yönlendirmeleri temizle** seçeneğini kullan. Kaldırmak için oturum açılışını kapat, durdur, menüden çık ve uygulamayı Çöp Sepeti’ne taşı. Günlükler ve önbellek `~/Library/Application Support/BEYDPI` içindedir.

## Kaynaktan derleme

Xcode komut satırı araçları, sistem Ruby’si, OpenSSL ve Python 3.13 gerekir. Depo kökünde sanal ortamda `python3 -m pip install pyinstaller==6.16.0 certifi` çalıştır. GitHub Actions iş akışı iki mimaride `bash macos/build.sh` kullanır. Yerel derlemede port testi için yönetici yetkisi gerekir. Uygulamayı yönetici olarak çalıştırma.
