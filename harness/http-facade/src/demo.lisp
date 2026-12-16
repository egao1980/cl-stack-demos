(in-package #:harness-demos-http-facade)

;;; cl-stack-http 0.2.0 (cl-stack-http#26, #27) and event-protocol 0.3.0
;;; (event-protocol#26), the gaps the "Python to Common Lisp" site found:
;;;   1. the requests-shaped surface: response readers and conditions are
;;;      external in cl-stack-http, so the QUICKSTART form reads and runs;
;;;   2. :auto: blocking calls on dexador, -async calls on http-backend-async
;;;      over libuv, and :async with no event-loop wiring;
;;;   3. asyncio.run / gather / await: run-promise, gather, await on a
;;;      promise, await-timeout, a rejection re-signalled.
;;; Every request goes to a loopback keep-alive origin (origin.lisp) that
;;; logs the connection, the path and the User-Agent of each request.

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title "")
  (finish-output))

(defun note (fmt &rest args)
  (format t "~&~?~%" fmt args)
  (finish-output))

(defvar *port* nil)

(defun url (path)
  (format nil "http://127.0.0.1:~D~A" *port* path))

(defmacro timed (&body body)
  "→ (values seconds result-or-condition)."
  (let ((t0 (gensym)) (r (gensym)))
    `(let* ((,t0 (get-internal-real-time))
            (,r (handler-case (progn ,@body) (error (e) e))))
       (values (%seconds-since ,t0) ,r))))

(defun short (thing)
  (let ((s (if (typep thing 'condition)
               (format nil "~A: ~A" (type-of thing) thing)
               (princ-to-string thing))))
    (if (> (length s) 110) (concatenate 'string (subseq s 0 107) "...") s)))

(defun body-text (response)
  (http:response-text response))

(defun show-log (mark)
  (dolist (e (origin-log-since mark))
    (destructuring-bind (conn method path ua secs octets) e
      (note "    origin  conn ~D  ~6,2F s  ~6A ~22A  User-Agent: ~A~@[  (body ~D octets)~]"
            conn secs method path ua (and (plusp octets) octets)))))

(defun libuv ()
  (event-backend-libuv:make-libuv-backend))

;;; ------------------------------------------------------------------
;;; Demo 1: the facade surface (cl-stack-http#26)

(defparameter *facade-names*
  '("RESPONSE-STATUS" "RESPONSE-HEADER" "RESPONSE-HEADERS" "RESPONSE-URL"
    "RESPONSE-HTTP-VERSION" "RESPONSE-HISTORY" "RESPONSE-COOKIES"
    "RESPONSE-ELAPSED" "RESPONSE-BODY" "HTTP-ERROR" "HTTP-STATUS-ERROR"
    "HTTP-STATUS-ERROR-STATUS" "HTTP-TIMEOUT-ERROR" "MAKE-HTTP-TIMEOUT"
    "MAKE-HTTP-RETRY" "MAKE-SECRET" "REVEAL" "*HTTP-BACKEND*"))

(defparameter *quickstart-form*
  "(let ((r (http:get \"https://httpbin.org/get\" :params '((\"q\" . \"1\")))))
  (format t \"~a ~a~%\" (http:response-status r) (http:response-http-version r))
  (princ (http:response-text r)))"
  "cl-stack docs/QUICKSTART.md section 3, as printed there.")

(defun demo-1 ()
  (banner "Demo 1: the requests-shaped surface is external in cl-stack-http (#26)")
  (note "In 0.1.12 these were inherited from http-protocol, not external, so")
  (note "`http:response-status` did not read (SIMPLE-READER-PACKAGE-ERROR).")
  (note "~&  ~28A ~10A ~A" "symbol" "status" "same symbol as http-protocol's")
  (dolist (name *facade-names*)
    (multiple-value-bind (sym status) (find-symbol name :cl-stack-http)
      (note "  ~28A ~10S ~A" name status
            (if (eq sym (find-symbol name :http-protocol)) "yes" "NO"))))
  (note "~%Reading the QUICKSTART section 3 form with http = cl-stack-http:")
  (let* ((*package* (find-package :harness-demos-http-facade))
         (form (handler-case (read-from-string *quickstart-form*)
                 (error (e) e))))
    (if (typep form 'condition)
        (note "  read failed: ~A" (short form))
        (progn
          (note "  read OK: ~S with ~D body forms" (first form) (length (cddr form)))
          (note "~%Running it against the loopback origin instead of httpbin.org:")
          (let ((local (subst (url "/get") "https://httpbin.org/get" form :test #'equal))
                (mark (origin-mark)))
            (handler-case (progn (format t "  ") (eval local) (terpri))
              (error (e) (note "  failed: ~A" (short e))))
            (show-log mark)))))
  (note "~%Conditions through the facade package:")
  (multiple-value-bind (secs res)
      (timed (http:raise-for-status (http:get (url "/status/404"))))
    (declare (ignore secs))
    (note "  raise-for-status on a 404: ~A, http-status-error-status => ~A"
          (type-of res)
          (if (typep res 'http:http-status-error) (http:http-status-error-status res) "-")))
  (multiple-value-bind (secs res)
      (timed (http:get (url "/delay/3") :timeout (http:make-http-timeout :read 0.5)))
    (note "  GET /delay/3 with (make-http-timeout :read 0.5): ~A after ~,1F s (typep http:http-timeout-error: ~A)"
          (type-of res) secs (typep res 'http:http-timeout-error))))

;;; ------------------------------------------------------------------
;;; Demo 2: the two :auto orders (cl-stack-http#27)

(defvar *maker-at-start* :unread)

(defun demo-2 ()
  (banner "Demo 2: :auto - dexador for blocking calls, async/libuv for -async calls (#27)")
  (note "http-backend-async:*event-backend-maker* before any call: ~S" *maker-at-start*)
  (note "event-protocol:*event-backend* before any call: ~S" ev:*event-backend*)
  (note "(ensure-http-backend :auto) => ~A backend"
        (hp:backend-name (http:ensure-http-backend :auto)))
  (let ((mark (origin-mark)))
    (multiple-value-bind (secs res) (timed (http:get (url "/blocking")))
      (note "~%Blocking (http:get ...) under :auto: ~A in ~,2F s"
            (if (typep res 'condition) (short res) (hp:response-status res)) secs))
    (multiple-value-bind (secs res)
        (timed (evp:run-promise (lambda () (http:get-async (url "/get-async")))
                                :backend (libuv) :timeout 10))
      (note "(http:get-async ...) under :auto, awaited with run-promise: ~A in ~,2F s"
            (if (typep res 'condition) (short res) (hp:response-status res)) secs))
    (show-log mark))
  (note "~%(with-backend (:async) (http:get ...)), no event-loop setup by the caller:")
  (let ((mark (origin-mark)))
    (multiple-value-bind (secs res)
        (timed (http:with-backend (:async) (http:get (url "/with-backend-async"))))
      (note "  => ~A in ~,2F s (0.1.12: HTTP-ERROR \"No event loop\")"
            (if (typep res 'condition) (short res) (hp:response-status res)) secs))
    (show-log mark))
  (note "  http-backend-async:*event-backend-maker* now: ~A"
        (if http-backend-async:*event-backend-maker* "set by cl-stack-http" "NIL"))
  (note "~%Blocking :auto calls from a pool of 4 threads, 5 GETs each:")
  (let* ((mark (origin-mark))
         (results (make-array 4 :initial-element nil))
         (threads (loop for i below 4
                        collect (let ((i i))
                                  (bt:make-thread
                                   (lambda ()
                                     (setf (aref results i)
                                           (loop repeat 5
                                                 collect (handler-case
                                                             (hp:response-status
                                                              (http:get (url (format nil "/pool/~D" i))))
                                                           (error (e) (type-of e))))))
                                   :name "demo pool")))))
    (mapc #'bt:join-thread threads)
    (note "  statuses per thread: ~S" (coerce results 'list))
    (let ((log (origin-log-since mark)))
      (note "  ~D requests over ~D connection~:P, User-Agents: ~{~A~^, ~}"
            (length log)
            (length (remove-duplicates (mapcar #'first log)))
            (remove-duplicates (mapcar #'fourth log) :test #'string=))))
  (note "~%A default session: blocking calls on dexador, -async calls on async:")
  (http:with-session (s :trust-env nil)
    (note "  (session-backend s) => ~A" (hp:backend-name (http:session-backend s)))
    (let ((mark (origin-mark)))
      (note "  session-get => ~A" (hp:response-status (http:session-get s (url "/session-get"))))
      (multiple-value-bind (secs res)
          (timed (evp:run-promise
                  (lambda ()
                    (evp:gather (http:session-get-async s (url "/session-get-async/1"))
                                (http:session-get-async s (url "/session-get-async/2"))))
                  :backend (libuv) :timeout 10))
        (note "  two session-get-async, gathered => ~A in ~,2F s"
              (if (typep res 'condition) (short res) (mapcar #'hp:response-status res)) secs))
      (show-log mark))))

;;; ------------------------------------------------------------------
;;; Demo 3: asyncio.run / gather / await (event-protocol#26)

(defun free-port ()
  (let* ((s (usocket:socket-listen "127.0.0.1" 0))
         (p (usocket:get-local-port s)))
    (usocket:socket-close s)
    p))

(defun demo-3 ()
  (banner "Demo 3: run-promise, gather and await (event-protocol 0.3.0, #26)")
  (note "asyncio.run(asyncio.gather(get(a), get(b), get(c))), each answer 1 s late:")
  (let ((mark (origin-mark)))
    (multiple-value-bind (secs res)
        (timed (evp:run-promise
                (lambda ()
                  (evp:gather (http:get-async (url "/delay/1?n=a"))
                              (http:get-async (url "/delay/1?n=b"))
                              (http:get-async (url "/delay/1?n=c"))))
                :backend (libuv) :timeout 10))
      (note "  => ~A after ~,2F s (one at a time would take 3 s)"
            (if (typep res 'condition) (short res) (mapcar #'hp:response-status res)) secs)
      (sleep 0.2)
      (note "  run-promise returned although the origin still has ~D idle keep-alive connection~:P"
            (origin-open-connections))
      (note "  open from the clients' pools. await stops the loop once the promise settles;")
      (note "  event-protocol 0.2.3's run waited 61.9 s for idle connections (http-backend-async#79)."))
    (show-log mark))
  (note "~%gather keeps argument order, whatever order the answers come in:")
  (multiple-value-bind (secs res)
      (timed (evp:run-promise
              (lambda ()
                (evp:gather (http:get-async (url "/delay/0.6"))
                            (http:get-async (url "/delay/0.1"))
                            (http:get-async (url "/delay/0.3"))))
              :backend (libuv) :timeout 10))
    (note "  => ~,2F s: ~{~A~^ | ~}" secs
          (if (typep res 'condition) (list (short res)) (mapcar #'body-text res))))
  (note "~%await on a promise, not only on a (lambda (resolve reject)) starter:")
  (multiple-value-bind (secs res)
      (timed (evp:run-promise
              (lambda () (evp:defer-promise ev:*event-loop* (lambda () 42)))
              :backend (libuv)))
    (note "  (run-promise (lambda () (defer-promise *event-loop* (lambda () 42)))) => ~A in ~,3F s"
          (short res) secs))
  (multiple-value-bind (secs res)
      (timed (evp:run-promise (lambda () :not-a-promise) :backend (libuv)))
    (note "  a thunk that returns a plain value => ~S in ~,3F s" res secs))
  (note "~%asyncio.wait_for: :timeout signals await-timeout:")
  (multiple-value-bind (secs res)
      (timed (evp:run-promise
              (lambda () (evp:sleep-promise ev:*event-loop* 5))
              :backend (libuv) :timeout 0.5))
    (note "  sleep-promise 5 s under :timeout 0.5 => ~A after ~,2F s, await-timeout-seconds ~A"
          (type-of res) secs
          (if (typep res 'evp:await-timeout) (evp:await-timeout-seconds res) "-")))
  (note "~%A rejected promise is re-signalled by run-promise:")
  (multiple-value-bind (secs res)
      (timed (evp:run-promise
              (lambda () (http:get-async (format nil "http://127.0.0.1:~D/" (free-port))
                                         :timeout 2))
              :backend (libuv) :timeout 10))
    (note "  get-async to a closed port => ~A after ~,2F s (typep http:http-error: ~A)"
          (type-of res) secs (typep res 'http:http-error))))

(defparameter +demo-proxy-credentials+ "dXNlcjpzZWNyZXQ="
  "user:secret in base64: the made-up proxy credentials of demo 4.")

(defun %hex-prefix (octets &optional (n 6))
  (format nil "~{~2,'0X~^ ~}"
          (coerce (subseq octets 0 (min n (length octets))) 'list)))

(defun %client-hello-p (octets)
  (and (>= (length octets) 6)
       (= #x16 (aref octets 0))
       (= 3 (aref octets 1))
       (= 1 (aref octets 5))))

(defun %head-lines (head)
  (loop with start = 0
        for end = (search (coerce '(#\Return #\Newline) 'string) head :start2 start)
        while (and end (> end start))
        collect (subseq head start end)
        do (setf start (+ end 2))))

(defun %proxy-auth-line (head)
  (find-if (lambda (line) (eql 0 (search "proxy-authorization:" (string-downcase line))))
           (%head-lines head)))

(defparameter *proxy-variables*
  '("https_proxy" "HTTPS_PROXY" "http_proxy" "HTTP_PROXY"
    "all_proxy" "ALL_PROXY" "no_proxy" "NO_PROXY"))

(defun %call-with-proxy-env (thunk &key http https)
  "Call THUNK with http_proxy=HTTP and https_proxy=HTTPS (each when given)
   the only proxy variables set."
  (let ((saved (mapcar (lambda (name) (cons name (uiop:getenv name))) *proxy-variables*)))
    (unwind-protect
        (progn
          (dolist (name *proxy-variables*)
            (setf (uiop:getenv name) ""))
          (when http
            (setf (uiop:getenv "http_proxy") http))
          (when https
            (setf (uiop:getenv "https_proxy") https))
          (funcall thunk))
      (dolist (name *proxy-variables*)
        (setf (uiop:getenv name) ""))
      (loop for (name . value) in saved
            when (plusp (length value))
              do (setf (uiop:getenv name) value)))))

(defun %call-with-https-proxy-env (proxy thunk)
  "Call THUNK with https_proxy=PROXY the only proxy variable set."
  (%call-with-proxy-env thunk :https proxy))

(defun %via-https-proxy (backend url &key verify)
  "SESSION-GET of URL on BACKEND in a trust-env session, with a fresh
   loopback https:// proxy named by HTTPS_PROXY. → (values result record seconds)."
  (multiple-value-bind (port record stop) (start-tls-proxy)
    (multiple-value-bind (secs res)
        (%call-with-https-proxy-env
         (format nil "https://user:secret@127.0.0.1:~D" port)
         (lambda ()
           (timed (http:with-session (s :backend backend :verify verify :timeout 10)
                    (http:session-get s url)))))
      (funcall stop)
      (values res record secs))))

(defun %show-proxy-view (record)
  (cond
   ((not (pr-connected record))
    (note "      proxy: no connection, not one octet"))
   (t
    (note "      proxy, first octets off the socket: ~A  ~A"
          (%hex-prefix (pr-raw record))
          (if (%client-hello-p (pr-raw record))
              "(TLS handshake record: a ClientHello)"
              "(not TLS)"))
    (when (pr-cleartext record)
      (note "      in cleartext: ~{~A~^ | ~}" (%head-lines (pr-cleartext record))))
    (when (plusp (length (pr-inside record)))
      (note "      inside TLS: ~A" (first (%head-lines (pr-inside record))))
      (note "                  ~A" (or (%proxy-auth-line (pr-inside record))
                                       "(no Proxy-Authorization)")))
    (when (and (%client-hello-p (pr-raw record))
               (zerop (length (or (pr-inside record) ""))))
      (note "      inside TLS: nothing (the client ended the handshake)"))
    (when (plusp (length (pr-tunnel record)))
      (note "      tunnel, first octets: ~A  ~A"
            (%hex-prefix (pr-tunnel record))
            (if (%client-hello-p (pr-tunnel record))
                "(the origin's ClientHello: TLS inside TLS)"
                "(not TLS)")))
    (when (pr-origin record)
      (note "      origin, inside the inner TLS: ~A (Proxy-Authorization ~A)"
            (first (%head-lines (pr-origin record)))
            (if (%proxy-auth-line (pr-origin record)) "present" "absent")))
    (note "      credentials in the octets off the socket: ~A"
          (if (search +demo-proxy-credentials+
                      (babel:octets-to-string (pr-raw record) :encoding :latin-1))
              "YES, in cleartext"
              "no")))))

(defun %call-trusting-demo-ca (thunk)
  "THUNK with a TLS context that trusts certs/ca.crt (and only it)."
  (let ((ctx (cl+ssl:make-context :verify-location (%cert "ca.crt"))))
    (cl+ssl:with-global-context (ctx :auto-free-p t)
      (funcall thunk))))

(defun %result-text (res)
  (if (typep res 'condition)
      (short res)
      (format nil "~D ~S" (hp:response-status res) (body-text res))))

(defun demo-4 ()
  (banner "Demo 4: https:// proxies are reached over TLS (http-protocol#53)")
  (note "HTTPS_PROXY=https://user:secret@127.0.0.1:P (made-up credentials), read by a trust-env")
  (note "session. The proxy is a loopback TLS listener (tls-proxy.lisp). It logs the first octets")
  (note "off the socket and what it reads inside TLS; through CONNECT it is the origin as well.")
  (note "Before: http-protocol 0.4.4 classed the proxy :http and http-backend-async 0.2.28 sent")
  (note "the request line and Proxy-Authorization to it in plain TCP (http-backend-async#81).")
  (let ((*standard-output* (make-broadcast-stream))
        (*error-output* (make-broadcast-stream)))
    ;; async offers h2 over ALPN, so its first https request loads
    ;; http2/client. Load it now, quietly, to keep its compiler output out.
    (ignore-errors (asdf:load-system "http2/client")))
  (let ((refusal nil))
    (dolist (backend '(:async :dexador))
      (dolist (url '("http://origin.test/demo" "https://origin.test/demo"))
        (multiple-value-bind (res record secs) (%via-https-proxy backend url)
          (when (typep res 'hp:proxy-tls-unsupported)
            (setf refusal res))
          (note "~%  ~(~8A~) ~26A => ~A (~,2F s)" backend url (%result-text res) secs)
          (%show-proxy-view record))))
    (when refusal
      (note "~%dexador's refusal, in full: ~A" refusal)
      (note "  typep unsupported-operation: ~A, operation ~S"
            (typep refusal 'hp:unsupported-operation)
            (hp:unsupported-operation-operation refusal))
      ;; Once more, to look at the restart while the condition is live.
      (let ((report nil))
        (multiple-value-bind (port record stop) (start-tls-proxy)
          (declare (ignore record))
          (%call-with-https-proxy-env
           (format nil "https://user:secret@127.0.0.1:~D" port)
           (lambda ()
             (handler-case
                 (handler-bind ((hp:proxy-tls-unsupported
                                 (lambda (c)
                                   (let ((restart (find-restart 'use-value c)))
                                     (setf report (and restart (princ-to-string restart)))))))
                   (http:with-session (s :backend :dexador :timeout 10)
                     (http:session-get s "https://origin.test/demo")))
               (error () nil))))
          (funcall stop))
        (note "  its USE-VALUE restart: ~A" (or report "none")))))
  (note "~%The proxy hop uses the session's TLS settings (async, :verify t):")
  (multiple-value-bind (res record secs)
      (%call-trusting-demo-ca
       (lambda () (%via-https-proxy :async "https://origin.test/demo" :verify t)))
    (note "~%  test CA trusted    https://origin.test/demo => ~A (~,2F s)" (%result-text res) secs)
    (note "      (the proxy's certificate checked against 127.0.0.1, the origin's against origin.test)")
    (%show-proxy-view record))
  (multiple-value-bind (res record secs)
      (%via-https-proxy :async "https://origin.test/demo" :verify t)
    (note "~%  CA not trusted     https://origin.test/demo => ~A (~,2F s)" (%result-text res) secs)
    (%show-proxy-view record)))

(defparameter +demo-origin-credentials+ "YWxpY2U6bWFkZS11cA=="
  "alice:made-up in base64: the made-up Authorization of demo 4's redirects.")

(defun %redirect-via (kinds from status to)
  "SESSION-GET of FROM on http-backend-async with made-up Authorization,
   through fresh loopback proxies of KINDS given as the session's :PROXY
   (cl-stack-http#34): one proxy URL for both schemes, or with (:http :https)
   a per-scheme table, the plain one for http:// and the TLS one for
   https://. No proxy variable is set. FROM answers STATUS with Location TO.
   → (values result ((proxy . hops) …) seconds)"
  (let* ((routes (list (list from status to)))
         (proxies (mapcar (lambda (kind) (start-redirect-proxy kind routes)) kinds))
         (http (redirect-proxy-url (first proxies)))
         (https (redirect-proxy-url (car (last proxies))))
         (session-proxy (if (rest kinds)
                            (list (cons "http" http) (cons "https" https))
                            http)))
    (multiple-value-bind (secs res)
        (%call-with-proxy-env
         (lambda ()
           (timed (http:with-session (s :backend :async :verify nil :timeout 10
                                        :proxy session-proxy)
                    (http:session-get s from :auth '(:basic "alice" "made-up"))))))
      (values res
              (mapcar (lambda (proxy) (cons proxy (stop-redirect-proxy proxy))) proxies)
              secs))))

(defun %credentials-text (head)
  (format nil "~A, ~A"
          (or (%proxy-auth-line head) "no Proxy-Authorization")
          (if (search +demo-origin-credentials+ head) "Authorization" "no Authorization")))

(defun %show-redirect-hop (proxy hop)
  (let ((who (format nil "the ~(~A~):// proxy" (rp-kind proxy))))
    (cond
     ((hop-connect hop)
      (note "      ~A reads: ~A  (~A)" who (first (%head-lines (hop-connect hop)))
            (or (%proxy-auth-line (hop-connect hop)) "no Proxy-Authorization"))
      (note "        the origin reads in the tunnel: ~A  (~A)"
            (first (%head-lines (hop-head hop))) (%credentials-text (hop-head hop))))
     (t
      (note "      ~A reads: ~A  (~A)" who (first (%head-lines (hop-head hop)))
            (%credentials-text (hop-head hop)))))))

(defun demo-4-redirects ()
  (banner "Demo 4, continued: a redirect through the proxy (http-backend-async#82)")
  (note "Each run follows one 301 on http-backend-async. The session's :proxy (cl-stack-http#34) names")
  (note "loopback proxies (redirect-proxy.lisp) that play origin.test themselves; no proxy variable is set.")
  (note "One https:// or http:// proxy URL serves both schemes, or a per-scheme table names a plain one")
  (note "for http:// and a TLS one for https://.")
  (note "The proxy URLs carry user:secret, the request :auth alice:made-up (both made up). The proxy")
  (note "logs the head it reads, and the head the origin reads inside a CONNECT tunnel. Each hop is")
  (note "built for its own URL: http:// in absolute-form with Proxy-Authorization, https:// through")
  (note "CONNECT with none inside the tunnel, the proxy picked again, Authorization dropped on another")
  (note "origin (here, another scheme).")
  (note "Before: 0.2.29 sent the https:// hop into the tunnel as GET https://origin.test/b with")
  (note "Proxy-Authorization and Authorization, the http:// hop to the proxy as GET /b without")
  (note "Proxy-Authorization (a proxy cannot route that: 400), and kept the first hop's proxy.")
  (dolist (run '(((:https) "http://origin.test/a" 301 "https://origin.test/b")
                 ((:https) "https://origin.test/a" 301 "http://origin.test/b")
                 ((:http) "http://origin.test/a" 301 "https://origin.test/b")
                 ((:http) "https://origin.test/a" 301 "http://origin.test/b")
                 ((:http :https) "http://origin.test/a" 301 "https://origin.test/b")
                 ((:http :https) "https://origin.test/a" 301 "http://origin.test/b")))
    (destructuring-bind (kinds from status to) run
      (multiple-value-bind (res seen secs) (%redirect-via kinds from status to)
        (note "~%  ~A -> ~D -> ~A, ~A => ~A (~,2F s)"
              from status to
              (if (rest kinds)
                  ":proxy ((\"http\" . http://…) (\"https\" . https://…))"
                  (format nil ":proxy ~(~A~)://…" (first kinds)))
              (%result-text res) secs)
        (when (typep res 'hp:http-response)
          (note "      history: ~{~A~^, ~}"
                (mapcar #'hp:response-url (hp:response-history res))))
        (let ((hops (loop for (proxy . hops) in seen
                          append (mapcar (lambda (hop) (cons proxy hop)) hops))))
          (loop for (proxy . hop) in (sort hops #'< :key (lambda (pair) (hop-at (cdr pair))))
                do (%show-redirect-hop proxy hop))
          (loop for (proxy) in seen
                when (rp-errors proxy)
                  do (note "      ~(~A~):// proxy errors: ~{~A~^; ~}" (rp-kind proxy)
                           (rp-errors proxy))))))))

(defun %precedence-run (backend &key session-proxy request-proxy (trust-env t))
  "GET http://origin.test/p on BACKEND while http_proxy names the :ENV proxy.
   With SESSION-PROXY the session's :PROXY names the :SESSION proxy, with
   REQUEST-PROXY the request's names the :REQUEST one; TRUST-ENV goes to the
   session. The three are plain loopback proxies that play origin.test.
   → (values result the roles of the proxies that read the request)"
  (let* ((proxies (loop for role in '(:env :session :request)
                        collect (cons role (start-redirect-proxy :http '()))))
         (env-url (redirect-proxy-url (cdr (assoc :env proxies))))
         (session-url (and session-proxy
                           (redirect-proxy-url (cdr (assoc :session proxies)))))
         (request-url (and request-proxy
                           (redirect-proxy-url (cdr (assoc :request proxies)))))
         (res (%call-with-proxy-env
               (lambda ()
                 (handler-case
                     (http:with-session (s :backend backend :timeout 5
                                           :trust-env trust-env :proxy session-url)
                       (apply #'http:session-get s "http://origin.test/p"
                              (when request-url (list :proxy request-url))))
                   (error (e) e)))
               :http env-url)))
    (values res
            (loop for (role . proxy) in proxies
                  when (stop-redirect-proxy proxy)
                    collect role))))

(defun demo-4-precedence ()
  (banner "Demo 4, continued: which proxy a session uses (cl-stack-http#34, #35)")
  (note "http_proxy names a loopback proxy, and two more stand by for the session's :proxy and the")
  (note "request's. Each request is GET http://origin.test/p; origin.test does not resolve, so a")
  (note "request that goes direct fails. As in requests: a request :proxy wins over the session's,")
  (note "the session's over the environment, which applies under :trust-env (the default);")
  (note ":trust-env nil does not read it.")
  (note "Before: cl-stack-http 0.2.0 gave each request the system proxy config, which wins over the")
  (note "session's, so a session :proxy went through http_proxy (or direct when none was set), and")
  (note ":trust-env nil still went through http_proxy (http-protocol's default config reads it).")
  (dolist (backend '(:dexador :async))
    (dolist (run '(("session :proxy" :session-proxy t)
                   ("session and request :proxy" :session-proxy t :request-proxy t)
                   ("no :proxy" )
                   ("no :proxy, :trust-env nil" :trust-env nil)
                   ("session :proxy, :trust-env nil" :session-proxy t :trust-env nil)))
      (destructuring-bind (label &rest keys) run
        (multiple-value-bind (res readers) (apply #'%precedence-run backend keys)
          (note "  ~(~8A~) ~31A => ~A~%~44Tread by: ~:[nobody (direct)~;~:*~{the ~(~A~) proxy~^, ~}~]"
                backend label (%result-text res) readers))))))

(defun %redirect-run (backend method status)
  "METHOD /redirect/STATUS on BACKEND in a new session, with a 3-octet body
   for POST and PUT. The session uses the backend's default pool, shared with
   the other runs. → (values result origin-log-mark)"
  (let ((mark (origin-mark)))
    (values (handler-case
                (http:with-session (s :backend backend :trust-env nil)
                  (apply #'http:session-request s method
                         (url (format nil "/redirect/~D" status))
                         (when (member method '(:post :put))
                           (list :content (babel:string-to-octets "x=1")))))
              (error (e) e))
            mark)))

(defun demo-5 ()
  (banner "Demo 5: a redirect keeps HEAD and its connection (http-backend-async#84, #85)")
  (note "The origin answers /redirect/S with S and Location: /target over keep-alive connections;")
  (note "it logs each request's method, connection and body. Each run is one request in a new session;")
  (note "sessions share the backend's pool, so a run can start on the connection the last one left.")
  (note "RFC 9110 §15.4: 303 turns anything but HEAD into GET, 301 and 302 turn only POST into GET,")
  (note "and a method that stays sends its body again.")
  (note "Before: http-backend-async 0.2.30 sent GET /target after a HEAD's 301, 302 or 303 and got a")
  (note "body; both backends turned a 301/302 PUT or DELETE into a GET without its body; and async")
  (note "closed the redirect's kept-alive connection, so /target came on a second one (#85).")
  (dolist (backend '(:dexador :async))
    (dolist (run '((:head 301) (:head 302) (:head 303) (:post 302) (:put 301)
                   (:delete 302) (:put 303)))
      (destructuring-bind (method status) run
        (multiple-value-bind (res mark) (%redirect-run backend method status)
          (let ((log (origin-log-since mark)))
            (note "~%  ~(~8A~) ~(~6A~) /redirect/~D => ~A, history ~A, ~D connection~:P"
                  backend method status (%result-text res)
                  (if (typep res 'hp:http-response)
                      (mapcar #'hp:response-status (hp:response-history res))
                      "-")
                  (length (remove-duplicates (mapcar #'first log)))))
          (show-log mark))))))

;;; ------------------------------------------------------------------
;;; Demo 6: one default User-Agent on every backend (http-protocol#54)

(defparameter *ua-cases*
  '(("default" nil nil)
    ("session sets" (("User-Agent" . "my-app/1.0")) nil)
    ("request sets" nil (("User-Agent" . "req/2")))
    ("request over session" (("User-Agent" . "my-app/1.0")) (("User-Agent" . "req/2")))
    ("request NIL" nil (("User-Agent")))
    ("session NIL" (("User-Agent")) nil))
  "(label session-headers request-headers). (\"User-Agent\") is a NIL value.")

(defun %ua-run (backend session-headers request-headers &key (path "/ua"))
  "GET PATH on BACKEND in a new session. → (values result origin-log-mark)"
  (let ((mark (origin-mark)))
    (values (handler-case
                (http:with-session (s :backend backend :trust-env nil
                                      :headers session-headers)
                  (apply #'http:session-request s :get (url path)
                         (when request-headers (list :headers request-headers))))
              (error (e) e))
            mark)))

(defun %sent-user-agents (mark)
  (mapcar #'fourth (origin-log-since mark)))

(defun %get-needing-user-agent (backend)
  "GET /needs-ua (403 without a User-Agent, like GitHub's REST API) with
   raise-for-status. Restart USE-USER-AGENT retries with the given value."
  (restart-case
      (http:with-session (s :backend backend :trust-env nil)
        (hp:raise-for-status (http:session-request s :get (url "/needs-ua"))))
    (use-user-agent (ua)
      :report "Retry with this User-Agent."
      (http:with-session (s :backend backend :trust-env nil)
        (hp:raise-for-status
         (http:session-request s :get (url "/needs-ua")
                                 :headers (list (cons "User-Agent" ua))))))))

(defun demo-6 ()
  (banner "Demo 6: one default User-Agent on every backend (http-protocol#54)")
  (note "Before: dexador sent Dexador/0.9.16.1 (SBCL ...), http-backend-async sent none.")
  (note "Now send / send-async add http-protocol:*default-user-agent* = ~S" hp:*default-user-agent*)
  (note "unless the session or the request names User-Agent; a NIL value sends none.")
  (note "Python requests, same cases: python-requests/<v>, my-app/1.0, req/2, req/2, none, none.")
  (dolist (backend '(:dexador :async))
    (note "~%  ~(~A~):" backend)
    (dolist (case *ua-cases*)
      (destructuring-bind (label session-headers request-headers) case
        (multiple-value-bind (res mark) (%ua-run backend session-headers request-headers)
          (note "    ~22A => ~A, User-Agent on the wire: ~{~A~^, ~}"
                label (%result-text res) (%sent-user-agents mark))))))
  (note "~%  Both backends build the wire headers with http-protocol:merge-headers (0.7.0,")
  (progn
    (note "  http-protocol#82): before, dexador kept the session value and sent its own when")
    (note "  User-Agent was NIL (http-backend-dexador#50, fixed in 0.2.10).")
    (note "  (merge-headers '((\"User-Agent\" . \"my-app/1.0\") (\"Accept\" . \"a/b\"))")
    (note "                 '((\"user-agent\" . \"req/2\") (\"accept\" . nil)))")
    (note "    => ~S" (hp:merge-headers '(("User-Agent" . "my-app/1.0") ("Accept" . "a/b"))
                                        '(("user-agent" . "req/2") ("accept" . nil)))))
  (note "~%Failure path: *default-user-agent* NIL, GET /needs-ua (403 without a User-Agent):")
  (let ((hp:*default-user-agent* nil)
        (mark (origin-mark)))
    (let ((res (handler-bind
                   ((hp:http-client-error
                      (lambda (e)
                        (note "  signalled ~A (status ~D); invoking restart USE-USER-AGENT"
                              (type-of e) (hp:http-status-error-status e))
                        (invoke-restart 'use-user-agent "my-app/1.0"))))
                 (%get-needing-user-agent :async))))
      (note "  after the restart: ~A" (%result-text res))
      (show-log mark))))

(defun demo-7 ()
  (banner "Demo 7 — optional HTTP systems")
  (let ((loaded (hp:try-load-http-system "http-protocol"))
        (missing (hp:try-load-http-system "harness-absent-http-backend")))
    (assert (and loaded (not missing)))
    (note "Already loaded http-protocol returned ~S." loaded)
    (note "Missing backend returned ~S. The caller can choose a fallback." missing)))

(defun run-demos ()
  (setf *maker-at-start* http-backend-async:*event-backend-maker*)
  (note "cl-stack-http ~A, http-protocol ~A, event-protocol ~A, http-backend-dexador ~A, http-backend-async ~A, event-backend-libuv ~A, dexador ~A"
        (asdf:component-version (asdf:find-system "cl-stack-http"))
        (asdf:component-version (asdf:find-system "http-protocol"))
        (asdf:component-version (asdf:find-system "event-protocol"))
        (asdf:component-version (asdf:find-system "http-backend-dexador"))
        (asdf:component-version (asdf:find-system "http-backend-async"))
        (asdf:component-version (asdf:find-system "event-backend-libuv"))
        (asdf:component-version (asdf:find-system "dexador")))
  (multiple-value-bind (port stop) (start-origin)
    (setf *port* port)
    (unwind-protect
         (progn
           ;; The first facade request loads the optional content-encoding
           ;; codecs (brotli, zstd, snappy); keep their compiler output out.
           (let ((*standard-output* (make-broadcast-stream))
                 (*error-output* (make-broadcast-stream)))
             (ignore-errors
               (http:with-backend (:dexador) (http:get (url "/warm-up")))))
           (note "(a warm-up request on dexador loaded the optional content-encoding codecs)")
           (demo-1) (demo-2) (demo-3) (demo-4) (demo-4-redirects) (demo-4-precedence) (demo-5) (demo-6) (demo-7))
      (funcall stop)))
  (banner "done")
  t)
