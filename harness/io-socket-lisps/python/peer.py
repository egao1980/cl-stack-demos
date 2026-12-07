"""Python peer for the io-socket-lisps matrix (stdlib only).

  uv run --no-project python peer.py server PATH      UDP echo + Unix listener until stdin closes
  uv run --no-project python peer.py client PORT PATH  one UDP and one Unix round trip

Same protocol as src/matrix-peer.lisp:
  UDP:  "<name> echoes: <datagram>"
  Unix: "<name> got <line> peer (:PID n :UID n :GID n)"  (macOS LOCAL_PEERPID + LOCAL_PEERCRED)
"""
import os
import socket
import struct
import sys
import threading

NAME = "PYTHON"
SOL_LOCAL, LOCAL_PEERCRED, LOCAL_PEERPID = 0, 1, 2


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


def peer_credentials(sock):
    if sys.platform == "darwin":
        pid = sock.getsockopt(SOL_LOCAL, LOCAL_PEERPID)
        # struct xucred: u_int cr_version; uid_t cr_uid; short cr_ngroups; gid_t cr_groups[16]
        raw = sock.getsockopt(SOL_LOCAL, LOCAL_PEERCRED, 76)
        _, uid, _ngroups, gid = struct.unpack_from("IIh2xI", raw)
        return f"(:PID {pid} :UID {uid} :GID {gid})"
    pid, uid, gid = struct.unpack("3i", sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
    return f"(:PID {pid} :UID {uid} :GID {gid})"


def server(path):
    udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    udp.bind(("127.0.0.1", 0))
    unix = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    unix.bind(path)
    unix.listen(16)
    counts = {"udp": 0, "unix": 0}
    stop = threading.Event()
    udp.settimeout(0.2)
    unix.settimeout(0.2)

    def serve_udp():
        while not stop.is_set():
            try:
                data, addr = udp.recvfrom(2048)
            except TimeoutError:
                continue
            counts["udp"] += 1
            udp.sendto(f"{NAME} echoes: ".encode() + data, addr)

    def serve_unix():
        while not stop.is_set():
            try:
                conn, _ = unix.accept()
            except TimeoutError:
                continue
            counts["unix"] += 1
            with conn:
                conn.settimeout(10)
                creds = peer_credentials(conn)
                line = read_line(conn)
                conn.sendall(f"{NAME} got {line} peer {creds}\n".encode())

    threads = [threading.Thread(target=serve_udp, daemon=True),
               threading.Thread(target=serve_unix, daemon=True)]
    for t in threads:
        t.start()
    say(f"@@READY {udp.getsockname()[1]}")
    for _ in sys.stdin:
        pass
    stop.set()  # the waiters time out every 0.2 s and see it
    for t in threads:
        t.join(5)
    udp.close()
    unix.close()
    os.unlink(path)
    say(f"@@SERVED {counts['udp']} {counts['unix']}")


def client(port, path):
    say(f"RESULT pid {os.getpid()}")
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as u:
            u.settimeout(5)
            u.sendto(f"hi from {NAME}".encode(), ("127.0.0.1", port))
            data, _ = u.recvfrom(2048)
            say(f"RESULT udp {data.decode()}")
    except OSError as e:
        say(f"RESULT udp-error {e!r}")
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
            c.settimeout(5)
            c.connect(path)
            c.sendall(f"hi from {NAME} pid {os.getpid()}\n".encode())
            say(f"RESULT unix {read_line(c)}")
    except OSError as e:
        say(f"RESULT unix-error {e!r}")


if __name__ == "__main__":
    if sys.argv[1] == "server":
        server(sys.argv[2])
    else:
        client(int(sys.argv[2]), sys.argv[3])
