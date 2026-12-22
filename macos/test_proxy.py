"""Loopback only. Runs on disposable macOS CI runners without modifying system DNS."""
from pathlib import Path
import os
import shlex
import socket
import ssl
import subprocess
import tempfile
import threading
import unittest
from unittest.mock import patch

import engine


class ProxyTest(unittest.TestCase):
    def test_local_tls(self):
        with tempfile.TemporaryDirectory() as directory:
            cert = str(Path(directory) / "cert.pem")
            key = str(Path(directory) / "key.pem")
            subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                            "-subj", "/CN=updates.discord.com", "-days", "1",
                            "-keyout", key, "-out", cert], check=True, stderr=subprocess.PIPE)
            server_tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            server_tls.load_cert_chain(cert, key)
            client_tls = ssl.create_default_context(cafile=cert)
            server_tls.set_servername_callback(lambda conn, name, context: None if name == "updates.discord.com" else 112)
            def bind_only(action, services, endpoint):
                command = shlex.split(engine.port_command(endpoint))
                if os.environ.get("GITHUB_ACTIONS") == "true":
                    command = ["sudo", "-n"] + command
                subprocess.run(command, check=True)

            with patch.object(engine, "authorize", bind_only), socket.socket() as origin, engine.listener([]) as front:
                origin.bind(("127.0.0.1", 0))
                origin.listen()
                origin.settimeout(8)
                front.settimeout(8)

                def echo():
                    raw, _ = origin.accept()
                    raw.settimeout(8)
                    with server_tls.wrap_socket(raw, server_side=True) as tls:
                        if tls.recv(32) == b"ping":
                            tls.sendall(b"pong")

                class RedirectSocket(socket.socket):
                    def connect(self, address):
                        if address == ("192.0.2.1", 443):
                            address = origin.getsockname()
                        return super().connect(address)

                def proxy():
                    raw, _ = front.accept()
                    engine.core.handle_client(raw, ["discord.com"], "tlsrec")

                with patch.object(engine.core, "resolve_host", return_value=["192.0.2.1"]), \
                        patch.object(engine.core, "INSTALL_DIR", directory), patch.object(socket, "socket", RedirectSocket):
                    threads = [threading.Thread(target=f) for f in (echo, proxy)]
                    for thread in threads:
                        thread.start()
                    with socket.create_connection(front.getsockname(), timeout=8) as raw:
                        with client_tls.wrap_socket(raw, server_hostname="updates.discord.com") as tls:
                            tls.sendall(b"ping")
                            self.assertEqual(tls.recv(32), b"pong")
                    for thread in threads:
                        thread.join(10)
                        self.assertFalse(thread.is_alive())


if __name__ == "__main__":
    unittest.main()
