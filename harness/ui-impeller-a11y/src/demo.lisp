(in-package #:harness-demos-ui-impeller-a11y)

(defun visit ()
  "The whole script, on a private desktop -> the film's stills, oldest first, when one is made."
  (silence-the-log)
  (prog1 (call-with-stage
          (lambda (stage)
            (cost-before stage)
            (put stage :status "Nothing lent yet.")
            (let ((client (start-client stage)))
              (out "~%A client of UI Automation comes: AutoSetFocus is ~:[off~;on~], and its desktop is a private one"
                   (getf client :auto-set-focus))
              (check (and (null (getf client :auto-set-focus))
                          (equal (getf client :desktop) (desktop:thread-desktop-name)))
                     "the client is on the program's desktop with AutoSetFocus off: ~s" client))
            (walk stage)
            (read-and-choose-row stage)
            (change-fields stage)
            (be-refused stage)
            (keep-the-secret stage)
            (read-text stage)
            (lend stage)
            (cost-after stage)
            (reverse (stage-beats stage))))
    (refuse-a-tree)))

(defun play ()
  "The script without pictures, in the Lisp on the private desktop -> its report."
  (with-report () (visit)))

(defun on-private-desktop (form)
  "The value of FORM, a string, in a Lisp on a private desktop, while this one watches that none
of its windows comes to the front here."
  (desktop:private-desktop-value form :systems '("harness-demos-ui-impeller-a11y")
                                      :package '#:harness-demos-ui-impeller-a11y :timeout 300))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

(defparameter *systems* '("ui-backend-impeller" "ui-protocol" "cl-stack-accesskit" "cl-stack-sdl3"
                          "cl-stack-impeller"))

(defun say-watcher ()
  "For after ON-PRIVATE-DESKTOP, which signals an error when a window of the run came to the front."
  (out "~%The watcher on this desktop, during the run and 5 seconds after: no window of ours came to the front."))

(defun stop-on-failure (failed)
  (when failed (error "~d checks failed:~{~%  ~a~}" (length failed) failed))
  (values))

(defun run-demos ()
  "The whole transcript -> the lines and the labels of the checks that failed."
  (let ((report
          (with-report ()
            (out "Systems from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~]."
                 (remove-if-not #'checkout-p *systems*))
            (out "~{~a ~a~^, ~}" (loop for name in *systems*
                                       append (list name (asdf:component-version
                                                          (asdf:find-system name)))))
            (out "~a ~a, ~a" (lisp-implementation-type) (lisp-implementation-version) (software-type))
            (refuse-a-client)
            (let ((play (on-private-desktop "(play)")))
              (setf *lines* (append (reverse (getf play :lines)) *lines*)
                    *failed* (append (reverse (getf play :failed)) *failed*))
              (incf *checks* (getf play :checks)))
            (say-watcher)
            (out "~%~d checks, ~d failed" *checks* (length *failed*)))))
    (values (getf report :lines) (getf report :failed))))

(defun main (&key (path (asdf:system-relative-pathname "harness-demos-ui-impeller-a11y"
                                                       "demo-output.txt")))
  "The demo, printed and written to PATH in UTF-8. Signals an error when a check failed."
  (multiple-value-bind (lines failed) (run-demos)
    (with-open-file (out path :direction :output :if-exists :supersede :external-format :utf-8)
      (format out "~{~a~%~}" lines))
    (stop-on-failure failed)))
