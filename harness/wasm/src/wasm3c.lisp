(in-package #:harness-demos-wasm)

;;; 14. WebAssembly 3.0 (wasm-protocol#4): SIMD and relaxed SIMD (#34,
;;; wasm-backend-lisp#11), then the whole frozen wg-3.0 spec set.

(defparameter *wasm3c-wat*
  "(module $simd
  (memory (export \"mem\") 1)
  ;; a = i32x4 1 2 3 4 at 0, b = i32x4 5 6 7 8 at 16
  (data (i32.const 0) \"\\01\\00\\00\\00\\02\\00\\00\\00\\03\\00\\00\\00\\04\\00\\00\\00\"
                      \"\\05\\00\\00\\00\\06\\00\\00\\00\\07\\00\\00\\00\\08\\00\\00\\00\")
  ;; a mutable v128 global: dot adds its products here
  (global $acc (mut v128) (v128.const i32x4 0 0 0 0))
  (func $hsum (param $v v128) (result i32)
    (i32.add (i32.add (i32x4.extract_lane 0 (local.get $v)) (i32x4.extract_lane 1 (local.get $v)))
             (i32.add (i32x4.extract_lane 2 (local.get $v)) (i32x4.extract_lane 3 (local.get $v)))))
  ;; lanes as decimal digits: 1000a + 100b + 10c + d
  (func $digits (param $v v128) (result i32)
    (call $hsum (i32x4.mul (local.get $v) (v128.const i32x4 1000 100 10 1))))
  (func (export \"dot\") (result i32)
    (local $p v128)
    (local.set $p (i32x4.mul (v128.load (i32.const 0)) (v128.load (i32.const 16))))
    (global.set $acc (i32x4.add (global.get $acc) (local.get $p)))
    (call $hsum (local.get $p)))
  (func (export \"acc\") (result i32) (call $hsum (global.get $acc)))
  (func (export \"roots\") (result i32)
    (call $hsum (i32x4.trunc_sat_f32x4_s (f32x4.sqrt (v128.const f32x4 1 4 9 16)))))
  ;; a, its i32 lanes reversed by a byte shuffle
  (func (export \"shuffle\") (result i32)
    (call $digits (i8x16.shuffle 12 13 14 15 8 9 10 11 4 5 6 7 0 1 2 3
                    (v128.load (i32.const 0)) (v128.load (i32.const 0)))))
  ;; b's low bytes picked 6 5 8 7; index 0x80 gives 0 on every profile
  (func (export \"pick\") (result i32)
    (call $digits (i8x16.relaxed_swizzle (v128.load (i32.const 16))
      (v128.const i8x16 4 0x80 0x80 0x80 0 0x80 0x80 0x80 12 0x80 0x80 0x80 8 0x80 0x80 0x80))))
  ;; (1+2^-12)^2 - (1+2^-11): fused 2^-24, unfused 0
  (func (export \"madd\") (result i32)
    (i32x4.extract_lane 0
      (f32x4.relaxed_madd (v128.const i32x4 0x3F800800 0 0 0) (v128.const i32x4 0x3F800800 0 0 0)
                          (v128.const i32x4 0xBF801000 0 0 0))))
  (func (export \"peek\") (param i32) (result i32) (call $hsum (v128.load (local.get 0)))))")

(defun wasm3c-file ()
  (asdf:system-relative-pathname "harness-demos-wasm" "wasm3c.wasm"))

;;; v128 does not cross to JS or wasmtime-py: the hosts call i32 exports only.
(defparameter *wasm3c-node-script*
  "const fs = require('fs');
WebAssembly.instantiate(fs.readFileSync(process.argv[1])).then(({instance}) => {
  const e = instance.exports;
  console.log(`node ${process.version}: acc=${e.acc()} dot=${e.dot()} acc=${e.acc()} roots=${e.roots()} shuffle=${e.shuffle()} pick=${e.pick()}`);
}).catch((error) => { console.error(String(error)); process.exit(1); });")

(defparameter *wasm3c-wasmtime-script*
  "import sys, importlib.metadata, wasmtime
config = wasmtime.Config()
for flag in ('wasm_simd', 'wasm_relaxed_simd'):
    if hasattr(config, flag):
        setattr(config, flag, True)
engine = wasmtime.Engine(config)
store = wasmtime.Store(engine)
e = wasmtime.Instance(store, wasmtime.Module.from_file(engine, sys.argv[1]), []).exports(store)
f = lambda name: e[name](store)
print(f\"wasmtime {importlib.metadata.version('wasmtime')}: acc={f('acc')} dot={f('dot')} acc={f('acc')}\"
      f\" roots={f('roots')} shuffle={f('shuffle')} pick={f('pick')}\")")

(defun wasm3c-observation ()
  "What every runtime prints for the saved module: $acc came in at 140."
  "acc=140 dot=70 acc=210 roots=10 shuffle=4321 pick=6587")

(defun wasm3c-line (instance)
  (flet ((call (name) (first (stack-wasm:invoke instance name nil))))
    (let* ((acc (call "acc")) (dot (call "dot")) (acc2 (call "acc")))
      (format nil "acc=~d dot=~d acc=~d roots=~d shuffle=~d pick=~d"
              acc dot acc2 (call "roots") (call "shuffle") (call "pick")))))

(defun wasm3c-lanes (v128)
  "The i32x4 lanes of V128, an unsigned integer with lane 0 in the low bits."
  (loop for lane below 4 collect (ldb (byte 32 (* 32 lane)) v128)))

(defun demo-wasm3c-runtimes (file)
  (let ((expected (wasm3c-observation))
        (node (find-program "node"))
        (uv (find-program "uv"))
        (wasm-tools (find-program "wasm-tools")))
    (if wasm-tools
        (check "wasm-tools validate exits 0" (run-tool (list wasm-tools "validate" "--features" "all" file)) 0)
        (format t "    wasm-tools not found: skipped~%"))
    (if node
        (multiple-value-bind (code out err) (run-tool (list node "-e" *wasm3c-node-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "node exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    node not found: skipped~%"))
    (if uv
        (multiple-value-bind (code out err)
            (run-tool (list uv "run" "--quiet" "--with" "wasmtime" "python" "-I" "-c" *wasm3c-wasmtime-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "wasmtime exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    uv not found: Wasmtime skipped~%"))))

(defun demo-wasm3c-spec ()
  (format t "~&~%  The frozen wg-3.0 spec files on the interpreter:~%")
  (let ((files (wasm-protocol/conformance:spec-fixture-files :suite :wg-3.0))
        (failures 0) (passed 0) (total 0))
    (dolist (file files)
      (let ((report (wasm-protocol/conformance:run-wast file (make-instance 'wasm-backend-lisp:lisp-engine))))
        (incf failures (length (wasm-protocol/conformance:wast-report-failures report)))
        (dolist (kind (wasm-protocol/conformance:wast-report-kinds report))
          (incf passed (wasm-protocol/conformance:wast-report-passed report kind))
          (incf total (wasm-protocol/conformance:wast-report-total report kind)))))
    (format t "    ~d files, ~d of them simd/ or relaxed-simd/; commands passed ~d of ~d~%"
            (length files)
            (count-if (lambda (f) (search "simd" (namestring f))) files)
            passed total)
    (check "wg-3.0 files run, failures" (list (length files) failures) (list 153 0))))

(defun demo-wasm3c ()
  (section "14. WebAssembly 3.0: SIMD and relaxed SIMD")
  (let ((module (stack-wasm:read-wat *wasm3c-wat*)))
    (format t "    ~a~%" (one-line (stack-wasm:write-wat (find-if (lambda (f) (typep f 'stack-wasm:global))
                                                              (stack-wasm:module-fields module)))))
    (check "validates" (progn (stack-wasm:validate-module module) t) t)
    (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
           (i (stack-wasm:instantiate engine module))
           (acc (stack-wasm:instance-extern i :global 0)))
      (flet ((call (name &rest args) (stack-wasm:invoke i name args)))
        (check "dot(): a . b by v128.load, i32x4.mul, extract_lane" (call "dot") '(70))
        (check "dot() again" (call "dot") '(70))
        (check "acc(): the v128 global's lanes added" (call "acc") '(140))
        (format t "    $acc as Lisp sees it: #x~32,'0x~%" (stack-wasm:global-value acc))
        (check "$acc lanes, i32x4" (wasm3c-lanes (stack-wasm:global-value acc)) '(10 24 42 64))
        (check "roots(): f32x4.sqrt of 1 4 9 16, lanes added" (call "roots") '(10))
        (check "shuffle(): i8x16.shuffle reverses a's lanes" (call "shuffle") '(4321))
        (check "pick(): i8x16.relaxed_swizzle, index 0x80 gives 0" (call "pick") '(6587))
        (check "madd(): f32x4.relaxed_madd, deterministic profile: unfused (fused gives #x33800000)"
               (call "madd") '(0))
        (check "peek(65530): v128.load past the end of memory"
               (handler-case (progn (call "peek" 65530) :returned)
                 (stack-wasm:wasm-memory-out-of-bounds (c) (list (type-of c) (princ-to-string c))))
               '(stack-wasm:wasm-memory-out-of-bounds "out of bounds memory access: func 8, v128.load (body 1)"))
        (let ((snapshot (stack-wasm:snapshot-instance i)))
          (format t "    $acc in the snapshot: ~a~%"
                  (one-line (stack-wasm:write-wat (find-if (lambda (f) (typep f 'stack-wasm:global))
                                                           (stack-wasm:module-fields snapshot)))))
          (stack-wasm:write-wasm snapshot :stream (wasm3c-file))
          (format t "~&  saved with snapshot-instance: ~a~%" (file-namestring (wasm3c-file)))
          (let ((again (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                               (stack-wasm:read-wasm (wasm3c-file)))))
            (check "loaded back in Lisp, $acc kept" (wasm3c-line again) (wasm3c-observation))))
        (demo-wasm3c-runtimes (uiop:native-namestring (wasm3c-file))))))
  (demo-wasm3c-spec))
