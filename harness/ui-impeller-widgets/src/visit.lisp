(in-package #:harness-demos-ui-impeller-widgets)

;;; Another thread beside the UI thread -------------------------------------------

(defun linger (visit seconds)
  "The visitor's thread: let the UI thread show what there is for SECONDS of the film."
  (setf (visit-seconds visit) seconds)
  (bt:wait-on-semaphore (visit-seen visit)))

(defun call-beside (stage function)
  "Call FUNCTION with a VISIT on a thread of its own while this one, the UI thread, makes the
turns of STAGE. -> its value; an error of it is signalled here."
  (let* ((visit (make-instance 'visit))
         (value nil)
         (failure nil)
         (thread (bt:make-thread (lambda ()
                                   (handler-case (setf value (funcall function visit))
                                     (error (condition) (setf failure condition))))
                                 :name "agent")))
    (loop while (bt:thread-alive-p thread)
          do (settle stage)
             (if (visit-seconds visit)
                 (let ((seconds (shiftf (visit-seconds visit) nil)))
                   (pause stage seconds)
                   (bt:signal-semaphore (visit-seen visit)))
                 (ui:backend-wait (stage-backend stage) (stage-run stage) 1/50)))
    (settle stage)
    (when failure (error failure))
    value))
