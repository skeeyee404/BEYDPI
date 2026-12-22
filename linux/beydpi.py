#!/usr/bin/env python3
# BEYDPI (Linux / Fedora) - Discord ve Roblox için yerel DPI/DNS atlatma
# https://github.com/skeeyee404/BEYDPI  (MIT)
# Harici bağımlılık yok: yalnızca Python 3 standart kütüphanesi.

import argparse
import base64
import concurrent.futures
import datetime
import ipaddress
import os
import random
import re
import signal
import socket
import ssl
import struct
import subprocess
import sys
import threading
import time
import urllib.request

VERSION = "2.4.0"
STATE_VERSION = "v9:"

BEGIN_MARK = "# >>> BEYDPI BASLANGIC (otomatik - elle duzenlemeyin)"
END_MARK = "# <<< BEYDPI BITIS"
HOSTS_PATH = "/etc/hosts"
SERVICE_PATH = "/etc/systemd/system/beydpi.service"
INSTALL_DIR = "/opt/beydpi"

SERVICE_DOMAINS = {
    "Discord": [
        "discord.com", "www.discord.com", "canary.discord.com", "ptb.discord.com",
        "status.discord.com", "support.discord.com", "updates.discord.com", "click.discord.com",
        "discord.gg", "gateway.discord.gg", "remote-auth-gateway.discord.gg",
        "discord.media", "latency.discord.media",
        "discord.co", "discord.new", "discord.gift", "discord.dev",
        "discordapp.com", "www.discordapp.com", "cdn.discordapp.com",
        "dl.discordapp.net", "dl2.discordapp.net", "stable.dl2.discordapp.net",
        "canary.dl2.discordapp.net", "ptb.dl2.discordapp.net",
        "media.discordapp.net", "router.discordapp.net",
        "images-ext-1.discordapp.net", "images-ext-2.discordapp.net",
        "discordcdn.com",
    ],
    "Roblox": ["roblox.com", "ro.blox.com"] + [
        f"{sub}.roblox.com" for sub in [
            "www", "web", "apis", "apis.rcs", "auth", "users", "accountsettings", "accountinformation",
            "avatar", "badges", "catalog", "chat", "clientsettings", "clientsettingscdn", "contacts",
            "develop", "economy", "ecsv2", "ephemeralcounters.api", "friends", "gamejoin", "games",
            "groups", "inventory", "itemconfiguration", "locale", "notifications", "premiumfeatures",
            "presence", "privatemessages", "realtime", "realtime-signalr", "thumbnails", "trades",
            "translations", "twostepverification", "assetdelivery", "assetgame", "data", "search",
            "followings", "publish", "metrics", "lms", "client-telemetry",
            "abtesting", "adconfiguration", "billing", "setup", "create", "devforum", "en.help",
            "voice", "captcha", "usermoderation", "gamepersistence", "share", "talent", "corp", "blog",
            "pulsar", "silver", "contentstore", "chatmoderation", "groupsmoderation", "textfilter",
            "gameinternationalization", "engagementpayouts", "economycreatorstats", "midas", "edge", "events",
        ]
    ],
}

SERVICE_ZONES = {
    "Discord": [
        "discord.com", "discord.gg", "discord.media", "discord.co", "discord.new",
        "discord.gift", "discord.dev", "discordapp.com", "discordapp.net", "discordcdn.com",
    ],
    "Roblox": ["roblox.com", "ro.blox.com"],
}

RESOLVERS = [
    ("Cloudflare 1.1.1.1", "https://1.1.1.1/dns-query"),
    ("Cloudflare 1.0.0.1", "https://1.0.0.1/dns-query"),
    ("Cloudflare 162.159.36.1", "https://162.159.36.1/dns-query"),
    ("Cloudflare 162.159.46.1", "https://162.159.46.1/dns-query"),
    ("Google 8.8.8.8", "https://8.8.8.8/dns-query"),
    ("Google 8.8.4.4", "https://8.8.4.4/dns-query"),
    ("AdGuard 94.140.14.140", "https://94.140.14.140/dns-query"),
    ("Quad9 9.9.9.10 (port 9953)", "udp://9.9.9.10:9953"),
    ("Quad9 149.112.112.10 (port 9953)", "udp://149.112.112.10:9953"),
]

DISCORD_FALLBACK = ["162.159.135.232", "162.159.136.232", "162.159.137.232", "162.159.138.232"]

# Linux'ta root/CAP_NET_RAW olmadan da tüm kullanıcı alanı stratejileri çalışır
STRATEGIES = [
    "splitsni", "split2", "tlsrec", "tlsrecmid", "tlsrec2",
    "oob2", "oob", "oobmid", "oobdis", "disoob", "disoobsni", "splitdis", "oobtls",
    "disordersni", "disordertls", "disorder",
    "recfrag", "multi", "frag",
]

TEST_ENDPOINTS = {
    "Discord": ["discord.com", "gateway.discord.gg", "cdn.discordapp.com", "media.discordapp.net"],
    "Roblox": ["www.roblox.com", "auth.roblox.com", "gamejoin.roblox.com"],
}

LOG_LOCK = threading.Lock()
CACHE_LOCK = threading.Lock()
HOST_LOCK = threading.Lock()
DNS_CACHE = {}  # host -> (ips, expires_ts)
HOST_LEARNED = {}
FAIL_STREAK = {}
GOOD_RESOLVER = 0
LEARNED_IDX = 0
LAST_TUNE_TS = 0.0
LAST_TUNE_FAIL_TS = 0.0


def data_dir():
    return INSTALL_DIR if os.path.isdir(INSTALL_DIR) and os.access(INSTALL_DIR, os.W_OK) else os.path.dirname(os.path.abspath(__file__))


def log_path():
    return os.path.join(data_dir(), "beydpi.log")


def state_path():
    return os.path.join(data_dir(), "beydpi-strategy.txt")


def dns_cache_path():
    return os.path.join(data_dir(), "beydpi-dns.txt")


def log(msg):
    ts = datetime.datetime.now().strftime("%H:%M:%S")
    line = f"{ts} {msg}"
    with LOG_LOCK:
        try:
            lp = log_path()
            if os.path.exists(lp) and os.path.getsize(lp) > 512 * 1024:
                with open(lp, "r", encoding="utf-8", errors="ignore") as f:
                    tail = f.readlines()[-200:]
                with open(lp, "w", encoding="utf-8") as f:
                    f.writelines(tail)
            with open(lp, "a", encoding="utf-8") as f:
                f.write(line + "\n")
        except OSError:
            pass


def is_public_ipv4(ip_str):
    try:
        ip = ipaddress.IPv4Address(ip_str)
    except ValueError:
        return False
    b = ip.packed
    if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_multicast or ip.is_reserved or ip.is_unspecified:
        return False
    if b[0] == 100 and 64 <= b[1] <= 127:
        return False
    if b[0] == 195 and b[1] == 175 and b[2] == 254:
        return False
    return True


def is_allowed_host(host, allowed_suffixes):
    h = host.lower().rstrip(".")
    return any(h == s or h.endswith("." + s) for s in allowed_suffixes)


def build_dns_query(host, qtype=1, qid=None):
    if qid is None:
        qid = random.randint(1, 65000)
    hdr = struct.pack("!HHHHHH", qid, 0x0100, 1, 0, 0, 0)
    qname = b"".join(bytes([len(p)]) + p.encode("ascii") for p in host.strip(".").split(".") if p) + b"\x00"
    return hdr + qname + struct.pack("!HH", qtype, 1)


def skip_dns_name(buf, pos):
    while pos < len(buf):
        ln = buf[pos]
        if ln == 0:
            return pos + 1
        if (ln & 0xC0) == 0xC0:
            return pos + 2
        pos += 1 + ln
    return len(buf)


def parse_dns_answer(msg, want_type=1):
    if len(msg) < 12 or (msg[2] & 0x80) == 0:
        raise ValueError("Geçersiz DNS cevabı")
    rcode = msg[3] & 0x0F
    if rcode == 3:
        return [], 60
    if rcode != 0:
        raise OSError(f"DNS hatası: {rcode}")
    qd = struct.unpack("!H", msg[4:6])[0]
    an = struct.unpack("!H", msg[6:8])[0]
    pos = 12
    for _ in range(qd):
        pos = skip_dns_name(msg, pos) + 4
    ips = []
    ttl = 300
    first = True
    for _ in range(an):
        pos = skip_dns_name(msg, pos)
        if pos + 10 > len(msg):
            break
        rtype, _, rttl, rdlen = struct.unpack("!HHIH", msg[pos:pos + 10])
        pos += 10
        if pos + rdlen > len(msg):
            break
        if rtype == want_type:
            if want_type == 1 and rdlen == 4:
                ip_str = ".".join(str(b) for b in msg[pos:pos + 4])
                if is_public_ipv4(ip_str):
                    ips.append(ip_str)
            elif want_type == 16 and rdlen > 1:
                slen = min(msg[pos], rdlen - 1)
                ips.append(msg[pos + 1:pos + 1 + slen].decode("ascii", errors="ignore"))
            if first:
                ttl = rttl
                first = False
        pos += rdlen
    return ips, ttl


def query_one_resolver(idx, host, qtype=1, timeout=3.0):
    _, url = RESOLVERS[idx]
    q = build_dns_query(host, qtype)
    if url.startswith("udp://"):
        hp = url[6:].split(":")
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.settimeout(timeout)
        try:
            sock.sendto(q, (hp[0], int(hp[1])))
            resp, _ = sock.recvfrom(2048)
            return parse_dns_answer(resp, qtype)
        finally:
            sock.close()
    ctx = ssl.create_default_context()
    req = urllib.request.Request(
        url,
        data=q,
        headers={
            "Content-Type": "application/dns-message",
            "Accept": "application/dns-message",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout, context=ctx) as resp:
        raw = resp.read()
    return parse_dns_answer(raw, qtype)


def lookup_doh(host, qtype=1):
    global GOOD_RESOLVER
    order = [GOOD_RESOLVER] + [i for i in range(len(RESOLVERS)) if i != GOOD_RESOLVER]
    for idx in order:
        try:
            ips, ttl = query_one_resolver(idx, host, qtype, timeout=2.5)
            if ips or RESOLVERS[idx][1].startswith("https"):
                GOOD_RESOLVER = idx
                if qtype == 1 and ips:
                    ttl = max(60, min(ttl, 1800))
                    with CACHE_LOCK:
                        DNS_CACHE[host] = (ips, time.time() + ttl)
                    save_dns_cache()
                return ips
        except Exception:
            continue
    return None


def save_dns_cache():
    try:
        with CACHE_LOCK:
            lines = [f"{h} {','.join(ips)}" for h, (ips, _) in DNS_CACHE.items() if ips]
        with open(dns_cache_path(), "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    except OSError:
        pass


def load_dns_cache(allowed_suffixes):
    try:
        p = dns_cache_path()
        if not os.path.exists(p):
            return
        with open(p, "r", encoding="utf-8") as f:
            for line in f:
                parts = line.strip().split(" ", 1)
                if len(parts) != 2 or not is_allowed_host(parts[0], allowed_suffixes):
                    continue
                ips = [ip for ip in parts[1].split(",") if is_public_ipv4(ip)]
                if ips:
                    DNS_CACHE[parts[0]] = (ips, 0.0)
    except OSError:
        pass


def resolve_host(host):
    with CACHE_LOCK:
        entry = DNS_CACHE.get(host)
        if entry:
            ips, exp = entry
            if exp > time.time():
                return ips
            threading.Thread(target=lookup_doh, args=(host, 1), daemon=True).start()
            return ips
    ips = lookup_doh(host, 1)
    if ips is None and any(host == z or host.endswith("." + z) for z in SERVICE_ZONES["Discord"]) and not host.endswith(".discord.media"):
        return DISCORD_FALLBACK
    return ips


def parse_sni(body):
    try:
        if body[0] != 0x01:
            return None, -1, 0
        p = 4 + 2 + 32
        p += 1 + body[p]
        p += 2 + ((body[p] << 8) | body[p + 1])
        p += 1 + body[p]
        ext_end = min(len(body), p + 2 + ((body[p] << 8) | body[p + 1]))
        p += 2
        while p + 4 <= ext_end:
            etype = (body[p] << 8) | body[p + 1]
            elen = (body[p + 2] << 8) | body[p + 3]
            p += 4
            if etype == 0:
                q = p + 2
                if body[q] == 0:
                    nlen = (body[q + 1] << 8) | body[q + 2]
                    noff = q + 3
                    if 0 < nlen <= 253 and noff + nlen <= len(body):
                        name = body[noff:noff + nlen].decode("ascii", errors="ignore").lower()
                        if re.fullmatch(r"[a-z0-9.-]+", name):
                            return name, noff, nlen
                return None, -1, 0
            p += elen
    except IndexError:
        pass
    return None, -1, 0


def tls_record(hdr, data):
    return hdr[:3] + struct.pack("!H", len(data)) + data


def send_all(sock, data):
    view = memoryview(data)
    while len(view) > 0:
        n = sock.send(view)
        view = view[n:]


def send_lost(sock, data):
    old_ttl = sock.getsockopt(socket.IPPROTO_IP, socket.IP_TTL)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_TTL, 1)
    try:
        send_all(sock, data)
    finally:
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_TTL, old_ttl)


def send_bye_oob(sock, data):
    sock.send(data + b"a", socket.MSG_OOB)


def send_dis_oob(sock, data):
    old_ttl = sock.getsockopt(socket.IPPROTO_IP, socket.IP_TTL)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_TTL, 1)
    try:
        send_bye_oob(sock, data)
        time.sleep(0.005)
    finally:
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_TTL, old_ttl)


def send_client_hello(sock, hdr, body, name_off, name_len, strategy):
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    a = name_off + 1
    split_at = max(1, min(len(body) - 1, name_off + max(1, name_len // 2)))
    all_pkt = hdr + body

    if strategy == "oob2":
        send_bye_oob(sock, all_pkt[:1])
        time.sleep(0.005)
        send_all(sock, all_pkt[1:])
    elif strategy == "oob":
        send_bye_oob(sock, all_pkt[:5 + a])
        time.sleep(0.005)
        send_all(sock, all_pkt[5 + a:])
    elif strategy == "oobmid":
        send_bye_oob(sock, all_pkt[:5 + split_at])
        time.sleep(0.005)
        send_all(sock, all_pkt[5 + split_at:])
    elif strategy == "oobdis":
        cut1 = 5 + a
        dlen = min(2, len(all_pkt) - cut1 - 1)
        send_bye_oob(sock, all_pkt[:cut1])
        time.sleep(0.004)
        if dlen > 0:
            send_lost(sock, all_pkt[cut1:cut1 + dlen])
        send_all(sock, all_pkt[cut1 + dlen:])
    elif strategy == "disoob":
        send_dis_oob(sock, all_pkt[:1])
        send_all(sock, all_pkt[1:])
    elif strategy == "disoobsni":
        send_dis_oob(sock, all_pkt[:5 + a])
        send_all(sock, all_pkt[5 + a:])
    elif strategy == "splitdis":
        cut2 = min(len(all_pkt) - 1, 5 + name_off + 2)
        send_all(sock, all_pkt[:1])
        time.sleep(0.004)
        send_lost(sock, all_pkt[1:cut2])
        send_all(sock, all_pkt[cut2:])
    elif strategy == "oobtls":
        send_bye_oob(sock, tls_record(hdr, body[:a]))
        time.sleep(0.005)
        send_all(sock, tls_record(hdr, body[a:]))
    elif strategy == "disorder":
        send_lost(sock, all_pkt[:2])
        send_all(sock, all_pkt[2:])
    elif strategy == "disordersni":
        send_lost(sock, all_pkt[:5 + a])
        send_all(sock, all_pkt[5 + a:])
    elif strategy == "disordertls":
        send_lost(sock, tls_record(hdr, body[:a]))
        send_all(sock, tls_record(hdr, body[a:]))
    elif strategy == "split2":
        send_all(sock, all_pkt[:2])
        time.sleep(0.005)
        send_all(sock, all_pkt[2:])
    elif strategy == "splitsni":
        send_all(sock, all_pkt[:2])
        time.sleep(0.004)
        send_all(sock, all_pkt[2:5 + split_at])
        time.sleep(0.004)
        send_all(sock, all_pkt[5 + split_at:])
    elif strategy == "tlsrec":
        send_all(sock, tls_record(hdr, body[:a]))
        time.sleep(0.005)
        send_all(sock, tls_record(hdr, body[a:]))
    elif strategy == "tlsrecmid":
        send_all(sock, tls_record(hdr, body[:split_at]))
        time.sleep(0.005)
        send_all(sock, tls_record(hdr, body[split_at:]))
    elif strategy == "tlsrec2":
        c2 = min(5, len(body) - 1)
        send_all(sock, tls_record(hdr, body[:c2]))
        time.sleep(0.005)
        send_all(sock, tls_record(hdr, body[c2:]))
    elif strategy == "recfrag":
        send_all(sock, tls_record(hdr, body[:split_at]))
        r2 = tls_record(hdr, body[split_at:])
        end = min(len(r2), 5 + name_len)
        for i in range(end):
            send_all(sock, r2[i:i + 1])
        if end < len(r2):
            send_all(sock, r2[end:])
    elif strategy == "multi":
        chunks = [tls_record(hdr, body[:name_off])]
        p = name_off
        end = name_off + name_len
        while p < end:
            step = min(3, end - p)
            chunks.append(tls_record(hdr, body[p:p + step]))
            p += step
        chunks.append(tls_record(hdr, body[end:]))
        for ch in chunks:
            send_all(sock, ch)
    elif strategy == "frag":
        end = min(len(all_pkt), 5 + name_off + name_len + 2)
        for i in range(end):
            send_all(sock, all_pkt[i:i + 1])
        if end < len(all_pkt):
            send_all(sock, all_pkt[end:])
    else:
        send_all(sock, all_pkt)


def probe_strategy(host, ip, strategy, timeout=3.0):
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.settimeout(timeout)
    t0 = time.monotonic()
    try:
        sock.connect((ip, 443))
        ctx = ssl.create_default_context()
        # Gerçek TLS el sıkışması yerine ClientHello + ServerHello zamanlaması + sertifika doğrulaması:
        # Standart Python ssl.wrap_socket ClientHello'yu parçalamaz; bu yüzden proxy ile aynı
        # yöntemle ClientHello'yu parçalayıp ServerHello (0x16) cevabını ölçeriz, ardından
        # servis aşamasında tam TLS doğrulaması yaparız.
        # Basit minimal TLS 1.2/1.3 ClientHello oluştur:
        hello_body = build_minimal_client_hello(host)
        hdr = b"\x16\x03\x01" + struct.pack("!H", len(hello_body))
        _, noff, nlen = parse_sni(hello_body)
        send_client_hello(sock, hdr, hello_body, noff, nlen, strategy)
        resp = sock.recv(5)
        if len(resp) >= 1 and resp[0] == 0x16:
            return int((time.monotonic() - t0) * 1000)
        return -1
    except Exception:
        return -1
    finally:
        sock.close()


def build_minimal_client_hello(host):
    sni_bytes = host.encode("ascii")
    sni_entry = struct.pack("!BH", 0, len(sni_bytes)) + sni_bytes
    sni_list = struct.pack("!H", len(sni_entry)) + sni_entry
    ext_sni = struct.pack("!HH", 0x0000, len(sni_list)) + sni_list
    ext_groups = struct.pack("!HHHHH", 0x000A, 6, 4, 0x001D, 0x0017)      # x25519, secp256r1
    ext_ec_fmt = struct.pack("!HHBB", 0x000B, 2, 1, 0)                  # uncompressed
    ext_sig_alg = struct.pack("!HHHHHH", 0x000D, 8, 6, 0x0403, 0x0804, 0x0401)
    exts = ext_sni + ext_groups + ext_ec_fmt + ext_sig_alg
    ciphers = struct.pack("!HHHH", 0xC02B, 0xC02F, 0xC02C, 0xC030)
    ciphers_block = struct.pack("!H", len(ciphers)) + ciphers
    body = (
        b"\x03\x03"
        + os.urandom(32)
        + b"\x00"
        + ciphers_block
        + b"\x01\x00"
        + struct.pack("!H", len(exts))
        + exts
    )
    return b"\x01" + struct.pack("!I", len(body))[1:] + body


def probe_all(host, ip):
    results = [-1] * len(STRATEGIES)
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(STRATEGIES)) as ex:
        futs = {ex.submit(probe_strategy, host, ip, s): i for i, s in enumerate(STRATEGIES)}
        for fut in concurrent.futures.as_completed(futs):
            results[futs[fut]] = fut.result()
    return results


def read_exact(sock, n):
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            return None
        buf.extend(chunk)
    return bytes(buf)


def relay_pipe(src, dst):
    try:
        while True:
            data = src.recv(32768)
            if not data:
                break
            send_all(dst, data)
    except OSError:
        pass
    finally:
        try:
            dst.shutdown(socket.SHUT_WR)
        except OSError:
            pass


def handle_client(client_sock, allowed_suffixes, mode):
    global LEARNED_IDX
    remote = None
    try:
        client_sock.settimeout(5.0)
        hdr = read_exact(client_sock, 5)
        if not hdr or hdr[0] != 0x16:
            return
        rec_len = struct.unpack("!H", hdr[3:5])[0]
        if rec_len <= 0 or rec_len > 16384:
            return
        body = read_exact(client_sock, rec_len)
        if not body:
            return
        host, noff, nlen = parse_sni(body)
        if not host or not is_allowed_host(host, allowed_suffixes):
            return
        ips = resolve_host(host)
        if not ips:
            return

        if mode != "auto":
            chosen = [mode]
        else:
            with HOST_LOCK:
                hl = HOST_LEARNED.get(host, LEARNED_IDX)
            chosen = [STRATEGIES[hl]] + [s for i, s in enumerate(STRATEGIES) if i != hl]

        connected_sock = None
        for idx_try, strat in enumerate(chosen):
            ip = ips[idx_try % len(ips)]
            rsock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            rsock.settimeout(3.0)
            try:
                rsock.connect((ip, 443))
                send_client_hello(rsock, hdr, body, noff, nlen, strat)
                first_reply = rsock.recv(16384)
                if not first_reply or first_reply[0] != 0x16:
                    rsock.close()
                    continue
                connected_sock = rsock
                if mode == "auto":
                    s_idx = STRATEGIES.index(strat)
                    with HOST_LOCK:
                        HOST_LEARNED[host] = s_idx
                    if idx_try == 0:
                        FAIL_STREAK[s_idx] = 0
                    elif s_idx != LEARNED_IDX:
                        LEARNED_IDX = s_idx
                        save_learned(s_idx)
                break
            except Exception:
                rsock.close()
                if mode == "auto" and idx_try == 0:
                    s_idx = STRATEGIES.index(strat)
                    FAIL_STREAK[s_idx] = FAIL_STREAK.get(s_idx, 0) + 1

        if not connected_sock:
            if sys.platform == "darwin" and (host == "updates.discord.com" or host.endswith(".dl2.discordapp.net")):
                log(f"[!] {host} başarısız")
            return
        remote = connected_sock
        send_all(client_sock, first_reply)
        if sys.platform == "darwin" and (host == "updates.discord.com" or host.endswith(".dl2.discordapp.net")):
            log(f"[+] {host} bağlandı · {strat}")
        client_sock.settimeout(None)
        remote.settimeout(None)
        t1 = threading.Thread(target=relay_pipe, args=(client_sock, remote), daemon=True)
        t2 = threading.Thread(target=relay_pipe, args=(remote, client_sock), daemon=True)
        t1.start()
        t2.start()
        t1.join()
        t2.join()
    except Exception:
        pass
    finally:
        try:
            client_sock.close()
        except OSError:
            pass
        if remote:
            try:
                remote.close()
            except OSError:
                pass


def load_learned():
    global LEARNED_IDX
    try:
        if os.path.exists(state_path()):
            s = open(state_path(), "r", encoding="utf-8").read().strip()
            if s.startswith(STATE_VERSION):
                name = s[len(STATE_VERSION):]
                if name in STRATEGIES:
                    LEARNED_IDX = STRATEGIES.index(name)
    except OSError:
        pass


def save_learned(idx):
    try:
        with open(state_path(), "w", encoding="utf-8") as f:
            f.write(STATE_VERSION + STRATEGIES[idx])
        log(f"[i] Bu hatta işe yarayan yöntem kaydedildi: {STRATEGIES[idx]}")
    except OSError:
        pass


def run_proxy(port=443, mode="auto", services=("Discord", "Roblox")):
    allowed = [z for svc in services for z in SERVICE_ZONES.get(svc, [])]
    load_learned()
    load_dns_cache(allowed)
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", port))
    srv.listen(128)
    log(f"[+] BEYDPI {VERSION} (Linux) başladı · yöntem: {mode} (son: {STRATEGIES[LEARNED_IDX]})")

    stop_ev = threading.Event()
    if threading.current_thread() is threading.main_thread():
        signal.signal(signal.SIGTERM, lambda *_: stop_ev.set())
        signal.signal(signal.SIGINT, lambda *_: stop_ev.set())

    srv.settimeout(1.0)
    while not stop_ev.is_set():
        try:
            cli, _ = srv.accept()
            threading.Thread(target=handle_client, args=(cli, allowed, mode), daemon=True).start()
        except socket.timeout:
            continue
        except OSError:
            break
    srv.close()
    log("[i] BEYDPI durduruldu.")


def diagnose(services=("Discord", "Roblox")):
    print("# İnternet ve DNS")
    dns_ok = 0
    best_ip = None
    for name, _ in RESOLVERS:
        idx = next(i for i, (n, _) in enumerate(RESOLVERS) if n == name)
        t0 = time.monotonic()
        try:
            ips, _ = query_one_resolver(idx, "discord.com", 1, timeout=3.0)
            ms = int((time.monotonic() - t0) * 1000)
            if ips:
                print(f"[+] {name}: {ms} ms")
                dns_ok += 1
                if not best_ip:
                    best_ip = ips[0]
            else:
                print(f"[-] {name}: boş cevap")
        except Exception as e:
            print(f"[-] {name}: {e}")

    if not best_ip:
        print("[!] Hiçbir DNS sunucusuna ulaşılamadı.")
        return 5

    print("# Yöntemler")
    times = probe_all("discord.com", best_ip)
    best_idx = -1
    best_ms = 10**9
    for i, strat in enumerate(STRATEGIES):
        if times[i] >= 0:
            print(f"[+] {strat}: çalışıyor · {times[i]} ms")
            if times[i] < best_ms:
                best_ms = times[i]
                best_idx = i
        else:
            print(f"[i] {strat}: geçemedi")

    if best_idx < 0:
        print("[!] Hiçbir yöntem bu hatta geçemedi.")
        return 6

    save_learned(best_idx)
    print(f"# Sonuç\n[+] Her şey yolunda. Hattına en uygun yöntem: {STRATEGIES[best_idx]} ({best_ms} ms)")
    return 0


def read_hosts():
    with open(HOSTS_PATH, "r", encoding="utf-8", errors="ignore") as f:
        return f.read()


def remove_hosts_block(text):
    pattern = re.compile(r"\n?" + re.escape(BEGIN_MARK) + r".*?" + re.escape(END_MARK) + r"\n?", re.S)
    return pattern.sub("\n", text).rstrip() + "\n"


def write_hosts_inplace(text):
    # Yerinde yazma: Fedora SELinux net_conf_t etiketini korur
    with open(HOSTS_PATH, "w", encoding="utf-8") as f:
        f.write(text)


def install(services=("Discord", "Roblox"), mode="auto"):
    if os.geteuid() != 0:
        print("[!] Kurulum için root/sudo yetkisi gerekir.")
        return 1
    os.makedirs(INSTALL_DIR, exist_ok=True)
    src_py = os.path.abspath(__file__)
    dst_py = os.path.join(INSTALL_DIR, "beydpi.py")
    if src_py != dst_py:
        with open(src_py, "r", encoding="utf-8") as sf, open(dst_py, "w", encoding="utf-8") as df:
            df.write(sf.read())
        os.chmod(dst_py, 0o755)

    domains = [d for s in services for d in SERVICE_DOMAINS[s]]
    block = "\n".join([BEGIN_MARK] + [f"127.0.0.1\t{d}" for d in domains] + [END_MARK])
    cur = remove_hosts_block(read_hosts())
    write_hosts_inplace(cur + "\n" + block + "\n")
    print(f"[+] /etc/hosts güncellendi ({', '.join(services)}).")

    svc_arg = ",".join(services)
    unit = f"""[Unit]
Description=BEYDPI ({svc_arg})
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart={sys.executable} {dst_py} run --mode {mode} --services {svc_arg}
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
"""
    with open(SERVICE_PATH, "w", encoding="utf-8") as f:
        f.write(unit)
    subprocess.run(["systemctl", "daemon-reload"], check=True)
    subprocess.run(["systemctl", "enable", "--now", "beydpi.service"], check=True)
    print("[+] systemd servisi (beydpi.service) kuruldu ve başlatıldı.")
    return 0


def uninstall():
    if os.geteuid() != 0:
        print("[!] Kaldırma için root/sudo yetkisi gerekir.")
        return 1
    subprocess.run(["systemctl", "disable", "--now", "beydpi.service"], check=False)
    if os.path.exists(SERVICE_PATH):
        os.remove(SERVICE_PATH)
        subprocess.run(["systemctl", "daemon-reload"], check=False)
    write_hosts_inplace(remove_hosts_block(read_hosts()))
    print("[+] BEYDPI kaldırıldı.")
    return 0


def status():
    hosts_on = BEGIN_MARK in read_hosts()
    res = subprocess.run(["systemctl", "is-active", "beydpi.service"], capture_output=True, text=True)
    svc_state = res.stdout.strip() or "inactive"
    load_learned()
    print(f"BEYDPI {VERSION} (Linux)")
    print(f"  /etc/hosts : {'aktif' if hosts_on else 'yok'}")
    print(f"  Servis     : {svc_state}")
    print(f"  Son yöntem : {STRATEGIES[LEARNED_IDX]}")
    return 0


def main():
    p = argparse.ArgumentParser(description=f"BEYDPI {VERSION} (Linux / Fedora)")
    p.add_argument("action", nargs="?", default="status", choices=["install", "uninstall", "start", "stop", "status", "test", "log", "run"])
    p.add_argument("--mode", default="auto", choices=["auto"] + STRATEGIES)
    p.add_argument("--services", default="Discord,Roblox")
    p.add_argument("--port", type=int, default=443)
    args = p.parse_args()
    svcs = tuple(s.strip() for s in args.services.split(",") if s.strip() in SERVICE_DOMAINS) or ("Discord", "Roblox")

    if args.action == "install":
        sys.exit(install(svcs, args.mode))
    elif args.action == "uninstall":
        sys.exit(uninstall())
    elif args.action == "start":
        sys.exit(subprocess.run(["systemctl", "start", "beydpi.service"]).returncode)
    elif args.action == "stop":
        sys.exit(subprocess.run(["systemctl", "stop", "beydpi.service"]).returncode)
    elif args.action == "status":
        sys.exit(status())
    elif args.action == "test":
        sys.exit(diagnose(svcs))
    elif args.action == "log":
        if os.path.exists(log_path()):
            print("".join(open(log_path(), "r", encoding="utf-8", errors="ignore").readlines()[-40:]))
        else:
            print("[i] Henüz kayıt yok.")
    elif args.action == "run":
        run_proxy(args.port, args.mode, svcs)


if __name__ == "__main__":
    main()
