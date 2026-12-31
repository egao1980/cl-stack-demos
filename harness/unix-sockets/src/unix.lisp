(in-package #:harness-demos-unix-sockets)

;;; Demos 1-5 and 7: Unix-domain listeners and connections (io-protocol#21).

(defun lisp-echo-client (path lines &rest connect-keys)
  "Connect to PATH, send LINES, → (values replies client-stream-type)."
  (let ((c (apply #'ios:unix-connect path :connect-timeout 5 :read-timeout 5 :write-timeout 5
                  connect-keys)))
    (unwind-protect
         (values (loop for line in lines
                       collect (progn (write-line-octets line c) (read-line-octets c)))
                 (type-of c))
      (close c))))

(defun accept-and-echo (l)
  "Accept one connection on L and serve it. → (values lines error)."
  (let ((s (ios:socket-accept l :timeout 10 :read-timeout 10 :write-timeout 10)))
    (unwind-protect (echo-session s) (close s))))

;;; ------------------------------------------------------------------
;;; Demo 1: with-unix-listener :mode, unix-connect, echo

(defun demo-1 ()
  (banner "Demo 1: with-unix-listener with :mode #o600, unix-connect, an echo")
  (multiple-value-bind (code out) (run-command '("sh" "-c" "umask"))
    (declare (ignore code))
    (note "this shell's umask: ~a" (string-trim '(#\Newline) out)))
  (let ((path (tmp-file "echo.sock"))
        (lines '("hello over AF_UNIX" "zwei" "три")))
    (ios:with-unix-listener (l path :mode #o600)
      (section (format nil "(with-unix-listener (l ~s :mode #o600) ...)" path))
      (note "listener ~a" (type-of l))
      (note "socket-listener-path ~s, socket-listener-port ~s, socket-listener-host ~s"
            (ios:socket-listener-path l) (ios:socket-listener-port l) (ios:socket-listener-host l))
      (show-file "socket file" path)
      (multiple-value-bind (kind bits) (file-kind path)
        (check "the file is a socket with mode #o600 (srw-------)" (and (eq kind :socket) (= bits #o600))))
      (section "a Lisp client thread: unix-connect, 3 lines, one of them Cyrillic")
      (let* ((client (spawn "echo client"
                            (lambda () (multiple-value-list (lisp-echo-client path lines))))))
        (multiple-value-bind (served err) (accept-and-echo l)
          (note "server: socket-accept → DEADLINE-STREAM; served ~s, then ~:[end of file~;~:*~a~]"
                served (and err (describe-condition err))))
        (let ((r (join-within client 10)))
          (if (typep r 'condition)
              (note "client → ~a" (describe-condition r))
              (note "client: unix-connect → ~a; replies ~s" (second r) (first r)))
          (check "each line came back as \"echo: <line>\""
                 (and (consp r) (equal (first r) (mapcar #'echo-reply lines)))))))
    (show-file "after with-unix-listener" path)
    (check "with-unix-listener's close-listener removed the socket file" (null (file-kind path)))

    (section "no :mode: the bits come from bind(2) and the umask")
    (let ((l (ios:unix-listen (tmp-file "default.sock"))))
      (show-file "socket file" (tmp-file "default.sock"))
      (ios:close-listener l))
    (section ":mode #o660, path given as a pathname")
    (let ((l (ios:unix-listen (pathname (tmp-file "group.sock")) :mode #o660)))
      (note "socket-listener-path → ~s (a ~a)" (ios:socket-listener-path l)
            (type-of (ios:socket-listener-path l)))
      (show-file "socket file" (tmp-file "group.sock"))
      (check "mode #o660 (srw-rw----)" (= #o660 (nth-value 1 (file-kind (tmp-file "group.sock")))))
      (ios:close-listener l))
    (section "a mode out of range is a type error before anything is made")
    (let ((r (timed (ios:unix-listen (tmp-file "bad-mode.sock") :mode #o17777))))
      (note "(unix-listen … :mode #o17777) → ~a" (describe-condition r))
      (check "TYPE-ERROR, no file left" (and (typep r 'type-error)
                                             (null (file-kind (tmp-file "bad-mode.sock"))))))))

;;; ------------------------------------------------------------------
;;; Demo 2: socket-peer-credentials

(defun creds-string (plist)
  (format nil "~{~(~s~) ~s~^ ~}" plist))

(defun demo-2 ()
  (banner "Demo 2: socket-peer-credentials (macOS: getpeereid + LOCAL_PEERPID)")
  (let ((path (tmp-file "creds.sock"))
        (pid (my-pid)) (uid (id-of "-u")) (gid (id-of "-g")))
    (note "this SBCL: pid ~d, uid ~d (id -u), gid ~d (id -g)" pid uid gid)
    (ios:with-unix-listener (l path :mode #o600)
      (section "a client thread in this process")
      (let* ((client (spawn "creds client"
                            (lambda ()
                              (let ((c (ios:unix-connect path :connect-timeout 5 :read-timeout 5)))
                                (unwind-protect
                                     (progn (read-byte c)
                                            (ios:socket-peer-credentials c))
                                  (close c))))))
             (s (ios:socket-accept l :timeout 5)))
        (let ((server-view (ios:socket-peer-credentials s)))
          (note "server side, (socket-peer-credentials accepted) → ~a" (creds-string server-view))
          (write-byte 1 s) (force-output s)
          (let ((client-view (join-within client 5)))
            (close s)
            (note "client side, (socket-peer-credentials client) → ~a"
                  (if (typep client-view 'condition) (describe-condition client-view)
                      (creds-string client-view)))
            (check "both views: pid, uid and gid of this SBCL"
                   (and (equal server-view (list :pid pid :uid uid :gid gid))
                        (equal client-view (list :pid pid :uid uid :gid gid)))))))

      (section "a child process: (proc:launch '(\"nc\" \"-U\" path))")
      (let* ((h (proc:launch (list "nc" "-U" path)))
             (child (proc:pid h))
             (s (ios:socket-accept l :timeout 10 :read-timeout 5 :write-timeout 5)))
        (note "proc:pid of the child → ~d" child)
        (let ((creds (ios:socket-peer-credentials s)))
          (note "(socket-peer-credentials accepted) → ~a" (creds-string creds))
          (check "the peer pid is the nc child's, not this SBCL's"
                 (and (eql (getf creds :pid) child) (/= child pid)))
          (check "same uid and gid (same user)"
                 (and (eql (getf creds :uid) uid) (eql (getf creds :gid) gid))))
        (write-line-octets "hello nc, from the Lisp listener" s)
        (close (proc:stdin h))
        (close s)
        (let ((code (handler-case (proc:wait h :timeout 5)
                      (error () (proc:kill h :force t) (proc:wait h :timeout 5)))))
          (note "nc exit code ~s, its stdout: ~s" code
                (string-trim '(#\Newline) (with-output-to-string (o)
                                             (loop for line = (read-line (proc:stdout h) nil)
                                                   while line do (write-line line o))))))))

    (section "edge cases")
    (ios:with-listener (tl "127.0.0.1" 0)
      (let* ((c (ios:socket-connect "127.0.0.1" (ios:socket-listener-port tl) :connect-timeout 5))
             (r (timed (ios:socket-peer-credentials c))))
        (if (typep r 'condition)
            (note "on a TCP deadline-stream → ~a" (describe-condition r))
            (note "on a TCP deadline-stream → ~s" r))
        (if (typep r 'ios:io-socket-error)
            (check "TCP: IO-SOCKET-ERROR (io-protocol#35 fixed)" t)
            (progn
              (note "KNOWN BUG io-protocol#35: the docstring promises IO-SOCKET-ERROR for a stream")
              (note "that is not a Unix-domain socket. macOS getpeereid(2) answers 0 with uid 0 / gid 0")
              (note "on TCP (root!), and LOCAL_PEERPID's ENOPROTOOPT just drops :pid.")))
        (close c)
        (let ((r2 (timed (ios:socket-peer-credentials c))))
          (note "on a closed stream → ~a" (describe-condition r2))
          (check "closed stream: an error" (typep r2 'error)))))))

;;; ------------------------------------------------------------------
;;; Demo 3: timeouts and *io-deadline* on a Unix stream

(defun connected-pair (l path &rest client-keys)
  "→ (values client server): a unix-connect and its accepted stream."
  (let* ((task (spawn "connect" (lambda () (apply #'ios:unix-connect path :connect-timeout 5 client-keys))))
         (s (ios:socket-accept l :timeout 5 :read-timeout 10 :write-timeout 10))
         (c (join-within task 5)))
    (values c s)))

(defun demo-3 ()
  (banner "Demo 3: timeouts, extend-deadline and *io-deadline* on a Unix stream")
  (let ((path (tmp-file "timeouts.sock")))
    (ios:with-unix-listener (l path)
      (section "(socket-accept l :timeout 0.3) and nobody connects")
      (multiple-value-bind (r secs) (timed (ios:socket-accept l :timeout 0.3))
        (note "→ ~a after ~d ms" (describe-condition r) (ms secs))
        (check "IO-ACCEPT-TIMEOUT, an IO-TIMEOUT" (typep r 'ios:io-accept-timeout)))

      (section "read-timeout 0.3; the server writes after 0.8 s; handler-bind calls (extend-deadline 0.3 c)")
      (multiple-value-bind (c s) (connected-pair l path :read-timeout 0.3)
        (let ((writer (spawn "late writer" (lambda () (sleep 0.8) (write-byte 42 s) (force-output s))))
              (start (now)) (hits '()))
          (let ((b (handler-bind ((ios:io-read-timeout
                                    (lambda (e)
                                      (push (ms (- (now) start)) hits)
                                      (note "timeout at ~d ms: ~a → (extend-deadline 0.3 c)"
                                            (ms (- (now) start)) e)
                                      (ios:extend-deadline 0.3 e))))
                     (read-byte c))))
            (join-within writer 5)
            (note "read-byte → ~s at ~d ms after ~d extensions" b (ms (- (now) start)) (length hits))
            (check "two extensions, then the octet" (and (eql b 42) (= 2 (length hits))))))

        (section "the same read with no handler")
        (multiple-value-bind (r secs) (timed (read-byte c))
          (note "→ ~a after ~d ms" (describe-condition r) (ms secs))
          (note "io-timeout-operation ~s, io-timeout-seconds ~s"
                (ignore-errors (ios:io-timeout-operation r)) (ignore-errors (ios:io-timeout-seconds r)))
          (check "IO-READ-TIMEOUT after about 0.3 s" (typep r 'ios:io-read-timeout)))
        (close c) (close s))

      (section "with-io-deadline 0.4 around a read whose stream has read-timeout 10")
      (multiple-value-bind (c s) (connected-pair l path :read-timeout 10)
        (ios:with-io-deadline (0.4)
          (note "inside: *io-deadline* → ~s (an absolute tick), io-deadline-remaining → ~,3f s"
                ios:*io-deadline* (ios:io-deadline-remaining)))
        (note "outside: *io-deadline* → ~s" ios:*io-deadline*)
        (multiple-value-bind (r secs) (timed (ios:with-io-deadline (0.4) (read-byte c)))
          (note "→ ~a after ~d ms" (describe-condition r) (ms secs))
          (check "the deadline wins over the longer read-timeout (about 0.4 s)"
                 (and (typep r 'ios:io-timeout) (< 0.35 secs 1.0))))
        (section "handler-bind outside with-io-deadline 0.3 extends it; the server writes at 0.5 s")
        (let ((writer (spawn "late writer" (lambda () (sleep 0.5) (write-byte 7 s) (force-output s))))
              (n 0))
          (multiple-value-bind (r secs)
              (timed (handler-bind ((ios:io-timeout (lambda (e) (incf n) (ios:extend-deadline 0.5 e))))
                       (ios:with-io-deadline (0.3) (read-byte c))))
            (join-within writer 5)
            (note "→ ~s after ~d ms, ~d extension~:p" r (ms secs) n)
            (check "read 7 after one extension" (and (eql r 7) (= n 1)))))
        (close c) (close s))

      (section "write-timeout 0.3; the server never reads")
      (multiple-value-bind (c s) (connected-pair l path :write-timeout 0.3)
        (let ((chunk (octets 1024 1)) (sent 0))
          (multiple-value-bind (r secs)
              (timed (loop repeat 65536 do (write-sequence chunk c) (force-output c) (incf sent 1024)))
            (note "→ ~a after ~d ms; ~d KiB in 1 KiB writes went into the socket buffers first"
                  (describe-condition r) (ms secs) (floor sent 1024))
            (check "IO-WRITE-TIMEOUT once the buffers are full" (typep r 'ios:io-write-timeout))))
        (close c :abort t) (close s :abort t))

      (section "the same, but the server starts reading at 1.0 s; the handler extends the write")
      (multiple-value-bind (c s) (connected-pair l path :write-timeout 0.3)
        (let* ((total (* 4 1024 1024))
               (reader (spawn "slow reader"
                              (lambda ()
                                (sleep 1.0)
                                (let ((buf (octets 65536)) (got 0))
                                  (loop for n = (read-sequence buf s)
                                        do (incf got n)
                                        until (or (zerop n) (>= got total)))
                                  got))))
               (n 0))
          (multiple-value-bind (r secs)
              (timed (handler-bind ((ios:io-write-timeout (lambda (e) (incf n) (ios:extend-deadline 0.5 e))))
                       (write-sequence (octets total 2) c)
                       (force-output c)
                       :written))
            (note "4 MiB write → ~s after ~d ms, ~d extension~:p; the reader got ~s octets"
                  r (ms secs) n (join-within reader 10))
            (check "the write finished after extend-deadline" (and (eq r :written) (plusp n)))))
        (close c) (close s)))

    (section "unix-connect :connect-timeout with a full backlog (backlog 1, nobody accepts)")
    (let ((full (tmp-file "full.sock")))
      (ios:with-unix-listener (l full :backlog 1)
        (let ((held '()))
          (dotimes (i 4)
            (multiple-value-bind (r secs) (timed (ios:unix-connect full :connect-timeout 0.3))
              (note "connect ~d → ~a after ~d ms" (1+ i)
                    (if (typep r 'condition) (describe-condition r) (type-of r)) (ms secs))
              (unless (typep r 'condition) (push r held))))
          (mapc (lambda (c) (close c :abort t)) held)
          (note "macOS refuses a connect at once when the backlog is full (ECONNREFUSED),")
          (note "so :connect-timeout is not reached here; Linux returns EAGAIN, which unix-connect retries"))))))

;;; ------------------------------------------------------------------
;;; Demo 4: stale socket files, live listeners, files that are not sockets

(defun leave-stale-socket (path)
  "What a crashed server leaves: a socket file nobody listens on."
  (let ((server (proc:launch (list "nc" "-lU" path))))
    (unwind-protect (loop repeat 500 until (file-kind path) do (sleep 0.01))
      (proc:kill server :force t)
      (proc:wait server))))

(defun report-error (label thunk)
  "Run THUNK under handler-case, print the condition. → the condition or result."
  (let ((r (handler-case (funcall thunk)
             (ios:io-socket-error (e) e)
             (error (e) e))))
    (if (typep r 'condition)
        (progn
          (note "~a → ~s" label (type-of r))
          (note "    report: ~a" (substitute #\Space #\Newline (princ-to-string r)))
          (when (typep r 'ios:io-socket-error)
            (note "    io-socket-error-code ~s~@[ (~a)~], cause ~a" (ios:io-socket-error-code r)
                  (and (integerp (ios:io-socket-error-code r)) (strerror (ios:io-socket-error-code r)))
                  (let ((cause (ios:io-socket-error-cause r)))
                    (if (typep cause 'condition) (type-of cause) (format nil "~s" cause))))))
        (note "~a → ~a" label r))
    r))

(defun demo-4 ()
  (banner "Demo 4: a stale socket file is replaced; a live listener or another file is refused")
  (let ((path (tmp-file "app.sock")))
    (section "a stale socket file (bound, then closed without unlink, as after a crash)")
    (leave-stale-socket path)
    (show-file "before" path)
    (let ((old (file-inode path)))
      (report-error "unix-connect to it" (lambda () (ios:unix-connect path :connect-timeout 1)))
      (section "(unix-listen path :unlink-stale nil)")
      (let ((r (report-error "unix-listen" (lambda () (ios:unix-listen path :unlink-stale nil)))))
        (check ":unlink-stale nil refuses the stale file" (typep r 'ios:io-socket-error)))
      (section "(unix-listen path), :unlink-stale t is the default")
      (let ((l (ios:unix-listen path :mode #o600)))
        (show-file "after" path)
        (note "inode ~d → ~d" old (file-inode path))
        (check "the stale file was replaced by a new socket file" (/= old (file-inode path)))
        (let ((client (spawn "client" (lambda () (lisp-echo-client path '("after the stale file"))))))
          (accept-and-echo l)
          (note "echo through the new listener → ~s" (join-within client 5)))

        (section "a second unix-listen while this listener is live")
        (let* ((live-inode (file-inode path))
               (r (report-error "unix-listen" (lambda () (ios:unix-listen path)))))
          (check "refused with IO-SOCKET-ERROR (EADDRINUSE, \"a listener answers there\")"
                 (and (typep r 'ios:io-socket-error) (eql 48 (ios:io-socket-error-code r))
                      (search "a listener answers there" (princ-to-string r))))
          (check "the live listener's file is untouched (same inode)" (eql live-inode (file-inode path))))
        (let ((probe (ignore-errors (ios:socket-accept l :timeout 1 :read-timeout 1))))
          (note "the live listener saw the liveness probe: socket-accept → ~a, read-byte → ~s"
                (and probe (type-of probe)) (and probe (read-byte probe nil :eof)))
          (when probe (close probe)))
        (let ((client (spawn "client" (lambda () (lisp-echo-client path '("still serving"))))))
          (accept-and-echo l)
          (check "and it still serves" (equal (join-within client 5) (list (echo-reply "still serving")))))
        (ios:close-listener l))))

  (section "a regular file in the way")
  (let ((path (tmp-file "notes.txt")))
    (with-open-file (o path :direction :output) (write-line "keep me" o))
    (let ((r (report-error "unix-listen" (lambda () (ios:unix-listen path)))))
      (check "refused, IO-SOCKET-ERROR" (typep r 'ios:io-socket-error)))
    (show-file "after" path)
    (check "the file is still there with its content"
           (equal "keep me" (with-open-file (i path) (read-line i nil)))))

  (section "a directory in the way")
  (let ((path (tmp-file "subdir")))
    (ensure-directories-exist (concatenate 'string path "/"))
    (report-error "unix-listen" (lambda () (ios:unix-listen path)))
    (check "the directory is still there" (eq :directory (file-kind path))))

  (section "names that cannot work")
  (let ((long (concatenate 'string *tmp* (make-string 100 :initial-element #\x) ".sock")))
    (let ((r (report-error (format nil "unix-listen, a ~d-octet path" (length long))
                           (lambda () (ios:unix-listen long)))))
      (check "path too long: IO-SOCKET-ERROR before any system call" (typep r 'ios:io-socket-error)))
    (report-error "unix-connect, the same path" (lambda () (ios:unix-connect long))))
  (let ((r (report-error "unix-connect, nothing at the path"
                         (lambda () (ios:unix-connect (tmp-file "missing.sock") :connect-timeout 1)))))
    (check "missing path: IO-SOCKET-ERROR ENOENT" (and (typep r 'ios:io-socket-error)
                                                        (eql 2 (ios:io-socket-error-code r)))))
  (report-error "unix-listen in a directory that does not exist"
                (lambda () (ios:unix-listen (tmp-file "no/such/dir.sock"))))
  (let ((r (report-error "unix-listen \"name\" :abstract t (Linux only)"
                         (lambda () (ios:unix-listen "io-socket-demo" :abstract t)))))
    (when (typep r 'ios:socket-listener) (ios:close-listener r))))

;;; ------------------------------------------------------------------
;;; Demo 5: close-listener

(defun demo-5 ()
  (banner "Demo 5: close-listener removes the file and wakes a blocked acceptor")
  (let ((path (tmp-file "close.sock")))
    (let ((l (ios:unix-listen path)))
      (show-file "listening" path)
      (let ((acceptor (spawn "acceptor" (lambda () (list :returned (ios:socket-accept l))))))
        (sleep 0.3)
        (multiple-value-bind (r secs) (timed (ios:close-listener l))
          (note "close-listener from another thread → ~s in ~d ms" r (ms secs)))
        (let ((start (now)) (a (join-within acceptor 3)))
          (note "the acceptor blocked with no timeout returned ~s, ~d ms after" a (ms (- (now) start)))
          (check "the blocked acceptor woke with NIL" (equal a '(:returned nil)))))
      (show-file "after close-listener" path)
      (check "the socket file is gone" (null (file-kind path)))
      (note "open-listener-p → ~s; socket-accept → ~s; close-listener again → ~s"
            (ios:open-listener-p l) (ios:socket-accept l :timeout 0.1) (ios:close-listener l))
      (report-error "unix-connect after the close" (lambda () (ios:unix-connect path :connect-timeout 1))))

    (section "someone else's file at the path: close-listener leaves it")
    (let ((a (ios:unix-listen path)))
      (delete-file path)                ; an admin removes A's file
      (let ((b (ios:unix-listen path)))         ; and B takes the path
        (note "listener A's file was unlinked, listener B made a new one (inode ~d)" (file-inode path))
        (ios:close-listener a)
        (show-file "after (close-listener A)" path)
        (check "B's file is still there (close-listener checks the inode it made)" (eq :socket (file-kind path)))
        (let ((client (spawn "client" (lambda () (lisp-echo-client path '("to B"))))))
          (accept-and-echo b)
          (check "B still serves" (equal (join-within client 5) (list (echo-reply "to B")))))
        (ios:close-listener b)
        (check "close-listener B removed its own file" (null (file-kind path)))))))

;;; ------------------------------------------------------------------
;;; Demo 7: many concurrent clients

(defun demo-7 (&key (clients 64) (lines 25))
  (banner (format nil "Demo 7: ~d concurrent clients × ~d lines on one Unix listener" clients lines))
  (let ((path (tmp-file "busy.sock")) (handlers '()) (served 0) (lock (bt2:make-lock)))
    (ios:with-unix-listener (l path :mode #o600 :backlog 128)
      (let* ((start (now))
             (acceptor (spawn "acceptor"
                              (lambda ()
                                (loop repeat clients
                                      for s = (ios:socket-accept l :timeout 10 :read-timeout 10 :write-timeout 10)
                                      do (let ((s s))
                                           (push (spawn "handler"
                                                        (lambda ()
                                                          (let ((n (length (unwind-protect (echo-session s) (close s)))))
                                                            (bt2:with-lock-held (lock) (incf served n))
                                                            n)))
                                                 handlers))))))
             (tasks (loop for i below clients
                          collect (let ((i i))
                                    (spawn "client"
                                           (lambda ()
                                             (let ((mine (loop for j below lines collect (format nil "client ~d line ~d" i j))))
                                               (equal (lisp-echo-client path mine) (mapcar #'echo-reply mine))))))))
             (results (mapcar (lambda (task) (join-within task 30)) tasks)))
        (join-within acceptor 10)
        (mapc (lambda (h) (join-within h 10)) handlers)
        (let ((secs (- (now) start)))
          (note "~d clients, ~d handler threads, ~d lines served in ~d ms (~d round trips/s)"
                clients (length handlers) served (ms secs) (round (/ served secs)))
          (note "client results: ~d ok, ~d wrong, ~d errors"
                (count t results) (count nil results) (count-if (lambda (r) (typep r 'condition)) results))
          (let ((err (find-if (lambda (r) (typep r 'condition)) results)))
            (when err (note "first error: ~a" (describe-condition err))))
          (check (format nil "every client got its ~d echoes" lines) (every #'eq results (make-list clients :initial-element t)))
          (check "the server counted every line" (= served (* clients lines))))))))
