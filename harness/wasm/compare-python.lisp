;;;; From harness/wasm, run sh cpython.sh benchmark.
(require :asdf)
(asdf:load-system "process-backend-uiop")

(asdf:load-system "wasm-backend-lisp")
(defpackage #:harness-demos-wasm/compare-python
  (:use #:cl))
(in-package #:harness-demos-wasm/compare-python)

(defun median (numbers)
  (assert (oddp (length numbers)))
  (nth (floor (length numbers) 2) (sort (copy-list numbers) #'<)))

(defun elapsed-ms (start)
  (* 1000d0 (/ (- (get-internal-real-time) start) internal-time-units-per-second)))

(defun run-once (name command env)
  ;; Time until the Python program flushes READY. Drain the short pipe
  ;; before WAIT, retaining any diagnostics in the terminal.
  (let* ((start (get-internal-real-time))
         (child (stack-process:launch command :env env :output :stream :error-output :interactive))
         (out (stack-process:process-stdout child)))
    (unwind-protect
         (let* ((ready (read-line out nil nil))
                (startup (elapsed-ms start))
                (lines (loop for line = (read-line out nil nil) while line collect line))
                (exit (stack-process:wait child))
                (total (elapsed-ms start)))
           (unless (and (eql exit 0)
                        (if (eq name :native)
                            (and ready (uiop:string-prefix-p "READY cpython " ready)
                                 (not (equal ready "READY cpython wasi")))
                            (equal ready "READY cpython wasi"))
                        (= (length lines) (if (member name '(:compiled :interpreter :compact)) 2 1)))
             (error "~A exited with ~S, output ~S ~S" name exit ready lines))
           (let ((parts (uiop:split-string (first lines) :separator '(#\Space))))
             (assert (and (= (length parts) 9) (equal (subseq parts 0 3) '("OK" "105" "15148"))))
             (let* ((ns (mapcar #'parse-integer (nthcdr 3 parts)))
                    (first (/ (car ns) 1d6))
                    (warm (/ (median (cdr ns)) 1d6)))
               (format t "~A ~,3F ~,6F ~,6F ~,3F  ~A~@[  ~A~]~%"
                       name startup first warm total (first lines) (second lines))
               (finish-output)
               (list startup first warm total))))
      (close out)
      (close (stack-process:process-stdin child))
      (when (stack-process:alive-p child)
        (stack-process:kill child)
        (stack-process:wait child)))))

(defun child-registry ()
  ;; Reuse the actual dependency directories selected by cl-repo. Its
  ;; in-process ASDF configuration does not propagate through exec.
  (let ((dirs (loop for name in (asdf:already-loaded-systems)
                    for system = (asdf:find-system name nil)
                    for file = (and system (asdf:system-source-file system))
                    when file collect (namestring (uiop:pathname-directory-pathname file)))))
    (cons "CL_SOURCE_REGISTRY"
          (write-to-string
           `(:source-registry ,@(loop for dir in (remove-duplicates dirs :test #'equal)
                                     collect (list :directory dir))
             :ignore-inherited-configuration)
           :pretty nil))))

(defun compare-routes (root)
  (let* ((native (or (uiop:getenv "NATIVE_PYTHON") "python3.15"))
         (wasmtime (or (uiop:getenv "WASMTIME") "wasmtime"))
         (source (uiop:read-file-string "route.py"))
         (flags (list "-B" "-S" "-c" source))
         (host (append (list native) flags))
         (guest (append (list wasmtime "run" "-C" "cache=n" "--dir"
                              (concatenate 'string (namestring (merge-pathnames "guest" root)) "::/")
                              "--env" "PYTHONHOME=/" "--env" "PYTHONHASHSEED=1"
                              "--env" "LANG=C.UTF-8" (namestring (merge-pathnames "python.wasm" root))) flags))
         (lisp '("sbcl" "--dynamic-space-size" "4608" "--control-stack-size" "64"
                 "--noinform" "--no-userinit" "--no-sysinit" "--script" "cpython.lisp"))
         (rows (make-hash-table))
         (order '(:native :wasmtime :interpreter :compiled :compact)))
    (format t "SBCL ~A / wasm-backend-lisp ~A~%" (lisp-implementation-version)
            (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
    (dolist (cmd (list (list native "-V") (list wasmtime "--version")))
      (multiple-value-bind (code version) (stack-process:run cmd :output :string)
        (assert (zerop code))
        (write-string version)))
    (format t "Runtime ready-ms first-ms warm-ms total-ms  OK cost sum six-ns  STATS runs builds code-evictions plan-evictions restores decisions probes peak reuses bytes direct~%")
    (dotimes (round 3)
      (format t "Round ~D~%" (1+ round))
      (dolist (key (if (oddp round) (reverse order) order))
        (push (ecase key
                (:native (run-once key host '("PYTHONHASHSEED=1" "LANG=C.UTF-8"
                                              ("PYTHONPATH" . nil) ("PYTHONHOME" . nil))))
                (:wasmtime (run-once key guest nil))
                ((:interpreter :compiled :compact)
                 (run-once key lisp (list (child-registry) (cons "CPYTHON_BENCH_TIER" (string-downcase key))))))
              (gethash key rows))))
    (format t "Median ready-ms first-ms warm-ms total-ms~%")
    (dolist (key order)
      (format t "~A ~{~,6F~^ ~}~%" key (apply #'mapcar (lambda (&rest xs) (median xs)) (gethash key rows))))))

(compare-routes (uiop:ensure-directory-pathname (uiop:getenv "CPYTHON_WASI_DIR")))
