#!/usr/bin/env python3
"""Testserver für die Update-Handtests U5. Hört nur auf 127.0.0.1 und schreibt alle Kopfzeilen mit.

Was ausgeliefert wird, steht in ~/Ordnerwerk-Updatetest/server/fall (gut, alt, zip-kaputt, liste-kaputt,
langsam); die Datei wird bei jeder Anfrage neu gelesen. /download/… ist die Erstinstallation.
"""
import http.server
import pathlib
import time

WURZEL = pathlib.Path.home() / "Ordnerwerk-Updatetest"
SERVER = WURZEL / "server"
PROTOKOLL = WURZEL / "server.log"


class Anfrage(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=str(SERVER), **kw)

    def fall(self):
        return (SERVER / "fall").read_text().strip()

    def translate_path(self, path):
        if path.startswith("/download/"):
            return super().translate_path(path)
        fall = self.fall()
        return super().translate_path("/" + ("alt" if fall == "langsam" else fall) + path)

    def do_GET(self):
        with PROTOKOLL.open("a") as f:
            f.write(f"=== {time.strftime('%H:%M:%S')} Fall {self.fall()}: {self.requestline}\n{self.headers}")
        if self.fall() == "langsam" and self.path.startswith("/appcast.xml"):
            time.sleep(20)
        super().do_GET()

    def log_message(self, format, *args):
        with PROTOKOLL.open("a") as f:
            f.write(f"--- {time.strftime('%H:%M:%S')} {format % args}\n")


http.server.ThreadingHTTPServer(("127.0.0.1", 8322), Anfrage).serve_forever()
