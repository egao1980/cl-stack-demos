;;;; cache-protocol 0.5.0: the statistics of caches on a metrics page,
;;;; through cache-protocol/telemetry. No key and no value is on it.

(in-package #:harness-demos-cache-metrics)

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun check (actual expected label)
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (equal actual expected)
    (incf *mismatches*)
    (out "~&!! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defun section (title)
  (out "~&~%=== ~a ===~2%" title))

(defun page ()
  "What Prometheus reads from this application."
  (stack-telemetry:render-prometheus stack-telemetry:*telemetry-backend*))

(defun lines-of (page name)
  "The samples of PAGE for the cache NAME, printed and returned."
  (let ((label (format nil "cache=\"~a\"" name)))
    (with-input-from-string (in page)
      (loop for line = (read-line in nil)
            while line
            when (search label line)
              do (out "  ~a~%" line)
              and collect line))))

(defun has-sample-p (page line)
  (with-input-from-string (in page)
    (loop for other = (read-line in nil)
          while other
            thereis (string= line other))))

(defun look-up-user (sessions address)
  "A look-up as an application does it: from the cache, else from the database."
  (or (stack-cache:cache-get sessions address)
      (stack-cache:cache-put sessions address (format nil "token-of-~a" address) :ttl 60)))

(defun run-demos ()
  "Print the demo. Returns T when every check matched."
  (let* ((*checks* 0)
         (*mismatches* 0)
         (now 0)
         (stack-telemetry:*telemetry-backend* (stack-telemetry:make-aggregating-telemetry-backend))
         (sessions (stack-cache:make-in-memory-ttl-cache :max-entries 2 :clock (lambda () now)))
         (thumbnails (stack-cache:make-in-memory-ttl-cache
                      :max-weight 1000 :weigher (lambda (key value)
                                                  (declare (ignore key))
                                                  (length value))))
         (collector (stack-cache-telemetry:make-cache-collector)))
    (out "~&cache-protocol ~a, telemetry-protocol ~a (~a ~a)~%"
         (asdf:component-version (asdf:find-system "cache-protocol"))
         (asdf:component-version (asdf:find-system "telemetry-protocol"))
         (lisp-implementation-type) (lisp-implementation-version))
    (stack-telemetry:register-collector stack-telemetry:*telemetry-backend* collector)
    (stack-cache-telemetry:watch-cache collector "sessions" sessions)
    (stack-cache-telemetry:watch-cache collector "thumbnails" thumbnails)
    (section "1. A page of metrics for two caches")
    (dolist (address '("anna@example.org" "bert@example.org" "anna@example.org"
                       "carl@example.org" "anna@example.org"))
      (look-up-user sessions address))
    (stack-cache:cache-put thumbnails "/holiday/beach.jpg" (make-array 600 :initial-element 0))
    (stack-cache:cache-put thumbnails "/holiday/family.jpg" (make-array 700 :initial-element 0))
    (let ((page (page)))
      (out "~a" page)
      (check (has-sample-p page "cache_hits_total{cache=\"sessions\"} 2.0") t "hits")
      (check (has-sample-p page "cache_misses_total{cache=\"sessions\"} 3.0") t "misses")
      (check (has-sample-p page "cache_evictions_total{cache=\"sessions\"} 1.0") t "evictions")
      (check (has-sample-p page "cache_weight{cache=\"thumbnails\"} 700.0") t "weight")
      (section "2. Nothing private on it")
      (dolist (private '("example.org" "anna" "token-of" "holiday" "jpg"))
        (out "  ~12s on the page: ~:[no~;yes~]~%" private
             (check (and (search private page) t) nil private))))
    (section "3. Read when the page is read")
    (out "Two minutes later, with no look-up in between:~%")
    (setf now 120)
    (let ((page (page)))
      (lines-of page "sessions")
      (check (has-sample-p page "cache_expirations_total{cache=\"sessions\"} 2.0") t "expirations")
      (check (has-sample-p page "cache_entries{cache=\"sessions\"} 0.0") t "entries"))
    (section "4. A cache that is not watched any more")
    (stack-cache-telemetry:unwatch-cache collector "sessions")
    (out "  samples of sessions: ~d~%" (check (length (lines-of (page) "sessions")) 0 "unwatched"))
    (section "5. A Redis cache")
    (let* ((server (cache-backend-redis:make-fake-redis))
           (carts (cache-backend-redis:make-redis-cache-backend
                   :send-fn (cache-backend-redis:fake-redis-send-fn server))))
      (stack-cache-telemetry:watch-cache collector "carts" carts)
      (dolist (address '("anna@example.org" "bert@example.org" "anna@example.org"))
        (look-up-user carts address))
      (let ((page (page)))
        (lines-of page "carts")
        (check (has-sample-p page "cache_hits_total{cache=\"carts\"} 1.0") t "Redis hits")
        (check (has-sample-p page "cache_misses_total{cache=\"carts\"} 2.0") t "Redis misses")
        (check (search "example.org" page) nil "no key of the Redis cache")))
    (out "~%~d results checked against their expected values: ~d mismatched.~%"
         *checks* *mismatches*)
    (finish-output)
    (zerop *mismatches*)))
