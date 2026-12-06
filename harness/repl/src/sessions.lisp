;;;; The runtimes of the demo: how each session is started, kept and closed.

(in-package #:harness-demos-repl)

(defstruct runtime
  key            ; :lisp :python :node :page :bash :bash3 :zsh :sh :pwsh
  column         ; short column title of the capability matrix
  form           ; the call that opens the session, as typed
  open           ; function that makes it
  missing        ; function → NIL, or why the runtime cannot be used here
  conn           ; the live connection, once opened
  reason         ; why there is none
  seconds)       ; how long opening took

(defvar *runtimes* '() "RUNTIME structures in column order.")

(defmacro define-runtime (key column (&key missing) form)
  "Register a runtime: FORM opens its session; MISSING is a form that gives the
reason when it cannot (a program that is not installed), else NIL."
  `(register-runtime ,key ,column ',form (lambda () ,form) (lambda () ,missing)))

(defun register-runtime (key column form open missing)
  (let ((new (make-runtime :key key :column column :form form :open open :missing missing))
        (old (position key *runtimes* :key #'runtime-key)))
    (if old
        (setf (nth old *runtimes*) new)
        (setf *runtimes* (append *runtimes* (list new))))
    key))

(defun runtime (key)
  (or (find key *runtimes* :key #'runtime-key)
      (error "no runtime ~s" key)))

;;; Programs --------------------------------------------------------------------

(defun program (name)
  "Path of program NAME on PATH (or NAME itself when it is an existing path), or NIL."
  (if (find #\/ name)
      (and (probe-file name) name)
      (multiple-value-bind (path found) (find-program name)
        (and found path))))

(defun no-program (name)
  (unless (program name)
    (format nil "~a is not installed" name)))

(defun posix-shell ()
  "A plain POSIX sh: dash when there is one (on macOS /bin/sh is bash in POSIX mode)."
  (if (program "dash") "dash" "sh"))

(defun old-bash ()
  "The system's own bash when it is another one than bash on PATH (macOS: 3.2)."
  (let ((first (program "bash")))
    (and (probe-file "/bin/bash")
         first
         (not (equal (namestring (truename first)) (namestring (truename "/bin/bash"))))
         "/bin/bash")))

;;; A browser page --------------------------------------------------------------

(defvar *browser-process* nil)
(defvar *browser-profile* nil)

(defun find-browser ()
  (let ((env (uiop:getenv "CHROME_PATH")))
    (or (and env (plusp (length env)) (probe-file env) env)
        (find-if #'probe-file
                 '("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
                   "/Applications/Chromium.app/Contents/MacOS/Chromium"
                   "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"))
        (some #'program '("google-chrome" "google-chrome-stable" "chromium" "chromium-browser"
                          "microsoft-edge")))))

(defun browser-endpoint (profile)
  "ws:// URL of the browser whose profile directory is PROFILE, once it is up."
  (let* ((file (merge-pathnames "DevToolsActivePort" profile))
         (lines (and (probe-file file)
                     (handler-case (uiop:read-file-lines file)
                       (file-error () nil))))
         (port (and (>= (length lines) 2) (parse-integer (first lines) :junk-allowed t))))
    (and port (plusp (length (second lines)))
         (format nil "ws://127.0.0.1:~d~a" port (second lines)))))

(defun headless-browser-url ()
  "Start a headless browser on a fresh profile (once) and return its DevTools URL.
The flags keep it away from the user's keychain, updater and extensions."
  (unless *browser-process*
    (let ((profile (uiop:ensure-directory-pathname (merge-pathnames "browser-profile" *workdir*))))
      (setf *browser-profile* profile
            *browser-process*
            (proc:launch
             (list (namestring (find-browser)) "--headless=new" "--remote-debugging-port=0"
                   (format nil "--user-data-dir=~a" (uiop:native-namestring profile))
                   "--use-mock-keychain" "--password-store=basic"
                   "--no-first-run" "--no-default-browser-check"
                   "--disable-background-networking" "--disable-component-update"
                   "--disable-sync" "--disable-default-apps" "--disable-extensions"
                   "about:blank")
             :output (merge-pathnames "browser.log" *workdir*) :error-output :output
             :process-group (and (proc:supports-p :process-group) t)))))
  (or (loop repeat 600
            thereis (browser-endpoint *browser-profile*)
            do (sleep 0.05))
      (error "the browser did not write its DevTools port in 30 s")))

(defun stop-browser ()
  (when *browser-process*
    (ignore-errors
     (handler-bind ((proc:process-group-error #'continue))
       (proc:kill *browser-process* :force t :tree t)))
    (ignore-errors (proc:wait *browser-process* :timeout 10))
    (setf *browser-process* nil)
    ;; the browser's helpers let go of the profile a moment later
    (sleep 0.5)))

;;; PowerShell: optional --------------------------------------------------------

(defun powershell-system ()
  (asdf:find-system "repl-backend-powershell" nil))

(defun powershell-missing ()
  "Why there is no PowerShell session here, or NIL. Loads the backend when ASDF
finds it; a tree that does not load yet is a reason, not an error of the demo."
  (cond ((not (powershell-system))
         "the system repl-backend-powershell is not found (not published yet)")
        ((not (program "pwsh")) "pwsh is not installed")
        (t (handler-case
               (let ((*standard-output* (make-broadcast-stream))
                     (*error-output* (make-broadcast-stream)))
                 (asdf:load-system "repl-backend-powershell")
                 (unless (uiop:find-symbol* '#:make-powershell-backend '#:repl-backend-powershell nil)
                   "repl-backend-powershell has no make-powershell-backend"))
             (error (c)
               (format nil "repl-backend-powershell does not load yet: ~a"
                       (first-line (princ-to-string c))))))))

(defun powershell-backend ()
  "(repl-backend-powershell:make-powershell-backend); the system is optional,
so the symbol is looked up at run time."
  (funcall (uiop:find-symbol* '#:make-powershell-backend '#:repl-backend-powershell)))

;;; The table -------------------------------------------------------------------

(define-runtime :lisp "Lisp" ()
  (repl-spawn (repl-backend-swank:make-swank-backend)))

(define-runtime :python "Python" (:missing (no-program "python3"))
  (repl-spawn (repl-backend-python:make-python-backend)))

(define-runtime :node "Node" (:missing (no-program "node"))
  (repl-spawn (repl-backend-cdp:make-cdp-backend)))

(define-runtime :page "page" (:missing (unless (find-browser) "no Chrome, Chromium or Edge (set CHROME_PATH)"))
  (repl-connect (repl-backend-cdp:make-cdp-backend) :url (headless-browser-url)))

(define-runtime :bash "bash" (:missing (no-program "bash"))
  (repl-spawn (repl-backend-shell:make-shell-backend)))

(define-runtime :bash3 "bash3" (:missing (unless (old-bash) "no second, older bash in /bin"))
  (repl-spawn (repl-backend-shell:make-shell-backend :program "/bin/bash")))

(define-runtime :zsh "zsh" (:missing (no-program "zsh"))
  (repl-spawn (repl-backend-shell:make-shell-backend :program "zsh")))

(define-runtime :sh "sh" (:missing (no-program (posix-shell)))
  (repl-spawn (repl-backend-shell:make-shell-backend :program (posix-shell))))

(define-runtime :pwsh "pwsh" (:missing (powershell-missing))
  (repl-spawn (powershell-backend)))

;;; Opening and closing ---------------------------------------------------------

(defun open-runtime (runtime &key announce)
  "Open RUNTIME's session unless it is open or known to be missing. ANNOUNCE is
a variable name: then print the call (as a DEFPARAMETER of it) and the outcome.
→ the connection or NIL."
  (flet ((call ()
           (when announce
             (print-call `(defparameter ,announce ,(runtime-form runtime)))
             (pause 0.5))))
    (cond ((runtime-conn runtime))
          ((runtime-reason runtime)
           (call)
           (when announce (out "  (skipped: ~a)~%" (runtime-reason runtime)))
           nil)
          (t
           (let ((missing (funcall (runtime-missing runtime))))
             (call)
             (cond (missing
                    (setf (runtime-reason runtime) missing)
                    (when announce (out "  (skipped: ~a)~%" missing))
                    nil)
                   (t
                    (let ((start (get-internal-real-time)))
                      (handler-case
                          (setf (runtime-conn runtime) (funcall (runtime-open runtime))
                                (runtime-seconds runtime) (seconds-since start))
                        (error (c)
                          (setf (runtime-reason runtime)
                                (format nil "it did not start: ~(~a~): ~a" (type-of c)
                                        (first-line (princ-to-string c))))
                          (push (list *section* (format nil "open ~(~a~)" (runtime-key runtime))
                                      (runtime-reason runtime))
                                *failures*)
                          (out "  !! ~a~%" (runtime-reason runtime))))
                      (when (and announce (runtime-conn runtime))
                        (result-line "~(~a~), ~,1f s" (type-of (runtime-conn runtime))
                                     (runtime-seconds runtime)))
                      (runtime-conn runtime)))))))))

(defun session (key)
  "The connection of runtime KEY, opened on first use; a section or scene that
needs a missing one is skipped."
  (let ((runtime (runtime key)))
    (or (runtime-conn runtime)
        (when (open-runtime runtime)
          (out "~&  ; opened the ~(~a~) session: ~a~%" key
               (first-line (form-text (runtime-form runtime))))
          (runtime-conn runtime))
        (skip "~a" (runtime-reason runtime)))))

(defun live-runtimes ()
  (remove nil *runtimes* :key #'runtime-conn))

(defun abort-stops (conn)
  "Leave every open debugger level of CONN."
  (loop repeat 8
        while (ignore-errors (repl-debugger-state conn))
        do (handler-case (repl-invoke-restart conn 0)
             (error () (return)))))

(defun abort-all-stops ()
  (dolist (runtime (live-runtimes))
    (when (repl-capability-p (runtime-conn runtime) :break-on-error)
      (abort-stops (runtime-conn runtime)))))

(defun close-runtimes ()
  (dolist (runtime *runtimes*)
    (when (runtime-conn runtime)
      (ignore-errors (abort-stops (runtime-conn runtime)))
      (handler-case
          (if (connection-process (runtime-conn runtime))
              (repl-disconnect (runtime-conn runtime) :kill t)
              (repl-disconnect (runtime-conn runtime)))
        (error (c)
          (out "  !! closing ~(~a~): ~a~%" (runtime-key runtime) c))))
    (setf (runtime-conn runtime) nil
          (runtime-reason runtime) nil
          (runtime-seconds runtime) nil))
  (stop-browser))

;;; This run's files ------------------------------------------------------------

(defun fixture (name)
  (asdf:system-relative-pathname "harness-demos-repl" (format nil "fixtures/~a" name)))

(defun work-file (name)
  "Native name of NAME in this run's directory."
  (uiop:native-namestring (merge-pathnames name *workdir*)))

(defun strip-slash (name)
  (string-right-trim "/" name))

(defun make-workdir ()
  "A fresh directory with copies of the fixtures; sets up the path replacements."
  (let* ((tmp (truename (uiop:temporary-directory)))
         (dir (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "repl-demo-~36r/" (random (expt 36 6) (make-random-state t)))
                                tmp))))
    (ensure-directories-exist dir)
    (dolist (file (uiop:directory-files (fixture "")))
      (uiop:copy-file file (merge-pathnames (file-namestring file) dir)))
    (ensure-directories-exist (merge-pathnames "scratch/" dir))
    (let* ((work (strip-slash (uiop:native-namestring dir)))
           (temp (strip-slash (uiop:native-namestring tmp)))
           (plain (strip-slash (uiop:native-namestring (uiop:temporary-directory))))
           (home (strip-slash (uiop:native-namestring (user-homedir-pathname)))))
      (setf *workdir* dir
            *replacements*
            (remove-duplicates
             (list (cons work "<work>")
                   (cons (if (eql 0 (search "/private/" work)) (subseq work 8) work) "<work>")
                   (cons temp "<tmp>")
                   (cons (concatenate 'string "/private" plain) "<tmp>")
                   (cons plain "<tmp>")
                   (cons home "~"))
             :test #'equal :from-end t)))
    dir))

(defun remove-workdir ()
  (when *workdir*
    (ignore-errors (uiop:delete-directory-tree *workdir* :validate t :if-does-not-exist :ignore))
    (setf *workdir* nil)))
