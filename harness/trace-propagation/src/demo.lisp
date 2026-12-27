(in-package #:harness-demos-trace-propagation)

;;; Two services, "shop" and "stock", each with its own span recorder. The shop calls
;;; the stock service over HTTP; W3C headers make both halves one trace.

(defvar *checks* 0)
(defvar *failed* 0)

(defun out (control &rest args)
  (let ((*print-pretty* nil))
    (format t "~?~%" control args)
    (finish-output)))

(defun check (claim ok)
  (incf *checks*)
  (unless ok (incf *failed*))
  (out "  ~:[FAIL~;ok  ~] ~a" ok claim))

(defvar *shop-spans* (tel:make-recording-telemetry-backend))
(defvar *stock-spans* (tel:make-recording-telemetry-backend))
(defvar *stock-got* nil "The trace headers and the baggage of the last request.")

(defun stock-app (env)
  "The receiver: its span is a child of the caller's."
  (multiple-value-bind (context baggage) (tel:extract-trace-context (getf env :headers))
    (setf *stock-got*
          (list :headers (loop for name in '("traceparent" "tracestate" "baggage")
                               for value = (hs:request-header env name)
                               when value collect (cons name value))
                :baggage baggage
                :claimed (hs:request-baggage env)))
    (tel:with-span ("GET /stock" :backend *stock-spans* :kind :server
                    ;; :none: the server has a span of its own around this handler
                    :parent (or context :none))
      '(200 (:content-type "text/plain") ("12 left")))))

(defun call-stock (url &rest inject-options)
  "The sender: a client span, and its context in the headers."
  (tel:with-span ("call stock" :kind :client)
    (hp:response-status
     (http:request :get url :timeout 10
                   :headers (apply #'tel:inject-trace-context inject-options)))))

(defun show-spans (title spans)
  (dolist (span spans)
    (out "  ~6a ~12a trace ~a  span ~a  parent ~a" title (tel:telemetry-span-name span)
         (tel:telemetry-span-trace-id span) (tel:telemetry-span-id span)
         (or (tel:telemetry-span-parent-id span) "-"))))

(defun named (name backend)
  (find name (tel:recorded-spans backend) :key #'tel:telemetry-span-name :test #'string=))

(defun clear ()
  (tel:clear-telemetry *shop-spans*)
  (tel:clear-telemetry *stock-spans*))

(defun section-one-trace (url)
  (out "~%1. One trace over two services")
  (clear)
  (tel:with-span ("buy") (call-stock url))
  (out "  the stock service got ~s" (getf *stock-got* :headers))
  (show-spans "shop" (tel:recorded-spans *shop-spans*))
  (show-spans "stock" (tel:recorded-spans *stock-spans*))
  (let ((client (named "call stock" *shop-spans*))
        (server (named "GET /stock" *stock-spans*)))
    (check "same trace id" (string= (tel:telemetry-span-trace-id client)
                                    (tel:telemetry-span-trace-id server)))
    (check "the server span is a child of the client span"
           (equal (tel:telemetry-span-id client) (tel:telemetry-span-parent-id server)))))

(defun section-baggage (url)
  (out "~%2. Baggage only by choice")
  (tel:with-telemetry-attributes ("tenant.id" "Köln, west" "user.id" "alice" "api_key" "k-123")
    (call-stock url)
    (out "  no :baggage                 -> ~s" (getf *stock-got* :baggage))
    (check "nothing is sent by itself" (null (getf *stock-got* :baggage)))
    (call-stock url :baggage '("tenant.id" "api_key"))
    (out "  '(\"tenant.id\" \"api_key\")   -> ~s" (cdr (assoc "baggage" (getf *stock-got* :headers)
                                                             :test #'string=)))
    (out "  read by the stock service   -> ~s" (getf *stock-got* :baggage))
    (check "the named value arrives, the secret key does not"
           (equal '(("tenant.id" "Köln, west")) (getf *stock-got* :baggage)))))

(defun section-from-outside (url)
  (out "~%3. Headers from outside")
  (flet ((server-span (&rest headers)
           (clear)
           (http:request :get url :timeout 10 :headers headers)
           (named "GET /stock" *stock-spans*)))
    (let* ((good "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-00")
           (span (server-span (cons "traceparent" good) '("tracestate" . "vendor=1")))
           (sent (tel:inject-trace-context :span span)))
      (out "  ~a, vendor=1~%    is sent on as ~s" good sent)
      (check "trace id, the not-sampled flag and tracestate go on"
             (and (eql 0 (search "00-4bf92f3577b34da6a3ce929d0e0e4736-" (cdr (first sent))))
                  (uiop:string-suffix-p (cdr (first sent)) "-00")
                  (equal '("tracestate" . "vendor=1") (second sent)))))
    (let ((span (server-span '("traceparent" . "00-XYZ-1-01"))))
      (check "a malformed traceparent starts a new trace"
             (and span (null (tel:telemetry-span-parent-id span)))))))

(defun section-child-process ()
  (out "~%4. A child process gets the context in its environment")
  (tel:with-span ("run job" :kind :client)
    (let* ((env (loop for (name . value) in (tel:inject-trace-context)
                      collect (cons (string-upcase name) value)))
           (printed (nth-value 1 (proc:run '("sh" "-c" "printf %s \"$TRACEPARENT\"")
                                           :env env :output :string)))
           (context (tel:extract-trace-context (list (cons "TRACEPARENT" printed)))))
      (out "  the child printed ~a" printed)
      (check "the child knows its parent span"
             (equal (tel:telemetry-span-id tel:*current-span*)
                    (tel:trace-context-span-id context))))))

(defun section-no-recorder (url)
  (out "~%5. No telemetry set up")
  (let ((tel:*telemetry-backend* (tel:make-noop-telemetry-backend)))
    (call-stock url)
    (out "  the stock service got ~s" (getf *stock-got* :headers))
    (check "no header names a span that nobody records" (null (getf *stock-got* :headers)))))

(defun section-client-and-server (url server)
  (out "~%6. The HTTP client and server do it themselves, when told to")
  (tel:with-telemetry-attributes ("tenant.id" "west")
    (flet ((server-span (label trust &rest options)
             (clear)
             (setf (hs:server-trust-trace-context server) trust)
             (apply #'http:request :get url :timeout 10 options)
             (let* ((span (named "http.server.request" *stock-spans*))
                    (parent (tel:telemetry-span-parent-id span)))
               (out "  ~36a sent ~:[nothing    ~;traceparent~]  server span's parent ~a"
                    label (assoc "traceparent" (getf *stock-got* :headers) :test #'string=)
                    (or parent "-"))
               (and parent
                    (find parent (tel:recorded-spans *shop-spans*)
                          :key #'tel:telemetry-span-id :test #'equal)
                    t))))
      (check "by default the client sends nothing"
             (and (not (server-span "nothing set" nil)) (null (getf *stock-got* :headers))))
      (check "a host that is not named gets nothing"
             (and (not (server-span "client names another host" t
                                    :trace-context '("stock.internal")))
                  (null (getf *stock-got* :headers))))
      (check "by default the server does not believe it"
             (not (server-span "client on, server not" nil :trace-context t)))
      (check "both on: one trace"
             (server-span "client names this host, server on" t
                          :trace-context '("127.0.0.1") :trace-baggage '("tenant.id")))
      (out "  request-baggage -> ~s" (getf *stock-got* :claimed))
      (check "the application reads the baggage as a claim"
             (equal '(("tenant.id" "west")) (getf *stock-got* :claimed)))
      (flet ((from-proxy-p (request)
               (equal "edge-1" (hs:request-header request "X-Proxy"))))
        (check "a function decides per request"
               (and (server-span "server asks a function: proxy" #'from-proxy-p
                                 :trace-context t :headers '(("X-Proxy" . "edge-1")))
                    (not (server-span "server asks a function: other" #'from-proxy-p
                                      :trace-context t))))))))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *checks* 0 *failed* 0)
  ;; the server's threads see the global value, the caller the binding below
  (setf tel:*telemetry-backend* *stock-spans*)
  (out "telemetry-protocol ~a: W3C trace context"
       (asdf:component-version (asdf:find-system "telemetry-protocol")))
  (let* ((events (event-backend-libuv:make-libuv-backend))
         (http-backend-async:*event-backend-maker* (lambda () events))
         (event-protocol:*event-backend* events)
         (tel:*telemetry-backend* *shop-spans*)
         (server (hs:serve 'stock-app :port 0
                                      :backend (http-server-backend-async:make-async-backend)))
         (url (format nil "http://127.0.0.1:~d/stock" (hs:server-port server))))
    (unwind-protect
         (event-protocol:with-event-loop-var ((event-protocol:make-event-loop events))
           (let ((hp:*http-backend* (http-backend-async:make-async-backend)))
             (section-one-trace url)
             (section-baggage url)
             (section-from-outside url)
             (section-child-process)
             (section-no-recorder url)
             (section-client-and-server url server)))
      (hs:stop server)))
  (out "~%~d checks, ~d failed" *checks* *failed*)
  (zerop *failed*))
