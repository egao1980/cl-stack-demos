(in-package #:harness-demos-io-socket-lisps)

;;; The per-Lisp tour. The same code runs on SBCL, CCL, ECL and ABCL; each
;;; section records what it saw in *SUMMARY* for the driver's table.

(defvar *summary* '())
(defvar *markers* t "Print the @@BEGIN / @@SUMMARY lines a driver reads.")

(defun record (key value)
  (setf (getf *summary* key) value)
  value)

(defmacro with-udp ((var &rest keys) &body body)
  `(let ((,var (ios:udp-open ,@keys)))
     (unwind-protect (progn ,@body)
       (ios:udp-close ,var))))

(defun outcome (c)
  "How a section ended, for the table: :UNIMPLEMENTED, :SOCKET-ERROR or :ERROR."
  (typecase c
    (io:io-unimplemented :unimplemented)
    (ios:io-socket-error (if (typep (ios:io-socket-error-cause c) 'io:io-unimplemented)
                             :unimplemented-inside-socket-error
                             :socket-error))
    (t :error)))

(defun report-condition (label c)
  "Print C's type, its place in the io-protocol taxonomy and its report."
  (note "~a → ~s" label (type-of c))
  (note "   io-unimplemented ~:[no~;YES~], io-socket-error ~:[no~;YES~], io-error ~:[no~;yes~]"
        (typep c 'io:io-unimplemented) (typep c 'ios:io-socket-error) (typep c 'io:io-error))
  (note "   report: ~a" (one-line (princ-to-string c)))
  (when (and (typep c 'ios:io-socket-error) (ios:io-socket-error-cause c))
    (note "   io-socket-error-cause: ~a" (describe-condition (ios:io-socket-error-cause c)))))

(defun start-udp-echo (host)
  "A UDP socket on HOST:0 and a thread that answers each datagram with
\"echo: <datagram>\" until the socket is closed. → (values socket task)."
  (let* ((u (ios:udp-open :host host))
         (task (spawn "udp echo"
                      (lambda ()
                        (let ((buf (octets 2048)) (n 0))
                          (loop
                            (multiple-value-bind (count from port) (ios:udp-receive u buf)
                              (unless count (return n))
                              (incf n)
                              (ios:udp-send u (utf8 (format nil "echo: ~a" (text buf :end count)))
                                            :host from :port port))))))))
    (values u task)))

;;; 1. UDP echo

(defun demo-udp ()
  (section "~a 1. UDP echo on 127.0.0.1: unconnected, connected, truncation, read timeout" (lisp-name))
  (multiple-value-bind (server task) (start-udp-echo "127.0.0.1")
    (let ((port (ios:udp-socket-local-port server))
          (buf (octets 2048)))
      (note "echo server: udp-open :host \"127.0.0.1\" → port ~d, local host ~a"
            port (address-string (ios:udp-socket-local-host server)))
      ;; unconnected: every send names the peer
      (with-udp (c :host "127.0.0.1" :read-timeout 5)
        (let ((sent (ios:udp-send c (utf8 "unconnected hello") :host "127.0.0.1" :port port)))
          (multiple-value-bind (count from from-port size) (ios:udp-receive c buf)
            (note "unconnected: udp-send :host :port → ~d octets; udp-receive → count ~d, from ~a:~d, size ~d: ~s"
                  sent count (address-string from) from-port size (text buf :end count))
            (check "unconnected round trip" (and (eql count 23) (eql from-port port)
                                                 (string= "echo: unconnected hello" (text buf :end count))))
            (record :udp (and (eql count 23) t))))
        ;; truncation: the datagram's full size comes back as the 4th value
        (ios:udp-send c (octets 300 7) :host "127.0.0.1" :port port)
        (let ((small (octets 100)))
          (multiple-value-bind (count from from-port size) (ios:udp-receive c small)
            (declare (ignore from from-port))
            (note "a 306-octet echo into a 100-octet buffer → count ~d, size ~d" count size)
            (check "truncated datagram: count 100, size 306" (and (eql count 100) (eql size 306))))))
      ;; connected: sends need no address; only the peer's datagrams arrive
      (with-udp (c :host "127.0.0.1" :connect-host "127.0.0.1" :connect-port port :read-timeout 5)
        (with-udp (stranger :host "127.0.0.1")
          (ios:udp-send stranger (utf8 "from a stranger") :host "127.0.0.1"
                                                          :port (ios:udp-socket-local-port c))
          (let ((sent (ios:udp-send c (utf8 "connected hello"))))
            (multiple-value-bind (count from from-port) (ios:udp-receive c buf)
              (note "connected (udp-open :connect-host :connect-port): connected-p ~s, udp-send with no address → ~d"
                    (ios:udp-socket-connected-p c) sent)
              (note "udp-receive → ~s from ~a:~d (a stranger's datagram sent first was not delivered)"
                    (text buf :end count) (address-string from) from-port)
              (check "connected round trip, stranger filtered"
                     (string= "echo: connected hello" (text buf :end count)))
              (record :udp-connected (string= "echo: connected hello" (text buf :end count)))))))
      ;; udp-connect on an open socket
      (with-udp (c :host "127.0.0.1" :read-timeout 5)
        (ios:udp-connect c "127.0.0.1" port)
        (ios:udp-send c (utf8 "connected later"))
        (let ((count (ios:udp-receive c buf)))
          (note "udp-connect on an open socket, then udp-send → ~s" (text buf :end count))
          (check "udp-connect later" (string= "echo: connected later" (text buf :end count)))))
      ;; read timeout with extend-deadline, then declined
      (with-udp (c :host "127.0.0.1" :read-timeout 0.3)
        (let ((extended 0))
          (multiple-value-bind (r secs)
              (timed (handler-bind ((ios:io-read-timeout
                                      (lambda (c)
                                        (when (< extended 1)
                                          (incf extended)
                                          (note "handler: ~a → (extend-deadline 0.3 c)" (one-line (princ-to-string c)))
                                          (ios:extend-deadline 0.3 c)))))
                       (ios:udp-receive c buf)))
            (note "nobody sends; :read-timeout 0.3, one extend-deadline, then the handler declines")
            (note "→ ~a after ~d ms, io-timeout-seconds ~s, operation ~s"
                  (describe-condition r) (ms secs)
                  (and (typep r 'ios:io-timeout) (ios:io-timeout-seconds r))
                  (and (typep r 'ios:io-timeout) (ios:io-timeout-operation r)))
            (check "io-read-timeout after one extend (about 600 ms)"
                   (and (typep r 'ios:io-read-timeout) (= extended 1) (< 0.5 secs 1.5)))
            (record :read-timeout (typep r 'ios:io-read-timeout)))
          (multiple-value-bind (r secs) (timed (ios:with-io-deadline (0.2) (ios:udp-receive c buf)))
            (note "with-io-deadline 0.2 around the same receive → ~a after ~d ms" (describe-condition r) (ms secs))
            (check "*io-deadline* bounds a UDP receive" (and (typep r 'ios:io-timeout) (< secs 1))))))
      ;; udp-close from another thread wakes a receiver
      (let* ((u (ios:udp-open :host "127.0.0.1"))
             (waiter (spawn "receiver" (lambda () (list :returned (ios:udp-receive u (octets 10)))))))
        (sleep 0.3)
        (multiple-value-bind (r secs) (timed (ios:udp-close u) (join-within waiter 3))
          (note "udp-close from another thread → the blocked udp-receive returns ~s within ~d ms" r (ms secs))
          (check "udp-close wakes a receiver" (equal r '(:returned nil)))))
      (ios:udp-close server)
      (note "echo server answered ~s datagrams" (join-within task 5)))))

;;; 2. IPv6 UDP

(defun demo-udp6 ()
  (section "~a 2. IPv6 UDP on ::1" (lisp-name))
  (handler-case
      (multiple-value-bind (server task) (start-udp-echo "::1")
        (unwind-protect
             (with-udp (c :host "::1" :read-timeout 5)
               (let ((buf (octets 100)) (port (ios:udp-socket-local-port server)))
                 (ios:udp-send c (utf8 "over IPv6") :host "::1" :port port)
                 (multiple-value-bind (count from from-port) (ios:udp-receive c buf)
                   (note "udp-open :host \"::1\" → local ~a port ~d; reply ~s from ~a:~d"
                         (address-string (ios:udp-socket-local-host c)) (ios:udp-socket-local-port c)
                         (text buf :end count) (address-string from) from-port)
                   (check "IPv6 round trip" (string= "echo: over IPv6" (text buf :end count)))
                   (record :udp6 t))))
          (ios:udp-close server)
          (join-within task 5)))
    (error (c)
      (report-condition "udp-open :host \"::1\"" c)
      (record :udp6 (outcome c)))))

;;; 3. SO_BROADCAST

(defun demo-broadcast ()
  (section "~a 3. SO_BROADCAST: udp-broadcast and :broadcast t" (lisp-name))
  (handler-case
      (with-udp (u :host "127.0.0.1")
        (let ((before (ios:udp-broadcast u)))
          (setf (ios:udp-broadcast u) t)
          (let ((after (ios:udp-broadcast u)))
            (setf (ios:udp-broadcast u) nil)
            (let ((off (ios:udp-broadcast u)))
              (with-udp (b :host "127.0.0.1" :broadcast t)
                (let ((opened (ios:udp-broadcast b)))
                  (note "fresh socket ~s; (setf udp-broadcast) t → ~s; nil → ~s; udp-open :broadcast t → ~s"
                        before after off opened)
                  (let ((ok (and (null before) after (null off) opened)))
                    (check "SO_BROADCAST reads back what was set" ok)
                    (record :broadcast (and ok t)))))))))
    (error (c)
      (report-condition "udp-broadcast" c)
      (record :broadcast (outcome c)))))

;;; 4. Multicast on loopback

(defun multicast-round (label receiver-host group interface sender-host)
  "Join GROUP on INTERFACE, receive a datagram a second socket sends there,
leave, check that the next one is not delivered. → :YES, or a keyword for
what stopped it."
  (handler-case
      (with-udp (r :host receiver-host :reuse-address t :read-timeout 2)
        (let ((port (ios:udp-socket-local-port r))
              (buf (octets 100)))
          (ios:udp-join-group r group :interface interface)
          (note "~a: receiver udp-open :host ~s :reuse-address t → port ~d; udp-join-group ~s :interface ~s"
                label receiver-host port group interface)
          (with-udp (s :host sender-host)
            (ios:udp-set-multicast s :interface interface :loop t :ttl 1)
            (note "sender: udp-open :host ~s; udp-set-multicast :interface ~s :loop t :ttl 1" sender-host interface)
            (ios:udp-send s (utf8 (format nil "to the group from ~a" (lisp-name))) :host group :port port)
            (let ((got (handler-case (multiple-value-bind (count from from-port) (ios:udp-receive r buf)
                                       (note "receiver got ~s from ~a:~d" (text buf :end count)
                                             (address-string from) from-port)
                                       t)
                         (ios:io-read-timeout () (note "receiver: nothing within 2 s") nil))))
              (check (format nil "~a: datagram to the group arrives" label) got)
              (ios:udp-leave-group r group :interface interface)
              (setf (ios:udp-socket-read-timeout r) 0.5)
              (ios:udp-send s (utf8 "after leave") :host group :port port)
              (let ((after (handler-case (progn (ios:udp-receive r buf) :delivered)
                             (ios:io-read-timeout (c) c))))
                (note "udp-leave-group, send again → ~a"
                      (if (eq after :delivered) "delivered (still a member?)" (describe-condition after)))
                (check (format nil "~a: nothing arrives after leave" label) (typep after 'ios:io-read-timeout))
                (if (and got (typep after 'ios:io-read-timeout)) :yes :no))))))
    (error (c)
      (report-condition (format nil "~a" label) c)
      (outcome c))))

(defun demo-multicast ()
  (section "~a 4. Multicast on loopback: join, a second socket sends, receive, leave" (lisp-name))
  (record :multicast4 (multicast-round "IPv4 239.255.42.99" "0.0.0.0" "239.255.42.99" "127.0.0.1" "127.0.0.1"))
  (record :multicast6 (multicast-round "IPv6 ff02::4242:1" "::" "ff02::4242:1" 1 "::1")))

;;; 5. Unix-domain sockets

(defun expected-credentials ()
  "What socket-peer-credentials should say about this process."
  #+abcl (list :user (id-of "-un") :group (id-of "-gn"))
  #+(or sbcl ccl) (list :pid (my-pid) :uid (parse-integer (id-of "-u")) :gid (parse-integer (id-of "-g")))
  ;; ECL on macOS: getpeereid only (README per-Lisp table)
  #+ecl (list :uid (parse-integer (id-of "-u")) :gid (parse-integer (id-of "-g"))))

(defun demo-unix ()
  (section "~a 5. Unix-domain listener, unix-connect, socket-peer-credentials" (lisp-name))
  (let ((path (format nil "~a~(~a~)-demo.sock" *tmp* (lisp-name))))
    (handler-case
        (progn
          (ios:with-unix-listener (l path :mode #o600)
            (note "with-unix-listener ~s :mode #o600 → socket-listener-path ~s, port ~s; file there: ~s"
                  path (ios:socket-listener-path l) (ios:socket-listener-port l) (and (probe-file path) t))
            (let* ((client (spawn "unix client"
                                  (lambda ()
                                    (with-open-stream (c (ios:unix-connect path :connect-timeout 5 :read-timeout 5))
                                      (let ((creds (ios:socket-peer-credentials c)))
                                        (write-line-octets (format nil "hello over AF_UNIX from ~a" (lisp-name)) c)
                                        (list creds (read-line-octets c)))))))
                   (s (ios:socket-accept l :timeout 5 :read-timeout 5 :write-timeout 5)))
              (with-open-stream (s s)
                (let* ((creds (ios:socket-peer-credentials s))
                       (line (read-line-octets s)))
                  (write-line-octets (format nil "echo: ~a" line) s)
                  (destructuring-bind (client-creds reply) (join-within client 10)
                    (note "server: socket-accept → ~s; read ~s" (type-of s) line)
                    (note "server side socket-peer-credentials → ~s" creds)
                    (note "client side socket-peer-credentials → ~s" client-creds)
                    (note "client read ~s" reply)
                    (let ((want (expected-credentials)))
                      (note "this process: ~s (pid ~d; id -u ~a, id -g ~a, id -un ~a, id -gn ~a)"
                            want (my-pid) (id-of "-u") (id-of "-g") (id-of "-un") (id-of "-gn"))
                      (check "Unix echo" (string= reply (format nil "echo: hello over AF_UNIX from ~a" (lisp-name))))
                      (check "both ends report this process" (and (equal creds want) (equal client-creds want)))
                      (record :unix t)
                      (record :peer-credentials (loop for k in creds by #'cddr collect k))))))))
          (note "after with-unix-listener: socket file still there? ~s" (and (probe-file path) t))
          (check "close-listener removed the socket file" (not (probe-file path))))
      (error (c)
        (report-condition "Unix listener" c)
        (record :unix (outcome c))))))

;;; 6. TCP peer credentials: refused (io-protocol#35)

(defun demo-tcp-credentials ()
  (section "~a 6. socket-peer-credentials on a TCP stream (io-protocol#35)" (lisp-name))
  (ios:with-listener (l "127.0.0.1" 0)
    (with-open-stream (c (ios:socket-connect "127.0.0.1" (ios:socket-listener-port l) :connect-timeout 5))
      (with-open-stream (s (ios:socket-accept l :timeout 5))
        (flet ((try (label stream)
                 (handler-case (let ((r (ios:socket-peer-credentials stream)))
                                 (note "~a → ~s (no error!)" label r)
                                 r)
                   (error (e) (report-condition label e) e))))
          (let ((rc (try "client end (socket-connect)" c))
                (rs (try "server end (socket-accept)" s)))
            (check "TCP: io-socket-error on both ends"
                   (and (typep rc 'ios:io-socket-error) (typep rs 'ios:io-socket-error)))
            (record :tcp-credentials (if (typep rc 'ios:io-socket-error) :io-socket-error rc))))))))

;;; 7. What is not there: io-unimplemented and friends

(defun demo-unimplemented ()
  (section "~a 7. The cases io-socket does not do here, and their conditions" (lisp-name))
  (flet ((try (label key thunk)
           (handler-case (let ((r (funcall thunk)))
                           (note "~a → ~s (no condition)" label r)
                           (record key :yes))
             (error (c)
               (report-condition label c)
               (record key (outcome c))
               (when (typep c 'ios:io-socket-error)
                 (record (intern (format nil "~a-CODE" key) :keyword) (ios:io-socket-error-code c)))))))
    (try "unix-listen \"io-socket-lisps-demo\" :abstract t" :abstract
         (lambda () (ios:close-listener (ios:unix-listen "io-socket-lisps-demo" :abstract t))))
    (try "pipe-listen \"io-socket-lisps\" (Windows named pipe)" :pipes
         (lambda () (ios:close-listener (ios:pipe-listen "io-socket-lisps"))))
    (try "pipe-connect \"io-socket-lisps\"" :pipe-connect
         (lambda () (close (ios:pipe-connect "io-socket-lisps" :connect-timeout 1))))
    (try "socket-connect \"127.0.0.1\" 9 (TCP over IPv4, nobody listening)" :tcp4-connect
         (lambda () (close (ios:socket-connect "127.0.0.1" 9 :connect-timeout 2))))
    (try "socket-connect \"::1\" 9 (TCP over IPv6, nobody listening)" :tcp6-connect
         (lambda () (close (ios:socket-connect "::1" 9 :connect-timeout 2))))
    (try "with-listener \"::1\" 0, then socket-connect \"::1\" (TCP over IPv6)" :tcp6
         (lambda ()
           (ios:with-listener (l "::1" 0)
             (with-open-stream (c (ios:socket-connect "::1" (ios:socket-listener-port l) :connect-timeout 5))
               (list (type-of c) :port (ios:socket-listener-port l))))))))

;;; The tour on this Lisp

(defun lisp-demos (&optional (tmp *tmp*))
  "Run the per-Lisp sections. TMP: the socket directory. Prints @@SUMMARY
with what each section saw, then returns the summary plist."
  (let ((*tmp* tmp) (*summary* '()) (*checks* 0) (*failures* '()) (*print-right-margin* 250))
    (when *markers* (format t "~&@@BEGIN ~a~%" (lisp-name)))
    (note "~a on ~a ~a; io-socket ~a, io-protocol ~a, usocket ~a; pid ~d"
          (lisp-line) (software-type) (software-version) (version-of "io-socket")
          (version-of "io-protocol") (version-of "usocket") (my-pid))
    (dolist (demo '(demo-udp demo-udp6 demo-broadcast demo-multicast demo-unix
                    demo-tcp-credentials demo-unimplemented))
      (handler-case (funcall demo)
        (error (e)
          (check (format nil "~(~a~) ran to the end" demo) nil)
          (note "!! ~(~a~) stopped: ~a" demo (describe-condition e)))))
    (record :lisp (lisp-line))
    (record :checks *checks*)
    (record :failures (reverse *failures*))
    (when *markers*
      (let ((*package* (find-package :harness-demos-io-socket-lisps)) (*print-pretty* nil))
        (format t "~&@@SUMMARY ~s~%" *summary*)))
    (finish-output)
    *summary*))

(defun lisp-demos-main (tmp)
  "Entry point for a child Lisp: run, then quit (status 0 even if checks failed;
the driver counts them)."
  (handler-case (lisp-demos tmp)
    (error (e) (format t "~&@@ERROR ~a~%" (describe-condition e)) (finish-output) (uiop:quit 1)))
  (finish-output)
  (uiop:quit 0))
