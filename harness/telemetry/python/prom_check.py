"""prometheus_client's view of the demo's /metrics endpoint.

  numbers LITERAL...        floatToGoString of each literal, one per line
  nan-histogram             a histogram that observed 0.5, NaN and 1.5
  scrape URL EVENTS         scrape URL in both formats, parse each with
                            prometheus_client's own parsers, replay EVENTS
                            with prometheus_client and diff the expositions

Exit status 1 when a check fails. Run through
  uv run --no-project --with prometheus-client==0.26.0 python -I prom_check.py ...
"""

import difflib
import importlib.metadata
import math
import sys
import urllib.request

import prometheus_client
from prometheus_client import CollectorRegistry, Counter, Gauge, Histogram, generate_latest
from prometheus_client.core import GaugeMetricFamily
from prometheus_client.openmetrics.exposition import generate_latest as generate_openmetrics
from prometheus_client.openmetrics.parser import text_string_to_metric_families as parse_openmetrics
from prometheus_client.parser import text_string_to_metric_families as parse_text
from prometheus_client.utils import floatToGoString

OM_ACCEPT = "application/openmetrics-text; version=1.0.0"
failed = False


def fail(msg):
    global failed
    failed = True
    print("MISMATCH " + msg)


def numbers(literals):
    env = {"inf": math.inf, "nan": math.nan, "__builtins__": {}}
    for lit in literals:
        print(floatToGoString(float(eval(lit, env))))


def scrape(url, accept=None):
    req = urllib.request.Request(url, headers={"Accept": accept} if accept else {})
    with urllib.request.urlopen(req, timeout=10) as r:
        return r.status, r.headers.get("Content-Type"), r.read().decode("utf-8")


def same_value(a, b):
    return (math.isnan(a) and math.isnan(b)) or a == b


def samples(families):
    """{(sample name, sorted labels): value}"""
    return {(s.name, tuple(sorted(s.labels.items()))): s.value
            for f in families for s in f.samples}


def replay(events_path):
    """The demo's request loop, recorded with prometheus_client."""
    prometheus_client.disable_created_metrics()
    r = CollectorRegistry()
    req = Counter("http_server_requests", "Requests handled.",
                  ["http_request_method", "http_response_status_code", "http_route"], registry=r)
    act = Gauge("http_server_active_requests", "Requests in flight.", registry=r)
    dur = Histogram("http_server_request_duration", "Time to answer a request.",
                    ["http_request_method", "http_route"], unit="seconds",
                    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0), registry=r)
    size = Histogram("http_server_response_body_size", "Response body size.", ["http_route"],
                     unit="bytes", registry=r,
                     buckets=(0.0, 5.0, 10.0, 25.0, 50.0, 75.0, 100.0, 250.0, 500.0, 750.0,
                              1000.0, 2500.0, 5000.0, 7500.0, 10000.0))
    depth = Gauge("jobs_queue_depth", "Jobs waiting.\nPer queue, \\ shards summed.", ["queue"],
                  registry=r)
    done = Counter("jobs_processed", "Jobs done.", ["queue"], registry=r)
    build = None
    with open(events_path, encoding="utf-8") as f:
        for line in f:
            op, *a = line.rstrip("\n").split("\t")
            if op == "req":
                method, route, status, latency, nbytes = a
                req.labels(method, status, route).inc()
                dur.labels(method, route).observe(float(latency))
                size.labels(route).observe(int(nbytes))
            elif op == "active":
                act.inc(int(a[0]))
            elif op == "queue":
                depth.labels(a[0]).set(int(a[1]))
                done.labels(a[0]).inc(int(a[2]))
            elif op == "build":
                build = a

    class BuildInfo:
        def collect(self):
            g = GaugeMetricFamily("app_build_info", "Build of this demo.", labels=["lisp", "version"])
            g.add_metric([build[1], build[0]], 1)
            yield g

    r.register(BuildInfo())
    return generate_latest(r).decode("utf-8"), generate_openmetrics(r).decode("utf-8")


def without_sbcl(text):
    """Drop the sbcl_* families (heap numbers change between scrapes)."""
    keep, dropped = [], 0
    for line in text.splitlines(keepends=True):
        bare = line[7:] if line.startswith(("# HELP ", "# TYPE ", "# UNIT ")) else line
        if bare.startswith("sbcl_"):
            dropped += 1
        else:
            keep.append(line)
    return "".join(keep), dropped


def main_scrape(url, events_path):
    print("prometheus-client " + importlib.metadata.version("prometheus-client"))
    status, ctype, text = scrape(url)
    print(f"GET {url} (no Accept) -> {status}, Content-Type: {ctype}")
    om_status, om_ctype, om_text = scrape(url, OM_ACCEPT)
    print(f"GET {url} (Accept: openmetrics) -> {om_status}, Content-Type: {om_ctype}")
    if ctype != "text/plain; version=0.0.4; charset=utf-8":
        fail("text Content-Type")
    if om_ctype != "application/openmetrics-text; version=1.0.0; charset=utf-8":
        fail("OpenMetrics Content-Type")

    text_fams = list(parse_text(text))
    om_fams = list(parse_openmetrics(om_text))  # strict: raises on any error
    print(f"parser.text_string_to_metric_families: {len(text_fams)} families, "
          f"{sum(len(f.samples) for f in text_fams)} samples")
    print(f"openmetrics.parser (strict): {len(om_fams)} families, "
          f"{sum(len(f.samples) for f in om_fams)} samples")
    print("  family                                  type       unit     samples")
    for f in om_fams:
        print(f"  {f.name:39} {f.type:10} {f.unit or '-':8} {len(f.samples)}")
    if [(f.name, f.type) for f in text_fams] != [(f.name, f.type) for f in om_fams]:
        fail("family names / types differ between the two formats")
    a, b = samples(text_fams), samples(om_fams)
    heap = [k for k in a if k[0].startswith("sbcl_")]
    for k in heap:  # two scrapes: the heap moved in between
        a.pop(k, None), b.pop(k, None)
    if a.keys() != b.keys() or not all(same_value(a[k], b[k]) for k in a):
        fail("samples differ between the two formats")
    else:
        print(f"both parses agree on all {len(a)} non-sbcl samples (names, labels, values)")

    py_text, py_om = replay(events_path)
    for label, ours, theirs in (("text 0.0.4", text, py_text), ("OpenMetrics", om_text, py_om)):
        ours, dropped = without_sbcl(ours)
        diff = list(difflib.unified_diff(theirs.splitlines(keepends=True),
                                         ours.splitlines(keepends=True),
                                         "prometheus_client", "telemetry-protocol"))
        if diff:
            fail(f"{label} differs from prometheus_client:")
            sys.stdout.writelines(diff)
        else:
            print(f"{label}: scraped text == prometheus_client's for the same events, byte for byte "
                  f"({len(ours.splitlines())} lines; {dropped} sbcl_* lines left out)")
    print("RESULT " + ("mismatch" if failed else "ok"))
    return 1 if failed else 0


def nan_histogram():
    """0.5, NaN, 1.5 observed on buckets (1, 2): the series lines."""
    prometheus_client.disable_created_metrics()
    r = CollectorRegistry()
    h = Histogram("nan_obs", "NaN.", buckets=(1, 2), registry=r)
    for v in (0.5, math.nan, 1.5):
        h.observe(v)
    for line in generate_latest(r).decode("utf-8").splitlines():
        if not line.startswith("#"):
            print(line)


if __name__ == "__main__":
    if sys.argv[1] == "numbers":
        numbers(sys.argv[2:])
    elif sys.argv[1] == "nan-histogram":
        nan_histogram()
    else:
        sys.exit(main_scrape(sys.argv[2], sys.argv[3]))
