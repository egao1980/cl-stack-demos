"""TLS peer for the tls-handshake demo: Python's ssl module (OpenSSL).

usage: tls_server.py CERT KEY [ALPN,...]

Prints "port N", then one JSON line per connection: the SNI name the client
sent, the ALPN protocol chosen, version, cipher. Each connection reads up to
64 octets and answers "pong". Stops when stdin closes.
"""
import json
import socket
import ssl
import sys
import threading

cert, key = sys.argv[1], sys.argv[2]
alpn = sys.argv[3].split(",") if len(sys.argv) > 3 and sys.argv[3] else []

ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
if alpn:
    ctx.set_alpn_protocols(alpn)
seen = {}


def sni(sock, name, _ctx):
    seen[id(sock)] = name


ctx.sni_callback = sni

listener = socket.create_server(("127.0.0.1", 0))
print("port", listener.getsockname()[1], flush=True)
threading.Thread(target=lambda: (sys.stdin.read(), listener.close()), daemon=True).start()

while True:
    try:
        conn, _ = listener.accept()
    except OSError:
        break
    conn.settimeout(10)
    try:
        tls = ctx.wrap_socket(conn, server_side=True)
    except (ssl.SSLError, OSError) as e:
        print(json.dumps({"error": type(e).__name__, "reason": getattr(e, "reason", None)}), flush=True)
        conn.close()
        continue
    info = {"sni": seen.pop(id(tls), None), "alpn": tls.selected_alpn_protocol(),
            "version": tls.version(), "cipher": tls.cipher()[0]}
    print(json.dumps(info), flush=True)
    try:
        if tls.recv(64):
            tls.sendall(b"pong")
    except (ssl.SSLError, OSError):
        pass
    tls.close()
