;;;; probe.lisp -- what the operating-system side of Miser does on the
;;;; WebAssembly VM. Each probe prints one line: its form and the value or
;;;; the condition. Run under Node on a world that has ASDF and the libraries.

(in-package #:cl-user)

(push #p"/build/miser/build/modules/" miser-ext:*module-directories*)

(defmacro probe (form)
  `(format t "~&~S~%  => ~A~%" ',form
           (handler-case (format nil "~S" (multiple-value-list ,form))
             (error (condition)
               (format nil "~A: ~A" (type-of condition)
                       (substitute #\Space #\Newline (princ-to-string condition)))))))

(probe (lisp-implementation-version))
(probe (list (machine-type) (software-type) (machine-instance)))
(probe (uiop:getenv "HOME"))
(probe (uiop:getenv "PATH"))
(probe (user-homedir-pathname))
(probe (uiop:getcwd))
(probe (integerp (get-universal-time)))
(probe (let ((start (get-internal-real-time))) (sleep 0.05) (>= (- (get-internal-real-time) start) 1)))
(probe (progn (require "miser-thread") t))
(probe (let ((lock (bt:make-lock))) (bt:with-lock-held (lock) :held)))
(probe (bt:join-thread (bt:make-thread (lambda () (+ 1 2)))))
(probe (progn (require "miser-fiber") t))
(probe (progn (require "miser-socket") t))
(probe (uiop:run-program '("echo" "hi") :output :string))
(probe (with-open-file (out "/tmp/probe.txt" :direction :output :if-exists :supersede)
         (write-line "written" out)))
(probe (with-open-file (in "/tmp/probe.txt") (read-line in)))
(probe (json-protocol:encode (json-protocol:decode "{\"a\": [1, 2.5, null, true]}")))
(probe (expt 2 200))
(probe (float (/ 1 3) 1d0))
(probe (string-upcase "straße π"))
