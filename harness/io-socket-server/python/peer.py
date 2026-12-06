"""Python stdlib `socket` / `ssl` peers for the io-socket demo.

Each mode talks to a Lisp listener or UDP socket on loopback and prints what
it saw, one line per event. Every socket call has a timeout.

  tcp-client PORT HOST          echo lines through the Lisp TCP listener
  tls-client PORT CAFILE        TLS with the demo's self-signed cert as the CA
  udp-peer PORT                 UDP exchange with a Lisp UDP socket
"""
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


def tcp_client(port, host):
    family = socket.AF_INET6 if ":" in host else socket.AF_INET
    with socket.socket(family, socket.SOCK_STREAM) as s:
        s.settimeout(5)
        s.connect((host, port))
        for line in ["hello from python", "zwei", "три"]:
            s.sendall((line + "\n").encode())
            say(f"python tcp  sent {line!r:22} got {read_line(s)!r}")


def tls_client(port, cafile):
    ctx = ssl.create_default_context(cafile=cafile)  # verifies chain + hostname
    with socket.create_connection(("127.0.0.1", port), timeout=5) as raw:
        with ctx.wrap_socket(raw, server_hostname="localhost") as s:
            cert = s.getpeercert()
            cn = dict(x[0] for x in cert["subject"])["commonName"]
            say(f"python tls  verified peer CN={cn} (check_hostname={ctx.check_hostname})")
            say(f"python tls  {s.version()} {s.cipher()[0]}")
            s.sendall(b"hello over tls from python\n")
            say(f"python tls  got {read_line(s)!r}")


def udp_peer(port):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.settimeout(5)
        s.bind(("127.0.0.1", 0))
        s.sendto(b"hello from python", ("127.0.0.1", port))
        say(f"python udp  sent 'hello from python' from port {s.getsockname()[1]}")
        data, addr = s.recvfrom(65536)
        say(f"python udp  got {data.decode()!r} from lisp port {addr[1]}")
        s.sendto(b"echo: " + data, addr)
        # a 100-octet datagram into a 16-octet buffer: MSG_TRUNC says it was cut
        data, _, flags, _ = s.recvmsg(16)
        say(f"python udp  recvmsg(16) of lisp's 100-octet datagram: "
            f"{len(data)} octets, MSG_TRUNC={bool(flags & socket.MSG_TRUNC)}")
        s.sendto(bytes(range(100)), addr)
        say("python udp  sent a 100-octet datagram (octets 0..99)")


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "tcp-client":
        tcp_client(int(sys.argv[2]), sys.argv[3])
    elif mode == "tls-client":
        tls_client(int(sys.argv[2]), sys.argv[3])
    elif mode == "udp-peer":
        udp_peer(int(sys.argv[2]))
    else:
        sys.exit(f"unknown mode {mode}")
