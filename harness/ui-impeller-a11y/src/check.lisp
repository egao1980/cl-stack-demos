(in-package #:harness-demos-ui-impeller-a11y)

;;; The person's check: the front desk in an ordinary window, for somebody with a screen reader.
;;; No client and no screen reader is started here.

(defun nothing-native-p (backend)
  (loop for (nil count) on (backend:impeller-backend-resources backend) by #'cddr
        always (eql count 0)))

(defun person-check (&key (visible t) seconds)
  "Show the front desk until its window is closed, or for SECONDS. With VISIBLE NIL the window
stays hidden, to try the start and the end where a person is at work. An error is reported by
its type alone, since its text could quote what was typed."
  (silence-the-log)
  (let* ((backend (backend:make-impeller-backend :visible visible :width +desk-width+
                                                 :height +height+ :theme *theme*))
         (name "library")
         (asked nil)
         (over nil)
         (watcher (bt:make-thread
                   (lambda ()
                     (loop with end = (and seconds (+ (get-universal-time) seconds))
                           until (or over (and end (>= (get-universal-time) end)))
                           do (when (eq (getf (backend:impeller-accessibility-statistics backend) :state) :active)
                                ;; Kept: closing the window ends the state.
                                (setf asked t))
                              (sleep 1/5))
                     (let ((run (ui:find-ui-run name)))
                       (when run (ui:ui-stop run))))
                   :name "the end of the check")))
    (handler-case (ui:run-ui (make-instance 'desk) :backend backend :name name :agent-access :none)
      (error (condition)
        (out "The check ended with an error of the type ~s." (type-of condition))
        (uiop:quit 1)))
    (setf over t)
    (bt:join-thread watcher)
    (let ((statistics (backend:impeller-accessibility-statistics backend)))
      (out "The window ~:[was hidden and ~;~]is closed~:[, but something native is left~;~]. ~
            Frames drawn: ~d. A screen reader ~:[did not ask~;asked~]; it acted ~d time~:p.~@[ Error: ~a.~]"
           visible (nothing-native-p backend)
           (getf (backend:impeller-frame-statistics backend) :frames)
           asked (getf statistics :requests)
           (let ((condition (getf statistics :error))) (and condition (type-of condition)))))
    (values)))
