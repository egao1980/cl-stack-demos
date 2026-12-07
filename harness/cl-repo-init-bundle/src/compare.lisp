;;;; Section 8: the same two steps in Python. `uv init` (app, --package, --lib)
;;;; against `cl-repo init`, and PyInstaller (onedir, onefile) on
;;;; python/hello.py, the app template's program, against `cl-repo bundle`.
;;;; Then RUN-DEMOS.

(in-package #:harness-demos-cl-repo-init-bundle)

(defun uv (directory &rest args)
  "uv ARGS in DIRECTORY → (values code stdout stderr seconds)."
  (run-program (cons "uv" args) :directory directory
                                :env '(("UV_NO_PROGRESS" . "1") ("VIRTUAL_ENV" . nil))))

(defun project-row (label dir runs)
  "A row of the init table for the project in DIR."
  (let ((files (remove-if (lambda (f) (or (uiop:string-prefix-p ".venv/" f)
                                          (string= f "uv.lock") (string= f "cl-repo.lock")))
                          (tree-files dir))))
    (list label (length files)
          (if (some (lambda (f) (uiop:string-prefix-p "tests/" f)) files) "yes" "no")
          (if (some (lambda (f) (uiop:string-prefix-p ".github/workflows/" f)) files) "test, publish" "no")
          (if (member "LICENSE" files :test #'string=) "MIT" "no")
          runs)))

(defvar *init-rows* '())

(defun demo-python ()
  (let ((py (fresh-dir "py")))
    (multiple-value-bind (code stdout stderr) (uv py "--version")
      (declare (ignore code stderr))
      (out "  ~a" stdout))
    (out "  8a. uv init, each layout (--vcs none, --author-from none):~%")
    (dolist (spec '(("py-app" "app (default)" ())
                    ("py-package" "--package" ("--package"))
                    ("py-lib" "--lib" ("--lib"))))
      (destructuring-bind (name label flags) spec
        (multiple-value-bind (code stdout stderr seconds)
            (apply #'uv py "init" "--vcs" "none" "--author-from" "none" "--no-workspace"
                   (append flags (list name)))
          (declare (ignore stdout))
          (out "  $ uv init~{ ~a~} ~a   [exit ~a, ~,1f s] ~a" flags name code seconds stderr)
          (let ((dir (merge-pathnames (format nil "~a/" name) py)))
            (show-tree dir)
            (push (project-row (format nil "uv init ~a" label) dir "no tests to run") *init-rows*)))))
    (let ((app (merge-pathnames "py-app/" py)))
      (out "  py-app/src/py_app/__init__.py:~%")
      (show-file (merge-pathnames "src/py_app/__init__.py" app))
      (multiple-value-bind (code stdout) (uv app "run" "py-app")
        (out "  $ uv run py-app   (in py-app/)~%    ~a    [exit ~a]~%" stdout code)))

    (out "~%  8b. PyInstaller on python/hello.py (argparse; the app template's program):~%")
    (let ((pyi (fresh-dir "py/pyi")))
      (uiop:copy-file (asdf:system-relative-pathname "harness-demos-cl-repo-init-bundle" "python/hello.py")
                      (merge-pathnames "hello.py" pyi))
      (multiple-value-bind (code stdout)
          (uv pyi "run" "--no-project" "--with" "pyinstaller" "python" "-c"
              "import sys, PyInstaller; print('Python', sys.version.split()[0], '/ PyInstaller', PyInstaller.__version__)")
        (declare (ignore code))
        (out "  ~a" stdout))
      (dolist (mode '("--onedir" "--onefile"))
        (let ((distpath (format nil "dist~a" mode)))
          (multiple-value-bind (code stdout stderr seconds)
              (uv pyi "run" "--no-project" "--with" "pyinstaller" "pyinstaller" mode "--noconfirm"
                  "--log-level" "WARN" "--distpath" distpath "--workpath" "build" "hello.py")
            (declare (ignore stdout stderr))
            (out "  $ uv run --no-project --with pyinstaller pyinstaller ~a hello.py   [exit ~a, ~,1f s]~%"
                 mode code seconds)
            (let* ((dist (merge-pathnames (format nil "~a/" distpath) pyi))
                   (copy-from (if (string= mode "--onedir") (merge-pathnames "hello/" dist) dist))
                   (there (copy-out copy-from (format nil "py-hello~a" mode)))
                   (exe (merge-pathnames "hello" there)))
              (show-tree there :sizes t :indent "    ")
              (multiple-value-bind (code stdout) (run-exe exe '("--name" "Ada"))
                (check (and (eql code 0) (string= stdout (format nil "Hello, Ada!~%")))
                       "the same line as the Lisp bundle"))
              (multiple-value-bind (median first) (time-runs (list (native exe) "--name" "Ada")
                                                             :directory (cwd-elsewhere)
                                                             :env (clean-env) :env-mode :replace)
                (out "  startup (\"--name Ada\", 5 runs): first ~,3f s, median ~,3f s~%" first median)
                (push (list (format nil "PyInstaller ~a" mode) seconds
                            (length (tree-files there)) (tree-size there) first median)
                      *bundles*)))))))))

(defun show-tables ()
  (out "  New projects (files written, lock files and .venv not counted):~%")
  (out "  | ~32a | ~5a | ~5a | ~13a | ~7a | ~28a |~%" "command" "files" "tests" "CI workflows" "LICENSE" "as created")
  (out "  |~34,,,'-a|~7,,,'-a|~7,,,'-a|~15,,,'-a|~9,,,'-a|~30,,,'-a|~%" "" "" "" "" "" "")
  (dolist (row (reverse *init-rows*))
    (destructuring-bind (label files tests ci license runs) row
      (out "  | ~32a | ~5d | ~5a | ~13a | ~7a | ~28a |~%" label files tests ci license runs)))
  (out "~%  Executables of the hello program (run from <tmp>/elsewhere with a minimal environment):~%")
  (out "  | ~30a | ~8a | ~5a | ~8a | ~9a | ~9a |~%" "build" "build s" "files" "size MB" "first s" "median s")
  (out "  |~32,,,'-a|~10,,,'-a|~7,,,'-a|~10,,,'-a|~11,,,'-a|~11,,,'-a|~%" "" "" "" "" "" "")
  (dolist (row (reverse *bundles*))
    (destructuring-bind (label build files bytes first median) row
      (out "  | ~30a | ~8@a | ~5d | ~8,1f | ~9,3f | ~9,3f |~%" label
           (if build (format nil "~,1f" build) "-") files (megabytes bytes) first median))))

;;; Run --------------------------------------------------------------------------

(defun show-versions ()
  (flet ((first-line (argv)
           (multiple-value-bind (code stdout stderr) (run-program argv :env (cl-repo-env))
             (declare (ignore code))
             (first (remove-if (lambda (l) (or (zerop (length l)) (search "WARNING: System definition" l)))
                               (text-lines (concatenate 'string stdout (string #\Newline) stderr)))))))
    (out "  ~a~%" (first-line (list (native *cl-repo*) "--version")))
    (out "  ~a (the image cl-repo test and cl-repo bundle start)~%" (first-line '("sbcl" "--version")))
    (out "  ~a~%" (first-line '("uv" "--version")))
    (out "  ~a ~a~%" (first-line '("uname" "-sm")) (or (first-line '("sw_vers" "-productVersion")) ""))
    (out "  Every cl-repo call: the installed client, XDG_DATA_HOME=<tmp>/data/ (a fresh store,~%  filled from GHCR by this run), from a temp directory.~%")))

(defun run-demos ()
  "Sections 1 to 8. → T when every check held and no section stopped."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '()
        *bundles* '() *init-rows* '() *build-seconds* '())
  (let* ((*root* (uiop:ensure-directory-pathname
                  (format nil "~a/cl-repo-init-bundle-~36r/"
                          (string-right-trim "/" (native (uiop:temporary-directory)))
                          (random (expt 36 6) (make-random-state t)))))
         (*data* (merge-pathnames "data/" *root*))
         (*work* (merge-pathnames "work/" *root*))
         (*cl-repo* (find-cl-repo))
         (start (get-internal-real-time)))
    (ensure-directories-exist *data*)
    (ensure-directories-exist *work*)
    (unwind-protect
         (progn
           (banner "Versions")
           (show-versions)
           (section "1. cl-repo init demo-lib (the library template), then cl-repo test"
             (demo-library))
           (section "2. cl-repo init kv-protocol --template protocol, then cl-repo test"
             (demo-protocol))
           (section "3. cl-repo init hello --template app, then cl-repo test"
             (demo-app)
             (push (project-row "cl-repo init (library)" (merge-pathnames "demo-lib/" *work*)
                                "cl-repo test: passes")
                   *init-rows*)
             (push (project-row "cl-repo init --template protocol" (merge-pathnames "kv-protocol/" *work*)
                                "cl-repo test: passes")
                   *init-rows*)
             (push (project-row "cl-repo init --template app" (merge-pathnames "hello/" *work*)
                                "cl-repo test: passes")
                   *init-rows*))
           (section "4. init into an existing directory; clashes and bad names refused"
             (demo-existing))
           (section "5. cl-repo bundle: the app template, run from a clean directory"
             (demo-bundle-app))
           (section "6. cl-repo bundle: an app with a native library (cl-stack-snappy)"
             (demo-bundle-native))
           (section "7. cl-repo bundle: a TLS app (cl-stack-ssl), run from a clean directory"
             (demo-bundle-tls))
           (section "8. The same in Python: uv init and PyInstaller"
             (demo-python))
           (section "Summary"
             (show-tables)
             (out "~%  ~d checks, ~d failed~@[; sections stopped: ~{~a~^, ~}~]. ~d s in all.~%"
                  *checks* *mismatches* (reverse *failed-sections*) (round (seconds-since start)))))
      (unless (uiop:getenvp "HARNESS_KEEP")
        (uiop:delete-directory-tree *root* :validate t :if-does-not-exist :ignore)))
    (and (zerop *mismatches*) (null *failed-sections*))))
