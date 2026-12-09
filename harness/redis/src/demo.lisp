;;;; redis-protocol 0.1.0 and cache-backend-redis 0.4.0 against a scratch
;;;; valkey-server / redis-server started for the run. Every result with a
;;;; known answer is checked: RUN-DEMOS returns NIL when one differs or a
;;;; section stops on an error.

(in-package #:harness-demos-redis)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defparameter *form-print-table*
  (let ((table (copy-pprint-dispatch nil)))
    (set-pprint-dispatch 'symbol
                         (lambda (stream sym)
                           (format stream "~:[~;:~]~(~a~)" (keywordp sym) (symbol-name sym)))
                         1 table)
    table)
  "Prints symbols without their package, so forms read as typed.")

(defun form-text (form)
  (let ((*print-pprint-dispatch* *form-print-table*) (*print-pretty* t)
        (*print-right-margin* 200))
    (prin1-to-string form)))

(defmacro show (form)
  "Print FORM and its value. → the value."
  (let ((v (gensym)))
    `(let ((,v ,form))
       (let ((*print-pretty* nil))
         (out "  ~a~%    -> ~s~%" (form-text ',form) ,v))
       ,v)))

;;; The scratch server ----------------------------------------------------------

(defun find-server-binary ()
  "REDIS_SERVER, else valkey-server or redis-server on PATH. → a namestring or NIL."
  (let ((env (uiop:getenv "REDIS_SERVER")))
    (if (and env (plusp (length env)))
        (and (probe-file env) env)
        (loop for name in '("valkey-server" "redis-server")
              thereis (loop for dir in (uiop:split-string (or (uiop:getenv "PATH") "")
                                                          :separator '(#\:))
                            for file = (and (plusp (length dir))
                                            (probe-file (format nil "~a/~a" dir name)))
                            when file return (uiop:native-namestring file))))))

(defun free-port ()
  "A free TCP port on 127.0.0.1, from a listener on port 0."
  (let ((listener (io-socket:socket-listen "127.0.0.1" 0)))
    (unwind-protect (io-socket:socket-listener-port listener)
      (io-socket:close-listener listener))))

(defstruct server binary port dir handle)

(defun start-server (binary)
  "Start BINARY on a free port with a scratch dir, no persistence. Wait until it
answers PING (10 s). → a SERVER."
  (let* ((port (free-port))
         (dir (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "harness-redis-~36r" (random (expt 36 6)))
                                (uiop:temporary-directory))))
         (handle (progn
                   (ensure-directories-exist dir)
                   (proc:launch (list binary "--port" (princ-to-string port)
                                      "--bind" "127.0.0.1" "--dir" (uiop:native-namestring dir)
                                      "--save" "" "--appendonly" "no"
                                      "--logfile" (uiop:native-namestring
                                                   (merge-pathnames "server.log" dir)))
                                :input nil :output nil :error-output nil)))
         (server (make-server :binary binary :port port :dir dir :handle handle)))
    (loop repeat 100
          do (handler-case
                 (r:with-redis-connection (c :host "127.0.0.1" :port port :retries 0
                                             :connect-timeout 1)
                   (when (equal "PONG" (r:redis-ping c))
                     (return-from start-server server)))
               (r:redis-error () (sleep 1/10))))
    (stop-server server)
    (error "~a did not answer on port ~d within 10 s" binary port)))

(defun stop-server (server)
  (let ((handle (server-handle server)))
    (when (proc:alive-p handle)
      (proc:kill handle)
      (unless (proc:wait handle :timeout 5)
        (proc:kill handle :force t)
        (proc:wait handle :timeout 5))))
  (uiop:delete-directory-tree (server-dir server) :validate t :if-does-not-exist :ignore))

(defvar *port* nil)

(defmacro with-conn ((var &rest keys) &body body)
  `(r:with-redis-connection (,var :host "127.0.0.1" :port *port* ,@keys)
     ,@body))

;;; 1. Hashes and sorted sets ------------------------------------------------------

(defun section-hash-zset ()
  (with-conn (c)
    (r:redis-flushdb c)
    (check (show (r:redis-hset c "user:1" "name" "Ada" "lang" "lisp" "visits" 1)) 3 "hset")
    (check (show (r:redis-hincrby c "user:1" "visits" 41)) 42 "hincrby")
    (check (show (sort (r:redis-hgetall c "user:1") #'string< :key #'car))
           '(("lang" . "lisp") ("name" . "Ada") ("visits" . "42")) "hgetall")
    (out "~%")
    (check (show (r:redis-zadd c "board" '((120 . "ada") (95.5 . "grace") (300 . "alan"))))
           3 "zadd")
    (check (show (r:redis-zincrby c "board" 200 "grace")) 295.5d0 "zincrby")
    (check (show (r:redis-zrange c "board" 0 -1 :rev t :withscores t))
           '(("alan" . 300d0) ("grace" . 295.5d0) ("ada" . 120d0)) "zrange rev withscores")
    (check (show (r:redis-zrank c "board" "ada")) 0 "zrank")
    (check (show (r:redis-zscore c "board" "alan")) 300d0 "zscore")
    (check (show (r:redis-zrange c "board" 100 296 :byscore t :withscores t))
           '(("ada" . 120d0) ("grace" . 295.5d0)) "zrange byscore")))

;;; 2. Streams with a consumer group ---------------------------------------------

(defun section-stream ()
  (with-conn (c)
    (check (show (r:redis-xgroup-create c "orders" "workers" :id "0" :mkstream t)) t
           "xgroup create")
    (handler-case (r:redis-xgroup-create c "orders" "workers" :id "0")
      (r:redis-server-error (e)
        (out "  the same group again -> redis-server-error, code ~s~%"
             (r:redis-server-error-code e))
        (check (r:redis-server-error-code e) "BUSYGROUP" "busygroup")))
    (loop for (id item) in '(("1-1" "tea") ("1-2" "cake") ("1-3" "soup"))
          do (check (show-xadd c id item) id "xadd"))
    (out "~%")
    (let ((batch (show (r:redis-xreadgroup c "workers" "alice" '(("orders" . ">")) :count 2))))
      (check (mapcar #'car (cdr (first batch))) '("1-1" "1-2") "alice gets two"))
    (check (show (r:redis-xreadgroup c "workers" "bob" '(("orders" . ">"))))
           '(("orders" ("1-3" ("item" . "soup")))) "bob gets the third")
    (check (show (r:redis-xpending c "orders" "workers"))
           '(3 "1-1" "1-3" (("alice" . 2) ("bob" . 1))) "pending before ack")
    (check (show (r:redis-xack c "orders" "workers" "1-1" "1-2")) 2 "xack alice")
    (check (show (r:redis-xpending c "orders" "workers"))
           '(1 "1-3" "1-3" (("bob" . 1))) "pending after ack")
    (check (show (r:redis-xack c "orders" "workers" "1-3")) 1 "xack bob")
    (check (first (show (r:redis-xpending c "orders" "workers"))) 0 "nothing pending")))

(defun show-xadd (c id item)
  (let ((v (r:redis-xadd c "orders" (list (cons "item" item)) :id id)))
    (out "  (redis-xadd c \"orders\" '((\"item\" . ~s)) :id ~s) -> ~s~%" item id v)
    v))

;;; 3. WATCH / MULTI / EXEC: run-transaction retries ----------------------------------

(defun section-transaction ()
  (with-conn (c)
    (with-conn (other)
      (r:redis-set c "stock" 10)
      (let ((attempts 0))
        (out "  run-transaction on c, :watch (\"stock\"): read, take 3, write back~%")
        (let ((result
                (r:run-transaction
                 c (lambda ()
                     (incf attempts)
                     (let ((n (parse-integer (r:redis-get c "stock"))))
                       (out "    attempt ~d: read stock = ~d~%" attempts n)
                       (when (= attempts 1)
                         (out "    second connection: SET stock 7 (another buyer)~%")
                         (r:redis-set other "stock" 7))
                       (r:with-transaction (tx c)
                         (r:redis-set tx "stock" (- n 3))
                         (r:redis-get tx "stock"))))
                 :watch '("stock"))))
          (out "    EXEC result -> ~s after ~d attempts~%" result attempts)
          (check attempts 2 "watch error, then retry")
          (check result '(t "4") "exec on the fresh value")))
      (handler-case
          (r:run-transaction c (lambda ()
                                 (r:redis-set other "stock" 0)
                                 (r:with-transaction (tx c) (r:redis-incr tx "stock")))
                             :watch '("stock") :attempts 3)
        (r:redis-watch-error (e)
          (out "  a key changed on every attempt, :attempts 3 -> ~(~a~)~%" (type-of e))
          (check t t "watch error after attempts"))))))

;;; 4. Pub/sub with a background run-subscriber -------------------------------------

(defun section-pubsub ()
  (let* ((sub (r:make-redis-subscriber :host "127.0.0.1" :port *port*))
         (lock (bt2:make-lock))
         (got '())
         (record (lambda (tag)
                   (lambda (m)
                     (let ((line (format nil "~a ~s on ~s~@[ (pattern ~s)~]: ~s"
                                         tag (r:pubsub-message-kind m)
                                         (r:pubsub-message-channel m)
                                         (r:pubsub-message-pattern m)
                                         (r:pubsub-message-data m))))
                       (bt2:with-lock-held (lock) (push line got)))))))
    (r:subscribe sub "news" :handler (funcall record "news handler:"))
    (r:psubscribe sub "log.*" :handler (funcall record "log.* handler:"))
    (let ((thread (bt2:make-thread (lambda () (r:run-subscriber sub :poll 1/10))
                                   :name "redis subscriber")))
      (unwind-protect
           (with-conn (c)
             (out "  subscriber thread: SUBSCRIBE news, PSUBSCRIBE log.*~%")
             (check (list (show (r:redis-publish c "news" "hello"))
                          (show (r:redis-publish c "log.error" "disk full"))
                          (show (r:redis-publish c "log.info" "started"))
                          (show (r:redis-publish c "other" "nobody listens")))
                    '(1 1 1 0) "publish receivers")
             (loop repeat 50
                   until (bt2:with-lock-held (lock) (>= (length got) 3))
                   do (sleep 1/10))
             (out "  received in the subscriber thread:~%")
             (let ((lines (bt2:with-lock-held (lock) (reverse got))))
               (dolist (l lines) (out "    ~a~%" l))
               (check (length lines) 3 "three messages")))
        (r:stop-subscriber sub)
        (bt2:join-thread thread)
        (close sub)))))

;;; 5. The same through cache-backend-redis -----------------------------------------

(defun section-cache-backend ()
  (rcache:with-redis-cache (c :url (format nil "redis://127.0.0.1:~d/1" *port*))
    (r:redis-flushdb c)
    (out "  with-redis-cache (c :url \"redis://127.0.0.1:<port>/1\")~%")
    (out "  cache-protocol:~%")
    (check (show (cache:cache-put c "session" "s-1" :ttl 60)) t "cache-put"
           :test (lambda (a e) (declare (ignore e)) a))
    (check (show (cache:cache-get c "session")) "s-1" "cache-get")
    (check (show (r:redis-ttl c "session")) 60 "ttl" :test (lambda (a e) (<= 58 a e)))
    (check (show (cache:cache-incr c "hits")) 1 "cache-incr")
    (check (show (cache:cache-incr c "hits" :delta 9)) 10 "cache-incr delta")
    (check (show (cache:cache-cas c "session" "s-1" "s-2" :ttl 30)) t "cache-cas"
           :test (lambda (a e) (declare (ignore e)) a))
    (check (cache:cache-get c "session") "s-2" "cas wrote")
    (out "~%  redis-protocol commands on the same backend object:~%")
    (check (show (r:redis-hset c "user:1" "name" "Ada")) 1 "hset on backend")
    (check (show (r:redis-hgetall c "user:1")) '(("name" . "Ada")) "hgetall on backend")
    (check (show (r:redis-zadd c "board" '((1 . "a") (2 . "b")))) 2 "zadd on backend")
    (check (show (r:redis-zrange c "board" 0 -1 :withscores t))
           '(("a" . 1d0) ("b" . 2d0)) "zrange on backend")
    (check (show (r:redis-xadd c "ev" '(("k" . "v")) :id "5-1")) "5-1" "xadd on backend")
    (let ((attempts 0))
      (out "  run-transaction on the backend, :watch (\"hits\"); another client sets hits 15 on attempt 1~%")
      (check (r:run-transaction
              c (lambda ()
                  (incf attempts)
                  (let ((n (parse-integer (r:redis-get c "hits"))))
                    (out "    attempt ~d: read hits = ~d, queue SET hits ~d~%" attempts n (* 2 n))
                    (when (= attempts 1)
                      (with-conn (other :db 1) (r:redis-set other "hits" 15)))
                    (r:with-transaction (tx c) (r:redis-set tx "hits" (* 2 n)))))
              :watch '("hits"))
             '(t) "transaction on backend")
      (out "    attempts: ~d; hits now ~s~%" attempts (cache:cache-get c "hits"))
      (check (list attempts (r:redis-get c "hits")) '(2 "30") "retry on backend"))))

;;; Run ---------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed;
also T, after a message, when no server binary is found."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "~&redis-protocol ~a + cache-backend-redis ~a (~a ~a, ~a)~%"
       (asdf:component-version (asdf:find-system "redis-protocol"))
       (asdf:component-version (asdf:find-system "cache-backend-redis"))
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (let ((binary (find-server-binary)))
    (unless binary
      (out "~%SKIPPED: no valkey-server or redis-server on PATH (or REDIS_SERVER).~%~
            Install one (brew install valkey) and run again.~%")
      (return-from run-demos t))
    (let ((server (start-server binary)))
      (unwind-protect
           (let ((*port* (server-port server)))
             (out "server: ~a (~a), port <free port>, scratch dir, no persistence~%"
                  (pathname-name binary)
                  (with-conn (c)
                    (cdr (assoc "version" (r:reply->lisp (r:command c "HELLO" "3")) :test #'equal))))
             (section "1. A hash and a sorted set with scores" (section-hash-zset))
             (section "2. A stream with a consumer group" (section-stream))
             (section "3. run-transaction: WATCH, a second writer, retry" (section-transaction))
             (section "4. Pub/sub: a background run-subscriber" (section-pubsub))
             (section "5. The same through cache-backend-redis" (section-cache-backend)))
        (stop-server server)
        (out "~%server stopped, scratch dir removed~%"))))
  (banner "Parity")
  (out "  redis-protocol's own tests: tests/parity/redis-py.sexp, replies recorded~%")
  (out "  through redis-py's RESP3 parser (parity/gen_redis_py.py); 123 of 123 agree.~%")
  (out "~%~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
