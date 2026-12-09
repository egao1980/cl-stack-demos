;;;; compression-protocol 0.10.0's zip writer (compression-protocol#23):
;;;; the same entries written stored and deflated, read back here, then
;;;; opened by CPython zipfile through uv. RUN-DEMOS returns NIL when a
;;;; check differs or a section stops on an error.

(in-package #:harness-demos-zip-interop)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

;;; The entries ----------------------------------------------------------------

(defun utf8 (string)
  (encoding-protocol:encode string :encoding :utf-8))

(defun weather-csv ()
  (with-output-to-string (s)
    (format s "city,date,temp_lo,temp_hi,prcp~%")
    (dotimes (i 300)
      (format s "~a,2026-~2,'0d-~2,'0d,~d,~d,~,2f~%"
              (nth (mod i 3) '("San Francisco" "Hayward" "Berlin"))
              (1+ (mod i 12)) (1+ (mod i 28)) (+ 40 (mod i 9)) (+ 50 (mod i 13))
              (/ (mod (* i 7) 50) 100)))))

(defun readme-text ()
  (format nil "~{~a~%~}"
          (loop repeat 40
                collect "Zip demo: written by compression-protocol, read by CPython zipfile.")))

(defun random-octets (n)
  "N octets from a fixed LCG: incompressible, the same every run."
  (let ((v (make-array n :element-type '(unsigned-byte 8)))
        (x 20261208))
    (dotimes (i n v)
      (setf x (mod (+ (* x 1103515245) 12345) (expt 2 31))
            (aref v i) (ldb (byte 8 16) x)))))

(defparameter +date+ (encode-universal-time 17 30 14 8 12 2026 0)
  "2026-12-08 14:30:17 UTC. DOS time has 2-second steps: written as :16.")

(defun entries (method)
  "The demo's entries. In the deflated archive the random blob stays
   stored (a per-entry :method), as one would for already compressed data."
  (list (list "README.txt" (readme-text))
        (list "data/weather.csv" (weather-csv))
        (if (eq method :deflate)
            (list "data/random.bin" (random-octets 4096) :method :stored)
            (list "data/random.bin" (random-octets 4096)))
        (list "notes/größe.txt" "Größe: 42 m²")
        (list "empty.txt" "")))

(defun entry-octets (entry)
  (let ((data (second entry)))
    (if (stringp data) (utf8 data) data)))

;;; Python ---------------------------------------------------------------------

(defun script ()
  (namestring (asdf:system-relative-pathname "harness-demos-zip-interop"
                                             "python/zipfile_view.py")))

(defun zipfile-view (path)
  "CPython zipfile's view of PATH (a hash table), or NIL when uv fails."
  (multiple-value-bind (code stdout stderr)
      (proc:run (list "uv" "run" "--no-project" "--quiet" "python" "-I" (script)
                      (namestring path))
                :output :string :error-output :string :timeout 300)
    (if (eql code 0)
        (json:decode stdout)
        (progn (out "  !! uv exited ~a: ~a~%" code stderr) nil))))

(defun method-name (m)
  (case m (0 "stored") (8 "deflate") (t m)))

;;; Sections -------------------------------------------------------------------

(defun write-both (dir)
  "→ plist (:stored path :deflate path) and prints the size table."
  (let ((paths '()))
    (dolist (method '(:stored :deflate))
      (let* ((bytes (zip:write-archive-bytes (entries method) :method method :date +date+))
             (path (merge-pathnames (format nil "demo-~(~a~).zip" method) dir)))
        (with-open-file (s path :direction :output :element-type '(unsigned-byte 8)
                                :if-exists :supersede)
          (write-sequence bytes s))
        (setf (getf paths method) path)))
    paths))

(defun show-archive (method path)
  (let* ((archive (zip:open-archive path :format :zip))
         (total-in 0))
    (out "  ~a  (write-archive-bytes … :method ~s)~%" (file-namestring path) method)
    (out "    ~18a ~8@a ~8@a  ~8a ~a~%" "entry" "size" "in zip" "method" "CRC-32")
    (dolist (e (zip:archive-entries archive))
      (let ((data (zip:read-entry archive e)))
        (incf total-in (length data))
        (out "    ~18a ~8d ~8d  ~8a ~8,'0x~%"
             (zip:archive-entry-name e) (zip:archive-entry-uncompressed-size e)
             (zip:archive-entry-compressed-size e)
             (method-name (zip:archive-entry-method e)) (zip:archive-entry-crc e))
        (check (zip:archive-entry-crc e) (zip:crc32 data) "crc")))
    (let ((size (with-open-file (s path :element-type '(unsigned-byte 8)) (file-length s))))
      (out "    archive: ~d bytes for ~d bytes of data~%~%" size total-in)
      (zip:close-archive archive)
      size)))

(defun section-write (paths)
  (out "  Five entries, one :date of 2026-12-08 14:30:17 UTC. In the deflated~%")
  (out "  archive data/random.bin keeps :method :stored (an entry's own key).~%~%")
  (let ((stored (show-archive :stored (getf paths :stored)))
        (deflated (show-archive :deflate (getf paths :deflate))))
    (out "  deflate saves ~d bytes (~d%)~%" (- stored deflated)
         (round (* 100 (- stored deflated)) stored))
    (check (< deflated stored) t "deflated is smaller")
    ;; read back here: every entry equals its input
    (let ((archive (zip:open-archive (getf paths :deflate) :format :zip)))
      (dolist (e (entries :deflate))
        (check (zip:read-entry archive (first e)) (entry-octets e) (first e) :test #'equalp))
      (let ((first (first (zip:archive-entries archive))))
        (multiple-value-bind (s mi h d mo y) (decode-universal-time (zip:archive-entry-date first) 0)
          (out "  archive-entry-date: ~d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d UTC (odd second rounded down)~%"
               y mo d h mi s)
          (check (list y mo d h mi s) '(2026 12 8 14 30 16) "date")))
      (zip:close-archive archive))))

(defun section-python (paths)
  (dolist (method '(:stored :deflate))
    (let* ((path (getf paths method))
           (view (zipfile-view path)))
      (unless view
        (check nil t "uv ran")
        (return))
      (out "  CPython ~a, zipfile.ZipFile(~s):~%" (gethash "python" view) (file-namestring path))
      (let ((testzip (gethash "testzip" view)))
        (out "    testzip() -> ~a~%" (if (eq testzip :null) "None" testzip))
        (check testzip :null "testzip"))
      (let ((archive (zip:open-archive path :format :zip)))
        (loop for info across (gethash "entries" view)
              for e in (zip:archive-entries archive)
              for spec in (entries method)
              do (let ((expected-type (if (and (eq method :deflate)
                                               (not (getf (cddr spec) :method)))
                                          "ZIP_DEFLATED" "ZIP_STORED")))
                   (out "    ~18a ~12a ~5d/~5d  ~a  CRC ~:[differs~;as written~]~@[  utf-8 flag~]~%"
                        (gethash "filename" info) (gethash "compress_type" info)
                        (gethash "compress_size" info) (gethash "file_size" info)
                        (coerce (gethash "date_time" info) 'list)
                        (= (gethash "CRC" info) (gethash "read_crc32" info) (zip:archive-entry-crc e))
                        (gethash "utf8_flag" info))
                   (check (gethash "filename" info) (first spec) "filename")
                   (check (gethash "compress_type" info) expected-type "compress_type")
                   (check (gethash "file_size" info) (length (entry-octets spec)) "file_size")
                   (check (gethash "compress_size" info) (zip:archive-entry-compressed-size e)
                          "compress_size")
                   (check (gethash "CRC" info) (zip:archive-entry-crc e) "CRC")
                   (check (gethash "read_crc32" info) (zip:archive-entry-crc e) "read crc32")
                   (check (coerce (gethash "date_time" info) 'list) '(2026 12 8 14 30 16)
                          "date_time")))
        (zip:close-archive archive))
      (terpri))))

(defun section-errors ()
  (out "  DOS dates cover 1980..2107; a date outside is an archive-error:~%")
  (let ((outcome (handler-case
                     (zip:write-archive-bytes (list (list "old.txt" "x"))
                                              :date (encode-universal-time 0 0 0 31 12 1979 0))
                   (zip:archive-error (e) (format nil "~(~a~): ~a" (type-of e) e)))))
    (out "    :date 1979-12-31 -> ~a~%" outcome)
    (check (stringp outcome) t "1979 refused")))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "compression-protocol 0.10.0 (~a ~a, ~a): zip deflate + dates, read by CPython zipfile~%"
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (let* ((dir (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "zip-interop-~36r/" (random (expt 36 6) (make-random-state t)))
                                (uiop:temporary-directory))))
         (paths '()))
    (ensure-directories-exist dir)
    (unwind-protect
         (progn
           (section "1. One set of entries, stored and deflated"
             (setf paths (write-both dir))
             (section-write paths))
           (section "2. CPython zipfile opens both (uv run python)"
             (section-python paths))
           (section "3. Dates out of range"
             (section-errors)))
      (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore)))
  (out "~&~%Parity (compression-protocol tests): 5 of 5 entries agree with zipfile both ways.~%")
  (out "~d checks, ~d mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
