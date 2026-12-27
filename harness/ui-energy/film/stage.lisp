(in-package #:harness-demos-ui-energy/stage)

(defstruct stage home page window browser)

(defun wait-until (what predicate &optional (seconds 20))
  "Wait until PREDICATE is true -> its value. An error that names WHAT when it does not come true."
  (loop with end = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        for value = (funcall predicate)
        when value return value
        when (> (get-internal-real-time) end) do (error "This did not happen in ~a seconds: ~a" seconds what)
        do (sleep 1/50)))

(defun page-size (stage width height &optional (scheme :light))
  (let ((browser (stage-browser stage)))
    (browser:cdp-call browser "Emulation.setDeviceMetricsOverride"
                      (list :width width :height height :device-scale-factor 1 :mobile nil))
    (browser:cdp-call browser "Emulation.setEmulatedMedia"
                      (list :features (vector (list :name "prefers-color-scheme"
                                                    :value (string-downcase scheme)))))))

(defun call-with-stage (function &key (width 820) (height 1180) (scheme :light))
  "FUNCTION on a STAGE. The browser has no window and the native window is never shown."
  (let* ((home (energy:make-home)) (page (app:open-page home)))
    (unwind-protect
         (let ((window (app:open-window home :visible nil :width width :height height :scheme scheme)))
           (unwind-protect
                (browser:with-browser (browser :timeout 20)
                  (let ((stage (make-stage :home home :page page :window window :browser browser)))
                    (page-size stage 1280 1010 scheme)
                    (browser:navigate browser (webview:webview-open-url (app:shown-backend page)))
                    (wait-until "the page shows the program" (lambda () (search "saved today" (page-text stage))))
                    (funcall function stage)))
             (app:close-view window)))
      (app:close-view page))))

(defmacro with-stage ((stage &rest options) &body body)
  `(call-with-stage (lambda (,stage) ,@body) ,@options))

;;; The person at the page

(defun page-text (stage)
  (browser:eval-js (stage-browser stage) "document.body.innerText"))

(defun page-press (stage label)
  "Click the button LABEL -> true when it is there and enabled."
  (browser:eval-js (stage-browser stage)
                   (format nil "(() => { const b = [...document.querySelectorAll('button')]
                                  .find(b => b.textContent.trim() === '~a' && !b.disabled);
                                if (b) b.click(); return !!b; })()" label)))

(defun page-choose (stage time)
  "Choose TIME as the hour by which the car is full. A browser sends both events when a person does."
  (browser:eval-js (stage-browser stage)
                   (format nil "(() => { const s = document.querySelector('select[name=deadline]');
                                s.value = [...s.options].find(o => o.text === '~a').value;
                                for (const kind of ['input', 'change'])
                                  s.dispatchEvent(new Event(kind, {bubbles: true}));
                                return true; })()" time)))

(defun page-picture (stage) (browser:screenshot (stage-browser stage)))

;;; The person at the window, who uses an assistive client: a request of one goes by the rules of input

(defun window-run (stage) (app:shown-run (stage-window stage)))

(defmacro in-window ((stage) &body body)
  `(ui:ui-call (lambda () ,@body) :run (window-run ,stage) :wait t))

(defun window-text (stage)
  (ui:ui-tree-text (ui:ui-tree :run (window-run stage))))

(defun client-press (stage role label)
  "Ask the window to click the control of ROLE called LABEL -> true when it did."
  (in-window (stage)
    (let* ((run (window-run stage))
           (node (find-if (lambda (node) (and (eq role (second node)) (equal label (getf (third node) :label))))
                          (getf (core:rendered-accessibility-tree run) :nodes))))
      (when node
        (eq :done (first (core:rendered-accessibility-act run (list :action :click :target (first node)))))))))

(defun window-press (stage label) (client-press stage :button label))

(defun window-choose (stage time)
  (client-press stage :combo-box "Car full by")
  (wait-until "the list of times opens" (lambda () (client-press stage :list-box-option time))))

(defun window-picture (stage)
  "What the window shows, as an image of image-protocol."
  (ui:ui-capture '("main") :run (window-run stage)))
