;;;; WAT mode of cl-stack-micro (#33, #34), with a scripted model: the
;;;; replies are annotated WebAssembly text run in a live wasm session; a trap
;;;; is fixed in place and its frame run again; the session is saved as a
;;;; standard .wasm, resumed from it, and run by Node.

(in-package #:harness-demos-micro)

(defparameter *wat-replies*
  (list
   (list ";; three scores at address 0, as i32
(data (i32.const 0) \"\\05\\00\\00\\00\\07\\00\\00\\00\\0c\\00\\00\\00\")
;; sum of the first $n i32s from address 0
(func $sum (param $n i32) (result i32) (local $i i32) (local $s i32)
  (block $done
    (loop $next
      (br_if $done (i32.ge_u (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s)
                             (i32.load (i32.shl (local.get $i) (i32.const 2)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $next)))
  (local.get $s))
;; mean of the first $n scores
(func $mean (param $n i32) (result i32)
  (i32.div_s (call $sum (local.get $n)) (local.get $n)))
(call $mean (i32.const 3))"
         :thinking "Scores go in memory as i32s. Sum them in a loop, then divide by the count.")
   ";; tell the user
(data (i32.const 64) \"mean of 5 7 12: \")
(call $print (i32.const 64) (i32.const 16))
(call $print_i32 (call $mean (i32.const 3)))
(data (i32.const 96) \"\\n\")
(call $print (i32.const 96) (i32.const 1))"
   ""
   ;; turn 2
   (list "(call $mean (i32.const 0))"
         :thinking "No scores: n is 0. Try it and see what the function does.")
   ";; which frame divides by zero, and with what
(frame-locals 0)"
   ";; no scores: the mean is 0; export it for other runtimes
(func $mean (param $n i32) (result i32)
  (if (result i32) (i32.eqz (local.get $n))
    (then (i32.const 0))
    (else (i32.div_s (call $sum (local.get $n)) (local.get $n)))))
(export \"mean\" (func $mean))"
   ";; frame 0 is $mean: run it again with the new body
(restart-frame 0)"
   "(call $mean (i32.const 3))"
   "")
  "The scripted model's replies: turn 1 (mean, printed), turn 2 (a trap, a fix,
the frame again).")

(defparameter +node-script+
  "const fs = require('fs');
const bytes = fs.readFileSync(process.argv[2]);
const stub = new Proxy({}, { get: () => () => 0 });
WebAssembly.instantiate(bytes, { micro: stub, host: stub }).then(({ instance }) => {
  console.log('node ' + process.version + ': mean(3) = ' + instance.exports.mean(3) +
              ', mean(0) = ' + instance.exports.mean(0));
});"
  "Node loads the saved session and calls the exported $mean.")

(defun run-node (wasm)
  (handler-case
      (let ((script (merge-pathnames "run-saved.js" (uiop:pathname-directory-pathname wasm))))
        (with-open-file (out script :direction :output :if-exists :supersede)
          (write-string +node-script+ out))
        (multiple-value-bind (out err code)
            (uiop:run-program (list "node" (namestring script) (namestring wasm))
                              :output :string :error-output :string :ignore-error-status t)
          (format t "~a~@[~a~]~@[exit ~d~%~]" out (and (plusp (length err)) err) (and (/= code 0) code))))
    (error (e) (format t "; node did not run: ~a~%" e))))

(defun run-wat (&key (directory (merge-pathnames (format nil "micro-wat-~36r/" (random (expt 36 6) (make-random-state t)))
                                                  (uiop:temporary-directory))))
  "Two scripted turns in WAT mode with --save, then --resume from
session.wasm, then Node on the same file: the screen first, then the model's
side."
  (format t "cl-stack-micro ~a, repl-backend-wasm ~a, wasm-protocol ~a on ~a ~a~%"
          (asdf:component-version (asdf:find-system "cl-stack-micro"))
          (asdf:component-version (asdf:find-system "repl-backend-wasm"))
          (asdf:component-version (asdf:find-system "wasm-protocol"))
          (lisp-implementation-type) (lisp-implementation-version))
  (unwind-protect
       (progn
         (banner "The user's screen")
         (micro:with-session (s :model (micro:make-scripted-model *wat-replies*)
                                :directory directory :language :wat :save-p t
                                :output-hook (gutter-writer *standard-output*)
                                :display-hook (screen-writer *standard-output*))
           (format t "~%> the mean of the scores 5, 7 and 12~%")
           (format t "run-prompt => ~s~%" (micro:run-prompt s "the mean of the scores 5, 7 and 12"))
           (format t "~%> and the mean of no scores?~%")
           (format t "run-prompt => ~s~%" (micro:run-prompt s "and the mean of no scores?"))
           (banner "What the model got back")
           (model-view s)
           (banner "The log, session.wat (first lines)")
           (with-open-file (in (micro:session-log-path s))
             (loop repeat 24 for line = (read-line in nil) while line do (write-line line))))
         (let ((wasm (merge-pathnames "session.wasm" directory)))
           (banner "session.wasm")
           (format t "~d bytes; header ~{~2,'0x~^ ~}~%" (with-open-file (in wasm :element-type '(unsigned-byte 8)) (file-length in))
                   (with-open-file (in wasm :element-type '(unsigned-byte 8))
                     (loop repeat 8 collect (read-byte in))))
           (banner "--resume from session.wasm")
           (micro:with-session (s :model (micro:make-scripted-model '()) :directory directory
                                  :language :wat :resume t)
             (format t "system prompt kept: ~a~%" (if (equal micro:+wat-system-prompt+ (micro:image-system s)) "yes" "no"))
             (dolist (code '("(call $mean (i32.const 3))" "(call $mean (i32.const 0))" "(documentation $mean)" "(call $history_length)"))
               (format t "~&!~a~%~a~%" code (micro:run-user-code s code))))
           (banner "Node runs the saved session")
           (run-node wasm)))
    (uiop:delete-directory-tree (uiop:ensure-directory-pathname directory)
                                :validate t :if-does-not-exist :ignore)))
