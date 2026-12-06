"""The same shapes with httpx, against a loopback keep-alive server.

Run: uv run --with httpx python python/httpx_check.py
"""

import asyncio
import socket
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

import httpx

lock = threading.Lock()
stats = {"requests": 0, "active": 0, "peak": 0, "conns": 0}
stopping = threading.Event()


def reset():
    with lock:
        stats.update(requests=0, active=0, peak=0, conns=0)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def setup(self):
        super().setup()
        with lock:
            stats["conns"] += 1

    def log_message(self, *args):
        pass

    def do_GET(self):
        url = urlparse(self.path)
        q = {k: int(v[0]) for k, v in parse_qs(url.query).items()}
        with lock:
            stats["requests"] += 1
            stats["active"] += 1
            stats["peak"] = max(stats["peak"], stats["active"])
        try:
            if url.path == "/stream":
                self.send_response(200)
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                for i in range(q.get("n", 5)):
                    time.sleep(q.get("gap", 150) / 1000)
                    line = f"data: {i}\n".encode()
                    self.wfile.write(b"%x\r\n%s\r\n" % (len(line), line))
                    self.wfile.flush()
                self.wfile.write(b"0\r\n\r\n")
                return
            if url.path == "/hang":
                stopping.wait(q.get("s", 3))
                body = b"late"
            else:
                time.sleep(q.get("ms", 0) / 1000)
                body = b"ok"
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        finally:
            with lock:
                stats["active"] -= 1


ThreadingHTTPServer.request_queue_size = 128
server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
server.daemon_threads = True
server.handle_error = lambda request, address: None  # quiet on client hang-ups
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{server.server_address[1]}"


def banner(title):
    print(f"\n{'=' * 78}\n== {title}\n{'=' * 78}")


def threads(n, fn):
    with ThreadPoolExecutor(n) as ex:
        return list(ex.map(lambda i: _catch(fn, i), range(n)))


def _catch(fn, i):
    try:
        return fn(i)
    except Exception as e:  # noqa: BLE001 - the demo prints what failed
        return e


print(f"httpx {httpx.__version__}, server: http.server ThreadingHTTPServer (HTTP/1.1 keep-alive)")

banner("1. 8 workers x 25 GET /ok, one client")
reset()
loops = set()


async def one_loop():
    async with httpx.AsyncClient() as client:
        async def worker():
            loops.add(id(asyncio.get_running_loop()))
            return sum([(await client.get(f"{BASE}/ok")).text == "ok" for _ in range(25)])
        return sum(await asyncio.gather(*[worker() for _ in range(8)]))

ok = asyncio.run(one_loop())
print(f"  AsyncClient, 8 tasks:          {ok} ok, event loops {len(loops)}, server conns {stats['conns']}")
reset()
with httpx.Client() as client:
    ok = sum(threads(8, lambda i: sum(client.get(f"{BASE}/ok").text == "ok" for _ in range(25))))
print(f"  Client shared by 8 threads:    {ok} ok, no event loop, server conns {stats['conns']}")

banner("2. 60 at once, httpx.Limits(max_connections=8)")
reset()
t0 = time.perf_counter()
with httpx.Client(limits=httpx.Limits(max_connections=8), timeout=30) as client:
    rs = threads(60, lambda i: client.get(f"{BASE}/ok?ms=50"))
failed = sum(not (isinstance(r, httpx.Response) and r.text == "ok") for r in rs)
print(f"  Client, 60 threads:  failed {failed}, server peak {stats['peak']}, conns {stats['conns']}, "
      f"{time.perf_counter() - t0:.2f} s")
reset()


async def burst():
    async with httpx.AsyncClient(limits=httpx.Limits(max_connections=8), timeout=30) as client:
        return await asyncio.gather(*[client.get(f"{BASE}/ok?ms=50") for _ in range(60)],
                                    return_exceptions=True)

t0 = time.perf_counter()
rs = asyncio.run(burst())
failed = sum(not (isinstance(r, httpx.Response) and r.text == "ok") for r in rs)
print(f"  AsyncClient, 60 tasks: failed {failed}, server peak {stats['peak']}, conns {stats['conns']}, "
      f"{time.perf_counter() - t0:.2f} s")

banner("3. 4 streamed bodies at once (/stream?n=5&gap=150)")


async def streams():
    t0 = time.perf_counter()
    async with httpx.AsyncClient() as client:
        async def reader():
            async with client.stream("GET", f"{BASE}/stream?n=5&gap=150") as r:
                head = time.perf_counter() - t0
                lines = [(line, time.perf_counter() - t0) async for line in r.aiter_lines()]
                return head, lines
        return await asyncio.gather(*[reader() for _ in range(4)])

for i, (head, lines) in enumerate(asyncio.run(streams())):
    print(f"  reader-{i}  headers {head:.2f} |" + " |".join(f" {l} @{t:.2f}" for l, t in lines))

banner("4. Errors")
with httpx.Client() as client:
    t0 = time.perf_counter()
    try:
        client.get(f"{BASE}/hang?s=4", timeout=1)
    except httpx.TimeoutException as e:
        print(f"  timeout=1 on /hang: {type(e).__name__} after {time.perf_counter() - t0:.2f} s")


async def close_in_flight():
    client = httpx.AsyncClient(timeout=30)
    t0 = time.perf_counter()
    tasks = [asyncio.create_task(client.get(f"{BASE}/hang?s=4")) for _ in range(3)]
    await asyncio.sleep(0.5)
    await client.aclose()
    rs = await asyncio.gather(*tasks, return_exceptions=True)
    for r in rs:
        print(f"  aclose() with 3 in flight: {type(r).__name__} at {time.perf_counter() - t0:.2f} s")
    try:
        await client.get(f"{BASE}/ok")
    except Exception as e:  # noqa: BLE001
        print(f"  a request after aclose(): {type(e).__name__}: {e}")

asyncio.run(close_in_flight())

client = httpx.Client(timeout=5)
t0 = time.perf_counter()
pool = ThreadPoolExecutor(3)
futs = [pool.submit(_catch, lambda i: client.get(f"{BASE}/hang?s=4"), 0) for _ in range(3)]
time.sleep(0.5)
client.close()
for f in futs:
    r = f.result()
    print(f"  Client(timeout=5).close() from another thread, 3 in flight: {type(r).__name__} at "
          f"{time.perf_counter() - t0:.2f} s")
pool.shutdown()

banner("5. Requests per second (GET /ok)")
with httpx.Client() as client:
    for n, per in ((1, 400), (8, 100)):
        best = 0
        for _ in range(3):
            t0 = time.perf_counter()
            threads(n, lambda i: [client.get(f"{BASE}/ok") for _ in range(per)])
            best = max(best, n * per / (time.perf_counter() - t0))
        print(f"  Client, {n} thread{'s' if n > 1 else ''}: {best:.0f} req/s (best of 3)")


async def async_rate(n, per):
    async with httpx.AsyncClient() as client:
        async def w():
            for _ in range(per):
                await client.get(f"{BASE}/ok")
        t0 = time.perf_counter()
        await asyncio.gather(*[w() for _ in range(n)])
        return n * per / (time.perf_counter() - t0)

for n, per in ((1, 400), (8, 100)):
    best = max(asyncio.run(async_rate(n, per)) for _ in range(3))
    print(f"  AsyncClient, {n} task{'s' if n > 1 else ''}: {best:.0f} req/s (best of 3)")

banner("6. IPv6 literal in Host, through a recording proxy")
seen = []
psock = socket.socket()
psock.bind(("127.0.0.1", 0))
psock.listen()


def proxy():
    while True:
        c, _ = psock.accept()
        data = b""
        while b"\r\n\r\n" not in data:
            data += c.recv(4096)
        head = data.split(b"\r\n\r\n")[0].decode().split("\r\n")
        host = next(h.split(":", 1)[1].strip() for h in head[1:] if h.lower().startswith("host:"))
        seen.append((head[0], host))
        c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        c.close()

threading.Thread(target=proxy, daemon=True).start()
with httpx.Client(proxy=f"http://127.0.0.1:{psock.getsockname()[1]}") as client:
    for u in ("http://[::1]/h", "http://[::1]:8080/h", "http://127.0.0.1:8080/h"):
        client.get(u)
for line, host in seen:
    print(f"  {line:36} Host: {host}")

stopping.set()
server.shutdown()
