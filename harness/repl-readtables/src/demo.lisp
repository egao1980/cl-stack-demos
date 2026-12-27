(in-package #:harness-demos-repl-readtables)

;;;; An editor sends one function of a file to a running image. The file is
;;;; written in a syntax where [a b] makes a list, so the image has to read the
;;;; function with the file's readtable.

(defparameter *setup*
  "(defpackage :prices (:use :cl))
   (in-package :prices)
   (defvar *net* 100)
   (defun bracket-readtable ()
     (let ((table (copy-readtable nil)))
       (set-macro-character #\\[ (lambda (stream char)
                                  (declare (ignore char))
                                  (cons 'list (read-delimited-list #\\] stream t)))
                            nil table)
       (set-syntax-from-char #\\] #\\) table)
       table))"
  "What the image already has: the package and the syntax.")

(defparameter *function* "(defun quote-lines () [*net* (* 2 *net*)])"
  "The function under the cursor.")

(defvar *failures*)

(defun check (label ok)
  (format t "  ~:[MISMATCH~;ok      ~]  ~a~%" ok label)
  (unless ok (incf *failures*)))

(defun evaluated (conn code)
  "The printed values of CODE in the image, or the condition that stopped it."
  (let ((result (repl-eval conn code :package "PRICES")))
    (if (typep result 'debugger-state)
        (prog1 (debugger-state-condition result)
          (abort-stop conn result))
        (eval-result-values result))))

(defun abort-stop (conn state)
  "Leave the debugger level STATE by its ABORT restart."
  (repl-invoke-restart conn (position "ABORT" (debugger-state-restarts state)
                                      :key #'restart-info-name :test #'search)))

(defun compile-function (conn &rest options)
  (let ((result (apply #'repl-compile-string conn *function* :package "PRICES" options)))
    (format t "~&(repl-compile-string conn ~s :package \"PRICES\"~{ ~s~})~%  -> ~a~%"
            *function* options result)
    result))

(defun session (name backend)
  (format t "~&~%== ~a~%" name)
  (let ((conn (repl-spawn backend)))
    (unwind-protect
         (progn
           (repl-eval conn *setup*)
           (compile-function conn)
           (let ((answer (evaluated conn "(quote-lines)")))
             (format t "  (quote-lines) -> ~a~%" answer)
             (check "with the standard readtable the function is broken" (stringp answer)))
           (compile-function conn :readtable "(bracket-readtable)")
           (let ((answer (evaluated conn "(quote-lines)")))
             (format t "  (quote-lines) -> ~a~%" answer)
             (check "with the file's readtable it returns the list" (equal answer '("(100 200)"))))
           (check "the image reads as before" (equal (evaluated conn "(length '(a [b))") '("2")))
           (let ((state (compile-function conn :readtable "*net*")))
             (check "a form that gives no readtable stops in the image"
                    (typep state 'debugger-state))
             (abort-stop conn state))
           (check "after ABORT the good definition is still there"
                  (equal (evaluated conn "(quote-lines)") '("(100 200)"))))
      (repl-disconnect conn :kill t))))

(defun run-demos ()
  (process-backend-uiop:use-uiop-process-backend)
  (let ((*failures* 0))
    (format t "~&repl-protocol ~a~%" (asdf:component-version (asdf:find-system "repl-protocol")))
    (session "Slynk" (repl-backend-slynk:make-slynk-backend))
    (session "Swank" (repl-backend-swank:make-swank-backend))
    (format t "~&~%~d mismatches~%" *failures*)
    (zerop *failures*)))
