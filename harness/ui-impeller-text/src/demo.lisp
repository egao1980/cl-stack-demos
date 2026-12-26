(in-package #:harness-demos-ui-impeller-text)

(defun play ()
  "The whole script on one form."
  (with-stage (stage (make-instance 'order) :rules (order-rules) :name "order"
                                            :agent-access (agent-policy))
    (typing stage)
    (selecting stage)
    (moving-by-word stage)
    (both-directions stage)
    (composing stage)
    (own-chord stage)
    (undoing stage)
    (number-and-city stage)
    (secret stage)
    (agent stage)))

(defclass refusal-log () () (:documentation "A log backend that prints refusals without the time."))

(defmethod log:backend-log ((backend refusal-log) level logger-name message
                            &key fields layout format)
  (declare (ignore logger-name layout format))
  (out "  log ~(~a~): ~a ~s" level message fields))

(defun quiet-log ()
  "Only refusals are logged, on every thread."
  (setf log:*log-backend* (make-instance 'refusal-log)
        log:*log-async* nil
        log:*log-level* :warn))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

(defparameter *systems* '("ui-backend-impeller" "ui-protocol" "cl-stack-sdl3" "cl-stack-impeller"))

(defun run-demos ()
  "The script without pictures. -> true when no check failed."
  (setf *checks* 0 *mismatches* 0)
  (quiet-log)
  (let ((*package* (find-package '#:common-lisp-user))
        (*print-pretty* nil))
    (out "Systems from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~]."
         (remove-if-not #'checkout-p *systems*))
    (out "~{~a ~a~^, ~}" (loop for name in *systems*
                               append (list name (asdf:component-version
                                                  (asdf:find-system name)))))
    (out "~a ~a, ~a" (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (out "| is the caret, ^ the other end of a selection, ~a a line break." (code-char #x21B5))
    (out "Every key, text and composition is a scripted SDL event; no input method took part.")
    (play)
    (out "~%~d checks, ~d mismatches" *checks* *mismatches*)
    (zerop *mismatches*)))

(defun main (&key (path (asdf:system-relative-pathname "harness-demos-ui-impeller-text"
                                                       "demo-output.txt")))
  "RUN-DEMOS, written to PATH in UTF-8 and printed. Returns normally when every check held, and
signals an error otherwise."
  (with-open-file (*transcript* path :direction :output :if-exists :supersede
                                     :external-format :utf-8)
    (run-demos))
  (stop-on-mismatch)
  (values))
