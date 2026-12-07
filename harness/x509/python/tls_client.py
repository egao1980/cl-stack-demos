"""Python ssl client for section 8 of harness-demos-x509 (stdlib only).

  uv run --no-project python tls_client.py PORT SERVER_HOSTNAME CAFILE|-

Connects to 127.0.0.1:PORT, verifies the server against CAFILE ("-" = the
system trust store) and SERVER_HOSTNAME, sends one line, prints what it saw.
"""

import hashlib
import socket
import ssl
import sys

port, server_hostname, cafile = int(sys.argv[1]), sys.argv[2], sys.argv[3]

ctx = ssl.create_default_context(cafile=None if cafile == "-" else cafile)
print(f"python {sys.version.split()[0]}, {ssl.OPENSSL_VERSION}")
try:
    with socket.create_connection(("127.0.0.1", port), timeout=10) as raw:
        with ctx.wrap_socket(raw, server_hostname=server_hostname) as tls:
            cert = tls.getpeercert()
            der = tls.getpeercert(binary_form=True)
            subject = ",".join(f"{k}={v}" for rdn in cert["subject"] for k, v in rdn)
            issuer = ",".join(f"{k}={v}" for rdn in cert["issuer"] for k, v in rdn)
            print(f"verified: {tls.version()} {tls.cipher()[0]}")
            print(f"peer subject {subject}")
            print(f"peer issuer {issuer}")
            print(f"peer SANs {cert['subjectAltName']}")
            print(f"peer sha256 {hashlib.sha256(der).hexdigest()}")
            tls.sendall(f"hello from Python ssl ({server_hostname})\n".encode())
            reply = b""
            while not reply.endswith(b"\n"):
                chunk = tls.recv(4096)
                if not chunk:
                    break
                reply += chunk
            print(f"reply {reply.decode().strip()!r}")
except ssl.SSLError as e:
    print(f"refused: {type(e).__name__}: {e.reason} ({e.verify_message if hasattr(e, 'verify_message') else ''})")
