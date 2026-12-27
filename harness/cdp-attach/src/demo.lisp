(in-package #:harness-demos-cdp-attach)

(defvar *mismatches* 0)

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun show (label value &optional (expect nil expect-p))
  (format t "~&  ~a~%    => ~s~%" label value)
  (when (and expect-p (not (equal value expect)))
    (incf *mismatches*)
    (format t "    !! expected ~s~%" expect)))

(defun find-browser ()
  "The path of Chrome, Chromium or Edge, or NIL."
  (or (uiop:getenvp "CHROME_PATH")
      (find-if #'uiop:file-exists-p
               '("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
                 "/Applications/Chromium.app/Contents/MacOS/Chromium"
                 "/usr/bin/google-chrome" "/usr/bin/chromium"))))

(defun attach (port)
  "A connection to the inspector on PORT, which may need a moment to start."
  (loop repeat 100
        do (handler-case (return (repl-connect (make-cdp-backend) :port port))
             (repl-connection-error () (sleep 0.1)))
        finally (return (repl-connect (make-cdp-backend) :port port))))

(defun call-with-process (argv function)
  (let ((process (proc:launch argv :output nil :error-output nil
                                   :process-group (and (proc:supports-p :process-group) t))))
    (unwind-protect (funcall function)
      (handler-bind ((proc:process-group-error #'continue))
        (proc:kill process :force t :tree t))
      (proc:wait process :timeout 10))))

(defun demo-node ()
  (section "1. node --inspect=9339, attached by port")
  (call-with-process
   '("node" "--inspect=127.0.0.1:9339" "-e"
     "globalThis.orders = [3, 4, 5]; setInterval(() => {}, 1000)")
   (lambda ()
     (let ((conn (attach 9339)))
       (unwind-protect
            (progn
              (show "the runtime" (connection-info-implementation (repl-connection-info conn)) "Node.js")
              (show "its state: orders.reduce((a, b) => a + b)"
                    (eval-result-values (repl-eval conn "orders.reduce((a, b) => a + b)")) '("12"))
              (let ((state (repl-eval conn "null.total")))
                (show "an error stops in the debugger" (typep state 'debugger-state) t)
                (show "ABORT: the reason is the bare condition"
                      (eval-result-reason (repl-invoke-restart conn 0))
                      "TypeError: Cannot read properties of null (reading 'total')")))
         (repl-disconnect conn))))))

(defun demo-browser ()
  (section "2. A headless browser on port 9340: its first page")
  (let ((browser (find-browser))
        (profile (uiop:ensure-directory-pathname
                  (merge-pathnames (format nil "cdp-attach-~36r" (random (expt 36 8) (make-random-state t)))
                                   (uiop:temporary-directory)))))
    (if (null browser)
        (format t "~&  skipped: no Chrome, Chromium or Edge~%")
        (unwind-protect
             (call-with-process
              (list browser "--headless=new" "--remote-debugging-port=9340"
                    (format nil "--user-data-dir=~a" (uiop:native-namestring profile))
                    "--use-mock-keychain" "--password-store=basic" "--no-first-run"
                    "--disable-extensions" "--disable-sync"
                    "data:text/html,<title>Orders</title><p>three</p>")
              (lambda ()
                (let ((conn (attach 9340)))
                  (unwind-protect
                       (progn
                         (show "document.title" (eval-result-values (repl-eval conn "document.title"))
                               '("'Orders'"))
                         (show "the paragraph"
                               (eval-result-values (repl-eval conn "document.querySelector('p').textContent"))
                               '("'three'")))
                    (repl-disconnect conn)))))
          (loop repeat 20
                while (uiop:directory-exists-p profile)
                do (handler-case
                       (uiop:delete-directory-tree
                        profile :validate (lambda (path) (search "cdp-attach-" (namestring path))))
                     (error () (sleep 0.3))))))))

(defun demo-refusals ()
  (section "3. What it says when it cannot attach")
  (flet ((message (&rest arguments)
           (handler-case (progn (apply #'repl-connect (make-cdp-backend) arguments) "connected")
             (repl-connection-error (c) (princ-to-string c)))))
    (show ":host without :port" (message :host "127.0.0.1"))
    (show "nobody on the port" (message :port 9341))
    (let ((http-protocol:*http-backend* nil))
      (show "no HTTP backend set" (message :port 9341)))))

(defun run-demos ()
  (let ((*mismatches* 0))
    (process-backend-uiop:use-uiop-process-backend)
    (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend
          http-protocol:*http-backend* (http-backend-async:make-async-backend))
    (format t "~&repl-backend-cdp ~a~%" (asdf:component-version (asdf:find-system "repl-backend-cdp")))
    (demo-node)
    (demo-browser)
    (demo-refusals)
    (format t "~&~%mismatches: ~d~%" *mismatches*)
    (zerop *mismatches*)))
