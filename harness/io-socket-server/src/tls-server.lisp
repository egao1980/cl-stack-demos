(in-package #:harness-demos-io-socket-server)

;;; Demo 12: WRAP-TLS-SERVER (io-socket 0.17.0, io-protocol#104).  Uses the
;;; certificate of demo 4.

(defun demo-12 ()
  (banner "Demo 12: wrap-tls-server, the handshake in the connection's thread (io-socket 0.17.0)")
  (section "a silent client does not hold up the next one")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((port (ios:socket-listener-port l))
           (silent (ios:socket-connect "127.0.0.1" port :connect-timeout 5))
           (first-raw (ios:socket-accept l :timeout 5 :read-timeout 5 :write-timeout 5))
           (held (spawn "silent client's handshake"
                        (lambda ()
                          (multiple-value-list
                           (timed (ios:wrap-tls-server first-raw :certificate *cert* :key *key*
                                                                 :handshake-timeout 1))))))
           (client (spawn "good client"
                          (lambda ()
                            (multiple-value-list
                             (timed
                               (let ((tls (tls-client-stream port *cert*)))
                                 (write-line-octets "quick" tls)
                                 (prog1 (read-line-octets tls) (close tls))))))))
           (raw (ios:socket-accept l :timeout 5 :read-timeout 5 :write-timeout 5))
           (tls (ios:wrap-tls-server raw :certificate *cert* :key *key*)))
      (echo-session tls)
      (destructuring-bind (reply seconds) (join-within client 5)
        (note "good client: ~s after ~d ms" reply (ms seconds))
        (check "the good client is served while the silent one still holds its handshake"
               (and (equal reply (echo-reply "quick")) (< seconds 0.9)
                    (eq :running (task-state held)))))
      (destructuring-bind (result seconds) (join-within held 5)
        (note "silent client: ~a after ~d ms" (type-of result) (ms seconds))
        (check "its handshake ends with io-timeout at 1 s"
               (and (typep result 'ios:io-timeout) (< 0.9 seconds 2)))
        (check "and its connection is closed" (not (open-stream-p first-raw))))
      (close silent :abort t)))
  (section "after a read timeout the server can still answer")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((client (spawn "client that stops"
                          (lambda ()
                            (let ((tls (tls-client-stream (ios:socket-listener-port l) *cert*)))
                              (prog1 (list (read-line-octets tls)
                                           (read-line-octets tls)
                                           (ios:tls-stream-ragged-eof-p tls))
                                (close tls))))))
           (raw (ios:socket-accept l :timeout 5 :read-timeout 0.5 :write-timeout 5))
           (tls (ios:wrap-tls-server raw :certificate *cert* :key *key*))
           (seen (timed (read-byte tls))))
      (note "server's read: ~a" (type-of seen))
      (check "the read ends with io-read-timeout" (typep seen 'ios:io-read-timeout))
      (write-line-octets "408 too slow" tls)
      (close tls)
      (destructuring-bind (line end ragged) (join-within client 5)
        (note "client: ~s, then ~s, ragged end: ~s" line end ragged)
        (check "the client gets the answer and a clean TLS end"
               (and (equal line "408 too slow") (null end) (not ragged)))))))
