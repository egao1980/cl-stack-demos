"""unittest.mock side of the harness-demos-mocks cross-check (stdlib only).

The same rate-quoting app as src/app.lisp, the same scenarios as section 12
of src/demo.lisp, with unittest.mock.patch. Prints one s-expression:
  ("<python version>" ("<scenario>" :key value ...) ...)
Run: uv run --no-project python -I python/xcheck.py
"""
import http.server
import sys
import threading
import urllib.error
import urllib.request
from fractions import Fraction
from unittest import mock

# --- the app ----------------------------------------------------------------

RATES_URL = "http://rates.test"
MAX_AGE = 60
_cache = {}
_cache_lock = threading.Lock()


class Response:
    def __init__(self, status, text):
        self.status, self.text = status, text

    def raise_for_status(self):
        if self.status >= 400:
            raise RuntimeError(f"HTTP {self.status}")


def http_get(url, headers=None):
    req = urllib.request.Request(url, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return Response(r.status, r.read().decode())
    except urllib.error.HTTPError as e:
        return Response(e.code, e.read().decode())


def now():
    import time
    return int(time.time())


def rate_url(currency):
    return f"{RATES_URL}/rate/{currency}"


def fetch_rate(currency):
    r = http_get(rate_url(currency), headers={"Accept": "text/plain"})
    r.raise_for_status()
    return Fraction(r.text.strip())


def cached_rate(currency):
    t = now()
    with _cache_lock:
        hit = _cache.get(currency)
    if hit and t - hit[1] < MAX_AGE:
        return hit[0]
    rate = fetch_rate(currency)
    with _cache_lock:
        _cache[currency] = (rate, t)
    return rate


def quote_price(usd_cents, currency):
    return round(usd_cents * cached_rate(currency))


def fetch_rates(currencies):
    out = {}

    def work(c):
        out[c] = fetch_rate(c)

    threads = [threading.Thread(target=work, args=(c,), name=f"rate {c}") for c in currencies]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    return [(c, out[c]) for c in currencies]


def quote_or_page(usd_cents, currency):
    try:
        return quote_price(usd_cents, currency)
    except Exception:
        page_oncall(f"rates down for {currency}")  # noqa: F821 (ops module)
        return None


# --- helpers ----------------------------------------------------------------

ME = sys.modules[__name__]
RATES = {"EUR": "1.0842", "GBP": "0.7931", "JPY": "151.37", "CHF": "0.8820"}


def show_call(c):
    """call('url', headers={'Accept': 'text/plain'}) -> "url Accept=text/plain"."""
    hdrs = " ".join(f"{k}={v}" for k, v in (c.kwargs.get("headers") or {}).items())
    return f"{c.args[0]} {hdrs}".strip()


class Kw(str):
    """A keyword, printed bare."""


def sexp(x):
    if isinstance(x, Kw):
        return str(x)
    if x is True:
        return "t"
    if x is None or x is False:
        return "nil"
    if isinstance(x, str):
        return '"' + x.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(x, (list, tuple)):
        return "(" + " ".join(sexp(e) for e in x) + ")"
    if isinstance(x, Fraction):
        return str(x)
    return str(x)


def row(name, **kv):
    return [name] + [s for k, v in kv.items() for s in (Kw(f":{k.replace('_', '-')}"), v)]


def ok(text):
    return Response(200, text)


# --- scenarios --------------------------------------------------------------

def cache():
    _cache.clear()
    times = iter([1000, 1030, 1059, 1060, 1090, 1150])
    plan = ["EUR", "EUR", "EUR", "EUR", "GBP", "EUR"]
    with mock.patch.object(ME, "now", side_effect=lambda: next(times)), \
         mock.patch.object(ME, "http_get",
                           side_effect=lambda url, headers=None: ok(RATES[url.rsplit("/", 1)[1]])) as get:
        quotes = [quote_price(1999, c) for c in plan]
        return row("cache",
                   count=get.call_count,
                   calls=[show_call(c) for c in get.call_args_list],
                   quotes=quotes,
                   called_with_eur=get.call_args == mock.call(rate_url("EUR"), headers={"Accept": "text/plain"}),
                   called_once=get.call_count == 1,
                   any_call_gbp=mock.call(rate_url("GBP"), headers={"Accept": "text/plain"}) in get.call_args_list)


def records():
    """Three fetches, one failing, then reset_mock."""
    def fake(url, headers=None):
        code = url.rsplit("/", 1)[1]
        if code not in RATES:
            raise RuntimeError("no route")
        return ok(RATES[code])

    with mock.patch.object(ME, "http_get", side_effect=fake) as get:
        rates = [fetch_rate("EUR"), fetch_rate("GBP")]
        try:
            fetch_rate("XXX")
        except RuntimeError:
            pass
        before = get.call_count
        last = show_call(get.call_args)
        get.reset_mock()
        after = get.call_count
        fetch_rate("CHF")
        return row("records", rates=rates, count=before, last=last,
                   count_after_reset=after,
                   called_once_after_reset=get.call_count == 1)


def threads():
    seen = []
    lock = threading.Lock()

    def fake(url, headers=None):
        with lock:
            seen.append(f"{url} {threading.current_thread().name}")
        return ok("1.0")

    with mock.patch.object(ME, "http_get", side_effect=fake) as get:
        fetch_rates(["EUR", "GBP", "JPY", "CHF"])
        names = {e.split(" ", 1)[1] for e in seen}
        return row("threads", count=get.call_count, calls=sorted(seen),
                   distinct_threads=len(names),
                   main_thread_called=threading.current_thread().name in names)


class _Rates(http.server.BaseHTTPRequestHandler):
    log = []

    def do_GET(self):
        code = self.path.rsplit("/", 1)[1]
        _Rates.log.append(f"{self.path} {self.headers.get('Accept')}")
        body = RATES.get(code, "unknown currency").encode()
        self.send_response(200 if code in RATES else 404)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def spy():
    global RATES_URL
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _Rates)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    saved, RATES_URL = RATES_URL, f"http://127.0.0.1:{port}"
    try:
        _cache.clear()
        with mock.patch.object(ME, "http_get", wraps=http_get) as get:
            cents = quote_price(1999, "GBP")
            call = show_call(get.call_args).replace(str(port), "<port>")
            return row("spy", cents=cents, count=get.call_count, call=call,
                       origin_log=list(_Rates.log))
    finally:
        RATES_URL = saved
        server.shutdown()


def outage():
    _cache.clear()
    with mock.patch.object(ME, "http_get", side_effect=RuntimeError("connection refused")), \
         mock.patch.object(ME, "page_oncall", create=True) as page:
        result = quote_or_page(1999, "EUR")
        pages = [c.args[0] for c in page.call_args_list]
    return row("outage", result=result, pages=pages, defined_after=hasattr(ME, "page_oncall"))


def restore():
    original = ME.http_get
    out = {}
    try:
        with mock.patch.object(ME, "http_get", return_value=ok("1.10")):
            raise ValueError("boom")
    except ValueError:
        out["after_error"] = ME.http_get is original
    with mock.patch.object(ME, "http_get", return_value=ok("1.10")):
        outer = fetch_rate("EUR")
        with mock.patch.object(ME, "http_get", return_value=ok("2.20")):
            inner = fetch_rate("EUR")
        back = fetch_rate("EUR")
    return row("nesting", after_error=out["after_error"], rates=[outer, inner, back],
               restored=ME.http_get is original)


if __name__ == "__main__":
    rows = [cache(), records(), threads(), spy(), outage(), restore()]
    print(sexp([sys.version.split()[0]] + rows))
