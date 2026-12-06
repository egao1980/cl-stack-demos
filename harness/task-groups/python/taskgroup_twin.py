"""asyncio.TaskGroup twins of the task-group scenarios in src/demo.lisp.

    uv run --no-project --python 3.12 python python/taskgroup_twin.py

Stdlib only. One line per scenario: NAME<TAB>SUMMARY, the same SUMMARY
shape the Lisp demo prints. Elapsed times go after a second tab; they are
not compared.
"""

import asyncio
import sys
import threading
import time
import warnings

warnings.filterwarnings("ignore", "coroutine .* was never awaited")

LONG = 1.0
SHORT = 0.01


class Boom(Exception):
    pass


def new_log():
    return {"completed": set(), "canceled": set()}


def track(log, name, coro):
    async def run():
        try:
            value = await coro
        except asyncio.CancelledError:
            log["canceled"].add(name)
            raise
        log["completed"].add(name)
        return value

    return run()


async def sleep_then(seconds, value):
    await asyncio.sleep(seconds)
    return value


async def sleep_then_fail(seconds, message):
    await asyncio.sleep(seconds)
    raise Boom(message)


async def fail_now(message):
    raise Boom(message)


def errors_of(eg):
    out = []
    for e in eg.exceptions:
        if isinstance(e, BaseExceptionGroup):
            out.append("(group " + " ".join(errors_of(e)) + ")")
        else:
            out.append(str(e))
    return out


def fmt_set(s):
    return "{" + ",".join(sorted(s)) + "}"


def summary(outcome, log, results=None, errors=()):
    head = outcome
    if outcome == "ok":
        head += " (" + " ".join("nil" if r is None else str(r) for r in results) + ")"
    if errors:
        head += " [" + "; ".join(errors) + "]"
    return f"{head} completed={fmt_set(log['completed'])} canceled={fmt_set(log['canceled'])}"


async def run_scenario(body):
    log = new_log()
    start = time.monotonic()
    try:
        results = await body(log)
        s = summary("ok", log, results)
    except BaseExceptionGroup as eg:
        s = summary("group-error", log, errors=errors_of(eg))
    except TimeoutError:
        s = summary("timeout", log)
    except asyncio.CancelledError:
        s = summary("canceled", log)
    return s, time.monotonic() - start


async def all_ok(log):
    async with asyncio.TaskGroup() as tg:
        ts = [tg.create_task(track(log, n, sleep_then(d, n)))
              for n, d in (("a", 0.03), ("b", 0.01), ("c", 0.02))]
    return [t.result() for t in ts]


async def first_failure(log):
    async with asyncio.TaskGroup() as tg:
        tg.create_task(track(log, "slow1", sleep_then(LONG, "slow1")))
        tg.create_task(track(log, "bad", sleep_then_fail(SHORT, "boom")))
        tg.create_task(track(log, "slow2", sleep_then(LONG, "slow2")))


async def same_tick(log):
    async with asyncio.TaskGroup() as tg:
        tg.create_task(track(log, "x", fail_now("x failed")))
        tg.create_task(track(log, "y", fail_now("y failed")))
        tg.create_task(track(log, "slow", sleep_then(LONG, "slow")))


async def one_canceled(log):
    async with asyncio.TaskGroup() as tg:
        a = tg.create_task(track(log, "a", sleep_then(0.03, "a")))
        b = tg.create_task(track(log, "b", sleep_then(LONG, "b")))

        async def canceler():
            await asyncio.sleep(SHORT)
            b.cancel()
            return "c"

        c = tg.create_task(track(log, "c", canceler()))
    return [t.result() if not t.cancelled() else None for t in (a, b, c)]


async def nested(log):
    async def inner():
        async with asyncio.TaskGroup() as tg2:
            tg2.create_task(track(log, "inner-bad", sleep_then_fail(SHORT, "inner boom")))
            tg2.create_task(track(log, "inner-slow", sleep_then(LONG, "inner-slow")))

    async with asyncio.TaskGroup() as tg:
        tg.create_task(track(log, "outer-slow", sleep_then(LONG, "outer-slow")))
        tg.create_task(track(log, "inner", inner()))


async def group_timeout(log):
    async with asyncio.timeout(0.05):
        async with asyncio.TaskGroup() as tg:
            tg.create_task(track(log, "s1", sleep_then(LONG, "s1")))
            tg.create_task(track(log, "s2", sleep_then(LONG, "s2")))


async def thread_cancel(log):
    async def body():
        async with asyncio.TaskGroup() as tg:
            tg.create_task(track(log, "s1", sleep_then(LONG, "s1")))
            tg.create_task(track(log, "s2", sleep_then(LONG, "s2")))

    task = asyncio.ensure_future(body())
    loop = asyncio.get_running_loop()
    threading.Timer(0.05, lambda: loop.call_soon_threadsafe(task.cancel)).start()
    await task


async def run_closed():
    log = new_log()
    notes = []

    async def late_spawner(tg):
        try:
            await asyncio.sleep(LONG)
        except asyncio.CancelledError:
            try:
                tg.create_task(sleep_then(SHORT, "late"))
                notes.append("spawned")
            except RuntimeError:
                notes.append("closed-while-canceling")
            raise

    start = time.monotonic()
    holder = {}
    try:
        async with asyncio.TaskGroup() as tg:
            holder["tg"] = tg
            tg.create_task(track(log, "spawner", late_spawner(tg)))
            tg.create_task(track(log, "bad", sleep_then_fail(SHORT, "boom")))
    except BaseExceptionGroup as eg:
        s = summary("group-error", log, errors=errors_of(eg))
    try:
        holder["tg"].create_task(sleep_then(SHORT, "after"))
        notes.append("spawned-after-done")
    except RuntimeError:
        notes.append("closed-when-done")
    return s + " notes=" + ",".join(notes), time.monotonic() - start


async def ignores_token(log):
    """A child whose work runs in a thread and does not stop when canceled."""
    finished = {"at": None}
    start = time.monotonic()

    def work():
        time.sleep(0.3)
        finished["at"] = time.monotonic() - start

    async def worker():
        await asyncio.to_thread(work)
        return "worker"

    try:
        async with asyncio.TaskGroup() as tg:
            tg.create_task(track(log, "worker", worker()))
            tg.create_task(track(log, "bad", sleep_then_fail(SHORT, "boom")))
    except BaseExceptionGroup as eg:
        s = summary("group-error", log, errors=errors_of(eg))
    returned = time.monotonic() - start
    done_at_return = finished["at"] is not None
    await asyncio.sleep(0.4)
    return (s + f" work-done-at-return={'yes' if done_at_return else 'no'}"
            + f" work-done-later={'yes' if finished['at'] else 'no'}"), returned


async def main():
    print(f"asyncio.TaskGroup on Python {sys.version.split()[0]}")
    order = []
    loop = asyncio.get_running_loop()
    done = loop.create_future()
    for tag in ("a", "b", "c"):
        loop.call_soon(order.append, tag)
    loop.call_soon(done.set_result, None)
    await done
    print(f"call-soon-order\t{' '.join(order)}\t-")
    for name, body in (("all-ok", all_ok), ("first-failure", first_failure),
                       ("same-tick-failures", same_tick), ("one-canceled", one_canceled),
                       ("nested", nested), ("group-timeout", group_timeout),
                       ("thread-cancel", thread_cancel)):
        s, t = await run_scenario(body)
        print(f"{name}\t{s}\t{t:.2f}s")
    s, t = await run_closed()
    print(f"closed\t{s}\t{t:.2f}s")
    s, t = await ignores_token(new_log())
    print(f"ignores-token\t{s}\t{t:.2f}s")


asyncio.run(main())
