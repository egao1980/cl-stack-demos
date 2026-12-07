"""Python stdlib peers for harness-demos-unix-sockets (Python 3.15 for SSLSocket.group()).

  uv run --no-project --python 3.15 python peer.py MODE ARGS...

  client PATH                socket.AF_UNIX client: 3 lines through the Lisp echo listener
  mpc-server PATH            multiprocessing.connection.Listener; upper-cases 3 messages
  mpc-client PATH            multiprocessing.connection.Client to a Lisp listener
  tls-client PATH CAFILE     ssl over AF_UNIX to the Lisp tls-accept listener
  tls-server PATH CERT KEY   ssl over AF_UNIX server for a Lisp client

Every socket has a timeout. One line per event, flushed.
"""
import os
import socket
import ssl
import sys


def say(*parts):
    print(*parts, flush=True)


def read_line(sock):
    buf = b""
    while not buf.endswith(b"\n"):
        chunk = sock.recv(1)
        if not chunk:
            break
        buf += chunk
    return buf.decode().rstrip("\n")


def peer_pid(sock):
    """macOS LOCAL_PEERPID (SOL_LOCAL 0, option 2); Linux SO_PEERCRED."""
    if sys.platform == "darwin":
        return sock.getsockopt(0, 2)
    if hasattr(socket, "SO_PEERCRED"):
        import struct
        pid, _, _ = struct.unpack("3i", sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
        return pid
    return None


def client(path):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(10)
        s.connect(path)
        say(f"python pid {os.getpid()} (parent {os.getppid()}); LOCAL_PEERPID of the listener: {peer_pid(s)}")
        for line in ["hello from python", "zwei", "три"]:
            s.sendall((line + "\n").encode())
            say(f"python sent {line!r:21} got {read_line(s)!r}")


def mpc_server(path):
    from multiprocessing.connection import Listener
    with Listener(path, family="AF_UNIX") as listener:
        say(f"listening pid {os.getpid()}")
        with listener.accept() as conn:
            say(f"python accepted; LOCAL_PEERPID of the client: {peer_pid(socket.socket(fileno=os.dup(conn.fileno())))}")
            for _ in range(3):
                if not conn.poll(10):
                    say("python: no message within 10 s")
                    return
                msg = conn.recv_bytes()
                conn.send_bytes(msg.upper())
                say(f"python recv_bytes {msg.decode()!r:24} → send_bytes {msg.upper().decode()!r}")
    say(f"python listener closed; socket file still there: {os.path.exists(path)}")


def mpc_client(path):
    from multiprocessing.connection import Client
    with Client(path, family="AF_UNIX") as conn:
        say(f"python pid {os.getpid()} connected")
        for msg in [b"frame one", b"\xd1\x82\xd1\x80\xd0\xb8 (three)", b"x" * 70000]:
            conn.send_bytes(msg)
            if not conn.poll(10):
                say("python: no reply within 10 s")
                return
            reply = conn.recv_bytes()
            shown = reply.decode() if len(reply) < 100 else f"<{len(reply)} octets, all {reply[:1]!r}>"
            say(f"python send_bytes {len(msg):6d} octets → recv_bytes {shown!r}")


def tls_client(path, cafile):
    ctx = ssl.create_default_context(cafile=cafile)
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as raw:
        raw.settimeout(10)
        raw.connect(path)
        with ctx.wrap_socket(raw, server_hostname="localhost") as s:
            cn = dict(x[0] for x in s.getpeercert()["subject"])["commonName"]
            say(f"python {sys.version.split()[0]}, {ssl.OPENSSL_VERSION}")
            say(f"python verified CN={cn}: {s.version()} {s.cipher()[0]} group {s.group()}")
            s.sendall(b"hello over ssl over AF_UNIX\n")
            say(f"python got {read_line(s)!r}")


def tls_server(path, cert, key):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as l:
        l.settimeout(20)
        l.bind(path)
        l.listen(1)
        say(f"listening pid {os.getpid()}")
        conn, _ = l.accept()
        conn.settimeout(10)
        with ctx.wrap_socket(conn, server_side=True) as s:
            say(f"python server: {s.version()} {s.cipher()[0]} group {s.group()}")
            line = read_line(s)
            s.sendall(f"python echo: {line}\n".encode())
            say(f"python server read {line!r}")
            try:
                s.unwrap()
            except (ssl.SSLError, OSError):
                pass
    os.unlink(path)


if __name__ == "__main__":
    mode, args = sys.argv[1], sys.argv[2:]
    {"client": client, "mpc-server": mpc_server, "mpc-client": mpc_client,
     "tls-client": tls_client, "tls-server": tls_server}[mode](*args)
