# sysinfo demo: psutil's role on a live Mac, checked against psutil

`harness-demos-sysinfo` is a tour of **sysinfo-protocol 0.1.3** on **sysinfo-backend-darwin 0.1.1** (cl-stack#591), both from GHCR. It calls every public function on the Mac that runs it, makes the numbers move on purpose (threads burning CPU, a loopback ping, child processes started through **process-protocol 0.4.2** / **process-backend-uiop 0.3.5**), shows each condition, and puts the values next to Python psutil's in one table.

Every number comes from the run. The self-checks compare values with each other (per-CPU sums, percent formulas, `:pernic nil` sums), with what the demo did (4 threads should read about 400%, the ping should show on `lo0`, the child's ppid should be this SBCL) and with psutil. The summary line counts the mismatches. The code is in [`src/demo.lisp`](src/demo.lisp), the psutil side in [`python/xcheck.py`](python/xcheck.py), and [`demo-output.txt`](demo-output.txt) is the output of the last run.

User name, home directory and host name are masked in the output (`<user>`, `~`, `<host>`). The protocol has no call that returns MAC or IP addresses.

## Run

```bash
cd harness/sysinfo
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-sysinfo")' \
  --eval '(harness-demos-sysinfo:run-demos)' > demo-output.txt 2>&1
```

It needs macOS, SBCL, `cl-repo`, and `uv` for the psutil side (`uv run --no-project --with psutil`; without uv that side is skipped). No network beyond loopback. A run takes about 15 s on an M-series Mac.

## What each section shows

0. **Versions and `supports-p`.** Every keyword in `+metrics+`: all yes except `:cpu-frequency` (Apple silicon has no sysctl for it). Keywords for psutil calls the protocol lacks (`:disk-io-counters`, `:net-if-addrs`, `:users`, `:sensors-battery`, ...) read NIL.
1. **CPU.** `cpu-count` logical and physical, `cpu-times` (macOS reports user, system, idle and nice; the Linux-only slots are NIL), `cpu-times-total` / `cpu-times-busy`, `per-cpu-times` for all 10 CPUs (their user times add up to the host's), `cpu-frequency` signalling `unsupported-metric`, `load-average`.
2. **CPU percent under real load.** `cpu-percent :interval 0.5`, then `:since` the returned sample (no sleep), then `:percpu t`. Then 4 threads spin in this SBCL: system percent goes from 2.9% to 41.8% (+40% expected on 10 CPUs), `process-cpu-percent` of our own pid reads 399.3% (psutil at the same moment: 399.8%), and 4 CPUs read 100%. After the threads stop, our process falls back to 0%.
3. **Memory.** `virtual-memory` (total, available, used, free, active, inactive, wired; the Linux-only slots are NIL), `percent` checked against `(usage-percent (- total available) total)`, and `swap-memory` with swap-in/out bytes since boot.
4. **Disks.** `disk-partitions` (9 physical) and `:all t` (12, adding `/dev`, an OrbStack mount and the automounted `/System/Volumes/Data/home`), `disk-usage` of `/`, home and the data volume (percent = used / (used + free), as `df`), and `disk-usage` of a missing path signalling `sysinfo-error` with the `statfs` errno.
5. **Network.** `net-io-counters` per interface (26 on this Mac, 7 with traffic) and `:pernic nil` (the sum, name NIL). Then `ping -c 5 -s 1000 127.0.0.1` runs through process-protocol, and `lo0`'s packet and byte counters go up by at least the 10 ICMP packets.
6. **Boot time.** `boot-time` as Unix seconds, as a date and as uptime, and `unix-time-to-universal-time`.
7. **Processes.** `pids` (sorted, includes pid 0 as psutil does), `current-pid`, `pid-exists-p`, `process-info nil` (this SBCL: name, exe, status, uid, user, threads, create time, RSS / VMS, CPU times), `process-cmdline nil`, `process-cpu-percent`, the chain of ancestors up to launchd by following `ppid`, `process-info 1` (another user's process: the fields the OS refuses are NIL), and `process-iterate` over every pid with a count by status and the largest RSS.
8. **A child, from launch to gone.** `(proc:launch '("sleep" "30"))`: its pid shows up in `pids` and in `process-iterate` with ppid = this SBCL, name `sleep`, argv `("sleep" "30")` and 0% CPU. After `proc:kill` and `proc:wait` (exit 143) the pid is gone: `process-info` and `process-cmdline` signal `no-such-process`. SBCL reaps its own children, so the zombie is a grandchild: `sh -c "sleep 0.2 & exec sleep 30"` leaves a zombie `sleep` whose parent never waits. It reads status `:zombie` with exe, memory and CPU NIL, `pid-exists-p` is T, and `process-cmdline` signals `zombie-process`. Killing its parent lets launchd reap it.
9. **Conditions and restarts.** `no-such-process` (pid 4000000), `access-denied` (`process-cmdline 1`), `unsupported-metric` (`cpu-frequency`) and `sysinfo-error` (`*sysinfo-backend*` bound to NIL), each with its class, report, pid or metric, and the restarts visible at the signal point: `use-value` first (sysinfo-protocol 0.1.3, #4). Then a `handler-bind` invokes `use-value` on each and the call returns that value. `process-iterate` signals `skipping-process` (not an error) before a skip: a backend subclass refuses pids 0 and 1 (as Linux `hidepid=2` would), the handler sends pid 0 to `continue` and gives pid 1 a stand-in record through `use-value`; the same walk with no handler skips both silently. Last, `check-type`'s `store-value` in `pid-exists-p`: `(pid-exists-p -5)` with `store-value` of our pid returns T.
10. **Side by side with psutil.** `python/xcheck.py` runs psutil 7.2.2 just before and just after our reads. 78 rows: equal for fixed facts (CPU counts, boot time, totals, partitions, names, exe, uid, user, nice, argv, NIL for the fields macOS refuses on pid 1), between the two psutil samples for moving counters (CPU times, swap in/out, every network counter, our CPU time), and within a tolerance for levels (memory, disk used, load, pid count, RSS). Our thread count is psutil's minus 2: psutil reads us while process-backend-uiop's two pipe-drain threads are alive. All 78 rows agree; `status()` matches for this process, its parent and launchd (sleeping), and the share of sleeping processes is within a point of psutil's.
11. **The protocol's own checkers.** `run-sysinfo-suite`: 13 passed, 1 skipped (`cpu-frequency`). `run-psutil-parity`: 15 passed; since sysinfo-protocol 0.1.3 it compares status for pid 1 and a sleeping child it starts (the check that would have caught sysinfo-backend-darwin#1).

## Issues found

Fixed since the first run (sysinfo-protocol 0.1.3, sysinfo-backend-darwin 0.1.1):

- **egao1980/sysinfo-backend-darwin#1** (fixed in 0.1.1). `process-info` reported `:running` for every process: `kinfo_proc` `p_stat` is SRUN for sleeping processes too. The backend now derives status from flags as psutil does (session leader → sleeping; system, exiting → idle). Section 7's count by status and section 10's `status()` rows now match psutil.
- **egao1980/sysinfo-protocol#4** (fixed in 0.1.3). No restarts around any sysinfo condition. Section 9 now invokes `use-value` and the `skipping-process` restarts.
- **egao1980/sysinfo-protocol#6** (fixed in 0.1.3). A compiled `__pycache__/*.pyc` was committed under `parity/`.

Still open:

- **egao1980/sysinfo-protocol#5.** Not in 0.1.3: `disk_io_counters`, `net_if_addrs` / `net_if_stats`, `net_connections`, `users`, sensors and battery, per-process open files / connections / I/O counters. The demo says so where each would go.

No step was worked around: the differences are printed as measured.
