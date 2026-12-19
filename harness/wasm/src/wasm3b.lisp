(in-package #:harness-demos-wasm)

;;; 13. WebAssembly 3.0 (wasm-protocol#4): typed function references (#32,
;;; wasm-backend-lisp#9) and exceptions (#33, wasm-backend-lisp#10).

(defparameter *wasm3b-wat*
  "(module $refs
  (type $ii (func (param i32) (result i32)))
  (tag $oops (export \"oops\") (param i32))
  (func $inc (type $ii) (i32.add (local.get 0) (i32.const 1)))
  (func $dbl (type $ii) (i32.mul (local.get 0) (i32.const 2)))
  (elem declare func $inc $dbl)
  ;; a table of non-null typed references: every slot starts as $inc
  (table $ops 2 (ref $ii) (ref.func $inc))
  (elem (table $ops) (i32.const 1) (ref $ii) (ref.func $dbl))
  (func (export \"apply\") (param i32 i32) (result i32)
    (call_ref $ii (local.get 1) (table.get $ops (local.get 0))))
  (func $check (export \"check\") (param i32) (result i32)
    (if (i32.gt_s (local.get 0) (i32.const 100)) (then (throw $oops (local.get 0))))
    (local.get 0))
  ;; catch $oops: the payload lands on the label, plus 1000
  (func (export \"safe\") (param i32) (result i32)
    (i32.add
      (block $h (result i32)
        (try_table (catch $oops $h) (return (call $check (local.get 0))))
        (unreachable))
      (i32.const 1000))))")

(defun wasm3b-file ()
  (asdf:system-relative-pathname "harness-demos-wasm" "wasm3b.wasm"))

(defparameter *wasm3b-node-script*
  "const fs = require('fs');
WebAssembly.instantiate(fs.readFileSync(process.argv[1])).then(({instance}) => {
  const e = instance.exports;
  console.log(`node ${process.version}: apply(0,41)=${e.apply(0, 41)} apply(1,21)=${e.apply(1, 21)} safe(5)=${e.safe(5)} safe(500)=${e.safe(500)}`);
}).catch((error) => { console.error(String(error)); process.exit(1); });")

(defparameter *wasm3b-wasmtime-script*
  "import sys, importlib.metadata, wasmtime
config = wasmtime.Config()
for flag in ('wasm_function_references', 'wasm_exceptions', 'wasm_gc', 'wasm_tail_call'):
    if hasattr(config, flag):
        setattr(config, flag, True)
engine = wasmtime.Engine(config)
store = wasmtime.Store(engine)
e = wasmtime.Instance(store, wasmtime.Module.from_file(engine, sys.argv[1]), []).exports(store)
print(f\"wasmtime {importlib.metadata.version('wasmtime')}: apply(0,41)={e['apply'](store, 0, 41)} apply(1,21)={e['apply'](store, 1, 21)}\"
      f\" safe(5)={e['safe'](store, 5)} safe(500)={e['safe'](store, 500)}\")")

(defun wasm3b-observation ()
  "apply(0,41)=42 apply(1,21)=42 safe(5)=5 safe(500)=1500")

(defun demo-wasm3b-runtimes (file)
  (let ((expected (wasm3b-observation))
        (node (find-program "node"))
        (uv (find-program "uv"))
        (wasm-tools (find-program "wasm-tools")))
    (if wasm-tools
        (check "wasm-tools validate exits 0" (run-tool (list wasm-tools "validate" "--features" "all" file)) 0)
        (format t "    wasm-tools not found: skipped~%"))
    (if node
        (multiple-value-bind (code out err) (run-tool (list node "-e" *wasm3b-node-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "node exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    node not found: skipped~%"))
    (if uv
        (multiple-value-bind (code out err)
            (run-tool (list uv "run" "--quiet" "--with" "wasmtime" "python" "-I" "-c" *wasm3b-wasmtime-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "wasmtime exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    uv not found: Wasmtime skipped~%"))))

(defun demo-wasm3b ()
  (section "13. WebAssembly 3.0: typed function references, exceptions")
  (let* ((module (stack-wasm:read-wat *wasm3b-wat*))
         (table (find-if (lambda (f) (typep f 'stack-wasm:table)) (stack-wasm:module-fields module))))
    (format t "    ~a~%" (one-line (stack-wasm:write-wat table)))
    (check "validates" (progn (stack-wasm:validate-module module) t) t)
    (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
           (i (stack-wasm:instantiate engine module)))
      (flet ((call (name &rest args) (stack-wasm:invoke i name args)))
        (check "apply(0, 41): call_ref through the table's init value $inc" (call "apply" 0 41) '(42))
        (check "apply(1, 21): call_ref to $dbl" (call "apply" 1 21) '(42))
        (check "safe(5): no throw" (call "safe" 5) '(5))
        (check "safe(500): thrown two frames down, caught by try_table" (call "safe" 500) '(1500))
        (check "check(500) from Lisp: an uncaught exception, payload kept"
               (handler-case (progn (call "check" 500) :returned)
                 (stack-wasm:wasm-exception (c)
                   (list (type-of c)
                         (eq (stack-wasm:wasm-exception-tag c) (stack-wasm:instance-extern i :tag 0))
                         (stack-wasm:wasm-exception-values c))))
               '(stack-wasm:wasm-exception t (500)))
        (let ((snapshot (stack-wasm:snapshot-instance i)))
          (stack-wasm:write-wasm snapshot :stream (wasm3b-file))
          (format t "~&  saved with snapshot-instance: ~a~%" (file-namestring (wasm3b-file)))
          (let ((again (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                               (stack-wasm:read-wasm (wasm3b-file)))))
            (flet ((call (name &rest args) (first (stack-wasm:invoke again name args))))
              (check "loaded back in Lisp"
                     (format nil "apply(0,41)=~d apply(1,21)=~d safe(5)=~d safe(500)=~d"
                             (call "apply" 0 41) (call "apply" 1 21) (call "safe" 5) (call "safe" 500))
                     (wasm3b-observation)))))
        (demo-wasm3b-runtimes (uiop:native-namestring (wasm3b-file))))))
  (format t "~&~%  The wg-3.0 spec files on the interpreter:~%")
  (let ((files (wasm-protocol/conformance:spec-fixture-files :suite :wg-3.0))
        (failures 0))
    (dolist (file files)
      (let ((report (wasm-protocol/conformance:run-wast file (make-instance 'wasm-backend-lisp:lisp-engine))))
        (incf failures (length (wasm-protocol/conformance:wast-report-failures report)))))
    (check "wg-3.0 files run, failures" (list (length files) failures) (list 87 0))))
