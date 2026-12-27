(defpackage #:harness-demos-ui-miser/web
  (:use #:cl)
  (:local-nicknames (#:ui #:ui-protocol) (#:demo #:harness-demos-ui-miser) (#:webview #:stack-ui-webview)
                    (#:browser #:stack-browser) (#:bt #:bordeaux-threads))
  (:export #:run-web))

(in-package #:harness-demos-ui-miser/web)

;;;; The program as a page. A headless browser looks at it and presses the button.

(defun wait-until (predicate what)
  (or (loop repeat 1500 thereis (funcall predicate) do (sleep 0.01))
      (error "Waited 15 seconds for ~a." what)))

(defun text (browser)
  (or (browser:eval-js browser "document.body.innerText") ""))

(defun save (browser file)
  (with-open-file (out file :direction :output :if-exists :supersede :element-type '(unsigned-byte 8))
    (write-sequence (browser:screenshot browser) out)))

(defun milliseconds (since)
  (round (* 1000 (- (get-internal-real-time) since)) internal-time-units-per-second))

(defun press (browser)
  (browser:eval-js browser "[...document.querySelectorAll('button')].find(b => b.textContent.includes('Next hour')).click(), true"))

(defun run-web (&key (directory (asdf:system-relative-pathname "harness-demos-ui-miser" "pictures/")) (presses 6))
  "Show the program in a headless browser at every size and press the button. The pictures
web-SIZE-N.png in DIRECTORY show it after each press. -> ((SIZE milliseconds-of-each-press) ...)"
  (let* ((backend (webview:make-webview-backend :mode :browser :open nil))
         (thread (bt:make-thread (lambda () (ui:run-ui (make-instance 'demo:energy) :backend backend :name "energy"))
                                 :name "energy")))
    (unwind-protect
         (progn
           (wait-until (lambda () (and (ui:find-ui-run "energy") (webview:webview-backend-url backend))) "the run")
           (browser:with-browser (browser :timeout 15)
             (browser:navigate browser (webview:webview-open-url backend))
             (let ((hour demo:+first-hour+))
               (flet ((shown-p () (search (demo:reading hour) (text browser))))
                 (wait-until #'shown-p "the page")
                 (loop for (name width height) in (demo:sizes)
                       do (browser:cdp-call browser "Emulation.setDeviceMetricsOverride"
                                            (list :width width :height height :device-scale-factor 1 :mobile nil))
                       collect (cons name
                                     (loop for i from 1 to presses
                                           collect (let ((start (get-internal-real-time)))
                                                     (press browser)
                                                     (setf hour (mod (1+ hour) 24))
                                                     (wait-until #'shown-p "the new text")
                                                     (milliseconds start))
                                           do (sleep 0.2) ; the chart is painted
                                              (save browser (merge-pathnames (format nil "web-~(~a~)-~2,'0d.png" name i)
                                                                             directory)))))))))
      (let ((run (ui:find-ui-run "energy")))
        (when run (ui:ui-stop run)))
      (bt:join-thread thread))))
