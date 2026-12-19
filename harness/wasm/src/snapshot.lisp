(in-package #:harness-demos-wasm)

;;; 11. Save a session: wasm-protocol 0.6.0's snapshot-instance on wasm-backend-lisp
;;; 0.3.0 (wasm-backend-lisp#3). A session built up by calls, Lisp writes and
;;; redefine-fields, saved as a standard .wasm, loaded back and compared, then
;;; checked by wasm-tools, Node and Wasmtime (process-protocol; skipped when missing).

(defparameter *session-wat*
  "(module $session
  (type $v2i (func (result i32)))
  (global $count (export \"count\") (mut i32) (i32.const 0))
  (global $total (export \"total\") (mut i64) (i64.const 0))
  (global $note (export \"note\") (mut externref) (ref.null extern))
  (memory $mem (export \"mem\") 1 4)
  (table $tab (export \"tab\") 4 funcref)
  (elem declare func $seven)
  ;; one more visit: count it, add $n to the total, log $n at 16 + 4 * count
  (func $visit (export \"visit\") (param $n i32) (result i32)
    (global.set $count (i32.add (global.get $count) (i32.const 1)))
    (global.set $total (i64.add (global.get $total) (i64.extend_i32_s (local.get $n))))
    (i32.store (i32.add (i32.const 16) (i32.mul (global.get $count) (i32.const 4))) (local.get $n))
    (global.get $count))
  (func $per (export \"per\") (param $k i32) (result i32)
    (i32.div_u (i32.const 100) (local.get $k)))
  (func $seven (result i32) (i32.const 7))
  (func (export \"set\") (param i32) (table.set $tab (local.get 0) (ref.func $seven)))
  (func (export \"via\") (param i32) (result i32) (call_indirect (type $v2i) (local.get 0))))")

(defparameter *session-redefinitions*
  "(func $seven (result i32) (i32.const 77))
(global $mode (export \"mode\") (mut i32) (i32.const 3))
(func $average (export \"average\") (result i32)
  (i32.wrap_i64 (i64.div_s (global.get $total) (i64.extend_i32_u (global.get $count)))))")

(defun ascii-octets (string)
  (map '(vector (unsigned-byte 8)) #'char-code string))

(defun one-line (wat)
  "WAT with each run of whitespace made one space, none next to a parenthesis."
  (let ((out (make-string-output-stream))
        (space nil)
        (previous nil))
    (loop for ch across (string-trim '(#\Space #\Newline) wat)
          do (cond ((member ch '(#\Space #\Newline #\Tab)) (setf space t))
                   (t (when (and space (char/= ch #\)) (not (eql previous #\()))
                        (write-char #\Space out))
                      (setf space nil
                            previous ch)
                      (write-char ch out))))
    (get-output-stream-string out)))

(defun session-file ()
  (asdf:system-relative-pathname "harness-demos-wasm" "session.wasm"))

(defun build-session (engine)
  "A *session-wat* instance on ENGINE after a session of calls, Lisp writes and redefinitions."
  (let* ((instance (stack-wasm:instantiate engine (stack-wasm:read-wat *session-wat*)))
         (mem (stack-wasm:instance-export instance "mem")))
    (check "visit(5), visit(-3), set(2) (table element 2 := $seven), via(2)"
           (list (stack-wasm:invoke instance "visit" '(5)) (stack-wasm:invoke instance "visit" '(-3))
                 (stack-wasm:invoke instance "set" '(2)) (stack-wasm:invoke instance "via" '(2)))
           '((1) (2) () (7)))
    (stack-wasm:memory-write mem 1000 (ascii-octets "saved from Lisp"))
    (stack-wasm:memory-grow mem 1)
    (stack-wasm:memory-write mem 70000 (ascii-octets "*"))
    (format t "~&  from Lisp: \"saved from Lisp\" at 1000, memory-grow 1, 42 at 70000~%")
    (format t "~&  redefine-fields:~%")
    (indented *session-redefinitions*)
    (stack-wasm:redefine-fields instance *session-redefinitions*)
    (check "via(2) and average() after the redefinition"
           (list (stack-wasm:invoke instance "via" '(2)) (stack-wasm:invoke instance "average" '()))
           '((77) (1)))
    instance))

(defun demo-save-while-stopped (instance)
  (format t "~&~%  Save while a call is stopped: per(0) traps; the handler tries snapshot-instance.~%")
  (let ((seen nil))
    (handler-case
        (handler-bind ((stack-wasm:wasm-trap
                         (lambda (c)
                           (handler-case (stack-wasm:snapshot-instance instance)
                             (stack-wasm:wasm-call-running (refused)
                               (format t "    ~a~%" refused)
                               (setf seen (list (type-of refused)
                                                (and (member (stack-wasm:wasm-stop-call c)
                                                             (stack-wasm:wasm-call-running-calls refused))
                                                     t))))))))
          (stack-wasm:invoke instance "per" '(0)))
      (stack-wasm:wasm-integer-divide-by-zero () nil))
    (check "refused: wasm-call-running, the stopped call among its calls" seen
           '(stack-wasm:wasm-call-running t))
    (check "engine-calls once the trap unwound"
           (stack-wasm:engine-calls (stack-wasm:instance-engine instance)) '())))

(defun snapshot-with-use-null (instance)
  "INSTANCE's snapshot and the (extern-is-$note index) of each value with no
constant form, each printed and taken with use-null."
  (let ((seen '()))
    (values (handler-bind ((stack-wasm:wasm-snapshot-value-error
                             (lambda (c)
                               (format t "    ~a~%    value ~s, taken: use-null~%" c
                                       (stack-wasm:wasm-snapshot-value-error-value c))
                               (push (list (eq (stack-wasm:wasm-snapshot-value-error-extern c)
                                               (stack-wasm:instance-export instance "note"))
                                           (stack-wasm:wasm-snapshot-value-error-index c))
                                     seen)
                               (stack-wasm:use-null c))))
              (stack-wasm:snapshot-instance instance))
            (reverse seen))))

(defun null-ref-p (value)
  (member value '(nil :null)))

(defun session-observation (instance)
  "What session-check.mjs prints for INSTANCE, computed in Lisp (the last three call it)."
  (let* ((mem (stack-wasm:instance-export instance "mem"))
         (log (stack-wasm:memory-read mem 20 8)))
    (flet ((global (name) (stack-wasm:global-value (stack-wasm:instance-export instance name)))
           (i32 (at)
             (let ((u (loop for k below 4 sum (ash (aref log (+ at k)) (* 8 k)))))
               (if (logbitp 31 u) (- u (expt 2 32)) u)))
           (call (name &rest args) (first (stack-wasm:invoke instance name args))))
      (format nil "count=~d total=~d mode=~d log=~d,~d text=~s pages=~d at70000=~d note=~a via(2)=~d visit(10)=~d average=~d"
              (global "count") (global "total") (global "mode") (i32 0) (i32 4)
              (map 'string #'code-char (stack-wasm:memory-read mem 1000 15))
              (stack-wasm:memory-size mem) (aref (stack-wasm:memory-read mem 70000 1) 0)
              (if (null-ref-p (global "note")) "null" "set")
              (call "via" 2) (call "visit" 10) (call "average")))))

;;; External tools, through process-protocol

(defun find-program (name)
  "The file name of the program NAME on PATH (then /opt/homebrew/bin, /usr/local/bin), or NIL."
  (let* ((path (or (stack-process:environment-variable "PATH") ""))
         (directories (append (uiop:split-string path :separator '(#\:))
                              '("/opt/homebrew/bin" "/usr/local/bin"))))
    (dolist (directory directories)
      (when (plusp (length directory))
        (let ((found (probe-file (concatenate 'string directory "/" name))))
          (when (and found (pathname-name found))
            (return (namestring found))))))))

(defun run-tool (command)
  "(values exit-code stdout stderr) of COMMAND, a list of strings; bounded at 300 s."
  (stack-process:run command :output :string :error-output :string :timeout 300))

(defun output-lines (string)
  (remove "" (mapcar (lambda (line) (string-trim '(#\Return #\Space) line))
                     (uiop:split-string string :separator '(#\Newline)))
          :test #'string=))

(defun last-line (string)
  (or (car (last (output-lines string))) ""))

(defparameter *wasmtime-script*
  "import sys, json, importlib.metadata, wasmtime
store = wasmtime.Store()
module = wasmtime.Module.from_file(store.engine, sys.argv[1])
e = wasmtime.Instance(store, module, []).exports(store)
mem = e['mem']
log = [int.from_bytes(bytes(mem.read(store, a, a + 4)), 'little', signed=True) for a in (20, 24)]
text = bytes(mem.read(store, 1000, 1015)).decode()
note = e['note'].value(store)  # a null externref comes back as a Val holding None
note = 'null' if getattr(note, 'value', note) is None else 'set'
print(f\"wasmtime {importlib.metadata.version('wasmtime')}\")
print(f\"count={e['count'].value(store)} total={e['total'].value(store)} mode={e['mode'].value(store)}\"
      f\" log={log[0]},{log[1]} text={json.dumps(text)} pages={mem.size(store)}\"
      f\" at70000={mem.read(store, 70000, 70001)[0]} note={note}\"
      f\" via(2)={e['via'](store, 2)} visit(10)={e['visit'](store, 10)} average={e['average'](store)}\")")

(defun demo-runtimes (file expected)
  (format t "~&~%  Other tools (process-protocol; a missing tool is skipped):~%")
  (let ((wasm-tools (find-program "wasm-tools")))
    (if wasm-tools
        (multiple-value-bind (code out err) (run-tool (list wasm-tools "validate" file))
          (declare (ignore out))
          (format t "    ~a validate session.wasm: exit ~d~@[ ~a~]~%"
                  (last-line (nth-value 1 (run-tool (list wasm-tools "--version")))) code
                  (let ((line (last-line err))) (and (plusp (length line)) line)))
          (check "wasm-tools validate exits 0" code 0))
        (format t "    wasm-tools not found: skipped~%")))
  (let ((node (find-program "node")))
    (if node
        (multiple-value-bind (code out err)
            (run-tool (list node (uiop:native-namestring
                                  (asdf:system-relative-pathname "harness-demos-wasm" "session-check.mjs"))
                            file))
          (format t "    node ~a session-check.mjs: ~a~a~%"
                  (last-line (nth-value 1 (run-tool (list node "--version")))) (last-line out) (last-line err))
          (check "node exits 0 and sees the session as Lisp does" (list code (last-line out)) (list 0 expected)))
        (format t "    node not found: skipped~%")))
  (let ((uv (find-program "uv")))
    (if uv
        (multiple-value-bind (code out err)
            (run-tool (list uv "run" "--quiet" "--with" "wasmtime" "python" "-I" "-c" *wasmtime-script* file))
          (if (and (not (eql code 0)) (search "No module named" err))
              (format t "    wasmtime not installable through uv: skipped~%")
              (progn
                (format t "    ~a (uv run --with wasmtime): ~a~a~%" (first (output-lines out)) (last-line out) (last-line err))
                (check "wasmtime exits 0 and sees the session as Lisp does" (list code (last-line out))
                       (list 0 expected)))))
        (format t "    uv not found: Wasmtime skipped~%"))))

(defun demo-snapshot ()
  (section "11. Save a session as a standard .wasm")
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
         (instance (build-session engine)))
    (check "capabilities" (stack-wasm:engine-capabilities engine)
           '(:fuel :live-frames :step :interrupt :redefine :snapshot))
    (demo-save-while-stopped instance)
    (format t "~&~%  A Lisp object in the mutable externref global $note:~%")
    (setf (stack-wasm:global-value (stack-wasm:instance-export instance "note")) (list :a-lisp-object))
    (multiple-value-bind (snapshot seen) (snapshot-with-use-null instance)
      (check "wasm-snapshot-value-error for $note (extern the global, index NIL)" seen '((t nil)))
      (check "the instance keeps its value"
             (stack-wasm:global-value (stack-wasm:instance-export instance "note")) '(:a-lisp-object))
      (check "the snapshot validates" (progn (stack-wasm:validate-module snapshot) t) t)
      (stack-wasm:write-wasm snapshot :stream (session-file))
      (format t "~&~%  write-wasm to ~a: ~d octets~%" (file-namestring (session-file))
              (with-open-file (in (session-file) :element-type '(unsigned-byte 8)) (file-length in)))
      (format t "~&  The state in the snapshot (globals, memory, table, generated segments):~%")
      (let* ((fields (stack-wasm:module-fields snapshot))
             (generated (nthcdr (length (stack-wasm:module-fields (stack-wasm:instance-module instance)))
                                fields)))
        (dolist (f fields)
          (when (or (typep f '(or stack-wasm:global stack-wasm:memory stack-wasm:table))
                    (member f generated))
            (format t "    ~a~%" (one-line (stack-wasm:write-wat f)))))
        (check "generated segments, appended"
               (mapcar (lambda (f) (string-downcase (type-of f))) generated)
               '("data-segment" "data-segment" "data-segment" "element-segment")))))
  (format t "~&~%  Loaded back: read-wasm, instantiate on a fresh lisp-engine.~%")
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
         (loaded (stack-wasm:instantiate engine (stack-wasm:read-wasm (session-file))))
         (mem (stack-wasm:instance-export loaded "mem")))
    (flet ((global (name) (stack-wasm:global-value (stack-wasm:instance-export loaded name))))
      (check "globals count, total, mode; note null"
             (list (global "count") (global "total") (global "mode") (and (null-ref-p (global "note")) t))
             '(2 2 3 t)))
    (check "memory: pages, the log at 20, the text at 1000, octet 70000"
           (list (stack-wasm:memory-size mem) (coerce (stack-wasm:memory-read mem 20 8) 'list)
                 (map 'string #'code-char (stack-wasm:memory-read mem 1000 15))
                 (aref (stack-wasm:memory-read mem 70000 1) 0))
           '(2 (5 0 0 0 253 255 255 255) "saved from Lisp" 42))
    (let ((expected (session-observation loaded)))
      (check "the loaded session; via(2) runs the redefined $seven, visit(10), the added average()"
             expected
             "count=2 total=2 mode=3 log=5,-3 text=\"saved from Lisp\" pages=2 at70000=42 note=null via(2)=77 visit(10)=3 average=4")
      (demo-runtimes (uiop:native-namestring (session-file)) expected))))
