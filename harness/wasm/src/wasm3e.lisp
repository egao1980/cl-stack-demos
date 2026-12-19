(in-package #:harness-demos-wasm)

;;; 16. WebAssembly 3.0, the rest (wasm-protocol#44): extended constant
;;; expressions, annotations, quoted identifiers; GC values checked from Lisp
;;; and a bound on array.new (wasm-backend-lisp#19, #20); then both frozen spec
;;; suites, wg-3.0 complete.

(defparameter *wasm3e-wat*
  "(module $consts
  (@note \"annotations are read and dropped\")
  (memory (export \"mem\") 1)
  (global $base i32 (i32.const 1000))
  (global $stride i32 (i32.mul (i32.const 4) (i32.const 16)))
  (global $end (export \"end\") i32 (i32.add (global.get $base) (global.get $stride)))
  (global $big i64 (i64.sub (i64.mul (i64.const 1000000) (i64.const 1000000)) (i64.const 1)))
  (data (i32.add (global.get $base) (i32.const 8)) \"hi\")
  (func $\"read byte\" (export \"peek\") (param i32) (result i32)
    (i32.load8_u (local.get 0)))
  (func (export \"end-value\") (result i32) (global.get $end))
  (func (export \"big\") (result i64) (global.get $big))
  (func (export \"greeting\") (result i32)
    (i32.add (call $\"read byte\" (i32.add (global.get $base) (i32.const 8)))
             (i32.shl (call $\"read byte\" (i32.add (global.get $base) (i32.const 9))) (i32.const 8)))))"
  "Extended constants: $end reads the earlier globals $base and $stride, $big
multiplies and subtracts, the data offset reads $base. An annotation, and a
function with a quoted name.")

(defun wasm3e-file ()
  (asdf:system-relative-pathname "harness-demos-wasm" "wasm3e.wasm"))

(defparameter *wasm3e-node-script*
  "const fs = require('fs');
WebAssembly.instantiate(fs.readFileSync(process.argv[1])).then(({instance}) => {
  const e = instance.exports;
  console.log(`node ${process.version}: end=${e.end.value} big=${e.big()} greeting=${e.greeting()}`);
}).catch((error) => { console.error(String(error)); process.exit(1); });")

(defparameter *wasm3e-wasmtime-script*
  "import sys, importlib.metadata, wasmtime
engine = wasmtime.Engine()
store = wasmtime.Store(engine)
e = wasmtime.Instance(store, wasmtime.Module.from_file(engine, sys.argv[1]), []).exports(store)
print(f\"wasmtime {importlib.metadata.version('wasmtime')}: end={e['end'].value(store)}\"
      f\" big={e['big'](store)} greeting={e['greeting'](store)}\")")

(defun wasm3e-observation ()
  "What every runtime prints: $end = 1000 + 4*16, $big = 10^12 - 1, the two
bytes \"hi\" the data segment put at $base + 8."
  (format nil "end=1064 big=999999999999 greeting=~d" (+ (char-code #\h) (* 256 (char-code #\i)))))

(defun wasm3e-line (instance)
  (format nil "end=~d big=~d greeting=~d"
          (stack-wasm:global-value (stack-wasm:instance-export instance "end"))
          (first (stack-wasm:invoke instance "big" nil))
          (first (stack-wasm:invoke instance "greeting" nil))))

(defun wasm3e-message (wat)
  "The validation message of WAT, or :valid."
  (handler-case (progn (stack-wasm:validate-module (stack-wasm:read-wat wat)) :valid)
    (stack-wasm:wasm-validation-error (e) (stack-wasm:wasm-validation-error-message e))))

(defun demo-wasm3e-runtimes (file)
  (let ((expected (wasm3e-observation))
        (node (find-program "node"))
        (uv (find-program "uv"))
        (wasm-tools (find-program "wasm-tools")))
    (if wasm-tools
        (check "wasm-tools validate exits 0" (run-tool (list wasm-tools "validate" file)) 0)
        (format t "    wasm-tools not found: skipped~%"))
    (dolist (tool (list (and node (list "node" (list node "-e" *wasm3e-node-script* file)))
                        (and uv (list "wasmtime" (list uv "run" "--quiet" "--with" "wasmtime" "python" "-I" "-c"
                                                      *wasm3e-wasmtime-script* file)))))
      (when tool
        (multiple-value-bind (code out err) (run-tool (second tool))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check (format nil "~a exits 0 and computes the constants as Lisp does" (first tool))
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))))
    (unless node (format t "    node not found: skipped~%"))
    (unless uv (format t "    uv not found: Wasmtime skipped~%"))))

(defun demo-wasm3e-text ()
  (let ((module (stack-wasm:read-wat *wasm3e-wat*)))
    (check "validates" (progn (stack-wasm:validate-module module) t) t)
    (format t "~&  Printed back (the annotation is gone, the quoted name stays quoted):~%")
    (dolist (field (stack-wasm:module-fields module))
      (when (typep field '(or stack-wasm:global stack-wasm:func stack-wasm:data-segment))
        (format t "    ~a~%" (one-line (stack-wasm:write-wat field :module module)))))
    (check "the function named $\"read byte\""
           (stack-wasm:func-name (first (stack-wasm:module-funcs module))) "read byte")
    (check "text round trip" (stack-wasm:wasm-equal (stack-wasm:read-wat (stack-wasm:write-wat module)) module) t)
    (check "a global reading a later one"
           (wasm3e-message "(module (global $a i32 (global.get $b)) (global $b i32 (i32.const 1)))")
           "unknown global 1")
    (check "a global reading a mutable one"
           (wasm3e-message "(module (global $a (mut i32) (i32.const 1)) (global $b i32 (global.get $a)))")
           "constant expression required")
    (check "a constant with a division"
           (wasm3e-message "(module (global i32 (i32.div_s (i32.const 1) (i32.const 1))))")
           "constant expression required")
    module))

(defun demo-wasm3e-run (module)
  (let ((i (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine) module)))
    (check "on the interpreter" (wasm3e-line i) (wasm3e-observation))
    (check "the data segment at $base + 8 = 1008"
           (map 'string #'code-char (stack-wasm:memory-read (stack-wasm:instance-export i "mem") 1008 2)) "hi")
    (stack-wasm:write-wasm module :stream (wasm3e-file))
    (format t "~&  saved the module itself (the runtimes evaluate the constants): ~a~%"
            (file-namestring (wasm3e-file)))
    (let ((again (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                         (stack-wasm:read-wasm (wasm3e-file)))))
      (check "loaded back in Lisp" (wasm3e-line again) (wasm3e-observation)))
    (demo-wasm3e-runtimes (uiop:native-namestring (wasm3e-file)))))

(defparameter *wasm3e-gc-wat*
  "(module
  (type $point (struct (field $x i32) (field $y i32)))
  (type $bytes (array (mut i8)))
  (type $id (struct (field i64)))
  (global $origin (export \"origin\") (mut (ref null $point)) (ref.null $point))
  (func (export \"point\") (param i32 i32) (result (ref $point)) (struct.new $point (local.get 0) (local.get 1)))
  (func (export \"id\") (result (ref $id)) (struct.new $id (i64.const 7)))
  (func (export \"buffer\") (param i32) (result i32) (array.len (array.new_default $bytes (local.get 0)))))")

(defun demo-wasm3e-gc ()
  (format t "~&~%  GC values from Lisp, and a bound on array.new:~%")
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :max-array-length 4096))
         (i (stack-wasm:instantiate engine (stack-wasm:read-wat *wasm3e-gc-wat*)))
         (origin (stack-wasm:instance-export i "origin")))
    (setf (stack-wasm:global-value origin) (first (stack-wasm:invoke i "point" '(0 0))))
    (check "a $point into the (ref null $point) global" (stack-wasm:gc-struct-field (stack-wasm:global-value origin) 0) 0)
    (check "a $id struct into it: checked against its exact type"
           (handler-case (progn (setf (stack-wasm:global-value origin) (first (stack-wasm:invoke i "id" nil))) :stored)
             (stack-wasm:wasm-value-error () 'stack-wasm:wasm-value-error))
           'stack-wasm:wasm-value-error)
    (check "buffer(4096): at the engine's :max-array-length" (stack-wasm:invoke i "buffer" '(4096)) '(4096))
    (let ((seen nil))
      (check "buffer(100000): the trap's handler raises the bound and takes retry-instruction"
             (handler-bind ((stack-wasm:wasm-exhaustion
                              (lambda (c)
                                (setf seen (princ-to-string c))
                                (setf (wasm-backend-lisp:engine-max-array-length engine) 200000)
                                (invoke-restart 'stack-wasm:retry-instruction))))
               (stack-wasm:invoke i "buffer" '(100000)))
             '(100000))
      (format t "    the trap: ~a~%" seen)
      (check "it was an out of memory trap" (and seen (search "out of memory" seen) t) t))))

(defun demo-wasm3e-spec ()
  (format t "~&~%  Both frozen spec suites on the interpreter:~%")
  (dolist (suite '(:wg-3.0 :wg-2.0))
    (let ((files (wasm-protocol/conformance:spec-fixture-files :suite suite))
          (failures 0) (passed 0) (total 0) (skipped 0))
      (dolist (file files)
        (let ((report (wasm-protocol/conformance:run-wast file (make-instance 'wasm-backend-lisp:lisp-engine))))
          (incf failures (length (wasm-protocol/conformance:wast-report-failures report)))
          (incf skipped (length (wasm-protocol/conformance:wast-report-skipped report)))
          (dolist (kind (wasm-protocol/conformance:wast-report-kinds report))
            (incf passed (wasm-protocol/conformance:wast-report-passed report kind))
            (incf total (wasm-protocol/conformance:wast-report-total report kind)))))
      (format t "    ~(~a~): ~d files, commands passed ~d of ~d, ~d skipped as changed by 3.0~%"
              suite (length files) passed total skipped)
      (check (format nil "~(~a~) files, failures" suite) (list (length files) failures)
             (if (eq suite :wg-3.0) (list 258 0) (list 90 0))))))

(defun demo-wasm3e ()
  (section "17. WebAssembly 3.0: extended constants, the whole spec suite")
  (demo-wasm3e-run (demo-wasm3e-text))
  (demo-wasm3e-gc)
  (demo-wasm3e-spec))
