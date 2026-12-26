(defpackage #:harness-demos-rove-env
  (:use #:cl)
  (:export #:run-demos))
(in-package #:harness-demos-rove-env)

(defvar *mismatches* 0)

(defun check (got expected what)
  (unless (equal got expected)
    (incf *mismatches*)
    (format t "  !! MISMATCH ~A: got ~S, expected ~S~%" what got expected)))

(defun run-suite ()
  "The suite with DEMO_GREETING=hello: :PASSED, :FAILED or :NO-SETTER."
  (handler-case
      (if (rove:run :harness-demos-rove-env/suite
                    :style :quiet :env '(("DEMO_GREETING" . "hello")))
          :passed
          :failed)
    (rove:environment-setter-missing (condition)
      (format t "  ~A~%" condition)
      :no-setter)))

(defun run-demos ()
  "Print the tour. T when every result is the expected one."
  (let ((*mismatches* 0))
    (format t "~&rove ~A on ~A ~A~%"
            (asdf:component-version (asdf:find-system "rove"))
            (lisp-implementation-type) (lisp-implementation-version))
    (format t "~%== 1. (rove:run suite :env '((\"DEMO_GREETING\" . \"hello\"))), Rove alone~%")
    (let ((result (run-suite)))
      (format t "  ~S~%" result)
      (check result #+abcl :no-setter #-abcl :passed "Rove alone"))
    (format t "~%== 2. (asdf:load-system \"cl-stack-rove\"), the same call~%")
    (asdf:load-system "harness-demos-rove-env/with-cl-stack-rove")
    (let ((result (run-suite)))
      (format t "  ~S~%" result)
      (check result :passed "with cl-stack-rove"))
    (check (uiop:getenv "DEMO_GREETING") nil "DEMO_GREETING afterwards")
    (format t "  DEMO_GREETING after the run: ~S~%" (uiop:getenv "DEMO_GREETING"))
    (format t "~%~D mismatched.~%" *mismatches*)
    (zerop *mismatches*)))
