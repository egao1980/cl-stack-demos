(in-package #:harness-demos-private-dns)

;;; Output, checks, timing, temporary files.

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
(defvar *known-bugs* '())

(defun check (label ok)
  "Count and print one check."
  (incf *checks*)
  (unless ok (push label *failures*))
  (note "[~:[FAIL~;ok~]] ~a" ok label)
  ok)

(defun known-bug (issue label fixed-p)
  "A check for a filed bug: [ok] once it is fixed, else the issue."
  (if fixed-p
      (check (format nil "~a (~a fixed)" label issue) t)
      (progn (pushnew issue *known-bugs* :test #'string=)
             (note "[known bug ~a] ~a: not so" issue label))))

(defun now ()
  (/ (float (get-internal-real-time) 1d0) internal-time-units-per-second))

(defmacro timed (&body body)
  "→ (values result-or-condition seconds). A DNS-ERROR is returned, not signalled."
  (let ((start (gensym)))
    `(let ((,start (now)))
       (let ((result (handler-case (progn ,@body) (dns-error (e) e))))
         (values result (- (now) ,start))))))

(defvar *tmp* nil "This run's temporary directory (PKI files).")

(defun tmp-file (name) (namestring (merge-pathnames name *tmp*)))

(defun scrub (text)
  "TEXT with the temporary directory as <tmp>/ and the home directory as ~."
  (let ((text (princ-to-string text)))
    (flet ((swap (from to)
             (loop for at = (search from text)
                   while at
                   do (setf text (concatenate 'string (subseq text 0 at) to
                                              (subseq text (+ at (length from))))))))
      (when *tmp* (swap (namestring *tmp*) "<tmp>/"))
      (swap (namestring (user-homedir-pathname)) "~/"))
    text))

(defun short-text (text)
  "TEXT on one line; an OpenSSL error queue dump becomes its reason only."
  (let* ((flat (format nil "~{~a~^ ~}" (remove "" (uiop:split-string text :separator '(#\Newline #\Tab #\Space))
                                               :test #'string=)))
         (dump (search "A failure in the SSL library" flat))
         (routines (search "SSL routines:" flat :from-end t)))
    (if (and dump routines)
        (let* ((rest (subseq flat (+ routines (length "SSL routines:"))))
               (reason (subseq rest (1+ (or (position #\: rest) -1)))))
          (format nil "~aOpenSSL: ~a" (subseq flat 0 dump)
                  (string-right-trim ") " (subseq reason 0 (or (position #\: reason) (length reason))))))
        flat)))

(defun describe-condition (c)
  (scrub (short-text (format nil "~(~a~): ~a" (type-of c) c))))

(defun save (name data)
  "Write DATA (a string) to <tmp>/NAME. → the namestring."
  (let ((path (tmp-file name)))
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string data out))
    path))

(defun addr (a) (ip-protocol:ip-string a))

(defun texts (records) (mapcar #'rdata-text records))

(defun lines (text)
  (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))

(defun version-of (name)
  (or (ignore-errors (asdf:component-version (asdf:find-system name))) "?"))

(defun free-port ()
  "A TCP port on 127.0.0.1 nobody listens on (opened, then closed)."
  (let ((l (ios:socket-listen "127.0.0.1" 0)))
    (prog1 (ios:socket-listener-port l) (ios:close-listener l))))
