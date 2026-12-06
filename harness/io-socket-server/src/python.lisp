(in-package #:harness-demos-io-socket-server)

;;; Demo 10: Python's stdlib socket / ssl talk to the Lisp side
;;; (python/peer.py, run with `uv run --no-project python`).

(defun peer-script ()
  (namestring (asdf:system-relative-pathname "harness-demos-io-socket-server" "python/peer.py")))

(defun spawn-python (name &rest args)
  "Run peer.py with ARGS in a thread. → a task whose result is (code stdout stderr)."
  (spawn name
         (lambda ()
           (multiple-value-list
            (proc:run (list* "uv" "run" "--no-project" "python" (peer-script) args)
                      :output :string :error-output :string :timeout 60)))))

(defun show-python (result)
  "Print the Python side's stdout. → the stdout lines."
  (if (and (consp result) (eql 0 (first result)))
      (let ((lines (uiop:split-string (string-right-trim '(#\Newline) (second result))
                                      :separator '(#\Newline))))
        (dolist (line lines) (note "| ~a" line))
        lines)
      (progn (note "python failed: ~s" result) nil)))

(defun demo-10 ()
  (banner "Demo 10: a Python socket / ssl peer talks to the Lisp side")
  (multiple-value-bind (code out) (proc:run '("uv" "run" "--no-project" "python" "--version")
                                            :output :string :timeout 60)
    (note "uv run --no-project python --version → ~d ~a" code (string-trim '(#\Newline) out)))

  (dolist (host '("127.0.0.1" "::1"))
    (section (format nil "Python TCP client → Lisp echo listener on ~a" host))
    (let ((ready (if (find #\: host) (ipv6-loopback-p) t)))
      (if (not (eq ready t))
          (note "SKIPPED: ~a" ready)
          (ios:with-listener (l host 0)
            (let* ((py (spawn-python "python tcp" "tcp-client"
                                     (princ-to-string (ios:socket-listener-port l)) host))
                   (s (ios:socket-accept l :timeout 30 :read-timeout 10 :write-timeout 10))
                   (lisp-lines (unwind-protect (echo-session s) (close s)))
                   (py-lines (show-python (join-within py 60))))
              (note "Lisp served ~s" lisp-lines)
              (check "Python got \"echo: <line>\" for each of its 3 lines (UTF-8 included)"
                     (and (= 3 (length py-lines))
                          (every (lambda (line pl) (search (prin1-to-string (echo-reply line)) 
                                                           (substitute #\" #\' pl)))
                                 lisp-lines py-lines))))))))

  (section "Python ssl client (cafile = the demo certificate, check_hostname) → tls-accept")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((py (spawn-python "python tls" "tls-client"
                             (princ-to-string (ios:socket-listener-port l)) *cert*))
           (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 30 :handshake-timeout 10
                                :read-timeout 10 :write-timeout 10))
           (py-lines nil))
      (multiple-value-bind (lisp-lines err) (unwind-protect (echo-session s) (close s))
        (setf py-lines (show-python (join-within py 60)))
        (note "Lisp served ~s" lisp-lines)
        ;; Python closes without close_notify (a "ragged" EOF; Python's own
        ;; reads report those as b'' by default, suppress_ragged_eofs=True)
        (note "then ~a; tls-stream-ragged-eof-p → ~s"
              (if err (ssl-summary err) "end of file") (ios:tls-stream-ragged-eof-p s))
        (check "Python's close without close_notify reads as end of file (io-protocol#27 fixed)"
               (and (null err) (ios:tls-stream-ragged-eof-p s))))
      (check "Python verified the certificate and got the echo"
             (and (search "verified peer CN=localhost" (first py-lines))
                  (search "echo: hello over tls from python" (third py-lines))))))

  (section "Python UDP peer ↔ Lisp UDP socket")
  (ios:with-udp-socket (u :host "127.0.0.1" :read-timeout 30)
    (let* ((py (spawn-python "python udp" "udp-peer" (princ-to-string (ios:udp-socket-local-port u))))
           (buf (octets 64)))
      (multiple-value-bind (count host port size) (ios:udp-receive u buf)
        (show-receive "lisp: udp-receive" count host port size buf)
        (ios:udp-send u (utf8 "ping from lisp") :host (address-string host) :port port)
        (multiple-value-bind (count2 host2 port2 size2) (ios:udp-receive u buf)
          (show-receive "lisp: udp-receive" count2 host2 port2 size2 buf)
          (check "Python echoed the Lisp datagram" (equal "echo: ping from lisp" (text buf :end count2))))
        (let ((big (make-array 100 :element-type '(unsigned-byte 8))))
          (dotimes (i 100) (setf (aref big i) i))
          (ios:udp-send u big :host (address-string host) :port port))
        (let ((small (octets 16)))
          (multiple-value-bind (count3 host3 port3 size3) (ios:udp-receive u small)
            (declare (ignore host3))
            (note "lisp: udp-receive of Python's 100-octet datagram into 16 octets → count ~d, size ~d, from port ~d"
                  count3 size3 port3)
            (note "      octets ~s" (coerce small 'list))
            (let ((py-lines (show-python (join-within py 60))))
              (check "both sides see the cut: Lisp size 100 > count 16, Python MSG_TRUNC=True"
                     (and (= count3 16) (= size3 100)
                          (some (lambda (l) (search "16 octets, MSG_TRUNC=True" l)) py-lines))))))))))
