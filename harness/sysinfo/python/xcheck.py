"""psutil side of the sysinfo demo: print one sample as a Lisp plist.

Usage: uv run --no-project --with psutil python -I xcheck.py MODE PID [ARG]
  MODE sample  PID DISK-PATH  everything the side-by-side table compares
  MODE cpu     PID SECONDS    psutil cpu_percent (system, and PID) over SECONDS
The demo reads the output with *read-eval* NIL.
"""

import collections
import sys

import psutil


def lisp(x):
    if x is None or x is False:
        return "NIL"
    if x is True:
        return "T"
    if isinstance(x, int):
        return str(int(x))
    if isinstance(x, float):
        s = repr(x)
        return s.replace("e", "d") if "e" in s else s + "d0"
    if isinstance(x, str):
        return '"' + x.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(x, dict):
        return "(" + " ".join(":" + k.replace("_", "-") + " " + lisp(v) for k, v in x.items()) + ")"
    if hasattr(x, "_fields"):
        return lisp({f: getattr(x, f) for f in x._fields})
    if isinstance(x, (list, tuple)):
        return "(" + " ".join(lisp(i) for i in x) + ")"
    raise TypeError(type(x))


def attempt(f):
    try:
        return f()
    except (psutil.Error, OSError, NotImplementedError, AttributeError):
        return None


def process(pid):
    try:
        p = psutil.Process(pid)
        with p.oneshot():
            d = p.as_dict(attrs=["pid", "ppid", "name", "exe", "status", "username",
                                 "create_time", "num_threads", "nice", "cmdline"],
                          ad_value=None)
            mem = attempt(p.memory_info)
            cpu = attempt(p.cpu_times)
            d["rss"] = mem and mem.rss
            d["vms"] = mem and mem.vms
            d["cpu_user"] = cpu and cpu.user
            d["cpu_system"] = cpu and cpu.system
            d["uid"] = attempt(lambda: p.uids().real)
        return d
    except psutil.NoSuchProcess:
        return None


def sample(pid, disk):
    nics = psutil.net_io_counters(pernic=True)
    return {
        "version": psutil.__version__,
        "cpu_count_logical": psutil.cpu_count(),
        "cpu_count_physical": psutil.cpu_count(logical=False),
        "cpu_times": psutil.cpu_times(),
        "per_cpu_count": len(psutil.cpu_times(percpu=True)),
        "load_average": list(psutil.getloadavg()),
        "boot_time": psutil.boot_time(),
        "virtual_memory": psutil.virtual_memory(),
        "swap_memory": psutil.swap_memory(),
        "partitions": [p.mountpoint for p in psutil.disk_partitions(all=False)],
        "partitions_all": len(psutil.disk_partitions(all=True)),
        "disk_usage": psutil.disk_usage(disk),
        "net_total": psutil.net_io_counters(pernic=False),
        "lo0": nics.get("lo0"),
        "nic_count": len(nics),
        "pid_count": len(psutil.pids()),
        "statuses": dict(collections.Counter(p.info["status"] for p in psutil.process_iter(["status"]))),
        "process": process(pid),
        "parent": process(psutil.Process(pid).ppid()),
        "process_1": process(1),
    }


def cpu(pid, seconds):
    p = psutil.Process(pid)
    p.cpu_percent(None)
    total = psutil.cpu_percent(interval=seconds)
    return {"system": total, "process": p.cpu_percent(None)}


def main():
    mode, pid = sys.argv[1], int(sys.argv[2])
    if mode == "sample":
        out = sample(pid, sys.argv[3])
    else:
        out = cpu(pid, float(sys.argv[3]))
    sys.stdout.write(lisp(out) + "\n")


main()
