;;;; Section 8: the same Swank calls against other Lisps' images. What a Lisp's
;;;; Swank backend lacks there is a gap with a reason (repl-protocol 0.13.0,
;;;; repl-capability-gaps); the operation refuses and a fallback still works.

(in-package #:harness-demos-repl)

(defparameter *other-lisps*
  '(("ecl" . "ECL") ("ccl-bin" . "CCL") ("abcl-bin" . "ABCL"))
  "Roswell implementation names of the Lisps this section starts, and their labels.")

(defun roswell-has-p (impl)
  "True when Roswell has IMPL installed."
  (and (program "ros")
       (search (format nil "~a/" impl)
               (uiop:run-program '("ros" "list" "installed") :output :string :ignore-error-status t))))

(defun gap-scene (impl label)
  "Spawn a Swank image of IMPL, print its gaps, show a refused frame eval and
the :THREAD fallback, then close the image."
  (unless (roswell-has-p impl)
    (skip "Roswell has no ~a" impl))
  (let ((conn (show-step `(repl-spawn (repl-backend-swank:make-swank-backend)
                                      :command '("ros" "-L" ,impl "+Q" "run" "--"))
                         (lambda ()
                           (repl-spawn (repl-backend-swank:make-swank-backend)
                                       :command (list "ros" "-L" impl "+Q" "run" "--")
                                       :timeout 600)))))
    (unwind-protect
         (progn
           (check (values-of (show (repl-eval conn "(lisp-implementation-type)")))
                  (format nil "~a: the image evaluates" label))
           (let ((gaps (show (repl-capability-gaps conn) :max 20)))
             (check gaps (format nil "~a: it has gaps" label))
             (check (every (lambda (gap) (not (repl-capability-p conn (car gap)))) gaps)
                    (format nil "~a: a gap is never claimed" label))
             (if (repl-capability-p conn :eval-in-frame)
                 (note "~a evaluates in a frame; its gaps are elsewhere." label)
                 (let ((state (show (repl-eval conn "(let ((cl-user::*order* 42)) (declare (special cl-user::*order*)) (error \"stopped in ~a\" cl-user::*order*))"))))
                   (check (stopped-p state) (format nil "~a: the error is a debugger-state" label))
                   (note "No frame eval in this image: the call refuses (on ECL it used to crash the image).")
                   (show-refusal (repl-eval-in-frame conn 0 "cl-user::*order*"))
                   (note "The fallback: evaluate in the stopped thread, which sees its bindings.")
                   (let ((r (show (repl-eval conn "cl-user::*order*" :thread (debugger-state-thread state)))))
                     (check (equal (values-of r) '("42")) (format nil "~a: the :thread eval sees the binding" label)))
                   (show (repl-invoke-restart conn (restart-info-index (find-if (lambda (r) (search "ABORT" (string (restart-info-name r))))
                                                                                (debugger-state-restarts state)))))))
             (unless (repl-capability-p conn :restart-frame)
               (show-refusal (repl-restart-frame conn 0)))))
      (repl-disconnect conn :kill t))))

(defsection 8 "Other Lisps: capability gaps"
  (note "repl-protocol 0.13.0: what a Lisp's Swank backend lacks is a gap with a reason.")
  (scene "SBCL, the reference: no gaps"
    (show (repl-capability-gaps (session :lisp))))
  (loop for (impl . label) in *other-lisps*
        do (let ((impl impl) (label label))
             (scene (format nil "~a: one image at a time" label)
               (gap-scene impl label)))))
