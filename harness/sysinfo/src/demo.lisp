;;;; A tour of sysinfo-protocol 0.1.3 on sysinfo-backend-darwin 0.1.1, on the
;;;; Mac that runs it. Every number is read live; the self-checks compare
;;;; values with each other, with what this demo did (threads, a child, a
;;;; ping) and with Python psutil, and the summary reports the mismatches.

(in-package #:harness-demos-sysinfo)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun check (ok label &rest args)
  "Count one self-check; print it only when it fails. Returns OK."
  (incf *checks*)
  (unless ok
    (incf *mismatches*)
    (out "  !! MISMATCH ~?~%" label args))
  ok)

;;; Masking: user name, home, host name and the demo's own path never reach
;;; demo-output.txt. Each section is printed into a string, then masked.

(defvar *masks* '())

(defun replace-all (string old new)
  (if (zerop (length old))
      string
      (with-output-to-string (s)
        (loop with start = 0
              for hit = (search old string :start2 start)
              do (write-string string s :start start :end (or hit (length string)))
                 (if hit
                     (progn (write-string new s) (setf start (+ hit (length old))))
                     (loop-finish))))))

(defun compute-masks ()
  (let* ((home (string-right-trim "/" (namestring (user-homedir-pathname))))
         (demo (namestring (asdf:system-source-directory "harness-demos-sysinfo")))
         (user (or (uiop:getenv "USER") (pathname-name (pathname home))
                   (car (last (pathname-directory (user-homedir-pathname))))))
         (host (machine-instance))
         (short (subseq host 0 (or (position #\. host) (length host)))))
    (remove-if (lambda (m) (< (length (car m)) 3))
               (list (cons demo "<demo>/")
                     (cons (concatenate 'string "/private" demo) "<demo>/")
                     (cons home "~")
                     (cons user "<user>")
                     (cons host "<host>")
                     (cons short "<host>")))))

(defun mask (string)
  (reduce (lambda (s m) (replace-all s (car m) (cdr m))) *masks* :initial-value string))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defmacro section (title &body body)
  "Run BODY under a banner, print its output masked; an error ends this
section only."
  `(progn
     (write-string
      (mask (with-output-to-string (*standard-output*)
              (banner ,title)
              (handler-case (progn ,@body)
                (error (c)
                  (push ,title *failed-sections*)
                  (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c)))))))
     (finish-output)))

;;; Formatting ------------------------------------------------------------------

(defun gib (bytes)
  (if bytes (format nil "~,2f GiB" (/ bytes 1073741824d0)) "NIL"))

(defun mib (bytes)
  (if bytes (format nil "~,1f MiB" (/ bytes 1048576d0)) "NIL"))

(defun seconds-since (start)
  (/ (float (- (get-internal-real-time) start) 1d0) internal-time-units-per-second))

(defun iso-utc (unix)
  (multiple-value-bind (s mi h d mo y)
      (decode-universal-time (si:unix-time-to-universal-time unix) 0)
    (format nil "~d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d UTC" y mo d h mi s)))

(defun duration (seconds)
  (multiple-value-bind (d rest) (floor (round seconds) 86400)
    (multiple-value-bind (h rest) (floor rest 3600)
      (format nil "~dd ~dh ~dm" d h (floor rest 60)))))

(defmacro report-condition ((&rest types) &body body)
  "Run BODY; on one of TYPES print the condition's class, report, pid and the
restarts visible at the signal point, then return the condition."
  `(block report
     (handler-bind
         ((,(if (cdr types) `(or ,@types) (car types))
            (lambda (c)
              (out "  -> ~s~%     report:   ~a~%" (type-of c) c)
              (when (typep c 'si:process-lookup-error)
                (out "     pid:      ~a~%" (si:process-error-pid c)))
              (when (typep c 'si:unsupported-metric)
                (out "     metric:   ~s~%" (si:unsupported-metric-metric c)))
              (out "     restarts at the signal point: ~:[none~;~:*~{~(~a~)~^, ~}~]~%"
                   (remove nil (mapcar #'restart-name (compute-restarts c))))
              (return-from report c))))
       (let ((v (progn ,@body)))
         (out "  -> returned ~s (no condition)~%" v)
         nil))))

;;; psutil through uv ---------------------------------------------------------------

(defun script () (asdf:system-relative-pathname "harness-demos-sysinfo" "python/xcheck.py"))

(defun uv-available-p ()
  (handler-case (zerop (proc:run '("uv" "--version") :output nil :error-output nil :timeout 60))
    (error () nil)))

(defun psutil (mode &rest args)
  "Run python/xcheck.py MODE ARGS under uv → the plist it prints."
  (multiple-value-bind (code stdout stderr)
      (proc:run (list* "uv" "run" "--no-project" "--with" "psutil" "python" "-I"
                       (namestring (script)) mode (mapcar #'princ-to-string args))
                :output :string :error-output :string :timeout 180)
    (unless (zerop code)
      (error "uv run xcheck.py ~a failed (~a): ~a" mode code stderr))
    (let ((*read-eval* nil) (*package* (find-package :cl-user)))
      (read-from-string stdout))))

(defun pget (plist &rest path)
  (reduce (lambda (p k) (and (listp p) (getf p k))) path :initial-value plist))

;;; Header ---------------------------------------------------------------------------

(defun version-of (system)
  (or (ignore-errors (asdf:component-version (asdf:find-system system))) "?"))

(defun header ()
  (section "0. Versions and what this backend supports"
    (out "sysinfo-protocol ~a, sysinfo-backend-darwin ~a, process-protocol ~a (process-backend-uiop ~a), ~a ~a on ~a~%"
         (version-of "sysinfo-protocol") (version-of "sysinfo-backend-darwin")
         (version-of "process-protocol") (version-of "process-backend-uiop")
         (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (out "*sysinfo-backend* = ~a (set by loading the backend)~%~%"
         (type-of si:*sysinfo-backend*))
    (out "supports-p over sysinfo-protocol:+metrics+:~%")
    (dolist (m si:+metrics+)
      (out "  ~22a ~:[no~;yes~]~%" m (si:supports-p m)))
    (out "~%Not in the 0.1.3 protocol at all (egao1980/sysinfo-protocol#5); supports-p says NIL~%~
          for any keyword it does not know:~%")
    (dolist (m '(:disk-io-counters :net-if-addrs :net-connections :users
                 :sensors-temperatures :sensors-battery :open-files))
      (out "  ~22a ~:[no~;yes~]~%" m (si:supports-p m))
      (check (not (si:supports-p m)) "~s should be unknown" m))))

;;; 1. CPU -----------------------------------------------------------------------

(defun print-cpu-times (label times)
  (out "  ~12a user ~12,2f  system ~12,2f  idle ~12,2f  nice ~8,2f~%"
       label (si:cpu-times-user times) (si:cpu-times-system times)
       (si:cpu-times-idle times) (or (si:cpu-times-nice times) 0d0)))

(defun demo-cpu ()
  (section "1. CPU counts, times, frequency, load"
    (let ((logical (si:cpu-count)) (physical (si:cpu-count :logical nil)))
      (out "(cpu-count)              -> ~a logical CPUs~%" logical)
      (out "(cpu-count :logical nil) -> ~a physical cores~%" physical)
      (check (<= physical logical) "physical <= logical"))
    (let ((times (si:cpu-times)))
      (out "~%(cpu-times), seconds since boot, all CPUs together:~%")
      (print-cpu-times "total" times)
      (out "  iowait/irq/softirq/steal/guest: ~s (macOS does not report them)~%"
           (list (si:cpu-times-iowait times) (si:cpu-times-irq times)
                 (si:cpu-times-softirq times) (si:cpu-times-steal times)
                 (si:cpu-times-guest times)))
      (out "  cpu-times-total ~,2f s, cpu-times-busy ~,2f s -> ~,1f% busy since boot~%"
           (si:cpu-times-total times) (si:cpu-times-busy times)
           (* 100 (/ (si:cpu-times-busy times) (si:cpu-times-total times))))
      (let ((per (si:per-cpu-times)))
        (out "~%(per-cpu-times) -> ~a records:~%" (length per))
        (loop for c in per for i from 0 do (print-cpu-times (format nil "cpu~a" i) c))
        (check (= (length per) (si:cpu-count)) "one per-cpu record per logical CPU")
        ;; The per-CPU ticks add up to the host total (read a moment apart).
        (let ((sum (reduce #'+ per :key #'si:cpu-times-user)))
          (out "  sum of per-CPU user = ~,2f s, host user = ~,2f s~%"
               sum (si:cpu-times-user times))
          (check (< (abs (- sum (si:cpu-times-user times))) 5) "per-cpu user sums to host user"))))
    (out "~%(cpu-frequency):~%")
    (report-condition (si:unsupported-metric) (si:cpu-frequency))
    (multiple-value-bind (one five fifteen) (si:load-average)
      (out "~%(load-average) -> ~,2f ~,2f ~,2f (1, 5, 15 min)~%" one five fifteen))))

;;; 2. CPU percent, with real load ----------------------------------------------------

(defvar *burn* nil)

(defun burn ()
  (let ((x 0))
    (declare (fixnum x))
    (loop while *burn* do (setf x (logand (1+ x) #xffffff)))
    x))

(defun start-burners (n)
  (setf *burn* t)
  (loop repeat n collect (bt:make-thread #'burn :name "burner")))

(defun stop-burners (threads)
  (setf *burn* nil)
  (mapc #'bt:join-thread threads))

(defun demo-cpu-percent ()
  (section "2. cpu-percent and process-cpu-percent, idle and with CPU burned in threads"
    (let ((me (si:current-pid)) (ncpu (si:cpu-count)))
      (multiple-value-bind (pct sample) (si:cpu-percent :interval 0.5)
        (out "(cpu-percent :interval 0.5) -> ~,1f%  (and a sample)~%" pct)
        (sleep 0.5)
        (let ((start (get-internal-real-time)))
          (multiple-value-bind (pct2 sample2) (si:cpu-percent :since sample)
            (out "(cpu-percent :since sample) -> ~,1f% over the 0.5 s since, returned in ~,3f s (no sleep)~%"
                 pct2 (seconds-since start))
            (check (< (seconds-since start) 0.05) ":since does not sleep")
            (check (si:cpu-times-p sample2) "second value is a fresh sample"))))
      (let ((per (si:cpu-percent :interval 0.5 :percpu t)))
        (out "(cpu-percent :interval 0.5 :percpu t) -> ~{~,1f~^ ~}~%" per)
        (check (= (length per) ncpu) "percpu list has one entry per CPU"))
      (let ((idle-sys (si:cpu-percent :interval 1.0))
            (idle-me (si:process-cpu-percent me :interval 1.0)))
        (out "~%Idle:   system ~5,1f%   this process ~5,1f% (of one CPU)~%" idle-sys idle-me)
        (let* ((n 4)
               (threads (start-burners n)))
          (unwind-protect
               (progn
                 (sleep 0.3)
                 (let* ((busy-sys (si:cpu-percent :interval 1.0))
                        (busy-me (si:process-cpu-percent me :interval 1.0))
                        (busy-per (si:cpu-percent :interval 1.0 :percpu t))
                        (py (and (uv-available-p) (psutil "cpu" me 1.0))))
                   (out "~a threads spinning in this SBCL:~%" n)
                   (out "Busy:   system ~5,1f%   this process ~5,1f%   (expect about +~a% and ~a%)~%"
                        busy-sys busy-me (round (* 100 n) ncpu) (* 100 n))
                   (out "        per CPU ~{~,1f~^ ~}~%" busy-per)
                   (when py
                     (out "psutil, same moment (cpu_percent(interval=1.0), Process.cpu_percent):~%~
                           Busy:   system ~5,1f%   this process ~5,1f%~%"
                          (getf py :system) (getf py :process)))
                   (check (> busy-sys (+ idle-sys (* 0.6 (/ (* 100 n) ncpu))))
                          "system percent rises with ~a burners (~a -> ~a)" n idle-sys busy-sys)
                   (check (< (abs (- busy-me (* 100 n))) 60)
                          "process-cpu-percent near ~a (got ~a)" (* 100 n) busy-me)
                   (check (>= (count-if (lambda (p) (> p 80)) busy-per) (1- n))
                          "at least ~a CPUs above 80%" (1- n))
                   (when py
                     (check (< (abs (- busy-me (getf py :process))) 60)
                            "psutil agrees on this process (~a vs ~a)" busy-me (getf py :process)))))
            (stop-burners threads)))
        (let ((after-sys (si:cpu-percent :interval 1.0))
              (after-me (si:process-cpu-percent me :interval 1.0)))
          (out "Stopped: system ~5,1f%   this process ~5,1f%~%" after-sys after-me)
          (check (< after-me 50) "process-cpu-percent falls back (got ~a)" after-me))))))

;;; 3. Memory -----------------------------------------------------------------------

(defun demo-memory ()
  (section "3. virtual-memory and swap-memory"
    (let ((vm (si:virtual-memory)))
      (out "(virtual-memory):~%")
      (loop for (label fn) in `(("total" ,#'si:virtual-memory-total)
                                ("available" ,#'si:virtual-memory-available)
                                ("used" ,#'si:virtual-memory-used)
                                ("free" ,#'si:virtual-memory-free)
                                ("active" ,#'si:virtual-memory-active)
                                ("inactive" ,#'si:virtual-memory-inactive)
                                ("wired" ,#'si:virtual-memory-wired)
                                ("buffers" ,#'si:virtual-memory-buffers)
                                ("cached" ,#'si:virtual-memory-cached)
                                ("shared" ,#'si:virtual-memory-shared)
                                ("slab" ,#'si:virtual-memory-slab))
            do (out "  ~10a ~12a~%" label (gib (funcall fn vm))))
      (out "  percent    ~,1f%~%" (si:virtual-memory-percent vm))
      (let ((expect (si:usage-percent (- (si:virtual-memory-total vm) (si:virtual-memory-available vm))
                                      (si:virtual-memory-total vm))))
        (out "  (usage-percent (- total available) total) -> ~,1f%~%" expect)
        (check (= expect (si:virtual-memory-percent vm)) "percent = (total - available) / total"))
      (check (<= (si:virtual-memory-used vm) (si:virtual-memory-total vm)) "used <= total"))
    (let ((sw (si:swap-memory)))
      (out "~%(swap-memory):~%  total ~a  used ~a  free ~a  percent ~,1f%~%  swapped in since boot ~a, out ~a~%"
           (gib (si:swap-memory-total sw)) (gib (si:swap-memory-used sw)) (gib (si:swap-memory-free sw))
           (si:swap-memory-percent sw) (gib (si:swap-memory-sin sw)) (gib (si:swap-memory-sout sw)))
      (check (= (si:swap-memory-total sw) (+ (si:swap-memory-used sw) (si:swap-memory-free sw)))
             "swap used + free = total"))))

;;; 4. Disks ----------------------------------------------------------------------------

(defun demo-disks ()
  (section "4. disk-partitions and disk-usage"
    (let ((parts (si:disk-partitions)) (all (si:disk-partitions :all t)))
      (out "(disk-partitions) -> ~a physical, (disk-partitions :all t) -> ~a mounts~%"
           (length parts) (length all))
      (out "  ~20a ~28a ~6a ~a~%" "device" "mountpoint" "fstype" "options")
      (dolist (p parts)
        (out "  ~20a ~28a ~6a ~{~a~^,~}~%" (si:disk-partition-device p) (si:disk-partition-mountpoint p)
             (si:disk-partition-fstype p) (si:disk-partition-options p)))
      (out "  only in :all t: ~{~a~^, ~}~%"
           (mapcar #'si:disk-partition-mountpoint
                   (set-difference all parts :key #'si:disk-partition-mountpoint :test #'string=)))
      (check (subsetp parts all :key #'si:disk-partition-mountpoint :test #'string=)
             "physical partitions are a subset of :all t"))
    (out "~%  ~20a ~12a ~12a ~12a ~a~%" "(disk-usage path)" "total" "used" "free" "percent")
    (dolist (path (list "/" (user-homedir-pathname) "/System/Volumes/Data"))
      (let ((u (si:disk-usage path)))
        (out "  ~20a ~12a ~12a ~12a ~,1f%~%" (mask (namestring path)) (gib (si:disk-usage-total u))
             (gib (si:disk-usage-used u)) (gib (si:disk-usage-free u)) (si:disk-usage-percent u))
        (check (= (si:disk-usage-percent u)
                  (si:usage-percent (si:disk-usage-used u)
                                    (+ (si:disk-usage-used u) (si:disk-usage-free u))))
               "disk percent = used / (used + free)")))
    (out "~%(disk-usage \"/no/such/dir\"):~%")
    (report-condition (si:sysinfo-error) (si:disk-usage "/no/such/dir"))
    (out "~%Disk I/O counters (psutil disk_io_counters) are not in the 0.1.3 protocol~%(egao1980/sysinfo-protocol#5).~%")))

;;; 5. Network ---------------------------------------------------------------------------

(defun lo0 () (find "lo0" (si:net-io-counters) :key #'si:net-io-counters-name :test #'string=))

(defun demo-network ()
  (section "5. net-io-counters, moved by a loopback ping"
    (let* ((nics (si:net-io-counters)) (total (si:net-io-counters :pernic nil)))
      (out "(net-io-counters) -> ~a interfaces; the ones with traffic:~%" (length nics))
      (out "  ~10a ~14@a ~14@a ~12@a ~12@a ~6@a ~6@a ~8@a~%"
           "name" "bytes-sent" "bytes-recv" "pkts-sent" "pkts-recv" "errin" "errout" "dropin")
      (dolist (n (remove-if (lambda (n) (zerop (+ (si:net-io-counters-bytes-sent n) (si:net-io-counters-bytes-recv n)))) nics))
        (out "  ~10a ~14:d ~14:d ~12:d ~12:d ~6d ~6d ~8d~%" (si:net-io-counters-name n)
             (si:net-io-counters-bytes-sent n) (si:net-io-counters-bytes-recv n)
             (si:net-io-counters-packets-sent n) (si:net-io-counters-packets-recv n)
             (si:net-io-counters-errin n) (si:net-io-counters-errout n) (si:net-io-counters-dropin n)))
      (out "(net-io-counters :pernic nil) -> name ~s, bytes sent ~:d, recv ~:d~%"
           (si:net-io-counters-name total) (si:net-io-counters-bytes-sent total)
           (si:net-io-counters-bytes-recv total))
      (check (= (si:net-io-counters-bytes-sent total)
                (reduce #'+ nics :key #'si:net-io-counters-bytes-sent))
             ":pernic nil is the sum"))
    (let ((before (lo0)))
      (out "~%ping -c 5 -i 0.2 -s 1000 127.0.0.1 through process-protocol:~%")
      (multiple-value-bind (code stdout)
          (proc:run '("ping" "-c" "5" "-i" "0.2" "-s" "1000" "127.0.0.1")
                    :output :string :error-output nil :timeout 30)
        (out "  exit ~a, ~a~%" code
             (string-trim '(#\Space #\Newline)
                          (or (find-if (lambda (l) (search "packets transmitted" l))
                                       (uiop:split-string stdout :separator '(#\Newline)))
                              ""))))
      (let* ((after (lo0))
             (dp (- (si:net-io-counters-packets-sent after) (si:net-io-counters-packets-sent before)))
             (db (- (si:net-io-counters-bytes-sent after) (si:net-io-counters-bytes-sent before))))
        (out "  lo0 packets-sent +~:d, bytes-sent +~:d (5 requests + 5 replies of ~:d ICMP bytes each)~%"
             dp db (+ 1000 8))
        (check (>= dp 10) "lo0 saw at least the 10 ping packets (+~a)" dp)
        (check (>= db (* 10 1008)) "lo0 saw at least the ping bytes (+~a)" db)))
    (out "~%Interface addresses / stats (net_if_addrs, net_if_stats) and sockets (net_connections)~%~
          are not in the 0.1.3 protocol (egao1980/sysinfo-protocol#5).~%")))

;;; 6. Boot time, users, sensors ------------------------------------------------------------

(defun demo-boot ()
  (section "6. boot-time; users and sensors"
    (let* ((boot (si:boot-time))
           (now-unix (- (get-universal-time) 2208988800)))
      (out "(boot-time) -> ~,1f (Unix seconds) = ~a, up ~a~%" boot (iso-utc boot)
           (duration (- now-unix boot)))
      (out "(unix-time-to-universal-time boot) -> ~a~%" (si:unix-time-to-universal-time boot))
      (check (< 0 (- now-unix boot) (* 365 86400)) "booted within the last year"))
    (out "~%users(), sensors_temperatures(), sensors_fans(), sensors_battery(): not in the 0.1.3~%~
          protocol (egao1980/sysinfo-protocol#5).~%")))

;;; 7. Processes ---------------------------------------------------------------------------

(defun print-info (info &optional (indent "  "))
  (loop for (label fn) in `(("pid" ,#'si:process-info-pid) ("ppid" ,#'si:process-info-ppid)
                            ("name" ,#'si:process-info-name) ("exe" ,#'si:process-info-exe)
                            ("status" ,#'si:process-info-status) ("uid" ,#'si:process-info-uid)
                            ("username" ,#'si:process-info-username)
                            ("num-threads" ,#'si:process-info-num-threads)
                            ("nice" ,#'si:process-info-nice))
        do (out "~a~12a ~s~%" indent label (funcall fn info)))
  (let ((ct (si:process-info-create-time info)))
    (out "~a~12a ~:[NIL~;~:*~,3f = ~a~]~%" indent "create-time" ct (and ct (iso-utc ct))))
  (out "~a~12a ~a / ~a~%" indent "rss / vms" (mib (si:process-info-rss info)) (gib (si:process-info-vms info)))
  (out "~a~12a ~:[NIL~;~:*~,3f s~] / ~:[NIL~;~:*~,3f s~]~%" indent "cpu u / s"
       (si:process-info-cpu-user info) (si:process-info-cpu-system info)))

(defun wait-for (predicate &key (timeout 5))
  (loop with start = (get-internal-real-time)
        for v = (funcall predicate)
        until (or v (> (seconds-since start) timeout))
        do (sleep 0.02)
        finally (return v)))

(defun demo-processes ()
  (section "7. Processes: the list, this process, its ancestors, pid 1, process-iterate"
    (let* ((pids (si:pids)) (me (si:current-pid)))
      (out "(pids) -> ~a pids, first ~{~a~^ ~}, last ~a~%" (length pids)
           (subseq pids 0 (min 6 (length pids))) (car (last pids)))
      (check (equal pids (sort (copy-list pids) #'<)) "pids are sorted")
      (out "(current-pid) -> ~a, in (pids): ~:[no~;yes~]~%" me (member me pids))
      (check (member me pids) "own pid listed")
      (out "(pid-exists-p ~a) -> ~s, (pid-exists-p 1) -> ~s, (pid-exists-p 4000000) -> ~s~%"
           me (si:pid-exists-p me) (si:pid-exists-p 1) (si:pid-exists-p 4000000))
      (out "~%(process-info nil), this SBCL:~%")
      (let ((info (si:process-info nil)))
        (print-info info)
        (check (= (si:process-info-pid info) me) "process-info nil is this process")
        (check (eq (si:process-info-status info) :running) "this process is running")
        (let ((argv (si:process-cmdline nil)))
          (out "(process-cmdline nil) -> ~a strings:~%~{  ~s~%~}" (length argv)
               (mapcar (lambda (a) (if (> (length a) 70) (format nil "~a... (~:d chars)" (subseq a 0 60) (length a)) a)) argv))
          (check (search "sbcl" (first argv)) "argv[0] is sbcl"))
        (out "(process-cpu-percent ~a :interval 0.5) -> ~,1f%~%" me
             (si:process-cpu-percent me :interval 0.5))
        (out "~%Ancestors, following ppid:~%")
        (loop for pid = (si:process-info-ppid info) then (si:process-info-ppid p)
              for p = (si:process-info pid)
              do (out "  ~6d ~16a ~10a ~a~%" pid (si:process-info-name p) (si:process-info-status p)
                      (or (si:process-info-username p) "NIL"))
              until (<= (si:process-info-pid p) 1)))
      (out "~%(process-info 1), launchd, another user's process; the fields the OS refuses are NIL:~%")
      (print-info (si:process-info 1))
      (check (null (si:process-info-rss (si:process-info 1))) "pid 1 rss refused (not root)")
      (let ((n 0) (statuses '()) (mine 0) (top '()) (my-uid (si:process-info-uid (si:process-info nil))))
        (si:process-iterate
         (lambda (p)
           (incf n)
           (let ((cell (assoc (si:process-info-status p) statuses)))
             (if cell (incf (cdr cell)) (push (cons (si:process-info-status p) 1) statuses)))
           (when (eql (si:process-info-uid p) my-uid) (incf mine))
           (when (si:process-info-rss p) (push p top))))
        (out "~%(process-iterate fn) -> called ~a times (~a pids listed; the ones that exited~%~
              meanwhile or refused every field are skipped); ~a are this user's.~%  by status: ~{~a~^, ~}~%"
             n (length (si:pids)) mine
             (mapcar (lambda (c) (format nil "~(~a~) ~a" (car c) (cdr c))) (sort statuses #'> :key #'cdr)))
        (when (equal (mapcar #'car statuses) '(:running))
          (out "  (every pid reads :running, where psutil reports about half as sleeping:~%   egao1980/sysinfo-backend-darwin#1)~%"))
        (out "  largest RSS among readable processes:~%")
        (loop for p in (subseq (sort top #'> :key #'si:process-info-rss) 0 (min 5 (length top)))
              do (out "    ~6d ~20a ~a~%" (si:process-info-pid p) (si:process-info-name p)
                      (mib (si:process-info-rss p))))))))

;;; 8. A child through process-protocol -------------------------------------------------

(defun demo-child ()
  (section "8. A child spawned through process-protocol, watched until it is gone"
    (let* ((me (si:current-pid))
           (h (proc:launch '("sleep" "30")))
           (cpid (proc:pid h)))
      (out "(proc:launch '(\"sleep\" \"30\")) -> pid ~a~%" cpid)
      (unwind-protect
           (progn
             (let ((listed (wait-for (lambda () (member cpid (si:pids))))))
               (out "in (pids): ~:[no~;yes~]~%" listed)
               (check listed "child listed in pids"))
             (let ((info (si:process-info cpid)))
               (print-info info)
               (check (eql (si:process-info-ppid info) me) "child's ppid is this SBCL")
               (check (equal (si:process-info-name info) "sleep") "child's name is sleep"))
             (out "(process-cmdline ~a) -> ~s~%" cpid (si:process-cmdline cpid))
             (check (equal (si:process-cmdline cpid) '("sleep" "30")) "child argv")
             (let ((kids '()))
               (si:process-iterate (lambda (p) (when (eql (si:process-info-ppid p) me) (push p kids))))
               (out "process-iterate, children of ~a: ~{~a~^, ~}~%" me
                    (mapcar (lambda (p) (format nil "~a ~a" (si:process-info-pid p) (si:process-info-name p))) kids))
               (check (find cpid kids :key #'si:process-info-pid) "child found by process-iterate"))
             (out "child CPU while sleeping: (process-cpu-percent ~a :interval 0.3) -> ~,1f%~%"
                  cpid (si:process-cpu-percent cpid :interval 0.3))
             (out "~%(proc:kill h) sends SIGTERM; then (proc:wait h) -> ~s~%"
                  (progn (proc:kill h) (proc:wait h :timeout 10)))
             (out "  (pid-exists-p ~a) -> ~s~%  (process-info ~a):~%" cpid (si:pid-exists-p cpid) cpid)
             (let ((c (report-condition (si:process-lookup-error) (si:process-info cpid))))
               (check (and c (not (typep c 'si:zombie-process)) (typep c 'si:no-such-process))
                      "process-info of a reaped pid signals no-such-process"))
             (out "  (process-cmdline ~a):~%" cpid)
             (report-condition (si:process-lookup-error) (si:process-cmdline cpid)))
        (when (proc:alive-p h) (proc:kill h :force t) (proc:wait h))))
    (demo-zombie)
    (out "~%Per-process open files, connections and I/O counters are not in the 0.1.3 protocol~%~
          (egao1980/sysinfo-protocol#5).~%")))

(defun demo-zombie ()
  "SBCL reaps its own children, so the zombie is a grandchild: sh starts
`sleep 0.2` in the background, then execs `sleep 30`, which never waits."
  (out "~%A zombie: (proc:launch '(\"sh\" \"-c\" \"sleep 0.2 & exec sleep 30\")).~%~
        The background sleep exits after 0.2 s; its parent is now `sleep 30`, which never~%~
        calls wait, so it stays a zombie.~%")
  (let* ((h (proc:launch '("sh" "-c" "sleep 0.2 & exec sleep 30")))
         (parent (proc:pid h)))
    (unwind-protect
         (let ((zpid (wait-for
                      (lambda ()
                        (let ((found nil))
                          (si:process-iterate
                           (lambda (p) (when (and (eql (si:process-info-ppid p) parent)
                                                  (eq (si:process-info-status p) :zombie))
                                         (setf found (si:process-info-pid p)))))
                          found)))))
           (check zpid "found a zombie child of ~a" parent)
           (when zpid
             (out "  zombie pid ~a, child of ~a:~%" zpid parent)
             (print-info (si:process-info zpid) "    ")
             (out "  (pid-exists-p ~a) -> ~s~%" zpid (si:pid-exists-p zpid))
             (check (si:pid-exists-p zpid) "a zombie exists")
             (out "  (process-cmdline ~a):~%" zpid)
             (let ((c (report-condition (si:process-lookup-error) (si:process-cmdline zpid))))
               (check (typep c 'si:zombie-process) "cmdline of a zombie signals zombie-process (got ~s)"
                      (type-of c)))
             (proc:kill h)
             (proc:wait h :timeout 10)
             (out "  killed its parent: launchd adopts and reaps it; (pid-exists-p ~a) -> ~s~%"
                  zpid (progn (wait-for (lambda () (not (si:pid-exists-p zpid))) :timeout 3)
                              (si:pid-exists-p zpid)))))
      (when (proc:alive-p h) (proc:kill h :force t) (proc:wait h)))))

;;; A darwin backend that refuses pids 0 and 1, as Linux hidepid=2 refuses other
;;; users' pids, so process-iterate has something to skip.
(defclass refusing-backend (sysinfo-backend-darwin:darwin-sysinfo-backend) ())

(defmethod si:backend-process-info :around ((b refusing-backend) pid)
  (if (member pid '(0 1))
      (error 'si:access-denied :pid pid :message "refused by the demo backend")
      (call-next-method)))

;;; 9. Conditions and restarts --------------------------------------------------------------

(defun demo-conditions ()
  (section "9. Conditions and restarts"
    (out "Hierarchy: sysinfo-error > unsupported-metric | process-lookup-error > no-such-process~%~
          > zombie-process, process-lookup-error > access-denied.~%")
    (out "~%(process-info 4000000), a pid that does not exist:~%")
    (report-condition (si:process-lookup-error) (si:process-info 4000000))
    (out "~%(process-cmdline 1), launchd's argv, not ours to read:~%")
    (let ((c (report-condition (si:process-lookup-error) (si:process-cmdline 1))))
      (check (typep c 'si:access-denied) "cmdline of pid 1 signals access-denied"))
    (out "~%(cpu-frequency) on Apple silicon:~%")
    (report-condition (si:sysinfo-error) (si:cpu-frequency))
    (out "~%(cpu-count) with *sysinfo-backend* bound to NIL:~%")
    (report-condition (si:sysinfo-error) (let ((si:*sysinfo-backend* nil)) (si:cpu-count)))
    (out "~%Each public call offers USE-VALUE (sysinfo-protocol 0.1.3, #4). handler-bind invokes it,~%~
          the call returns the value and nothing unwinds:~%")
    (flet ((use (label value thunk &rest types)
             (let ((v (handler-bind ((si:sysinfo-error
                                       (lambda (c)
                                         (when (some (lambda (ty) (typep c ty)) types)
                                           (use-value value c)))))
                        (multiple-value-list (funcall thunk)))))
               (out "  ~38a -> ~s~%" label (if (cdr v) v (car v)))
               v)))
      (check (equal '(:gone) (use "(process-info 4000000), use-value :gone" :gone
                                  (lambda () (si:process-info 4000000)) 'si:no-such-process))
             "use-value on no-such-process")
      (check (equal '(("?")) (use "(process-cmdline 1), use-value (\"?\")" '("?")
                                  (lambda () (si:process-cmdline 1)) 'si:access-denied))
             "use-value on access-denied")
      (check (equal '(nil) (use "(cpu-frequency), use-value nil" nil
                                #'si:cpu-frequency 'si:unsupported-metric))
             "use-value on unsupported-metric")
      (check (equal '(0) (use "(cpu-count), no backend, use-value 0" 0
                              (lambda () (let ((si:*sysinfo-backend* nil)) (si:cpu-count)))
                              'si:sysinfo-error))
             "use-value with no backend"))
    (out "~%process-iterate signals SKIPPING-PROCESS (a plain condition, not an error) before it~%~
          skips a pid; unhandled, the pid is skipped as before. On macOS kinfo_proc answers for~%~
          every pid, so a refusal is rare; a backend subclass here refuses pids 0 and 1 the way~%~
          Linux hidepid=2 would (access-denied). A handler sees each skip: pid 0 gets CONTINUE,~%~
          pid 1 gets USE-VALUE with a stand-in record:~%")
    (let ((b (make-instance 'refusing-backend)) (seen '()) (visited '()))
      (handler-bind ((si:skipping-process
                       (lambda (c)
                         (let ((pid (si:process-error-pid c)))
                           (push (list pid (type-of (si:skipping-process-cause c))) seen)
                           (if (= pid 1)
                               (use-value (si:make-process-info :pid 1 :name "<refused>") c)
                               (continue c))))))
        (si:process-iterate (lambda (p) (push p visited)) :backend b))
      (setf seen (reverse seen))
      (dolist (x seen) (out "  skipping-process: pid ~a, cause ~(~a~)~%" (first x) (second x)))
      (let ((p1 (find 1 visited :key #'si:process-info-pid)))
        (out "  function got ~a records; pid 0 ~:[absent~;present~], pid 1 -> name ~s~%"
             (length visited) (find 0 visited :key #'si:process-info-pid)
             (and p1 (si:process-info-name p1)))
        (check (equal '(0 1) (mapcar #'first seen)) "skipping-process for pids 0 and 1")
        (check (and p1 (equal "<refused>" (si:process-info-name p1))) "use-value stand-in reached the function")
        (check (not (find 0 visited :key #'si:process-info-pid)) "continue skipped pid 0"))
      (let ((n 0))
        (si:process-iterate (lambda (p) (declare (ignore p)) (incf n)) :backend b)
        (out "  same walk with no handler: ~a records (pids 0 and 1 skipped silently)~%" n)
        (check (= n (- (length visited) 1)) "unhandled walk skips both")))
    (out "~%The one restart on offer is check-type's STORE-VALUE in pid-exists-p.~%~
          (pid-exists-p -5) under handler-bind that invokes store-value with this pid:~%")
    (let ((seen nil))
      (let ((v (handler-bind ((type-error
                                (lambda (c)
                                  (setf seen (list (type-error-datum c) (type-error-expected-type c)
                                                   (mapcar #'restart-name (compute-restarts c))))
                                  (store-value (si:current-pid) c))))
                 (si:pid-exists-p -5))))
        (out "  type-error: datum ~s, expected ~s~%  restarts: ~(~{~a~^, ~}~)~%  invoked store-value ~a -> ~s~%"
             (first seen) (second seen) (remove nil (third seen)) (si:current-pid) v)
        (check (eq v t) "store-value own pid -> T")))))

;;; 10. Side by side with psutil -------------------------------------------------------------

(defvar *rows* '())

(defun row (field ours theirs ok &optional (note ""))
  (check ok "psutil row ~a: ours ~s, psutil ~s" field ours theirs)
  (push (list field ours theirs (if ok "ok" "DIFF") note) *rows*))

(defun fmt (v)
  (mask (fmt-1 v)))

(defun fmt-1 (v)
  (typecase v
    (double-float (format nil "~,2f" v))
    (integer (format nil "~:d" v))
    (null "NIL")
    (list (format nil "~{~a~^ ~}" v))
    (t (princ-to-string v))))

(defun exact (field ours theirs)
  (row field ours theirs (equal ours theirs) "equal"))

(defun near (field ours theirs tol &optional (note (format nil "within ~a" (fmt tol))))
  (row field ours theirs (and (numberp ours) (numberp theirs) (<= (abs (- ours theirs)) tol)) note))

(defun bracket (field before ours after &key (slack 0))
  "BEFORE <= OURS <= AFTER (moving counters): psutil sampled on both sides."
  (row field ours (format nil "~a .. ~a" (fmt before) (fmt after))
       (and (numberp ours) (<= (- before slack) ours (+ after slack)))
       (if (zerop slack) "between" (format nil "between, slack ~a" (fmt slack)))))

(defun demo-psutil ()
  (section "10. Side by side with Python psutil on the same Mac"
    (setf *rows* '())
    (if (not (uv-available-p))
      (out "uv not found: psutil side skipped.~%")
    (let* ((me (si:current-pid))
           (home (namestring (user-homedir-pathname)))
           (b (psutil "sample" me home))
           ;; ours, all between the two psutil samples
           (vm (si:virtual-memory)) (sw (si:swap-memory)) (ct (si:cpu-times))
           (du (si:disk-usage home)) (nt (si:net-io-counters :pernic nil)) (lo (lo0))
           (pids (si:pids)) (info (si:process-info nil)) (argv (si:process-cmdline nil))
           (parent (si:process-info (si:process-info-ppid info))) (p1 (si:process-info 1))
           (load1 (si:load-average)) (nics (length (si:net-io-counters)))
           (a (psutil "sample" me home))
           (gb (expt 2 30)))
      (out "psutil ~a through uv run --with psutil; psutil sampled before and after ours.~%~%"
           (getf b :version))
      (exact "cpu_count()" (si:cpu-count) (getf b :cpu-count-logical))
      (exact "cpu_count(logical=False)" (si:cpu-count :logical nil) (getf b :cpu-count-physical))
      (exact "len(cpu_times(percpu=True))" (length (si:per-cpu-times)) (getf b :per-cpu-count))
      (loop for (f k) in `((,#'si:cpu-times-user :user) (,#'si:cpu-times-system :system)
                           (,#'si:cpu-times-idle :idle) (,#'si:cpu-times-nice :nice))
            do (bracket (format nil "cpu_times().~(~a~)" k)
                        (pget b :cpu-times k) (funcall f ct) (pget a :cpu-times k) :slack 0.05d0))
      (near "getloadavg()[0]" load1 (first (getf b :load-average)) 1.5d0)
      (exact "boot_time()" (si:boot-time) (getf b :boot-time))
      (exact "virtual_memory().total" (si:virtual-memory-total vm) (pget b :virtual-memory :total))
      (loop for (f k) in `((,#'si:virtual-memory-available :available) (,#'si:virtual-memory-used :used)
                           (,#'si:virtual-memory-free :free) (,#'si:virtual-memory-active :active)
                           (,#'si:virtual-memory-inactive :inactive) (,#'si:virtual-memory-wired :wired))
            do (near (format nil "virtual_memory().~(~a~)" k) (funcall f vm)
                     (pget b :virtual-memory k) (floor gb 2) "within 0.5 GiB"))
      (near "virtual_memory().percent" (si:virtual-memory-percent vm) (pget b :virtual-memory :percent) 3d0)
      (exact "swap_memory().total" (si:swap-memory-total sw) (pget b :swap-memory :total))
      (near "swap_memory().used" (si:swap-memory-used sw) (pget b :swap-memory :used) (floor gb 2) "within 0.5 GiB")
      (bracket "swap_memory().sin" (pget b :swap-memory :sin) (si:swap-memory-sin sw) (pget a :swap-memory :sin))
      (bracket "swap_memory().sout" (pget b :swap-memory :sout) (si:swap-memory-sout sw) (pget a :swap-memory :sout))
      (exact "disk_partitions() mountpoints" (mapcar #'si:disk-partition-mountpoint (si:disk-partitions))
             (getf b :partitions))
      (exact "len(disk_partitions(all=True))" (length (si:disk-partitions :all t)) (getf b :partitions-all))
      (exact "disk_usage(~).total" (si:disk-usage-total du) (pget b :disk-usage :total))
      (near "disk_usage(~).used" (si:disk-usage-used du) (pget b :disk-usage :used) (expt 2 28) "within 256 MiB")
      (near "disk_usage(~).percent" (si:disk-usage-percent du) (pget b :disk-usage :percent) 0.2d0)
      (exact "len(net_io_counters(pernic=True))" nics (getf b :nic-count))
      (loop for (f k) in `((,#'si:net-io-counters-bytes-sent :bytes-sent)
                           (,#'si:net-io-counters-bytes-recv :bytes-recv)
                           (,#'si:net-io-counters-packets-sent :packets-sent)
                           (,#'si:net-io-counters-packets-recv :packets-recv))
            do (bracket (format nil "net_io_counters().~(~a~)" k) (pget b :net-total k) (funcall f nt)
                        (pget a :net-total k))
               (bracket (format nil "net_io_counters()['lo0'].~(~a~)" k) (pget b :lo0 k) (funcall f lo)
                        (pget a :lo0 k)))
      (loop for (f k) in `((,#'si:net-io-counters-errin :errin) (,#'si:net-io-counters-dropin :dropin)
                           (,#'si:net-io-counters-dropout :dropout))
            do (bracket (format nil "net_io_counters().~(~a~)" k) (pget b :net-total k) (funcall f nt)
                        (pget a :net-total k)))
      (near "len(pids())" (length pids) (getf b :pid-count) 15)
      (let ((ours (let ((h '())) (si:process-iterate (lambda (p) (let ((c (assoc (si:process-info-status p) h))) (if c (incf (cdr c)) (push (cons (si:process-info-status p) 1) h))))) h)))
        (flet ((share (alist key) (/ (or (cdr (assoc key alist)) 0) (max 1 (reduce #'+ alist :key #'cdr)))))
          (let ((theirs (loop for (k v) on (getf b :statuses) by #'cddr collect (cons k v))))
            (row "process_iter() share sleeping" (format nil "~,1f%" (* 100 (share ours :sleeping)))
                 (format nil "~,1f%" (* 100 (share theirs :sleeping)))
                 (< (abs (- (share ours :sleeping) (share theirs :sleeping))) 1/10)
                 "within 10 points"))))
      (flet ((proc-rows (label ours argv-ours b a)
               (let ((pre (lambda (k) (format nil "~a.~(~a~)" label k))))
                 (exact (funcall pre "ppid()") (si:process-info-ppid ours) (getf b :ppid))
                 (exact (funcall pre "name()") (si:process-info-name ours) (getf b :name))
                 (exact (funcall pre "exe()") (si:process-info-exe ours) (getf b :exe))
                 (let ((s (and (si:process-info-status ours) (string-downcase (si:process-info-status ours)))))
                   (row (funcall pre "status()") s (getf b :status) (equal s (getf b :status))
                        "equal"))
                 (exact (funcall pre "username()") (si:process-info-username ours) (getf b :username))
                 (exact (funcall pre "uids().real") (si:process-info-uid ours) (getf b :uid))
                 (near (funcall pre "create_time()") (si:process-info-create-time ours) (getf b :create-time) 0.01d0)
                 (exact (funcall pre "nice()") (si:process-info-nice ours) (getf b :nice))
                 (if (si:process-info-num-threads ours)
                     (if (string= label "Process(me)")
                         ;; psutil reads us while process-backend-uiop's two pipe-drain
                         ;; threads (stdout, stderr of uv) are alive.
                         (row (funcall pre "num_threads()") (si:process-info-num-threads ours) (getf b :num-threads)
                              (eql (+ 2 (si:process-info-num-threads ours)) (getf b :num-threads))
                              "psutil = ours + 2 drain threads")
                         (near (funcall pre "num_threads()") (si:process-info-num-threads ours) (getf b :num-threads) 1))
                     (exact (funcall pre "num_threads()") nil (getf b :num-threads)))
                 (if (si:process-info-rss ours)
                     (near (funcall pre "memory_info().rss") (si:process-info-rss ours) (getf b :rss) (expt 2 25) "within 32 MiB")
                     (exact (funcall pre "memory_info().rss") nil (getf b :rss)))
                 (if (si:process-info-vms ours)
                     (near (funcall pre "memory_info().vms") (si:process-info-vms ours) (getf b :vms) (expt 2 28) "within 256 MiB")
                     (exact (funcall pre "memory_info().vms") nil (getf b :vms)))
                 (if (si:process-info-cpu-user ours)
                     (bracket (funcall pre "cpu_times().user") (getf b :cpu-user) (si:process-info-cpu-user ours)
                              (getf a :cpu-user) :slack 0.02d0)
                     (exact (funcall pre "cpu_times().user") nil (getf b :cpu-user)))
                 (when argv-ours
                   (exact (funcall pre "cmdline()") (if (eq argv-ours :denied) nil argv-ours) (getf b :cmdline))))))
        (proc-rows "Process(me)" info argv (getf b :process) (getf a :process))
        (proc-rows "Process(ppid)" parent nil (getf b :parent) (getf a :parent))
        (proc-rows "Process(1)" p1 :denied (getf b :process-1) (getf a :process-1)))
      (let ((rows (reverse *rows*)))
        (out "~38a ~26a ~30a ~4a ~a~%" "psutil" "sysinfo-protocol" "psutil" "" "rule")
        (dolist (r rows)
          (destructuring-bind (field ours theirs ok note) r
            (out "~38a ~26a ~30a ~4a ~a~%" field
                 (let ((s (fmt ours))) (if (> (length s) 26) (concatenate 'string (subseq s 0 23) "...") s))
                 (let ((s (fmt theirs))) (if (> (length s) 30) (concatenate 'string (subseq s 0 27) "...") s))
                 ok note)))
        (out "~%~a rows, ~a differ.~%" (length rows) (count "DIFF" rows :key #'fourth :test #'string=)))))))

;;; 11. The protocol's own checkers ----------------------------------------------------------

(defun demo-bundled ()
  (section "11. The protocol's own checkers: run-sysinfo-suite and run-psutil-parity"
    (flet ((show (name failures passed skipped)
             (out "~a: ~a passed, ~a failed, ~a skipped~@[ (~{~(~a~)~^, ~})~]~%"
                  name (length passed) (length failures) (length skipped) skipped)
             (dolist (f failures) (out "  FAILED ~a~%" f))
             (check (null failures) "~a has no failures" name)))
      (multiple-value-call #'show "sysinfo-protocol/suite:run-sysinfo-suite"
        (sysinfo-protocol/suite:run-sysinfo-suite :backend si:*sysinfo-backend*))
      (if (sysinfo-protocol/parity:psutil-available-p)
          (multiple-value-call #'show "sysinfo-protocol/parity:run-psutil-parity"
            (sysinfo-protocol/parity:run-psutil-parity :backend si:*sysinfo-backend*))
          (out "psutil-available-p is NIL: parity skipped.~%")))))

;;; Entry point ----------------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '()
        *masks* (compute-masks))
  (header)
  (demo-cpu)
  (demo-cpu-percent)
  (demo-memory)
  (demo-disks)
  (demo-network)
  (demo-boot)
  (demo-processes)
  (demo-child)
  (demo-conditions)
  (demo-psutil)
  (demo-bundled)
  (format t "~&~%~78,,,'=a~%Summary: ~a checks, ~a mismatches~@[; sections stopped on an error: ~{~a~^; ~}~].~%"
          "" *checks* *mismatches* (reverse *failed-sections*))
  (finish-output)
  (values *checks* *mismatches*))
