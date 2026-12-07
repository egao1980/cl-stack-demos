(in-package #:harness-demos-unix-sockets)

(defun run-demos ()
  (let ((*checks* 0) (*failures* '()) (*print-right-margin* 250))
    (format t "~&io-socket ~a, io-protocol ~a, cl-stack-ssl ~a, process-protocol ~a, ~a ~a on ~a ~a~%"
            (version-of "io-socket") (version-of "io-protocol") (version-of "cl-stack-ssl")
            (version-of "process-protocol")
            (lisp-implementation-type) (lisp-implementation-version) (software-type) (software-version))
    (call-with-tmp
     (lambda ()
       (note "socket files go in <tmp>/ = a fresh directory under /tmp (macOS sun_path: 104 octets)")
       (dolist (demo '(demo-1 demo-2 demo-3 demo-4 demo-5 demo-6 demo-7 demo-8))
         (handler-case (funcall demo)
           (error (e)
             (check (format nil "~a ran to the end" demo) nil)
             (note "!! ~a stopped: ~a" demo (describe-condition e)))))))
    (format t "~&~%~72,,,'=a~%~d checks, ~d failed~{~%  FAILED: ~a~}~%"
            "" *checks* (length *failures*) (reverse *failures*))
    (finish-output)
    (null *failures*)))
