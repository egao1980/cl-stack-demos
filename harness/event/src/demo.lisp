(in-package #:harness-demos-event)

(defun run-demos ()
  "Let the loaded backend supply a loop for each synchronous call."
  (let ((answer (promises:run-promise
                 (lambda ()
                   (promises:defer-promise event-protocol:*event-loop*
                                           (lambda () (+ 20 22)))))))
    (assert (= answer 42))
    (format t "~&Deferred sum = ~D~%" answer))
  (let ((reply (promises:await
                (lambda (resolve reject)
                  (declare (ignore reject))
                  (event-protocol:defer event-protocol:*event-backend*
                                        event-protocol:*event-loop*
                                        (lambda () (funcall resolve :ready)))))))
    (assert (eq reply :ready))
    (format t "Starter returned ~S~%" reply))
  (multiple-value-bind (promise resolve) (promises:make-promise)
    (funcall resolve :done)
    (let ((reply (promises:await promise)))
      (assert (eq reply :done))
      (format t "Existing promise returned ~S~%" reply)))
  t)
