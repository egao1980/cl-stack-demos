(in-package #:harness-demos-http-server-errors)

;;; One Clack app, served by all three backends.

(defun contract-app (env)
  "Response-error cases, by path (http-server-protocol README \"Response errors\")."
  (let ((path (getf env :path-info)))
    (cond
      ((string= path "/empty-503") '(503 (:retry-after "1") ()))
      ((string= path "/bad-list") '(200 (:content-type "text/plain") ("ok" 42)))
      ((string= path "/early")
       (lambda (responder)
         (declare (ignore responder))
         (error "boom before the head")))
      ((string= path "/late-length")
       (lambda (responder)
         (let ((w (funcall responder '(200 (:content-type "text/plain"
                                           :content-length 20)))))
           (funcall w "partial ")
           (error "boom after the head (Content-Length)"))))
      (t
       (lambda (responder)
         (let ((w (funcall responder '(200 (:content-type "text/plain")))))
           (funcall w "partial ")
           (cond
             ((string= path "/late") (error "boom after the head"))
             ((string= path "/bad-chunk") (funcall w 42)))
           (funcall w "done" :close t)))))))

(defparameter *cases*
  '((:ok "/ok" "streaming body, clean end" nil)
    (:early "/early" "error before the head" "boom before the head")
    (:late "/late" "error after the head (chunked)" "boom after the head")
    (:late-length "/late-length" "error after the head (Content-Length: 20)"
     "boom after the head (Content-Length)")
    (:bad-chunk "/bad-chunk" "(funcall w 42) after the head" "The value")
    (:bad-list "/bad-list" "list body (\"ok\" 42)" "The value")
    (:empty-503 "/empty-503" "explicit 503, empty body" nil))
  "(key path title log-marker).  LOG-MARKER counts how often the error was logged.")

;;; Backends

(defstruct run name proto port server log (cells (make-hash-table :test (quote equal))))

(defun make-cert (dir)
  "Throwaway self-signed localhost pair in DIR (openssl CLI)."
  (let ((key (merge-pathnames "key.pem" dir))
        (cert (merge-pathnames "cert.pem" dir)))
    (ensure-directories-exist key)
    (uiop:run-program (list "openssl" "req" "-new" "-nodes" "-x509" "-days" "1"
                            "-newkey" "rsa:2048" "-subj" "/CN=localhost"
                            "-keyout" (uiop:native-namestring key)
                            "-out" (uiop:native-namestring cert))
                      :output nil :error-output nil)
    (values cert key)))

(defun start-backend (name &key cert key (port (free-port)) (log (make-string-output-stream)))
  "Serve CONTRACT-APP on 127.0.0.1:PORT with backend NAME; errors go to LOG."
  (let ((server
          (srv:serve #'contract-app
                     :port port :log log
                     :ssl-cert (and (eq name :http2) cert)
                     :ssl-key (and (eq name :http2) key)
                     :backend
                     (ecase name
                       (:hunchentoot
                        (http-server-backend-hunchentoot:make-hunchentoot-backend))
                       (:woo (http-server-backend-woo:make-woo-backend))
                       (:http2 (http-server-backend-http2:make-http2-server-backend))))))
    (sleep 0.3)
    (make-run :name name :proto (if (eq name :http2) :h2 :h1)
              :port port :server server :log log)))

(defun backend-lines (text)
  "TEXT without the connection log of the http2 library, which :LOG gets too."
  (format nil "~{~A~%~}"
          (remove-if (lambda (line)
                       (or (string= line "")
                           (uiop:string-prefix-p "fd:" line)
                           (uiop:string-prefix-p "detached server" line)
                           (search "Debug data:" line)))
                     (uiop:split-string text :separator '(#\Newline)))))

(defun log-delta (run)
  "Log text written since the last call."
  (sleep 0.2)
  (backend-lines (get-output-stream-string (run-log run))))

;;; Output helpers

(defun section (n title)
  (format t "~%~72,,,'=<~>~%== ~D. ~A~%~72,,,'=<~>~%" n title))

(defun shorten (string &optional (max 70))
  (if (> (length string) max)
      (concatenate 'string (subseq string 0 (- max 3)) "...")
      string))

(defun log-entry (text marker)
  "The log entry holding MARKER, on one line: multi-line reports joined."
  (let ((flat (format nil "~{~A~^ ~}"
                      (remove "" (uiop:split-string text :separator '(#\Newline #\Space))
                              :test #'string=))))
    (and (search marker flat) (shorten flat 320))))

(defun cell (run key ok text)
  (setf (gethash key (run-cells run)) (format nil "~:[FAIL~;ok~] ~A" ok text))
  ok)

;;; HTTP/1.1 cases

(defun h1-case (run key path)
  (let* ((port (run-port run))
         (r (ecase key
              (:ok (h1-get port path :until (lambda (s) (search +last-chunk+ s))))
              ((:early :bad-list :empty-503) (h1-get port path :close t))
              ((:late :late-length :bad-chunk) (h1-get port path)))))
    (destructuring-bind (&key status status-lines chunked content-length body
                           last-chunk closed)
        r
      (format t "  ~12A ~:[(no reply)~;HTTP/1.1 ~:*~D~]~:[~; | Transfer-Encoding: chunked~]~@[ | Content-Length: ~D~]~%"
              (string-downcase (run-name run)) status chunked content-length)
      (format t "  ~12A body bytes: \"~A\"~%" "" (shorten (crlf-escape body) 58))
      (format t "  ~12A 0-length chunk: ~:[no~;yes~] | status lines: ~D | server closed: ~:[no (keep-alive)~;yes~]~%"
              "" last-chunk status-lines closed)
      (ecase key
        (:ok (cell run key (and (eql status 200) chunked last-chunk (not closed))
                   "0-chunk, kept open"))
        ((:early :bad-list)
         (cell run key (and (eql status 500) (= 1 status-lines)) "500"))
        ((:late :bad-chunk)
         (cell run key (and (eql status 200) (= 1 status-lines) (not last-chunk) closed
                            (search "partial " body))
               "no 0-chunk, closed"))
        (:late-length
         ;; Woo sends every streamed body chunked and drops the app's
         ;; Content-Length (woo's HANDLE-NORMAL-RESPONSE): then the abort
         ;; shows as a missing last chunk.
         (if chunked
             (cell run key (and (eql status 200) (null content-length) (not last-chunk) closed)
                   "chunked*, no 0-chunk")
             (cell run key (and (eql status 200) (eql content-length 20) closed
                                (< (length body) 20))
                   (format nil "~D of 20 B, closed" (length body)))))
        (:empty-503
         (cell run key (and (eql status 503) (eql content-length 0) (zerop (length body)))
               "503, CL 0, empty"))))))

;;; HTTP/2 cases

(defun h2-header (reply name)
  (cdr (assoc name (getf reply :headers) :test #'string-equal)))

(defun describe-h2 (reply)
  (ecase (getf reply :outcome)
    (:end-stream (format nil ":status ~D~@[, content-length ~A~], body \"~A\", END_STREAM"
                         (getf reply :status) (h2-header reply "content-length")
                         (shorten (getf reply :body) 30)))
    (:reset (format nil "RST_STREAM ~A" (getf reply :code)))
    (:no-end "no END_STREAM")
    (:timeout "client timed out")
    (:error (format nil "error: ~A" (shorten (getf reply :error) 60)))))

(defun h2-ok-p (reply status)
  (and (eq :end-stream (getf reply :outcome)) (eql status (getf reply :status))))

(defun h2-case (run key path)
  (let ((late (member key '(:late :late-length :bad-chunk))))
    (multiple-value-bind (first second) (h2-get (run-port run) path :then-ok late)
      (format t "  ~12A ~A~%" "http2" (describe-h2 first))
      (when late
        (format t "  ~12A then GET /ok on the same connection: ~A~%" "" (describe-h2 second)))
      (ecase key
        (:ok (cell run key (and (h2-ok-p first 200) (equal "partial done" (getf first :body)))
                   "END_STREAM"))
        ((:early :bad-list) (cell run key (h2-ok-p first 500) "500"))
        ((:late :late-length :bad-chunk)
         (cell run key (and (eq :reset (getf first :outcome))
                            (equal "INTERNAL_ERROR" (getf first :code))
                            (h2-ok-p second 200))
               "RST INTERNAL_ERROR, conn reused**"))
        (:empty-503
         (cell run key (and (h2-ok-p first 503)
                            (equal "0" (h2-header first "content-length"))
                            (zerop (length (getf first :body))))
               "503, CL 0, empty"))))))

;;; One case on every backend

(defun run-case (runs n entry)
  (destructuring-bind (key path title marker) entry
    (section n (format nil "GET ~A: ~A" path title))
    (dolist (run runs)
      (if (eq (run-proto run) :h1)
          (h1-case run key path)
          (h2-case run key path))
      (let ((logged (log-delta run)))
        (when marker
          (let ((count (count-of marker logged)))
            (setf (gethash (list :logged key) (run-cells run)) count)
            (format t "  ~12A logged ~D time~:P~%" "" count)
            (let ((entry (and (member key '(:late :bad-chunk))
                              (log-entry logged "after the response head"))))
              (when entry
                (format t "  ~12A log: ~A~%" "" entry)))))))))

;;; Start, then stop at once (#20)

(defun port-open-p (port)
  (handler-case (progn (usocket:socket-close
                        (usocket:socket-connect "127.0.0.1" port :timeout 1))
                       t)
    (error () nil)))

(defun start-stop (name &key cert key (times 10))
  "Start and stop a server TIMES times.  Returns (values log-text warnings port-open-after)."
  (let ((log (make-string-output-stream))
        (warnings '())
        (open-after 0))
    (handler-bind ((warning (lambda (w)
                              (push (princ-to-string w) warnings)
                              (muffle-warning w))))
      (dotimes (i times)
        (let* ((port (free-port))
               (run (start-backend name :cert cert :key key :port port :log log)))
          (srv:stop (run-server run))
          (sleep 0.1)
          (when (port-open-p port) (incf open-after)))))
    (sleep 0.2)
    (values (backend-lines (get-output-stream-string log)) (nreverse warnings) open-after)))

;;; Entry point

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun run-demos ()
  (format t "~{~A ~A~^, ~}~%"
          (loop for s in '("http-server-protocol" "http-server-backend-hunchentoot"
                           "http-server-backend-woo" "http-server-backend-http2"
                           "http-server-backend-async"
                           "hunchentoot" "woo" "http2")
                collect s collect (version-of s)))
  (asdf:load-system "http2/server/threaded")
  (let* ((dir (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "hse-demo-~36R/" (random (expt 36 6)
                                                                     (make-random-state t)))
                                (uiop:temporary-directory))))
         (runs '()))
    (unwind-protect
         (multiple-value-bind (cert key) (make-cert dir)
           (section 1 "Three servers, one Clack app")
           (setf runs (list (start-backend :hunchentoot)
                            (start-backend :woo)
                            (start-backend :http2 :cert cert :key key)))
           (dolist (run runs)
             (format t "  ~12A 127.0.0.1:~D  ~:[HTTP/1.1, raw-socket client~;HTTP/2 over TLS, http2 client (throwaway cert, ALPN h2)~]~%"
                     (string-downcase (run-name run)) (run-port run)
                     (eq (run-proto run) :h2)))
           (format t "  Each HTTP/1.1 request opens a connection and reads the bytes as they come.~%")
           (format t "  Bodies are printed with CR LF shown as \\r\\n, so the chunk framing shows.~%")
           (loop for entry in *cases* for n from 2 do (run-case runs n entry))
           (dolist (run runs) (srv:stop (run-server run)))
           (section 9 "Start, then stop at once, 10 times per backend (#20)")
           (dolist (name '(:hunchentoot :woo :http2))
             (multiple-value-bind (log warnings open-after)
                 (start-stop name :cert cert :key key)
               (let ((wake (count-of "Wake-for-shutdown" log))
                     (run (find name runs :key #'run-name)))
                 (format t "  ~12A \"Wake-for-shutdown connect failed\": ~D | other log lines: ~D | warnings: ~D | port still accepting after stop: ~D/10~%"
                         (string-downcase name) wake
                         (- (count #\Newline log) wake) (length warnings) open-after)
                 (dolist (w warnings) (format t "  ~12A   warning: ~A~%" "" (shorten w 80)))
                 (cell run :stop (and (zerop wake) (null warnings) (zerop (count #\Newline log)))
                       (if (zerop wake) "quiet" "wake-up error"))
                 (setf (gethash :port-after-stop (run-cells run)) open-after))))
           (summary runs)
           (stopped-body-demo)
           (host-demo cert key))
      (dolist (run runs) (ignore-errors (srv:stop (run-server run))))
      (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore))))

(defun summary (runs)
  (section 10 "Backend x case")
  (let ((rows (append (mapcar (lambda (e) (list (first e) (second e))) *cases*)
                      '((:logged "late errors logged") (:stop "start + stop")
                        (:port-after-stop "port open after stop"))))
        (fails 0))
    (format t "  ~22A ~25A ~25A ~A~%" "case" "hunchentoot (HTTP/1.1)" "woo (HTTP/1.1)" "http2 (HTTP/2, TLS)")
    (dolist (row rows)
      (format t "  ~22A" (second row))
      (dolist (run runs)
        (let* ((cells (run-cells run))
               (text
                 (case (first row)
                   (:logged
                    (let ((counts (loop for k in '(:late :late-length :bad-chunk)
                                        collect (gethash (list :logged k) cells))))
                      (format nil "~:[FAIL~;ok~] ~{~D~^/~} (once each)"
                              (every (lambda (c) (eql c 1)) counts) counts)))
                   (:port-after-stop
                    (format nil "~:[FAIL~;ok~] ~D/10"
                            (eql 0 (gethash :port-after-stop cells))
                            (gethash :port-after-stop cells)))
                   (t (gethash (first row) cells "-")))))
          (when (eql 0 (search "FAIL" text)) (incf fails))
          (format t (if (eq run (car (last runs))) " ~A" " ~25A") text)))
      (terpri))
    (format t "~%  ~:[~D cell~:P differ from the README contract.~;All cells match the README contract.~]~%"
            (zerop fails) fails)
    (format t "  *  Woo streams every body chunked and drops the app's Content-Length.~%")
    (format t "  ** the next GET /ok on that same TLS connection got 200 and END_STREAM.~%")
    (format t "  late errors logged: /late, /late-length, /bad-chunk.~%")))
