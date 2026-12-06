;;;; http-backend-async 0.3.x: blocking requests from many threads share one I/O
;;;; loop (#105), the IPv6 Host header (#104). Every request goes to a loopback
;;;; server (src/origin.lisp) from real threads.

(in-package #:harness-demos-shared-loop)

(defvar *port* 18491)
(defvar *checks* 0)
(defvar *mismatches* 0)

(defun out (control &rest args) (apply #'format t control args) (force-output))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (ok label)
  "Count one self-check; print it only when it fails. → OK."
  (incf *checks*)
  (unless ok
    (incf *mismatches*)
    (out "  !! MISMATCH: ~a~%" label))
  ok)

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun url (path) (format nil "http://127.0.0.1:~d~a" *port* path))

(defun seconds-since (start)
  (/ (- (get-internal-real-time) start) (float internal-time-units-per-second 1d0)))

(defun body-text (response)
  (let ((body (hp:response-body response)))
    (if (stringp body) body (babel:octets-to-string body :encoding :utf-8))))

(defun ok-response-p (r)
  (and (typep r 'hp:http-response)
       (= 200 (hp:response-status r))
       (string= "ok" (body-text r))))

;;; Counting event loops: every MAKE-EVENT-LOOP call in this image.

(defvar *loops-made* 0)
(defvar *loops-lock* (bt:make-lock "loops made"))

(defmethod ev:make-event-loop :before ((backend t) &key)
  (bt:with-lock-held (*loops-lock*) (incf *loops-made*)))

(defun loops-made () (bt:with-lock-held (*loops-lock*) *loops-made*))

;;; Threads ---------------------------------------------------------------------------

(defun run-threads (n fn &key (name "caller"))
  "Call FN with the index on N new threads named NAME-i; → the list of
results, a condition where one was signalled. Specials are not inherited:
the demo sets the globals the requests read."
  (let* ((results (make-array n :initial-element nil))
         (threads (loop for i below n
                        collect (let ((i i))
                                  (bt:make-thread
                                   (lambda ()
                                     (setf (aref results i)
                                           (handler-case (funcall fn i)
                                             (error (e) e))))
                                   :name (format nil "~a-~d" name i))))))
    (mapc #'bt:join-thread threads)
    (coerce results 'list)))

(defun io-threads ()
  "Names of the live http-backend-async I/O threads."
  (loop for th in (bt:all-threads)
        when (and (bt:thread-alive-p th)
                  (search "http-backend-async" (bt:thread-name th)))
          collect (bt:thread-name th)))

(defun pump-threads ()
  (loop for th in (bt:all-threads)
        when (and (bt:thread-alive-p th) (search "pump" (bt:thread-name th)))
          collect (bt:thread-name th)))

(defun wait-until (pred seconds)
  (loop with end = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        until (or (funcall pred) (> (get-internal-real-time) end))
        do (sleep 0.02))
  (funcall pred))

(defun with-bound-loop (fn)
  "Call FN with a libuv backend and loop of this thread's own bound: a
blocking send then runs that loop on the caller's thread (the pre-0.3.0 way,
still there for callers that bind a loop)."
  (let* ((eb (event-backend-libuv:make-libuv-backend))
         (el (ev:make-event-loop eb)))
    (unwind-protect
         (ev:with-event-backend (eb)
           (ev:with-event-loop-var (el)
             (funcall fn)))
      (ignore-errors (ev:close-event-loop eb el)))))

;;; 1. Loops and connections ----------------------------------------------------------

(defun measure (label threads per-thread request-fn &key group-fn bound-loop)
  "THREADS × PER-THREAD calls of REQUEST-FN on real threads (BOUND-LOOP: each
thread inside WITH-BOUND-LOOP). Prints one row;
→ (values ok-count loops-made group-loops connections seconds)."
  (reset-stats)
  (let* ((loops-before (loops-made))
         (start (get-internal-real-time))
         (results (run-threads threads
                               (lambda (i)
                                 (declare (ignore i))
                                 (flet ((run ()
                                          (loop repeat per-thread
                                                count (ok-response-p (funcall request-fn)))))
                                   (if bound-loop (with-bound-loop #'run) (run))))))
         (secs (seconds-since start))
         (ok (reduce #'+ (remove-if-not #'integerp results)))
         (loops (- (loops-made) loops-before))
         (group (and group-fn (funcall group-fn)))
         (group-loops (and group (hba:io-group-loops-created group))))
    (multiple-value-bind (requests conns) (stats)
      (declare (ignore requests))
      (out "  ~38a ~4d ~4d ~6d ~8a ~7d ~7d~%"
           label (* threads per-thread) ok loops (or group-loops "-") conns
           (round (* threads per-thread) secs))
      (let ((err (find-if (lambda (r) (typep r 'condition)) results)))
        (when err (out "    a thread failed: ~a~%" err)))
      (values ok loops group-loops conns secs))))

(defun table-head ()
  (out "  ~38a ~4a ~4a ~6a ~8a ~7a ~7a~%" "" "reqs" "ok" "loops" "group" "conns" "req/s")
  (out "  ~38a ~4a ~4a ~6a ~8a ~7a ~7a~%" "" "" "" "made" "loops" "(server)" ""))

(defun demo-loops ()
  (banner "1. 8 threads: a group of I/O loops (#105, #108)")
  (out "8 threads x 25 blocking GET /ok each. \"loops made\" counts every
MAKE-EVENT-LOOP in the image; \"group loops\" is IO-GROUP-LOOPS-CREATED of
the group the requests ran on; \"conns\" is the number of client connections
(remote address:port) the server saw.~%~%")
  (let* ((client (hp:make-http-client hp:*http-backend* :io-loop :own :timeout 10))
         (start (get-internal-real-time))
         (loops-before (loops-made)))
    (unwind-protect (http:request :get (url "/ok") :client client)
      (hba:close-async-client client))
    (out "warm-up: the first request in the image took ~,3f s (~d loop, closed again);~%"
         (seconds-since start) (- (loops-made) loops-before))
    (let ((start (get-internal-real-time))
          (client (hp:make-http-client hp:*http-backend* :io-loop :own :timeout 10)))
      (unwind-protect (http:request :get (url "/ok") :client client)
        (hba:close-async-client client))
      (out "a second one, on another new :own client, ~,3f s. Without this warm-up,
row a pays the first-request cost: ~~800 req/s and 14 connections in an
earlier run.~%~%" (seconds-since start))))
  (out "A group runs DEFAULT-IO-THREADS = ~d I/O threads here (the processor
count, at most 4). A request goes to the thread with the fewest requests in
flight, the lowest on a tie, and each thread starts with its first request.~%~%"
       (hba:default-io-threads))
  (table-head)
  ;; a) one client with its own group, default size
  (let ((client (hp:make-http-client hp:*http-backend* :io-loop :own :timeout 10)))
    (unwind-protect
         (multiple-value-bind (ok loops group-loops conns)
             (measure "one client, :io-loop :own" 8 25
                      (lambda () (http:request :get (url "/ok") :client client))
                      :group-fn (lambda () (hba:client-io-group client)))
           (check (= ok 200) "own client: 200 ok")
           (check (<= 1 loops (hba:default-io-threads))
                  (format nil "own client: ~d loops made, at most ~d" loops
                          (hba:default-io-threads)))
           (check (eql group-loops loops) "own client: io-group-loops-created = loops made")
           (check (<= conns 16) "own client: connections reused"))
      (hba:close-async-client client)))
  ;; a') the same with one I/O thread: the 0.3 shape
  (let ((client (hp:make-http-client hp:*http-backend* :io-threads 1 :timeout 10)))
    (unwind-protect
         (multiple-value-bind (ok loops group-loops conns)
             (measure "one client, :io-threads 1" 8 25
                      (lambda () (http:request :get (url "/ok") :client client))
                      :group-fn (lambda () (hba:client-io-group client)))
           (check (= ok 200) ":io-threads 1: 200 ok")
           (check (= loops 1) ":io-threads 1: 1 loop made")
           (check (eql group-loops 1) ":io-threads 1: io-group-loops-created 1")
           (check (<= conns 16) ":io-threads 1: connections reused"))
      (hba:close-async-client client)))
  ;; a'') one caller thread on a group of 4: only the first thread starts
  (let ((client (hp:make-http-client hp:*http-backend* :io-threads 4 :timeout 10)))
    (unwind-protect
         (multiple-value-bind (ok loops group-loops conns)
             (measure "one caller, :io-threads 4" 1 50
                      (lambda () (http:request :get (url "/ok") :client client))
                      :group-fn (lambda () (hba:client-io-group client)))
           (check (= ok 50) "one caller: 50 ok")
           (check (eql group-loops 1) "one caller: 1 of 4 loops started")
           (check (= conns 1) "one caller: 1 connection, reused"))
      (hba:close-async-client client)))
  ;; b) a fresh client per call (HTTP:REQUEST with no :client)
  (multiple-value-bind (ok loops group-loops conns)
      (measure "fresh client per call (http:request)" 8 25
               (lambda () (http:request :get (url "/ok") :timeout 10))
               :group-fn (lambda () (hba:client-io-group nil)))
    (check (= ok 200) "fresh clients: 200 ok")
    (check (<= loops (hba:default-io-threads)) "fresh clients: at most one loop per group thread")
    (check (eql group-loops loops) "fresh clients: the shared group made them")
    (check (< conns 200) "fresh clients: connections reused"))
  ;; c) the old shape, for contrast: each thread binds a loop of its own
  (let ((client (hp:make-http-client hp:*http-backend* :timeout 10)))
    (multiple-value-bind (ok loops) (measure "per-thread bound loops (old shape)" 8 25
                                             (lambda () (http:request :get (url "/ok") :client client))
                                             :bound-loop t)
      (check (= ok 200) "bound loops: 200 ok")
      (check (= loops 8) "bound loops: 8 loops made")))
  (out "~%  (row c binds a libuv loop per thread around the requests: see
  WITH-BOUND-LOOP; 8 loops, so 8 connections at least.)~%")
  (out "  shared group: ~a~%" (hba:client-io-group nil))
  (out "  I/O threads now: ~{~a~^, ~}~%" (io-threads)))

;;; 2. A burst paced by the in-flight limit --------------------------------------------

(defun burst (label client threads)
  (reset-stats)
  (let* ((group (hba:client-io-group client))
         (start (get-internal-real-time))
         (results (run-threads threads
                               (lambda (i)
                                 (declare (ignore i))
                                 (http:request :get (url "/ok?ms=50") :client client))
                               :name "burst"))
         (secs (seconds-since start))
         (failed (count-if-not #'ok-response-p results)))
    (multiple-value-bind (requests conns server-peak) (stats)
      (out "  ~a~%" label)
      (out "    limit per host ~d (total ~d); ~d threads, ~d requests reached the server~%"
           (hba:io-group-max-in-flight-per-host group) (hba:io-group-max-in-flight group)
           threads requests)
      (out "    io-group-peak-in-flight ~d, server peak ~d at once, ~d connections~%"
           (hba:io-group-peak-in-flight group) server-peak conns)
      (out "    failed ~d, ~,2f s (60 x 50 ms / limit = ~,2f s at best), in flight after: ~d~%"
           failed secs (/ (* threads 0.05) (hba:io-group-max-in-flight-per-host group))
           (hba:io-group-in-flight group))
      (when (plusp failed)
        (out "    first failure: ~a~%" (find-if-not #'ok-response-p results)))
      (values failed (hba:io-group-peak-in-flight group) server-peak))))

(defun demo-burst ()
  (banner "2. 60 threads at once, :max-in-flight-per-host 8")
  (out "60 threads each send one GET /ok?ms=50 at the same moment. Requests past
the limit wait for a slot on the caller's thread; none fails for it.~%~%")
  (let ((client (hp:make-http-client hp:*http-backend* :io-loop :own :timeout 30
                                                       :max-in-flight-per-host 8)))
    (unwind-protect
         (multiple-value-bind (failed peak server-peak)
             (burst "own client, :max-in-flight-per-host 8" client 60)
           (check (zerop failed) "burst 8: no failures")
           (check (<= peak 8) "burst 8: group peak <= 8")
           (check (<= server-peak 8) "burst 8: server peak <= 8"))
      (hba:close-async-client client)))
  (out "~%")
  (let ((client (hp:make-http-client hp:*http-backend* :timeout 30)))
    (multiple-value-bind (failed peak server-peak)
        (burst "default client on the shared group (*max-in-flight-per-host* 16)" client 60)
      (check (zerop failed) "burst 16: no failures")
      (check (<= peak 16) "burst 16: group peak <= 16")
      (check (<= server-peak 16) "burst 16: server peak <= 16"))))

;;; 3. Streamed bodies from 4 threads --------------------------------------------------

(defun read-line-octets (stream)
  "A line (no newline) from octet STREAM, NIL at EOF."
  (let ((bytes (loop for b = (read-byte stream nil nil)
                     while (and b (/= b 10))
                     collect b into acc
                     finally (return (if (or b acc) acc :eof)))))
    (unless (eq bytes :eof)
      (babel:octets-to-string (coerce bytes '(vector (unsigned-byte 8))) :encoding :utf-8))))

(defun demo-streaming ()
  (banner "3. :want-stream bodies read from 4 threads at once")
  (out "4 threads GET /stream?n=5&gap=150 (5 lines, 150 ms apart) with :want-stream t
on one client. SEND returns at the headers; each thread reads its body stream,
which the I/O loop feeds. Times are seconds since the threads started.~%~%")
  (reset-stats)
  (let* ((client (hp:make-http-client hp:*http-backend* :io-loop :own
                                                        :timeout '(:connect 5 :read 5)))
         (group (hba:client-io-group client))
         (start (get-internal-real-time))
         (mid-sample nil)
         (sampler (bt:make-thread
                   (lambda ()
                     (sleep 0.4)
                     (setf mid-sample (list (hba:io-group-in-flight group)
                                            (io-threads) (pump-threads))))
                   :name "sampler"))
         (results
           (run-threads
            4 (lambda (i)
                (declare (ignore i))
                (let* ((res (http:request :get (url "/stream?n=5&gap=150")
                                        :client client :want-stream t))
                       (at-headers (seconds-since start))
                       (s (hp:response-body res)))
                  (unwind-protect
                       (list at-headers
                             (loop for line = (read-line-octets s)
                                   while line
                                   collect (cons line (seconds-since start))))
                    (close s))))
            :name "reader")))
    (bt:join-thread sampler)
    (unwind-protect
         (progn
           (loop for r in results for i from 0
                 do (if (typep r 'condition)
                        (out "  reader-~d failed: ~a~%" i r)
                        (destructuring-bind (at-headers lines) r
                          (out "  reader-~d  headers ~,2f |~{ ~a @~,2f~^ |~}~%"
                               i at-headers
                               (loop for (l . at) in lines collect l collect at)))))
           (check (every (lambda (r)
                           (and (listp r)
                                (equal (mapcar #'car (second r))
                                       '("data: 0" "data: 1" "data: 2" "data: 3" "data: 4"))))
                         results)
                  "every reader got its 5 lines")
           (check (every (lambda (r) (and (listp r) (< (first r) 0.15))) results)
                  "send returned at the headers, before the first line")
           (destructuring-bind (in-flight io pumps) mid-sample
             (out "~%  at 0.4 s: in flight ~d (a streamed body holds its slot), I/O threads: ~{~a~^, ~}~%"
                  in-flight io)
             (out "  pump threads: ~:[none~;~:*~{~a~^, ~}~]~%" pumps)
             (check (= in-flight 4) "4 slots held while streaming")
             (check (null pumps) "no pump thread"))
           (check (wait-until (lambda () (zerop (hba:io-group-in-flight group))) 2)
                  "slots back after the bodies end")
           (multiple-value-bind (requests conns) (stats)
             (out "  after: in flight ~d; the server saw ~d requests on ~d connections~%"
                  (hba:io-group-in-flight group) requests conns)))
      (hba:close-async-client client))))

;;; 4. Errors on the caller's thread ---------------------------------------------------

(defun demo-timeout-and-cancel ()
  (out "a) A timeout and an interrupted caller, while another thread keeps going.~%")
  (reset-stats)
  (let* ((client (hp:make-http-client hp:*http-backend* :io-loop :own))
         (group (hba:client-io-group client))
         (timed-out nil) (signalled-on nil) (timeout-secs nil)
         (canceled nil) (others nil)
         (timeout-thread
           (bt:make-thread
            (lambda ()
              (let ((start (get-internal-real-time)))
                (setf timed-out
                      (handler-case
                          (handler-bind ((hp:http-timeout-error
                                           (lambda (c)
                                             (declare (ignore c))
                                             (setf signalled-on
                                                   (bt:thread-name (bt:current-thread))))))
                            (http:request :get (url "/hang?s=4") :client client :timeout 1))
                        (hp:http-timeout-error (e) e)))
                (setf timeout-secs (seconds-since start))))
            :name "caller-timeout"))
         (cancel-thread
           (bt:make-thread
            (lambda ()
              (setf canceled
                    (catch 'cancel
                      (http:request :get (url "/hang?s=4") :client client
                                                         :timeout '(:connect 5)))))
            :name "caller-interrupted"))
         (other-thread
           (bt:make-thread
            (lambda ()
              (setf others
                    (loop repeat 20
                          collect (handler-case
                                      (http:request :get (url "/ok?ms=20") :client client
                                                                         :timeout 5)
                                    (error (e) e)))))
            :name "caller-others")))
    (sleep 0.5)
    (bt:interrupt-thread cancel-thread (lambda () (throw 'cancel :canceled)))
    (mapc #'bt:join-thread (list timeout-thread cancel-thread other-thread))
    (unwind-protect
         (progn
           (out "  caller-timeout:     ~s after ~,2f s, signalled on thread ~s~%"
                (type-of timed-out) timeout-secs signalled-on)
           (out "    ~a~%" timed-out)
           (out "  caller-interrupted: interrupted at 0.5 s with THROW → ~s~%" canceled)
           (out "  caller-others:      ~d of ~d GET /ok?ms=20 answered ok~%"
                (count-if #'ok-response-p others) (length others))
           (check (typep timed-out 'hp:http-timeout-error) "timeout: http-timeout-error")
           (check (equal signalled-on "caller-timeout") "timeout signalled on the caller")
           (check (< 0.9 timeout-secs 1.6) "timeout after ~1 s")
           (check (eq canceled :canceled) "interrupted caller unwound")
           (check (= 20 (count-if #'ok-response-p others)) "others: 20 ok")
           (let ((back (wait-until (lambda () (zerop (hba:io-group-in-flight group))) 3)))
             (out "  in flight after: ~d (the timed-out and the canceled request gave their slots back)~%"
                  (hba:io-group-in-flight group))
             (check back "slots back after timeout + cancel")))
      (hba:close-async-client client))))

(defun demo-close-in-flight ()
  (out "~%b) CLOSE-ASYNC-CLIENT with 3 requests in flight.~%")
  (let* ((io-before (io-threads))
         (client (hp:make-http-client hp:*http-backend* :io-loop :own :timeout 30))
         (start (get-internal-real-time))
         (results nil)
         (callers (loop for i below 3
                        collect (bt:make-thread
                                 (lambda ()
                                   (let ((r (handler-case
                                                (http:request :get (url "/hang?s=4") :client client)
                                              (error (e) e))))
                                     (list r (seconds-since start)
                                           (bt:thread-name (bt:current-thread)))))
                                 :name (format nil "caller-~d" i)))))
    (sleep 0.5)
    (let ((io-during (io-threads)))
      (out "  at 0.5 s: in flight ~d, I/O threads ~d (before: ~d); closing the client~%"
           (hba:io-group-in-flight (hba:client-io-group client))
           (length io-during) (length io-before))
      (check (= (length io-during) (+ (length io-before) (min 3 (hba:default-io-threads))))
             "one I/O thread per request in flight (group of 4)"))
    (hba:close-async-client client)
    (setf results (mapcar #'bt:join-thread callers))
    (loop for (r secs name) in results
          do (out "  ~a: ~s at ~,2f s~%" name (type-of r) secs))
    (out "    ~a~%" (first (first results)))
    (check (every (lambda (x) (typep (first x) 'hba:http-client-closed-error)) results)
           "all three: http-client-closed-error")
    (check (every (lambda (x) (< (second x) 1.5)) results) "they failed at once")
    (check (typep (first (first results)) 'hp:http-connection-error)
           "http-client-closed-error is an http-connection-error")
    (let ((later (handler-case (http:request :get (url "/ok") :client client)
                   (error (e) e))))
      (out "  a send after the close: ~s~%" (type-of later))
      (check (typep later 'hba:http-client-closed-error) "later send: closed error"))
    (let ((gone (wait-until (lambda () (= (length (io-threads)) (length io-before))) 3)))
      (out "  I/O threads after: ~d~%" (length (io-threads)))
      (check gone "every I/O thread of the client ended"))))

(defun demo-ragged-eof ()
  (out "~%c) TLS-RAGGED-EOF-ERROR and its CONTINUE restart on the caller's thread.~%")
  (out "  The TLS origin answers HTTP/1.0 200 with no Content-Length (a close-delimited
  body) and drops the TCP connection without close_notify. Clients use
  :verify nil (a throwaway loopback certificate).~%")
  (call-with-ragged-tls-origin
   (lambda (port)
     (let ((tls-url (format nil "https://127.0.0.1:~d/sse" port))
           (strict (hp:make-http-client hp:*http-backend* :verify nil :strict-tls-eof t
                                                          :timeout '(:connect 5 :read 5)))
           (lenient (hp:make-http-client hp:*http-backend* :verify nil
                                                           :timeout '(:connect 5 :read 5))))
       ;; no handler: the error reaches the caller
       (let ((r (first (run-threads
                        1 (lambda (i)
                            (declare (ignore i))
                            (http:request :get tls-url :client strict))
                        :name "caller-tls"))))
         (out "  :strict-tls-eof t, no handler: ~s~%    ~a~%" (type-of r) r)
         (when (typep r 'hba:tls-ragged-eof-error)
           (out "    octets read ~d; the response in the condition has ~d body octets~%"
                (hp:http-incomplete-response-octets r)
                (length (hp:response-body (hba:tls-ragged-eof-error-response r)))))
         (check (typep r 'hba:tls-ragged-eof-error) "strict: tls-ragged-eof-error"))
       ;; HANDLER-BIND + CONTINUE
       (let* ((seen nil)
              (r (first (run-threads
                         1 (lambda (i)
                             (declare (ignore i))
                             (handler-bind ((hba:tls-ragged-eof-error
                                              (lambda (c)
                                                (setf seen
                                                      (list (bt:thread-name (bt:current-thread))
                                                            (mapcar #'restart-name
                                                                    (compute-restarts c))))
                                                (continue c))))
                               (http:request :get tls-url :client strict)))
                         :name "caller-tls"))))
         (out "  :strict-tls-eof t, HANDLER-BIND invokes CONTINUE:~%")
         (out "    handler ran on thread ~s; restarts: ~{~a~^ ~}~%"
              (first seen) (second seen))
         (out "    result: ~s ~a, body ~s~%" (type-of r)
              (if (typep r 'hp:http-response) (hp:response-status r) "")
              (if (typep r 'hp:http-response) (body-text r) ""))
         (check (equal (first seen) "caller-tls-0") "handler on the caller's thread")
         (check (member 'continue (second seen)) "continue restart available")
         (check (and (typep r 'hp:http-response) (string= (body-text r) +ragged-body+))
                "continue: the whole body"))
       ;; the default: accepted, as Python's suppress_ragged_eofs
       (let ((r (first (run-threads
                        1 (lambda (i)
                            (declare (ignore i))
                            (http:request :get tls-url :client lenient))
                        :name "caller-tls"))))
         (out "  default client (:strict-tls-eof nil): ~s ~a, ~d body octets~%"
              (type-of r) (if (typep r 'hp:http-response) (hp:response-status r) "")
              (if (typep r 'hp:http-response) (length (hp:response-body r)) 0))
         (check (typep r 'hp:http-response) "lenient: accepted"))))))

(defun demo-soft-loads ()
  (banner "4. First HTTPS requests from 8 threads: http2 loads once (#107, 0.3.2)")
  (out "No HTTPS request has run in this image yet, and http2/client is installed
but not loaded. 8 threads send their first HTTPS GET at the same moment. A
blocking HTTPS send loads http2 on the caller's thread before it submits, so
the I/O thread never waits on ASDF; one caller loads, the others wait on the
soft-load lock.
ASDF:FIND-SYSTEM, ASDF:COMPONENT-LOADED-P and ASDF:LOAD-SYSTEM are wrapped
(SB-INT:ENCAPSULATE) to count the threads inside ASDF at once. The WARNING
lines are http2's own load output.~%~%")
  (let ((inside (make-hash-table :test #'eq))
        (peak 0) (loads '())
        (lock (bt:make-lock "soft-load count"))
        (loaded-before (asdf:component-loaded-p "http2/client")))
    (flet ((counting (f &rest args)
             (let ((me (bt:current-thread)))
               (bt:with-lock-held (lock)
                 (incf (gethash me inside 0))
                 (setf peak (max peak (hash-table-count inside))))
               (unwind-protect (apply f args)
                 (bt:with-lock-held (lock)
                   (when (zerop (decf (gethash me inside)))
                     (remhash me inside)))))))
      (sb-int:encapsulate 'asdf:component-loaded-p 'demo #'counting)
      (sb-int:encapsulate 'asdf:find-system 'demo #'counting)
      (sb-int:encapsulate 'asdf:load-system 'demo
                          (lambda (f name &rest args)
                            (bt:with-lock-held (lock)
                              (push (list (bt:thread-name (bt:current-thread))
                                          (string-downcase (if (typep name 'asdf:component)
                                                              (asdf:component-name name)
                                                              (string name))))
                                    loads))
                            (apply #'counting f name args)))
      (unwind-protect
           (call-with-ragged-tls-origin
            (lambda (port)
              (let* ((tls-url (format nil "https://127.0.0.1:~d/sse" port))
                     (client (hp:make-http-client hp:*http-backend* :verify nil
                                                                    :timeout '(:connect 10 :read 30)))
                     (start (get-internal-real-time))
                     (results (run-threads 8 (lambda (i)
                                               (declare (ignore i))
                                               (http:request :get tls-url :client client))
                                           :name "first-https"))
                     (secs (seconds-since start))
                     (ok (count-if (lambda (r) (and (typep r 'hp:http-response)
                                                    (= 200 (hp:response-status r))))
                                   results)))
                (out "~%  http2/client loaded before: ~s, after: ~s~%"
                     (and loaded-before t) (and (asdf:component-loaded-p "http2/client") t))
                (let ((tally '()))
                  (dolist (l (reverse loads))
                    (let ((hit (assoc l tally :test #'equal)))
                      (if hit (incf (cdr hit)) (push (cons l 1) tally))))
                  (out "  ASDF:LOAD-SYSTEM calls (thread, system, times):~%")
                  (loop for ((thread name) . n) in (reverse tally)
                        do (out "    ~a  ~a x~d~%" thread name n))
                  (out "  threads that called ASDF:LOAD-SYSTEM: ~{~a~^, ~}~%"
                       (remove-duplicates (mapcar #'first loads) :test #'equal)))
                (out "  threads inside ASDF at once, at most: ~d~%" peak)
                (out "  ~d of 8 requests answered 200 in ~,2f s~%" ok secs)
                (let ((err (find-if (lambda (r) (typep r 'condition)) results)))
                  (when err (out "  a thread failed: ~a~%" err)))
                (check (= ok 8) "first HTTPS from 8 threads: all ok")
                (check (= peak 1) "ASDF entered by one thread at a time")
                (check (<= (count "http2/client" loads :key #'second :test #'string=) 1)
                       "http2/client loaded at most once"))))
        (sb-int:unencapsulate 'asdf:component-loaded-p 'demo)
        (sb-int:unencapsulate 'asdf:find-system 'demo)
        (sb-int:unencapsulate 'asdf:load-system 'demo)))))

(defun demo-errors ()
  (banner "5. Errors arrive on the caller's thread")
  (demo-timeout-and-cancel)
  (demo-close-in-flight)
  (demo-ragged-eof))

;;; 5. Throughput ------------------------------------------------------------------------

(defun best-of (runs thunk)
  "Call THUNK RUNS times; → the run with the highest req/s (its MEASURE values)."
  (let ((best nil))
    (dotimes (i runs)
      (let ((vals (multiple-value-list (funcall thunk))))
        (when (or (null best) (< (fifth vals) (fifth best)))
          (setf best vals))))
    best))

(defun demo-throughput ()
  (banner "6. Requests per second, 1 and 8 threads")
  (out "GET /ok against the loopback Hunchentoot server; each row is the best of
3 runs (all rows print). 1 thread x 400, 8 threads x 100. Hunchentoot answers
on a thread per connection, so the server is part of every number.~%~%")
  (table-head)
  (let ((rows '()))
    (flet ((row (label n-threads fn &key bound group-fn)
             (let* ((per (if (= n-threads 1) 400 100))
                    (best (best-of 3 (lambda ()
                                       (measure label n-threads per fn
                                                :bound-loop bound :group-fn group-fn)))))
               (push (list label n-threads (round (* n-threads per) (fifth best))) rows))))
      (dolist (n '(1 8))
        (row "fresh client per call" n
             (lambda () (http:request :get (url "/ok") :timeout 10)))
        (let ((client (hp:make-http-client hp:*http-backend* :timeout 10)))
          (row "one client, shared group" n
               (lambda () (http:request :get (url "/ok") :client client))
               :group-fn (lambda () (hba:client-io-group client))))
        (dolist (k (list 1 2 (hba:default-io-threads)))
          (let ((client (hp:make-http-client hp:*http-backend* :io-threads k :timeout 10)))
            (unwind-protect
                 (row (format nil "one client, :io-threads ~d" k) n
                      (lambda () (http:request :get (url "/ok") :client client))
                      :group-fn (lambda () (hba:client-io-group client)))
              (hba:close-async-client client))))
        (let ((client (hp:make-http-client hp:*http-backend* :timeout 10)))
          (row "a bound loop per thread (old shape)" n
               (lambda () (http:request :get (url "/ok") :client client))
               :bound t))))
    (setf rows (nreverse rows))
    (out "~%  Best of 3, req/s:~%")
    (out "  ~38a ~9a ~9a~%" "" "1 thread" "8 threads")
    (loop for (label threads rate) in rows
          when (= threads 1)
            do (out "  ~38a ~9d ~9d~%" label rate
                    (third (find-if (lambda (r) (and (equal (first r) label)
                                                     (= 8 (second r))))
                                    rows))))
    (flet ((rate (label threads)
             (third (find-if (lambda (r) (and (equal (first r) label) (= threads (second r))))
                             rows))))
      (let* ((one (rate "one client, :io-threads 1" 8))
             (many (rate (format nil "one client, :io-threads ~d" (hba:default-io-threads)) 8))
             (bound (rate "a bound loop per thread (old shape)" 8)))
        (out "~%  8 threads: ~d I/O threads ~,2fx one I/O thread, ~,2fx 8 bound loops.~%"
             (hba:default-io-threads) (/ many one) (/ many bound))
        (check (> many one) (format nil "8 threads: ~d I/O threads beat 1" (hba:default-io-threads)))))
    (out "~%  One I/O thread serialises what 8 bound loops ran in parallel; the group
  (#108, 0.4.0) runs ~d loops, so 8 threads get most of that back.~%"
         (hba:default-io-threads))))

;;; 6. IPv6 literal in Host (#104) ---------------------------------------------------------

(defun demo-ipv6 ()
  (banner "7. An IPv6 literal keeps its brackets in Host (#104, 0.3.1)")
  (out "Through a recording HTTP proxy on 127.0.0.1, so no IPv6 socket is needed:
the request goes out in absolute-form with its Host header.~%~%")
  (call-with-recording-proxy
   (lambda (port seen)
     (let ((client (hp:make-http-client hp:*http-backend*
                                        :proxy (format nil "http://127.0.0.1:~d" port)
                                        :timeout 5)))
       (dolist (u '("http://[::1]/h" "http://[::1]:8080/h" "http://127.0.0.1:8080/h"))
         (let ((r (handler-case (http:request :get u :client client) (error (e) e))))
           (unless (typep r 'hp:http-response)
             (out "  ~a failed: ~a~%" u r))))
       (loop for (line host) in (funcall seen)
             for expected in '("[::1]" "[::1]:8080" "127.0.0.1:8080")
             do (out "  ~36a Host: ~a~%" line host)
                (check (equal host expected) (format nil "Host ~a" expected))))))
  (out "~%Direct, to a listener on ::1 (http-backend-async#109, open on macOS):~%")
  (let ((listener (handler-case (usocket:socket-listen "::1" 0 :reuseaddress t)
                    (error (e) e))))
    (if (typep listener 'condition)
        (out "  no IPv6 listener here: ~a~%" listener)
        (unwind-protect
             (let* ((u (format nil "http://[::1]:~d/" (usocket:get-local-port listener)))
                    (r (handler-case (http:request :get u :timeout 3) (error (e) e))))
               (out "  GET ~a → ~s~%    ~a~%" u (type-of r)
                    (if (typep r 'condition) r "(a response)")))
          (usocket:socket-close listener)))))

;;; Entry --------------------------------------------------------------------------------

(defun run-demos (&key (port *port*))
  ;; Globals, not bindings: the request threads do not inherit dynamic bindings.
  (setf hba:*event-backend-maker* #'event-backend-libuv:make-libuv-backend
        hp:*http-backend* (hba:make-async-backend)
        hp:*http-client* nil)
  (let ((*port* port)
        (*checks* 0) (*mismatches* 0)
        (*print-pretty* nil))
    (out "http-backend-async ~a, http-protocol ~a, event-protocol ~a, event-backend-libuv ~a~%"
         (version-of "http-backend-async") (version-of "http-protocol")
         (version-of "event-protocol") (version-of "event-backend-libuv"))
    (out "http-server-protocol ~a, http-server-backend-hunchentoot ~a (~a ~a, ~a)~%"
         (version-of "http-server-protocol") (version-of "http-server-backend-hunchentoot")
         (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (out "defaults: *max-in-flight* ~d, *max-in-flight-per-host* ~d~%"
         hba:*max-in-flight* hba:*max-in-flight-per-host*)
    (setf *stopping* nil)
    (srv:with-server (server #'origin-app :port port)
      (out "serving on http://~a:~d/ (Hunchentoot)~%" (srv:server-host server) (srv:server-port server))
      (unwind-protect
           (progn
             (demo-loops)
             (demo-burst)
             (demo-streaming)
             (demo-soft-loads)
             (demo-errors)
             (demo-throughput)
             (demo-ipv6))
        (setf *stopping* t)))
    (banner "Summary")
    (out "~d checks, ~d mismatches~%" *checks* *mismatches*)
    (out "I/O threads at the end: ~{~a~^, ~}~%" (io-threads))
    *mismatches*))
