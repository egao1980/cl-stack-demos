(in-package #:harness-demos-dns)

;;; Output, checks, timing, octets.

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title "")
  (finish-output))

(defun section (title)
  (format t "~&~%-- ~a~%" title)
  (finish-output))

(defun note (fmt &rest args)
  (format t "~&  ~?~%" fmt args)
  (finish-output))

(defvar *checks* 0)
(defvar *failures* '())

(defun check (label ok)
  "Count and print one check."
  (incf *checks*)
  (unless ok (push label *failures*))
  (note "[~:[FAIL~;ok~]] ~a" ok label)
  ok)

(defun now ()
  (/ (float (get-internal-real-time) 1d0) internal-time-units-per-second))

(defmacro timed (&body body)
  "→ (values result-or-condition seconds). A DNS-ERROR is returned, not signalled."
  (let ((start (gensym)))
    `(let ((,start (now)))
       (let ((result (handler-case (progn ,@body) (dns-error (e) e))))
         (values result (- (now) ,start))))))

(defun describe-condition (c)
  (format nil "~a: ~a" (type-of c) c))

(defun texts (records) (mapcar #'rdata-text records))

(defun hex-lines (octets)
  "OCTETS as hex dump lines, 16 per line, with offsets."
  (loop for start from 0 below (length octets) by 16
        collect (format nil "~4,'0x  ~{~2,'0x~^ ~}" start
                        (coerce (subseq octets start (min (length octets) (+ start 16))) 'list))))

(defun hex-string (octets)
  (format nil "~(~{~2,'0x~}~)" (coerce octets 'list)))

(defun parse-hex (string)
  (let ((v (make-array (floor (length string) 2) :element-type '(unsigned-byte 8))))
    (dotimes (i (length v) v)
      (setf (aref v i) (parse-integer string :start (* 2 i) :end (+ 2 (* 2 i)) :radix 16)))))

(defun lines (text)
  (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))

(defvar *known-bugs* '())

(defun known-bug (issue label fixed-p)
  "A check for a filed bug: prints [ok] once it is fixed, else the issue."
  (if fixed-p
      (check (format nil "~a (~a fixed)" label issue) t)
      (progn (pushnew issue *known-bugs* :test #'string=)
             (note "[known bug ~a] ~a: not so" issue label))))
