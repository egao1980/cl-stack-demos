;;;; The fixtures every section uses: a scratch directory, a file-backed
;;;; store that needs it, and a counter. Each prints what it does.

(in-package #:harness-demos-fixtures)

(defvar *log* '()
  "Setup and teardown events, newest first.")

(defvar *serial* 0)

(defun say (control &rest args)
  (let ((line (apply #'format nil control args)))
    (push line *log*)
    (format t "  | ~a~%" line)))

(defun make-scratch-dir ()
  (let ((dir (uiop:ensure-directory-pathname
              (merge-pathnames (format nil "rove-fixtures-demo-~d-~d" (get-universal-time) (incf *serial*))
                               (uiop:temporary-directory)))))
    (ensure-directories-exist dir)
    dir))

(deffixture tmp-dir ()
  "A fresh scratch directory, deleted afterwards."
  (let ((dir (make-scratch-dir)))
    (say "setup    tmp-dir   ~a" (car (last (pathname-directory dir))))
    (yield dir)
    (uiop:delete-directory-tree dir :validate t)
    (say "teardown tmp-dir   ~a (exists: ~a)" (car (last (pathname-directory dir)))
         (and (probe-file dir) t))))

(deffixture store (tmp-dir)
  "A tiny file-backed key/value store inside TMP-DIR."
  (let ((file (merge-pathnames "store.sexp" tmp-dir)))
    (with-open-file (s file :direction :output :if-exists :supersede)
      (prin1 '() s))
    (say "setup    store     ~a" (file-namestring file))
    (yield file)
    (say "teardown store     ~a keys"
         (length (with-open-file (s file) (read s))))))

(deffixture counter ()
  (let ((n (incf *serial*)))
    (say "setup    counter   #~d" n)
    (yield n)
    (say "teardown counter   #~d" n)))

(deffixture two-level ()
  "Teardown in two levels: the inner one fails, the outer one still runs."
  (let ((n (incf *serial*)))
    (say "setup    two-level #~d" n)
    (yield n)
    (say "teardown two-level #~d, inner level: fails" n)
    (error "the inner teardown level failed"))
  (say "teardown two-level outer level"))

(defun store-put (file key value)
  (let ((data (with-open-file (s file) (read s))))
    (with-open-file (s file :direction :output :if-exists :supersede)
      (prin1 (acons key value data) s))
    value))

(defun store-get (file key)
  (cdr (assoc key (with-open-file (s file) (read s)))))
