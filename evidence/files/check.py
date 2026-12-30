"""Compile and check the native file and dialog adapters on a macOS desktop."""
import http.server
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time

HERE = Path(__file__).resolve().parent
CASES = ("attribute", "attachment", "blob", "cancel", "midCancel", "exists",
         "upload", "uploadCancel", "dialogs", "dialogsHidden", "hiddenMedia")


class Fixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path == "/slow":
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", "65536")
            self.end_headers()
            self.wfile.write(b"x" * 1024)
            time.sleep(2)
            try:
                self.wfile.write(b"y" * 64512)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        index = self.path == "/"
        body = (b"<input type='file'><a href='/payload' download='test.txt'>download</a>"
                if index else b"love")
        self.send_response(200)
        self.send_header("Content-Type", "text/html" if index else "text/plain")
        if self.path == "/attachment":
            self.send_header("Content-Disposition", "attachment; filename=test.txt")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def check(name, root, port):
    folder = root / name
    folder.mkdir()
    output = folder / "fixture.txt"
    if name.startswith("upload"):
        output.write_bytes(b"love")
    if name == "exists":
        output.write_bytes(b"keep")
    result = subprocess.run([str(root / "TestFiles"), name, str(port)], cwd=folder,
                            capture_output=True, text=True, timeout=25)
    if result.returncode:
        print(result.stderr, file=sys.stderr)
        return False
    if name in ("attribute", "attachment", "blob"):
        return output.read_bytes() == b"love" and bool(subprocess.check_output(
            ["/usr/bin/xattr", "-p", "com.apple.quarantine", str(output)]).strip())
    if name == "exists":
        return output.read_bytes() == b"keep"
    if name.startswith("upload"):
        return output.read_bytes() == b"love"
    return not output.exists()


def main():
    source = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else next(
        (p for p in HERE.parents if (p / "browser/files.m").is_file()), None)
    if not source or not (source / "browser/files.m").is_file():
        sys.exit("Usage: python3 check.py /path/to/LoveBrowser")
    failed = []
    with tempfile.TemporaryDirectory(prefix="LoveTransfers-") as tmp:
        root = Path(tmp).resolve()
        subprocess.run(["xcrun", "clang", "-fobjc-arc", "-framework", "AppKit",
                        "-framework", "CoreServices", "-framework", "WebKit",
                        "-I", str(source / "browser"), str(HERE / "TestFiles.m"),
                        "-o", str(root / "TestFiles")], check=True)
        with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                for case in CASES:
                    ok = check(case, root, server.server_port)
                    print(case, "PASS" if ok else "FAIL", flush=True)
                    if not ok:
                        failed.append(case)
            finally:
                server.shutdown()
    print(f"{len(CASES) - len(failed)} passed, {len(failed)} failed")
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())
