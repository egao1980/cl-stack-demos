;;;; A loopback rates service on 127.0.0.1, one request per connection.
;;;;   GET /rate/XXX  -> 200 text/plain "1.0842", or 404 for an unknown code
;;;; It logs (path accept-header) so the :wraps spy demo can show the real
;;;; request arrived.

(in-package #:harness-demos-mocks)

(defparameter *rates*
  '(("EUR" . "1.0842") ("GBP" . "0.7931") ("JPY" . "151.37") ("CHF" . "0.8820")))

(defvar *origin-lock* (bt2:make-lock :name "origin log"))
(defvar *origin-log* '() "(path accept), newest first.")

(defun %read-head (stream)
  "Request head lines, or NIL at EOF."
  (let ((bytes (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop with tail = 0
          for b = (read-byte stream nil nil)
          unless b do (return-from %read-head nil)
          do (vector-push-extend b bytes)
             (setf tail (logand #xffffffff (logior (ash tail 8) b)))
          until (= tail #x0d0a0d0a))
    (let ((text (babel:octets-to-string bytes :encoding :latin-1))
          (crlf (coerce '(#\Return #\Newline) 'string)))
      (loop with start = 0
            for end = (search crlf text :start2 start)
            while (and end (> end start))
            collect (subseq text start end)
            do (setf start (+ end 2))))))

(defun %header (lines name)
  (loop for line in (rest lines)
        for colon = (position #\: line)
        when (and colon (string-equal name (subseq line 0 colon)))
          return (string-trim " " (subseq line (1+ colon)))))

(defun %serve (client)
  (unwind-protect
       (ignore-errors
        (let* ((stream (usocket:socket-stream client))
               (lines (%read-head stream))
               (line (first lines))
               (sp1 (position #\Space line))
               (path (subseq line (1+ sp1) (position #\Space line :start (1+ sp1))))
               (code (and (eql 0 (search "/rate/" path)) (subseq path 6)))
               (rate (cdr (assoc code *rates* :test #'string=)))
               (body (babel:string-to-octets (or rate "unknown currency"))))
          (bt2:with-lock-held (*origin-lock*)
            (push (list path (%header lines "accept")) *origin-log*))
          (write-sequence
           (babel:string-to-octets
            (format nil "HTTP/1.1 ~:[404 Not Found~;200 OK~]~c~cContent-Type: text/plain~c~c~
                         Content-Length: ~d~c~cConnection: close~c~c~c~c"
                    rate #\Return #\Newline #\Return #\Newline (length body)
                    #\Return #\Newline #\Return #\Newline #\Return #\Newline)
            :encoding :latin-1)
           stream)
          (write-sequence body stream)
          (finish-output stream)))
    (ignore-errors (usocket:socket-close client))))

(defun start-origin ()
  "-> (values port stop-fn)."
  (let* ((server (usocket:socket-listen "127.0.0.1" 0 :reuse-address t :backlog 16
                                                      :element-type '(unsigned-byte 8)))
         (port (usocket:get-local-port server))
         (stopping (list nil))
         (acceptor (bt2:make-thread
                    (lambda ()
                      (ignore-errors
                       (loop (let ((client (usocket:socket-accept server)))
                               (when (car stopping)
                                 (ignore-errors (usocket:socket-close client))
                                 (return))
                               (bt2:make-thread (lambda () (%serve client))
                                                :name "origin conn")))))
                    :name "rates origin")))
    (values port
            (lambda ()
              (setf (car stopping) t)
              (ignore-errors (usocket:socket-close (usocket:socket-connect "127.0.0.1" port)))
              (ignore-errors (bt2:join-thread acceptor))
              (ignore-errors (usocket:socket-close server))))))

(defun origin-log ()
  "Requests the origin answered, oldest first."
  (bt2:with-lock-held (*origin-lock*) (reverse *origin-log*)))
