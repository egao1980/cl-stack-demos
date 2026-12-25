(in-package #:harness-demos-process-inherit)

;;;; process-backend-uiop 0.7.0 (process-backend-uiop#62): :inherit for
;;;; :input / :output / :error-output. The child gets this process's own
;;;; descriptor, so a terminal stays a terminal ($EDITOR, a pager).

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok~]~10t~a~%" ok label)
  (finish-output))

(defun section (title)
  (format t "== ~a~%" title)
  (finish-output))

(defun show (label value)
  (format t "  ~a~%    -> ~s~%" label value)
  (finish-output))

(defparameter *tty-probe* '("sh" "-c" "if [ -t 0 ]; then echo TTY; else echo NOTTY; fi"))

(defun probe (input)
  (string-trim '(#\Newline #\Return)
               (nth-value 1 (proc:run *tty-probe* :input input :output :string))))

(defun section-capability ()
  (section "1. The capability")
  (check "supports-p :inherit-stdio" (proc:supports-p :inherit-stdio)))

(defun section-output ()
  (section "2. :output :inherit writes straight to this process's stdout")
  (multiple-value-bind (code out err)
      (proc:run '("sh" "-c" "echo '    (the child, on our own stdout)'") :output :inherit)
    (finish-output)
    (show "run :output :inherit -> exit, stdout, stderr" (list code out err))
    (check "exit 0, nothing captured: stdout is NIL" (and (eql 0 code) (null out))))
  (let ((h (proc:launch '("true") :input :inherit :output :inherit :error-output :inherit)))
    (proc:wait h)
    (check "launch: the handle has no streams for inherited stdio"
           (and (null (proc:stdin h)) (null (proc:stdout h)) (null (proc:stderr h))))))

(defun section-terminal ()
  (section "3. :input :inherit keeps a terminal a terminal")
  (let ((parent (probe :inherit))
        (piped (probe nil)))
    (show "[ -t 0 ] with :input :inherit" parent)
    (show "[ -t 0 ] with :input nil (control)" piped)
    (check "run under script(1): the child sees our pty as its stdin" (equal "TTY" parent))
    (check "control: no :inherit, no terminal" (equal "NOTTY" piped))))

(defun section-failures ()
  (section "4. Failures")
  (let ((c (handler-case (proc:run '("true") :input :inherit :process-group t)
             (proc:process-group-error (c) c))))
    (show ":process-group t with :input :inherit" (princ-to-string c))
    (check "a child sharing our terminal cannot lead its own group: process-group-error"
           (typep c 'proc:process-group-error)))
  (let ((timeouts 0))
    (multiple-value-bind (code out)
        (handler-bind ((proc:process-timeout-error
                         (lambda (c)
                           (incf timeouts)
                           (format t "  timeout after ~as: continue~%" (proc:process-timeout-error-timeout c))
                           (finish-output)
                           (continue c))))
          (proc:run '("sh" "-c" "sleep 2; echo '    (the slow child, on our own stdout)'")
                    :output :inherit :timeout 1))
      (finish-output)
      (show "slow child, :timeout 1, continue -> exit, stdout" (list code out))
      (check "the continue restart waits again; the child finishes on our stdout"
             (and (eql 0 code) (null out) (plusp timeouts))))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (format t "~a ~a on ~a, process-protocol ~a, process-backend-uiop ~a~%"
          (lisp-implementation-type) (lisp-implementation-version) (software-type)
          (asdf:component-version (asdf:find-system "process-protocol"))
          (asdf:component-version (asdf:find-system "process-backend-uiop")))
  (section-capability)
  (section-output)
  (section-terminal)
  (section-failures)
  (format t "~%~d checks, ~d mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
