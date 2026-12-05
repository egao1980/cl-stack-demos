"""The cross-check scenarios of harness-demos-executors, on concurrent.futures.

Standard library only:  uv run --no-project python -I futures_scenarios.py
Prints one "key value" line per fact. src/crosscheck.lisp runs the same
scenarios on cl-stack-executors and compares the lines.
"""

import concurrent.futures as cf
import threading
import time


class Boom(Exception):
    pass


def out(key, value):
    if isinstance(value, bool):
        value = "t" if value else "nil"
    elif isinstance(value, (list, tuple)):
        value = "(" + " ".join(str(v) for v in value) + ")"
    print(f"{key} {value}", flush=True)


def tenth(seconds):
    return f"{round(seconds, 1):.1f}"


def parallel():
    # 8 jobs of 0.2 s on 4 workers: two waves, about 0.4 s
    t0 = time.monotonic()
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        starts = []
        lock = threading.Lock()

        def job(i):
            with lock:
                starts.append(time.monotonic() - t0)
            time.sleep(0.2)
            return i * i

        fs = [ex.submit(job, i) for i in range(8)]
        results = [f.result() for f in fs]
    out("parallel.results", results)
    out("parallel.waves", len({tenth(s) for s in starts}))
    out("parallel.wall", tenth(time.monotonic() - t0))


def as_completed_order():
    names = {"a": 0.3, "b": 0.1, "c": 0.4, "d": 0.2}
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        fs = {ex.submit(lambda n=n, s=s: (time.sleep(s), n)[1]): n
              for n, s in names.items()}
        out("as-completed.submit-order", list(names))
        out("as-completed.order", [f.result() for f in cf.as_completed(fs)])


def error_identity():
    err = Boom("boom")

    def bad():
        raise err

    with cf.ThreadPoolExecutor(max_workers=1) as ex:
        f = ex.submit(bad)
        cf.wait([f])
        try:
            f.result()
            raised = None
        except Boom as e:
            raised = e
        out("error.state-failed", f.done() and not f.cancelled())
        out("error.same-object", raised is err)
        out("error.exception-same", f.exception() is err)


def timeout():
    release = threading.Event()
    with cf.ThreadPoolExecutor(max_workers=1) as ex:
        f = ex.submit(lambda: (release.wait(), 7)[1])
        try:
            f.result(timeout=0.1)
            timed_out = False
        except cf.TimeoutError:
            timed_out = True
        out("timeout.signalled", timed_out)
        out("timeout.still-running", f.running())
        release.set()
        out("timeout.then-value", f.result())


def cancel():
    release = threading.Event()
    started = threading.Event()
    with cf.ThreadPoolExecutor(max_workers=1) as ex:
        running = ex.submit(lambda: (started.set(), release.wait(), "r")[2])
        started.wait()
        queued = ex.submit(lambda: "q")
        out("cancel.queued", queued.cancel())
        out("cancel.running", running.cancel())
        out("cancel.queued-cancelled-p", queued.cancelled())
        try:
            queued.result()
            got = "value"
        except cf.CancelledError:
            got = "cancelled-error"
        out("cancel.wait-on-cancelled", got)
        release.set()
        out("cancel.running-value", running.result())
        out("cancel.done", running.cancel())


def callbacks():
    seen = []
    release = threading.Event()
    with cf.ThreadPoolExecutor(max_workers=1) as ex:
        f = ex.submit(lambda: (release.wait(), 5)[1])
        f.add_done_callback(lambda fut: seen.append(("before", fut.result())))
        queued = ex.submit(lambda: 6)
        queued.add_done_callback(lambda fut: seen.append(("cancelled", fut.cancelled())))
        queued.cancel()
        release.set()
        f.result()
        f.add_done_callback(lambda fut: seen.append(("after", fut.result())))
    out("callbacks.seen", [f"{k}:{'t' if v is True else v}" for k, v in seen])


def pmap():
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        delays = [0.3, 0.1, 0.2, 0.0]
        out("map.order", list(ex.map(lambda s: (time.sleep(s), s)[1], delays)))

    ran = []

    def item(x):
        ran.append(x)
        if x == 3:
            raise Boom("item 3")
        time.sleep(0.1)
        return x

    with cf.ThreadPoolExecutor(max_workers=1) as ex:
        try:
            list(ex.map(item, [1, 2, 3, 4, 5, 6]))
            failed = None
        except Boom as e:
            failed = str(e)
    out("map.error", failed)
    out("map.ran", ran)

    with cf.ThreadPoolExecutor(max_workers=2) as ex:
        t0 = time.monotonic()
        try:
            list(ex.map(time.sleep, [0.1, 0.1, 0.5, 0.5], timeout=0.3))
            to = False
        except cf.TimeoutError:
            to = True
        out("map.timeout", to)
        out("map.timeout-after", tenth(time.monotonic() - t0))


def wait_modes():
    with cf.ThreadPoolExecutor(max_workers=3) as ex:
        fast = ex.submit(time.sleep, 0.1)
        slow = ex.submit(time.sleep, 0.5)
        done, not_done = cf.wait([fast, slow], return_when=cf.FIRST_COMPLETED)
        out("wait.first-completed", [len(done), len(not_done)])

        def bad():
            time.sleep(0.1)
            raise Boom("x")

        b = ex.submit(bad)
        s2 = ex.submit(time.sleep, 0.6)
        done, not_done = cf.wait([b, s2], return_when=cf.FIRST_EXCEPTION)
        out("wait.first-exception", [len(done), len(not_done)])

        s3 = ex.submit(time.sleep, 0.6)
        done, not_done = cf.wait([s3], timeout=0.1)
        out("wait.timeout", [len(done), len(not_done)])
        done, not_done = cf.wait([fast, slow, b, s2, s3])
        out("wait.all", [len(done), len(not_done)])


def shutdown():
    ran = []
    ex = cf.ThreadPoolExecutor(max_workers=1)
    fs = [ex.submit(lambda i=i: (time.sleep(0.05), ran.append(i))) for i in range(4)]
    ex.shutdown(wait=True)
    out("shutdown.drain-ran", sorted(ran))
    out("shutdown.drain-states", ["done" if f.done() and not f.cancelled() else "x" for f in fs])

    started = threading.Event()
    ex = cf.ThreadPoolExecutor(max_workers=1)
    first = ex.submit(lambda: (started.set(), time.sleep(0.2), "first")[2])
    started.wait()
    rest = [ex.submit(lambda: "rest") for _ in range(3)]
    ex.shutdown(wait=True, cancel_futures=True)
    out("shutdown.cancel-first", first.result())
    out("shutdown.cancel-rest", ["cancelled" if f.cancelled() else "ran" for f in rest])
    try:
        ex.submit(lambda: 1)
        after = "accepted"
    except RuntimeError:
        after = "refused"
    out("shutdown.submit-after", after)


for scenario in (parallel, as_completed_order, error_identity, timeout, cancel,
                 callbacks, pmap, wait_modes, shutdown):
    scenario()
