(in-package #:harness-demos-task-groups)

;;; A slow loopback HTTP origin: it reads the request, then waits DELAY
;;; seconds before it answers. While it waits it watches the socket, so it
;;; sees when the client hangs up. Each connection leaves one record.

(defvar *origin-lock* (bt:make-lock "origin"))
(defvar *origin-log* '() "Connection records, newest first.")

(defun origin-note (record key value)
  (bt:with-lock-held (*origin-lock*)
    (setf (getf (cdr record) key) value)))

(defun origin-records ()
  (bt:with-lock-held (*origin-lock*)
    (mapcar #'copy-list (reverse *origin-log*))))

(defun read-request-head (stream)
  "Read up to the blank line; the request line, or NIL on EOF."
  (let ((bytes (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop for b = (read-byte stream nil nil)
          while b
          do (vector-push-extend b bytes)
             (when (and (>= (length bytes) 4)
                        (equalp (subseq bytes (- (length bytes) 4)) #(13 10 13 10)))
               (let ((text (babel:octets-to-string bytes :encoding :latin-1)))
                 (return (subseq text 0 (position #\Return text))))))))

(defun serve-connection (socket delay)
  (let* ((start (get-internal-real-time))
         (record (list :connection))
         (stream (usocket:socket-stream socket)))
    (flet ((since () (float (/ (- (get-internal-real-time) start)
                               internal-time-units-per-second))))
      (bt:with-lock-held (*origin-lock*) (push record *origin-log*))
      (unwind-protect
           (let ((line (read-request-head stream)))
             (origin-note record :request line)
             (loop
               (let ((left (- delay (since))))
                 (when (<= left 0)
                   (handler-case
                       (progn
                         (write-sequence
                          (babel:string-to-octets
                           (format nil "HTTP/1.1 200 OK~C~CContent-Length: 4~C~CConnection: close~C~C~C~Cslow"
                                   #\Return #\Newline #\Return #\Newline #\Return #\Newline
                                   #\Return #\Newline))
                          stream)
                         (finish-output stream)
                         (origin-note record :answered (since)))
                     (error () (origin-note record :write-failed (since))))
                   (return))
                 (when (usocket:wait-for-input socket :timeout (min left 0.02) :ready-only t)
                   (unless (read-byte stream nil nil)
                     (origin-note record :hung-up (since))
                     (return))))))
        (origin-note record :closed (since))
        (ignore-errors (usocket:socket-close socket))))))

(defun start-origin (&key (delay 2.0))
  "Listen on 127.0.0.1 (a free port); return (values port thread listener)."
  (let* ((listener (usocket:socket-listen "127.0.0.1" 0 :reuse-address t
                                                       :element-type '(unsigned-byte 8)))
         (port (usocket:get-local-port listener))
         (thread (bt:make-thread
                  (lambda ()
                    (handler-case
                        (loop
                          (let ((socket (usocket:socket-accept listener)))
                            (bt:make-thread (lambda () (serve-connection socket delay))
                                            :name "slow-origin connection")))
                      (error () nil)))
                  :name "slow-origin")))
    (values port thread listener)))

(defun stop-origin (listener)
  (ignore-errors (usocket:socket-close listener)))

(defun wait-for-closed (n &key (timeout 4))
  "Wait until N records are closed; the records."
  (let ((deadline (+ (get-internal-real-time) (* timeout internal-time-units-per-second))))
    (loop
      (let ((records (origin-records)))
        (when (or (>= (count-if (lambda (r) (getf (cdr r) :closed)) records) n)
                  (> (get-internal-real-time) deadline))
          (return records)))
      (sleep 0.02))))
