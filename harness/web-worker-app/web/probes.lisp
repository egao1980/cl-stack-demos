;;;; probes.lisp -- Two known defects, met on purpose on the real bridge (node-test.js
;;;; calls these; the browser's world does not have them).

(defpackage #:web-worker-probes
  (:use #:cl)
  (:local-nicknames (#:bridge #:js-bridge-protocol)
                    (#:event #:event-protocol)
                    (#:worker #:cl-stack-web-worker))
  (:export #:canceled-timer #:empty-environ))
(in-package #:web-worker-probes)

(defun canceled-timer (milliseconds)
  "js-bridge-protocol#2: set a timer whose bridge comes from the restart USE-VALUE of
NO-JS-BRIDGE, and cancel it. Return how many calls Lisp still has pending."
  (let* ((real bridge:*js-bridge*)
         (before (length (bridge:pending-calls :bridge real)))
         (bridge:*js-bridge* nil)
         (backend (worker:make-worker-event-backend))
         (loop (event:make-event-loop backend))
         (timer (handler-bind ((bridge:no-js-bridge
                                 (lambda (condition) (use-value real condition))))
                  (event:sleep* backend loop (/ (parse-integer milliseconds) 1000)
                                :callback (lambda () (format t "the canceled timer rang~%"))))))
    (event:cancel backend timer)
    (format nil "~d" (- (length (bridge:pending-calls :bridge real)) before))))

(defun empty-environ (file)
  "cl-stack-config#22: the greeting of FILE when the process environment has another one
and :ENVIRON is empty; plain, and as the facade calls it."
  (setf (uiop:getenv "APP_GREETING") "from the process environment")
  (flet ((greeting (&rest arguments)
           (handler-case
               (cl-stack-config:get-string
                (apply #'cl-stack-config:load-config file :environ '() arguments)
                "greeting")
             (cl-stack-config:config-error (condition)
               (princ-to-string condition)))))
    (format nil "~a|~a|~a" (uiop:getenv "APP_GREETING") (greeting) (greeting :env nil))))
