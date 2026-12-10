;;;; Checks, timing, paths and the verified download used by every section.

(in-package #:harness-demos-python-data-report)

;;; Checks

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *skipped* '() "Reasons of sections that printed SKIPPED.")

(defun heading (title)
  (format t "~&~%== ~a~%" title))

(defun note (control &rest args)
  (format t "~&  ~?~%" control args))

(defun check (label actual expected &key (test #'equalp))
  "Print LABEL => ACTUAL and whether it is EXPECTED. Returns ACTUAL."
  (incf *checks*)
  (let ((ok (funcall test actual expected))
        (*print-pretty* nil))
    (unless ok (incf *mismatches*))
    (format t "~&  ~a => ~s~:[   !! expected ~s~;~]~%" label actual ok expected)
    actual))

(defun close-to (tolerance)
  "A test for CHECK: |actual - expected| <= TOLERANCE × max(1, |expected|)."
  (lambda (actual expected)
    (and (realp actual) (realp expected)
         (<= (abs (- actual expected)) (* tolerance (max 1 (abs expected)))))))

(defun check-close (label actual expected &key (tolerance 1d-9))
  "Print LABEL, the two numbers and their relative difference; count it."
  (incf *checks*)
  (let* ((diff (abs (- actual expected)))
         (rel (/ diff (max 1d-300 (abs expected))))
         (ok (funcall (close-to tolerance) actual expected)))
    (unless ok (incf *mismatches*))
    (format t "~&  ~a: scipy ~a, DuckDB ~a, rel. diff ~,1e~:[   !! over ~,0e~;~]~%"
            label (num actual) (num expected) rel ok tolerance)
    ok))

(defun skipped (control &rest args)
  "Print SKIPPED: and the reason; remember it for the summary."
  (let ((reason (apply #'format nil control args)))
    (push reason *skipped*)
    (format t "~&  SKIPPED: ~a~%" reason)))

;;; State shared by the sections

(defvar *conn* nil "The DuckDB connection of the run.")
(defvar *results* nil "Section results the later sections use (a hash table).")

(defun result (key) (gethash key *results*))
(defun (setf result) (value key) (setf (gethash key *results*) value))

;;; Timing

(defun ms-since (start)
  (/ (- (get-internal-real-time) start) (/ internal-time-units-per-second 1000d0)))

(defmacro timed (form)
  "→ the value of FORM and the milliseconds it took."
  (let ((start (gensym)))
    `(let* ((,start (get-internal-real-time))
            (value ,form))
       (values value (ms-since ,start)))))

;;; Paths and versions

(defun here (relative)
  (asdf:system-relative-pathname "harness-demos-python-data-report" relative))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun cache-directory ()
  "HARNESS_DEMOS_DATA_CACHE, else ~/.cache/harness-demos/python-data-report/:
downloads stay outside the repository."
  (let ((env (uiop:getenv "HARNESS_DEMOS_DATA_CACHE")))
    (uiop:ensure-directory-pathname
     (if (and env (plusp (length env)))
         env
         (uiop:xdg-cache-home "harness-demos" "python-data-report")))))

(defun tidy (pathname)
  "PATHNAME as a string with the home directory written as ~/."
  (let ((name (namestring pathname))
        (home (namestring (user-homedir-pathname))))
    (if (uiop:string-prefix-p home name)
        (concatenate 'string "~/" (subseq name (length home)))
        name)))

;;; SHA-256 of a file, through crypto-protocol's incremental hasher

(defun file-sha256 (path)
  "Lower-case hex SHA-256 of the file at PATH, read in 1 MiB pieces."
  (let ((hasher (crypto:make-hasher nil :sha256))
        (chunk (make-array (* 1024 1024) :element-type '(unsigned-byte 8))))
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (loop for n = (read-sequence chunk in)
            while (plusp n)
            do (crypto:update! hasher chunk :start 0 :end n)))
    (string-downcase (stack-encoding:encode (crypto:finalize hasher) :encoding :base16))))

;;; Download with http-backend-async on libuv

(define-condition download-failed (error)
  ((url :initarg :url :reader download-failed-url)
   (reason :initarg :reason :reader download-failed-reason))
  (:report (lambda (c s)
             (format s "download of ~a failed: ~a" (download-failed-url c) (download-failed-reason c)))))

(defun copy-stream-to-file (in path)
  "Copy the octet stream IN to PATH; → the octet count."
  (let ((chunk (make-array (* 256 1024) :element-type '(unsigned-byte 8)))
        (total 0))
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
      (loop for n = (read-sequence chunk in)
            while (plusp n)
            do (write-sequence chunk out :end n)
               (incf total n)))
    total))

(defun http-download (url path)
  "GET URL into PATH with the stack HTTP client (http-backend-async on
event-backend-libuv), streaming the body. → octets written."
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (let* ((http-protocol:*http-backend* (http-backend-async:make-async-backend))
         (response (http:get url :want-stream t
                                 :timeout (http-protocol:make-http-timeout :connect 30 :read 60)))
         (status (http-protocol:response-status response))
         (body (http-protocol:response-body response)))
    (unwind-protect
         (if (= status 200)
             (copy-stream-to-file body path)
             (error 'download-failed :url url :reason (format nil "HTTP status ~d" status)))
      (when (streamp body) (close body)))))

(defun ensure-dataset (url name sha256)
  "PATH of NAME in the cache directory, holding URL's content with SHA256.
A cached copy that matches is used as it is; otherwise the file is
downloaded again. Signals DOWNLOAD-FAILED (restart USE-VALUE: another path)."
  (let ((path (merge-pathnames name (cache-directory))))
    (ensure-directories-exist path)
    (restart-case
        (progn
          (cond ((and (probe-file path) (string= (file-sha256 path) sha256))
                 (note "cached: ~a (SHA-256 matches)" (tidy path)))
                (t
                 (let ((partial (make-pathname :type "part" :defaults path)))
                   (multiple-value-bind (octets ms)
                       (timed (handler-case (http-download url partial)
                                (download-failed (c) (error c))
                                (error (c) (error 'download-failed :url url
                                                                   :reason (princ-to-string c)))))
                     (note "downloaded ~:d octets in ~,1f s with http-backend-async ~a"
                           octets (/ ms 1000) (version-of "http-backend-async"))
                     (let ((got (file-sha256 partial)))
                       (unless (string= got sha256)
                         (error 'download-failed :url url
                                                 :reason (format nil "SHA-256 ~a, expected ~a" got sha256)))
                       (rename-file partial path))))))
          path)
      (use-value (other)
        :report "Use another file in place of the download."
        other))))

(defun num (x &optional (digits 10))
  "X with about DIGITS significant digits, no exponent for everyday sizes."
  (let* ((x (float x 1d0))
         (mag (if (zerop x) 0 (floor (log (abs x) 10))))
         (decimals (max 0 (min 15 (- digits 1 mag)))))
    (string-right-trim "." (format nil "~,vf" decimals x))))

(defun r0 (stream arg &optional colon at)
  "FORMAT directive ~/r0/: ARG rounded to an integer, with digit groups."
  (declare (ignore colon at))
  (format stream "~:d" (round arg)))
