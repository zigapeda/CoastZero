"""Hörprobe-Seite, nur auf diesem Rechner erreichbar: python hoerprobe.py ORDNER [PORT]
Liest ORDNER/liste.json (schreibt erzeugen.py), speichert Auswahl und Kommentare in ORDNER/auswahl.json."""
import json, os, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
if len(sys.argv) < 2: sys.exit(__doc__)
H = Path(sys.argv[1]).resolve()
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8765
HOSTS = {f"127.0.0.1:{PORT}", f"localhost:{PORT}"}
SPERRE = threading.Lock()

class Seite(BaseHTTPRequestHandler):
    def antwort(self, code, body=b"", typ="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", typ); self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store"); self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        if self.headers.get("Host") not in HOSTS: return self.antwort(403)
        if self.path == "/": return self.antwort(200, Path(__file__).with_name("hoerprobe.html").read_bytes(), "text/html; charset=utf-8")
        if self.path == "/liste": return self.antwort(200, (H / "liste.json").read_bytes())
        if self.path == "/auswahl":
            f = H / "auswahl.json"
            return self.antwort(200, f.read_bytes() if f.exists() else b"{}")
        if self.path.startswith("/ton/"):  # nur Dateien aus der Liste
            try:
                s, v = map(int, self.path[5:].split("/"))
                assert s >= 0 and v >= 0
                f = json.loads((H / "liste.json").read_text(encoding="utf-8"))[s]["varianten"][v]["datei"]
                return self.antwort(200, Path(f).read_bytes(), "audio/wav")
            except (ValueError, IndexError, AssertionError, OSError): pass
        self.antwort(404)

    def do_POST(self):
        n = self.headers.get("Content-Length") or ""
        n = int(n) if n.isascii() and n.isdigit() and len(n) < 7 else 0
        if self.path != "/auswahl" or self.headers.get("Host") not in HOSTS or self.headers.get("Content-Type") != "application/json" or not 0 < n <= 500_000:
            return self.antwort(403)
        try: d = json.loads(self.rfile.read(n)); assert isinstance(d, dict)
        except (ValueError, AssertionError): return self.antwort(400)
        with SPERRE:
            t = H / "auswahl.json.neu"
            t.write_text(json.dumps(d, ensure_ascii=False, indent=1), encoding="utf-8")
            os.replace(t, H / "auswahl.json")
        self.antwort(200, b"{}")

    def log_message(self, *a): pass

print(f"Hörprobe: http://127.0.0.1:{PORT}  (Ende mit Strg+C)", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), Seite).serve_forever()
