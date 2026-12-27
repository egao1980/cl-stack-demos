;;;; The entry point and the summary.

(in-package #:harness-demos-repl)

(defparameter *backend-systems*
  '("repl-protocol" "repl-backend-swank" "repl-backend-python" "repl-backend-cdp"
    "repl-backend-shell" "repl-backend-powershell"))

(defun version-of (system)
  (let ((found (asdf:find-system system nil)))
    (and found (asdf:component-version found))))

(defun batch-image-p ()
  "True when this image runs with the debugger disabled (sbcl --non-interactive):
it was started to run something and leave, so an exit status is wanted."
  #+sbcl (let ((hook sb-ext:*invoke-debugger-hook*)
               (disabled 'sb-debug::debugger-disabled-hook))
           (and hook
                (or (eq hook disabled)
                    (and (fboundp disabled) (eq hook (fdefinition disabled))))
                t))
  #-sbcl nil)

(defun print-summary (total-seconds)
  (banner "11. Summary")
  (out "  Backends:~%")
  (dolist (system *backend-systems*)
    (out "    ~26a ~a~%" system (or (version-of system) "not found")))
  (out "~%  Sessions:~%")
  (dolist (runtime *runtimes*)
    (cond ((runtime-conn runtime)
           (let ((info (repl-connection-info (runtime-conn runtime))))
             (out "    ~6a ~a~@[ ~a~], ~d capabilities, opened in ~,1f s~%" (runtime-column runtime)
                  (connection-info-implementation info) (connection-info-version info)
                  (length (repl-capabilities (runtime-conn runtime)))
                  (runtime-seconds runtime))))
          ((runtime-reason runtime)
           (out "    ~6a none: ~a~%" (runtime-column runtime) (runtime-reason runtime)))
          (t (out "    ~6a not asked for~%" (runtime-column runtime)))))
  (out "~%  Sections:~%")
  (dolist (entry (reverse *section-results*))
    (destructuring-bind (number title status seconds) entry
      (out "    ~d. ~46a ~(~7a~) ~5,1f s~%" number title status seconds)
      (dolist (skip (reverse *skips*))
        (when (eql (first skip) number)
          (out "         skipped~@[ \"~a\"~]: ~a~%" (second skip) (third skip))))
      (dolist (failure (reverse *failures*))
        (when (eql (first failure) number)
          (out "         FAILED~@[ \"~a\"~]: ~a~%" (second failure) (third failure))))))
  (dolist (label (reverse *mismatches*))
    (out "    MISMATCH: ~a~%" label))
  (let ((ran (count :ran *section-results* :key #'third))
        (skipped (count :skipped *section-results* :key #'third))
        (failed (count :failed *section-results* :key #'third)))
    (out "~%repl-demo finished: ~d section~:p ran, ~d skipped, ~d failed; ~d check~:p, ~d mismatch~:*~[es~;~:;es~]; ~,1f s~%"
         ran skipped failed *checks* (length *mismatches*) total-seconds)))

(defun run-demos (&key (pace 0) only (exit (batch-image-p)))
  "Run the sections (ONLY: a list of their numbers; default all) and print the
summary. PACE is the number of seconds to wait between steps, for a screen
recording. → true when nothing failed. With EXIT (the default under
sbcl --non-interactive) the image then quits with status 0 or 1."
  (check-type pace (real 0))
  (process-backend-uiop:use-uiop-process-backend)
  (setf *checks* 0 *mismatches* '() *failures* '() *skips* '() *section-results* '())
  (let ((*pace* pace)
        (*print-pretty* nil)
        (*scene-cleanup* #'abort-all-stops)
        (start (get-internal-real-time))
        (ok nil))
    (make-workdir)
    (unwind-protect
         (progn
           ;; a library's load message may have left the line open
           (fresh-line)
           (out "~{~a~^, ~} (~a ~a)~%"
                (loop for system in *backend-systems*
                      for version = (version-of system)
                      when version collect (format nil "~a ~a" system version))
                (lisp-implementation-type) (lisp-implementation-version))
           (pause 2)
           (loop for (number title function) in *sections*
                 when (or (null only) (member number only))
                   do (run-section number title function))
           (print-summary (seconds-since start))
           (setf ok (and (null *failures*) (null *mismatches*))))
      (close-runtimes)
      (remove-workdir))
    (when exit
      (uiop:quit (if ok 0 1)))
    ok))
