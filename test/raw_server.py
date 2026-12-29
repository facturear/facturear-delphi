#!/usr/bin/env python3
"""Lo que mock_server.py no cubre del transporte. La URL base elige qué contesta.

    python3 raw_server.py puerto [certificado clave]

    /echo      devuelve el pedido tal como llegó
    /redirect  302 a /target
    /target    cuenta las visitas
    /count     dice cuántas visitas tuvo /target
    /stall     promete un cuerpo y no lo termina
"""
import json
import ssl
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

visits = []
closing = threading.Event()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def reply(self, status, body, headers=()):
        raw = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        for name, value in headers:
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def handle_any(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        scenario = self.path.split("/")[1]
        if scenario == "redirect":
            return self.reply(302, {}, [("Location", "/target")])
        if scenario == "target":
            visits.append(self.path)
        if scenario == "count":
            return self.reply(200, {"visits": len(visits)})
        if scenario == "stall":
            self.send_response(200)
            self.send_header("Content-Length", "100")
            self.end_headers()
            self.wfile.write(b"{")
            self.wfile.flush()
            return closing.wait(20)
        self.reply(200, {"method": self.command, "path": self.path, "body": body.decode(),
                         "headers": {name.lower(): value for name, value in self.headers.items()}})

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = handle_any


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler)
    server.daemon_threads = True
    if len(sys.argv) > 2:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(sys.argv[2], sys.argv[3])
        server.socket = context.wrap_socket(server.socket, server_side=True)
    server.serve_forever()
