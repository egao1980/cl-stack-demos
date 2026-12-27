(in-package #:harness-demos-ui-energy)

;;;; Two views of one home: a run of its own for each, on its own backend.

(defstruct shown run backend token home thread)

(defun sizes () '((:wide 1280 900) (:tablet 820 1180) (:phone 390 844)))

(defun theme ()
  "The stack's default look with larger headings: the numbers are what this program shows."
  (canvas:derive-theme canvas:*default-theme* :name :energy
                                              :tokens (list (canvas:make-theme-token :h1 :length 20)
                                                            (canvas:make-theme-token :h2 :length 24))))

(defun follow (home run)
  "Have HOME tell RUN its states from now on."
  (prog1 (energy:subscribe home (lambda (state) (when (ui:ui-run-live-p run) (ui:ui-send (list :home state) run))))
    (ui:ui-send (list :home (energy:home-state home)) run)))

(defun open-view (home name make-backend)
  "Show HOME in a run called NAME on the backend that MAKE-BACKEND returns, in a thread of its own.
-> a SHOWN, once the view is there"
  (let* ((shown (make-shown :home home)) (ready (bt:make-semaphore)) (failure nil))
    (flet ((show ()
             (let* ((backend (funcall make-backend))
                    (run (ui:make-ui-run (make-instance 'app :home home) backend :name name
                                                                                 :agent-access (assistant-access) :view-rules *view-rules*)))
               (ui:ui-run-start run)
               (setf (shown-run shown) run (shown-backend shown) backend
                     (shown-token shown) (follow home run))
               (bt:signal-semaphore ready)
               (loop while (ui:ui-run-live-p run)
                     do (ui:ui-run-wait run 1)
                        (ui:ui-run-step run))
               (ui:backend-stop backend))))
      (setf (shown-thread shown)
            (bt:make-thread (lambda ()
                              (handler-bind ((error (lambda (condition)
                                                      (unless (shown-run shown)
                                                        (setf failure condition)
                                                        (bt:signal-semaphore ready)
                                                        (abort)))))
                                (show)))
                            :name (format nil "energy ~a" name)))
      (bt:wait-on-semaphore ready :timeout 60)
      (when failure (error failure))
      shown)))

(defun open-page (home &key open)
  "The home as a web page, which only this computer can reach. OPEN shows it in the system's browser."
  ;; The page takes its look from this variable, and only from its global value.
  (setf canvas:*canvas-theme* (theme))
  (open-view home "page" (lambda () (webview:make-webview-backend :mode :browser :open open))))

(defun open-window (home &key (width 820) (height 1180) (scheme :system) (visible t))
  "The home in a window."
  (open-view home "window"
             (lambda ()
               (impeller:make-impeller-backend :visible visible :width width :height height
                                               :scheme scheme :theme (theme)))))

(defun close-view (shown)
  (energy:unsubscribe (shown-home shown) (shown-token shown))
  (when (ui:ui-run-live-p (shown-run shown))
    (ui:ui-stop (shown-run shown)))
  (bt:join-thread (shown-thread shown)))

(defun show-home ()
  "One home in the system's browser and in a window, for a person. Returns when the window is closed."
  (let* ((home (energy:make-home)) (page (open-page home :open t)))
    (unwind-protect
         (let ((window (open-window home)))
           (unwind-protect (bt:join-thread (shown-thread window))
             (close-view window)))
      (close-view page))))
