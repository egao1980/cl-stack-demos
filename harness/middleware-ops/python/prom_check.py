"""prometheus_client's reading of the demo's /metrics.

  prom_check.py URL

Scrapes URL twice with urllib (no Accept, then Accept: OpenMetrics), parses
the text with prometheus_client.parser and the OpenMetrics with the strict
openmetrics parser, checks both agree and every histogram series is whole
(cumulative buckets, +Inf == _count), and prints the request counts of
http_server_request_duration_seconds as
  count METHOD STATUS ROUTE N
sorted, ROUTE "-" when the series has no http_route. Exit 1 on a mismatch.
Run through
  uv run --no-project --with prometheus-client==0.26.0 python -I prom_check.py URL
"""

import importlib.metadata
import math
import sys
import urllib.request

from prometheus_client.openmetrics.parser import text_string_to_metric_families as parse_om
from prometheus_client.parser import text_string_to_metric_families as parse_text

FAMILY = "http_server_request_duration_seconds"
OM_ACCEPT = "application/openmetrics-text; version=1.0.0"
failed = False


def fail(msg):
    global failed
    failed = True
    print("MISMATCH " + msg)


def scrape(url, accept=None):
    req = urllib.request.Request(url, headers={"Accept": accept} if accept else {})
    with urllib.request.urlopen(req, timeout=10) as r:
        return r.status, r.headers.get("Content-Type"), r.read().decode("utf-8")


def series(families):
    """{labels without le: {"buckets": [(le, v)], "count": n, "sum": s}} of FAMILY."""
    out = {}
    for f in families:
        if f.name != FAMILY:
            continue
        for s in f.samples:
            labels = dict(s.labels)
            le = labels.pop("le", None)
            key = tuple(sorted(labels.items()))
            entry = out.setdefault(key, {"buckets": [], "count": None, "sum": None})
            if s.name.endswith("_bucket"):
                entry["buckets"].append((float(le), s.value))
            elif s.name.endswith("_count"):
                entry["count"] = s.value
            elif s.name.endswith("_sum"):
                entry["sum"] = s.value
    return out


def main(url):
    print("prometheus-client " + importlib.metadata.version("prometheus-client"))
    st, ct, text = scrape(url)
    om_st, om_ct, om = scrape(url, OM_ACCEPT)
    print(f"GET /metrics                      -> {st} {ct}")
    print(f"GET /metrics Accept: openmetrics  -> {om_st} {om_ct}")
    tf = list(parse_text(text))
    of = list(parse_om(om))  # strict: raises on a format error
    print(f"parser.text_string_to_metric_families: {len(tf)} families, "
          f"{sum(len(f.samples) for f in tf)} samples")
    print(f"openmetrics parser (strict):           {len(of)} families, "
          f"{sum(len(f.samples) for f in of)} samples")
    a, b = series(tf), series(of)
    if not a:
        fail(FAMILY + " not found")
    if a.keys() != b.keys():
        fail("the two formats give different series")
    for key, e in a.items():
        o = b.get(key, {})
        if (e["count"], e["sum"]) != (o.get("count"), o.get("sum")):
            fail(f"{key}: count/sum differ between the formats")
        bs = sorted(e["buckets"])
        vals = [v for _, v in bs]
        if vals != sorted(vals):
            fail(f"{key}: buckets not cumulative")
        if not bs or not math.isinf(bs[-1][0]) or bs[-1][1] != e["count"]:
            fail(f"{key}: +Inf bucket != _count")
    print(f"{FAMILY}: {len(a)} series, the same in both formats; "
          "every series cumulative with +Inf == _count")
    rows = []
    for key, e in a.items():
        d = dict(key)
        rows.append((d.get("http_request_method"), d.get("http_response_status_code"),
                     d.get("http_route", "-"), int(e["count"])))
    for m, s, r, n in sorted(rows):
        print(f"count {m} {s} {r} {n}")
    print("RESULT " + ("mismatch" if failed else "ok"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
