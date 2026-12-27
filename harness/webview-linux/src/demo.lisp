(in-package #:harness-demos-webview-linux)

;;; Every line printed comes from the run. Apps use ui-protocol; this shows
;;; the binding under ui-backend-webview.

(defvar *failures* 0)

(defun say (control &rest arguments)
  (format t "~&~?~%" control arguments)
  (finish-output))

(defun check (what true)
  (say "  ~:[FAILED~;ok~]  ~A" true what)
  (unless true (incf *failures*))
  true)

;;; Pages

(defun page (title text colour)
  "A data: URL: TITLE, TEXT and bars that move, on COLOUR."
  (format nil "data:text/html,<style>~
body{margin:0;font:22px sans-serif;color:white;background:~A;padding:28px}~
h1{font-size:34px;margin:0 0 12px}~
i{display:block;height:22px;margin:14px 0;border-radius:11px;background:white;opacity:.85;~
animation:g 1.6s ease-in-out infinite alternate}~
@keyframes g{from{width:10%25}to{width:90%25}}</style>~
<h1>~A</h1><p>~A</p><i></i><i style='animation-delay:-.5s'></i><i style='animation-delay:-1s'></i>"
          colour title text))

(defparameter *busy-page*
  (concatenate 'string
               "data:text/html,<body style='background:firebrick;color:white;font:26px sans-serif;padding:28px'>"
               "A script keeps this page busy for four seconds"
               "<script>setTimeout(function(){var e=Date.now()+4000;while(Date.now()<e){}},300)</script>"))

;;; Captures

(defun png-size (octets)
  "Width and height from the IHDR chunk."
  (flet ((number-at (start)
           (loop with value = 0
                 for i from start below (+ start 4)
                 do (setf value (+ (* value 256) (aref octets i)))
                 finally (return value))))
    (values (number-at 16) (number-at 20))))

(defun write-octets (octets file)
  (with-open-file (out file :direction :output :element-type '(unsigned-byte 8)
                            :if-exists :supersede)
    (write-sequence octets out))
  file)

;;; Steps

(defun run-steps (webview &rest steps)
  "Run WEBVIEW's loop on this thread while another one dispatches STEPS, each
(seconds . thunk): wait, run the thunk on the UI thread, wait for its end. Then
terminate."
  (let* ((ended (bt:make-semaphore))
         (worker (bt:make-thread
                  (lambda ()
                    (loop for (seconds . thunk) in steps
                          do (sleep seconds)
                             (let ((thunk thunk))
                               (webview-dispatch webview
                                                 (lambda ()
                                                   (unwind-protect (funcall thunk)
                                                     (bt:signal-semaphore ended)))))
                             (bt:wait-on-semaphore ended :timeout 20))
                    (webview-dispatch webview (lambda () (webview-terminate webview))))
                  :name "demo steps")))
    (webview-run webview)
    (bt:join-thread worker)))

(defun first-window (screenshot)
  (say "1. A window on this thread")
  (with-webview (w :title "cl-stack-webview" :width 640 :height 380
                   :url (page "WebKitGTK in a Lisp image" "640 x 380" "steelblue"))
    (check "the calling thread is the UI thread" (webview-ui-thread-p w))
    (run-steps
     w
     (cons 3 (lambda ()
               (check "a new title" (webview-set-title w "resized"))
               (check "a new size, 860 x 480" (webview-set-size w 860 480))
               (webview-navigate w (page "Resized" "860 x 480, asked for by a dispatched thunk"
                                         "seagreen"))))
     (cons 3 (lambda ()
               (let ((png (webview-capture w)))
                 (multiple-value-bind (width height) (png-size png)
                   (say "  webview-capture: a PNG of ~D x ~D" width height)
                   (check "the picture has the new size" (and (= width 860) (= height 480))))
                 (write-octets png screenshot))))
     (cons 1 (lambda () nil)))))

(defun another-thread ()
  (say "2. make-webview on another thread")
  (let ((condition nil))
    (bt:join-thread
     (bt:make-thread (lambda ()
                       (handler-case (webview-destroy (make-webview))
                         (webview-error (c) (setf condition c))))))
    (say "  ~A" (or condition "no condition"))
    (check "webview-wrong-thread, and the process goes on"
           (typep condition 'webview-wrong-thread))))

(defun second-window ()
  (say "3. A second window on the first thread")
  (with-webview (w :title "second" :width 700 :height 420
                   :url (page "A second window" "after the first one was destroyed"
                              "darkorchid"))
    (handler-bind ((simple-error
                     (lambda (c)
                       (say "  a thunk failed: ~A; restart ~A"
                            c (restart-name (find-restart 'continue c)))
                       (continue c))))
      (run-steps
       w
       (cons 3 (lambda () (error "the thunk's own error")))
       (cons 1 (lambda ()
                 (check "the loop goes on after it" t)
                 (webview-set-size w 760 300)
                 (webview-navigate w *busy-page*)))
       (cons 1 (lambda ()
                 (let ((start (get-internal-real-time)))
                   (handler-case (webview-capture w :timeout 1)
                     (webview-call-error (c)
                       (say "  ~A" c)
                       (check "the capture of a busy page ends at its limit of one second"
                              (<= (/ (- (get-internal-real-time) start)
                                     internal-time-units-per-second)
                                  2)))
                     (:no-error (png)
                       (declare (ignore png))
                       (check "the busy page answered" nil))))))
       (cons 1/2 (lambda ()
                   (check "the next capture waits for the page"
                          (plusp (length (webview-capture w :timeout 15))))
                   (webview-navigate w (page "Done" "the same webview, usable again" "teal"))))
       (cons 3 (lambda () nil))))))

(defun run-demo (&key (screenshot "screenshot.png"))
  "Run the three parts. True when every check held."
  (setf *failures* 0)
  (say "cl-stack-webview ~A on ~A: ~A ~A, features ~S"
       (library-version) (platform) (runtime-name) (runtime-version) (webview-features))
  (first-window screenshot)
  (another-thread)
  (second-window)
  (say "~D check~:P failed" *failures*)
  (zerop *failures*))
