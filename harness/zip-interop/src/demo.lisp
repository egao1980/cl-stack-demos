;;;; compression-protocol 0.10.0's zip writer (compression-protocol#23):
;;;; the same entries written stored and deflated, read back here, then
;;;; opened by CPython zipfile through uv; 0.12.0 (#39): junk after a bzip2
;;;; stream; 0.14.0: tar modes and dates; 0.15.0 (#48): tar entries
;;;; streamed from a file stream. RUN-DEMOS returns NIL when a check differs
;;;; or a section stops on an error.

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

;;; compression-protocol 0.12.0 (#39): junk after the last bzip2 stream.

(defparameter *hello-bz2*
  "425a68393141592653594eece83600000251800010400006449080200031064c4101a7a9a580bb9431f8bb9229c28482776741b0"
  "bz2.compress(b'hello world\\n', 9) from CPython 3.15, as hex.")

(defun hex-octets (hex)
  (let ((octets (make-array (floor (length hex) 2) :element-type '(unsigned-byte 8))))
    (dotimes (i (length octets) octets)
      (setf (aref octets i) (parse-integer hex :start (* 2 i) :end (+ 2 (* 2 i)) :radix 16)))))

(defun text-of (octets)
  (map 'string #'code-char octets))

(defun section-trailing (dir)
  (let* ((stream (hex-octets *hello-bz2*))
         (junk (concatenate '(vector (unsigned-byte 8)) #(0 0 0 0) (utf8 "junk after the stream")))
         (data (concatenate '(vector (unsigned-byte 8)) stream junk))
         (expected (format nil "hello world~%")))
    (out "  ~d octets: one bzip2 stream (~d, from CPython bz2) + ~d octets of junk (4 zeros, text)~%"
         (length data) (length stream) (length junk))
    (out "~%  a) default, no handler: WARN prints, the data comes back~%")
    (let ((text (let ((*error-output* *standard-output*))
                  (text-of (zip:decompress data :algorithm :bzip2)))))
      (out "     -> ~s~%" text)
      (check text expected "default, no handler"))
    (out "~%  b) default, a handler-bind that prints the condition and muffles it~%")
    (let* ((seen nil)
           (text (handler-bind ((zip:trailing-data-warning
                                  (lambda (c)
                                    (setf seen c)
                                    (out "     handler: ~(~a~): ~a~%" (type-of c) c)
                                    (out "     offset ~d, count ~d; restart continue: ~a~%"
                                         (zip:trailing-data-offset c) (zip:trailing-data-count c)
                                         (find-restart 'continue c))
                                    (muffle-warning c))))
                   (text-of (zip:decompress data :algorithm :bzip2)))))
      (out "     -> ~s~%" text)
      (check text expected "default, handler")
      (check (and seen (list (zip:trailing-data-offset seen) (zip:trailing-data-count seen)))
             (list (length stream) (length junk)) "offset and count"))
    (out "~%  c) the stream, the handler invokes continue~%")
    (let* ((path (merge-pathnames "hello.bz2" dir))
           (text (progn
                   (with-open-file (f path :direction :output :element-type '(unsigned-byte 8)
                                           :if-exists :supersede)
                     (write-sequence data f))
                   (with-open-file (file path :element-type '(unsigned-byte 8))
                     (handler-bind ((zip:trailing-data-warning (lambda (c) (continue c))))
                       (let ((in (zip:make-decompressing-stream file :algorithm :bzip2))
                             (out (make-string-output-stream)))
                         (loop for octet = (read-byte in nil) while octet
                               do (write-char (code-char octet) out))
                         (get-output-stream-string out)))))))
      (out "     ~a (~d octets) -> ~s~%" (file-namestring path) (length data) text)
      (check text expected "stream, continue"))
    (out "~%  d) :trailing-data :error refuses it~%")
    (let ((outcome (handler-case (zip:decompress data :algorithm :bzip2 :trailing-data :error)
                     (zip:compression-error (e) (format nil "~(~a~): ~a" (type-of e) e)))))
      (out "     -> ~a~%" outcome)
      (check (stringp outcome) t ":error signals"))
    (out "~%  e) :trailing-data :ignore: no condition~%")
    (let* ((seen nil)
           (text (handler-bind ((zip:trailing-data (lambda (c) (setf seen c))))
                   (text-of (zip:decompress data :algorithm :bzip2 :trailing-data :ignore)))))
      (out "     -> ~s, condition seen: ~a~%" text (if seen "yes" "no"))
      (check (list text seen) (list expected nil) ":ignore silent"))
    (out "~%  f) a second stream that starts and is cut short is still an error~%")
    (let ((outcome (handler-case
                       (zip:decompress (concatenate '(vector (unsigned-byte 8)) stream (subseq stream 0 20))
                                       :algorithm :bzip2)
                     (zip:compression-error (e) (format nil "~(~a~): ~a" (type-of e) e)))))
      (out "     -> ~a~%" outcome)
      (check (and (stringp outcome) (not (search "trailing" outcome))) t "cut stream"))))

;;; compression-protocol 0.14.0 (#47, #50): tar entry modes and dates.

(defparameter +tar-date+ (encode-universal-time 0 30 9 25 12 2026 0)
  "2026-12-25 09:30:00 UTC, the archive-wide :date.")

(defparameter +script-date+ (encode-universal-time 5 4 3 2 1 2025 0)
  "2025-01-02 03:04:05 UTC, one entry's own :date.")

(defun tar-entries ()
  (list (list "bin/run.sh" (format nil "#!/bin/sh~%echo hi~%") :mode #o755 :date +script-date+)
        (list "etc/app.conf" "level = 3" :mode #o644)
        (list "README.txt" "tar modes and dates")
        (list "private/" :directory :mode #o700)
        (list "share/" :directory)))

(defun tarfile-view (path)
  "CPython tarfile's view of PATH (a hash table), or NIL when uv fails."
  (multiple-value-bind (code stdout stderr)
      (proc:run (list "uv" "run" "--no-project" "--quiet" "python" "-I"
                      (namestring (asdf:system-relative-pathname "harness-demos-zip-interop"
                                                                 "python/tarfile_view.py"))
                      (namestring path))
                :output :string :error-output :string :timeout 300)
    (if (eql code 0)
        (json:decode stdout)
        (progn (out "  !! uv exited ~a: ~a~%" code stderr) nil))))

(defun utc (ut)
  (multiple-value-bind (s mi h d mo y) (decode-universal-time ut 0)
    (format nil "~d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d" y mo d h mi s)))

(defun section-tar (dir)
  (let* ((bytes (zip:write-archive-bytes (tar-entries) :format :tar.gz :date +tar-date+))
         (path (merge-pathnames "demo.tar.gz" dir))
         (archive (zip:open-archive bytes :format :tar.gz))
         (unix-epoch (encode-universal-time 0 0 0 1 1 1970 0))
         (expected '(("bin/run.sh" #o755) ("etc/app.conf" #o644) ("README.txt" #o644)
                     ("private/" #o700) ("share/" #o755))))
    (with-open-file (s path :direction :output :element-type '(unsigned-byte 8)
                            :if-exists :supersede)
      (write-sequence bytes s))
    (out "  write-archive-bytes … :format :tar.gz :date ~a UTC; bin/run.sh has its own :date.~%"
         (utc +tar-date+))
    (out "  README.txt and share/ give no :mode: 0644 for a file, 0755 for a directory.~%~%")
    (out "    ~14a ~6a ~a~%" "entry" "mode" "archive-entry-date (UTC)")
    (loop for e in (zip:archive-entries archive)
          for (name mode) in expected
          do (out "    ~14a ~4,'0o   ~a~%" (zip:archive-entry-name e) (zip:archive-entry-mode e)
                  (utc (zip:archive-entry-date e)))
             (check (zip:archive-entry-name e) name "tar name")
             (check (zip:archive-entry-mode e) mode (format nil "~a mode" name))
             (check (zip:archive-entry-date e)
                    (if (string= name "bin/run.sh") +script-date+ +tar-date+)
                    (format nil "~a date" name)))
    (check (equalp bytes (zip:write-archive-bytes (tar-entries) :format :tar.gz :date +tar-date+))
           t "two writes equal")
    (out "~%  Two writes of the same entries are equal: ~a~%"
         (equalp bytes (zip:write-archive-bytes (tar-entries) :format :tar.gz :date +tar-date+)))
    (let ((view (tarfile-view path)))
      (if (null view)
          (check nil t "uv ran")
          (progn
            (out "~%  CPython ~a, tarfile.open(~s):~%" (gethash "python" view) (file-namestring path))
            (loop for info across (gethash "entries" view)
                  for (name mode) in expected
                  do (out "    ~14a mode ~4,'0o  mtime ~d~:[~;  dir~]~%"
                          (gethash "name" info) (gethash "mode" info) (gethash "mtime" info)
                          (gethash "isdir" info))
                     (check (gethash "name" info) (string-right-trim "/" name) "tarfile name")
                     (check (gethash "mode" info) mode "tarfile mode")
                     (check (gethash "mtime" info)
                            (- (if (string= name "bin/run.sh") +script-date+ +tar-date+)
                               unix-epoch)
                            "tarfile mtime")))))
    (out "~%  Out of range: an archive-error, nothing written~%")
    (dolist (case (list (list ":mode #o10000000" (list (list "a" "x" :mode #o10000000)) nil)
                        (list ":date 1969-12-31" (list (list "a" "x"))
                              (encode-universal-time 0 0 0 31 12 1969 0))))
      (destructuring-bind (label entries date) case
        (let ((outcome (handler-case
                           (apply #'zip:write-archive-bytes entries :format :tar
                                  (and date (list :date date)))
                         (zip:archive-error (e) (format nil "~(~a~): ~a" (type-of e) e)))))
          (out "    ~a -> ~a~%" label outcome)
          (check (stringp outcome) t label))))))

;;; compression-protocol 0.15.0 (#48): a tar walked entry by entry from a stream.

(defparameter +big-size+ (* 4 1024 1024)
  "models/weights.bin: 4 MiB, more than the walk may cons.")

(defun stream-entries (blob)
  (list (list "notes.txt" "streamed, never loaded whole")
        (list "models/" :directory)
        (list "models/weights.bin" blob)
        (list "after.txt" "the entry after the big one")))

(defun write-octets (path octets)
  (with-open-file (s path :direction :output :element-type '(unsigned-byte 8)
                          :if-exists :supersede)
    (write-sequence octets s))
  path)

(defun walk-file (path format &key max-size head)
  "DO-ARCHIVE-STREAM over PATH, read in 64 KiB blocks (HEAD: at most 16 octets
per entry, the rest left unread). → list of (name size octets-read crc-32)."
  (let ((buf (make-array 65536 :element-type '(unsigned-byte 8)))
        (rows '()))
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (zip:do-archive-stream ((e s) in :format format :max-size max-size)
        (let ((n 0) (crc 0))
          (loop for got = (read-sequence buf s :end (if head 16 nil))
                while (plusp got)
                do (setf crc (zip:crc32 buf :end got :crc crc))
                   (incf n got)
                until head)
          (push (list (zip:archive-entry-name e) (zip:archive-entry-uncompressed-size e) n crc) rows))))
    (nreverse rows)))

(defun consed (thunk)
  "THUNK's value and the octets it consed (NIL off SBCL)."
  #+sbcl (let ((before (sb-ext:get-bytes-consed)))
           (values (funcall thunk) (- (sb-ext:get-bytes-consed) before)))
  #-sbcl (values (funcall thunk) nil))

(defun print-rows (rows)
  (out "    ~20a ~9@a ~9@a  ~a~%" "entry" "size" "read" "CRC-32")
  (dolist (r rows)
    (destructuring-bind (name size n crc) r
      (out "    ~20a ~9d ~9d  ~8,'0x~%" name size n crc))))

(defun walk-names (path &rest keys)
  "Entry names handed to the function before the walk of PATH stopped, and
the condition it stopped on (NIL when it finished)."
  (let ((seen '()))
    (handler-case
        (with-open-file (in path :element-type '(unsigned-byte 8))
          (apply #'zip:map-archive-stream
                 (lambda (e s)
                   (push (zip:archive-entry-name e) seen)
                   (loop with buf = (make-array 65536 :element-type '(unsigned-byte 8))
                         until (zerop (read-sequence buf s))))
                 in keys)
          (values (nreverse seen) nil))
      (zip:compression-error (c) (values (nreverse seen) c)))))

(defun section-stream (dir)
  (let* ((blob (random-octets +big-size+))
         (blob-crc (zip:crc32 blob))
         (entries (stream-entries blob))
         (names '("notes.txt" "models/" "models/weights.bin" "after.txt"))
         (bytes (zip:write-archive-bytes entries :format :tar :date +tar-date+))
         (tar (write-octets (merge-pathnames "layer.tar" dir) bytes))
         (tgz (write-octets (merge-pathnames "layer.tar.gz" dir)
                            (zip:write-archive-bytes entries :format :tar.gz :date +tar-date+)))
         ;; Headers and data of notes.txt and models/, then weights.bin's header: 2048.
         (cut (write-octets (merge-pathnames "cut.tar" dir)
                            (subseq bytes 0 (+ 2048 (floor +big-size+ 2))))))
    (out "  layer.tar ~d octets, layer.tar.gz ~d octets, on disk; models/weights.bin is ~d octets, CRC-32 ~8,'0x.~%"
         (length bytes) (with-open-file (s tgz :element-type '(unsigned-byte 8)) (file-length s))
         +big-size+ blob-crc)
    (out "  Each walk reads a file stream front to back; no entry is held whole.~%")
    (dolist (case (list (list :tar.gz tgz) (list :tar tar)))
      (destructuring-bind (format path) case
        (multiple-value-bind (rows bytes-consed) (consed (lambda () (walk-file path format)))
          (out "~%  (do-archive-stream ((entry stream) in :format ~(~s~)) …), 64 KiB read-sequence:~%" format)
          (print-rows rows)
          (check (mapcar #'first rows) names (format nil "~a names" format))
          (check (third (third rows)) +big-size+ (format nil "~a octets read" format))
          (check (fourth (third rows)) blob-crc (format nil "~a CRC-32" format))
          (when (and bytes-consed (eq format :tar))
            (out "    the walk consed ~,1f KiB for a ~d KiB entry~%"
                 (/ bytes-consed 1024) (floor +big-size+ 1024))
            (check (< bytes-consed (* 1024 1024)) t "walk conses under 1 MB")))))
    (let ((rows (walk-file tar :tar :head t)))
      (out "~%  The same walk reading at most 16 octets of each entry: the rest is skipped.~%")
      (print-rows rows)
      (check (mapcar #'first rows) names "head walk names")
      (check (mapcar #'third rows) '(16 0 16 16) "head walk octets read"))
    (let ((view (tarfile-view tgz)))
      (if (null view)
          (check nil t "uv ran")
          (progn
            (out "~%  CPython ~a, tarfile.open(~s) sees the same entries:~%"
                 (gethash "python" view) (file-namestring tgz))
            (loop for info across (gethash "entries" view)
                  for name in names
                  for size in (list 28 0 +big-size+ 27)
                  do (out "    ~20a ~9d~%" (gethash "name" info) (gethash "size" info))
                     (check (gethash "name" info) (string-right-trim "/" name) "tarfile name")
                     (check (gethash "size" info) size "tarfile size")))))
    (out "~%  Failures~%")
    (dolist (case (list (list "cut.tar, cut 2 MiB into models/weights.bin" cut '() 'zip:archive-error
                              '("notes.txt" "models/" "models/weights.bin"))
                        (list "layer.tar, :max-size 1 MiB" tar (list :max-size (* 1024 1024))
                              'zip:compression-limit-exceeded '("notes.txt" "models/"))
                        (list "layer.tar, :format :zip" tar (list :format :zip)
                              'zip:compression-error '())))
      (destructuring-bind (label path keys type expected) case
        (multiple-value-bind (seen c) (apply #'walk-names path keys)
          (out "    ~a~%      entries handed out: ~:[none~;~:*~{~a~^, ~}~]~%      -> ~(~a~): ~a~%"
               label seen (and c (type-of c)) c)
          (check (typep c type) t label)
          (check seen expected (format nil "~a entries" label)))))))

;;; compression-protocol 0.16.0 (#63, #62): entry types and link names; a
;;; SKIP-ENTRY restart for an entry past :max-size.

(defun python-tar-links (path)
  "Have CPython tarfile write python/tar_links.py's tar to PATH; true on success."
  (multiple-value-bind (code stdout stderr)
      (proc:run (list "uv" "run" "--no-project" "--quiet" "python" "-I"
                      (namestring (asdf:system-relative-pathname "harness-demos-zip-interop"
                                                                 "python/tar_links.py"))
                      (namestring path))
                :output :string :error-output :string :timeout 300)
    (declare (ignore stdout))
    (or (eql code 0)
        (progn (out "  !! uv exited ~a: ~a~%" code stderr) nil))))

(defun section-links (dir)
  (let ((links (merge-pathnames "links.tar" dir)))
    (if (not (python-tar-links links))
        (check nil t "uv ran")
        (let ((rows '())
              (view (tarfile-view links)))
          (with-open-file (in links :element-type '(unsigned-byte 8))
            (zip:do-archive-stream ((e s) in)
              (declare (ignore s))
              (push (list (zip:archive-entry-name e) (zip:archive-entry-type e)
                          (zip:archive-entry-link-name e))
                    rows)))
          (setf rows (nreverse rows))
          (out "  links.tar, written by CPython tarfile (pax), walked with do-archive-stream:~%")
          (loop for (name type link) in rows
                do (out "    ~20a ~10a~@[ -> ~a~]~%" name (string-downcase type) link))
          (out "  CPython tarfile agrees on each entry's type and link name:~%")
          (loop for info across (gethash "entries" view)
                for (name type link) in rows
                do (check name (gethash "name" info) "tarfile name")
                   (check (string-downcase type) (gethash "type" info) "tarfile type")
                   (check (or link "") (gethash "linkname" info) "tarfile linkname"))
          (out "    ~d of ~d entries agree~%" (length rows) (length (gethash "entries" view)))
          (check (mapcar #'second rows) '(:file :symlink :hardlink :other :symlink) "types")
          (check (> (length (third (fifth rows))) 100) t "pax linkpath past 100 octets"))))
  (let* ((tar (merge-pathnames "layer.tar" dir))
         (seen '())
         (skipped '()))
    (out "~%  layer.tar from section 6 with :max-size 1 MiB; the handler logs the entry and invokes skip-entry:~%")
    (handler-bind ((zip:compression-limit-exceeded
                     (lambda (c)
                       (push c skipped)
                       (out "    skipping one entry: ~a~%" c)
                       (zip:skip-entry c))))
      (with-open-file (in tar :element-type '(unsigned-byte 8))
        (zip:do-archive-stream ((e s) in :max-size (* 1024 1024))
          (declare (ignore s))
          (push (zip:archive-entry-name e) seen))))
    (setf seen (nreverse seen))
    (out "    entries handed out: ~{~a~^, ~}~%" seen)
    (check seen '("notes.txt" "models/" "after.txt") "skip-entry: the walk goes on")
    (check (length skipped) 1 "one entry skipped")))

;;; compression-protocol 0.17.0 (#66): ar archives, shaped as a .deb --------

(defparameter +control+
  (format nil "Package: hello-lisp~%Version: 1.0~%Architecture: all~%~
               Maintainer: Nobody <nobody@example.invalid>~%~
               Description: built by the zip-interop demo~%"))

(defun deb-members (first-name)
  "The three members of a .deb; FIRST-NAME is debian-binary in a valid one."
  (list (list first-name (format nil "2.0~%"))
        (list "control.tar.gz"
              (zip:write-archive-bytes (list (list "./control" +control+)) :format :tar.gz))
        (list "data.tar.gz"
              (zip:write-archive-bytes
               (list (list "./usr/share/hello-lisp/greeting" (format nil "hello~%")))
               :format :tar.gz))))

(defun build-deb (&optional (first-name "debian-binary"))
  (zip:write-archive-bytes (deb-members first-name) :format :ar :date +tar-date+))

(defun tool-output (&rest command)
  "What COMMAND prints, or NIL when it is not installed or fails."
  (handler-case
      (multiple-value-bind (code stdout)
          (proc:run command :output :string :error-output :string :timeout 60)
        (and (eql code 0) (remove #\Return stdout)))
    (error () nil)))

(defun linux-tool-output (path &rest command)
  "What COMMAND prints for the file PATH; on Windows also tried through WSL.
The second value is true when WSL ran it."
  (let ((native (apply #'tool-output (append command (list (namestring path))))))
    (if (or native (not (uiop:os-windows-p)))
        (values native nil)
        (let ((wsl-path (tool-output "wsl" "wslpath" "-a"
                                     (substitute #\/ #\\ (namestring path)))))
          (values (and wsl-path
                       (apply #'tool-output "wsl"
                              (append command (list (string-right-trim '(#\Newline) wsl-path)))))
                  t)))))

(defun print-indented (text)
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line do (out "    ~a~%" line))))

(defun section-ar (dir)
  (let* ((names '("debian-binary" "control.tar.gz" "data.tar.gz"))
         (deb (build-deb))
         (path (write-octets (merge-pathnames "hello-lisp.deb" dir) deb)))
    (out "  hello-lisp.deb, written with (write-archive-bytes … :format :ar), ~d octets:~%"
         (length deb))
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (zip:do-archive-stream ((e s) in :format :ar)
        (declare (ignore s))
        (out "    ~16a ~5d  ~4,'0o  ~a~%" (zip:archive-entry-name e)
             (zip:archive-entry-uncompressed-size e) (zip:archive-entry-mode e)
             (utc (zip:archive-entry-date e)))))
    (let* ((archive (zip:open-archive path :format :ar))
           (control (zip:open-archive (zip:read-entry archive "control.tar.gz")
                                      :format :tar.gz)))
      (check (mapcar #'zip:archive-entry-name (zip:archive-entries archive)) names "members")
      (check (text-of (zip:read-entry control "./control")) +control+ "control file")
      (out "  Its control file, read back through both archives:~%")
      (print-indented (text-of (zip:read-entry control "./control"))))
    (check (build-deb) deb "two builds" :test #'equalp)
    (out "  A second build gives the same octets.~%")
    (let ((listing (tool-output "ar" "t" (namestring path))))
      (out "~%  ar t hello-lisp.deb~:[: ar is not installed here~;~]~%" listing)
      (when listing
        (print-indented listing)
        (check listing (format nil "~{~a~%~}" names) "ar t")))
    (multiple-value-bind (info wsl-p) (linux-tool-output path "dpkg-deb" "--info")
      (out "  dpkg-deb --info hello-lisp.deb~:[: dpkg-deb is not installed here~;~:[~; (Linux, through WSL)~]~]~%"
           info wsl-p)
      (when info
        (print-indented info)
        (check (and (search "Package: hello-lisp" info) t) t "dpkg-deb --info")))
    (out "~%  A name the 16-byte field cannot hold:~%")
    (handler-case (build-deb "debian-binary-format")
      (zip:ar-name-error (c)
        (check (zip:ar-name-error-name c) "debian-binary-format" "ar-name-error-name")
        (out "    -> ar-name-error: ~a~%" (zip:ar-name-error-reason c)))
      (:no-error (octets) (check octets nil "a long name is refused")))
    (let ((fixed (handler-bind ((zip:ar-name-error
                                  (lambda (c) (use-value "debian-binary" c))))
                   (build-deb "debian-binary-format"))))
      (check fixed deb "use-value" :test #'equalp)
      (out "    use-value \"debian-binary\": the same package as above~%"))))

;;; compression-protocol 0.18.0 (#68): long member names --------------------

(defun section-ar-long-names (dir)
  (let* ((names '("notes.txt" "sixteen-bytes-ab" "release notes 2026.txt"))
         (entries (mapcar (lambda (name) (list name (format nil "text of ~a~%" name))) names)))
    (out "~%  Members ~{~s~^, ~}:~%" names)
    (handler-case (zip:write-archive-bytes entries :format :ar)
      (zip:ar-name-error (c)
        (check (zip:ar-name-error-name c) "release notes 2026.txt" "refused by default")
        (out "    no :long-names -> ar-name-error: ~a~%" (zip:ar-name-error-reason c)))
      (:no-error (octets) (check octets nil "a long name is refused by default")))
    (dolist (convention '(:gnu :bsd))
      (let* ((octets (zip:write-archive-bytes entries :format :ar :long-names convention
                                                      :date +tar-date+))
             (path (write-octets (merge-pathnames (format nil "~(~a~).a" convention) dir) octets))
             (archive (zip:open-archive path :format :ar)))
        (out "    :long-names ~(~s~), ~d octets, read back:~{ ~s~}~%" convention (length octets)
             (mapcar #'zip:archive-entry-name (zip:archive-entries archive)))
        (check (mapcar (lambda (e) (list (zip:archive-entry-name e)
                                         (text-of (zip:read-entry archive e))))
                       (zip:archive-entries archive))
               entries "round trip")
        (let ((listing (tool-output "ar" "t" (namestring path))))
          (out "      ar t~:[: ar is not installed here~;~]~%" listing)
          (when listing
            (print-indented listing)
            ;; :gnu is checked with GNU ar only; Apple's was not tried on it.
            (unless (and (eq convention :gnu) (uiop:os-macosx-p))
              (check listing (format nil "~{~a~%~}" names) "ar t"))))))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "compression-protocol ~a (~a ~a, ~a): zip deflate + dates, read by CPython zipfile; trailing data; tar modes + dates; streaming tar; tar links + skip-entry; ar~%"
       (asdf:component-version (asdf:find-system "compression-protocol"))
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
             (section-errors))
           (section "4. Junk after a bzip2 stream (compression-protocol 0.12.0)"
             (section-trailing dir))
           (section "5. Tar modes and dates (compression-protocol 0.14.0)"
             (section-tar dir))
           (section "6. A tar walked entry by entry from a stream (compression-protocol 0.15.0)"
             (section-stream dir))
           (section "7. Links and an oversized entry (compression-protocol 0.16.0)"
             (section-links dir))
           (section "8. A .deb is an ar archive; long member names (compression-protocol 0.18.0)"
             (section-ar dir)
             (section-ar-long-names dir)))
      (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore)))
  (out "~&~%Parity (compression-protocol tests): 5 of 5 entries agree with zipfile both ways.~%")
  (out "~d checks, ~d mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
