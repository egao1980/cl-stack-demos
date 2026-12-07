(in-package #:harness-demos-unix-sockets)

;;; Demo 8: Python's stdlib (socket.AF_UNIX, multiprocessing.connection, ssl)
;;; on the other end; python/peer.py under `uv run --no-project --python 3.15`.

(defun peer-command (&rest args)
  (list* "uv" "run" "--no-project" "--python" "3.15" "python"
         (namestring (asdf:system-relative-pathname "harness-demos-unix-sockets" "python/peer.py"))
         args))

(defun spawn-python (name &rest args)
  "Run peer.py ARGS in a thread. → a task whose result is (code stdout stderr)."
  (spawn name (lambda () (multiple-value-list (run-command (apply #'peer-command args) :timeout 120)))))

(defun python-lines (result)
  "Print and return the stdout lines of a SPAWN-PYTHON result."
  (if (and (consp result) (eql 0 (first result)))
      (let ((lines (uiop:split-string (string-right-trim '(#\Newline) (second result))
                                      :separator '(#\Newline))))
        (dolist (line lines) (note "| ~a" line))
        lines)
      (progn (note "python failed: ~a" (if (typep result 'condition) (describe-condition result) result))
             nil)))

(defun launch-python (&rest args)
  "Start a peer.py server. → (values handle first-stdout-line)."
  (let* ((h (proc:launch (apply #'peer-command args) :error-output :output))
         (first-line (join-within (spawn "python stdout" (lambda () (read-line (proc:stdout h) nil))) 120)))
    (values h first-line)))

(defun finish-python (h)
  "Wait for H (10 s, then kill), print the rest of its stdout. → the lines."
  (unless (handler-case (proc:wait h :timeout 10) (error () nil))
    (proc:kill h :force t)
    (proc:wait h :timeout 5))
  (let ((lines (loop for line = (read-line (proc:stdout h) nil) while line collect line)))
    (dolist (line lines) (note "| ~a" line))
    lines))

(defun first-integer-after (marker line)
  (let ((at (search marker line)))
    (and at (parse-integer line :start (+ at (length marker)) :junk-allowed t))))

;;; multiprocessing.connection framing: a 4-octet big-endian length, then the octets.

(defun write-frame (s v)
  (let ((n (length v)))
    (loop for shift from 24 downto 0 by 8 do (write-byte (ldb (byte 8 shift) n) s))
    (write-sequence v s)
    (force-output s)))

(defun read-frame (s)
  (let ((n 0))
    (dotimes (i 4)
      (let ((b (read-byte s nil)))
        (unless b (return-from read-frame nil))
        (setf n (+ (* n 256) b))))
    (let ((v (octets n)))
      (read-sequence v s)
      v)))

(defun wait-for-file (path seconds)
  (loop with end = (+ (now) seconds)
        until (or (file-kind path) (> (now) end))
        do (sleep 0.05))
  (file-kind path))

(defun demo-8 ()
  (banner "Demo 8: Python socket.AF_UNIX, multiprocessing.connection and ssl as the peer")
  (multiple-value-bind (code out)
      (run-command '("uv" "run" "--no-project" "--python" "3.15" "python" "-c"
                     "import sys, ssl; print(sys.version.split()[0], ssl.OPENSSL_VERSION)"))
    (note "uv run --no-project --python 3.15 python → ~d ~a" code (string-trim '(#\Newline) out)))

  (section "Python socket.AF_UNIX client → Lisp with-unix-listener (echo, peer credentials)")
  (let ((path (tmp-file "py-client.sock")))
    (ios:with-unix-listener (l path :mode #o600)
      (let* ((py (spawn-python "python client" "client" path))
             (s (ios:socket-accept l :timeout 120 :read-timeout 10 :write-timeout 10))
             (creds (ios:socket-peer-credentials s)))
        (note "Lisp: (socket-peer-credentials accepted) → ~a" (creds-string creds))
        (multiple-value-bind (served err) (unwind-protect (echo-session s) (close s))
          (note "Lisp served ~s~@[, then ~a~]" served (and err (describe-condition err))))
        (let* ((lines (python-lines (join-within py 120)))
               (py-pid (first-integer-after "python pid " (first lines)))
               (seen (first-integer-after "listener: " (first lines))))
          (check "the peer pid Lisp read is the Python process's own os.getpid()"
                 (and py-pid (eql py-pid (getf creds :pid))))
          (check "Python's LOCAL_PEERPID of the Lisp listener is this SBCL" (eql seen (my-pid)))
          (check "Python got \"echo: <line>\" for its 3 lines (UTF-8 included)"
                 (and (= 4 (length lines))
                      (search "got 'echo: три'" (fourth lines))))))))

  (section "Lisp unix-connect → Python multiprocessing.connection.Listener(family='AF_UNIX')")
  (let ((path (tmp-file "py-mpc.sock")))
    (multiple-value-bind (h first) (launch-python "mpc-server" path)
      (note "| ~a" first)
      (if (not (wait-for-file path 10))
          (progn (check "the Python listener came up" nil) (finish-python h))
          (let* ((c (ios:unix-connect path :connect-timeout 5 :read-timeout 10 :write-timeout 10))
                 (creds (ios:socket-peer-credentials c))
                 (replies '()))
            (note "Lisp: (socket-peer-credentials client) → ~a" (creds-string creds))
            (unwind-protect
                 (dolist (msg '("hello lisp" "unix-domain frames" "ещё раз"))
                   (write-frame c (utf8 msg))
                   (let ((reply (text (read-frame c))))
                     (push reply replies)
                     (note "Lisp write-frame ~s → read-frame ~s" msg reply)))
              (close c))
            (let ((lines (finish-python h)))
              (note "Python's bytes.upper() is ASCII-only, so \"ещё раз\" comes back as sent")
              (check "Python upper-cased each length-prefixed frame (bytes.upper: ASCII only)"
                     (equal (reverse replies) '("HELLO LISP" "UNIX-DOMAIN FRAMES" "ещё раз")))
              (check "the peer pid Lisp read is the Python listener's os.getpid()"
                     (eql (getf creds :pid) (first-integer-after "listening pid " first)))
              (check "Python saw this SBCL's pid as the client"
                     (some (lambda (line) (eql (my-pid) (first-integer-after "of the client: " line))) lines)))))))

  (section "Python multiprocessing.connection.Client → Lisp with-unix-listener (frames, one of 70000 octets)")
  (let ((path (tmp-file "lisp-mpc.sock")))
    (ios:with-unix-listener (l path :mode #o600)
      (let* ((py (spawn-python "python mpc client" "mpc-client" path))
             (s (ios:socket-accept l :timeout 120 :read-timeout 10 :write-timeout 10))
             (sizes '()))
        (unwind-protect
             (loop for frame = (read-frame s)
                   while frame
                   do (push (length frame) sizes)
                      (write-frame s (utf8 (string-upcase (text frame)))))
          (close s))
        (note "Lisp read frames of ~{~d~^, ~} octets and sent each back through string-upcase (Unicode)"
              (reverse sizes))
        (let ((lines (python-lines (join-within py 120))))
          (check "Python got all 3 replies, the 70000-octet one whole"
                 (and (= 4 (length lines)) (search "<70000 octets, all b'X'>" (fourth lines))
                      (search "ТРИ (THREE)" (third lines))))))))

  (section "Python ssl client over AF_UNIX → Lisp tls-accept")
  (let ((path (tmp-file "py-tls.sock")))
    (ios:with-unix-listener (l path :mode #o600)
      (let* ((py (spawn-python "python tls client" "tls-client" path *cert*))
             (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 120 :handshake-timeout 10
                                  :read-timeout 10 :write-timeout 10))
             (info (ios:tls-stream-info s)))
        (note "Lisp (tls-stream-info s) → ~s" info)
        (multiple-value-bind (served err) (unwind-protect (echo-session s) (close s))
          (note "Lisp served ~s, then ~:[end of file~;~:*~a~]; tls-stream-ragged-eof-p ~s"
                served (and err (describe-condition err)) (ios:tls-stream-ragged-eof-p s)))
        (let ((lines (python-lines (join-within py 120))))
          (check "Python verified the certificate over AF_UNIX and both sides agree on version, cipher, group"
                 (and lines (search (format nil "~a ~a group ~a" (getf info :version) (getf info :cipher)
                                            (getf info :group))
                                    (second lines))))
          (check "Python got the echo" (and lines (search "echo: hello over ssl over AF_UNIX" (third lines))))))))

  (section "Lisp TLS client over unix-connect → Python ssl server on AF_UNIX")
  (let ((path (tmp-file "py-tls-server.sock")))
    (multiple-value-bind (h first) (launch-python "tls-server" path *cert* *key*)
      (note "| ~a" first)
      (if (not (wait-for-file path 10))
          (progn (check "the Python TLS server came up" nil) (finish-python h))
          (let* ((tls (tls-unix-client path))
                 (info (ios:tls-stream-info tls))
                 (reply (unwind-protect
                             (progn (write-line-octets "hello from the Lisp client" tls)
                                    (read-line-octets tls))
                          (close tls))))
            (note "Lisp client (tls-stream-info tls) → ~s" info)
            (note "Lisp client got ~s" reply)
            (let ((lines (finish-python h)))
              (check "both sides report the same version, cipher and group"
                     (and lines (search (format nil "~a ~a group ~a" (getf info :version) (getf info :cipher)
                                                (getf info :group))
                                        (first lines))))
              (check "the Python server echoed" (equal reply "python echo: hello from the Lisp client"))))))))
