"""User-level macOS engine. Only the fixed hosts transaction needs authorization."""
import argparse
import concurrent.futures
import datetime
import json
import os
from pathlib import Path
import re
import shlex
import signal
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time

import certifi
import beydpi as core

DATA = Path.home() / "Library/Application Support/BEYDPI"
HERE = Path(__file__).resolve().parent
TARGETS = {"Discord": "updates.discord.com", "Roblox": "www.roblox.com"}


def port_command(endpoint):
    # Hand over only the bound loopback listener. No application code runs in Ruby.
    return shlex.join(["/usr/bin/env", "-i", "PATH=/usr/bin:/bin", "/usr/bin/ruby",
                       "--disable-gems", "-rsocket", "-e",
                       's = TCPServer.new("127.0.0.1", 443); UNIXSocket.open(ARGV.fetch(0)) { |u| u.send_io(s) }',
                       endpoint])


def listener(services):
    with tempfile.TemporaryDirectory(dir="/private/tmp") as folder, socket.socket(socket.AF_UNIX) as channel:
        endpoint = folder + "/listener"
        channel.bind(endpoint)
        channel.listen(1)
        channel.settimeout(5)
        authorize("start", services, endpoint)
        with channel.accept()[0] as peer:
            peer.settimeout(5)
            _, descriptors, _, _ = socket.recv_fds(peer, 1, 1)
            if not descriptors:
                raise OSError("443 portu alınamadı.")
            server = socket.socket(fileno=descriptors[0])
            if server.getsockname() != ("127.0.0.1", 443):
                server.close()
                raise OSError("Yerel port doğrulanamadı.")
            return server


def authorize(action, services, endpoint=None):
    # The shell receives literal script text and validated arguments, never a user-writable script path.
    names = [host for service in services for host in core.SERVICE_DOMAINS[service]]
    if any(not re.fullmatch(r"[a-z0-9.-]+", host) for host in names):
        raise ValueError("Geçersiz alan adı")
    script = (HERE / "hosts.sh").read_text()
    command = shlex.join(["/bin/sh", "-c", script, "beydpi", action, str(os.getpid()), *names])
    if endpoint:
        command = port_command(endpoint) + " && " + command
    result = subprocess.run(["/usr/bin/osascript", "-", command],
        input="on run argv\n do shell script (item 1 of argv) with administrator privileges\nend run\n",
        capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError("Yönetici iznini, sistem Ruby kurulumunu ve 443 portunun boş olduğunu kontrol et.")


def serve(services, mode, parent):
    allowed = [zone for service in services for zone in core.SERVICE_ZONES[service]]
    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    signal.signal(signal.SIGINT, lambda *_: stop.set())
    core.load_learned()
    core.load_dns_cache(allowed)
    with listener(services) as server:
        server.settimeout(0.5)
        print("READY", flush=True)
        core.log("[+] macOS · " + ", ".join(services) + " · " + mode)
        while not stop.is_set():
            try:
                os.kill(parent, 0)
            except ProcessLookupError:
                break
            try:
                client, _ = server.accept()
            except socket.timeout:
                continue
            threading.Thread(target=core.handle_client, args=(client, allowed, mode), daemon=True).start()
    core.log("[i] Durduruldu")


def probe(host, ip, strategy):
    # MemoryBIO keeps the original ClientHello while OpenSSL verifies the server.
    incoming, outgoing = ssl.MemoryBIO(), ssl.MemoryBIO()
    ctx = ssl.create_default_context()
    tls = ctx.wrap_bio(incoming, outgoing, server_hostname=host)
    started = time.monotonic()
    with socket.create_connection((ip, 443), timeout=4) as sock:
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        try:
            tls.do_handshake()
        except ssl.SSLWantReadError:
            pass
        hello = outgoing.read()
        length = int.from_bytes(hello[3:5], "big")
        body = hello[5:5 + length]
        name, offset, size = core.parse_sni(body)
        if name != host:
            raise ValueError("SNI")
        core.send_client_hello(sock, hello[:5], body, offset, size, strategy)
        sock.sendall(hello[5 + length:])
        request = f"HEAD / HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n\r\n".encode()
        sent = False
        response = bytearray()
        while time.monotonic() - started < 10:
            try:
                if not sent:
                    tls.do_handshake()
                    tls.write(request)
                    sent = True
                response.extend(tls.read(256))
                if b"\n" in response or len(response) >= 256:
                    if not re.match(rb"HTTP/1\.[01] [1-5]\d\d ", response):
                        raise ValueError("HTTP")
                    return round((time.monotonic() - started) * 1000)
                continue
            except ssl.SSLWantReadError:
                sock.sendall(outgoing.read())
                data = sock.recv(32768)
                if not data:
                    break
                incoming.write(data)
    raise OSError("Eksik TLS yanıtı")


def diagnose(services):
    scores = {s: [] for s in core.STRATEGIES}
    for service in services:
        host = TARGETS[service]
        print("\n" + host, flush=True)
        ips = core.lookup_doh(host)
        if not ips:
            print("DNS yanıtı alınamadı.")
            continue
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            tasks = {pool.submit(probe, host, ips[0], s): s for s in scores}
            for future in concurrent.futures.as_completed(tasks):
                strategy = tasks[future]
                try:
                    ms = future.result()
                    scores[strategy].append(ms)
                    print(f"{strategy} · {ms} ms", flush=True)
                except (OSError, ValueError, IndexError):
                    print(f"{strategy} · yanıt alınamadı", flush=True)
    common = [s for s in scores if len(scores[s]) == len(services)]
    if not common:
        print("Seçilen servisler için ortak yöntem doğrulanamadı.")
        return 6
    best = min(common, key=lambda s: sum(scores[s]))
    core.save_learned(core.STRATEGIES.index(best))
    print("\nOtomatik mod için kaydedildi · " + best + "\nEtkin bağlantıda uygulamak için yeniden başlat.")
    return 0


def summary():
    now = datetime.datetime.now(datetime.timezone.utc)
    logs = Path.home() / "Library/Application Support/discord/logs"
    rows = set()
    for path in [logs / "discord-desktop.log", logs / "Discord_updater_rCURRENT.log",
                 logs.parent / "phoenix/logs/discord-desktop.log", Path(core.log_path())]:
        try:
            with path.open("rb") as stream:
                stream.seek(max(0, path.stat().st_size - 512000))
                lines = stream.read(512000).decode(errors="replace").splitlines()
        except OSError:
            continue
        for line in lines:
            try:
                if path.name == "beydpi.log":
                    if not re.search(r"updates\.discord\.com|dl2\.discordapp\.net", line):
                        continue
                    stamp = datetime.datetime.combine(now.astimezone().date(), datetime.time.fromisoformat(line[:8])).astimezone()
                    if stamp > now:
                        stamp -= datetime.timedelta(days=1)
                    source = "BEYDPI"
                else:
                    source = "Discord"
                    if line.startswith("{"):
                        record = json.loads(line)
                        if "updater" not in str(record.get("target")):
                            continue
                        stamp = datetime.datetime.fromisoformat(record["timestamp"])
                    else:
                        stamp = datetime.datetime.fromisoformat(line.split("]")[0].lstrip("["))
                if not 0 <= (now - stamp.astimezone()).total_seconds() <= 300:
                    continue
            except (ValueError, KeyError, TypeError, OverflowError):
                continue
            for pattern, label in [(r"reset|10054|sıfırla", "TCP kesintisi"), ("timeout|timed out", "Zaman aşımı"),
                                   ("certificate", "Sertifika"), ("fail|error|başarısız", "Hata"),
                                   ("bağlandı", "Bağlandı"), ("manifest|update", "Güncelleme")]:
                if re.search(pattern, line, re.I):
                    rows.add(f"{stamp.astimezone():%H:%M:%S} · {source} · {label}")
                    break
    print("\n".join(sorted(rows)[-30:]) or "Son 5 dakikada okunabilen güncelleme kaydı yok.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["serve", "test", "summary", "clean", "modes"])
    parser.add_argument("--mode", choices=["auto", *core.STRATEGIES], default="auto")
    parser.add_argument("--services", nargs="+", choices=list(TARGETS), default=["Discord"])
    parser.add_argument("--parent", type=int, default=os.getppid())
    args = parser.parse_args()
    os.umask(0o077)
    DATA.mkdir(parents=True, exist_ok=True)
    core.INSTALL_DIR = str(DATA)
    core.RESOLVERS = [r for r in core.RESOLVERS if r[1].startswith("https://")]
    os.environ["SSL_CERT_FILE"] = certifi.where()
    if args.action == "serve":
        serve(args.services, args.mode, args.parent)
    elif args.action == "test":
        return diagnose(args.services)
    elif args.action == "summary":
        summary()
    elif args.action == "clean":
        authorize("clean", [])
    else:
        print("\n".join(core.STRATEGIES))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, ValueError) as error:
        print("Hata · " + str(error), flush=True)
        sys.exit(1)
