(in-package #:harness-demos-http-server-cleartext)

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok~]  ~A~%" ok label))

(defun section (n title)
  (format t "~%== ~D. ~A~%" n title))

(defun run (&rest command)
  "COMMAND's output, errors included."
  (string-right-trim '(#\Newline)
                     (uiop:run-program command :output :string :error-output :output
                                               :ignore-error-status t)))

(defun app (env)
  (let ((path (getf env :path-info)))
    (cond
      ((string= path "/fail") (error "the database is away"))
      ((string= path "/echo")
       (list 200 '(:content-type "text/plain") (list (srv:request-body-text env))))
      (t ;; the app's own span: its parent is the request's
       (tel:with-span ("load-greeting")
         (list 200 '(:content-type "text/plain")
               (list (format nil "~A ~A over ~A, ~A~%" (getf env :request-method) path
                             (getf env :server-protocol) (getf env :url-scheme)))))))))

(defun curl (port path &rest options)
  (apply #'run "curl" "-sS" "--max-time" "5" "-w" "[curl: HTTP/%{http_version} %{http_code}]"
         (append options (list (format nil "http://127.0.0.1:~D~A" port path)))))

(defun show (command output)
  (format t "  $ curl ~A~%~{    ~A~%~}" command
          (uiop:split-string output :separator '(#\Newline))))

;;; 1. One port, two protocols

(defun two-protocols (port)
  (section 1 "One cleartext port: HTTP/2 with prior knowledge and HTTP/1.1")
  (loop for (option protocol) in '(("--http2-prior-knowledge" "HTTP/2 200")
                                   ("--http1.1" "HTTP/1.1 200"))
        for out = (curl port "/hello" option)
        do (show (format nil "~A http://127.0.0.1:PORT/hello" option) out)
           (check protocol (search protocol out))))

;;; 2. Spans and log lines

(defun attribute (span key)
  (loop for (k v) on (tel:telemetry-span-attributes span) by #'cddr
        when (equal k key) return v))

(defun short (id) (and id (subseq id 0 8)))

(defun spans-and-log (port log recorder)
  (section 2 "The request span, and one log line that names the request")
  (setf (tel:recorded-spans recorder) '())
  (get-output-stream-string log)
  (dolist (option '("--http2-prior-knowledge" "--http1.1"))
    (curl port "/hello" option)
    (curl port "/fail" option))
  (sleep 0.3)
  (let* ((spans (reverse (tel:recorded-spans recorder)))
         (text (get-output-stream-string log))
         (lines (remove-if-not (lambda (line) (search "app error" line))
                               (uiop:split-string text :separator '(#\Newline)))))
    (dolist (span (sort (copy-list spans) #'< :key #'tel:telemetry-span-start-unix-ns))
      (format t "  span ~20A trace ~A parent ~:[-       ~;~:*~A~] ~6A ~@[~A ~]~@[~A~]~%"
              (tel:telemetry-span-name span)
              (short (tel:telemetry-span-trace-id span))
              (short (tel:telemetry-span-parent-id span))
              (tel:telemetry-span-status span)
              (attribute span "url.path")
              (attribute span "http.response.status_code")))
    (format t "  log:~%~{    ~A~%~}" lines)
    (let ((failed (remove-if-not (lambda (s) (equal "/fail" (attribute s "url.path"))) spans)))
      (check "each app span has the request's span as its parent"
             (loop for s in spans
                   always (or (string/= "load-greeting" (tel:telemetry-span-name s))
                              (find (tel:telemetry-span-parent-id s) spans
                                    :key #'tel:telemetry-span-id :test #'equal))))
      (check "two failed requests, two spans in error, two log lines"
             (and (= 2 (length failed)) (= 2 (length lines))
                  (every (lambda (s) (eq :error (tel:telemetry-span-status s))) failed)))
      (check "each log line has its request's trace id"
             (every (lambda (s)
                      (some (lambda (line) (search (tel:telemetry-span-trace-id s) line))
                            lines))
                    failed)))))

;;; 3. A client that stops in the middle of a body

(defun read-timeout (port log)
  (section 3 "Read timeout 1 s: 3 octets of an HTTP/2 body, then silence for 3 s")
  (get-output-stream-string log)
  ;; curl keeps the upload open until its stdin ends
  (let ((out (run "sh" "-c"
                  (format nil "(printf abc; sleep 3) | curl -sS --http2-prior-knowledge --max-time 5 -T - http://127.0.0.1:~D/echo"
                          port)))
        (line (find-if (lambda (l) (search "stalled" l))
                       (uiop:split-string (get-output-stream-string log)
                                          :separator '(#\Newline)))))
    (format t "  ~A~%  log: ~A~%" (first (uiop:split-string out :separator '(#\Newline))) line)
    (check "the server let go of the stalled request" (and line (search "curl: (" out))))
  (check "and still answers" (search "200]" (curl port "/hello" "--http2-prior-knowledge"))))

;;; 4. Mutual TLS: a client that comes back with its session

(defun pki (dir)
  "A CA with a server and a client certificate in DIR (openssl CLI)."
  (flet ((file (name) (uiop:native-namestring (merge-pathnames name dir))))
    (run "openssl" "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "1" "-subj" "/CN=demo CA"
         "-keyout" (file "ca.key") "-out" (file "ca.crt"))
    (dolist (name '("localhost" "client"))
      (run "openssl" "req" "-newkey" "rsa:2048" "-nodes" "-subj" (format nil "/CN=~A" name)
           "-keyout" (file (format nil "~A.key" name)) "-out" (file (format nil "~A.csr" name)))
      (run "openssl" "x509" "-req" "-days" "1" "-in" (file (format nil "~A.csr" name))
           "-CA" (file "ca.crt") "-CAkey" (file "ca.key") "-CAcreateserial"
           "-out" (file (format nil "~A.crt" name))))
    #'file))

(defun resumed-session (dir)
  (section 4 "A client certificate, then the same client with its saved TLS session")
  (let* ((file (pki dir))
         (server (srv:serve #'app :port 0 :log (make-broadcast-stream)
                                  :ssl-cert (funcall file "localhost.crt")
                                  :ssl-key (funcall file "localhost.key")
                                  :backend (http-server-backend-hunchentoot:make-hunchentoot-backend
                                            :ssl-client-ca (funcall file "ca.crt")))))
    (unwind-protect
         (loop for (label option) in '(("first" "-sess_out") ("again" "-sess_in"))
               for expected in '("New, " "Reused, ")
               for out = (run "sh" "-c"
                              (format nil "printf 'GET /tls HTTP/1.1\\r\\nHost: x\\r\\nConnection: close\\r\\n\\r\\n' | openssl s_client -connect 127.0.0.1:~D -cert ~A -key ~A -CAfile ~A -ign_eof ~A ~A"
                                      (srv:server-port server)
                                      (funcall file "client.crt") (funcall file "client.key")
                                      (funcall file "ca.crt") option (funcall file "session")))
               for lines = (mapcar (lambda (l) (string-right-trim '(#\Return) l))
                                   (uiop:split-string out :separator '(#\Newline)))
               do (dolist (part '(", TLSv" "HTTP/1.1 " "GET /tls"))
                    (let ((line (find-if (lambda (l) (search part l)) lines)))
                      (when line (format t "  ~A: ~A~%" label line))))
                  (check (format nil "~A: ~Aanswered 200" label expected)
                         (and (search expected out) (search "HTTP/1.1 200" out))))
      (srv:stop server))))

;;; 5. Flow control and the stream limit (http-server-backend-http2 0.16.0)

(defun large-reply ()
  "64 MiB from a streaming app to a client that reads 32 MiB a second."
  (section 5 "A 64 MiB reply to a slow client: the app's writes wait")
  (let* ((piece (make-array 65536 :element-type '(unsigned-byte 8) :initial-element 120))
         (seconds nil)
         (server (srv:serve
                  (lambda (env)
                    (declare (ignore env))
                    (lambda (respond)
                      (let ((writer (funcall respond '(200 (:content-type "text/plain"))))
                            (start (get-internal-real-time)))
                        (dotimes (i 1024) (funcall writer piece))
                        (setf seconds (/ (- (get-internal-real-time) start)
                                         internal-time-units-per-second))
                        (funcall writer nil :close t))))
                  :port 0 :log (make-broadcast-stream) :backend (h2:make-http2-server-backend))))
    (unwind-protect
         (let ((out (run "curl" "-sS" "--http2-prior-knowledge" "--max-time" "30"
                         "--limit-rate" "32M" "-o" "/dev/null"
                         "-w" "%{size_download} octets in %{time_total} s"
                         (format nil "http://127.0.0.1:~D/" (srv:server-port server)))))
           (format t "  curl: ~A~%  the app's writes took ~,1F s~%" out seconds)
           (check "the whole reply arrives" (eql 0 (search "67108864 octets" out)))
           (check "the app was held to the client's pace" (and seconds (> seconds 1))))
      (srv:stop server))))

(defun announced-limit (port)
  "SETTINGS_MAX_CONCURRENT_STREAMS (3) in the server's first frame, or NIL."
  (usocket:with-client-socket (socket stream "127.0.0.1" port :element-type '(unsigned-byte 8))
    (write-sequence (map '(vector (unsigned-byte 8)) #'char-code
                         (format nil "PRI * HTTP/2.0~C~C~:*~:*~C~C~:*~:*SM~C~C~:*~:*~C~C"
                                 #\Return #\Newline))
                    stream)
    (write-sequence #(0 0 0 4 0 0 0 0 0) stream) ; our SETTINGS, empty
    (finish-output stream)
    (flet ((octets (n)
             (loop with value = 0
                   repeat n do (setf value (+ (* 256 value) (read-byte stream)))
                   finally (return value))))
      (let ((length (octets 3)))
        (octets 6)                      ; type, flags, stream
        (loop repeat (floor length 6)
              for id = (octets 2)
              for value = (octets 4)
              when (= id 3) return value)))))

(defun stream-limit ()
  (section 6 "Open requests per connection: 100 by default, here 2")
  (dolist (limit '(nil 2))
    (let ((server (srv:serve #'app :port 0 :log (make-broadcast-stream)
                                   :backend (if limit
                                                (h2:make-http2-server-backend
                                                 :max-concurrent-streams limit)
                                                (h2:make-http2-server-backend)))))
      (unwind-protect
           (let* ((port (srv:server-port server))
                  (announced (announced-limit port))
                  (out (apply #'run "curl" "-sS" "--http2-prior-knowledge" "--max-time" "10"
                              "--parallel" "--parallel-max" "6" "-w" "[%{http_code}]"
                              (loop for i from 1 to 6
                                    collect (format nil "http://127.0.0.1:~D/~D" port i))))
                  (answered (loop for at = (search "[200]" out)
                                    then (search "[200]" out :start2 (1+ at))
                                  while at count t)))
             (format t "  SETTINGS_MAX_CONCURRENT_STREAMS ~D; curl, six at once: ~D x 200~%"
                     announced answered)
             (check "announced, and all six are answered"
                    (and (eql announced (or limit 100)) (= 6 answered))))
        (srv:stop server)))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (dolist (system '("http-server-protocol" "http-server-http1" "http-server-backend-http2"
                    "http-server-backend-hunchentoot" "telemetry-protocol" "cl-stack-ssl"))
    (format t "~A ~A~%" system (asdf:component-version (asdf:find-system system))))
  (let* ((log (make-string-output-stream))
         (recorder (tel:make-recording-telemetry-backend))
         (old tel:*telemetry-backend*)
         (dir (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "hsc-demo-~36R/" (random (expt 36 6)
                                                                    (make-random-state t)))
                                (uiop:temporary-directory))))
         ;; neither :ssl-cert nor :ssl-key: cleartext
         (server (srv:serve #'app :port 0 :log log
                                  :backend (h2:make-http2-server-backend :read-timeout 1))))
    (ensure-directories-exist dir)
    (setf tel:*telemetry-backend* recorder)
    (unwind-protect
         (let ((port (srv:server-port server)))
           (two-protocols port)
           (spans-and-log port log recorder)
           (read-timeout port log)
           (resumed-session dir)
           (large-reply)
           (stream-limit))
      (setf tel:*telemetry-backend* old)
      (srv:stop server)
      (uiop:delete-directory-tree dir :validate t)))
  (format t "~%~D checks, ~D mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
