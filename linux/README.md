# BEYDPI — Fedora ve Linux Kurulumu

Windows sürümündeki aynı sıfır-bağımlılıklı mantıkla çalışır: yalnızca **Python 3 standart kütüphanesi** kullanır, harici paket/sürücü gerektirmez.

## Kurulum (Fedora / Ubuntu / Arch)

```bash
cd linux
chmod +x beydpi.sh beydpi.py
sudo ./beydpi.sh install
```

Kurulum şunları yapar:
1. `/opt/beydpi/beydpi.py` dosyasına kopyalar.
2. `/etc/hosts` içine yalnızca **Discord ve Roblox** alan adlarını ekler (Fedora SELinux `net_conf_t` etiketini koruyarak yerinde yazar).
3. `beydpi.service` (`systemd`) servisini etkinleştirir ve `127.0.0.1:443` üzerinde başlatır.

## Komutlar

```bash
./beydpi.sh test        # 9 DNS sunucusunu ve 19 DPI yöntemini hattında dener
./beydpi.sh status      # Durum ve öğrenilen yöntemi gösterir
sudo ./beydpi.sh stop   # Durdurur
sudo ./beydpi.sh start  # Başlatır
sudo ./beydpi.sh uninstall  # /etc/hosts ve systemd servisini temizler
```

## Yalnızca Discord veya Yalnızca Roblox

```bash
sudo python3 beydpi.py install --services Discord
sudo python3 beydpi.py install --services Roblox
```
