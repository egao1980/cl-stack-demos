(in-package #:harness-demos-io-socket-lisps)

;;; The cross-Lisp matrix: one Lisp serves, another is the client.
;;;
;;; Server: a UDP socket on 127.0.0.1 that answers each datagram with
;;; "<SERVER> echoes: <datagram>", and a Unix listener that answers one line
;;; per connection with "<SERVER> got <line> peer <credentials>", the
;;; credentials being what socket-peer-credentials says about the client.
;;; Client: one datagram, one Unix connection; it prints RESULT lines the
;;; driver reads. python/peer.py speaks the same protocol.

(defun start-matrix-server (path)
  "→ (values udp-port stop-fn). STOP-FN closes both sockets, joins the
threads and returns (values datagrams connections)."
  (let* ((name (lisp-name))
         (u (ios:udp-open :host "127.0.0.1"))
         (l (ios:unix-listen path))
         (udp-task
           (spawn "matrix udp"
                  (lambda ()
                    (let ((buf (octets 2048)) (n 0))
                      (loop
                        (multiple-value-bind (count from port) (ios:udp-receive u buf)
                          (unless count (return n))
                          (incf n)
                          (ios:udp-send u (utf8 (format nil "~a echoes: ~a" name (text buf :end count)))
                                        :host from :port port)))))))
         (unix-task
           (spawn "matrix unix"
                  (lambda ()
                    (let ((n 0))
                      (loop
                        (let ((s (ios:socket-accept l :read-timeout 10 :write-timeout 10)))
                          (unless s (return n))
                          (incf n)
                          (with-open-stream (s s)
                            (handler-case
                                (let ((creds (handler-case (ios:socket-peer-credentials s)
                                               (error (e) (list :error (describe-condition e)))))
                                      (line (read-line-octets s)))
                                  (write-line-octets
                                   (let ((*package* (find-package :keyword)))
                                     (format nil "~a got ~a peer ~s" name line creds))
                                   s))
                              (error (e) (note "!! unix connection: ~a" (describe-condition e))))))))))))
    (values (ios:udp-socket-local-port u)
            (lambda ()
              (ios:udp-close u)
              (ios:close-listener l)
              (values (join-within udp-task 10) (join-within unix-task 10))))))

(defun matrix-server-main (path)
  "Child entry: serve until standard input reaches end of file, then quit.
Prints @@READY <udp-port> once both sockets are up, @@SERVED at the end."
  (handler-case
      (multiple-value-bind (port stop) (start-matrix-server path)
        (format t "~&@@READY ~d~%" port)
        (finish-output)
        (loop while (read-line *standard-input* nil nil))
        (multiple-value-bind (datagrams connections) (funcall stop)
          (format t "~&@@SERVED ~a ~a~%" datagrams connections)))
    (error (e) (format t "~&@@ERROR ~a~%" (describe-condition e))))
  (finish-output)
  (uiop:quit 0))

(defun matrix-client (udp-port path)
  "One UDP round trip and one Unix round trip. → a list of RESULT lines."
  (let ((name (lisp-name)) (pid (my-pid)) (lines '()))
    (push (format nil "RESULT pid ~d" pid) lines)
    (push (handler-case
              (with-udp (c :host "127.0.0.1" :read-timeout 5)
                (let ((buf (octets 2048)))
                  (ios:udp-send c (utf8 (format nil "hi from ~a" name)) :host "127.0.0.1" :port udp-port)
                  (let ((count (ios:udp-receive c buf)))
                    (format nil "RESULT udp ~a" (text buf :end count)))))
            (error (e) (format nil "RESULT udp-error ~a" (describe-condition e))))
          lines)
    (push (handler-case
              (with-open-stream (c (ios:unix-connect path :read-timeout 5 :write-timeout 5))
                (write-line-octets (format nil "hi from ~a pid ~d" name pid) c)
                (format nil "RESULT unix ~a" (read-line-octets c)))
            (error (e) (format nil "RESULT unix-error ~a" (describe-condition e))))
          lines)
    (nreverse lines)))

(defun matrix-client-main (udp-port path)
  "Child entry: print the RESULT lines, quit."
  (handler-case (dolist (line (matrix-client udp-port path))
                  (format t "~&~a~%" line))
    (error (e) (format t "~&@@ERROR ~a~%" (describe-condition e))))
  (finish-output)
  (uiop:quit 0))
