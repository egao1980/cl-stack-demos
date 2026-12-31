(defpackage #:harness-demos-cli-facade
  (:use #:cl)
  (:local-nicknames (#:counter #:harness-demos-cli-facade/counter))
  (:export #:run-demos))
(in-package #:harness-demos-cli-facade)

;;; Runs `counter' (counter.lisp) the way a person would: a command line in,
;;; standard output, standard error and an exit code out. First in this image
;;; through CL-STACK-CLI:RUN-APP, then as a real process.

(defun section (title)
  (format t "~%== ~a~%" title))

(defun mask-time (line)
  "LINE with a leading log timestamp replaced, so two runs print the same."
  (let ((space (position #\Space line)))
    (if (and space (plusp (length line)) (digit-char-p (char line 0))
             (find #\T line :end space))
        (concatenate 'string "<time>" (subseq line space))
        line)))

(defun lines (string)
  (remove "" (mapcar (lambda (line) (string-right-trim '(#\Return) line))
                     (uiop:split-string string :separator '(#\Newline)))
          :test #'string=))

(defun show (argv out err code)
  (format t "$ counter~{ ~a~}~%" argv)
  (dolist (line (lines out)) (format t "  ~a~%" line))
  (dolist (line (lines err)) (format t "  [stderr] ~a~%" (mask-time line)))
  (format t "  [exit ~d]~%" code)
  code)

(defun counter (&rest argv)
  "Run counter on ARGV in this image and print what a terminal would show."
  (let* ((out (make-string-output-stream))
         (err (make-string-output-stream))
         (code (let ((*standard-output* out) (*error-output* err))
                 (cl-stack-cli:run-app (counter:make-app) :argv argv))))
    (show argv (get-output-stream-string out) (get-output-stream-string err) code)))

(defmacro with-environment-variable ((name value) &body body)
  `(progn
     (setf (stack-process:environment-variable ,name) ,value)
     (format t "(setf (stack-process:environment-variable ~s) ~s)~%" ,name ,value)
     (unwind-protect (progn ,@body)
       (stack-process:unset-environment-variable ,name))))

(defun loaded-version (name)
  (let ((system (asdf:registered-system name)))
    (and system (asdf:component-loaded-p system) (asdf:component-version system))))

(defun demo-what-came-with-it ()
  (section "1. One dependency: (asdf:load-system \"cl-stack-cli\")")
  (dolist (name '("cl-stack-cli" "process-protocol" "process-backend-uiop" "log-protocol"
                  "cl-stack-config" "toml-backend-tomlet" "cli-protocol"
                  "cli-backend-clingon" "cl-stack-pathlib"))
    (format t "  ~22a ~a~%" name (or (loaded-version name) "not loaded")))
  (dolist (name '("http-protocol" "cl-stack-http" "log4cl"))
    (format t "  ~22a ~a~%" name (if (loaded-version name) "LOADED" "not loaded (opt-in)")))
  (format t "(cl-stack-cli:backends)~%")
  (loop for (concern backend) on (cl-stack-cli:backends) by #'cddr
        do (format t "  ~(~10s~) ~(~a~)~%" concern (and backend (type-of backend)))))

(defun demo-arguments ()
  (section "2. Arguments and a subcommand (cli-protocol on clingon)")
  (counter "--help")
  (counter "count" "--unit" "words" "poem.txt" "list.txt")
  (format t "The PowerShell spelling of the same option:~%")
  (counter "count" "-Unit" "chars" "poem.txt"))

(defun demo-configuration ()
  (section "3. A config value from a file and from the environment (cl-stack-config)")
  (format t "counter.toml: unit = \"words\"~%")
  (counter "count" "--config" "counter.toml" "poem.txt")
  (with-environment-variable ("COUNTER_UNIT" "chars")
    (counter "count" "--config" "counter.toml" "poem.txt")))

(defun demo-logging ()
  (section "4. Log lines on standard error (log-protocol's stream backend)")
  (format t "The default level is warn: nothing is logged above. With --log-level:~%")
  (counter "--log-level" "info" "count" "poem.txt")
  (with-environment-variable ("COUNTER_LOG_LEVEL" "info")
    (counter "count" "poem.txt"))
  (format t "A level that does not exist, by hand: a condition with a restart.~%")
  (handler-bind ((cl-stack-cli:unknown-log-level
                   (lambda (condition)
                     (format t "  ~a: ~a~%  restart USE-VALUE with \"debug\"~%"
                             (type-of condition) condition)
                     (use-value "debug" condition))))
    (let ((stack-log:*log-level* stack-log:*log-level*))
      (format t "  (cl-stack-cli:setup-logging :level \"loud\") => ~s~%"
              (cl-stack-cli:setup-logging :level "loud")))))

(defun demo-child-process ()
  (section "5. A child process (process-protocol on process-backend-uiop)")
  (counter "where"))

(defun demo-exit-codes ()
  (section "6. Exit codes and messages")
  (format t "An application condition with its own code (CONDITION-EXIT-CODE, 66):~%")
  (counter "count" "poem.txt" "missing.txt")
  (format t "The same with the handler taking the SKIP-FILE restart:~%")
  (counter "count" "--skip-missing" "poem.txt" "missing.txt")
  (format t "A wrong command line is 2:~%")
  (counter "count" "--fast" "poem.txt")
  (counter "count" "--unit" "pages" "poem.txt")
  (counter "--log-level" "loud" "count" "poem.txt")
  (format t "--version is a clean exit:~%")
  (counter "--version"))

;;; As a real process: a fresh image of this Lisp that loads the same systems
;;; and calls COUNTER:TOPLEVEL, which leaves the process through CL-STACK-CLI:MAIN.

(defparameter *marker* ";; counter starts")

(defun source-directories ()
  (let ((directories '()))
    (dolist (name (asdf:already-loaded-systems) directories)
      (let ((directory (ignore-errors
                        (asdf:system-source-directory (asdf:find-system name nil)))))
        (when directory
          (pushnew (namestring directory) directories :test #'string=))))))

(defun write-loader (stream)
  (let ((*package* (find-package :cl-user)))
    (format stream "(require \"asdf\")~%")
    (format stream "(dolist (d '~s) (push (pathname d) asdf:*central-registry*))~%"
            (source-directories))
    (format stream "(let ((*standard-output* (make-broadcast-stream)))~%  (asdf:load-system \"harness-demos-cli-facade\"))~%")
    (format stream "(format *error-output* \"~~&~a~~%\")~%(finish-output *error-output*)~%" *marker*)
    (format stream "(uiop:symbol-call \"HARNESS-DEMOS-CLI-FACADE/COUNTER\" \"TOPLEVEL\"~%  (remove \"\" (uiop:split-string (or (uiop:getenv \"COUNTER_ARGV\") \"\") :separator \"|\") :test #'string=))~%")))

(defun counter-process (image loader &rest argv)
  (multiple-value-bind (code out err)
      (stack-process:run (append image (list "--load" (uiop:native-namestring loader)))
                         :env (list (format nil "COUNTER_ARGV=~{~a~^|~}" argv))
                         :output :string :error-output :string :timeout 1500)
    (let ((at (search *marker* err)))
      (show argv out (if at (subseq err (+ at (length *marker*))) err) code))))

(defun demo-real-process ()
  (section "7. The same program as a real process (CL-STACK-CLI:MAIN)")
  (let ((image (stack-process:fresh-image-command)))
    (if (null image)
        (format t "  skipped: no launcher for a fresh image of this Lisp~%")
        (uiop:with-temporary-file (:stream stream :pathname loader :type "lisp"
                                   :prefix "counter-loader")
          (write-loader stream)
          (close stream)
          (format t "A fresh ~a image; standard error is what the program wrote after it loaded.~%"
                  (lisp-implementation-type))
          (let ((codes (list (counter-process image loader "--log-level" "info" "count" "-u" "words" "poem.txt")
                             (counter-process image loader "where")
                             (counter-process image loader "count" "missing.txt")
                             (counter-process image loader "count" "--fast"))))
            (format t "exit codes the operating system saw: ~{~d~^ ~}~%" codes)
            codes)))))

(defun write-samples (directory)
  (flet ((file (name text)
           (stack-pathlib:write-text
            (stack-pathlib:path (uiop:native-namestring (merge-pathnames name directory)))
            text)))
    (file "poem.txt" (format nil "the quick brown fox~%jumps over~%the lazy dog~%"))
    (file "list.txt" (format nil "eggs~%milk~%"))
    (file "counter.toml" (format nil "unit = \"words\"~%"))))

(defun run-demos ()
  "Run every demo. → T when the real-process exit codes are the expected ones."
  (format t "cl-stack-cli ~a on ~a ~a~%" (loaded-version "cl-stack-cli")
          (lisp-implementation-type) (lisp-implementation-version))
  (demo-what-came-with-it)
  (let ((directory (uiop:ensure-directory-pathname
                    (merge-pathnames (format nil "cli-facade-demo-~36r/" (random (expt 36 8)))
                                     (uiop:temporary-directory)))))
    (ensure-directories-exist directory)
    (unwind-protect
         (uiop:with-current-directory (directory)
           (write-samples directory)
           (demo-arguments)
           (demo-configuration)
           (demo-logging)
           (demo-child-process)
           (demo-exit-codes)
           (let ((codes (demo-real-process)))
             (let ((ok (or (null codes) (equal codes '(0 0 66 2)))))
               (format t "~%~:[MISMATCH: expected 0 0 66 2~;All as expected.~]~%" ok)
               ok)))
      (uiop:delete-directory-tree directory :validate t :if-does-not-exist :ignore))))
