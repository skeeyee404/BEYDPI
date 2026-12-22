"""Run with PYTHONPATH=linux python3 macos/test_engine.py on macOS."""
import contextlib
import datetime
import io
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch

import engine


class MacTests(unittest.TestCase):
    def test_lifecycle(self):
        with tempfile.TemporaryDirectory() as directory:
            hosts = Path(directory) / "hosts"
            original = "127.0.0.1 localhost\n# keep me\n"
            hosts.write_text(original)
            script = (engine.HERE / "hosts.sh").read_text().replace(
                "file=/private/etc/hosts", 'file="$TEST_HOSTS"')
            self.assertNotIn("/private/etc/hosts", script)
            script = script.replace("dscacheutil -flushcache", "true").replace("killall -HUP mDNSResponder", "true")
            def run(action, pid):
                subprocess.run(["/bin/sh", "-c", script, "test", action, str(pid), "discord.com"],
                               env=dict(os.environ, TEST_HOSTS=str(hosts)), check=True)
            with subprocess.Popen(["/bin/sleep", "10"]) as owner:
                try:
                    run("start", owner.pid)
                    self.assertIn("discord.com", hosts.read_text())
                finally:
                    owner.terminate()
            for _ in range(30):
                if hosts.read_text() == original:
                    break
                time.sleep(0.1)
            self.assertEqual(hosts.read_text(), original)
            hosts.write_text(original + "127.0.0.1\tdiscord.com # BEYDPI-MAC 42\n")
            run("clean", os.getpid())
            self.assertEqual(hosts.read_text(), original)

    def test_private_summary(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(Path, "home", return_value=Path(folder)), \
                patch.object(engine.core, "INSTALL_DIR", folder):
            logs = Path(folder) / "Library/Application Support/discord/logs"
            logs.mkdir(parents=True)
            now = datetime.datetime.now(datetime.timezone.utc)
            entry = dict(timestamp=now.isoformat(), target="updater_client", message="ConnectionReset secret")
            (logs / "discord-desktop.log").write_text(json.dumps(entry))
            report = io.StringIO()
            with contextlib.redirect_stdout(report):
                engine.summary()
            self.assertIn("TCP", report.getvalue())
            self.assertNotIn("secret", report.getvalue())

    def test_port_in_use(self):
        with socket.socket() as listener, patch.object(engine, "authorize") as auth:
            listener.bind(("127.0.0.1", 0))
            listener.listen()
            with patch.object(engine.socket, "socket", side_effect=OSError("busy")):
                with self.assertRaises(OSError):
                    engine.serve(["Discord"], "auto", os.getpid())
            auth.assert_not_called()


if __name__ == "__main__":
    unittest.main()
