(in-package #:harness-demos-io-socket-tls-lisps)

;;; Output, checks, threads joined with a deadline, lines of octets, the
;;; certificate.

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun note (fmt &rest args)
  (format t "~&   ~?~%" fmt args))

(defvar *checks* 0)
(defvar *failures* '())

(defun check (label ok)
  "Count and print one check."
  (incf *checks*)
  (unless ok (push label *failures*))
  (note "[~:[FAIL~;ok~]] ~a" ok label)
  ok)

(defun now ()
  (/ (get-internal-real-time) internal-time-units-per-second))

(defun spawn (name fn)
  "Run FN in a new thread. → a task; an error in FN becomes its result."
  (let ((task (list (bt2:make-semaphore) :still-running)))
    (bt2:make-thread (lambda ()
                       (setf (second task) (handler-case (funcall fn)
                                             (error (e) e)))
                       (bt2:signal-semaphore (first task)))
                     :name name)
    task))

(defun join-within (task seconds)
  "→ TASK's result, or :STILL-RUNNING when it did not finish within SECONDS."
  (bt2:wait-on-semaphore (first task) :timeout seconds)
  (second task))

(defun octets (n &optional (fill 0))
  (make-array n :element-type '(unsigned-byte 8) :initial-element fill))

(defun send-line (line stream)
  (write-sequence (map '(vector (unsigned-byte 8)) #'char-code line) stream)
  (write-byte 10 stream)
  (force-output stream))

(defun receive-line (stream)
  "One LF-terminated ASCII line without the LF, or NIL at end of file."
  (let ((chars '()))
    (loop
      (let ((b (read-byte stream nil nil)))
        (cond ((null b) (return (and chars (coerce (nreverse chars) 'string))))
              ((= b 10) (return (coerce (nreverse chars) 'string)))
              (t (push (code-char b) chars)))))))

(defun condition-name (thing)
  (if (typep thing 'condition)
      (string-downcase (type-of thing))
      (format nil "~s" thing)))

;;; The certificate: EC P-256, self-signed, for localhost, made with openssl
;;; in a directory that is deleted after the run.

(defvar *certificate* nil
  "Path of the demo certificate. Set, not bound: the demos' threads read it.")
(defvar *key* nil "Path of the demo certificate's private key.")

(defun call-with-certificate (fn)
  (let ((dir (uiop:ensure-directory-pathname
              (merge-pathnames (format nil "io-socket-tls-demo-~36r"
                                       (random (expt 36 8) (make-random-state t)))
                               (uiop:temporary-directory)))))
    (ensure-directories-exist dir)
    (unwind-protect
         (let ((config (merge-pathnames "openssl.cnf" dir)))
           (setf *certificate* (uiop:native-namestring (merge-pathnames "server.crt" dir))
                 *key* (uiop:native-namestring (merge-pathnames "server.key" dir)))
           ;; its own config: an openssl whose built-in openssl.cnf path does
           ;; not exist on this machine still works
           (with-open-file (out config :direction :output :if-exists :supersede)
             (format out "[req]~%distinguished_name = dn~%[dn]~%"))
           (multiple-value-bind (code out err)
               (proc:run (list "openssl" "req" "-x509" "-config" (uiop:native-namestring config)
                               "-newkey" "ec"
                               "-pkeyopt" "ec_paramgen_curve:prime256v1" "-nodes"
                               "-keyout" *key* "-out" *certificate* "-days" "1"
                               "-subj" "/CN=localhost"
                               "-addext" "subjectAltName=DNS:localhost,IP:127.0.0.1")
                         :output :string :error-output :string :timeout 30)
             (declare (ignore out))
             (unless (zerop code)
               (error "openssl req failed (~d): ~a" code err)))
           (funcall fn))
      (setf *certificate* nil *key* nil)
      (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore))))
