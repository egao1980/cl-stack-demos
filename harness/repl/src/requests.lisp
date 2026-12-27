;;;; Section 9: several requests in one image: events the image sends on its
;;;; own, an interrupt that names its request, results kept per connection, and
;;;; what is left on disk afterwards (repl-protocol 0.16.0 and 0.17.0).

(in-package #:harness-demos-repl)

(defun wait-until (function &optional (seconds 5))
  "What FUNCTION returns once it is true, or NIL after SECONDS."
  (loop repeat (* 20 seconds) thereis (funcall function) do (sleep 0.05)))

(defun request-thread (conn code)
  "A thread of this image that evaluates CODE on CONN; joining it gives the result."
  (bt2:make-thread (lambda () (repl-eval conn code)) :name "demo request"))

(defun abort-stop (conn)
  "Leave CONN's innermost debugger level."
  (repl-invoke-restart conn (restart-info-index
                             (find-if (lambda (r) (search "ABORT" (string (restart-info-name r))))
                                      (debugger-state-restarts (repl-debugger-state conn))))))

(defsection 9 "Several requests in one image"
  (let* ((conn (repl-spawn (repl-backend-swank:make-swank-backend)))
         (log (connection-log-file conn)))
    (unwind-protect
         (progn
           (scene "The image tells the client something"
             (let ((events '()))
               (setf (repl-event-listener conn)
                     (lambda (kind data) (when (eq kind :image) (push data events))))
               (note "The name of a function in the image. Code there calls it from any thread.")
               (check (equal (show (repl-image-events conn)) "REPL-PROTOCOL.IMAGE:NOTIFY") "image function")
               (show (repl-eval conn "(progn (sb-thread:make-thread (lambda () (dotimes (i 3) (sleep 0.1) (repl-protocol.image:notify \"step\" (list i :of 3))))) :started)"))
               (note "The evaluation is over. The listener collects what the image's own thread sends:")
               (wait-until (lambda () (= (length events) 3)))
               (check (equal (show (reverse events)) '(("step" (0 :of 3)) ("step" (1 :of 3)) ("step" (2 :of 3))))
                      "three events in order")
               (note "Data that could not be read on this side is an error in the image.")
               (check (stopped-p (show (repl-eval conn "(repl-protocol.image:notify \"bad\" (find-package :cl))")))
                      "bad data stops in the image")
               (abort-stop conn)))
           (scene "An interrupt names its request"
             (let ((older (request-thread conn "(loop (sleep 0.01))"))
                   (newer (request-thread conn "(progn (sleep 1.5) :undisturbed)")))
               (sleep 0.5)
               (note "Two evaluations run. The older one is stopped, by the thread that waits for it:")
               (check (show (repl-interrupt conn :request older)) "the request was running")
               (check (stopped-p (show (bt2:join-thread older))) "the older one stopped")
               (check (equal (values-of (show (bt2:join-thread newer))) '(":UNDISTURBED")) "the newer one finished")
               (abort-stop conn)))
           (scene "An earlier result is still there"
             (let ((result (show (repl-eval conn "(list :first 1)"))))
               (show (repl-eval conn "\"something else\""))
               (check (search "CONS" (inspector-view-title (show (repl-inspect-result conn result))))
                      "the first result"))))
      (repl-disconnect conn :kill t))
    (scene "Nothing is left behind"
      (note "The image is gone, and its log file with it.")
      (check (null (show (probe-file log))) "the log file is gone"))))
