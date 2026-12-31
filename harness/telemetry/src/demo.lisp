;;;; telemetry-protocol 0.3.1: Prometheus text 0.0.4 and OpenMetrics 1.0
;;;; exposition (telemetry-protocol#5), end to end: record, render, serve on
;;;; loopback, scrape, and check against prometheus_client.

(in-package #:harness-demos-telemetry)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (ok label)
  "Count one self-check; print it only when it fails. Returns OK."
  (incf *checks*)
  (unless ok
    (incf *mismatches*)
    (out "  !! MISMATCH: ~a~%" label))
  ok)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun indent (text &optional (prefix "  "))
  "Print TEXT with PREFIX before each line."
  (with-input-from-string (s text)
    (loop for line = (read-line s nil) while line
          do (out "~a~a~%" prefix line))))

(defun lines (text)
  (with-input-from-string (s text)
    (loop for line = (read-line s nil) while line collect line)))

(defun prefixed (prefix text)
  "Lines of TEXT that start with PREFIX."
  (remove-if-not (lambda (l) (eql 0 (search prefix l))) (lines text)))

(defun here (relative)
  (asdf:system-relative-pathname "harness-demos-telemetry" relative))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun +inf () (binary-protocol:bits-float #x7ff0000000000000 64))
(defun -inf () (binary-protocol:bits-float #xfff0000000000000 64))
(defun nan ()
  "A quiet double NaN with the sign bit set."
  (binary-protocol:bits-float #xfff8000000000000 64))

(defun non-finite-name (value)
  "\"NaN\", \"+infinity\" or \"-infinity\" for such a double, else NIL."
  (when (typep value 'double-float)
    (let ((bits (binary-protocol:float-bits value 64)))
      (cond ((/= #x7ff (ldb (byte 11 52) bits)) nil)
            ((plusp (ldb (byte 52 0) bits)) "NaN")
            ((logbitp 63 bits) "-infinity")
            (t "+infinity")))))

;;; The scenario: a fake request handler loop --------------------------------------
;;; One list of operations drives both sides: the demo records it with
;;; telemetry-protocol, and python/prom_check.py replays the same lines with
;;; prometheus_client (section 10).

(defun make-rng (seed)
  "A small LCG: (funcall rng n) → an integer in [0, n). Same run, same numbers."
  (let ((s seed))
    (lambda (n)
      (setf s (mod (+ (* s 1103515245) 12345) 2147483648))
      (mod (ash s -16) n))))

(defun ms-string (ms)
  "Milliseconds as a decimal number of seconds: 37 → \"0.037\"."
  (format nil "~d.~3,'0d" (floor ms 1000) (mod ms 1000)))

(defun make-events (&key (n 40) (seed 20261205))
  "The request loop as a list of operations:
  (:req method route status ms bytes) (:active ±1) (:queue name depth done)."
  (let ((rng (make-rng seed))
        (events '()))
    (flet ((emit (e) (push e events)))
      (dotimes (i n)
        (let* ((route (case (funcall rng 10)
                        ((0 1) "/healthz")
                        ((2 3 4 5) "/api/items")
                        (t "/api/items/{id}")))
               (method (if (string= route "/healthz")
                           "GET"
                           (case (funcall rng 9)
                             ((0 1 2 3 4 5) "GET")
                             ((6 7) "POST")
                             (t "DELETE"))))
               (status (if (string= route "/healthz")
                           200
                           (case (funcall rng 10)
                             (8 404) (9 500) (t 200))))
               (ms (cond ((string= route "/healthz") (1+ (funcall rng 3)))
                         ((zerop (funcall rng 15)) (+ 1000 (funcall rng 800)))
                         (t (+ 2 (funcall rng 400)))))
               (bytes (cond ((string= route "/healthz") 2)
                            ((= status 404) 0)
                            ((= status 500) 75)
                            ((string= method "POST") (+ 50 (funcall rng 550)))
                            ((string= route "/api/items") (+ 2000 (funcall rng 13000)))
                            (t (+ 200 (funcall rng 2800))))))
          (emit '(:active 1))
          (emit (list :req method route status ms bytes))
          ;; The last two requests are still in flight at the end.
          (when (< i (- n 2)) (emit '(:active -1)))
          (when (zerop (mod (1+ i) 10))
            (emit (list :queue "email" (funcall rng 30) (funcall rng 10)))
            (emit (list :queue "thumbnails" (funcall rng 30) (funcall rng 10)))))))
    (nreverse events)))

(defstruct app
  backend requests active duration body-size queue-depth processed)

(defun make-app-metrics ()
  "A fresh aggregating backend with the request handler's instruments."
  (let ((b (tel:make-aggregating-telemetry-backend)))
    (make-app
     :backend b
     :requests (tel:get-instrument b "http.server.requests" :counter
                                   :description "Requests handled.")
     :active (tel:get-instrument b "http.server.active_requests" :up-down-counter
                                 :unit "{request}" :description "Requests in flight.")
     :duration (tel:get-instrument b "http.server.request.duration" :histogram
                                   :unit "s" :description "Time to answer a request."
                                   :boundaries '(0.005d0 0.01d0 0.025d0 0.05d0
                                                 0.1d0 0.25d0 0.5d0 1))
     ;; No :boundaries: the OTel defaults 0 5 10 25 … 10000.
     :body-size (tel:get-instrument b "http.server.response.body.size" :histogram
                                    :unit "By" :description "Response body size.")
     :queue-depth (tel:get-instrument b "jobs.queue.depth" :gauge
                                      :description (format nil "Jobs waiting.~%Per queue, \\ shards summed."))
     ;; A trailing _total is dropped and put back once.
     :processed (tel:get-instrument b "jobs.processed_total" :counter
                                    :description "Jobs done."))))

(defun play (app events)
  (dolist (e events)
    (ecase (first e)
      (:active (tel:record (app-active app) (second e)))
      (:req
       (destructuring-bind (method route status ms bytes) (rest e)
         (tel:record (app-requests app) 1
                     :attributes (list "http.request.method" method
                                       "http.route" route
                                       "http.response.status_code" status))
         ;; A double, as prometheus_client's float("0.037"), so the sums agree.
         (tel:record (app-duration app) (coerce (/ ms 1000) 'double-float)
                     :attributes (list "http.request.method" method "http.route" route))
         (tel:record (app-body-size app) bytes :attributes (list "http.route" route))))
      (:queue
       (destructuring-bind (queue depth done) (rest e)
         (tel:record (app-queue-depth app) depth :attributes (list "queue" queue))
         (tel:record (app-processed app) done :attributes (list "queue" queue)))))))

(defun write-events (events path build)
  "The same operations as tab-separated lines for prom_check.py."
  (with-open-file (s path :direction :output :if-exists :supersede
                          :external-format :utf-8)
    (format s "build~c~a~c~a~%" #\Tab (first build) #\Tab (second build))
    (dolist (e events)
      (ecase (first e)
        (:active (format s "active~c~@d~%" #\Tab (second e)))
        (:req (destructuring-bind (method route status ms bytes) (rest e)
                (format s "req~{~c~a~}~%"
                        (list #\Tab method #\Tab route #\Tab status
                              #\Tab (ms-string ms) #\Tab bytes))))
        (:queue (destructuring-bind (q depth done) (rest e)
                  (format s "queue~c~a~c~d~c~d~%" #\Tab q #\Tab depth #\Tab done)))))))

(defvar *app* nil "The scenario's instruments, shared by sections 1, 7, 8 and 10.")
(defvar *events* nil)

;;; 1. The request loop, text 0.0.4 -------------------------------------------------

(defun demo-scenario ()
  (setf *events* (make-events)
        *app* (make-app-metrics))
  (play *app* *events*)
  (let ((reqs (remove :req *events* :key #'first :test-not #'eq)))
    (out "~d requests through a fake handler (seeded, so every run is the same):~%"
         (length reqs))
    (out "  ~{~a~^, ~}~%"
         (loop for e in (subseq reqs 0 6)
               collect (destructuring-bind (m r s ms b) (rest e)
                         (format nil "~a ~a ~d ~a s ~d B" m r s (ms-string ms) b))))
    (out "  … then two left in flight, and a queue snapshot every 10 requests.~%~%")
    (let ((text (tel:render-prometheus (app-backend *app*))))
      (out "(render-prometheus backend) — text 0.0.4:~%")
      (indent text "  | ")
      (check (= (length reqs)
                (reduce #'+ (mapcar (lambda (l) (parse-integer l :start (1+ (position #\Space l :from-end t))
                                                                 :junk-allowed t))
                                    (prefixed "http_server_requests_total{" text))))
             "request counter sums to the number of requests")
      (check (member "http_server_active_requests 2.0" (lines text) :test #'string=)
             "two requests still in flight")
      (check (not (search "_created" text)) "no _created series"))))

;;; 2. OpenMetrics, content types, streams ----------------------------------------

(defun demo-openmetrics ()
  (let* ((b (app-backend *app*))
         (om (tel:render-prometheus b :format :openmetrics))
         (text (tel:render-prometheus b)))
    (out "(render-prometheus backend :format :openmetrics), the lines that differ from text 0.0.4:~%")
    (let ((text-lines (lines text)))
      (dolist (l (lines om))
        (unless (member l text-lines :test #'string=)
          (out "  | ~a~%" l))))
    (out "~%The counter's # TYPE names the family without _total in OpenMetrics, # UNIT~%")
    (out "appears for families with a unit, HELP also escapes \\\", and the text ends in # EOF.~%")
    (check (eql 0 (search "# EOF" (car (last (lines om))))) "OpenMetrics ends with # EOF")
    (check (member "# TYPE http_server_requests counter" (lines om) :test #'string=)
           "OpenMetrics counter TYPE without _total")
    (check (member "# TYPE http_server_requests_total counter" (lines text) :test #'string=)
           "text 0.0.4 counter TYPE with _total")
    (out "~%(prometheus-content-type :prometheus)  → ~s~%" (tel:prometheus-content-type :prometheus))
    (out "(prometheus-content-type :openmetrics) → ~s~%" (tel:prometheus-content-type :openmetrics))
    (let* ((streamed (make-string-output-stream))
           (ret (tel:render-prometheus b :format :openmetrics :stream streamed)))
      (out "~%:stream s returns ~s and writes ~d characters, string= to the string result: ~a~%"
           ret (length (get-output-stream-string streamed))
           (check (string= om (tel:render-prometheus b :format :openmetrics))
                  "stream and string render agree")))
    (out ":stream t writes to *standard-output*; a backend with one never-recorded instrument:~%")
    (let ((empty (tel:make-aggregating-telemetry-backend)))
      (tel:get-instrument empty "never.recorded" :counter)
      (out "  text 0.0.4 → ~s, OpenMetrics → " (tel:render-prometheus empty))
      (tel:render-prometheus empty :format :openmetrics :stream t)
      (check (string= "" (tel:render-prometheus empty)) "no family for an unrecorded instrument"))))

;;; 3. Histogram boundaries ---------------------------------------------------------

(defun bucket-line (text name)
  (mapcar (lambda (l)
            (let ((le (subseq l (+ 4 (search "le=\"" l)) (position #\" l :start (+ 4 (search "le=\"" l))))))
              (format nil "~a:~a" le (subseq l (1+ (position #\Space l :from-end t))))))
          (prefixed (format nil "~a_bucket" name) text)))

(defun demo-histograms ()
  (let ((b (tel:make-aggregating-telemetry-backend)))
    (let ((h (tel:get-instrument b "default.bounds" :histogram)))
      (dolist (v '(0 3 5 7.5d0 120 9999 10000 10001)) (tel:record h v))
      (out "No :boundaries → the OTel defaults. Observations 0 3 5 7.5 120 9999 10000 10001:~%  ~{~a~^ ~}~%"
           (bucket-line (tel:render-prometheus b) "default_bounds")))
    (let ((h (tel:get-instrument b "messy.bounds" :histogram
                                 :boundaries (list 10 1 5 5.0d0 (+inf) (nan) 1/4))))
      (dolist (v (list 1/4 1 2 6 11 (+inf))) (tel:record h v))
      (out "~%:boundaries (10 1 5 5.0 +Inf NaN 1/4) → sorted, duplicates and non-finite ones dropped.~%")
      (out "Observations 1/4 1 2 6 11 +Inf:~%  ~{~a~^ ~}~%"
           (bucket-line (tel:render-prometheus b) "messy_bounds"))
      (check (equal (bucket-line (tel:render-prometheus b) "messy_bounds")
                    '("0.25:1.0" "1.0:2.0" "5.0:3.0" "10.0:4.0" "+Inf:6.0"))
             "messy boundaries cleaned"))
    (let ((h (tel:get-instrument b "nan.obs" :histogram :boundaries '(1 2))))
      (dolist (v (list 0.5d0 (nan) 1.5d0)) (tel:record h v))
      (let ((text (tel:render-prometheus b)))
        (out "~%A NaN observation (0.5 NaN 1.5 on bounds 1 2) adds to _sum only: it is in no bucket,~%")
        (out "not even +Inf, and not in _count, as in prometheus_client:~%")
        (let ((py (python-lines '("nan-histogram"))))
          (out "  ~31a ~a~%" "telemetry-protocol" (if py "prometheus_client" ""))
          (loop for l in (prefixed "nan_obs" text)
                for i from 0
                do (out "  ~31a ~a~%" l (or (nth i py) "")))
          (when py
            (check (equal (prefixed "nan_obs" text) py) "NaN histogram lines equal prometheus_client's")))
        (out "(telemetry-protocol#11, fixed in 0.3.1)~%")))))

;;; 4. Names and labels -------------------------------------------------------------

(defun demo-names ()
  (out "(prometheus-name name :unit u :kind k):~%")
  (dolist (row `(("http.server.request.duration" "s" :histogram)
                 ("http.server.active_requests" "{request}" :up-down-counter)
                 ("jobs.processed_total" nil :counter)
                 ("jobs.processed_total" nil :gauge)
                 ("payload" "By" :counter)
                 ("cpu.utilization" "1" :gauge)
                 ("db-client.wait" "ms" :histogram)
                 ("rtt_seconds" "s" :gauge)
                 ("queue.depth" "items" :gauge)
                 ("9lives" nil :gauge)
                 ("tokens/sec rate" nil :gauge)
                 ("ns:sub.metric" nil :gauge)
                 ("über.count" nil :counter)
                 ("_total" nil :counter)
                 (:my-keyword-metric nil :counter)))
    (destructuring-bind (name unit kind) row
      (out "  ~30s ~11s ~16s → ~a~%" name unit kind (tel:prometheus-name name :unit unit :kind kind))))
  (let* ((b (tel:make-aggregating-telemetry-backend))
         (g (tel:get-instrument b "label.demo" :gauge)))
    (out "~%Attributes become labels: keys mapped like names (no colon), values PRINC-ed and~%")
    (out "escaped, label names sorted. Each row is one RECORD on a gauge:~%")
    (loop for attrs in (list '(:http.method :get :zone "eu-1")
                             (list "path" (format nil "a\"b\\c~%d"))
                             '("http.method" "first" :http.method "second")
                             '("1st-label" 1 "ratio" 1/3)
                             '("float.double" 0.5d0 "float.single" 0.5f0)
                             '("auth.token" "made-up-not-a-secret" "user" "ann"))
          for v from 1
          do (tel:record g v :attributes attrs))
    (let ((text (tel:render-prometheus b)))
      (loop for attrs in (list "(:http.method :get :zone \"eu-1\")"
                               "(\"path\" \"a\\\"b\\\\c<newline>d\")"
                               "(\"http.method\" \"first\" :http.method \"second\")"
                               "(\"1st-label\" 1 \"ratio\" 1/3)"
                               "(\"float.double\" 0.5d0 \"float.single\" 0.5f0)"
                               "(\"auth.token\" \"made-up-not-a-secret\" \"user\" \"ann\")")
            for line in (prefixed "label_demo{" text)
            do (out "  ~a~%    → ~a~%" attrs line))
      (check (search "_1st_label=\"1\"" text) "leading digit gets a _ prefix")
      (check (search "http_method=\"first\"" text) "first key wins")
      (check (search "float_single=\"0.5\"" text) "a single-float label prints like str(0.5)"))
    (out "~%A single-float attribute prints as 0.5, like prometheus_client's str(0.5) (telemetry-protocol#10, fixed in 0.3.1).~%")
    (out "~%Labels go through *redaction-policy* first, as span attributes do. It is NIL by default,~%")
    (out "so auth.token above is kept. With the default policy bound, the key is dropped:~%")
    (let* ((b (tel:make-aggregating-telemetry-backend))
           (g (tel:get-instrument b "label.demo" :gauge)))
      (let ((tel:*redaction-policy* (tel:make-default-redaction-policy)))
        (tel:record g 6 :attributes '("auth.token" "made-up-not-a-secret" "user" "ann")))
      (let ((line (first (prefixed "label_demo{" (tel:render-prometheus b)))))
        (out "  (let ((*redaction-policy* (make-default-redaction-policy))) (record …))~%    → ~a~%" line)
        (check (not (search "auth_token" line)) "default policy drops auth.token")))))

;;; 5. Numbers ----------------------------------------------------------------------

(defun go-float (value)
  "VALUE as the renderer prints it: render a one-sample family, take the value."
  (let ((line (string-right-trim '(#\Newline)
                                 (tel:render-prometheus
                                  (list (tel:make-metric-family
                                         :name "n" :type :gauge
                                         :samples (list (tel:make-metric-sample :name "n" :value value))))))))
    (subseq line (1+ (position #\Space line :from-end t)))))

(defun demo-numbers ()
  (let* ((rows `((0 "0") (-0.0d0 "-0.0") (1 "1") (0.1d0 "0.1") (0.1f0 "0.1")
                 (1/3 "1/3") (2.5d-5 "2.5e-5") (0.0001d0 "0.0001")
                 (123456 "123456") (999999 "999999") (1234567 "1234567")
                 (12345678 "12345678") (1d7 "1e7") (123456789012345678 "123456789012345678")
                 (1d16 "1e16") (1d17 "1e17") (1d22 "1e22") (-12345678 "-12345678")
                 (-1d22 "-1e22") (,(expt 2 60) "2**60") (,(expt 10 400) "inf")
                 (,(+inf) "inf") (,(-inf) "-inf") (,(nan) "nan")))
         (ours (mapcar (lambda (r) (go-float (first r))) rows))
         (theirs (python-lines (cons "numbers" (mapcar #'second rows)))))
    (out "Sample values print as prometheus_client's floatToGoString does. The Python~%")
    (out "column is floatToGoString(float(literal)) from prometheus_client itself.~%~%")
    (out "  ~28a ~22a ~22a~%" "Lisp value" "telemetry-protocol" "prometheus_client")
    (loop for (value literal) in rows
          for o in ours
          for i from 0
          for p = (nth i theirs)
          do (out "  ~28a ~22a ~22a~a~%"
                  (let ((*read-default-float-format* 'double-float))
                    (cond ((and (integerp value) (> value (expt 10 30))) "(expt 10 400)")
                          ((non-finite-name value))
                          (t (prin1-to-string value))))
                  o (or p "-")
                  (cond ((null p) "")
                        ((check (string= o p) (format nil "number ~a: ~a vs ~a" literal o p)) "")
                        (t "  <-- differs"))))
    (out "~%(expt 10 400) is out of double range and prints +Inf; Python's row is float('inf').~%")
    (out "0.1f0 is a single-float; it keeps its own shortest digits, \"0.1\".~%")))

;;; 6. Conditions and restarts ------------------------------------------------------

(defun demo-conditions ()
  (let* ((b (tel:make-aggregating-telemetry-backend))
         (c (tel:get-instrument b "jobs.retried" :counter))
         (g (tel:get-instrument b "temperature" :gauge :unit "Cel"))
         (h (tel:get-instrument b "latency" :histogram :unit "ms" :boundaries '(10 100))))
    (tel:record c 5)
    (flet ((try (label thunk restart &optional arg)
             (let ((result
                     (handler-bind ((tel:invalid-metric-value
                                      (lambda (e)
                                        (out "  ~a~%    signalled: ~a~%    instrument ~a, value ~s; restarts: ~{~(~a~)~^ ~}~%"
                                             label e (tel:telemetry-instrument-name (tel:invalid-metric-value-instrument e))
                                             (tel:invalid-metric-value-value e)
                                             ;; RECORD's own two; the toplevel adds more after them.
                                             (mapcar #'restart-name (subseq (compute-restarts e) 0 2)))
                                        (out "    → (invoke-restart '~(~a~)~@[ ~s~])~%" restart arg)
                                        (if arg (invoke-restart restart arg) (invoke-restart restart)))))
                       (funcall thunk))))
               (out "    record returned ~s~%" result))))
      (try "(record counter -3)" (lambda () (tel:record c -3)) 'use-value 3)
      (try "(record counter -1)" (lambda () (tel:record c -1)) 'continue)
      (try "(record gauge \"21.5\")" (lambda () (tel:record g "21.5")) 'use-value 21.5d0)
      (try "(record histogram #C(1 2))" (lambda () (tel:record h #c(1 2))) 'continue)
      (try "(record gauge nil)" (lambda () (tel:record g nil)) 'continue))
    (let ((text (tel:render-prometheus b)))
      (out "~%After: the counter is 5 + 3 (use-value) and the -1 was dropped; the gauge holds 21.5;~%")
      (out "the histogram saw nothing, so it has no family:~%")
      (indent text "  | ")
      (check (search "jobs_retried_total 8.0" text) "use-value recorded 3, continue dropped -1")
      (check (search "temperature_Cel 21.5" text) "gauge use-value"))
    (out "~%Accepted as in prometheus_client: a counter takes +Inf and NaN (neither is < 0),~%")
    (let* ((b2 (tel:make-aggregating-telemetry-backend))
           (c2 (tel:get-instrument b2 "odd" :counter)))
      (tel:record c2 (+inf) :attributes '("v" "inf"))
      (tel:record c2 (nan) :attributes '("v" "nan"))
      (tel:record c2 1/3 :attributes '("v" "third"))
      (out "and a rational is exact until it is printed:~%")
      (indent (tel:render-prometheus b2) "  | "))
    (out "~%Unhandled, the condition is a TELEMETRY-ERROR like any other:~%")
    (handler-case (tel:record c -2)
      (tel:telemetry-error (e) (out "  (handler-case (record counter -2) (telemetry-error …)) → ~s~%    ~a~%" (type-of e) e)))
    (out "~%An unknown format signals TELEMETRY-ERROR before anything is written:~%")
    (dolist (form (list (cons "(render-prometheus backend :format :json)"
                              (lambda () (tel:render-prometheus b :format :json)))
                        (cons "(render-prometheus backend :format :json :stream s)"
                              (lambda () (let ((s (make-string-output-stream)))
                                           (unwind-protect (tel:render-prometheus b :format :json :stream s)
                                             (out "    (wrote ~d characters)~%" (length (get-output-stream-string s)))))))
                        (cons "(prometheus-content-type :xml)"
                              (lambda () (tel:prometheus-content-type :xml)))
                        (cons "(render-prometheus 42)"
                              (lambda () (tel:render-prometheus 42)))))
      (handler-case (progn (funcall (cdr form)) (out "  ~a → no error~%" (car form))
                           (check nil (car form)))
        (tel:telemetry-error (e) (out "  ~a~%    → ~a~%" (car form) e))))))

;;; 7. Collectors -------------------------------------------------------------------

(defclass build-info-collector ()
  ((version :initarg :version :reader build-version))
  (:documentation "A user collector: one constant gauge with the build as labels."))

(defmethod tel:collect-metrics ((c build-info-collector))
  (list (tel:make-metric-family
         :name "app_build_info" :type :gauge :help "Build of this demo."
         :samples (list (tel:make-metric-sample
                         :name "app_build_info"
                         :labels `(("version" . ,(build-version c))
                                   ("lisp" . ,(lisp-label)))
                         :value 1)))))

(defun lisp-label ()
  (format nil "~a ~a" (lisp-implementation-type) (lisp-implementation-version)))

(defun gc-values (families)
  (loop for f in families
        collect (cons (tel:metric-family-name f)
                      (tel:metric-sample-value (first (tel:metric-family-samples f))))))

(defvar *garbage* nil)

(defun demo-collectors ()
  (let* ((b (app-backend *app*))
         (info (make-instance 'build-info-collector :version (version-of "telemetry-protocol")))
         (gc (tel:make-sbcl-gc-collector)))
    (tel:register-collector b info)
    (tel:register-collector b gc)
    (tel:register-collector b info)     ; a second time: no duplicate
    (out "(register-collector backend …) for a user collector and (make-sbcl-gc-collector);~%")
    (out "backend-collectors → ~{~(~a~)~^, ~}~%" (mapcar #'type-of (tel:backend-collectors b)))
    (check (= 2 (length (tel:backend-collectors b))) "registering twice adds once")
    (out "~%The user collector's family, OpenMetrics:~%")
    (indent (tel:render-prometheus (tel:collect-metrics info) :format :openmetrics) "  | ")
    (let ((before (gc-values (tel:collect-metrics gc))))
      ;; About 160 MB of short-lived conses, then a full collection.
      (dotimes (i 10) (setf *garbage* (make-list 1000000 :initial-element i)))
      (setf *garbage* nil)
      (trivial-garbage:gc :full t)
      (let* ((fams (tel:collect-metrics gc))
             (after (gc-values fams)))
        (out "~%The GC collector, before and after consing ~~160 MB and (trivial-garbage:gc :full t):~%")
        (out "  ~32a ~9a ~8a ~18a ~18a~%" "family" "type" "unit" "before" "after")
        (loop for f in fams
              for (name . a) in after
              for b-val = (cdr (assoc name before :test #'string=))
              do (out "  ~32a ~9a ~8a ~18a ~18a~%" name (string-downcase (tel:metric-family-type f))
                      (or (tel:metric-family-unit f) "-") (go-float b-val) (go-float a)))
        (flet ((v (alist name) (cdr (assoc name alist :test #'string=))))
          (check (> (v after "sbcl_consed_bytes") (+ (v before "sbcl_consed_bytes") 100000000))
                 "consed bytes grew by more than 100 MB")
          (check (> (v after "sbcl_gc_run_time_seconds") (v before "sbcl_gc_run_time_seconds"))
                 "GC run time grew")
          (check (< (v after "sbcl_dynamic_space_usage_bytes") (v after "sbcl_dynamic_space_size_bytes"))
                 "usage below the dynamic-space size")
          (check (>= (v after "sbcl_threads") 1) "at least one thread"))
        (out "~%The same families as the backend renders them (text 0.0.4):~%")
        (indent (tel:render-prometheus fams) "  | ")))
    (let ((tmp (make-instance 'build-info-collector :version "tmp")))
      (tel:register-collector b tmp)
      (tel:unregister-collector b tmp)
      (out "~%register then unregister a third collector → backend-collectors has ~d again~%"
           (length (tel:backend-collectors b)))
      (check (= 2 (length (tel:backend-collectors b))) "unregister-collector"))))

;;; 8, 9. /metrics over HTTP ---------------------------------------------------------

(defvar *load-backend* nil "Section 9's backend, served at /load.")

(defun metrics-app (env)
  "A Clack app: /metrics and /load, negotiated as prometheus_client does."
  (let* ((path (getf env :path-info))
         (headers (getf env :headers))
         (accept (or (and (hash-table-p headers) (gethash "accept" headers)) ""))
         (format (if (search "application/openmetrics-text" accept) :openmetrics :prometheus))
         (source (cond ((string= path "/metrics") (app-backend *app*))
                       ((and (string= path "/load") *load-backend*) *load-backend*))))
    (if source
        (list 200 (list :content-type (tel:prometheus-content-type format))
              (list (tel:render-prometheus source :format format)))
        (list 404 '(:content-type "text/plain") '("not found")))))

(defun text (body)
  (if (stringp body) body (stack-encoding:decode-octets body :encoding :utf-8)))

(defun scrape (url &optional accept)
  "GET URL with http-backend-async → (values status content-type body)."
  (let ((r (http:request :get url :timeout 10 :max-redirects 0
                                  :headers (when accept (list (cons "accept" accept))))))
    (values (hp:response-status r) (hp:response-header r "content-type")
            (text (hp:response-body r)))))

(defun demo-http (port)
  (let ((url (format nil "http://127.0.0.1:~d/metrics" port)))
    (dolist (accept (list nil "application/openmetrics-text; version=1.0.0,text/plain;q=0.5"
                          "text/plain"))
      (multiple-value-bind (status ctype body) (scrape url accept)
        (let ((fmt (if (search "openmetrics" (or accept "")) :openmetrics :prometheus)))
          (out "GET /metrics, Accept: ~a~%  → ~d, Content-Type: ~a, ~d lines, ~d families~@[, ends ~s~]~%"
               (or accept "(none)") status ctype (length (lines body))
               (length (prefixed "# TYPE" body))
               (and (eq fmt :openmetrics) (car (last (lines body)))))
          (check (= status 200) "status 200")
          (check (string= ctype (tel:prometheus-content-type fmt)) "Content-Type matches the format")
          ;; The sbcl_* numbers move between scrapes; the rest is the same text.
          (flet ((stable (s) (remove-if (lambda (l) (search "sbcl_" l)) (lines s))))
            (check (equal (stable body) (stable (tel:render-prometheus (app-backend *app*) :format fmt)))
                   "the scrape is render-prometheus's text")))))
    (multiple-value-bind (status) (scrape (format nil "http://127.0.0.1:~d/nope" port))
      (out "GET /nope → ~d~%" status))
    (multiple-value-bind (status ctype body) (scrape url)
      (declare (ignore status ctype))
      (out "~%The scraped text 0.0.4, from the collectors on (the instrument part is section 1's):~%")
      (indent (format nil "~{~a~%~}" (member "# HELP app_build_info Build of this demo." (lines body) :test #'string=))
              "  | "))))

(defun parse-value (line)
  (let ((*read-default-float-format* 'double-float))
    (let ((s (subseq line (1+ (position #\Space line :from-end t)))))
      (if (string= s "+Inf") :inf (read-from-string s)))))

(defun scrape-load (port)
  "Totals of one /load scrape: (values jobs count-sum consistent-p)."
  (let* ((body (nth-value 2 (scrape (format nil "http://127.0.0.1:~d/load" port))))
         (jobs (reduce #'+ (mapcar #'parse-value (prefixed "load_jobs_total{" body))))
         (counts (mapcar #'parse-value (prefixed "load_job_duration_milliseconds_count{" body)))
         (infs (mapcar #'parse-value (remove-if-not (lambda (l) (search "le=\"+Inf\"" l))
                                                    (prefixed "load_job_duration_milliseconds_bucket{" body))))
         ;; Per worker: buckets never go down and +Inf is the count.
         (cumulative-ok
           (loop for w below 4
                 for tag = (format nil "worker=\"~d\"" w)
                 for vals = (mapcar #'parse-value
                                    (remove-if-not (lambda (l) (search tag l))
                                                   (prefixed "load_job_duration_milliseconds_bucket{" body)))
                 always (or (null vals) (apply #'<= vals)))))
    (values jobs (reduce #'+ counts)
            (and cumulative-ok (equal counts infs)))))

(defun demo-threads (port &key (workers 4) (per-worker 2500))
  (setf *load-backend* (tel:make-aggregating-telemetry-backend))
  (let* ((b *load-backend*)
         (jobs (tel:get-instrument b "load.jobs" :counter :description "Jobs run."))
         (dur (tel:get-instrument b "load.job.duration" :histogram :unit "ms"
                                                                    :description "Job time."
                                                                    :boundaries '(1 2 5 10)))
         (threads
           (loop for w below workers
                 collect (let ((w w))
                           (bt:make-thread
                            (lambda ()
                              (dotimes (j per-worker)
                                (tel:record jobs 1 :attributes (list "worker" w))
                                (tel:record dur (mod j 12) :attributes (list "worker" w))
                                (when (zerop (mod j 50)) (sleep 0.001))))
                            :name (format nil "worker ~d" w)))))
         (rows '()))
    (out "~d threads each record ~d jobs (a counter and a histogram, labelled by worker)~%"
         workers per-worker)
    (out "while this thread scrapes /load over HTTP:~%~%  scrape  jobs_total  histogram _count  buckets cumulative, +Inf = _count~%")
    (loop for i from 1
          for alive = (some #'bt:thread-alive-p threads)
          do (multiple-value-bind (n count ok) (scrape-load port)
               (push (list n count ok) rows)
               (out "  ~6d  ~10a  ~16a  ~a~%" i (go-float n) (go-float count) (if ok "yes" "NO"))
               (check ok (format nil "scrape ~d consistent" i)))
          while (and alive (< i 40)))
    (mapc #'bt:join-thread threads)
    (multiple-value-bind (n count ok) (scrape-load port)
      (out "  after join: jobs_total ~a, _count ~a, consistent ~a~%" (go-float n) (go-float count) (if ok "yes" "no"))
      (check (and (= n (* workers per-worker)) (= count (* workers per-worker)) ok)
             "all records counted after join"))
    (let ((ns (mapcar #'first (reverse rows))))
      (check (apply #'<= ns) "the counter never goes down between scrapes")
      (out "  jobs_total never went down across the ~d scrapes; every record is in the final one.~%"
           (length ns))
      (out "  jobs_total can run a few ahead of _count inside one scrape: a worker records the~%")
      (out "  counter and the histogram in two calls. Each histogram series is whole in every scrape.~%"))))

;;; 10. prometheus_client --------------------------------------------------------------

(defvar *uv* :unknown)

(defun uv-available-p ()
  (when (eq *uv* :unknown)
    (setf *uv* (handler-case (zerop (proc:run '("uv" "--version") :output nil
                                                                   :error-output nil :timeout 60))
                 (error () nil))))
  *uv*)

(defparameter *prometheus-client* "prometheus-client==0.26.0")

(defun python (args)
  "Run python/prom_check.py ARGS under uv → (values exit-code stdout stderr), or NIL."
  (when (uv-available-p)
    (proc:run (append (list "uv" "run" "--no-project" "--quiet" "--with" *prometheus-client*
                            "python" "-I" (namestring (here "python/prom_check.py")))
                      args)
              :output :string :error-output :string :timeout 600
              :env '(("PYTHONIOENCODING" . "utf-8")))))

(defun python-lines (args)
  (multiple-value-bind (code stdout) (python args)
    (when (eql code 0) (lines stdout))))

(defun demo-python (port)
  (if (not (uv-available-p))
      (out "uv is not on PATH: the prometheus_client cross-check is skipped.~%")
      (let ((events (merge-pathnames "telemetry-demo-events.tsv" (uiop:temporary-directory))))
        (write-events *events* events (list (version-of "telemetry-protocol") (lisp-label)))
        (out "uv run --with ~a python -I python/prom_check.py scrape <url> <events>~%" *prometheus-client*)
        (out "scrapes /metrics with urllib in both formats, parses each with prometheus_client's~%")
        (out "own parsers, then replays the same ~d operations with prometheus_client and diffs~%"
             (length *events*))
        (out "its expositions against the scraped ones:~%~%")
        (multiple-value-bind (code stdout stderr)
            (python (list "scrape" (format nil "http://127.0.0.1:~d/metrics" port) (namestring events)))
          (indent stdout "  py| ")
          (when (plusp (length stderr)) (indent stderr "  py! "))
          (check (eql code 0) "prom_check.py exit code 0")
          (check (search "RESULT ok" stdout) "prometheus_client agrees"))
        (delete-file events))))

(defun demo-promtool ()
  (let ((found (handler-case (zerop (proc:run '("promtool" "--version") :output nil
                                                                        :error-output nil :timeout 30))
                 (error () nil))))
    (if (not found)
        (out "promtool is not installed here: `promtool check metrics` is skipped.~%")
        (let ((file (merge-pathnames "telemetry-demo-metrics.txt" (uiop:temporary-directory))))
          (with-open-file (s file :direction :output :if-exists :supersede)
            (tel:render-prometheus (app-backend *app*) :stream s))
          (multiple-value-bind (code stdout stderr)
              (proc:run (list "sh" "-c" (format nil "promtool check metrics < '~a'" (namestring file)))
                        :output :string :error-output :string :timeout 60)
            (out "promtool check metrics → exit ~d~%" code)
            (indent stdout) (indent stderr))
          (delete-file file)))))

;;; Run ---------------------------------------------------------------------------------

(defun run-demos (&key (port 18493))
  (setf *checks* 0 *mismatches* 0 *failed-sections* '()
        http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (let ((hp:*http-backend* (http-backend-async:make-async-backend))
        (*print-pretty* nil))
    (let ((hp:*http-client* (hp:make-http-client hp:*http-backend*)))
      (out "telemetry-protocol ~a, http-server-protocol ~a on Hunchentoot, http-backend-async ~a (~a)~%"
           (version-of "telemetry-protocol") (version-of "http-server-protocol")
           (version-of "http-backend-async") (lisp-label))
      (section "1. A request handler loop on the aggregating backend, text 0.0.4" (demo-scenario))
      (section "2. OpenMetrics 1.0, content types, streams" (demo-openmetrics))
      (section "3. Histogram boundaries: defaults, cleaning, NaN" (demo-histograms))
      (section "4. Names and labels" (demo-names))
      (section "5. Numbers, against prometheus_client's floatToGoString" (demo-numbers))
      (section "6. invalid-metric-value with use-value and continue; telemetry-error" (demo-conditions))
      (section "7. Collectors: a user collector and the SBCL GC collector" (demo-collectors))
      (srv:with-server (s #'metrics-app :port port)
        (out "~&~%(serving http://127.0.0.1:~d/metrics on Hunchentoot)~%" port)
        (section "8. /metrics over loopback HTTP, scraped with http-backend-async" (demo-http port))
        (section "9. Four threads record while /load is scraped" (demo-threads port))
        (section "10. prometheus_client: its parsers on the scrape, its own exposition diffed" (demo-python port)))
      (out "~&~%(server stopped)~%")
      (section "11. promtool" (demo-promtool))
      (banner "Summary")
      (out "~d checks, ~d mismatches~@[, sections stopped on an error: ~{~a~^; ~}~]~%"
           *checks* *mismatches* (reverse *failed-sections*))
      (zerop *mismatches*))))
