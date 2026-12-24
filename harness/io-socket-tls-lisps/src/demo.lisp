(in-package #:harness-demos-io-socket-tls-lisps)

;;; io-socket 0.13.0 (io-protocol#72): TLS-STREAM and TLS-ACCEPT on every Lisp.
;;; The same code runs where a socket has an OS descriptor (SBCL) and where it
;;; has none (Miser, CCL, ECL; Windows named pipes).

(defun transport-name (raw)
  "How the TLS-STREAM over RAW moves its ciphertext."
  (if (ios:deadline-stream-fd raw) "descriptor" "memory BIOs"))

(defun client-tls (raw)
  "The client handshake on RAW, verifying the server against the demo
certificate and the name localhost. → a TLS-STREAM that owns RAW. cl+ssl gets
RAW's descriptor where there is one, else RAW itself (its Lisp BIO, inside
WITH-TLS-IO); WRAP-TLS takes either."
  (let ((fd (ios:deadline-stream-fd raw))
        (ok nil))
    (unwind-protect
         (prog1 (cl+ssl:with-global-context
                    ((cl+ssl:make-context :verify-location *certificate*
                                          :verify-mode cl+ssl:+ssl-verify-peer+)
                     :auto-free-p t)
                  (ios:wrap-tls
                   (ios:with-io-deadline (10)
                     (if fd
                         (cl+ssl:make-ssl-client-stream fd :hostname "localhost"
                                                           :verify :required)
                         (ios:with-tls-io
                           (cl+ssl:make-ssl-client-stream raw :unwrap-stream-p nil
                                                              :hostname "localhost"
                                                              :verify :required))))
                   raw))
           (setf ok t))
      (unless ok (close raw :abort t)))))

(defun connect-tls (port &rest keys)
  (client-tls (apply #'ios:socket-connect "127.0.0.1" port
                     (append keys '(:connect-timeout 5 :read-timeout 5 :write-timeout 5)))))

(defun accept-tls (listener &rest keys)
  "TLS-ACCEPT with the demo certificate: the server side needs no per-Lisp code."
  (apply #'ios:tls-accept listener
         (append keys (list :certificate *certificate* :key *key*
                            :timeout 5 :handshake-timeout 5
                            :read-timeout 5 :write-timeout 5))))

(defun echo-lines (tls)
  "Answer each line with echo: <line> until end of file. → the line count."
  (loop for line = (receive-line tls)
        while line
        do (send-line (format nil "echo: ~a" line) tls)
        count t))

;;; ------------------------------------------------------------------------

(defun demo-1 ()
  (section "1. tls-accept and a verifying client")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((server (spawn "demo-1 server"
                          (lambda ()
                            (let ((tls (accept-tls l)))
                              (unwind-protect
                                   (list (transport-name (ios:tls-stream-raw tls))
                                         (echo-lines tls)
                                         (ios:tls-stream-ragged-eof-p tls))
                                (close tls))))))
           (tls (connect-tls (ios:socket-listener-port l)))
           (transport (transport-name (ios:tls-stream-raw tls))))
      (unwind-protect
           (let ((info (ios:tls-stream-info tls)))
             (note "transport on this Lisp: ~a" transport)
             (note "negotiated: ~a, ~a" (getf info :version) (getf info :cipher))
             (check "the client verified the certificate and holds a tls-stream"
                    (typep tls 'ios:tls-stream))
             (dolist (line '("one" "two" "three"))
               (send-line line tls)
               (let ((reply (receive-line tls)))
                 (check (format nil "~s -> ~s" line reply)
                        (equal reply (format nil "echo: ~a" line)))))
             (ios:tls-close-notify tls)
             (let ((result (join-within server 5)))
               (check "the server echoed 3 lines and read a clean end of file"
                      (equal result (list transport 3 nil)))))
        (close tls :abort t)))))

;;; ------------------------------------------------------------------------

(defun demo-2 ()
  (section "2. One TLS connection, a reader thread and a writer thread")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((chunk 16384)
           (chunks 128)
           (total (* chunk chunks))
           (server (spawn "demo-2 server"
                          ;; echoes every chunk until end of file
                          (lambda ()
                            (let ((tls (accept-tls l))
                                  (buf (octets chunk)))
                              (unwind-protect
                                   (loop for n = (read-sequence buf tls)
                                         do (write-sequence buf tls :end n)
                                         sum n
                                         while (= n chunk))
                                (close tls))))))
           (tls (connect-tls (ios:socket-listener-port l)))
           (got 0)
           (sum 0)
           (reader (spawn "demo-2 reader"
                          (lambda ()
                            (let ((buf (octets 4096)))
                              (loop
                                (let ((n (read-sequence buf tls)))
                                  (incf got n)
                                  (dotimes (i n) (incf sum (aref buf i)))
                                  (when (< n (length buf))
                                    (return (ios:tls-stream-ragged-eof-p tls)))))))))
           (got-while-writing 0)
           (writer (spawn "demo-2 writer"
                          (lambda ()
                            (let ((buf (octets chunk 3)))
                              (dotimes (i chunks)
                                (write-sequence buf tls))
                              (setf got-while-writing got)
                              ;; a half close: our output ends, the echo still arrives
                              (ios:tls-close-notify tls)
                              :done)))))
      (unwind-protect
           (progn
             (check (format nil "the writer sent ~d octets and close_notify" total)
                    (eq :done (join-within writer 30)))
             (check "the reader read to a clean end of file"
                    (eq nil (join-within reader 30)))
             (check (format nil "the reader got all ~d octets back, unchanged" total)
                    (and (= got total) (= sum (* 3 total))))
             (note "the reader already had ~:[nothing~;part of the echo~] when the writer finished"
                   (plusp got-while-writing))
             (check "the server saw the same count" (eql total (join-within server 5)))
             (let ((r (handler-case (progn (write-byte 1 tls) (force-output tls) :written)
                        (error (e) e))))
               (check (format nil "a write after close_notify: ~a" (condition-name r))
                      (and (typep r 'ios:tls-error) (typep r 'ios:io-socket-error)))))
        (close tls :abort t)))))

;;; ------------------------------------------------------------------------

(defun demo-3 ()
  (section "3. A peer that ends without close_notify: tls-ragged-eof-error, CONTINUE")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((port (ios:socket-listener-port l))
           (release (bt2:make-semaphore))
           (client (spawn "demo-3 client"
                          (lambda ()
                            (let* ((raw (ios:socket-connect "127.0.0.1" port
                                                            :connect-timeout 5
                                                            :read-timeout 5
                                                            :write-timeout 5))
                                   (tls (client-tls raw)))
                              (send-line "cut short" tls)
                              ;; a TCP FIN and no close_notify, as Python's
                              ;; ssl socket close() does
                              (usocket:socket-shutdown (ios:deadline-stream-socket raw)
                                                       :output)
                              (bt2:wait-on-semaphore release :timeout 10)
                              (close tls :abort t)
                              :done))))
           (tls (accept-tls l :strict-eof t)))
      (unwind-protect
           (let ((seen nil))
             (check "the line before the cut arrives"
                    (equal "cut short" (receive-line tls)))
             (let ((end (handler-bind ((ios:tls-ragged-eof-error
                                         (lambda (c)
                                           (setf seen c)
                                           (continue c))))
                          (read-byte tls nil :eof))))
               (check (format nil ":strict-eof t: read-byte signals ~a" (condition-name seen))
                      (typep seen 'ios:tls-ragged-eof-error))
               (check "it is a tls-io-error and an io-socket-error"
                      (and (typep seen 'ios:tls-io-error) (typep seen 'ios:io-socket-error)))
               (check "the handler invoked CONTINUE: the read returns end of file"
                      (eq end :eof))
               (check "so does the next read, with no second signal"
                      (eq :eof (read-byte tls nil :eof)))
               (check "tls-stream-ragged-eof-p" (ios:tls-stream-ragged-eof-p tls))))
        (bt2:signal-semaphore release)
        (close tls :abort t))
      (check "the client finished" (eq :done (join-within client 5))))))

;;; ------------------------------------------------------------------------

(defun demo-4 ()
  (section "4. A silent peer: io-read-timeout, extend-deadline, and the stream lives on")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((release (bt2:make-semaphore))
           (server (spawn "demo-4 server"
                          (lambda ()
                            (let ((tls (accept-tls l)))
                              (unwind-protect
                                   (progn
                                     (bt2:wait-on-semaphore release :timeout 20)
                                     (send-line "late, but here" tls)
                                     (receive-line tls))
                                (close tls))))))
           (tls (connect-tls (ios:socket-listener-port l) :read-timeout 0.5)))
      (unwind-protect
           (let* ((extended 0)
                  (start (now))
                  (r (handler-case
                         (handler-bind ((ios:io-read-timeout
                                          (lambda (c)
                                            (when (< extended 2)
                                              (incf extended)
                                              (ios:extend-deadline 0.5 c)))))
                           (read-byte tls))
                       (ios:io-timeout (c) c)))
                  (seconds (float (- (now) start))))
             (check (format nil "read-byte with :read-timeout 0.5: ~a" (condition-name r))
                    (typep r 'ios:io-read-timeout))
             (check "the condition names the tls-stream"
                    (and (typep r 'stream-error) (eq tls (stream-error-stream r))))
             (check (format nil "extend-deadline 0.5, twice: it took ~,1f s" seconds)
                    (and (= extended 2) (<= 1.4 seconds 4)))
             (bt2:signal-semaphore release)
             (let ((line (receive-line tls)))
               (check (format nil "after the timeout the same stream reads ~s" line)
                      (equal line "late, but here")))
             (ios:tls-close-notify tls)
             (check "the server read end of file" (null (join-within server 5))))
        (bt2:signal-semaphore release)
        (close tls :abort t)))))

;;; ------------------------------------------------------------------------

(defun demo-5 ()
  (section "5. TLS over a Windows named pipe (no descriptor on any Lisp)")
  #-(and sbcl win32)
  (note "skipped: named pipes are SBCL on Windows only")
  #+(and sbcl win32)
  (let* ((name (format nil "io-socket-tls-demo-~36r" (random (expt 36 8) (make-random-state t))))
         (l (ios:pipe-listen name)))
    (unwind-protect
         (let* ((server (spawn "demo-5 server"
                               (lambda ()
                                 (let ((tls (accept-tls l)))
                                   (unwind-protect
                                        (list (transport-name (ios:tls-stream-raw tls))
                                              (echo-lines tls)
                                              (ios:tls-stream-ragged-eof-p tls))
                                     (close tls))))))
                (tls (client-tls (ios:pipe-connect name :connect-timeout 5
                                                        :read-timeout 5 :write-timeout 5))))
           (unwind-protect
                (progn
                  (check "a pipe has no descriptor"
                         (null (ios:deadline-stream-fd (ios:tls-stream-raw tls))))
                  (send-line "through the pipe" tls)
                  (let ((reply (receive-line tls)))
                    (check (format nil "\"through the pipe\" -> ~s" reply)
                           (equal reply "echo: through the pipe")))
                  (ios:tls-close-notify tls)
                  (check "the server used memory BIOs and read a clean end of file"
                         (equal (join-within server 5) '("memory BIOs" 1 nil))))
             (close tls :abort t)))
      (ios:close-listener l))))

;;; ------------------------------------------------------------------------

(defun version-of (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demos ()
  (let ((*checks* 0) (*failures* '()))
    (format t "~&io-socket ~a, cl-stack-ssl ~a, ~a ~a on ~a~%"
            (version-of "io-socket") (version-of "cl-stack-ssl")
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (call-with-certificate
     (lambda ()
       (dolist (demo '(demo-1 demo-2 demo-3 demo-4 demo-5))
         (handler-case (funcall demo)
           (error (e)
             (check (format nil "~a ran to the end" demo) nil)
             (note "!! ~a stopped: ~a: ~a" demo (condition-name e) e))))))
    (format t "~&~%~72,,,'=a~%~d checks, ~d failed~{~%  FAILED: ~a~}~%"
            "" *checks* (length *failures*) (reverse *failures*))
    (finish-output)
    (null *failures*)))
