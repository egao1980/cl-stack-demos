;;;; Run the pinned CPython WASI distribution with the public Wasm API.
;;;; This host serves one read-only ZIP to the trusted demo. No guest paths
;;;; are translated into host paths. Only the exercised WASI subset is modeled.
(require :asdf)
(let ((*standard-output* *error-output*)) (asdf:load-system "wasm-backend-lisp"))
(defpackage #:harness-demos-wasm/cpython
  (:use #:cl))
(in-package #:harness-demos-wasm/cpython)

(defvar *stdlib*)
(defvar *files*)
(defvar *stdout*)
(defvar *stderr*)
(defvar *mem*)
(defvar *argv*)
(defvar *env*)
(defvar *calls*)

(defparameter *benchmark* (uiop:getenv "CPYTHON_BENCH_TIER"))

(defvar *phase-points* nil
  "Allocation counters before and after instantiation, at READY and at each clock read.")

(defun put-n (at value &optional (n 4))
  (let ((b (make-array n :element-type '(unsigned-byte 8))))
    (dotimes (i n) (setf (aref b i) (ldb (byte 8 (* 8 i)) value)))
    (stack-wasm:memory-write *mem* at b)))

(defun get-n (at &optional (n 4))
  (loop for x across (stack-wasm:memory-read *mem* at n)
        for i from 0 sum (ash x (* i 8))))

;; Descriptor 3 is a virtual root. Every open of lib/python315.zip
;; creates a new cursor at descriptor 4 or above.

(defun vstat (p directory)
  (put-n p 0 64)
  (put-n (+ p 8) (if directory 1 2) 8)
  (put-n (+ p 16) (if directory 3 4) 1)
  (put-n (+ p 24) 1 8)
  (put-n (+ p 32) (if directory 0 (length *stdlib*)) 8)
  0)

(defun vpath (p n)
  (string-left-trim "/" (sb-ext:octets-to-string (stack-wasm:memory-read *mem* p n) :external-format :utf-8)))

(defun vread (fd ptr count ret)
  (let ((pos (gethash fd *files*)))
    (unless pos (return-from vread 8))
    (put-n ret
      (loop repeat count for p from ptr by 8
            for n = (max 0 (min (- (length *stdlib*) pos) (get-n (+ p 4))))
            while (plusp n)
            do (stack-wasm:memory-write *mem* (get-n p) (subseq *stdlib* pos (+ pos n))) (incf pos n)
            sum n))
    (setf (gethash fd *files*) pos)
    0))

(defun strings-to-guest (strings sizes p q)
  (let ((blobs (mapcar (lambda (s) (sb-ext:string-to-octets s :null-terminate t :external-format :utf-8)) strings)))
    (if sizes (progn (put-n p (length blobs)) (put-n q (reduce #'+ blobs :key #'length)))
        (dolist (s blobs)
          (put-n p q) (stack-wasm:memory-write *mem* q s)
          (incf p 4) (incf q (length s)))))
  0)

(defun guest-write (fd ptr cnt ret)
  (unless (member fd '(1 2)) (return-from guest-write 8))
  (put-n ret (loop repeat cnt for p from ptr by 8 for len = (get-n (+ p 4))
                   do (write-string (sb-ext:octets-to-string
                                     (stack-wasm:memory-read *mem* (get-n p) len) :external-format :utf-8)
                                    (if (= fd 1) *stdout* *stderr*))
                   sum len))
  (finish-output (if (= fd 1) *stdout* *stderr*))
  ;; The benchmark flushes READY before its first route.
  (when (and *phase-points* (= fd 1) (= (length *phase-points*) 2))
    (vector-push (sb-ext:get-bytes-consed) *phase-points*))
  0)

(defun guest-stat (fd p file)
  (if (<= 0 fd 2)
      (progn (put-n p 0 (if file 64 24))
             (put-n (+ p (if file 16 0)) 2 1)
             (unless file (put-n (+ p 8) (if (= fd 0) 2 64) 8))
             0)
      8))
;; Preview 1 errno values used here include BADF (8), INVAL (28)
;; and NOENT (44). The clock is fixed for this computation.

(defun wasi-call (name &rest args)
  (incf (gethash name *calls* 0))
  (destructuring-bind (&optional a b c d &rest more) args
    (declare (ignore more))
    (cond
      ((equal name "args_sizes_get") (strings-to-guest *argv* t a b))
      ((equal name "args_get") (strings-to-guest *argv* nil a b))
      ((equal name "environ_sizes_get") (strings-to-guest *env* t a b))
      ((equal name "environ_get") (strings-to-guest *env* nil a b))
      ((equal name "fd_write") (guest-write a b c d))
      ((equal name "fd_prestat_get") (if (= a 3) (progn (put-n b 0) (put-n (+ b 4) 1) 0) 8))
      ((equal name "fd_prestat_dir_name") (if (and (= a 3) (= c 1)) (progn (put-n b 47 1) 0) 8))
      ((equal name "path_filestat_get")
       (let ((s (vpath c d)) (p (fifth args)))
         (cond ((/= a 3) 8)
               ((equal s "lib/python315.zip") (vstat p nil))
               ((member s '("." "lib" "lib/" "lib/python3.15" "lib/python3.15/lib-dynload") :test #'equal) (vstat p t))
               (t 44))))
      ((equal name "path_readlink") 44)
      ((equal name "path_open")
       (if (and (= a 3) (equal (vpath c d) "lib/python315.zip") (zerop (fifth args)))
           (let ((fd (loop for fd from 4 unless (gethash fd *files*) return fd)))
             (setf (gethash fd *files*) 0) (put-n (ninth args) fd) 0)
           44))
      ((equal name "fd_close") (if (remhash a *files*) 0 8))
      ((and (equal name "fd_fdstat_get") (>= a 3))
       (unless (or (= a 3) (gethash a *files*)) (return-from wasi-call 8))
       (put-n b 0 24) (put-n b (if (= a 3) 3 4) 1) (put-n (+ b 8) #x200026 8) 0)
      ((and (equal name "fd_filestat_get") (>= a 3)) (if (or (= a 3) (gethash a *files*)) (vstat b (= a 3)) 8))
      ((equal name "fd_read") (vread a b c d))
      ((equal name "fd_seek")
       ;; The host receives the signed i64 offset directly.
       (let* ((pos (gethash a *files*))
              (new (and pos (+ b (ecase c (0 0) (1 pos) (2 (length *stdlib*)))))))
         (cond ((null pos) 8) ((minusp new) 28) (t (put-n d new 8) (setf (gethash a *files*) new) 0))))
      ((equal name "fd_tell") (if (gethash a *files*) (progn (put-n b (gethash a *files*) 8) 0) 8))
      ((equal name "fd_fdstat_get") (guest-stat a b nil))
      ((equal name "fd_filestat_get") (guest-stat a b t))

      ((equal name "clock_time_get")
       ;; The first twelve monotonic reads after READY are the six
       ;; start/end pairs in route.py. Ignore CPython shutdown clocks.
       (when (and *phase-points* (= a 1) (<= 3 (length *phase-points*) 14))
         (vector-push (sb-ext:get-bytes-consed) *phase-points*))
       (put-n c (if (and *benchmark* (= a 1))
                    (floor (* (get-internal-real-time) 1000000000) internal-time-units-per-second)
                    1700000000000000000) 8)
       0)
      ((equal name "clock_res_get") (put-n b (if (and *benchmark* (= a 1)) (ceiling 1000000000 internal-time-units-per-second) 1000000) 8) 0)
      ((equal name "proc_exit") (throw 'exit-code a))
      (t (error "Unexpected WASI call ~A" name)))))

(defun imports-for (module)
  (list (cons "wasi_snapshot_preview1"
    (loop for i in (stack-wasm:module-imports module)
          for idx = (stack-wasm:idx-value (stack-wasm:type-use-index (stack-wasm:func-type-use (stack-wasm:import-desc i))))
          for ty = (stack-wasm:type-def-type (elt (stack-wasm:module-types module) idx))
          collect (let ((name (stack-wasm:import-name i)))
                    (cons name (stack-wasm:make-host-function ty
                                 (lambda (&rest args) (apply #'wasi-call name args)))))))))

(defun run-python (module stdlib source &key (tier :interpreter) stream)
  (let* ((*argv* (list "/python" "-B" "-S" "-c" source))
         (*env* '("PYTHONHOME=/" "PYTHONHASHSEED=1" "LANG=C.UTF-8"))
         (*stdlib* stdlib)
         (*files* (make-hash-table))
         (*stdout* (or stream (make-string-output-stream)))
         (*stderr* (make-string-output-stream))
         (*calls* (make-hash-table :test 'equal))
         (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (imports (imports-for module))
         (*phase-points* (when (and *benchmark* (uiop:getenv "WASM_ALLOCATION_PHASES"))
                           (make-array 16 :fill-pointer 0)))
         (app (progn
                (when *phase-points* (vector-push (sb-ext:get-bytes-consed) *phase-points*))
                (prog1 (stack-wasm:instantiate engine module :imports imports)
                  (when *phase-points* (vector-push (sb-ext:get-bytes-consed) *phase-points*)))))
         (*mem* (stack-wasm:instance-export app "memory"))
         (status (catch 'exit-code
                   (stack-wasm:invoke app "_start" nil :max-depth 4096)
                   0))
         (err (get-output-stream-string *stderr*)))
    (unless (and (zerop status) (zerop (length err)))
      (error "CPython exited with status ~D. Standard error was ~S" status err))
    (assert (plusp (gethash "fd_read" *calls* 0)))
    (assert (plusp (gethash "fd_write" *calls* 0)))
    (when *phase-points*
      (let ((p *phase-points*) (end (sb-ext:get-bytes-consed)))
        (assert (= 15 (length p)))
        (format t "PY-BYTES ~D ~D ~D ~{~D~^ ~}~%"
                (- (aref p 1) (aref p 0)) (- (aref p 2) (aref p 1))
                (- end (aref p 2))
                (loop for i from 3 below 15 by 2 collect (- (aref p (1+ i)) (aref p i))))))
    (when (uiop:getenv "WASM_LIVE_HEAP")
      (sb-ext:gc :full t)
      (sb-ext:gc :full t)
      (room nil)
      (assert (eq *mem* (stack-wasm:instance-export app "memory"))))
    (values (unless stream (get-output-stream-string *stdout*))
            (wasm-backend-lisp:execution-statistics engine))))

(defun read-archive (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((b (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (assert (= (length b) (read-sequence b in)))
      b)))

(defun check-archive-seek ()
  "Exercise signed i64 offsets across the guest/host boundary on a tiny archive."
  (let* ((module (stack-wasm:read-wat
                  "(module
                     (type (func (param i32 i64 i32 i32) (result i32)))
                     (import \"wasi_snapshot_preview1\" \"fd_seek\"
                       (func $seek (type 0)))
                     (memory (export \"memory\") 1)
                     (func (export \"back\") (param i32) (result i32)
                       (call $seek (i32.const 4) (i64.const -1) (local.get 0) (i32.const 0))))"))
         (app (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                      module :imports (imports-for module)))
         (*mem* (stack-wasm:instance-export app "memory"))
         (*calls* (make-hash-table :test 'equal))
         (*files* (make-hash-table))
         (*stdlib* #(10 20 30)))
    (setf (gethash 4 *files*) 0)
    (flet ((back (whence errno position)
             (assert (equal (list errno) (stack-wasm:invoke app "back" (list whence))))
             (when (zerop errno) (assert (= position (get-n 0 8))))
             (assert (zerop (wasi-call "fd_tell" 4 8)))
             (assert (= position (get-n 8 8)))))
      (back 2 0 2)                       ; from end
      (back 1 0 1)                       ; from current position
      (back 0 28 1))))                   ; before start leaves position unchanged

(defun demo (root)
  (check-archive-seek)
  (let* ((module (stack-wasm:read-wasm (merge-pathnames "python.wasm" root)))
         (stdlib (read-archive (merge-pathnames "python315.zip" root)))
         (source (uiop:read-file-string (merge-pathnames "squares.py" *load-truename*)))
         (expected (format nil "cpython wasi~%[1, 4, 9, 16, 25]~%sum = 55~%")))
    (format t "CPython 3.15.3 on wasm-backend-lisp ~A, ~D functions, ~D imports~%"
            (asdf:component-version (asdf:find-system "wasm-backend-lisp"))
            (length (stack-wasm:module-funcs module)) (length (stack-wasm:module-imports module)))
    (let ((result (run-python module stdlib source)))
      (write-string result)
      (assert (string= result expected)))
    (format t "Exit 0. Output matched and stderr was empty.~%")))

(let ((root (uiop:ensure-directory-pathname (or (uiop:getenv "CPYTHON_WASI_DIR")
                                                (error "Run sh cpython.sh")))))
  (if *benchmark*
      (let* ((tier (cond ((equal *benchmark* "compact") :compact)
                         ((equal *benchmark* "compiled") :compiled)
                         ((equal *benchmark* "interpreter") :interpreter)
                         (t (error "Invalid tier ~S" *benchmark*))))
             (module (let ((raw (stack-wasm:read-wasm (merge-pathnames "python.wasm" root)
                                                      :compact (eq tier :compact))))
                       (if (eq tier :compact) (wasm-backend-lisp:compact-module raw) raw)))
             (stdlib (read-archive (merge-pathnames "python315.zip" root)))
             (source (uiop:read-file-string (merge-pathnames "route.py" *load-truename*)))
             (before (sb-ext:get-bytes-consed))
             (stats (nth-value 1 (run-python module stdlib source :tier tier :stream *standard-output*))))
        (assert (eq (eq tier :compiled) (plusp (getf stats :compiled-runs))))
        (assert (eq (eq tier :compact) (plusp (getf stats :compact-dispatches))))
        (format t "STATS ~D ~D ~D ~D ~D ~D ~D ~D ~D ~D ~D~%"
                (getf stats :compiled-runs) (getf stats :compilations)
                (getf stats :compilation-evictions) (getf stats :plan-evictions)
                (getf stats :plan-restores)
                (getf stats :replacement-decisions 0)
                (getf stats :replacement-probes 0)
                (getf stats :max-replacement-probes 0)
                (getf stats :immutable-plan-reuses 0)
                (- (sb-ext:get-bytes-consed) before) (getf stats :compact-dispatches)))
      (demo root)))
