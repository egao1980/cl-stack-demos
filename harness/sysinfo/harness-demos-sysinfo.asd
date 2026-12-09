(defsystem "harness-demos-sysinfo"
  :version "0.1.0"
  :description "Demo of sysinfo-protocol 0.1.3 on sysinfo-backend-darwin 0.1.1 (cl-stack#591): every public call on a live Mac (CPU counts, times and percent with an interval and with :since, memory and swap, disk partitions and usage, per-interface network counters moved by a loopback ping, boot time, the process list, this process, its ancestors, pid 1, process-iterate), a child spawned through process-protocol and watched from launch to zombie to gone, CPU burned in threads moving cpu-percent and process-cpu-percent, the conditions (no-such-process, zombie-process, access-denied, unsupported-metric, sysinfo-error) with their use-value / skipping-process restarts invoked, a side-by-side table against Python psutil, and the protocol's own suite and psutil parity runner"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "sysinfo-protocol" "0.1.3")
               "sysinfo-protocol/suite"
               "sysinfo-protocol/parity"
               (:feature :darwin (:version "sysinfo-backend-darwin" "0.1.1"))
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
