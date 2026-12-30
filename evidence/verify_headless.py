#!/usr/bin/env python3
"""Exercise a Love Browser executable on loopback. No profile or remote site is needed."""
import http.server
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time


class Fixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path == "/slow":
            time.sleep(5)
        if self.path == "/drop":
            self.close_connection = True
            return
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/after")
            self.end_headers()
            return
        if self.path.startswith("/batch/"):
            with self.server.lock:
                self.server.current += 1
                self.server.peak = max(self.server.peak, self.server.current)
            time.sleep(0.18)
            with self.server.lock:
                self.server.current -= 1
        body = f"""<title>Test {self.path}</title><p id="content"></p>
        <script>document.getElementById('content').innerText="Script ran {self.path} 😁"</script>""".encode()
        self.send_response(404 if self.path == "/404" else 200)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass


def verify(binary):
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server, tempfile.TemporaryDirectory() as home:
        server.current = server.peak = 0
        server.lock = threading.Lock()
        threading.Thread(target=server.serve_forever, daemon=True).start()
        url = f"http://127.0.0.1:{server.server_address[1]}"

        def test(args, expected):
            proc = subprocess.run([binary, "--headless", *args], env={**os.environ, "HOME": home},
                                  capture_output=True, text=True, timeout=25)
            assert proc.returncode == expected, (proc.returncode, proc.stdout, proc.stderr)
            rows = sorted(map(json.loads, proc.stdout.splitlines()), key=lambda x: x["index"])
            assert [row["index"] for row in rows] == list(range(len(rows)))
            return rows

        test(["--jobs", "17", url + "/"], 2)
        test(["file:///tmp/no"], 2)
        test(["about:blank"], 2)
        test(["--profile", home], 2)
        rows = test(["--text", "--timeout-ms", "8000", url + "/1", url + "/redirect"], 0)
        assert len(rows) == 2 and rows[1]["content"]["text"] == "Script ran /after 😁"
        rows = test(["--jobs", "3", "--timeout-ms", "3000", url + "/fast", url + "/slow",
                     url + "/drop", url + "/okay"], 1)
        assert [x["status"] for x in rows] == ["loaded", "timeout", "navigation_failed", "loaded"]
        assert rows[1]["elapsed_ms"] >= 3000
        rows = test(["--timeout-ms", "8000", url + "/404", url + "/200"], 1)
        assert rows[0]["status"] == "http_error" and rows[0]["http"] == 404 and rows[1]["http"] == 200
        start = time.monotonic()
        rows = test(["--jobs", "4", "--timeout-ms", "8000", "--hold-ms", "550"] +
                    [f"{url}/batch/{i}" for i in range(15)], 0)
        assert time.monotonic() - start >= 0.55 and len(rows) == 15
        assert all("content" not in row and "title" not in row and "url" not in row and row["ok"] for row in rows)
        assert 1 < server.peak <= 4
        assert not (Path(home) / "Library/Application Support/Love Browser").exists()
        server.shutdown()
        print(json.dumps({"passed": True, "jobs": 4, "observed_parallel_requests": server.peak,
                          "batch_size": len(rows), "tested": ["input rejection", "Unicode",
                          "JS rendering", "redirect", "timeout", "recovery", "transport failure",
                          "HTTP error", "concurrency", "metadata only", "no saved profile"]}))


if __name__ == "__main__":
    verify(sys.argv[1])
