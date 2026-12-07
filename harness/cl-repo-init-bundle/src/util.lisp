;;;; Output, checks, places and the subprocess helpers. Every cl-repo call
;;;; runs the installed client (`cl-repo` on PATH) as a subprocess, in a temp
;;;; directory, with a fresh store (XDG_DATA_HOME under the run's root).

(in-package #:harness-demos-cl-repo-init-bundle)

;;; Output and checks ----------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Those that differed.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun banner (title)
  (out "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (ok label)
  "Count one check and print it. Returns OK."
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
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" (scrub (princ-to-string c)) (type-of c))))
     (finish-output)))

;;; Places ---------------------------------------------------------------------

(defvar *root* nil "This run's scratch directory (printed as <tmp>).")
(defvar *data* nil "XDG_DATA_HOME of every cl-repo call: the store is <data>/cl-repository/.")
(defvar *cl-repo* nil "The cl-repo launcher on PATH.")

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
  "TEXT with the run's root replaced by <tmp>/ and the home by ~/ (each also
   in its /private form)."
  (let ((text text))
    (loop for (dir . name) in (list (cons *root* "<tmp>/")
                                    (cons (user-homedir-pathname) "~/"))
          when dir
            do (let* ((plain (native dir))
                      (true (ignore-errors (native (truename dir))))
                      (forms (remove-duplicates
                              (remove nil (list true plain
                                                (and (uiop:string-prefix-p "/private/" plain)
                                                     (subseq plain 8))
                                                (and true (uiop:string-prefix-p "/private/" true)
                                                     (subseq true 8))))
                              :test #'string=)))
                 ;; longest first: /private/x before /x
                 (dolist (form (sort forms #'> :key #'length))
                   (setf text (replace-all text form name)))))
    text))

(defun strip-ansi (text)
  "TEXT without ANSI escape sequences (Rove's colours)."
  (with-output-to-string (s)
    (loop with i = 0 and n = (length text)
          while (< i n)
          do (let ((c (char text i)))
               (if (and (char= c (code-char 27)) (< (1+ i) n) (char= (char text (1+ i)) #\[))
                   (let ((end (position-if #'alpha-char-p text :start (+ i 2))))
                     (setf i (if end (1+ end) n)))
                   (progn (write-char c s) (incf i)))))))

(defun text-lines (text)
  (if (zerop (length text))
      '()
      (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline))))

(defun fresh-dir (name)
  "A new empty directory <root>/NAME/."
  (let ((dir (merge-pathnames (format nil "~a/" name) *root*)))
    (when (probe-file dir)
      (uiop:delete-directory-tree dir :validate t))
    (ensure-directories-exist dir)
    dir))

(defun write-file (pathname text)
  (ensure-directories-exist pathname)
  (with-open-file (s pathname :direction :output :if-exists :supersede
                              :external-format :utf-8)
    (write-string text s))
  pathname)

(defun read-file (pathname)
  (uiop:read-file-string pathname :external-format :utf-8))

(defun file-size (pathname)
  (with-open-file (s pathname :element-type '(unsigned-byte 8))
    (file-length s)))

(defun megabytes (bytes)
  (/ bytes 1048576.0))

;;; Trees ----------------------------------------------------------------------

(defun tree-files (dir)
  "Every file under DIR, relative namestrings, sorted. Dot files and
   directories included."
  (let ((dir (uiop:ensure-directory-pathname (truename dir)))
        (files '()))
    (labels ((walk (d)
               (dolist (f (uiop:directory-files d))
                 (push (enough-namestring f dir) files))
               (dolist (sub (uiop:subdirectories d))
                 (walk sub))))
      (walk dir))
    (sort files #'string<)))

(defun tree-size (dir)
  (reduce #'+ (tree-files dir)
          :key (lambda (f) (file-size (merge-pathnames f (truename dir))))))

(defun show-tree (dir &key (indent "    ") sizes)
  "Print the files under DIR, with their sizes when SIZES."
  (dolist (f (tree-files dir))
    (if sizes
        (let ((bytes (file-size (merge-pathnames f (truename dir)))))
          (out "~a~a~40t~:[~,1f MB~;~*~:d bytes~]~%" indent f (< bytes 1000000)
               (megabytes bytes) bytes))
        (out "~a~a~%" indent f))))

(defun show-file (pathname &key (indent "    | ") (max 60))
  "Print PATHNAME's lines, at most MAX."
  (let ((lines (text-lines (read-file pathname))))
    (loop for line in lines
          for i from 0 below max
          do (out "~a~a~%" indent (scrub line)))
    (when (> (length lines) max)
      (out "~a… ~d more lines~%" indent (- (length lines) max)))))

(defun snapshot (dir)
  "(file . contents) for every file under DIR."
  (mapcar (lambda (f) (cons f (read-file (merge-pathnames f (truename dir)))))
          (tree-files dir)))

;;; Subprocesses ---------------------------------------------------------------

(defparameter +unset+
  '("CL_SOURCE_REGISTRY" "ASDF_OUTPUT_TRANSLATIONS" "CL_REPOSITORY_CLIENT_DIR"
    "CL_REPOSITORY_DEST" "SBCL_HOME" "SBCL_SOURCE_ROOT" "ROS_OPTS"
    "CL_STACK_SSL_STAGED_SSL_CERT_FILE" "CL_STACK_SSL_STAGED_SSL_CERT_DIR"
    "SSL_CERT_FILE" "SSL_CERT_DIR")
  "What `cl-repo run` set for this image: a child cl-repo starts as a user's
   shell would, without them.")

(defun cl-repo-env (&optional extra)
  (append extra
          (mapcar (lambda (name) (cons name nil)) +unset+)
          (list (cons "XDG_DATA_HOME" (native *data*))
                (cons "CL_REPO_VERBOSE" nil))))

(defun seconds-since (start)
  (/ (float (- (get-internal-real-time) start) 1d0) internal-time-units-per-second))

(defun run-program (argv &key directory env (env-mode :merge) (timeout 1800))
  "Run ARGV → (values exit-code stdout stderr seconds), strings scrubbed."
  (let ((start (get-internal-real-time)))
    (multiple-value-bind (code stdout stderr)
        (proc:run argv :directory directory :env env :env-mode env-mode
                       :input nil :output :string :error-output :string
                       :timeout timeout)
      (values code (scrub (strip-ansi stdout)) (scrub (strip-ansi stderr))
              (seconds-since start)))))

(defun cl-repo (directory &rest args)
  "Run `cl-repo ARGS` in DIRECTORY with the run's store → (values exit-code
   output seconds); stdout then stderr in one string."
  (multiple-value-bind (code stdout stderr seconds)
      (run-program (cons (native *cl-repo*) args)
                   :directory directory :env (cl-repo-env))
    (values code (concatenate 'string stdout (string #\Newline) stderr) seconds)))

(defparameter +noise+
  '("WARNING: System definition file" ";;; Computing Hangul" "  Recorded file manifest"
    "Pulling " "  Symlink " "Installed " "Installing ")
  "Line starts not worth printing: the trivial-garbage .asd warning
   (cl-repository#297), SBCL building its Unicode names, download lines.")

(defun shown-line-p (line)
  (and (plusp (length (string-trim " " line)))
       (or (not (uiop:string-prefix-p ";" line))
           (uiop:string-prefix-p "; cl-repo" line))
       (notany (lambda (n) (uiop:string-prefix-p n line)) +noise+)))

(defun shell-word (word)
  (if (and (plusp (length word))
           (every (lambda (c) (or (alphanumericp c) (find c "-_./:=+@,~<>"))) word))
      word
      (format nil "'~a'" (replace-all word "'" "'\\''"))))

(defun show-output (output &key (max 16) (indent "    ") (filter #'shown-line-p))
  (let* ((lines (remove-if-not filter (text-lines output)))
         (shown (subseq lines 0 (min max (length lines)))))
    (dolist (line shown) (out "~a~a~%" indent line))
    (when (> (length lines) max)
      (out "~a… ~d more lines~%" indent (- (length lines) max)))))

(defun run-step (directory args &key (max 16) (filter #'shown-line-p))
  "Run cl-repo ARGS in DIRECTORY and print the command, its output and exit
   code → (values code output seconds)."
  (multiple-value-bind (code output seconds) (apply #'cl-repo directory args)
    (out "~&  $ cl-repo~{ ~a~}~%" (mapcar #'shell-word args))
    (show-output output :max max :filter filter)
    (out "    [exit ~a, ~,1f s]~%" code seconds)
    (values code output seconds)))

(defun find-cl-repo ()
  "The cl-repo launcher: HARNESS_CL_REPO, else the first on PATH, else
   ~/.local/bin/cl-repo."
  (or (uiop:getenvp "HARNESS_CL_REPO")
      (loop for dir in (uiop:split-string (or (uiop:getenv "PATH") "") :separator ":")
            for file = (and (plusp (length dir))
                            (probe-file (merge-pathnames "cl-repo" (uiop:ensure-directory-pathname dir))))
            when file return file)
      (merge-pathnames ".local/bin/cl-repo" (user-homedir-pathname))))

(defun median (numbers)
  (let ((sorted (sort (copy-list numbers) #'<)))
    (nth (floor (length sorted) 2) sorted)))

(defun time-runs (argv &key (n 5) directory env (env-mode :merge))
  "Run ARGV N times → (values median-seconds first-seconds last-code last-stdout)."
  (let ((times '()) code stdout)
    (dotimes (i n)
      (multiple-value-bind (c o e s) (run-program argv :directory directory :env env
                                                       :env-mode env-mode :timeout 120)
        (declare (ignore e))
        (setf code c stdout o)
        (push s times)))
    (setf times (nreverse times))
    (values (median times) (first times) code stdout)))

(defun clean-env (&optional extra)
  "A minimal environment for running a bundle on \"another machine\": PATH
   with the OS directories only, HOME an empty directory, nothing else."
  (append extra
          (list (cons "PATH" "/usr/bin:/bin:/usr/sbin:/sbin")
                (cons "HOME" (native (fresh-dir "elsewhere-home")))
                (cons "LANG" "C.UTF-8"))))

(defun rename-directory (from to)
  "Rename directory FROM to TO (both directory pathnames)."
  (flet ((file-form (dir)
           (uiop:parse-native-namestring (string-right-trim "/" (native dir)))))
    (rename-file (file-form from) (file-form to))))

(defmacro with-store-hidden ((&key (note t)) &body body)
  "Run BODY with the run's store renamed away: nothing at <data>/ while
   BODY runs, restored afterwards."
  (let ((hidden (gensym "HIDDEN")))
    `(let ((,hidden (merge-pathnames "data-hidden/" *root*)))
       (rename-directory *data* ,hidden)
       (when ,note
         (out "  (store hidden: ~a renamed to ~a; ~a exists: ~:[no~;yes~])~%"
              (scrub (native *data*)) (scrub (native ,hidden))
              (scrub (native *data*)) (probe-file *data*)))
       (unwind-protect (progn ,@body)
         (rename-directory ,hidden *data*)))))
