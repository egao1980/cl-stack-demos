(in-package #:harness-demos-ui-hello-world)

;;;; The four backends. This is the only file that names them, and all it says
;;;; of each is how to make it and what its display reports about itself.

(defparameter *backends*
  '((:headless :columns nil :about "no display: what a test or an agent uses")
    (:tui      :columns 40  :about "a terminal, here 40 cells wide")
    (:webview  :columns 100 :about "a web page")
    (:iup      :columns 80  :about "native widgets"))
  "Each backend with the :COLUMNS fact its display reports (NIL: none).")

(defun backend-columns (name)
  (getf (rest (assoc name *backends*)) :columns))

(defun make-backend (name &key for-script)
  "The backend object of NAME. FOR-SCRIPT: nobody is watching, so the terminal
is a virtual screen, the web page is not opened in a browser and the native
window does not take the focus."
  (ecase name
    (:tui (if for-script
              (tui:make-ui-tui-backend :cols 40 :rows 9 :clock :virtual)
              (tui:make-ui-tui-backend)))
    (:webview (if for-script
                  (webview:make-webview-backend :mode :browser :open (constantly nil))
                  (webview:make-webview-backend :mode :browser)))
    (:iup (if for-script
              (iup:make-iup-backend :show :inactive)
              (iup:make-iup-backend)))))

(defun report-columns (run name)
  "Tell RUN what the display of backend NAME reports: the fact *VIEW-RULES* reads."
  (let ((columns (backend-columns name)))
    (when columns
      (ui:ui-call (lambda () (ui:ui-set-view-fact run :display :columns columns))
                  :run run :wait t))))

;;; Running the program ----------------------------------------------------------
;;;
;;; A backend either is stepped by its caller (headless, the virtual terminal)
;;; or has an event loop of its own that takes over the calling thread until
;;; the window closes (a real terminal, the web page, native widgets).

(defun make-stepped-run (name)
  "A live run of the greeter on :HEADLESS or the virtual :TUI, owned by the
calling thread. Stop it with UI-STOP."
  (let ((run (if (eq name :headless)
                 (headless:make-headless-ui (make-instance 'hello) :name "hello-headless"
                                            :agent-access :act :view-rules *view-rules*)
                 (let ((run (ui:make-ui-run (make-instance 'hello)
                                            (make-backend name :for-script t)
                                            :name "hello-tui" :agent-access :act
                                            :view-rules *view-rules*)))
                   (ui:ui-run-start run)
                   (ui:ui-run-step run)
                   run))))
    (report-columns run name)
    run))

(defun wait-for-run (run-name)
  "The live run called RUN-NAME, once there is one (NIL after 30 seconds)."
  (loop repeat 1500
        for run = (ui:find-ui-run run-name)
        when (and run (ui:ui-run-live-p run)) return run
        do (sleep 0.02)))

(defun run-with-loop (name &key script (backend (make-backend name :for-script (and script t))))
  "Run the greeter on backend NAME, whose loop takes this thread until the
window closes. A second thread reports the display's columns and, given SCRIPT
(a function of the run), calls it and then stops the run. On macOS native
widgets need this to be the process's main thread. BACKEND: the backend object,
for a caller that made its own. -> what SCRIPT returned."
  (let* ((run-name (format nil "hello-~(~a~)" name))
         (result nil)
         ;; A new thread starts from the global values: hand it this thread's.
         (output *standard-output*)
         (log-backend log:*log-backend*)
         (helper (bt:make-thread
                  (lambda ()
                    (let ((*standard-output* output)
                          (log:*log-backend* log-backend)
                          (log:*log-async* nil)
                          (run (wait-for-run run-name)))
                      (when run
                        (report-columns run name)
                        (when script
                          (unwind-protect (setf result (funcall script run))
                            (ui:ui-stop run))))))
                  :name "hello helper")))
    (ui:run-ui (make-instance 'hello)
               :backend backend
               :name run-name :agent-access :act :view-rules *view-rules*
               :on-main-thread (eq name :iup))
    (bt:join-thread helper)
    result))
