;;; Run this file with SBCL in a cl-repo project. --baseline uses the
;;; pre-tier interface so the identical workloads also run with 0.10.1.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")

(defpackage #:harness-demos-wasm/tiers (:use #:cl))
(in-package #:harness-demos-wasm/tiers)

(defparameter *wat*
  "(module
(memory (export \"memory\") 1)
(func $id (export \"id\") (param i32) (result i32) local.get 0)
(func (export \"call\") (param i32) (result i32)
 loop local.get 0 call $id i32.const 1 i32.sub local.tee 0 br_if 0 end local.get 0)
(func (export \"block\") (param i32) (result i32)
 loop local.get 0 if local.get 0 i32.const 1 i32.sub local.set 0 end local.get 0 br_if 0 end local.get 0)
(func (export \"f32\") (param i32) (result i32) (local f32)
 loop local.get 1 f32.const 0.999 f32.mul f32.const 0.03 f32.add local.set 1
 local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0 end local.get 1 i32.reinterpret_f32)
(func (export \"f64\") (param i32) (result i64) (local f64)
 loop local.get 1 f64.const 0.999 f64.mul f64.const 0.03 f64.add local.set 1
 local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0 end local.get 1 i64.reinterpret_f64)
(func (export \"mix\") (param i32) (result i32) (local i32)
 loop
   local.get 1 i32.const 1664525 i32.mul i32.const 1013904223 i32.add
   local.get 0 i32.xor local.set 1
   local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
 end local.get 1)
(func (export \"memory-loop\") (param i32) (result i32)
 loop
   i32.const 0 local.get 0 i32.store
   i32.const 0 i32.load i32.const 1 i32.sub local.tee 0 br_if 0
 end i32.const 0 i32.load)
(func (export \"branch\") (param i32) (result i32) (local i32)
 loop
   local.get 0 i32.const 1 i32.and
   if
     local.get 1 i32.const 7 i32.add local.set 1
   else
     local.get 1 i32.const 3 i32.sub local.set 1
   end
   local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
 end local.get 1)
(func (export \"scan\") (param i32) (result i32) (local i32 i32)
 block
   loop
     local.get 0 i32.eqz br_if 1
     local.get 1 local.get 2 i32.load8_u i32.add local.set 1
     local.get 2 i32.const 1 i32.add local.set 2
     local.get 0 i32.const 1 i32.sub local.set 0 br 0
   end
 end local.get 1)
(func (export \"transform\") (param i32) (result i32) (local i32)
 loop
   local.get 1 local.get 1 i32.load8_u i32.const 17 i32.add i32.store8
   local.get 1 i32.const 1 i32.add local.set 1
   local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
 end local.get 1)
(func (export \"overlap\") (param i32) (result i32)
 loop
   i32.const 0 i32.const 0 i32.load offset=1 align=1
   i32.const 1 i32.add i32.store offset=1 align=1
   local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
 end i32.const 0 i32.load offset=1 align=1)
(func (export \"fault\") (param i32 i32) (result i32) (local i32)
 loop
   local.get 0 local.get 1 i32.store8
   local.get 0 i32.load8_u offset=1 local.set 2
   local.get 0 i32.const 1 i32.add local.set 0
   local.get 1 i32.const 1 i32.sub local.tee 1 br_if 0
 end local.get 2)
(func $bias (export \"bias\") (param $x i32) (result i32)
  local.get $x i32.const 1 i32.add)
(func (export \"via\") (param i32) (result i32)
  local.get 0 call $bias))")

(defun new-engine (tier)
  (if (eq tier :baseline)
      (make-instance 'wasm-backend-lisp:lisp-engine)
      (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier)))

(defun counters (engine tier)
  (unless (eq tier :baseline)
    (uiop:symbol-call :wasm-backend-lisp :execution-statistics engine)))

(defun exercise-repl (tier)
  (let* ((engine (new-engine tier))
         (instance (stack-wasm:instantiate engine (stack-wasm:read-wat *wat*)))
         (bias (stack-wasm:instance-export instance "bias"))
         (before (stack-wasm:invoke instance "via" '(3)))
         (stops 0))
    (dotimes (i 256) (assert (equal before (stack-wasm:invoke instance "via" '(3)))))
    (let ((bp (stack-wasm:add-breakpoint bias)))
      (unwind-protect
           (handler-bind
               ((stack-wasm:wasm-breakpoint-reached
                  (lambda (stop)
                    (incf stops)
                    (let ((frame (first (stack-wasm:call-frames (stack-wasm:wasm-stop-call stop)))))
                      (assert (equal '(:body 0) (stack-wasm:frame-path frame)))
                      (stack-wasm:eval-in-frame frame "(local.set 0 (i32.const 12))"))
                    (continue stop))))
             (assert (equal '(13) (stack-wasm:invoke instance "via" '(3)))))
        (stack-wasm:remove-breakpoint bp)))
    (assert (= 1 stops))
    (assert (equal '(4) (stack-wasm:invoke instance "via" '(3))))
    (stack-wasm:redefine-fields instance
      "(func $bias (param $x i32) (result i32) local.get $x i32.const 20 i32.add)")
    (assert (equal '(23) (stack-wasm:invoke instance bias '(3))))
    (assert (equal '(23) (stack-wasm:invoke instance "via" '(3))))
    (format t "~&~A   warm 4   edited frame 13   next call 4   redefined 23~%" tier)))

(defun expected-mix (n)
  (loop with state = 0 for i downfrom n to 1
        do (setf state (ldb (byte 32 0) (logxor i (+ 1013904223 (* 1664525 state)))))
        finally (return (if (logbitp 31 state) (- state #x100000000) state))))

(defun sample (instance f args count expected memory input output)
  (when input (stack-wasm:memory-write memory 0 input))
  (let ((bytes (sb-ext:get-bytes-consed)) (start (get-internal-run-time)) (result nil))
    (dotimes (i count) (setf result (first (stack-wasm:invoke instance f args))))
    (let ((elapsed (- (get-internal-run-time) start))
          (allocated (- (sb-ext:get-bytes-consed) bytes)))
      (assert (= result expected))
      (when output (assert (equalp output (stack-wasm:memory-read memory 0 (length output)))))
      (list (* 1000d0 (/ elapsed internal-time-units-per-second)) allocated))))

(defun benchmark (tier test)
  (destructuring-bind (name n calls expected &optional input output) test
    (let* ((start (get-internal-run-time))
           (engine (new-engine tier))
           (i (stack-wasm:instantiate engine (stack-wasm:read-wat *wat*)))
           (f (stack-wasm:instance-export i name))
           (args (list n))
           (memory (stack-wasm:instance-export i "memory"))
           (setup (* 1000d0 (/ (- (get-internal-run-time) start) internal-time-units-per-second)))
           (cold (sample i f args 1 expected memory input output))
           (warmup (sample i f args calls expected memory input output))
           (before (counters engine tier))
           (samples (loop repeat 5 collect (sample i f args calls expected memory input output)))
           (median (third (sort samples #'< :key #'first)))
           (after (counters engine tier)))
      (flet ((delta (key) (- (getf after key 0) (getf before key 0))))
        (format t "~&~12A ~12A ~9,3F ~9,3F ~9,3F ~9,3F ~12D ~10D ~10D ~7D ~9D ~12D~%"
                tier name setup (first cold) (first warmup) (first median) (second median)
                (delta :predecoded-runs) (delta :compiled-runs) (getf after :compilations 0)
                (delta :loop-runs) (delta :loop-iterations)))
      (finish-output))))

(defun exercise-hot-loop (tier)
  "Warm a numeric loop, then stop it at every possible fuel boundary and edit it live."
  (let* ((engine (new-engine tier))
         (i (stack-wasm:instantiate engine (stack-wasm:read-wat *wat*)))
         (f (stack-wasm:instance-export i "mix"))
         (edited nil))
    (dotimes (n 128)
      (let ((size (+ 100 n)))
        (assert (= (expected-mix size) (first (stack-wasm:invoke i f (list size)))))))
    ;; One loop opcode, 13 operations per trip and a final local.get.
    (dotimes (fuel 41)
      (handler-case (progn (stack-wasm:invoke i f '(3) :fuel fuel)
                      (error "Exceeded fuel budget ~D" fuel))
        (stack-wasm:wasm-fuel-exhausted (stop)
          (let ((expected (cond ((zerop fuel) '(:body 0))
                                ((= fuel 40) '(:body 1))
                                (t (list :body 0 (mod (1- fuel) 13))))))
            (assert (equal expected (stack-wasm:wasm-trap-path stop)))))))
    (assert (= (expected-mix 3) (first (stack-wasm:invoke i f '(3) :fuel 41))))
    (handler-bind ((stack-wasm:wasm-stepped
                     (lambda (stop)
                       (let ((frame (first (stack-wasm:call-frames (stack-wasm:wasm-stop-call stop)))))
                         (if (equal (stack-wasm:frame-path frame) '(:body 0 0))
                             (progn
                               (stack-wasm:eval-in-frame frame "(local.set 0 (i32.const 2))")
                               (setf edited t)
                               (continue stop))
                             (stack-wasm:step-into stop))))))
      (assert (= (expected-mix 2) (first (stack-wasm:invoke i f '(3) :step t)))))
    (assert edited)
    (assert (= (expected-mix 3) (first (stack-wasm:invoke i f '(3)))))
    (format t "~&~A   42 fuel boundaries and live loop edit passed~%" tier)))

(defun check-generated-floats (width)
  (let* ((kind (if (= width 32) :f32 :f64))
         (text (format nil "(module ~{~A ~})"
                       (loop for op in '("add" "sub" "mul")
                             collect (format nil "(func (export ~S) (param f~D f~D) (result f~D) local.get 0 local.get 1 f~D.~A)"
                                             op width width width width op))))
         (instances (loop for tier in '(:interpreter :predecoded :compiled) collect
                      (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier)
                                              (stack-wasm:read-wat text))))
         (sign (ash 1 (1- width)))
         (p (ash 1 (if (= width 32) 23 52)))
         (edges (loop for n in (list 0 1 2 (1- p) p (1- (- sign p)) (- sign p) (1+ (- sign p)) (1- sign) (ash sign -1)) append (list n (+ n sign))))
         (seed 3377) (checked 0))
    ;; Exercise random bit patterns followed by signed zeros, subnormals,
    ;; normal limits, infinities and NaNs after the kernels have warmed up.
    (labels ((next () (setf seed (mod (+ (* 6364136223846793005 seed) 1442695040888963407) (ash 1 64)))
               (ash seed (- width 64)))
             (verify (op a b)
               (let* ((args (list (stack-wasm:make-wasm-float kind a) (stack-wasm:make-wasm-float kind b)))
                      (answers (loop for i in instances collect (stack-wasm:wasm-float-bits (first (stack-wasm:invoke i op args))))))
                 (assert (apply #'= answers)) (incf checked))))
      (dolist (op '("add" "sub" "mul"))
        (dotimes (k 10000) (verify op (next) (next)))
        (dolist (x edges) (dolist (y edges) (verify op x y))))
      (let ((stats (counters (stack-wasm:instance-engine (third instances)) :compiled)))
        (assert (plusp (getf stats :compiled-runs)))
        (format t "~&f~D   ~D identical results across tiers, ~D compiled executions~%"
                width checked (getf stats :compiled-runs))))))

(defun exercise-fault (tier)
  "The final load crosses a page. Retrying it must not repeat the store."
  (let* ((engine (new-engine tier))
         (i (stack-wasm:instantiate engine (stack-wasm:read-wat *wat*)))
         (memory (stack-wasm:instance-export i "memory"))
         (stops 0))
    (dotimes (k 32) (stack-wasm:invoke i "fault" '(0 100)))
    (handler-bind
        ((stack-wasm:wasm-memory-out-of-bounds
           (lambda (stop)
             (incf stops)
             (assert (= 1 stops))
             (assert (equal '(:body 0 4) (stack-wasm:wasm-trap-path stop)))
             (assert (= 1 (aref (stack-wasm:memory-read memory 65535 1) 0)))
             (stack-wasm:memory-grow memory 1)
             (stack-wasm:memory-write memory 65535
                                      (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(77 42)))
             (stack-wasm:retry-instruction stop))))
      (assert (equal '(42) (stack-wasm:invoke i "fault" '(65436 100)))))
    (assert (= 1 stops))
    (assert (equalp #(2 77 42) (stack-wasm:memory-read memory 65534 3)))
    (format t "~&~A   grew memory and retried the load, preceding store ran once~%" tier)))

(defun run (tiers)
  (format t "~&~A ~A / wasm-backend-lisp ~A~%"
          (lisp-implementation-type) (lisp-implementation-version)
          (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (mapc #'exercise-repl tiers)
  (mapc #'exercise-hot-loop tiers)
  (mapc #'exercise-fault tiers)
  (when (member :compiled tiers)
    (mapc #'check-generated-floats '(32 64)))
  (format t "~&CPU milliseconds. Counters span the five warmed batches. Units include warmup.~%")
  (format t "~&tier         kernel           setup     first    warmup    median        bytes    decoded   compiled   units   entries   iterations~%")
  (let ((data (make-array 60000 :element-type '(unsigned-byte 8)))
        (changed (make-array 60000 :element-type '(unsigned-byte 8))))
    (dotimes (i 60000)
      (setf (aref data i) (mod (+ 1 (* 31 i)) 256)
            (aref changed i) (mod (+ 17 (aref data i)) 256)))
    (dolist (test (list '("id" 10 150000 10) '("call" 500000 1 0) '("block" 1000000 1 0)
                        '("f32" 100000 1 1106247743) '("f64" 100000 1 4629137466983448389)
                        (list "mix" 300000 1 (expected-mix 300000))
                        '("memory-loop" 300000 1 1)
                        '("branch" 300000 1 600000)
                        (list "scan" 60000 4 (reduce #'+ data) data data)
                        (list "transform" 60000 1 60000 data changed)
                        (list "overlap" 300000 1 300000
                              (make-array 6 :element-type '(unsigned-byte 8) :initial-element 0)
                              #(0 224 147 4 0 0))))
      (dolist (tier tiers) (benchmark tier test)))))

(run (if (member "--baseline" (uiop:command-line-arguments) :test #'equal)
         '(:baseline)
         '(:interpreter :predecoded :compiled)))
