(in-package #:harness-demos-http-cancel-h2c)

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok~]  ~A~%" ok label))

(defun section (n title)
  (format t "~%== ~D. ~A~%" n title))

;;; The origin: cleartext, HTTP/2 with prior knowledge and HTTP/1.1 on one port

(defvar *ports* '() "The client port of each request the origin served.")
(defvar *broken-at* nil "The line at which writing /drip failed.")

(defun app (env)
  "/drip: 50 lines, 100 ms apart. Anything else: the protocol it came over."
  (push (getf env :remote-port) *ports*)
  (if (string= "/drip" (getf env :path-info))
      (lambda (responder)
        (let ((writer (funcall responder '(200 (:content-type "text/plain")))))
          (dotimes (i 50)
            (handler-bind ((error (lambda (e) (declare (ignore e))
                                    (unless *broken-at* (setf *broken-at* i)))))
              (funcall writer (format nil "line ~D~%" i)))
            (sleep 0.1))
          (funcall writer nil :close t)))
      (list 200 '(:content-type "text/plain")
            (list (format nil "~A over ~A" (getf env :path-info)
                          (getf env :server-protocol))))))

(defun start-origin (&optional (port 0))
  (srv:serve #'app :port port :log (make-broadcast-stream)
                   :backend (h2:make-http2-server-backend)))

(defun url (server path)
  (format nil "http://127.0.0.1:~D~A" (srv:server-port server) path))

(defun fetch (backend client url &key token)
  "The response, or the condition the request ended with. Second value: seconds."
  (let* ((start (get-internal-real-time))
         (outcome (handler-case
                      (hp:send backend client
                               (hp:make-http-request :method :get :url url :token token))
                    (error (e) e))))
    (values outcome
            (/ (- (get-internal-real-time) start) internal-time-units-per-second 1.0))))

(defun text (outcome)
  "The response's body as a string; a condition as it is."
  (if (typep outcome 'hp:http-response)
      (let ((body (hp:response-body outcome)))
        (if (stringp body) body (stack-encoding:decode-utf-8-strict body)))
      outcome))

(defun call-with-own-loop (thunk)
  "Call THUNK with an event loop bound: a blocking request then runs on it."
  (let* ((ev:*event-backend* (funcall hba:*event-backend-maker*))
         (ev:*event-loop* (ev:make-event-loop ev:*event-backend*)))
    (unwind-protect (funcall thunk)
      (ev:close-event-loop ev:*event-backend* ev:*event-loop*))))

;;; 1. Cancel tokens

(defun cancel-tokens (backend server)
  (section 1 "Cancel a request: from another thread, by deadline, before it starts")
  (let ((client (hp:make-http-client backend :io-loop :own))
        (reason (make-condition 'ev:event-canceled :message "the user pressed Stop")))
    (unwind-protect
         (progn
           (let ((token (ev:make-cancel-token)))
             (setf *broken-at* nil)
             (threads:make-thread (lambda () (sleep 0.5) (ev:request-cancel token reason))
                                  :name "stop button")
             (multiple-value-bind (outcome seconds)
                 (fetch backend client (url server "/drip") :token token)
               (format t "  a 5 s response, canceled after 0.5 s: ~A after ~,1F s~%"
                       (type-of outcome) seconds)
               (check "the caller gets the very condition the token was canceled with"
                      (eq outcome reason)))
             (loop repeat 30 until *broken-at* do (sleep 0.1))
             (format t "  the origin stopped writing at line ~A of 50~%" *broken-at*)
             (check "the connection was closed under the origin" *broken-at*))
           (call-with-own-loop ; the deadline is a timer of that loop
            (lambda ()
              (multiple-value-bind (outcome seconds)
                  (fetch backend (hp:make-http-client backend) (url server "/drip")
                         :token (ev:make-cancel-token :timeout 0.3))
                (format t "  a deadline of 0.3 s: ~A after ~,1F s~%" (type-of outcome) seconds)
                (check "the deadline ends it" (typep outcome 'ev:event-timeout)))))
           (let ((token (ev:make-cancel-token)) (before (length *ports*)))
             (ev:request-cancel token reason)
             (check "a token canceled earlier: the same reason, and nothing is sent"
                    (and (eq reason (fetch backend client (url server "/hello") :token token))
                         (= before (length *ports*))))))
      (hp:close-http-client client))))

;;; 2. HTTP/2 without TLS

(defun cleartext-http2 (backend server)
  (section 2 "HTTP/2 without TLS: 8 threads, one connection")
  (dolist (version '(:auto :http/2))
    (let ((client (hp:make-http-client backend :io-loop :own :io-threads 1
                                               :http-version version)))
      (unwind-protect
           (progn
             (fetch backend client (url server "/warm-up"))
             (setf *ports* '())
             (let ((bodies (make-array 8)))
               (mapc #'threads:join-thread
                     (loop for i below 8
                           collect (let ((i i))
                                     (threads:make-thread
                                      (lambda ()
                                        (let ((r (fetch backend client (url server "/hello"))))
                                          (setf (aref bodies i)
                                                (text r))))))))
               (format t "  :http-version ~7S ~A; connections: ~D~%" version (aref bodies 0)
                       (length (remove-duplicates *ports*)))
               (check (format nil "~S: 8 answers over ~A" version
                              (if (eq version :auto) "HTTP/1.1" "HTTP/2"))
                      (every (lambda (b)
                               (and (stringp b)
                                    (search (if (eq version :auto) "HTTP/1.1" "HTTP/2") b)))
                             bodies))
               (when (eq version :http/2)
                 (check "all on one connection" (= 1 (length (remove-duplicates *ports*)))))))
        (hp:close-http-client client)))))

;;; 3. The server restarts

(defun restarted-server (backend)
  (section 3 "The server restarts while its HTTP/2 connection is pooled")
  (let* ((client (hp:make-http-client backend :io-loop :own :http-version :http/2))
         (server (start-origin))
         (port (srv:server-port server)))
    (unwind-protect
         (flet ((show (label)
                  (let ((r (fetch backend client (url server "/hello"))))
                    (format t "  ~A: ~A~%" label
                            (text r))
                    (check label (and (typep r 'hp:http-response)
                                      (= 200 (hp:response-status r)))))))
           (show "before")
           (srv:stop server)
           (setf server (start-origin port))
           (show "after the restart, same client"))
      (hp:close-http-client client)
      (srv:stop server))))

;;; 4. A loop of your own

(defun own-loop (backend server)
  (section 4 "A loop of your own: leave nothing of it in the pool")
  (let* ((pool (hba:make-lru-connection-pool :max-size 8))
         (client (hp:make-http-client backend :pool pool)))
    (call-with-own-loop
     (lambda ()
       (format t "  ~A~%" (text (fetch backend client (url server "/hello"))))
       (let ((dropped (hba:drop-loop-connections pool ev:*event-loop*)))
         (format t "  drop-loop-connections: ~D~%" dropped)
         (check "the idle connection was dropped" (eql 1 dropped))
         (check "nothing is left to drop"
                (eql 0 (hba:drop-loop-connections pool ev:*event-loop*))))))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (dolist (system '("http-backend-async" "http-protocol" "event-protocol" "http2"
                    "http-server-backend-http2"))
    (format t "~A ~A~%" system (asdf:component-version (asdf:find-system system))))
  (setf hba:*event-backend-maker* 'event-backend-libuv:make-libuv-backend)
  (let ((backend (hba:make-async-backend))
        (server (start-origin)))
    (unwind-protect
         (progn
           (cancel-tokens backend server)
           (cleartext-http2 backend server)
           (restarted-server backend)
           (own-loop backend server))
      (srv:stop server)))
  (format t "~%~D checks, ~D mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
