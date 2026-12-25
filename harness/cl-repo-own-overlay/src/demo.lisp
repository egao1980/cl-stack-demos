;;;; cl-repository#506: `cl-repo sync` and `cl-repo test` in a clean clone of
;;;; a system with native libraries copy that system's own published natives
;;;; (native/, grovel-cache/) into the checkout. The subject is a fresh clone
;;;; of cl-stack-snappy, run with the installed cl-repo. RUN-DEMOS returns NIL
;;;; when a check fails or a section stops on an error.

(in-package #:harness-demos-cl-repo-own-overlay)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())
(defvar *root* nil "This run's scratch directory (printed as <tmp>).")

(defparameter +repo-url+ "https://github.com/egao1980/cl-stack-snappy.git")
(defparameter +system+ "cl-stack-snappy")

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun banner (title)
  (out "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (ok label)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (out "  ~:[!! FAILED~;ok~]  ~a~%" ok label)
  ok)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

;;; Paths and text ---------------------------------------------------------------

(defun native (pathname)
  (uiop:native-namestring pathname))

(defun replace-all (text old new)
  (if (or (null old) (zerop (length old)))
      text
      (with-output-to-string (s)
        (loop with start = 0
              for at = (search old text :start2 start)
              do (write-string text s :start start :end (or at (length text)))
                 (if at
                     (progn (write-string new s) (setf start (+ at (length old))))
                     (return))))))

(defun scrub (text)
  "TEXT with the scratch root as <tmp>/ and the home as ~/."
  (let ((text text))
    (loop for (dir . name) in (list (cons *root* "<tmp>/")
                                    (cons (user-homedir-pathname) "~/"))
          when dir
            do (dolist (form (remove-duplicates
                              (remove nil (list (ignore-errors (native (truename dir)))
                                                (native dir)))
                              :test #'string=))
                 (setf text (replace-all text form name))))
    text))

(defun text-lines (text)
  (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))

(defparameter +markers+
  '("; cl-repo: cl-stack-snappy" "Unhandled" "Native library" "WARNING" "Warning"
    "has no published" "Error:" "tests:" "passed")
  "A line of cl-repo's output is shown when it holds one of these.")

(defun shown-line-p (line)
  (and (notany (lambda (p) (uiop:string-prefix-p p line)) '("; compiling" "; wrote"))
       (let ((colon (position #\: line)))
         (not (and colon (plusp colon)
                   (every #'digit-char-p (string-trim " " (subseq line 0 colon))))))
       (some (lambda (m) (search m line)) +markers+)))

(defun show (output)
  (dolist (line (text-lines output))
    (when (shown-line-p line)
      (let ((log (search "  log: " line)))
        (out "    | ~a~%" (string-right-trim " " (if log (subseq line 0 log) line)))))))

(defun run (directory &rest args)
  "Run ARGS in DIRECTORY, stderr into stdout → (values exit-code output)."
  (multiple-value-bind (code output)
      (proc:run (list* "/bin/sh" "-c" "exec \"$@\" </dev/null 2>&1" "sh" args)
                :directory directory :output :string :error-output :string
                :timeout 1800)
    (values code (scrub (or output "")))))

(defun cl-repo (directory &rest args)
  (out "~&  $ cl-repo~{ ~a~}~%" args)
  (multiple-value-bind (code output) (apply #'run directory "cl-repo" args)
    (show output)
    (out "    exit ~a~%" code)
    (values code output)))

(defun fresh-clone (name)
  "A shallow clone of cl-stack-snappy's main under <tmp>/NAME/."
  (let ((dir (merge-pathnames (format nil "~a/" name) *root*)))
    (run *root* "git" "clone" "-q" "--depth" "1" +repo-url+ name)
    (out "~&  clean clone of cl-stack-snappy in <tmp>/~a/~%" name)
    dir))

(defun asd-file (dir)
  (merge-pathnames (format nil "~a.asd" +system+) dir))

(defun native-files (dir)
  (let ((ndir (merge-pathnames "native/" dir)))
    (and (uiop:directory-exists-p ndir)
         (sort (mapcar #'file-namestring (uiop:directory-files ndir)) #'string<))))

(defun read-marker (dir)
  (let ((file (probe-file (merge-pathnames own:+own-overlay-marker+ dir))))
    (and file
         (with-standard-io-syntax
           (let ((*read-eval* nil))
             (with-open-file (in file) (read in nil)))))))

(defun untracked (dir)
  (multiple-value-bind (code output) (run dir "git" "status" "--porcelain")
    (declare (ignore code))
    (remove "" (text-lines output) :test #'string=)))

;;; Sections ---------------------------------------------------------------------

(defvar *published-dir* nil "The installed published tree, from section 2's marker.")

(defun section-off ()
  (section "1. A clean clone with --no-own-overlay: the test cannot start"
    (let ((dir (fresh-clone "off")))
      (multiple-value-bind (code output) (cl-repo dir "test" "--no-own-overlay")
        (check (not (eql code 0)) "cl-repo test fails")
        (check (search "NATIVE-LIBRARY-NOT-FOUND" output)
               "with ASDF-NATIVE:NATIVE-LIBRARY-NOT-FOUND for snappy")
        (check (null (native-files dir)) "the checkout has no native/")))))

(defun section-on ()
  (section "2. A clean clone, default: its published natives are copied, the test runs"
    (let ((dir (fresh-clone "on")))
      (multiple-value-bind (code output) (cl-repo dir "test")
        (check (eql code 0) "cl-repo test passes")
        (check (search "of its published overlay written" output)
               "a cl-repo: line names the files written")
        (out "  native/: ~{~a~^, ~}~%" (native-files dir))
        (check (member "libsnappy.dylib" (native-files dir) :test #'string=)
               "native/libsnappy.dylib is in the checkout")
        (let ((marker (read-marker dir)))
          (out "  ~a: ~a~%" own:+own-overlay-marker+
               (scrub (write-to-string marker :pretty nil)))
          (setf *published-dir* (getf marker :from))
          (check (equal (getf marker :files)
                        (mapcar (lambda (f) (format nil "native/~a" f)) (native-files dir)))
                 "the marker lists exactly the files written"))
        (let ((status (untracked dir)))
          ;; cl-repo.lock is the sync's own (it re-locks the dependencies)
          (out "  git status --porcelain: ~{~a~^; ~}~%" status)
          (check (equal (remove " M cl-repo.lock" status :test #'string=)
                        '("?? .cl-repo-own-overlay.sexp" "?? native/"))
                 "sources untouched: besides the lock, only the marker and native/ are new"))
        (multiple-value-bind (code2 output2) (cl-repo dir "sync")
          (check (and (eql code2 0) (not (search "written" output2)))
                 "a second sync writes nothing"))))))

(defun section-keep ()
  (section "3. A file the checkout already has is never overwritten"
    (let* ((dir (fresh-clone "keep"))
           (mine (merge-pathnames "native/libsnappy.dylib" dir)))
      (ensure-directories-exist mine)
      (with-open-file (s mine :direction :output) (write-string "mine" s))
      (multiple-value-bind (code output) (cl-repo dir "sync")
        (declare (ignore output))
        (check (eql code 0) "cl-repo sync passes")
        (check (string= "mine" (uiop:read-file-string mine))
               "native/libsnappy.dylib still holds the checkout's own bytes")
        (check (not (member "native/libsnappy.dylib" (getf (read-marker dir) :files)
                            :test #'string=))
               "and the marker does not list it")))))

(defun section-unpublished ()
  (section "4. Failure path: the checkout's version is not published"
    (let* ((dir (fresh-clone "unpublished"))
           (asd (asd-file dir))
           (text (uiop:read-file-string asd))
           (at (search ":version \"" text))
           (end (position #\" text :start (+ at 10))))
      (out "  .asd :version ~a changed to \"9.9.9\"~%" (subseq text (+ at 9) (1+ end)))
      (with-open-file (s asd :direction :output :if-exists :supersede)
        (write-string (concatenate 'string (subseq text 0 (+ at 9)) "\"9.9.9\""
                                   (subseq text (1+ end)))
                      s))
      (multiple-value-bind (code output) (cl-repo dir "sync")
        (check (eql code 0) "cl-repo sync goes on (exit 0)")
        (check (search "9.9.9 has no published native libraries" output)
               "it warns: no published natives of 9.9.9 (no fallback to 1.3.1.5)")
        (check (null (native-files dir)) "nothing written")))))

(defun section-api ()
  (section "5. In Lisp: supply-own-overlay, own-overlay-unavailable and muffle-warning"
    (let ((dir (fresh-clone "api"))
          (asked '())
          (caught nil))
      (check (own:own-overlay-wanted-p (asd-file dir))
             "own-overlay-wanted-p: cl-stack-snappy.asd has :native-library")
      (check (not (own:own-overlay-wanted-p
                   (asdf:system-source-file "harness-demos-cl-repo-own-overlay")))
             "and this demo's .asd has none")
      ;; INSTALL finds nothing: the warning, handled with its restart
      (let ((written
              (handler-bind ((own:own-overlay-unavailable
                               (lambda (w)
                                 (setf caught (list (own:own-overlay-unavailable-system w)
                                                    (own:own-overlay-unavailable-version w)))
                                 (out "  warning: ~a~%  → invoke-restart muffle-warning~%" w)
                                 (muffle-warning w))))
                (own:supply-own-overlay dir +system+
                                        :install (lambda (name version)
                                                   (push (list name version) asked)
                                                   nil)))))
        (out "  install asked for ~s~%" (first asked))
        (check (equal caught (first asked)) "the condition names that system and version")
        (check (null written) "supply-own-overlay returns NIL, writes nothing"))
      ;; INSTALL returns the published tree section 2 used
      (when *published-dir*
        (let ((written (own:supply-own-overlay dir +system+
                                               :install (lambda (name version)
                                                          (declare (ignore name version))
                                                          (pathname *published-dir*)))))
          (out "  written: ~s~%" written)
          (check (equal written (getf (read-marker dir) :files))
                 "with the published tree it copies native/ and records it"))))))

(defun run-demos ()
  "Run every section; T when all checks held."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*root* (uiop:ensure-directory-pathname
                 (uiop:with-temporary-file (:pathname p :keep nil) (native p)))))
    (ensure-directories-exist *root*)
    (unwind-protect
         (progn
           (multiple-value-bind (code output) (run *root* "cl-repo" "--version")
             (declare (ignore code))
             (out "~&~a on ~a ~a~%" (string-trim '(#\Newline) output)
                  (lisp-implementation-type) (lisp-implementation-version)))
           (section-off)
           (section-on)
           (section-keep)
           (section-unpublished)
           (section-api))
      (uiop:delete-directory-tree *root* :validate t :if-does-not-exist :ignore))
    (out "~&~%~d checks, ~d failed; sections stopped: ~:[none~;~:*~{~a~^, ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (and (zerop *mismatches*) (null *failed-sections*))))
