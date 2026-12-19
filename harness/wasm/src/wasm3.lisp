(in-package #:harness-demos-wasm)

;;; 12. WebAssembly 3.0 (wasm-protocol#4): multiple memories, 64-bit memories and
;;; tables (#30, wasm-backend-lisp#7), tail calls (#31, wasm-backend-lisp#8).

(defparameter *wasm3-wat*
  "(module $three
  (type $v2i (func (result i32)))
  (memory $a (export \"a\") 1)
  (memory $b (export \"b\") i64 1 4)
  (table $t i64 2 funcref)
  (elem (table $t) (i64.const 1) func $nine)
  (func $nine (result i32) (i32.const 9))
  (func (export \"st\") (param i64 i32) (i32.store $b (local.get 0) (local.get 1)))
  (func (export \"ld\") (param i64) (result i32) (i32.load $b (local.get 0)))
  (func (export \"ld-a\") (param i32) (result i32) (i32.load8_u $a (local.get 0)))
  (func (export \"size\") (result i64) (memory.size $b))
  (func (export \"grow\") (param i64) (result i64) (memory.grow $b (local.get 0)))
  (func (export \"copy\") (param i32 i64 i32) (memory.copy $a $b (local.get 0) (local.get 1) (local.get 2)))
  (func (export \"via\") (param i64) (result i32) (call_indirect $t (type $v2i) (local.get 0)))
  ;; a loop written as a tail call: no frame per step
  (func $count (export \"count\") (param $n i64) (param $acc i64) (result i64)
    (if (result i64) (i64.eqz (local.get $n)) (then (local.get $acc))
      (else (return_call $count (i64.sub (local.get $n) (i64.const 1))
                                (i64.add (local.get $acc) (local.get $n))))))
  (func $deep (export \"deep\") (param $n i64) (result i64)
    (if (result i64) (i64.eqz (local.get $n)) (then (i64.const 0))
      (else (call $deep (i64.sub (local.get $n) (i64.const 1)))))))")

(defun wasm3-file ()
  (asdf:system-relative-pathname "harness-demos-wasm" "wasm3.wasm"))

(defparameter *wasm3-node-script*
  "const fs = require('fs');
WebAssembly.instantiate(fs.readFileSync(process.argv[1])).then(({instance}) => {
  const e = instance.exports;
  console.log(`node ${process.version}: size=${e.size()} ld(70000)=${e.ld(70000n)} ld-a(5)=${e['ld-a'](5)} via(1)=${e.via(1n)} count(10^6)=${e.count(1000000n, 0n)}`);
}).catch((error) => { console.error(String(error)); process.exit(1); });")

(defparameter *wasm3-wasmtime-script*
  "import sys, importlib.metadata, wasmtime
config = wasmtime.Config()
config.wasm_memory64 = True
config.wasm_multi_memory = True
config.wasm_tail_call = True
engine = wasmtime.Engine(config)
store = wasmtime.Store(engine)
e = wasmtime.Instance(store, wasmtime.Module.from_file(engine, sys.argv[1]), []).exports(store)
print(f\"wasmtime {importlib.metadata.version('wasmtime')}: size={e['size'](store)} ld(70000)={e['ld'](store, 70000)}\"
      f\" ld-a(5)={e['ld-a'](store, 5)} via(1)={e['via'](store, 1)} count(10^6)={e['count'](store, 1000000, 0)}\")")

(defun wasm3-observation ()
  "What Node and Wasmtime print after the version, the line Lisp computes too."
  "size=2 ld(70000)=42 ld-a(5)=7 via(1)=9 count(10^6)=500000500000")

(defun demo-wasm3-runtimes (file)
  (let ((expected (wasm3-observation))
        (node (find-program "node"))
        (uv (find-program "uv"))
        (wasm-tools (find-program "wasm-tools")))
    (if wasm-tools
        (check "wasm-tools validate exits 0" (run-tool (list wasm-tools "validate" file)) 0)
        (format t "    wasm-tools not found: skipped~%"))
    (if node
        (multiple-value-bind (code out err) (run-tool (list node "-e" *wasm3-node-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "node exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    node not found: skipped~%"))
    (if uv
        (multiple-value-bind (code out err)
            (run-tool (list uv "run" "--quiet" "--with" "wasmtime" "python" "-I" "-c" *wasm3-wasmtime-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "wasmtime exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    uv not found: Wasmtime skipped~%"))))

(defun demo-wasm3 ()
  (section "12. WebAssembly 3.0: multiple memories, 64-bit memories and tables, tail calls")
  (let* ((module (stack-wasm:read-wat *wasm3-wat*))
         (memories (remove-if-not (lambda (f) (typep f 'stack-wasm:memory)) (stack-wasm:module-fields module))))
    (dolist (m memories)
      (format t "    ~a~%" (one-line (stack-wasm:write-wat m))))
    (check "address types of $a, $b"
           (mapcar (lambda (m) (stack-wasm:limits-address-type (stack-wasm:memory-limits m))) memories)
           '(:i32 :i64))
    (check "validates" (progn (stack-wasm:validate-module module) t) t)
    (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
           (i (stack-wasm:instantiate engine module)))
      (flet ((call (name &rest args) (stack-wasm:invoke i name args)))
        (check "grow(1) on $b (old size), size()" (list (call "grow" 1) (call "size")) '((1) (2)))
        (call "st" 70000 42)
        (check "ld(70000), past the first page" (call "ld" 70000) '(42))
        (check "ld(2^32) on a 2-page i64 memory: no wrap, a trap"
               (trap-text (lambda () (call "ld" (expt 2 32))))
               '(stack-wasm:wasm-memory-out-of-bounds "out of bounds memory access: func 2, i32.load (body 1)"))
        (call "st" 0 7)
        (call "copy" 5 0 1)
        (check "memory.copy $a <- $b, then ld-a(5)" (call "ld-a" 5) '(7))
        (check "via(1): call_indirect through the i64 table" (call "via" 1) '(9))
        (check "count(10^6, 0) by return_call: a million steps, one frame"
               (call "count" 1000000 0) '(500000500000))
        (check "deep(10^6) by plain call: frames pile up"
               (handler-case (progn (call "deep" 1000000) :returned)
                 (stack-wasm:wasm-call-stack-exhausted () :wasm-call-stack-exhausted))
               :wasm-call-stack-exhausted)
        (let ((snapshot (stack-wasm:snapshot-instance i)))
          (stack-wasm:write-wasm snapshot :stream (wasm3-file))
          (format t "~&  saved with snapshot-instance: ~a~%" (file-namestring (wasm3-file)))
          (let ((again (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                               (stack-wasm:read-wasm (wasm3-file)))))
            (flet ((call (name &rest args) (first (stack-wasm:invoke again name args))))
              (check "loaded back in Lisp"
                     (format nil "size=~d ld(70000)=~d ld-a(5)=~d via(1)=~d count(10^6)=~d"
                             (call "size") (call "ld" 70000) (call "ld-a" 5) (call "via" 1) (call "count" 1000000 0))
                     (wasm3-observation)))))
        (demo-wasm3-runtimes (uiop:native-namestring (wasm3-file))))))
  (format t "~&~%  The wg-3.0 spec files on the interpreter:~%")
  (let ((files (wasm-protocol/conformance:spec-fixture-files :suite :wg-3.0))
        (failures 0))
    (dolist (file files)
      (let ((report (wasm-protocol/conformance:run-wast file (make-instance 'wasm-backend-lisp:lisp-engine))))
        (incf failures (length (wasm-protocol/conformance:wast-report-failures report)))))
    (check "wg-3.0 files run, failures" (list (length files) failures) (list 68 0))))
