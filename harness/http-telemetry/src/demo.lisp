(in-package #:harness-demos-http-telemetry)

(defun banner (title)
  (format t "~&~%~72,,,'=A~%== ~A~%~72,,,'=A~%" "" title ""))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun print-spans (recorder)
  "The recorded spans as a tree."
  (let ((spans (sort (copy-list (tel:recorded-spans recorder)) #'<
                     :key #'tel:telemetry-span-start-unix-ns)))
    (labels ((show (parent depth)
               (dolist (span spans)
                 (when (equal parent (tel:telemetry-span-parent-id span))
                   (format t "  span ~vT~A ~(~A~) ~(~A~)~{ ~A=~A~}~%" (+ 7 (* 3 depth))
                           (tel:telemetry-span-name span)
                           (tel:telemetry-span-kind span)
                           (tel:telemetry-span-status span)
                           (loop for (key value) on (tel:telemetry-span-attributes span)
                                   by #'cddr
                                 unless (string-equal key "server.port")
                                   append (list key value)))
                   (dolist (event (tel:telemetry-span-events span))
                     (format t "  event ~vT~A~{ ~A=~A~}~%" (+ 10 (* 3 depth))
                             (tel:telemetry-event-name event)
                             (tel:telemetry-event-attributes event)))
                   (show (tel:telemetry-span-id span) (1+ depth))))))
      (show nil 0)
      (when (null spans) (format t "  no spans~%")))))

(defun call-traced (function)
  "Call FUNCTION with a recording telemetry backend and debug log lines on
   standard output, then print the spans."
  (let* ((recorder (tel:make-recording-telemetry-backend))
         (tel:*telemetry-backend* recorder)
         (log:*log-backend* (log:make-stream-log-backend :stream *standard-output*))
         (log:*log-level* :debug))
    (funcall function)
    (print-spans recorder)))

(defun url (port path)
  (format nil "http://127.0.0.1:~D~A" port path))

(defun get-body (path port &rest options)
  (let ((response (apply #'http:get (url port path) options)))
    (format t "  GET ~A~@[ ~S~] => ~D ~S~@[ (~A)~]~%" path (getf options :headers)
            (hp:response-status response)
            (hp:response-data response :text)
            (hp:response-header response "content-range"))
    response))

(defun closed-port ()
  "A port nobody listens on."
  (let ((server (usocket:socket-listen "127.0.0.1" 0)))
    (prog1 (usocket:get-local-port server)
      (usocket:socket-close server))))

(defun get-with-mirror (port mirror)
  "GET /flaky; the restart USE-MIRROR asks MIRROR."
  (restart-case (get-body "/flaky?token=s3cret" port)
    (use-mirror ()
      :report "Ask the mirror."
      (get-body "/flaky?token=s3cret" mirror :retry 1))))

(defun run-demos ()
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (format t "http-protocol ~A, http-backend-async ~A, telemetry-protocol ~A, log-protocol ~A, ~A ~A~%"
          (version-of "http-protocol") (version-of "http-backend-async")
          (version-of "telemetry-protocol") (version-of "log-protocol")
          (lisp-implementation-type) (lisp-implementation-version))
  (let ((hp:*http-backend* (http-backend-async:make-async-backend)))
    (call-with-origin
     (lambda (port)
       (banner "A 503, then a 200: one span, an attempt span for each, log lines")
       (call-traced (lambda ()
                      (tel:with-span ("nightly import")
                        (get-body "/flaky?token=s3cret" port :retry 2))))

       (banner "Nobody listens: a warning, a condition, and a restart that asks a mirror")
       (call-traced (lambda ()
                      (handler-bind
                          ((hp:http-connection-error
                             (lambda (c)
                               (let ((restart (find-restart 'use-mirror c)))
                                 (format t "  ~(~A~), restart: ~A~%" (type-of c) restart)
                                 (when restart (invoke-restart restart))))))
                        (get-with-mirror (closed-port) port))))

       (banner "An exporter switches it off for its own requests")
       (call-traced (lambda ()
                      (let ((hp:*http-telemetry* nil))
                        (get-body "/file" port))))

       (banner "Cookies of one request stay out of the session; the server's stay in")
       (let ((client (hp:make-http-client hp:*http-backend*)))
         (get-body "/login" port :client client :cookies '(("once" . "1")))
         (get-body "/login" port :client client))

       (banner "The origin's side: If-None-Match and Range through the exported parsers")
       (loop for headers in '((("if-none-match" . "W/\"fox-0\", W/\"fox-1\""))
                              (("range" . "bytes=4-8"))
                              (("range" . "bytes=-4"))
                              (("range" . "bytes=900-"))
                              (("range" . "lines=1-2")))
             do (get-body "/file" port :headers headers)))))
  (format t "~%done~%"))
