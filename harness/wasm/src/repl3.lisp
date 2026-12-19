(in-package #:harness-demos-wasm)

;;; 16. REPL values for WebAssembly 3.0: repl-backend-wasm 0.3.0
;;; (repl-backend-wasm#6) on wasm-protocol 0.16.0's VALUE-CONSTANT. A value wasm
;;; can build again prints as the WAT that builds it, on one line, and reads back;
;;; one it cannot (a cycle, a shared object, an exception, a host object) prints as
;;; a ;; comment that runs nothing.

(defparameter *repl3-module*
  "(module
  (import \"env\" \"host\" (func $host (result externref)))
  (type $point (struct (field $x i32) (field $y i32)))
  (type $line (struct (field $from (ref $point)) (field $to (ref $point))))
  (type $node (struct (field $v i32) (field $next (mut (ref null $node)))))
  (type $bytes (array (mut i8)))
  (type $points (array (ref $point)))
  (tag $oops (param i32))
  (global $keep (mut (ref null $node)) (ref.null $node))
  ;; a one-node list whose next is itself
  (func $cycle (result (ref $node))
    (local $n (ref null $node))
    (local.set $n (struct.new $node (i32.const 1) (ref.null $node)))
    (struct.set $node $next (local.get $n) (local.get $n))
    (ref.as_non_null (local.get $n)))
  ;; throws $oops 7 and hands back the caught exception
  (func $catch (result exnref)
    (block $h (result exnref)
      (try_table (catch_all_ref $h) (throw $oops (i32.const 7)))
      (ref.null exn)))
  (func $len (param $l (ref $line)) (result i32)
    (i32.sub (struct.get $point $x (struct.get $line $to (local.get $l)))
             (struct.get $point $x (struct.get $line $from (local.get $l)))))
  (func $boom (param $p (ref $point)) (result i32) (unreachable)))")

(defun repl3-backend ()
  (repl-backend-wasm:make-wasm-backend
   :module *repl3-module*
   :imports `(("env" . (("host" . ,(stack-wasm:make-host-function
                                   '(() (:externref))
                                   (lambda () (list :lisp-object 42))
                                   :name "host")))))))

(defun demo-repl3 ()
  (section (format nil "16. REPL values for WebAssembly 3.0: repl-backend-wasm ~a, wasm-protocol ~a"
                   (asdf:component-version (asdf:find-system "repl-backend-wasm"))
                   (asdf:component-version (asdf:find-system "wasm-protocol"))))
  (let ((w (stack-repl:repl-spawn (repl3-backend))))
    (unwind-protect
         (progn
           (format t "~&~% Values wasm can build again print as the WAT that builds them:~%")
           (check "v128 (any shape prints as i32x4 lanes)"
                  (values-of (repl-in w "(v128.const i16x8 1 2 3 4 5 6 7 8)"))
                  '("(v128.const i32x4 0x20001 0x40003 0x60005 0x80007)"))
           (let ((line "(struct.new $line (struct.new $point (i32.const 1) (i32.const 2)) (struct.new $point (i32.const 4) (i32.const 6)))"))
             (check "a tree of structs" (values-of (repl-in w line)) (list line))
             (check "it reads back: pasted into a call"
                    (values-of (repl-in w (format nil "(call $len ~a)" line)))
                    '("(i32.const 3)")))
           (check "a packed i8 array (stored bits)"
                  (values-of (repl-in w "(array.new_fixed $bytes 3 (i32.const 104) (i32.const 105) (i32.const -1))"))
                  '("(array.new_fixed $bytes 3 (i32.const 104) (i32.const 105) (i32.const 255))"))
           (check "i31 and a struct as externref"
                  (values-of (repl-in w "(ref.i31 (i32.const -5)) (extern.convert_any (struct.new $point (i32.const 1) (i32.const 2)))"))
                  '("(ref.i31 (i32.const -5))" "(extern.convert_any (struct.new $point (i32.const 1) (i32.const 2)))"))
           (check "typed nulls" (values-of (repl-in w "(ref.null $point) (ref.null exn)"))
                  '("(ref.null $point)" "(ref.null exn)"))
           (format t "~&~% Values it cannot build print as ;; comments:~%")
           (let ((cycle (first (values-of (repl-in w "(call $cycle)")))))
             (check "a cycle" cycle ";; (ref $node) struct (i32.const 1) <struct $node>")
             (check "pasted back, it runs nothing" (values-of (repl-in w cycle)) '()))
           (check "one struct shared by every element"
                  (values-of (repl-in w "(array.new $points (struct.new $point (i32.const 0) (i32.const 0)) (i32.const 2))"))
                  '(";; (ref $points) array 2 (struct.new $point (i32.const 0) (i32.const 0)) (struct.new $point (i32.const 0) (i32.const 0))"))
           (check "a caught exception" (values-of (repl-in w "(call $catch)")) '(";; exn $oops (i32.const 7)"))
           (check "a Lisp object as externref" (values-of (repl-in w "(call $host)"))
                  '(";; (ref extern) host (:LISP-OBJECT 42)"))
           (format t "~&~% To keep such a value, store it in wasm and use it from there:~%")
           (check "keep" (values-of (repl-in w "(global.set $keep (call $cycle))")) '())
           (check "use" (values-of (repl-in w "(struct.get $node $v (struct.get $node $next (global.get $keep)))"))
                  '("(i32.const 1)"))
           (check "arglist types print through write-wat" (stack-repl:repl-arglist w "$len")
                  "(param $l (ref $line)) (result i32)")
           (format t "~&~% Frame locals print the same way:~%")
           (let ((stop (repl-in w "(call $boom (struct.new $point (i32.const 3) (i32.const 4)))")))
             (check "local $p" (mapcar (lambda (l) (list (stack-repl:frame-local-name l) (stack-repl:frame-local-value l)))
                                      (stack-repl:repl-frame-locals w 0))
                    '(("$p" "(struct.new $point (i32.const 3) (i32.const 4))")))
             (check "abort" (stack-repl:eval-result-aborted-p
                             (stack-repl:repl-invoke-restart w (restart-no stop "ABORT")))
                    t))
           (format t "~&~% Failure path: the kept cycle has no constant form, so a save stops on it:~%")
           (let* ((seen nil)
                  (octets (handler-bind ((stack-wasm:wasm-snapshot-value-error
                                           (lambda (c)
                                             (setf seen (princ-to-string c))
                                             (format t "  ~a~%    -> USE-NULL~%" c)
                                             (stack-wasm:use-null c))))
                            (repl-backend-wasm:save-session w nil))))
             (check "wasm-snapshot-value-error" (and seen (search "no constant form for a value: global 0" seen)) 0)
             (check "saved with $keep as ref.null" (and (plusp (length octets)) t) t)))
      (stack-repl:repl-disconnect w))))
