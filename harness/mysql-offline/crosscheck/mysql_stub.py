"""A tiny MySQL wire-protocol stub for the harness-demos-mysql-offline tour.

It speaks just enough of the protocol for a login: handshake v10 with
caching_sha2_password, optional TLS (SSLRequest), the fast-auth scramble
check, full auth (RSA-OAEP SHA-1 on plain TCP, cleartext over TLS, the
public-key request), an auth cache (cold login -> full auth, warm -> fast
auth), then OK for COM_QUERY / COM_PING / COM_RESET_CONNECTION until
COM_QUIT. It is not a database: every query answers OK.

Usage: mysql_stub.py DIR   (writes DIR/port, DIR/ca.pem, DIR/server-key.pub.pem,
DIR/lan-ip, and logs one line per event to DIR/stub.log)
"""
import datetime
import hashlib
import ipaddress
import os
import socket
import ssl
import sys

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, padding, rsa
from cryptography.x509.oid import NameOID

USERS = {"app": "s3cret", "fetch": "s3cret", "nokey": "s3cret", "tls": "s3cret",
         "lan": "s3cret", "nopw": ""}
CLIENT_CONNECT_WITH_DB = 0x8
CLIENT_SSL = 0x800
CLIENT_PLUGIN_AUTH_LENENC = 0x200000
SERVER_CAPS = (0x1 | 0x2 | 0x4 | 0x8 | 0x200 | 0x2000 | 0x8000 | 0x10000
               | 0x20000 | 0x80000 | 0x200000 | 0x1000000)
OK = b"\x00\x00\x00\x02\x00\x00\x00"

DIR = sys.argv[1]
LOG = open(os.path.join(DIR, "stub.log"), "a", buffering=1)
TLS_ON = os.environ.get("STUB_TLS", "1") == "1"
cache = set()


def log(msg):
    LOG.write(msg + "\n")


def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.0.2.1", 9))  # no packet is sent for UDP connect
        ip = s.getsockname()[0]
        return None if ip.startswith("127.") else ip
    except OSError:
        return None
    finally:
        s.close()


def make_certs(ip):
    """A CA and a server certificate for localhost, 127.0.0.1 and IP."""
    now = datetime.datetime.now(datetime.timezone.utc)
    ca_key = ec.generate_private_key(ec.SECP256R1())
    ca_name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "demo stub CA")])
    ca = (x509.CertificateBuilder().subject_name(ca_name).issuer_name(ca_name)
          .public_key(ca_key.public_key()).serial_number(x509.random_serial_number())
          .not_valid_before(now - datetime.timedelta(minutes=5))
          .not_valid_after(now + datetime.timedelta(days=1))
          .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
          .add_extension(x509.KeyUsage(False, False, False, False, False, True, True, False, False),
                         critical=True)
          .sign(ca_key, hashes.SHA256()))
    key = ec.generate_private_key(ec.SECP256R1())
    sans = [x509.DNSName("localhost"), x509.IPAddress(ipaddress.ip_address("127.0.0.1"))]
    if ip:
        sans.append(x509.IPAddress(ipaddress.ip_address(ip)))
    cert = (x509.CertificateBuilder()
            .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "localhost")]))
            .issuer_name(ca_name).public_key(key.public_key())
            .serial_number(x509.random_serial_number())
            .not_valid_before(now - datetime.timedelta(minutes=5))
            .not_valid_after(now + datetime.timedelta(days=1))
            .add_extension(x509.SubjectAlternativeName(sans), critical=False)
            .add_extension(x509.ExtendedKeyUsage([x509.oid.ExtendedKeyUsageOID.SERVER_AUTH]),
                           critical=False)
            .sign(ca_key, hashes.SHA256()))
    pem = lambda c: c.public_bytes(serialization.Encoding.PEM)
    with open(os.path.join(DIR, "ca.pem"), "wb") as f:
        f.write(pem(ca))
    with open(os.path.join(DIR, "server-cert.pem"), "wb") as f:
        f.write(pem(cert))
    with open(os.path.join(DIR, "server-tls-key.pem"), "wb") as f:
        f.write(key.private_bytes(serialization.Encoding.PEM,
                                  serialization.PrivateFormat.PKCS8,
                                  serialization.NoEncryption()))


class Conn:
    def __init__(self, sock):
        self.sock, self.seq = sock, 0

    def recv_exact(self, n):
        buf = b""
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise EOFError("client closed")
            buf += chunk
        return buf

    def read(self):
        hdr = self.recv_exact(4)
        self.seq = (hdr[3] + 1) & 0xFF
        return self.recv_exact(int.from_bytes(hdr[:3], "little"))

    def write(self, payload):
        self.sock.sendall(len(payload).to_bytes(3, "little") + bytes([self.seq]) + payload)
        self.seq = (self.seq + 1) & 0xFF

    def err(self, code, state, msg):
        self.write(b"\xff" + code.to_bytes(2, "little") + b"#" + state.encode() + msg.encode())


def lenenc(p, pos):
    b = p[pos]
    if b < 0xFB:
        return b, pos + 1
    n = {0xFC: 2, 0xFD: 3, 0xFE: 8}[b]
    return int.from_bytes(p[pos + 1:pos + 1 + n], "little"), pos + 1 + n


def sha256(b):
    return hashlib.sha256(b).digest()


def xor(a, b):
    return bytes(x ^ b[i % len(b)] for i, x in enumerate(a))


def session(sock, rsa_key, pub_pem, tls_ctx):
    c = Conn(sock)
    scramble = os.urandom(20).replace(b"\x00", b"\x01")
    caps = SERVER_CAPS | (CLIENT_SSL if tls_ctx else 0)
    c.write(b"\x0a" + b"8.4.0-stub\x00" + (7).to_bytes(4, "little") + scramble[:8] + b"\x00"
            + (caps & 0xFFFF).to_bytes(2, "little") + b"\xff" + b"\x02\x00"
            + (caps >> 16).to_bytes(2, "little") + bytes([21]) + b"\x00" * 10
            + scramble[8:] + b"\x00" + b"caching_sha2_password\x00")
    p = c.read()
    tls = False
    if len(p) == 32 and int.from_bytes(p[:4], "little") & CLIENT_SSL:
        c.sock = tls_ctx.wrap_socket(c.sock, server_side=True)
        tls = True
        log(f"  SSLRequest -> TLS {c.sock.version()}")
        p = c.read()
    ccaps = int.from_bytes(p[:4], "little")
    pos = 32
    end = p.index(0, pos)
    user = p[pos:end].decode()
    pos = end + 1
    if ccaps & CLIENT_PLUGIN_AUTH_LENENC:
        n, pos = lenenc(p, pos)
    else:
        n, pos = p[pos], pos + 1
    auth = p[pos:pos + n]
    pos += n
    db = None
    if ccaps & CLIENT_CONNECT_WITH_DB:
        end = p.index(0, pos)
        db = p[pos:end].decode()
        pos = end + 1
    end = p.index(0, pos)
    plugin = p[pos:end].decode()
    log(f"  HandshakeResponse41: user={user!r} db={db!r} plugin={plugin} "
        f"auth-response={len(auth)} octets, tls={tls}")
    pw = USERS.get(user)
    if pw is None:
        c.err(1045, "28000", f"Access denied for user '{user}'")
        log("  unknown user -> ERR 1045")
        return
    if pw == "":
        c.write(OK) if not auth else c.err(1045, "28000", "Access denied")
        log("  empty password -> OK" if not auth else "  empty password expected -> ERR 1045")
        return command_loop(c) if not auth else None
    s1 = sha256(pw.encode())
    fast_ok = auth == xor(s1, sha256(sha256(s1) + scramble))
    log(f"  fast-auth scramble {'matches' if fast_ok else 'does not match'} "
        "SHA256(pw) XOR SHA256(SHA256(SHA256(pw)) + scramble)")
    if user in cache and fast_ok:
        c.write(b"\x01\x03")
        c.write(OK)
        log("  cached -> fast auth success (0x03), OK")
        return command_loop(c)
    c.write(b"\x01\x04")
    log("  not cached -> perform full auth (0x04)")
    p = c.read()
    if p == b"\x02":
        log("  client asked for the public key (0x02) -> sent PEM")
        c.write(b"\x01" + pub_pem)
        p = c.read()
    if tls:
        got = p
        log(f"  full auth over TLS: cleartext {len(p)} octets")
    else:
        try:
            got = xor(rsa_key.decrypt(p, padding.OAEP(mgf=padding.MGF1(hashes.SHA1()),
                                                       algorithm=hashes.SHA1(), label=None)),
                      scramble)
            log(f"  full auth on plain TCP: RSA-OAEP(SHA-1) {len(p)} octets, decrypted and "
                "XORed with the scramble")
        except ValueError as e:
            log(f"  RSA decrypt failed: {e!r}")
            got = b""
    if got == pw.encode() + b"\x00":
        cache.add(user)
        c.write(OK)
        log("  password matches -> OK (user cached)")
        return command_loop(c)
    c.err(1045, "28000", f"Access denied for user '{user}' (using password: YES)")
    log("  password does not match -> ERR 1045")


def command_loop(c):
    names = {0x01: "COM_QUIT", 0x03: "COM_QUERY", 0x0E: "COM_PING", 0x1F: "COM_RESET_CONNECTION"}
    while True:
        p = c.read()
        cmd = p[0]
        detail = f" {p[1:].decode()!r}" if cmd == 0x03 else ""
        log(f"  {names.get(cmd, hex(cmd))}{detail}")
        if cmd == 0x01:
            return
        if cmd in names:
            c.write(OK)
        else:
            c.err(1047, "08S01", "Unknown command")


def main():
    ip = lan_ip()
    make_certs(ip)
    rsa_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    pub_pem = rsa_key.public_key().public_bytes(serialization.Encoding.PEM,
                                                serialization.PublicFormat.SubjectPublicKeyInfo)
    with open(os.path.join(DIR, "server-key.pub.pem"), "wb") as f:
        f.write(pub_pem)
    tls_ctx = None
    if TLS_ON:
        tls_ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls_ctx.load_cert_chain(os.path.join(DIR, "server-cert.pem"),
                                os.path.join(DIR, "server-tls-key.pem"))
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("0.0.0.0" if ip else "127.0.0.1", 0))
    srv.listen(4)
    with open(os.path.join(DIR, "lan-ip"), "w") as f:
        f.write(ip or "")
    with open(os.path.join(DIR, "port.tmp"), "w") as f:
        f.write(str(srv.getsockname()[1]))
    os.rename(os.path.join(DIR, "port.tmp"), os.path.join(DIR, "port"))
    while True:
        sock, peer = srv.accept()
        log(f"connection from {peer[0]}")
        try:
            session(sock, rsa_key, pub_pem, tls_ctx)
        except (EOFError, ConnectionError, ssl.SSLError, OSError) as e:
            log(f"  connection ended: {type(e).__name__}: {e}")
        finally:
            try:
                sock.close()
            except OSError:
                pass


if __name__ == "__main__":
    main()
