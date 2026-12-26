(in-package #:harness-demos-io-socket-server)

(defun version-of (name)
  (or (ignore-errors (asdf:component-version (asdf:find-system name))) "?"))

(defun run-demos ()
  (let ((*checks* 0) (*failures* '()))
    (format t "~&io-socket ~a, io-protocol ~a, cl-stack-ssl ~a, process-protocol ~a, ~a ~a on ~a~%"
            (version-of "io-socket") (version-of "io-protocol") (version-of "cl-stack-ssl")
            (version-of "process-protocol")
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (call-with-tmp
     (lambda ()
       (dolist (demo '(demo-1 demo-2 demo-3 demo-4 demo-5 demo-6 demo-7 demo-8 demo-9 demo-10 demo-11 demo-12))
         (handler-case (funcall demo)
           (error (e)
             (check (format nil "~a ran to the end" demo) nil)
             (note "!! ~a stopped: ~a" demo (describe-condition e)))))))
    (format t "~&~%~72,,,'=a~%~d checks, ~d failed~{~%  FAILED: ~a~}~%"
            "" *checks* (length *failures*) (reverse *failures*))
    (finish-output)
    (null *failures*)))
