;;;; Section 11: threads. middleware-cors 0.3.0 dropped its process-wide lock
;;;; (#10): no lock is held while option functions, CORS-POLICY methods or the
;;;; policy engine run. Concurrent requests against the loopback server
;;;; (Hunchentoot worker threads), many threads deciding on one handler in
;;;; process, and a slow user CORS-POLICY method on one handler while others
;;;; answer.

(in-package #:harness-demos-middleware)

(defclass slow-policy (mw:handler) ()
  (:documentation "A mixin whose CORS-POLICY method sleeps first: a user method
that looks a policy up somewhere slow."))

(defvar *slow-seconds* 1.0)

(defmethod cors:cors-policy ((handler slow-policy) request)
  (sleep *slow-seconds*)
  (call-next-method))

(defparameter +thread-kinds+
  ;; label, method, path, headers, expected (Allow-Origin Allow-Methods Allow-Headers)
  `(("GET A /listed/" :get "/listed/hello" (("Origin" . ,+a+)) (,+a+ nil nil))
    ("GET evil /listed/" :get "/listed/hello" (("Origin" . ,+evil+)) (nil nil nil))
    ("preflight PUT x-token /preflight/" :options "/preflight/hello"
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "PUT")
      ("Access-Control-Request-Headers" . "x-token"))
     (,+a+ "GET, POST, PUT" "x-token"))
    ("preflight DELETE /preflight/" :options "/preflight/hello"
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "DELETE")) (,+a+ nil nil))
    ("preflight PUT x-other /preflight/" :options "/preflight/hello"
     (("Origin" . ,+a+) ("Access-Control-Request-Method" . "PUT")
      ("Access-Control-Request-Headers" . "x-other"))
     (,+a+ "GET, POST, PUT" nil))
    ("GET B /layered/" :get "/layered/hello" (("Origin" . ,+b+)) (nil nil nil))
    ("GET A /layered/" :get "/layered/hello" (("Origin" . ,+a+)) (,+a+ nil nil))
    ("GET x.trusted /pattern/" :get "/pattern/hello" (("Origin" . "https://x.trusted.example"))
     ("https://x.trusted.example" nil nil)))
  "The requests the client threads send, with the CORS headers each must get.")

(defun cors-triple (cors)
  "Allow-Origin, Allow-Methods, Allow-Headers of the CORS header alist CORS."
  (mapcar (lambda (name) (cdr (assoc name cors :test #'string=)))
          '("access-control-allow-origin" "access-control-allow-methods"
            "access-control-allow-headers")))

(defun seconds-since (start)
  (/ (- (get-internal-real-time) start) internal-time-units-per-second))

(defun send-async (method path headers start)
  "A promise of (status (Allow-Origin Allow-Methods Allow-Headers) seconds-since-START)
for METHOD PATH with HEADERS, sent on the current event loop."
  (blackbird:attach
   (http:request-async method (format nil "http://127.0.0.1:~d~a" *port* path)
                       :headers headers :timeout 30 :max-redirects 0
                       :backend hp:*http-backend*)
   (lambda (r)
     (list (hp:response-status r)
           (cors-triple (remove-if-not #'cors-header-name-p (all-headers-of r) :key #'car))
           (seconds-since start)))))

(defun run-concurrently (thunk)
  "Run THUNK (returning a promise) on a fresh libuv loop in this thread; its value."
  (evp:run-promise thunk :backend (event-backend-libuv:make-libuv-backend) :timeout 60))

(defun demo-http-concurrent ()
  (out "a) Concurrent requests over HTTP. Each kind of request, once:~%")
  (loop for (label method path headers expected) in +thread-kinds+
        do (multiple-value-bind (status cors) (send method path headers)
             (let ((got (cors-triple cors)))
               (out "  ~34a ~d ~:[refused~;allowed~]  ~{~a~^ | ~}~%" label status
                    (if (eq method :options) (second got) (first got))
                    (mapcar (lambda (v) (or v "-")) got))
               (check got expected (format nil "~a, one at a time" label)))))
  (demo-one-loop)
  (demo-client-threads))

(defun tally (picked results right wrong)
  "Add PICKED kinds' RESULTS to the RIGHT count and WRONG list; both values."
  (loop for (label nil nil nil expected) in picked
        for (status got) in results
        do (if (and (eql status 200) (equal got expected))
               (incf right)
               (push (list label status got) wrong)))
  (values right wrong))

(defun report-wrong (wrong)
  (loop for w in (subseq wrong 0 (min 5 (length wrong)))
        do (out "    wrong: ~s~%" w)))

(defun pick-kinds (offset width)
  "WIDTH request kinds from +THREAD-KINDS+, mixed, starting at OFFSET."
  (loop for j below width
        collect (nth (mod (+ offset j) (length +thread-kinds+)) +thread-kinds+)))

(defun send-all (picked start)
  "Send the PICKED kinds at once on a fresh libuv loop in this thread; their results."
  (run-concurrently
   (lambda ()
     (apply #'evp:gather
            (loop for (nil method path headers) in picked
                  collect (send-async method path headers start))))))

(defun demo-one-loop ()
  (out "~%  One loop: 8 rounds of 25 requests in flight at once, the 8 kinds mixed, on~%")
  (out "  one libuv loop in this thread (http:request-async, gathered), 25 connections,~%")
  (out "  so Hunchentoot decides them on 25 worker threads in parallel.~%")
  (let ((rounds 8) (width 25)
        (start (get-internal-real-time))
        (right 0) (wrong '()))
    (dotimes (round rounds)
      (let ((picked (pick-kinds (* 3 round) width)))
        (multiple-value-setq (right wrong)
          (tally picked (send-all picked start) right wrong))))
    (out "  ~d requests in ~,2f s: ~d right, ~d wrong~%" (* rounds width)
         (seconds-since start) right (length wrong))
    (report-wrong wrong)
    (check (length wrong) 0 "concurrent HTTP, one loop: no wrong answer")))

(defun send-in-batches (picked batch start)
  "Send PICKED in batches of BATCH requests in flight at once, one batch after
the other, all on one fresh libuv loop in this thread; their results in order."
  (run-concurrently
   (lambda ()
     (labels ((next (rest acc)
                (if (null rest)
                    (blackbird:promisify (reverse acc))
                    (let ((now (subseq rest 0 (min batch (length rest))))
                          (later (nthcdr batch rest)))
                      (blackbird:attach
                       (apply #'evp:gather
                              (loop for (nil method path headers) in now
                                    collect (send-async method path headers start)))
                       (lambda (results)
                         (next later (revappend results acc))))))))
       (next picked '())))))

(defun demo-client-threads ()
  (out "~%  Client threads: 8 threads, each with its own http-backend-async client and~%")
  (out "  its own libuv loop, 25 requests each (5 at a time: 40 in flight in all).~%")
  (out "  Before event-backend-libuv 0.2.6 this crashed the image (#31, fixed:~%")
  (out "  ~a).~%" "https://github.com/egao1980/event-backend-libuv/issues/31")
  (out "  5 at a time, not 25: 200 connects at once overflow the server's accept queue~%")
  (out "  (Hunchentoot's listen backlog 50; ~a).~%"
       "https://github.com/egao1980/http-server-protocol/issues/26")
  (let* ((threads 8) (per-thread 25) (batch 5)
         (port *port*)
         (start (get-internal-real-time))
         (outcomes
           (run-threads
            threads
            (lambda (i)
              (let* ((*port* port)
                     (hp:*http-backend* (http-backend-async:make-async-backend))
                     (hp:*http-client* (hp:make-http-client hp:*http-backend*))
                     (picked (pick-kinds (* 3 i) per-thread)))
                (handler-case
                    (list :ok picked (send-in-batches picked batch start) (seconds-since start))
                  (error (e)
                    (list :error picked (princ-to-string e) (seconds-since start))))))))
         (elapsed (seconds-since start))
         (right 0) (wrong '()) (errors '()))
    (loop for (kind picked results) in outcomes
          for i from 0
          do (if (eq kind :ok)
                 (multiple-value-setq (right wrong) (tally picked results right wrong))
                 (push (list i results) errors)))
    (out "  ~d threads x ~d requests in ~,2f s (threads done at ~{~,2f~^, ~} s):~%"
         threads per-thread elapsed (mapcar #'fourth outcomes))
    (out "  ~d right, ~d wrong, ~d errors (~d threads failed)~%"
         right (length wrong) (* per-thread (length errors)) (length errors))
    (report-wrong wrong)
    (loop for (i e) in (reverse errors)
          do (out "    thread ~d failed: ~a~%" i e))
    (check (list right (length wrong) (length errors)) (list (* threads per-thread) 0 0)
           "concurrent HTTP, client threads: 200 right, 0 wrong, 0 errors")))

(defun run-threads (n body)
  "Run (funcall BODY i) in N threads; join them; their values in order."
  (let ((threads (loop for i below n
                       collect (let ((i i))
                                 (bt:make-thread (lambda () (funcall body i))
                                                 :name (format nil "worker ~d" i))))))
    (mapcar #'bt:join-thread threads)))

(defun demo-inprocess-threads ()
  (out "~%b) One handler, many threads, in process: CORS-DECISION on the /layered/~%")
  (out "handler (options layer + demo layer) and on a /preflight/ handler, shared.~%")
  (let* ((layered (config-handler "layered"))
         (preflight (config-handler "preflight"))
         (requests
           (list (list layered (clack-request :get "origin" +a+))
                 (list layered (clack-request :get "origin" +b+))
                 (list layered (clack-request :get "origin" "https://c.example"))
                 (list preflight (clack-request :options "origin" +a+
                                                "access-control-request-method" "PUT"
                                                "access-control-request-headers" "x-token"))
                 (list preflight (clack-request :options "origin" +a+
                                                "access-control-request-method" "DELETE"))
                 (list preflight (clack-request :options "origin" +a+
                                                "access-control-request-method" "PUT"
                                                "access-control-request-headers" "x-token,x-other"))))
         (baseline (loop for (h r) in requests
                         collect (let ((d (cors:cors-decision h r)))
                                   (list (cors:cors-decision-allowed-p d)
                                         (cors:cors-decision-refusal d)
                                         (cors:cors-decision-allow-origin d)))))
         (threads 8) (per-thread 250)
         (start (get-internal-real-time))
         (results
           (run-threads threads
                        (lambda (i)
                          (loop for j below per-thread
                                for k = (mod (+ i j) (length requests))
                                for (h r) = (nth k requests)
                                for d = (cors:cors-decision h r)
                                count (not (equal (list (cors:cors-decision-allowed-p d)
                                                        (cors:cors-decision-refusal d)
                                                        (cors:cors-decision-allow-origin d))
                                                  (nth k baseline)))))))
         (elapsed (seconds-since start))
         (wrong (reduce #'+ results)))
    (out "  one thread first (allowed-p refusal allow-origin):~%~{    ~s~%~}" baseline)
    (check baseline `((t nil ,+a+) (nil :origin nil) (nil :origin nil)
                      (t nil ,+a+) (nil :method ,+a+) (nil :headers ,+a+))
           "in-process baseline")
    (out "  ~d threads x ~d decisions: ~d in ~,2f s, ~d different from the one-thread answer~%"
         threads per-thread (* threads per-thread) elapsed wrong)
    (check wrong 0 "in-process threads: no wrong decision")))

(defun demo-slow-policy ()
  (out "~%c) A slow CORS-POLICY method. /slow/ is~%")
  (out "     (make-handler '(slow-policy cors-handler clack-handler) :cors-origins (A))~%")
  (out "   with (defmethod cors-policy ((h slow-policy) request) (sleep ~,1f) (call-next-method)).~%"
       *slow-seconds*)
  (out "   Two GETs from A to /slow/ and five to /listed/ go out at once over HTTP.~%")
  (out "   With one process-wide lock (before 0.3.0, #10) /listed/ would wait for the~%")
  (out "   slow method, and the two slow GETs for each other.~%")
  (mount "slow" (apply #'mw:make-handler '(slow-policy cors:cors-handler mwc:clack-handler)
                       :app (hello-app) (list :cors-origins (list +a+))))
  (let* ((start (get-internal-real-time))
         (results (run-concurrently
                   (lambda ()
                     (apply #'evp:gather
                            (append
                             (loop repeat 2
                                   collect (send-async :get "/slow/hello" `(("Origin" . ,+a+)) start))
                             (loop repeat 5
                                   collect (send-async :get "/listed/hello" `(("Origin" . ,+a+)) start)))))))
         (slow (subseq results 0 2))
         (prompt (subseq results 2)))
    (loop for (status got at) in prompt
          for n from 1
          do (out "  /listed/ GET ~d: ~d, Allow-Origin ~a, done at ~,3f s~%" n status (first got) at))
    (loop for (status got at) in slow
          for n from 1
          do (out "  /slow/   GET ~d: ~d, Allow-Origin ~a, done at ~,3f s~%" n status (first got) at))
    (flet ((ok-p (r) (and (eql (first r) 200) (equal (first (second r)) +a+))))
      (check (every #'ok-p prompt) t "/listed/ answers while /slow/ waits")
      (check (every (lambda (r) (< (third r) 0.5)) prompt) t "/listed/: each answer under 0.5 s")
      (check (< (reduce #'max prompt :key #'third) (reduce #'min slow :key #'third)) t
             "every /listed/ answer before the first /slow/ one")
      (check (every (lambda (r) (and (ok-p r) (< *slow-seconds* (third r) (* 1.8 *slow-seconds*))))
                    slow)
             t "both /slow/ GETs allowed, in parallel (about 1 s, not 2)"))))

(defun demo-threads ()
  (section "11. Threads: no process-wide lock (middleware-cors 0.3.0, #10)"
    (out "middleware-cors 0.3.0 removed the one global lock (~a).~%"
         "https://github.com/egao1980/middleware-cors/issues/10")
    (out "No lock is held while option functions, CORS-POLICY methods or the policy~%")
    (out "engine run; a per-handler lock guards only the policy caches. policy-protocol~%")
    (out "0.3.0+ evaluates one policy from many threads.~%~%")
    (demo-http-concurrent)
    (demo-inprocess-threads)
    (demo-slow-policy)))
