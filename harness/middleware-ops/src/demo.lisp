;;;; harness-demos-middleware-ops: middleware-metrics 0.1.1 (METRICS-HANDLER,
;;;; HEALTH-HANDLER) and middleware-rate-limit 0.1.1 (RATE-LIMIT-HANDLER) on two
;;;; loopback Hunchentoot servers (http-server-protocol), hit over real HTTP by
;;;; http-backend-async on libuv.
;;;;
;;;;   ops server  (health-handler metrics-handler error-handler demo-router clack-handler)
;;;;   rate server (metrics-handler demo-router rate-limit-handler clack-handler)
;;;;
;;;; Both METRICS-HANDLERs record into one aggregating telemetry backend, so the
;;;; ops server's /metrics shows the rate server's 429s too. DEMO-ROUTER is a
;;;; tiny routing layer of the demo: it sets the request property :ROUTE to the
;;;; matched template, the way a router would.

(in-package #:harness-demos-middleware-ops)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *ops-port* 18521)
(defvar *rate-port* 18522)
(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun lines (string)
  (with-input-from-string (s string)
    (loop for line = (read-line s nil) while line collect line)))

(defun starts-with (prefix string)
  (and (>= (length string) (length prefix)) (string= prefix string :end2 (length prefix))))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

;;; Events seen by HANDLER-BIND in the server threads --------------------------------

(defvar *events* '())
(defvar *events-lock* (bt:make-lock "demo events"))

(defun log-event (control &rest args)
  (let ((line (apply #'format nil control args)))
    (bt:with-lock-held (*events-lock*) (push line *events*))))

(defun take-events ()
  "The events logged since the last call, oldest first."
  (bt:with-lock-held (*events-lock*)
    (prog1 (reverse *events*) (setf *events* '()))))

(defun show-events (&optional (prefix "  handler-bind saw: "))
  (let ((events (take-events)))
    (dolist (e events) (out "~a~a~%" prefix e))
    events))

;;; Routing and the app -----------------------------------------------------------------

(defparameter +routes+ '("/users/{id}" "/items/{id}" "/api/{name}" "/login" "/slow" "/boom"))

(defun split-path (path)
  (loop with start = 1
        for end = (position #\/ path :start start)
        collect (subseq path start end)
        while end do (setf start (1+ end))))

(defun match-route (path)
  "The template of +ROUTES+ PATH matches, or NIL. {x} matches one non-empty segment."
  (when (and (stringp path) (starts-with "/" path))
    (let ((segments (split-path path)))
      (find-if (lambda (template)
                 (let ((parts (split-path template)))
                   (and (= (length parts) (length segments))
                        (every (lambda (part segment)
                                 (if (starts-with "{" part)
                                     (plusp (length segment))
                                     (string= part segment)))
                               parts segments))))
               +routes+))))

(defclass demo-router (mw:handler) ()
  (:documentation "Sets the request property :ROUTE to the matched template."))

(defmethod mw:handle :around ((handler demo-router) (request mwc:clack-request))
  (let ((route (match-route (getf (mwc:clack-request-env request) :path-info))))
    (when route (setf (mw:request-property request :route) route))
    (call-next-method)))

(defun app (env)
  "The Clack app behind both stacks."
  (let ((path (getf env :path-info)))
    (cond ((equal path "/boom") (error "database on fire"))
          ((equal path "/slow")
           (sleep 0.15)
           (list 200 '(:content-type "text/plain") (list "slow ok")))
          ((match-route path) (list 200 '(:content-type "text/plain") (list (format nil "ok ~a" path))))
          (t (list 404 '(:content-type "text/plain") (list "not found"))))))

(defun map-error (request condition)
  "ERROR-HANDLER's function: any error → 500."
  (declare (ignore request))
  (list 500 '(:content-type "text/plain") (list (format nil "mapped: ~a" condition))))

;;; The client side --------------------------------------------------------------------

(defvar *tally* (make-hash-table :test 'equal)
  "(method status route) → requests the client saw, for every request that
METRICS-HANDLER should record.")

(defun tally (method status route)
  (incf (gethash (list (string-upcase (string method)) status (or route "-")) *tally* 0)))

(defun send (port method path &key headers route (recorded t))
  "METHOD PATH on 127.0.0.1:PORT → (values status response body). ROUTE is the
template the router should set; RECORDED says METRICS-HANDLER records it."
  (let* ((r (http:request method (format nil "http://127.0.0.1:~d~a" port path)
                          :headers headers :timeout 10 :max-redirects 0))
         (body (hp:response-body r))
         (body (if (stringp body) body (map 'string #'code-char body))))
    (when recorded
      (tally (if (member method '(:get :head :post :put :delete :options :patch)) method "_OTHER")
             (hp:response-status r) route))
    (values (hp:response-status r) r body)))

(defun header (response name)
  (hp:response-header response name))

;;; 1. The stacks ------------------------------------------------------------------------

(defvar *backend* nil "The aggregating telemetry backend both servers record into.")
(defvar *ops* nil "The ops server's handler.")
(defvar *rate* nil "The rate server's handler.")
(defvar *db-up* t "The readiness check's dependency.")

(pp:defpolicy demo-limits ()
  (permit :id "login-limit" :action "limit" :resource "/login" :obligation (limit 1 5))
  (forbid :id "banned-key" :action "request" :when (key "mallory")
          :feedback "Key mallory is banned."))

(defun api-key (request)
  "The rate-limit key: the X-Api-Key header, else the client address."
  (let* ((table (getf (mwc:clack-request-env request) :headers))
         (key (and (hash-table-p table) (gethash "x-api-key" table))))
    (or key (rl:client-address request))))

(defun make-stacks ()
  (setf *backend* (tel:make-aggregating-telemetry-backend)
        *db-up* t
        *ops* (mw:make-handler '(mm:health-handler mm:metrics-handler mw:error-handler
                                 demo-router mwc:clack-handler)
                               :app #'app
                               :metrics-backend *backend*
                               :error-function #'map-error
                               :health-checks (list (cons "event-loop" (lambda () t)))
                               :ready-checks (list (cons "db" (lambda () *db-up*))))
        *rate* (mw:make-handler '(mm:metrics-handler demo-router rl:rate-limit-handler
                                  mwc:clack-handler)
                                :app #'app
                                :metrics-backend *backend*
                                :metrics-path nil
                                :rate-limit '(3 2)
                                :rate-limit-key #'api-key
                                :rate-limit-policy 'demo-limits)))

(defun ops-app ()
  "The ops server's Clack app, inside a HANDLER-BIND that logs HEALTH-CHECK-FAILED."
  (let ((app (mwc:clack-app *ops*)))
    (lambda (env)
      (handler-bind ((mm:health-check-failed
                       (lambda (c)
                         (log-event "HEALTH-CHECK-FAILED name ~s kind ~s cause ~a"
                                    (mm:health-check-failed-name c)
                                    (mm:health-check-failed-kind c)
                                    (let ((cause (mm:health-check-failed-cause c)))
                                      (if cause (format nil "~s (~a)" (princ-to-string cause) (type-of cause)) "NIL"))))))
        (funcall app env)))))

(defvar *refusals* '())

(defun rate-app ()
  "The rate server's Clack app, inside a HANDLER-BIND for RATE-LIMITED (kept for
EXPLAIN-RATE-LIMIT) and RATE-LIMIT-STATE-ERROR (CONTINUE)."
  (let ((app (mwc:clack-app *rate*)))
    (lambda (env)
      (handler-bind ((rl:rate-limited
                       (lambda (c)
                         (bt:with-lock-held (*events-lock*)
                           (push (rl:rate-limited-decision c) *refusals*))
                         (log-event "RATE-LIMITED: ~a" c)))
                     (rl:rate-limit-state-error
                       (lambda (c)
                         (log-event "RATE-LIMIT-STATE-ERROR: ~a; invoking CONTINUE" c)
                         (invoke-restart 'continue))))
        (funcall app env)))))

(defun last-refusal ()
  (bt:with-lock-held (*events-lock*) (first *refusals*)))

(defun demo-stacks ()
  (out "ops server  http://127.0.0.1:~d/~%" *ops-port*)
  (out "  (make-handler '(health-handler metrics-handler error-handler demo-router clack-handler)~%")
  (out "                :metrics-backend B :error-function #'map-error~%")
  (out "                :health-checks ((\"event-loop\" . ...)) :ready-checks ((\"db\" . ...)))~%")
  (out "rate server http://127.0.0.1:~d/~%" *rate-port*)
  (out "  (make-handler '(metrics-handler demo-router rate-limit-handler clack-handler)~%")
  (out "                :metrics-backend B :metrics-path nil~%")
  (out "                :rate-limit '(3 2) :rate-limit-key #'api-key :rate-limit-policy 'demo-limits)~%")
  (out "B is one aggregating telemetry backend: /metrics on the ops server shows both.~%")
  (out "health-handler is outermost, so probes are not recorded as requests.~%")
  (out "demo-router sets :route to the matched template of ~{~a~^ ~}.~%" +routes+)
  (out "metrics-handler: path ~s, buckets ~{~a~^ ~}~%"
       (mm:metrics-handler-path *ops*) (mm:metrics-handler-buckets *ops*))
  (out "health-handler: ~s ~s; live checks ~{~a~^, ~}; ready checks ~{~a~^, ~}~%"
       (mm:health-handler-path *ops*) (mm:health-handler-ready-path *ops*)
       (mapcar #'car (mm:health-checks *ops* :live)) (mapcar #'car (mm:health-checks *ops* :ready)))
  (out "rate-limit-handler: limit ~s, store ~a, prefix ~s~%"
       (rl:rate-limit-handler-limit *rate*) (type-of (rl:rate-limit-handler-store *rate*))
       (rl:rate-limit-handler-prefix *rate*)))

;;; 2. Metrics ---------------------------------------------------------------------------

(defparameter +family+ "http_server_request_duration_seconds")

(defun demo-traffic ()
  (out "Requests on the ops server (status as the client saw it):~%")
  (loop for (method path route) in '((:get "/users/1" "/users/{id}")
                                     (:get "/users/2" "/users/{id}")
                                     (:get "/users/42" "/users/{id}")
                                     (:get "/items/7" "/items/{id}")
                                     (:post "/items/7" "/items/{id}")
                                     (:get "/slow" "/slow")
                                     (:get "/boom" "/boom")
                                     (:get "/no/such/page" nil))
        do (multiple-value-bind (status r body) (send *ops-port* method path :route route)
             (declare (ignore r))
             (out "  ~5a ~15a → ~d  ~a~%" method path status body)))
  (out "Three /users/N paths are one route, /users/{id}: the path is never a label.~%")
  (out "/boom raised \"database on fire\"; error-handler (inside metrics-handler) mapped it to 500.~%")
  (out "/no/such/page matched no route: its series has no http_route label.~%")
  (let ((orders (tel:get-instrument *backend* "app.orders" :counter :description "Orders placed.")))
    (tel:record orders 3 :attributes '("region" "eu"))
    (out "The app's own counter app.orders (3, region eu) recorded on the same backend B.~%")))

(defun scrape (&optional accept)
  "GET /metrics on the ops server → (values status content-type cache-control body lines)."
  (multiple-value-bind (status r body)
      (send *ops-port* :get "/metrics" :recorded nil
            :headers (and accept (list (cons "Accept" accept))))
    (values status (header r "content-type") (header r "cache-control") body (lines body))))

(defun count-lines (lines)
  (remove-if-not (lambda (l) (starts-with (format nil "~a_count{" +family+) l)) lines))

(defun demo-metrics ()
  (demo-traffic)
  (out "~%GET /metrics (no Accept):~%")
  (multiple-value-bind (status ctype cache body lines) (scrape)
    (declare (ignore body))
    (out "  ~d  Content-Type: ~a  Cache-Control: ~a~%" status ctype cache)
    (check status 200 "/metrics status")
    (check ctype "text/plain; version=0.0.4; charset=utf-8" "text Content-Type")
    (check cache "no-store" "/metrics no-store")
    (out "  the family's header and every _count line (the request counts):~%")
    (dolist (l lines)
      (when (or (search (format nil "# HELP ~a " +family+) l)
                (search (format nil "# TYPE ~a " +family+) l))
        (out "    ~a~%" l)))
    (dolist (l (count-lines lines)) (out "    ~a~%" l))
    (out "  /slow slept 0.15 s; its buckets around that:~%")
    (dolist (l lines)
      (when (and (search "http_route=\"/slow\"" l)
                 (or (search "le=\"0.1\"" l) (search "le=\"0.25\"" l)
                     (starts-with (format nil "~a_sum" +family+) l)))
        (out "    ~a~%" l)))
    (let ((slow-01 (find-if (lambda (l) (and (search "/slow" l) (search "le=\"0.1\"" l))) lines))
          (slow-025 (find-if (lambda (l) (and (search "/slow" l) (search "le=\"0.25\"" l))) lines)))
      (check (and slow-01 (subseq slow-01 (1+ (position #\Space slow-01 :from-end t)))) "0.0" "/slow not under 0.1 s")
      (check (and slow-025 (subseq slow-025 (1+ (position #\Space slow-025 :from-end t)))) "1.0" "/slow under 0.25 s"))
    (out "  the app's own counter on the same page:~%")
    (dolist (l lines) (when (search "app_orders" l) (out "    ~a~%" l)))
    (check (count-if (lambda (l) (starts-with "app_orders_total{region=\"eu\"} 3" l)) lines) 1
           "app counter on /metrics")
    (check (length (count-lines lines)) 6 "six series: users, items GET, items POST, slow, boom 500, no route"))
  (out "~%GET /metrics with Accept: application/openmetrics-text; version=1.0.0:~%")
  (multiple-value-bind (status ctype cache body lines)
      (scrape "application/openmetrics-text; version=1.0.0")
    (declare (ignore cache body))
    (out "  ~d  Content-Type: ~a~%" status ctype)
    (check ctype "application/openmetrics-text; version=1.0.0; charset=utf-8" "OpenMetrics Content-Type")
    (dolist (l lines)
      (when (or (search (format nil "# TYPE ~a " +family+) l)
                (search (format nil "# UNIT ~a " +family+) l))
        (out "    ~a~%" l)))
    (out "    ~a~%" (find-if (lambda (l) (search "http_route=\"/users/{id}\"" l)) (count-lines lines)))
    (out "    ... last line: ~a~%" (car (last lines)))
    (check (car (last lines)) "# EOF" "OpenMetrics ends with # EOF"))
  (out "~%The /metrics requests themselves are not recorded (no series for them above).~%"))

;;; 3. Health ------------------------------------------------------------------------------

(defvar *probes* 0 "Health probes sent in section 3.")

(defun probe (path)
  (incf *probes*)
  (multiple-value-bind (status r body) (send *ops-port* :get path :recorded nil)
    (out "  GET ~a → ~d (~a)~%" path status (header r "cache-control"))
    (dolist (l (lines body)) (out "      ~a~%" l))
    status))

(defun total-requests ()
  "The sum of every request-duration _count on the ops server's /metrics."
  (loop for l in (count-lines (nth-value 4 (scrape)))
        sum (parse-integer l :start (1+ (position #\Space l :from-end t)) :junk-allowed t)))

(defun demo-health (&aux (before (total-requests)))
  (setf *probes* 0)
  (out "a) Everything up:~%")
  (check (probe "/healthz") 200 "healthz up")
  (check (probe "/readyz") 200 "readyz up")
  (check (show-events) nil "no failures signalled")
  (out "~%b) The db readiness check returns NIL (*db-up* := NIL):~%")
  (setf *db-up* nil)
  (check (probe "/readyz") 503 "readyz db down")
  (show-events)
  (check (probe "/healthz") 200 "healthz still 200: db is a readiness check")
  (out "~%c) A liveness check that signals an error, added with REGISTER-HEALTH-CHECK:~%")
  (mm:register-health-check *ops* "disk" (lambda () (error "disk /var is full")))
  (check (probe "/healthz") 503 "healthz disk error")
  (let ((events (show-events)))
    (check (length events) 1 "one HEALTH-CHECK-FAILED for healthz"))
  (check (probe "/readyz") 503 "readyz: live and ready both fail")
  (let ((events (show-events)))
    (check (length events) 2 "two HEALTH-CHECK-FAILED for readyz"))
  (out "  The error stays inside the check: a 503, never a debugger or a 500.~%")
  (out "~%d) RUN-HEALTH-CHECKS in process, :READY (no handler-bind here: the signal goes nowhere):~%")
  (multiple-value-bind (passed results) (mm:run-health-checks *ops* :ready)
    (out "  passed-p ~s~%" passed)
    (loop for (name ok cause) in results
          do (out "  ~10a ~:[failed~;ok~]~@[ cause ~a~]~%" name ok (and cause (type-of cause))))
    (check passed nil "in-process run fails"))
  (take-events)
  (out "~%e) Recovered: db back up, the disk check replaced in place, then removed:~%")
  (setf *db-up* t)
  (mm:register-health-check *ops* "disk" (lambda () t))
  (out "  live checks now ~{~a~^, ~}~%" (mapcar #'car (mm:health-checks *ops* :live)))
  (check (probe "/healthz") 200 "healthz recovered")
  (out "  UNREGISTER-HEALTH-CHECK \"disk\" → ~s~%" (mm:unregister-health-check *ops* "disk"))
  (check (probe "/readyz") 200 "readyz recovered")
  (check (show-events) nil "no failures after recovery")
  (out "~%f) The probes above on /metrics: health-handler sits outside metrics-handler,~%")
  (out "   the order middleware-metrics 0.1.1's README now gives (middleware-metrics#2).~%")
  (let ((after (total-requests)))
    (out "  requests recorded: ~d before, ~d after ~d probes~%" before after *probes*)
    (check after before "probes not recorded as requests")))

;;; 4. Rate limits ----------------------------------------------------------------------------

(defun rate (path key &key (route (match-route path)))
  "GET PATH on the rate server with X-Api-Key KEY (NIL: none); print one line."
  (multiple-value-bind (status r)
      (send *rate-port* :get path :route route
            :headers (and key (list (cons "X-Api-Key" key))))
    (out "  ~8a GET ~7a → ~d  Limit ~a Remaining ~a Reset ~a Policy ~s~@[ Retry-After ~a~]~%"
         (or key "(none)") path status
         (or (header r "ratelimit-limit") "-") (or (header r "ratelimit-remaining") "-")
         (or (header r "ratelimit-reset") "-") (or (header r "ratelimit-policy") "-")
         (header r "retry-after"))
    (values status r)))

(defun statuses (path key n)
  (loop repeat n collect (rate path key)))

(defun demo-burst ()
  (out "a) Burst: :rate-limit '(3 2) is 3 requests per 2 s, one token back every 2/3 s.~%")
  (out "   Four quick requests with X-Api-Key alice:~%")
  (check (statuses "/api/x" "alice" 4) '(200 200 200 429) "burst of 3 then 429")
  (show-events)
  (out "~%b) Two keys: bob has his own bucket; a request with no key uses the client address:~%")
  (check (rate "/api/x" "bob") 200 "bob not limited by alice")
  (check (rate "/api/x" nil) 200 "no key: 127.0.0.1")
  (check (rate "/api/x" "alice") 429 "alice still empty")
  (show-events)
  (out "~%c) Refill on the real clock: sleep 0.7 s, one token is back for alice:~%")
  (sleep 0.7)
  (check (statuses "/api/x" "alice" 2) '(200 429) "one token after 0.7 s")
  (show-events)
  (out "   sleep 2.1 s, the bucket is full again:~%")
  (sleep 2.1)
  (check (statuses "/api/x" "alice" 4) '(200 200 200 429) "full bucket after 2 s")
  (show-events))

(defun demo-policy ()
  (out "The :rate-limit-policy layer DEMO-LIMITS (policy-protocol DEFPOLICY):~%")
  (out "  (permit :id \"login-limit\" :action \"limit\" :resource \"/login\" :obligation (limit 1 5))~%")
  (out "  (forbid :id \"banned-key\" :action \"request\" :when (key \"mallory\")~%")
  (out "          :feedback \"Key mallory is banned.\")~%")
  (out "It is an inner layer: it adds a limit and refuses, it cannot loosen.~%")
  (out "~%a) /login has both limits, 3 per 2 s and 1 per 5 s:~%")
  (check (statuses "/login" "carol" 2) '(200 429) "login 1 per 5 s")
  (show-events)
  (let ((d (last-refusal)))
    (out "   EXPLAIN-RATE-LIMIT of that refusal:~%")
    (dolist (l (lines (rl:explain-rate-limit d))) (out "     ~a~%" l))
    (out "   buckets taken: ~{~a~^; ~}~%"
         (mapcar (lambda (b) (format nil "~d/~ds ~:[empty, retry after ~d s~;allowed, ~*~d left~]"
                                     (rl:bucket-limit b) (rl:bucket-period b) (rl:bucket-allowed-p b)
                                     (rl:bucket-retry-after b) (rl:bucket-remaining b)))
                 (rl:rate-limit-decision-buckets d)))
    (check (rl:rate-limit-decision-retry-after d) 5 "login retry after 5 s"))
  (out "   carol on /api/x after the two /login calls:~%")
  (multiple-value-bind (status r) (rate "/api/x" "carol")
    (check status 200 "carol /api/x allowed")
    (out "   Remaining ~a: the refused /login still took a token from the 3/2 s bucket~%"
         (header r "ratelimit-remaining"))
    (out "   (buckets are taken in order up to the first empty one, as the spec says).~%"))
  (out "~%b) The banned key: a forbid in step 2, no bucket was empty, so no Retry-After:~%")
  (check (rate "/api/x" "mallory") 429 "mallory refused")
  (show-events)
  (let ((d (last-refusal)))
    (out "   EXPLAIN-RATE-LIMIT:~%")
    (dolist (l (lines (rl:explain-rate-limit d))) (out "     ~a~%" l))
    (check (rl:rate-limit-decision-retry-after d) nil "banned: no retry-after"))
  (out "~%c) CHECK-RATE-LIMIT in process on a fresh request (key erin, path /api/y), allowed:~%")
  (let* ((headers (let ((h (make-hash-table :test 'equal)))
                    (setf (gethash "x-api-key" h) "erin")
                    h))
         (request (make-instance 'mwc:clack-request
                                 :env (list :request-method :get :path-info "/api/y"
                                            :headers headers :remote-addr "127.0.0.1")))
         (d (rl:check-rate-limit *rate* request)))
    (out "   allowed-p ~s, key ~s, headers ~s~%" (rl:rate-limit-decision-allowed-p d)
         (rl:rate-limit-decision-key d) (rl:rate-limit-headers d))
    (dolist (l (lines (rl:explain-rate-limit d))) (out "     ~a~%" l))
    (check (rl:rate-limit-decision-allowed-p d) t "erin allowed")))

(defun demo-state-error ()
  (let ((key "rate-limit:dave:3/2"))
    (out "The store is a cache-protocol backend (~a). Put junk under ~s:~%"
         (type-of (rl:rate-limit-handler-store *rate*)) key)
    (cache:cache-put (rl:rate-limit-handler-store *rate*) key "garbage" :ttl 60)
    (check (rate "/api/x" "dave") 200 "dave after CONTINUE")
    (let ((events (show-events)))
      (check (length events) 1 "one state error"))
    (out "The rate server's HANDLER-BIND invoked CONTINUE: dave starts from a full bucket.~%")
    (out "The stored value now: ~s~%" (cache:cache-get (rl:rate-limit-handler-store *rate*) key))))

(defun run-threads (n body)
  "Run (funcall BODY i) in N threads; join them; their values in order."
  (let ((threads (loop for i below n
                       collect (let ((i i))
                                 (bt:make-thread (lambda () (funcall body i))
                                                 :name (format nil "client ~d" i))))))
    (mapcar #'bt:join-thread threads)))

(defun demo-threads ()
  (demo-same-instant)
  (demo-client-threads))

(defun demo-429-metrics ()
  (out "The rate server's metrics-handler records into B; the ops server's /metrics:~%")
  (let ((lines (nth-value 4 (scrape))))
    (dolist (l (count-lines lines))
      (when (or (search "/api/{name}" l) (search "/login" l)) (out "  ~a~%" l))))
  (out "demo-router is outside rate-limit-handler, so 429s carry the route too.~%"))

;;; 5. prometheus_client ----------------------------------------------------------------------

(defparameter *prometheus-client* "prometheus-client==0.26.0")

(defun uv-available-p ()
  (handler-case (zerop (proc:run '("uv" "--version") :output nil :error-output nil :timeout 60))
    (error () nil)))

(defun demo-python ()
  (if (not (uv-available-p))
      (out "uv is not on PATH: the prometheus_client cross-check is skipped.~%")
      (let ((script (namestring (asdf:system-relative-pathname "harness-demos-middleware-ops"
                                                               "python/prom_check.py"))))
        (out "uv run --no-project --with ~a python -I python/prom_check.py <url>~%" *prometheus-client*)
        (out "scrapes /metrics in both formats, parses them with prometheus_client's parsers~%")
        (out "(OpenMetrics strict) and prints the request counts it reads:~%~%")
        (multiple-value-bind (code stdout stderr)
            (proc:run (list "uv" "run" "--no-project" "--quiet" "--with" *prometheus-client*
                            "python" "-I" script
                            (format nil "http://127.0.0.1:~d/metrics" *ops-port*))
                      :output :string :error-output :string :timeout 600)
          (let ((py-lines (lines stdout)))
            (dolist (l py-lines) (out "  py| ~a~%" l))
            (dolist (l (lines stderr)) (out "  py! ~a~%" l))
            (check code 0 "prom_check.py exit code")
            (let ((theirs (sort (remove-if-not (lambda (l) (starts-with "count " l)) py-lines) #'string<))
                  (ours (let (acc)
                          (maphash (lambda (k n)
                                     (destructuring-bind (m s r) k
                                       (push (format nil "count ~a ~d ~a ~d" m s r n) acc)))
                                   *tally*)
                          (sort acc #'string<))))
              (out "~%The client's own tally (method, status it saw, route it asked for):~%")
              (dolist (l ours) (out "  ~a~%" l))
              (check theirs ours "prometheus_client's counts = what the client saw")
              (out "~:[MISMATCH between the tally and prometheus_client~;prometheus_client's counts match the client's tally line for line (~d series).~]~%"
                   (equal theirs ours) (length ours))))))))

;;; Entry ------------------------------------------------------------------------------------

(defun run-demos ()
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend
        *checks* 0 *mismatches* 0 *failed-sections* '() *events* '() *refusals* '())
  (clrhash *tally*)
  (let* ((*print-pretty* nil)
         (hp:*http-backend* (http-backend-async:make-async-backend))
         (hp:*http-client* (hp:make-http-client hp:*http-backend*)))
    (out "middleware-metrics ~a, middleware-rate-limit ~a on middleware-protocol ~a,~%"
         (version-of "middleware-metrics") (version-of "middleware-rate-limit")
         (version-of "middleware-protocol"))
    (out "middleware-backend-clack ~a, telemetry-protocol ~a, policy-protocol ~a, cache-protocol ~a,~%"
         (version-of "middleware-backend-clack") (version-of "telemetry-protocol")
         (version-of "policy-protocol") (version-of "cache-protocol"))
    (out "http-server-protocol ~a + hunchentoot backend ~a, http-backend-async ~a on event-backend-libuv ~a~%"
         (version-of "http-server-protocol") (version-of "http-server-backend-hunchentoot")
         (version-of "http-backend-async") (version-of "event-backend-libuv"))
    (out "(~a ~a)~%" (lisp-implementation-type) (lisp-implementation-version))
    (make-stacks)
    (srv:with-server (ops (ops-app) :port *ops-port*)
      (srv:with-server (rate (rate-app) :port *rate-port*)
        (out "serving: ops ~a:~d, rate ~a:~d (Hunchentoot)~%" (srv:server-host ops) (srv:server-port ops) (srv:server-host rate) (srv:server-port rate))
        (section "1. Two stacks on two loopback Hunchentoot servers" (demo-stacks))
        (section "2. /metrics: request durations by method, status and route" (demo-metrics))
        (section "3. /healthz and /readyz: 200 → 503 → 200, HEALTH-CHECK-FAILED" (demo-health))
        (section "4. Rate limits: burst, 429 + Retry-After + RateLimit-*, two keys, refill" (demo-burst))
        (section "5. A policy layer: a stricter route limit, a banned key, EXPLAIN-RATE-LIMIT" (demo-policy))
        (section "6. RATE-LIMIT-STATE-ERROR and its CONTINUE restart" (demo-state-error))
        (section "7. One instant, then 8 client threads against one bucket" (demo-threads))
        (section "8. 429s on /metrics" (demo-429-metrics))
        (section "9. prometheus_client reads the scrape" (demo-python))))
    (out "~&~%servers stopped~%")
    (banner "Summary")
    (out "~d checks, ~d mismatches~@[, sections stopped on an error: ~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (and (zerop *mismatches*) (null *failed-sections*))))

;;; 7. Threads, and one instant (appended: called from DEMO-THREADS) ------------------

(defvar *same-instant-admits* 3)

(defparameter +issue-2+ "https://github.com/egao1980/middleware-rate-limit/issues/2")

(defun plain-request (key)
  (let ((headers (make-hash-table :test 'equal)))
    (setf (gethash "x-api-key" headers) key)
    (make-instance 'mwc:clack-request
                   :env (list :request-method :get :path-info "/api/x"
                              :headers headers :remote-addr "127.0.0.1"))))

(defun same-instant (limit n)
  "N CHECK-RATE-LIMIT calls at one clock reading on a fresh handler with LIMIT."
  (let ((h (mw:make-handler '(rl:rate-limit-handler mwc:clack-handler)
                            :app #'app :rate-limit limit :rate-limit-key #'api-key
                            :rate-limit-clock (lambda () 1000))))
    (loop repeat n
          collect (rl:rate-limit-decision-allowed-p (rl:check-rate-limit h (plain-request "k"))))))

(defun demo-same-instant ()
  (out "a) One thread, in process, a fixed clock: a full bucket admits N at once.~%")
  (let ((three (same-instant '(3 2) 4))
        (four (same-instant '(4 2) 5))
        (seven (same-instant '(7 3) 8)))
    (out "   (3 2), 4 calls at t=1000: ~s~%" three)
    (out "   (4 2), 5 calls at t=1000: ~s~%" four)
    (out "   (7 3), 8 calls at t=1000: ~s~%" seven)
    (check four '(t t t t nil) "(4 2) admits 4 at one instant")
    (check three '(t t t nil) "(3 2) admits 3 at one instant")
    (check (count t seven) 7 "(7 3) admits 7 at one instant")
    (out "   2 s / 3 and 3 s / 7 are not whole us: 0.1.0 admitted N-1 here. Fixed in 0.1.1,~%")
    (out "   the TAT is kept in 1/N us ticks (~a).~%" +issue-2+)
    (setf *same-instant-admits* (count t three))))

(defun demo-client-threads ()
  (let* ((real-clock (rl:rate-limit-handler-clock *rate*))
         (frozen (funcall real-clock))
         (threads 8) (per-thread 5))
    (out "~%b) Over HTTP, 8 client threads against one bucket. The rate server's clock is~%")
    (out "   frozen (setf RATE-LIMIT-HANDLER-CLOCK), so no token comes back. Each thread has~%")
    (out "   its own http-backend-async client on its own libuv loop and sends ~d requests~%" per-thread)
    (out "   with X-Api-Key burst; Hunchentoot answers on its worker threads; the bucket~%")
    (out "   goes through CACHE-CAS. The count admitted must equal the one-thread count~%")
    (out "   above (~d): no over-admission under contention.~%" *same-instant-admits*)
    (setf (rl:rate-limit-handler-clock *rate*) (lambda () frozen))
    (unwind-protect
         (let* ((results
                  (run-threads
                   threads
                   (lambda (i)
                     (declare (ignore i))
                     (let* ((hp:*http-backend* (http-backend-async:make-async-backend))
                            (hp:*http-client* (hp:make-http-client hp:*http-backend*)))
                       (loop repeat per-thread
                             collect (hp:response-status
                                      (http:request :get (format nil "http://127.0.0.1:~d/api/x" *rate-port*)
                                                    :headers '(("X-Api-Key" . "burst"))
                                                    :timeout 20 :max-redirects 0)))))))
                (all (reduce #'append results)))
           (loop for s in all do (tally :get s "/api/{name}"))
           (out "   ~d requests: ~d × 200, ~d × 429; all 8 threads joined~%"
                (length all) (count 200 all) (count 429 all))
           (check (count 200 all) *same-instant-admits* "admitted under contention = one-thread count")
           (check (count 429 all) (- (* threads per-thread) *same-instant-admits*) "the rest refused")
           (let ((events (take-events)))
             (out "   handler-bind saw ~d RATE-LIMITED signals (one per refusal)~%"
                  (count-if (lambda (e) (starts-with "RATE-LIMITED" e)) events))))
      (setf (rl:rate-limit-handler-clock *rate*) real-clock))))
