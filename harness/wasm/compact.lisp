;;;; Run with cl-repo run -- sbcl --script compact.lisp
(require :asdf)
(asdf:load-system "wasm-backend-lisp")

(defpackage #:harness-demos-wasm/compact (:use #:cl))
(in-package #:harness-demos-wasm/compact)

(defun exercise (module)
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compact))
         (app (stack-wasm:instantiate engine module))
         (saved (stack-wasm:instance-export app "inc"))
         (seen nil))
    (assert (equal '(4) (stack-wasm:invoke app saved '(3))))
    (assert (plusp (getf (wasm-backend-lisp:execution-statistics engine) :compact-dispatches)))
    (let* ((body (stack-wasm:func-body (first (stack-wasm:module-funcs module))))
           (bp (stack-wasm:add-breakpoint saved (first body))))
      (unwind-protect
           (handler-bind
               ((stack-wasm:wasm-breakpoint-reached
                  (lambda (stop)
                    (let* ((call (stack-wasm:wasm-stop-call stop))
                           (frame (first (stack-wasm:call-frames call))))
                      (setf seen (list (stack-wasm:instruction-op (stack-wasm:frame-instruction frame))
                                       (stack-wasm:frame-path frame)))
                      (stack-wasm:eval-in-frame frame "(local.set 0 (i32.const 12))")
                      (stack-wasm:redefine-fields
                       app "(func $inc (param $x i32) (result i32) local.get $x i32.const 10 i32.add)")))))
             ;; The current activation still adds one.
             (assert (equal '(13) (stack-wasm:invoke app saved '(3)))))
        (stack-wasm:remove-breakpoint bp)))
    (assert (equal '(:local.get (:body 0)) seen))
    (assert (eq saved (stack-wasm:instance-export app "inc")))
    (assert (equal '(17) (stack-wasm:invoke app saved '(7))))
    (let* ((image (stack-wasm:write-wasm (stack-wasm:snapshot-instance app)))
           (restored (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                             (stack-wasm:read-wasm image))))
      (assert (equal '(17) (stack-wasm:invoke restored "inc" '(7)))))
    (format t "Stopped at ~S. Edited argument to 12. Old body returned 13, saved export and restored snapshot map 7 to 17.~%" seen)))

(let* ((source (stack-wasm:read-wat
                "(module (func $inc (export \"inc\") (param $x i32) (result i32)
                            local.get $x i32.const 1 i32.add))"))
       (bytes (stack-wasm:write-wasm source))
       (compact (wasm-backend-lisp:compact-module source))
       (packed (wasm-backend-lisp:compact-module (stack-wasm:read-wasm bytes :compact t))))
  (assert (equalp bytes (stack-wasm:write-wasm compact)))
  (assert (equalp bytes (stack-wasm:write-wasm packed)))
  (format t "wasm-backend-lisp ~A. Both WAT and direct binary round trips matched.~%"
          (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (exercise compact)
  (exercise packed)
  (assert (equalp bytes (stack-wasm:write-wasm source)))
  (assert (equalp bytes (stack-wasm:write-wasm compact)))
  (assert (equalp bytes (stack-wasm:write-wasm packed))))
