(in-package #:harness-demos-tls-handshake)

;;; Output, checks, temporary files.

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

(defvar *known-bugs* '())

(defun known-bug (issue label fixed-p)
  "A check for a filed bug: [ok] once it is fixed, else the issue."
  (if fixed-p
      (check (format nil "~a (~a fixed)" label issue) t)
      (progn (pushnew issue *known-bugs* :test #'string=)
        (note "[known bug ~a] ~a: not so" issue label))))

(defvar *tmp* nil "This run's temporary directory (PKI files).")

(defun tmp-file (name) (namestring (merge-pathnames name *tmp*)))

(defun save (name data)
  "Write DATA (a string) to <tmp>/NAME. → the namestring."
  (let ((path (tmp-file name)))
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string data out))
    path))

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

(defun one-line (text)
  "TEXT with its whitespace runs as single spaces."
  (format nil "~{~a~^ ~}"
          (remove "" (uiop:split-string (princ-to-string text)
                                        :separator '(#\Newline #\Tab #\Space))
                  :test #'string=)))

(defun describe-condition (c)
  "C on one line; cl+ssl's OpenSSL dump (handle address, error queue) becomes
its reason only, so runs compare."
  (let* ((flat (one-line (format nil "~s: ~a" (type-of c) c)))
         (dump (search " on handle " flat))
         (routines (search "SSL routines:" flat :from-end t)))
    (scrub
     (if (and dump routines)
         (let* ((rest (subseq flat (+ routines (length "SSL routines:"))))
                (reason (subseq rest (1+ (or (position #\: rest) -1)))))
           (format nil "~a; OpenSSL: ~a" (subseq flat 0 dump)
                   (subseq reason 0 (or (position #\: reason) (length reason)))))
         flat))))

(defun octets (string)
  "STRING (ASCII) as octets."
  (map '(vector (unsigned-byte 8)) #'char-code string))

(defun text (octets &optional (end (length octets)))
  (map 'string #'code-char (subseq octets 0 end)))

(defun fingerprint (der)
  "SHA-256 of DER as AB:CD:… (openssl x509 -fingerprint -sha256 style)."
  (format nil "~{~2,'0X~^:~}" (coerce (cp:digest der :algorithm :sha256) 'list)))

(defun version-of (name)
  (or (ignore-errors (asdf:component-version (asdf:find-system name))) "?"))
