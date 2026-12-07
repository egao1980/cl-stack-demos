"""Python ssl client for section 12 of harness-demos-x509 (stdlib, Python 3.15+).

  uv run --no-project --python 3.15 python tls_group_client.py PORT CAFILE \
      [--max12] [--groups G] [--ciphers C]

Connects to 127.0.0.1:PORT (server name localhost), prints the protocol,
suite and key-share group it got.
"""

import socket
import ssl
import sys

port, cafile, args = int(sys.argv[1]), sys.argv[2], sys.argv[3:]
ctx = ssl.create_default_context(cafile=cafile)
if "--max12" in args:
    ctx.maximum_version = ssl.TLSVersion.TLSv1_2
if "--groups" in args:
    ctx.set_groups(args[args.index("--groups") + 1])
if "--ciphers" in args:
    ctx.set_ciphers(args[args.index("--ciphers") + 1])
print(f"python {sys.version.split()[0]}, {ssl.OPENSSL_VERSION}, options {' '.join(args) or '-'}")
try:
    with socket.create_connection(("127.0.0.1", port), timeout=10) as raw:
        with ctx.wrap_socket(raw, server_hostname="localhost") as tls:
            print(f"verified: {tls.version()} {tls.cipher()[0]} group {tls.group()}")
            tls.sendall(b"hello from Python\n")
            tls.recv(4096)
except ssl.SSLError as e:
    print(f"refused: {type(e).__name__}: {e.reason}")
