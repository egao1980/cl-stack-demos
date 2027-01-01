(in-package #:web-worker-drawn-ui)

;;; The application: a program of ui-protocol's gallery on the canvas "main". The programs are
;;; those that the desktop backends show; nothing here or there knows of a browser.

(defvar *backend* nil "The backend of the run that shows.")
(defvar *thread* nil "Its thread.")

(defun object (&rest keys-and-values)
  "A JSON object."
  (let ((object (make-hash-table :test 'equal)))
    (loop for (key value) on keys-and-values by #'cddr
          do (setf (gethash key object) value))
    object))

(defun run ()
  (and *backend* (html:html-backend-run *backend*)))

(defun end-run ()
  "End the run that shows, if there is one, and wait for its thread."
  (let ((run (run)))
    (when (and run (ui:ui-run-live-p run))
      (ui:ui-stop run)
      (threads:join-thread *thread*))))

(bridge:define-operation "programs" (arguments)
  (declare (ignore arguments))
  (map 'vector #'string-downcase
       (append (gallery:gallery-names :all t) '(:vocabulary :selection))))

(bridge:define-operation "end" (arguments)
  (declare (ignore arguments))
  (end-run)
  t)

(bridge:define-operation "run" (arguments)
  (let ((name (intern (string-upcase (gethash "program" arguments)) :keyword)))
    (setf (values *backend* *thread*)
          (html:start-html-ui (gallery:gallery-program name)
                              :backend (html:make-html-backend :canvas "main")))
    (gethash "program" arguments)))

;;; ---- what the tests ask ----

(bridge:define-operation "state" (arguments)
  (declare (ignore arguments))
  (let ((run (run)))
    (if (and run (ui:ui-run-live-p run))
        (destructuring-bind (&key frames requested turns &allow-other-keys)
            (html:html-frame-statistics *backend*)
          (object "live" t "model" (princ-to-string (ui:ui-model run))
                  "frames" frames "requested" requested "turns" turns))
        (object "live" nil))))

(defun told (function)
  "What FUNCTION's error says and the restarts it offers, those of this program alone."
  (handler-case (progn (funcall function) "no error")
    (error (condition)
      (format nil "~(~A~): ~A" (type-of condition) condition))))

;; Two failures on purpose: an event no browser sends, and a thing no browser can do. The
;; restart CONTINUE goes on without it.
(bridge:define-operation "refusals" (arguments)
  (declare (ignore arguments))
  (let ((host (core:rendered-backend-host *backend*)))
    (vector (told (lambda () (html:html-events (object "type" "jump"))))
            (told (lambda () (core:host-activate-window host '("main"))))
            (handler-bind ((html:html-host-unsupported
                             (lambda (condition)
                               (invoke-restart (find-restart 'continue condition)))))
              (core:host-activate-window host '("main"))
              "with CONTINUE the program goes on"))))

(defun start (config-file)
  "Once, when the world starts. JavaScript calls functions of one string with a string."
  (worker:start-app config-file :log-level :info)
  "started")

(defun entry (text)
  "What JavaScript calls for each message: text in, text out."
  (worker:serve-message text))
