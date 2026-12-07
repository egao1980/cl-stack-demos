(in-package #:harness-demos-x509)

(defun version-of (name)
  (or (ignore-errors (asdf:component-version (asdf:find-system name))) "?"))

(defun run-demos ()
  (let ((*checks* 0) (*failures* '()) (*keys* '())
        (cp:*crypto-backend* (crypto-backend-openssl:make-openssl-crypto-backend)))
    (format t "~&crypto-protocol ~a, crypto-backend-openssl ~a, crypto-backend-ironclad ~a, io-socket ~a, cl-stack-ssl ~a, ~a ~a on ~a~%"
            (version-of "crypto-protocol") (version-of "crypto-backend-openssl")
            (version-of "crypto-backend-ironclad") (version-of "io-socket")
            (version-of "cl-stack-ssl")
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (format t "*crypto-backend* = ~a; files go to <tmp>, removed at the end~%"
            cp:*crypto-backend*)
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
