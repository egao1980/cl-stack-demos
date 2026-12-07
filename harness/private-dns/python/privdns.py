"""dnspython against the demo's loopback DoH / DoT servers, and a tiny
dnspython DoT server for the Lisp client.

  version
  doh PORT CA NAME TYPE H(1|2) METHOD(post|get) [PATH]
  dot PORT CA NAME TYPE
  padlen NAME...            unpadded and pad=128 query lengths
  dotserver CERT KEY COUNT  print the port, answer COUNT connections
"""
import socket
import ssl
import struct
import sys

import dns.message
import dns.query
import dns.rcode
import dns.rrset
import dns.version

sys.stdout.reconfigure(newline="\n")


def show(r):
    print(dns.rcode.to_text(r.rcode()), *[rd.to_text() for rrset in r.answer for rd in rrset])


def query(name, rtype):
    return dns.message.make_query(name, rtype, use_edns=0, pad=128)


cmd = sys.argv[1]
if cmd == "version":
    import importlib.metadata as md
    names = {d.metadata["Name"] for d in md.distributions()}
    http = [f"{n} {md.version(n)}" for n in ("httpx2", "httpx", "h2") if n in names]
    print(f"dnspython {dns.version.version} ({', '.join(http)}), Python {sys.version.split()[0]}")
elif cmd == "doh":
    port, ca, name, rtype, h, method = sys.argv[2:8]
    path = sys.argv[8] if len(sys.argv) > 8 else "/dns-query"
    q = query(name, rtype)
    version = dns.query.HTTPVersion.H2 if h == "2" else dns.query.HTTPVersion.H1
    try:
        r = dns.query.https(q, f"https://dns.test:{port}{path}", bootstrap_address="127.0.0.1",
                            verify=ca, post=(method == "post"), http_version=version, timeout=5)
        show(r)
    except Exception as e:  # report, the demo prints it
        print("ERROR", type(e).__name__, str(e).splitlines()[0] if str(e) else "")
    print(len(q.to_wire()))
elif cmd == "dot":
    port, ca, name, rtype = sys.argv[2:6]
    q = query(name, rtype)
    ctx = ssl.create_default_context(cafile=ca)
    try:
        r = dns.query.tls(q, "127.0.0.1", port=int(port), server_hostname="dns.test",
                          ssl_context=ctx, timeout=5)
        show(r)
    except Exception as e:
        print("ERROR", type(e).__name__, str(e).splitlines()[0] if str(e) else "")
    print(len(q.to_wire()))
elif cmd == "padlen":
    for name in sys.argv[2:]:
        plain = dns.message.make_query(name, "A", use_edns=0)
        print(name, len(plain.to_wire()), len(query(name, "A").to_wire()))
elif cmd == "dotserver":
    cert, key, count = sys.argv[2], sys.argv[3], int(sys.argv[4])
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    srv = socket.socket()
    srv.bind(("127.0.0.1", 0))
    srv.listen(5)
    print(srv.getsockname()[1], flush=True)

    def read_exactly(conn, n):
        buf = b""
        while len(buf) < n:
            chunk = conn.recv(n - len(buf))
            if not chunk:
                return None
            buf += chunk
        return buf

    for _ in range(count):
        raw, _ = srv.accept()
        with ctx.wrap_socket(raw, server_side=True) as conn:
            n = 0
            while True:
                head = read_exactly(conn, 2)
                if head is None:
                    break
                wire = read_exactly(conn, struct.unpack("!H", head)[0])
                q = dns.message.from_wire(wire)
                n += 1
                opt = [o for o in q.options if o.otype == 12]
                print(f"dnspython server: {q.question[0].name} {len(wire)} octets, "
                      f"padding {len(opt[0].to_wire()) if opt else 'none'}, query {n} on this connection",
                      flush=True)
                r = dns.message.make_response(q, pad=468)
                r.answer.append(dns.rrset.from_text(q.question[0].name, 60, "IN", "A", "192.0.2.53"))
                w = r.to_wire()
                conn.sendall(struct.pack("!H", len(w)) + w)
