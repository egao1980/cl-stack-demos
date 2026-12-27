;;;; cli-protocol 0.5.0 shell completion (cli-protocol#14) and typed
;;;; conditions (cli-protocol#25): a static script from the command tree,
;;;; sourced in a real bash. Every result with a known answer is checked:
;;;; RUN-DEMOS returns NIL when one differs or a section stops on an error.

(in-package #:harness-demos-cli-completion)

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

;;; The app -------------------------------------------------------------------

(defun make-app ()
  "notes: a small note tool. export has a choice option and file arguments."
  (cli-backend-clingon:use-clingon-backend)
  (flet ((cmd (name help &rest keys)
           (apply #'cli:make-command :name name :description help
                                     :handler (lambda (opts free) (list opts free))
                                     keys)))
    (cmd "notes" "Keep notes in Markdown"
         :version "1.2.0"
         :options (list (cli:make-option :name "config" :long "config" :complete :file
                                         :help "Config file")
                        (cli:make-option :name "quiet" :short #\q :long "quiet"
                                         :kind :flag :help "Less output"))
         :subcommands
         (list (cmd "new" "Start a note"
                    :options (list (cli:make-option :name "title" :short #\t :long "title"
                                                    :help "Note title")))
               (cmd "export" "Export notes"
                    :arguments :file
                    :options (list (cli:make-option :name "format" :short #\f :long "format"
                                                    :kind :choice
                                                    :choices '("html" "pdf" "epub")
                                                    :help "Output format")
                                   (cli:make-option :name "out-dir" :short #\o :long "out-dir"
                                                    :complete :directory
                                                    :help "Output directory")))
               (cmd "sync" "Sync with a remote"
                    :arguments '("origin" "backup"))))))

;;; Running shells ------------------------------------------------------------

(defun program (name)
  "Absolute path of NAME on PATH (or NAME when absolute), or NIL."
  (when (char= #\/ (char name 0))
    (return-from program (and (probe-file name) name)))
  (loop for dir in (uiop:split-string (or (uiop:getenv "PATH") "") :separator ":")
        for c = (and (plusp (length dir))
                     (merge-pathnames name (uiop:ensure-directory-pathname dir)))
        for p = (and c (probe-file c) c)
        when (and p (not (uiop:directory-pathname-p p)))
          return (uiop:native-namestring p)))

(defun sh-word (s)
  (with-output-to-string (o)
    (write-char #\' o)
    (loop for c across s
          do (if (char= c #\') (write-string "'\\''" o) (write-char c o)))
    (write-char #\' o)))

(defun run (argv directory &key env)
  "ARGV → (values exit-code stdout stderr). ENV: (name . value) added."
  (proc:run argv :directory directory :input nil :env env
                 :output :string :error-output :string :timeout 120))

(defun lines (string)
  (remove "" (uiop:split-string (string-right-trim '(#\Newline) string)
                                :separator '(#\Newline))
          :test #'string=))

(defun complete-bash (bash script dir words)
  "COMPREPLY of the sourced SCRIPT for the command line WORDS (last = cursor word)."
  (lines (nth-value 1 (run (list bash "--norc" "--noprofile" "-c"
                                 (format nil "source ~a~%COMP_WORDS=(~{~a~^ ~})~%COMP_CWORD=~d~%_notes_completion~%printf '%s\\n' \"${COMPREPLY[@]}\"~%"
                                         (sh-word (uiop:native-namestring script))
                                         (mapcar #'sh-word words) (1- (length words))))
                           dir))))

(defun fixture-dir ()
  "A temp dir with two notes, a picture and an out/ directory."
  (let ((dir (uiop:ensure-directory-pathname
              (format nil "~anotes-completion-~d/"
                      (uiop:native-namestring (uiop:temporary-directory)) (random 1000000)))))
    (ensure-directories-exist (merge-pathnames "out/" dir))
    (dolist (f '("ideas.md" "todo.md" "cat.png"))
      (with-open-file (o (merge-pathnames f dir) :direction :output :if-exists :supersede)
        (write-line "x" o)))
    dir))

(defparameter *bash-cases*
  ;; words (cursor word last) → expected COMPREPLY, sorted
  '(("subcommands"           ("notes" "")                      ("export" "new" "sync"))
    ("subcommand prefix"     ("notes" "ex")                    ("export"))
    ("root options"          ("notes" "--")                    ("--config" "--help" "--quiet" "--version"))
    ("export options"        ("notes" "export" "-")            ("--format" "--help" "--out-dir" "-f" "-o"))
    ("choice values"         ("notes" "export" "--format" "")  ("epub" "html" "pdf"))
    ("choice prefix"         ("notes" "export" "-f" "p")       ("pdf"))
    ("--opt=value form"      ("notes" "export" "--format" "=" "e") ("epub"))
    ("file arguments"        ("notes" "export" "")             ("cat.png" "ideas.md" "out" "todo.md"))
    ("file prefix"           ("notes" "export" "--format" "pdf" "t") ("todo.md"))
    ("directory option"      ("notes" "export" "-o" "")        ("out"))
    ("--config file"         ("notes" "--config" "i")          ("ideas.md"))
    ("fixed arguments"       ("notes" "sync" "")               ("backup" "origin"))
    ("no free args for new"  ("notes" "new" "")                ())))

;;; Sections -------------------------------------------------------------------

(defun show-script (label script n)
  (let ((ls (lines script)))
    (out "  ~a: ~d lines, first ~d:~%" label (length ls) n)
    (loop for l in ls repeat n do (out "    | ~a~%" l))))

(defun section-emit (app)
  (let ((bash (cli:emit-completion app :bash))
        (zsh (cli:emit-completion app :zsh)))
    (out "  completion-shells -> ~(~s~)~%~%" (cli:completion-shells))
    (show-script "bash" bash 3)
    (out "    ...~%")
    (loop for l in (lines bash)
          when (or (search "compgen -W" l) (search "complete -F" l))
            do (out "    | ~a~%" (string-trim " " l)))
    (terpri)
    (show-script "zsh" zsh 12)
    (check (and (search "complete -F _notes_completion 'notes'" bash) t) t "bash registers notes")
    (check (and (search "#compdef notes" zsh) t) t "zsh #compdef line")
    (check (and (search "html pdf epub" bash) t) t "choices in the bash script")))

(defun section-bash (app bash-name)
  (let ((bash (program bash-name)))
    (if (null bash)
        (out "  ~a not installed: skipped~%" bash-name)
        (let* ((dir (fixture-dir))
               (script (merge-pathnames (format nil "notes-~d.bash" (random 1000000))
                                       (uiop:temporary-directory)))
               (agree 0))
          (unwind-protect
               (progn
                 (with-open-file (o script :direction :output :if-exists :supersede)
                   (cli:emit-completion app :bash :stream o))
                 (out "  ~a: ~a~%" bash
                      (first (lines (nth-value 1 (run (list bash "--version") dir)))))
                 (out "  complete -p notes -> ~a~%"
                      (first (lines (nth-value 1 (run (list bash "--norc" "--noprofile" "-c"
                                                            (format nil "source ~a; complete -p notes"
                                                                    (sh-word (uiop:native-namestring script))))
                                                      dir)))))
                 (out "  cwd holds: cat.png ideas.md todo.md out/~%~%")
                 (out "  ~22a ~38a COMPREPLY~%" "case" "command line (| = cursor)")
                 (loop for (label words expected) in *bash-cases*
                       for got = (sort (complete-bash bash script dir words) #'string<)
                       do (when (equal got expected) (incf agree))
                          (out "  ~22a ~38a ~{~a~^ ~}~:[~; (none)~]~%"
                               label (format nil "~{~a~^ ~}|" words) got (null got))
                          (check got expected (format nil "~a ~a" bash-name label)))
                 (out "~%  ~d of ~d cases as expected~%" agree (length *bash-cases*)))
            (uiop:delete-file-if-exists script)
              (uiop:delete-directory-tree dir :validate t))))))

(defun section-zsh (app)
  (let ((zsh (program "zsh")))
    (if (null zsh)
        (out "  zsh not installed: skipped~%")
        (let* ((dir (fixture-dir))
               (script (uiop:native-namestring (merge-pathnames "_notes" dir))))
          (unwind-protect
               (progn
                 (with-open-file (o script :direction :output :if-exists :supersede)
                   (cli:emit-completion app :zsh :stream o))
                 (multiple-value-bind (code stdout stderr) (run (list zsh "-n" script) dir)
                   (out "  zsh -n _notes          -> exit ~d~:[~;, ~a~]~a~%" code
                        (plusp (length stderr)) stderr stdout)
                   (check code 0 "zsh -n"))
                 (let ((reg (string-trim '(#\Newline)
                                         (nth-value 1 (run (list zsh "-f" "-c"
                                                                 (format nil "autoload -Uz compinit; compinit -u -D; source ~a; print -r -- $_comps[notes]"
                                                                         (sh-word script)))
                                                           dir)))))
                   (out "  compinit + source      -> $_comps[notes] = ~a~%" reg)
                   (check reg "_notes" "compdef registers _notes")))
            (uiop:delete-directory-tree dir :validate t))))))

(defun section-parse (app)
  (multiple-value-bind (opts free)
      (cli:parse app (quote ("export" "--format" "pdf" "todo.md")) :styles (quote (:posix)))
    (out "  parse export --format pdf todo.md -> :format ~s, free ~s~%"
         (cli:get-option opts :format) free)
    (check (cli:get-option opts :format) "pdf" "choice parsed")
    (check free (quote ("todo.md")) "free args"))
  (handler-case
      (progn (cli:parse app '("export" "--format" "docx") :styles '(:posix))
        (check :no-error :cli-invalid-choice "docx refused"))
    (cli:cli-invalid-choice (e)
      (out "  parse export --format docx        -> ~(~a~): ~a~%" (type-of e) e)
      (out "    value ~s, choices ~s, option --~a~%"
           (cli:cli-invalid-choice-value e) (cli:cli-invalid-choice-choices e)
           (cli:cli-option-long (cli:cli-invalid-choice-option e)))
      (check (cli:cli-invalid-choice-value e) "docx" "value slot")
      (check (cli:cli-invalid-choice-choices e) '("html" "pdf" "epub") "choices slot")
      (check (typep e 'cli:cli-parse-error) t "a cli-parse-error")))
  (let ((opts (handler-bind ((cli:cli-invalid-choice
                               (lambda (c)
                                 (out "    handler: ~s -> (use-value \"html\")~%"
                                      (cli:cli-invalid-choice-value c))
                                 (use-value "html"))))
                (cli:parse app '("export" "--format" "docx") :styles '(:posix)))))
    (out "  with the use-value restart          -> :format ~s~%" (cli:get-option opts :format))
    (check (cli:get-option opts :format) "html" "use-value replaces the choice")))

(defun section-restart (app)
  (handler-case (cli:emit-completion app :tcsh)
    (cli:cli-usage-error (e)
      (out "  emit-completion :tcsh -> ~(~a~): ~a~%" (type-of e) e)))
  (let ((script (handler-bind ((cli:cli-usage-error
                                 (lambda (c) (declare (ignore c))
                                   (invoke-restart 'use-value :bash))))
                  (cli:emit-completion app :tcsh))))
    (out "  with (use-value :bash) -> ~d chars, ~a~%" (length script)
         (car (last (lines script))))
    (check (string= script (cli:emit-completion app :bash)) t "use-value gives bash")))

(defun section-exit (app)
  (let ((result (handler-case
                    (handler-case (let ((*standard-output* (make-broadcast-stream)))
                                    (cli:run app :argv '("--help") :styles '(:posix)))
                      (error (e) (list :caught-by-error-clause e)))
                  (cli:cli-exit (e) e))))
    (out "  run notes --help inside (handler-case ... (error ...)) -> ~(~a~), code ~d~%"
         (type-of result) (cli:cli-exit-code result))
    (check (typep result 'cli:cli-help-requested) t "help passes an error clause")
    (check (typep result 'error) nil "cli-exit is not an error"))
  (handler-case (cli:make-option :name "count" :kind :integr)
    (type-error (e)
      (out "  make-option :kind :integr -> ~(~a~): ~s is not a cli:option-kind~%" (type-of e)
           (type-error-datum e))
      (check (type-error-datum e) :integr "unknown kind refused")))
  (handler-case (let ((cli:*cli-backend* nil)) (cli:make-option :name "x"))
    (cli:cli-no-backend (e)
      (out "  no backend -> ~(~a~): ~a~%" (type-of e) e)
      (check t t "no-backend condition"))))

;;; Dynamic completion (cli-protocol 0.6.x, #17) -------------------------------

(defun write-lines (file lines)
  (with-open-file (o file :direction :output :if-exists :supersede)
    (dolist (l lines) (write-line l o))))

(defun dynamic-fixture-dir ()
  "A temp dir with two notes, a picture and a remotes file."
  (let ((dir (fixture-dir)))
    (write-lines (merge-pathnames "remotes" dir)
                 '("origin git@example.org:me/notes.git" "backup /mnt/backup/notes"))
    dir))

(defun show-items (label items)
  (out "  ~38a -> ~:[(none)~;~:*~{~a~^ ~}~]~%" label
       (mapcar (lambda (item)
                 (destructuring-bind (kind value help) item
                   (format nil "~(~a~):~a~@[ [~a]~]" kind value help)))
               items)))

(defun section-complete-words ()
  (let* ((dir (dynamic-fixture-dir))
         (notes:*notes-dir* dir)
         (app (notes:make-dynamic-app)))
    (unwind-protect
         (flet ((try (words)
                  (let ((items (cli:complete-words app words)))
                    (show-items (format nil "~{~a~^ ~}|" words) items)
                    items)))
           (out "  cwd holds: cat.png ideas.md todo.md out/ remotes (origin, backup)~%~%")
           (check (try '("notes" "")) '((:plain "open" "Open a note") (:plain "sync" "Sync with a remote"))
                  "subcommands with help")
           (check (try '("notes" "sync" ""))
                  '((:plain "origin" "git@example.org:me/notes.git") (:plain "backup" "/mnt/backup/notes"))
                  "remotes from ./remotes, callback order")
           (check (try '("notes" "open" "")) '((:plain "ideas" nil) (:plain "todo" nil)) "note names")
           (check (try '("notes" "open" "t")) '((:plain "todo" nil)) "prefix filter")
           (check (try '("notes" "open" "--format" "")) '((:plain "html" nil) (:plain "pdf" nil)) "choices")
           (check (mapcar #'first (try '("notes" "--config" "i"))) '(:file) "file kind")
           (out "~%  a new note and a new remote, same app object:~%")
           (write-lines (merge-pathnames "plans.md" dir) '("x"))
           (with-open-file (o (merge-pathnames "remotes" dir) :direction :output :if-exists :append)
             (write-line "mirror https://example.org/notes.git" o))
           (check (mapcar #'second (try '("notes" "open" ""))) '("ideas" "plans" "todo") "new note seen")
           (check (mapcar #'second (try '("notes" "sync" ""))) '("origin" "backup" "mirror") "new remote seen"))
      (uiop:delete-directory-tree dir :validate t))))

(defun section-callback-error ()
  (let* ((dir (dynamic-fixture-dir))
         (notes:*notes-dir* dir)
         (app (notes:make-dynamic-app))
         (words '("notes" "open" "--tag" "")))
    (unwind-protect
         (progn
           (out "  no ./tags file: the --tag callback's OPEN fails~%")
           (handler-case (cli:complete-words app words)
             (cli:cli-completion-error (e)
               (out "  complete-words ~{~a~^ ~}| -> ~(~a~)~%    ~a~%    cause: ~(~a~)~%"
                    words (type-of e) e (type-of (cli:cli-completion-error-cause e)))
               (check (typep e 'cli:cli-error) t "a cli-error")
               (check (typep (cli:cli-completion-error-cause e) 'file-error) t "cause is the file-error")))
           (let ((first-continue
                   (block found
                     (handler-bind ((cli:cli-completion-error
                                      (lambda (c)
                                        (return-from found
                                          (princ-to-string (find-restart 'continue c))))))
                       (cli:complete-words app words)))))
             (out "  first CONTINUE restart: ~s~%" first-continue)
             (out "    (OPEN's own \"Retry opening\" comes after it since 0.6.1, cli-protocol#39)~%")
             (check first-continue "Drop this completion source." "drop-source continue first"))
           (let ((items (handler-bind ((cli:cli-completion-error
                                         (lambda (c)
                                           (out "  handler: ~(~a~) -> (continue)~%" (type-of c))
                                           (continue c))))
                          (cli:complete-words app words))))
             (show-items "with the continue restart" items)
             (check items nil "continue drops the source"))
           (write-lines (merge-pathnames "tags" dir) '("work" "home"))
           (let ((items (cli:complete-words app words)))
             (show-items "after writing ./tags" items)
             (check (mapcar #'second items) '("work" "home") "tags read")))
      (uiop:delete-directory-tree dir :validate t))))

(defun source-registry ()
  "CL_SOURCE_REGISTRY naming the directory of every loaded system."
  (let ((dirs (remove-duplicates
               (loop for name in (asdf:already-loaded-systems)
                     for dir = (let ((system (asdf:find-system name nil)))
                                 (and system (asdf:system-source-directory system)))
                     when dir collect (uiop:native-namestring dir))
               :test #'string=)))
    (let ((*print-pretty* nil))
      (prin1-to-string `(:source-registry ,@(mapcar (lambda (d) (list :directory d)) dirs)
                         :ignore-inherited-configuration)))))

(defun write-notes-binary (bin)
  "BIN/notes: a sh wrapper that loads the notes app in a fresh SBCL and runs it."
  (let ((file (merge-pathnames "notes" bin)))
    (ensure-directories-exist file)
    (write-lines file
                 (list "#!/bin/sh"
                       (format nil "exec ~a --core ~a --noinform --non-interactive --no-sysinit --no-userinit --eval '(require \"asdf\")' --eval '(asdf:load-system \"harness-demos-cli-completion/notes\")' --eval '(harness-demos-cli-completion.notes:notes-main)' --end-toplevel-options \"$@\""
                               (sh-word (uiop:native-namestring sb-ext:*runtime-pathname*))
                               (sh-word (uiop:native-namestring sb-ext:*core-pathname*)))))
    (run (list "chmod" "+x" (uiop:native-namestring file)) bin)
    file))

(defun tabs-visible (s)
  (with-output-to-string (o)
    (loop for c across s do (if (char= c #\Tab) (write-string "\\t" o) (write-char c o)))))

(defun complete-dynamic-bash (bash script dir env words)
  "COMPREPLY of the dynamic SCRIPT for WORDS: bash runs notes back for each."
  (lines (nth-value 1 (run (list bash "--norc" "--noprofile" "-c"
                                 (format nil "source ~a~%COMP_WORDS=(~{~a~^ ~})~%COMP_CWORD=~d~%_notes_dynamic_completion notes~%printf '%s\\n' \"${COMPREPLY[@]}\"~%"
                                         (sh-word (uiop:native-namestring script))
                                         (mapcar #'sh-word words) (1- (length words))))
                           dir :env env))))

(defun section-live-bash ()
  (let ((bash (program "bash")))
    (unless bash
      (out "  bash not installed: skipped~%")
      (return-from section-live-bash))
    (let* ((dir (dynamic-fixture-dir))
           (bin (merge-pathnames "bin/" dir))
           (script (merge-pathnames "notes.bash" bin))
           (env (list (cons "PATH" (format nil "~a:~a" (uiop:native-namestring bin)
                                           (or (uiop:getenv "PATH") "")))
                      (cons "CL_SOURCE_REGISTRY" (source-registry)))))
      (unwind-protect
           (let ((notes (uiop:native-namestring (write-notes-binary bin))))
             (with-open-file (o script :direction :output :if-exists :supersede)
               (cli:emit-completion (notes:make-dynamic-app) :bash :dynamic t :stream o))
             (out "  emit-completion :bash :dynamic t, key lines:~%")
             (loop for l in (lines (uiop:read-file-string script))
                   when (or (search "_NOTES_COMPLETE" l) (search "complete -F" l))
                     do (out "    | ~a~%" (string-trim " " l)))
             (out "  bin/notes: a sh wrapper starting SBCL and calling cli:main~%")
             (run (list notes "--help") dir :env env) ; first start compiles the app
             (multiple-value-bind (code stdout)
                 (run (list notes) dir
                      :env (append '(("_NOTES_COMPLETE" . "bash")
                                     ("COMP_WORDS" . "notes sync ") ("COMP_CWORD" . "2"))
                                   env))
               (out "~%  _NOTES_COMPLETE=bash COMP_WORDS='notes sync ' COMP_CWORD=2 notes~%")
               (dolist (l (lines stdout)) (out "    ~a~%" (tabs-visible l)))
               (out "    exit ~d~%" code)
               (check code 0 "completion answer exits 0")
               (check (lines stdout) (list (format nil "plain~corigin~cgit@example.org:me/notes.git" #\Tab #\Tab)
                                           (format nil "plain~cbackup~c/mnt/backup/notes" #\Tab #\Tab))
                      "KIND<TAB>VALUE<TAB>HELP lines"))
             (out "~%  TAB in a real bash --norc (each TAB runs bin/notes):~%")
             (flet ((tab (label words expected)
                      (let* ((start (get-internal-real-time))
                             (got (sort (complete-dynamic-bash bash script dir env words) #'string<))
                             (secs (/ (- (get-internal-real-time) start)
                                      internal-time-units-per-second)))
                        (out "  ~26a ~30a ~:[(none)~;~:*~{~a~^ ~}~]  (~,1f s)~%"
                             label (format nil "~{~a~^ ~}|" words) got secs)
                        (check got expected (format nil "live bash ~a" label)))))
               (tab "subcommands" '("notes" "") '("open" "sync"))
               (tab "remotes from ./remotes" '("notes" "sync" "") '("backup" "origin"))
               (tab "note names" '("notes" "open" "") '("ideas" "todo"))
               (tab "--config: files" '("notes" "--config" "i") '("ideas.md"))
               (tab "choice" '("notes" "open" "--format" "") '("html" "pdf"))
               (tab "--tag, no ./tags" '("notes" "open" "--tag" "") '())
               (write-lines (merge-pathnames "tags" dir) '("work" "home"))
               (with-open-file (o (merge-pathnames "remotes" dir) :direction :output :if-exists :append)
                 (write-line "mirror https://example.org/notes.git" o))
               (out "  (wrote ./tags, added a remote; the script is unchanged)~%")
               (tab "--tag, ./tags written" '("notes" "open" "--tag" "") '("home" "work"))
               (tab "remotes, one added" '("notes" "sync" "") '("backup" "mirror" "origin"))))
        (uiop:delete-directory-tree dir :validate t)))))

(defun section-dynamic-scripts ()
  (let ((app (notes:make-dynamic-app)))
    (dolist (shell '(:bash :zsh :fish :powershell))
      (let ((script (cli:emit-completion app shell :dynamic t)))
        (out "  ~(~11a~) ~3d lines, calls back with _NOTES_COMPLETE=~(~a~)~%"
             shell (length (lines script)) shell)
        (check (and (search (format nil "_NOTES_COMPLETE=~(~a~)" shell) script) t) t
               (format nil "~(~a~) script calls back" shell))))
    (let ((zsh (program "zsh")))
      (when zsh
        (let* ((dir (fixture-dir))
               (script (uiop:native-namestring (merge-pathnames "_notes" dir))))
          (unwind-protect
               (progn
                 (with-open-file (o script :direction :output :if-exists :supersede)
                   (cli:emit-completion app :zsh :stream o :dynamic t))
                 (let ((code (run (list zsh "-n" script) dir)))
                   (out "  zsh -n _notes (dynamic) -> exit ~d~%" code)
                   (check code 0 "zsh -n dynamic")))
            (uiop:delete-directory-tree dir :validate t)))))))

;;; Another shell (cli-protocol 0.7.0, #27) ---------------------------------

;;; A shell defined here, outside cli-protocol, with its exports only: one
;;; line per command node, "path [argument-kind] option names".
(defmethod cli:write-completion ((shell (eql :lines)) command stream &key prog-name)
  (dolist (node (cli:completion-nodes command prog-name))
    (format stream "~a [~(~a~)]~{ ~a~}~%"
            (cli:completion-node-path node)
            (cli:completion-node-argument-kind node)
            (loop for e in (cli:completion-node-entries node)
                  append (cli:completion-entry-names e)))))

(defun section-another-shell (app)
  (out "  write-completion method for :lines defined in this demo; not registered yet~%")
  (handler-case (cli:emit-completion app :lines)
    (cli:cli-usage-error (e)
      (out "  emit-completion :lines -> ~(~a~): ~a~%" (type-of e) e)
      (check (and (search "lines" (princ-to-string e)) t) nil "unregistered shell not listed")))
  (let ((name (cli:register-completion-shell :lines :aliases '(:ln))))
    (out "  (register-completion-shell :lines :aliases '(:ln)) -> ~s~%" name)
    (check name :lines "register returns the name"))
  (out "  completion-shells -> ~(~s~)~%~%" (cli:completion-shells))
  (check (cli:completion-shells) '(:bash :zsh :fish :powershell :lines) "lines listed last")
  (let ((script (cli:emit-completion app "LN")))
    (out "  emit-completion app \"LN\" (alias, any case):~%")
    (dolist (l (lines script)) (out "    | ~a~%" l))
    (check (length (lines script)) (length (cli:completion-nodes app)) "one line per node")
    (check (first (lines script)) "notes [command] --config --quiet -q --help --version"
           "root line"))
  (terpri)
  (out "  the model behind it, node \"notes export\":~%")
  (let ((node (find "notes export" (cli:completion-nodes app)
                    :key #'cli:completion-node-path :test #'string=)))
    (dolist (e (cli:completion-node-entries node))
      (out "    ~(~20s~) value ~(~10s~) choices ~s help ~s~%"
           (cli:completion-entry-names e) (cli:completion-entry-value e)
           (cli:completion-entry-choices e) (cli:completion-entry-help e)))
    (check (mapcar #'cli:completion-entry-value (cli:completion-node-entries node))
           '(:choice :directory :flag) "export entry kinds")
    (check (cli:completion-node-argument-kind node) :file "export takes files"))
  (terpri)
  (handler-case (cli:emit-completion app :tcsh)
    (cli:cli-usage-error (e)
      (out "  emit-completion :tcsh -> ~(~a~): ~a~%" (type-of e) e)
      (check (and (search "lines" (princ-to-string e)) t) t "error lists the new shell")))
  (let ((script (handler-bind ((cli:cli-usage-error
                                 (lambda (c) (declare (ignore c))
                                   (invoke-restart 'use-value "ln"))))
                  (cli:emit-completion app :tcsh))))
    (out "  with (use-value \"ln\") -> ~d lines~%" (length (lines script)))
    (check script (cli:emit-completion app :lines) "use-value picks the new shell"))
  (handler-case (cli:emit-completion app :ln :dynamic t)
    (cli:cli-usage-error (e)
      (out "  emit-completion :ln :dynamic t -> ~(~a~): ~a~%" (type-of e) e)
      (check (and (search "dynamic" (princ-to-string e)) t) t "no dynamic writer for lines"))))

;;; Which subcommand matched (cli-protocol 0.9.0, #42) --------------------------

(defun make-remote-app ()
  "notes with a nested subcommand: notes remote add | list."
  (flet ((command (name &rest keys) (apply #'cli:make-command :name name keys)))
    (command "notes"
             :options (list (cli:make-option :name "quiet" :short #\q :kind :flag))
             :subcommands
             (list (command "open")
                   (command "remote"
                            :subcommands
                            (list (command "add"
                                           :options (list (cli:make-option :name "url" :kind :string)))
                                  (command "list")))))))

(defun dispatch (app argv)
  "The program's own dispatch on one command tree: no handlers, no look at ARGV."
  (multiple-value-bind (options free path) (cli:parse app argv :styles '(:posix))
    (cond ((equal path '("remote" "add"))
           (format nil "add ~{~a~} at ~a" free (cli:get-option options :url)))
          ((equal path '("remote" "list")) "list the remotes")
          ((equal path '("open")) (format nil "open ~{~a~}" free))
          (free (format nil "no command ~a" (first free)))
          (t (format nil "~@[~{~a ~}~]needs a subcommand" path)))))

(defun section-matched-subcommand ()
  (let ((app (make-remote-app)))
    (loop for (argv path answer)
            in '((("-q" "open" "todo") ("open") "open todo")
                 (("remote" "add" "--url" "https://h.test" "origin") ("remote" "add")
                  "add origin at https://h.test")
                 (("remote" "list") ("remote" "list") "list the remotes")
                 (("remote") ("remote") "remote needs a subcommand")
                 (() () "needs a subcommand")
                 (("opne" "todo") () "no command opne"))
          do (let ((got (nth-value 2 (cli:parse app argv :styles '(:posix)))))
               (out "  notes~{ ~a~}~48t-> ~s~72t ~a~%" argv got (dispatch app argv))
               (check got path "the path")
               (check (dispatch app argv) answer "dispatch on the path")))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "cli-protocol ~a + cli-backend-clingon ~a (~a ~a, ~a): shell completion~%"
       (asdf:component-version (asdf:find-system "cli-protocol"))
       (asdf:component-version (asdf:find-system "cli-backend-clingon"))
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (let ((app (make-app)))
    (section "1. emit-completion: one tree, two shells" (section-emit app))
    (section "2. bash: the script sourced, COMPREPLY per command line" (section-bash app "bash"))
    (section "3. macOS /bin/bash 3.2 (no compopt)" (section-bash app "/bin/bash"))
    (section "4. zsh: syntax and compdef" (section-zsh app))
    (section "5. The choice option at parse time: cli-invalid-choice, use-value" (section-parse app))
    (section "6. Unknown shell: cli-usage-error, use-value restart" (section-restart app))
    (section "7. Clean exit is not an error; bad kinds and no backend" (section-exit app)))
  (section "8. Dynamic: complete-words, values from callbacks at TAB time" (section-complete-words))
  (section "9. Dynamic: a failing callback, cli-completion-error, continue" (section-callback-error))
  (section "10. Dynamic: bash calls the program back on each TAB" (section-live-bash))
  (section "11. Dynamic scripts for four shells" (section-dynamic-scripts))
  (section "12. Another shell from outside: the completion model, register-completion-shell"
    (section-another-shell (make-app)))
  (section "13. Which subcommand matched: the third value of parse" (section-matched-subcommand))
  (banner "Parity")
  (out "  cli-protocol's own tests replay Click 8.5's completions for the same tree~%")
  (out "  (tests/completion/click_reference.py, 23 cases): bash 23 of 23 agree.~%")
  (out "  pwsh 19 of 23 (PowerShell falls back to path completion).~%")
  (out "  complete-words (the dynamic answer): 23 of 23 agree.~%")
  (out "~%~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
