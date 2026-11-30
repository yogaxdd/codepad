#!/usr/bin/env python3
"""
CodePad Runner — server HTTP kecil untuk menjalankan perintah di VPS.

CodePad di iPad mengirim perintah (shell / file node / file python) ke server
ini lewat HTTP; server menjalankannya di VPS lalu mengembalikan stdout,
stderr, dan exit code sebagai JSON.

Keamanan (baca README.md sebelum dipakai):
- Token WAJIB lewat env CODEPAD_TOKEN; tanpa token server menolak start.
- Semua endpoint kecuali /health wajib header X-CodePad-Token.
- Body maksimal 1 MB, output stdout/stderr masing-masing dibatasi 200 KB.
- Perintah jalan sebagai user yang menjalankan runner ini — TIDAK ada
  sandbox antar-user. Jangan expose port ini ke internet tanpa token kuat
  dan firewall.
- Jalankan sebagai user biasa, bukan root.

Penggunaan:
    CODEPAD_TOKEN=<token-kuat> python3 runner.py [--host 0.0.0.0] [--port 20129]

Hanya memakai Python 3 standard library (tanpa pip install).
"""

import argparse
import hmac
import json
import os
import signal
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DEFAULT_HOST = "0.0.0.0"
DEFAULT_PORT = 20129
MAX_BODY_BYTES = 1 * 1024 * 1024          # 1 MB
MAX_OUTPUT_BYTES = 200 * 1024             # 200 KB per stream
RUN_TIMEOUT_SECONDS = 55
TRUNCATED_SUFFIX = "\n\u2026[output dipotong, maks 200KB]"

# Lock global: menjaga konsistensi cwd session antar request yang datang
# berurutan/bersamaan (ThreadingHTTPServer menjalankan tiap request di
# thread berbeda, tapi os.chdir bersifat process-wide).
_cwd_lock = threading.Lock()


def _truncate(text: str) -> str:
    """Potong output ke 200 KB + penanda, supaya respons tidak membengkak."""
    encoded = text.encode("utf-8", errors="replace")
    if len(encoded) <= MAX_OUTPUT_BYTES:
        return text
    cut = encoded[:MAX_OUTPUT_BYTES]
    return cut.decode("utf-8", errors="replace") + TRUNCATED_SUFFIX


def _tool_version(argv):
    """Jalankan `<tool> --version`, kembalikan string versinya atau None."""
    try:
        proc = subprocess.run(
            argv,
            capture_output=True,
            text=True,
            timeout=5,
            errors="replace",
        )
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        return None
    out = (proc.stdout or proc.stderr or "").strip()
    return out or None


class RunnerHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "CodePadRunner/1.2"

    # ---- util respons -------------------------------------------------
    def _send_json(self, status: int, obj: dict) -> None:
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        if self.close_connection:
            self.send_header("Connection", "close")
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass
        # Log sebaris: method, path, status — TANPA token/body.
        print(f"{self.command} {self.path} {status}", flush=True)

    def _read_body(self):
        """Baca body request; kembalikan (data, error_status).

        error_status None kalau OK; 411 kalau tanpa Content-Length;
        413 kalau body > 1 MB.
        """
        length = self.headers.get("Content-Length")
        if length is None:
            return None, 411
        try:
            n = int(length)
        except ValueError:
            return None, 400
        if n < 0:
            return None, 400
        if n > MAX_BODY_BYTES:
            return None, 413
        try:
            data = self.rfile.read(n)
        except (ConnectionResetError, BrokenPipeError):
            return None, 400
        return data, None

    def _read_json_body(self):
        """Baca + parse JSON body. Kembalikan (obj, error_status)."""
        data, err = self._read_body()
        if err is not None:
            if err == 413:
                # Body tidak dibaca; tutup koneksi supaya sisa body tidak
                # dibaca sebagai request berikutnya (bikin traceback
                # REQUEST_URI_TOO_LONG di log stdlib).
                self.close_connection = True
            return None, err
        try:
            obj = json.loads(data.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return None, 400
        if not isinstance(obj, dict):
            return None, 400
        return obj, None

    def _authorized(self) -> bool:
        token = self.headers.get("X-CodePad-Token")
        expected = self.server.token  # diset saat server dibuat
        if token is None:
            return False
        return hmac.compare_digest(token, expected)

    # ---- endpoint -----------------------------------------------------
    def _handle_health(self) -> None:
        self._send_json(200, {
            "ok": True,
            "node": _tool_version(["node", "--version"]),
            "python": _tool_version(["python3", "--version"]),
        })

    def _handle_run(self) -> None:
        body, err = self._read_json_body()
        if err is not None:
            self._send_json(err, {"error": "body tidak valid atau terlalu besar"})
            return
        command = body.get("command")
        if not isinstance(command, str) or not command.strip():
            self._send_json(400, {"error": "field 'command' harus string non-kosong"})
            return

        stripped = command.strip()

        with _cwd_lock:
            # --- perintah cd ditangani langsung (child shell tidak bisa
            #     mengubah cwd parent, jadi cd harus di sini) ---
            if stripped == "cd" or stripped.startswith("cd ") or stripped.startswith("cd\t"):
                result = self._do_cd(stripped)
                self._send_json(200, result)
                return

            cwd = os.getcwd()
            try:
                proc = subprocess.run(
                    ["/bin/sh", "-c", command],
                    cwd=cwd,
                    capture_output=True,
                    text=True,
                    timeout=RUN_TIMEOUT_SECONDS,
                    errors="replace",
                )
                self._send_json(200, {
                    "stdout": _truncate(proc.stdout or ""),
                    "stderr": _truncate(proc.stderr or ""),
                    "exitCode": proc.returncode,
                    "cwd": cwd,
                })
            except subprocess.TimeoutExpired as exc:
                self._send_json(200, {
                    "stdout": _truncate(exc.stdout.decode("utf-8", errors="replace")
                                        if isinstance(exc.stdout, bytes)
                                        else (exc.stdout or "")),
                    "stderr": _truncate(
                        (exc.stderr.decode("utf-8", errors="replace")
                         if isinstance(exc.stderr, bytes)
                         else (exc.stderr or ""))
                        + f"\nperintah dihentikan: timeout {RUN_TIMEOUT_SECONDS} detik"),
                    "exitCode": 124,
                    "cwd": cwd,
                })
            except OSError as exc:
                self._send_json(200, {
                    "stdout": "",
                    "stderr": _truncate(f"gagal menjalankan perintah: {exc}"),
                    "exitCode": 1,
                    "cwd": cwd,
                })

    def _do_cd(self, stripped: str) -> dict:
        """Ubah cwd session. Dipanggil dengan _cwd_lock dipegang."""
        import shlex

        try:
            parts = shlex.split(stripped)
        except ValueError as exc:
            return {
                "stdout": "",
                "stderr": f"cd: tidak bisa parse perintah: {exc}",
                "exitCode": 1,
                "cwd": os.getcwd(),
            }
        if len(parts) == 1:
            target = os.path.expanduser("~")
        elif len(parts) == 2:
            target = os.path.expanduser(parts[1])
        else:
            return {
                "stdout": "",
                "stderr": "cd: terlalu banyak argumen",
                "exitCode": 1,
                "cwd": os.getcwd(),
            }
        if not os.path.isabs(target):
            target = os.path.join(os.getcwd(), target)
        target = os.path.normpath(target)
        try:
            os.chdir(target)
        except OSError as exc:
            return {
                "stdout": "",
                "stderr": f"cd: {target}: {exc.strerror or exc}",
                "exitCode": 1,
                "cwd": os.getcwd(),
            }
        return {"stdout": "", "stderr": "", "exitCode": 0, "cwd": os.getcwd()}

    def _handle_run_file(self) -> None:
        body, err = self._read_json_body()
        if err is not None:
            self._send_json(err, {"error": "body tidak valid atau terlalu besar"})
            return

        filename = body.get("filename")
        language = body.get("language")
        code = body.get("code")
        if not isinstance(filename, str) or not filename:
            self._send_json(400, {"error": "field 'filename' harus string non-kosong"})
            return
        if not isinstance(code, str):
            self._send_json(400, {"error": "field 'code' harus string"})
            return
        if language not in ("node", "python"):
            self._send_json(400, {
                "error": "field 'language' harus 'node' atau 'python'",
            })
            return

        # Sanitasi filename: tolak path traversal / separator apa pun.
        # Hanya nama file polos yang lolos; basename tidak pernah dipakai
        # untuk "memperbaiki" input jahat — input jahat langsung ditolak.
        if (filename != os.path.basename(filename)
                or ".." in filename
                or "/" in filename
                or "\\" in filename):
            self._send_json(400, {"error": "nama file tidak valid"})
            return

        stem = os.path.splitext(filename)[0]
        if not stem:
            self._send_json(400, {"error": "nama file tidak valid"})
            return
        ext = ".js" if language == "node" else ".py"
        safe_name = stem + ext
        argv0 = "node" if language == "node" else "python3"

        try:
            with tempfile.TemporaryDirectory(prefix="codepad-run-") as tmpdir:
                path = os.path.join(tmpdir, safe_name)
                with open(path, "w", encoding="utf-8") as f:
                    f.write(code)
                try:
                    proc = subprocess.run(
                        [argv0, path],
                        cwd=tmpdir,
                        capture_output=True,
                        text=True,
                        timeout=RUN_TIMEOUT_SECONDS,
                        errors="replace",
                    )
                except subprocess.TimeoutExpired as exc:
                    self._send_json(200, {
                        "stdout": _truncate(
                            exc.stdout.decode("utf-8", errors="replace")
                            if isinstance(exc.stdout, bytes)
                            else (exc.stdout or "")),
                        "stderr": _truncate(
                            (exc.stderr.decode("utf-8", errors="replace")
                             if isinstance(exc.stderr, bytes)
                             else (exc.stderr or ""))
                            + f"\nperintah dihentikan: timeout {RUN_TIMEOUT_SECONDS} detik"),
                        "exitCode": 124,
                    })
                    return
                self._send_json(200, {
                    "stdout": _truncate(proc.stdout or ""),
                    "stderr": _truncate(proc.stderr or ""),
                    "exitCode": proc.returncode,
                })
        except FileNotFoundError:
            # node / python3 tidak terinstall di VPS.
            self._send_json(200, {
                "stdout": "",
                "stderr": f"{argv0} tidak ditemukan di server ini",
                "exitCode": 127,
            })
        except OSError as exc:
            self._send_json(200, {
                "stdout": "",
                "stderr": _truncate(f"gagal menjalankan file: {exc}"),
                "exitCode": 1,
            })

    # ---- routing ------------------------------------------------------
    def do_GET(self):
        if self.path == "/health" or self.path.startswith("/health?"):
            self._handle_health()
        else:
            self._send_json(404, {"error": "tidak ditemukan"})

    def do_POST(self):
        if self.path not in ("/run", "/run-file"):
            self._send_json(404, {"error": "tidak ditemukan"})
            return
        if not self._authorized():
            self._send_json(401, {"error": "unauthorized"})
            return
        if self.path == "/run":
            self._handle_run()
        else:
            self._handle_run_file()

    def do_PUT(self):
        self._send_json(405, {"error": "method tidak didukung"})

    def do_DELETE(self):
        self._send_json(405, {"error": "method tidak didukung"})

    def do_PATCH(self):
        self._send_json(405, {"error": "method tidak didukung"})

    # Matikan log default BaseHTTPRequestHandler (kita log sendiri sebaris
    # di _send_json, tanpa token/body).
    def log_message(self, fmt, *args):  # noqa: A003 - nama dari stdlib
        pass


def main() -> int:
    parser = argparse.ArgumentParser(
        description="CodePad Runner — jalankan perintah shell/node/python "
                    "di VPS untuk CodePad di iPad.")
    parser.add_argument("--host", default=DEFAULT_HOST,
                        help=f"host yang di-bind (default: {DEFAULT_HOST})")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT,
                        help=f"port (default: {DEFAULT_PORT})")
    args = parser.parse_args()

    token = os.environ.get("CODEPAD_TOKEN")
    if not token:
        print("ERROR: env CODEPAD_TOKEN kosong / tidak diset.", file=sys.stderr)
        print("Set dulu token yang kuat, contoh:", file=sys.stderr)
        print("  CODEPAD_TOKEN='token-acak-yang-panjang' python3 runner.py",
              file=sys.stderr)
        print("Jangan pakai token lemah seperti 123456.", file=sys.stderr)
        return 2

    server = ThreadingHTTPServer((args.host, args.port), RunnerHandler)
    server.token = token
    server.daemon_threads = True

    def _shutdown(signum, _frame):
        print(f"\nMenerima sinyal {signum}, mematikan server...", flush=True)
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGINT, _shutdown)
    signal.signal(signal.SIGTERM, _shutdown)

    print(f"CodePad Runner jalan di http://{args.host}:{args.port}", flush=True)
    print(f"cwd awal: {os.getcwd()}", flush=True)
    print("Tekan Ctrl+C untuk berhenti.", flush=True)
    try:
        server.serve_forever()
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
