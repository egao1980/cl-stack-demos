(in-package #:harness-demos-io-socket-server)

;;; Demo 11: the peer address of a deadline-stream (io-socket 0.14.0, io-protocol#82).

(defun peer-text (stream)
  "DEADLINE-STREAM-PEER-HOST as text, or NIL."
  (let ((host (ios:deadline-stream-peer-host stream)))
    (and host (address-string host))))

(defun show-peer-pair (host)
  "Listen on HOST, connect, accept; print and check both peers, before and after CLOSE."
  (ios:with-listener (l host 0)
    (let* ((port (ios:socket-listener-port l))
           (c (ios:socket-connect host port :connect-timeout 5))
           (s (ios:socket-accept l :timeout 5)))
      (note "server side: accepted peer host ~s = ~a, port ~d"
            (ios:deadline-stream-peer-host s) (peer-text s) (ios:deadline-stream-peer-port s))
      (note "client side: connected peer ~a port ~d (listener port ~d)"
            (peer-text c) (ios:deadline-stream-peer-port c) port)
      (check (format nil "~a: accepted peer = the client, text ~s" host (peer-text s))
             (and (equal (peer-text s) host)
                  (eql (ios:deadline-stream-peer-port s) (local-port c))))
      (check (format nil "~a: connected peer = the listener" host)
             (and (equal (peer-text c) host)
                  (eql (ios:deadline-stream-peer-port c) port)))
      (close c :abort t)
      (close s)
      (note "after close: ~a port ~d" (peer-text s) (ios:deadline-stream-peer-port s))
      (check (format nil "~a: still answered after close" host)
             (equal (peer-text s) host)))))

(defun demo-11 ()
  (banner "Demo 11: deadline-stream-peer-host / -port (io-socket 0.14.0)")
  (section "TCP over IPv4 and IPv6")
  (show-peer-pair "127.0.0.1")
  (let ((ready (ipv6-loopback-p)))
    (if (eq ready t)
        (show-peer-pair "::1")
        (note "SKIPPED ::1: ~a" ready)))
  (section "Unix-domain socket: no IP peer")
  (let ((path (tmp-file "peer.sock")))
    (ios:with-unix-listener (l path)
      (let* ((c (ios:unix-connect path :connect-timeout 5))
             (s (ios:socket-accept l :timeout 5)))
        (unwind-protect
             (progn
               (note "~a: accepted peer host ~s port ~s" (shown-path path)
                     (ios:deadline-stream-peer-host s) (ios:deadline-stream-peer-port s))
               (check "Unix-domain stream: peer host and port NIL"
                      (and (null (ios:deadline-stream-peer-host s))
                           (null (ios:deadline-stream-peer-port s))
                           (null (ios:deadline-stream-peer-host c)))))
          (close c :abort t)
          (close s :abort t)))))
  (section "failure path: not a deadline-stream → type-error, store-value restart")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((c (ios:socket-connect "127.0.0.1" (ios:socket-listener-port l) :connect-timeout 5))
           (s (ios:socket-accept l :timeout 5))
           (seen nil))
      (unwind-protect
           (let ((host (handler-bind
                           ((type-error
                              (lambda (e)
                                (setf seen e)
                                (note "signalled ~a" (describe-condition e))
                                (note "restarts: ~{~(~a~)~^, ~}"
                                      (mapcar #'restart-name (compute-restarts e)))
                                (store-value s e))))
                         (ios:deadline-stream-peer-host (ios:deadline-stream-socket s)))))
             (note "after store-value with the accepted stream → ~a" (address-string host))
             (check "the usocket is refused with a type-error; store-value gives the peer"
                    (and seen (equal (address-string host) "127.0.0.1"))))
        (close c :abort t)
        (close s :abort t)))))
