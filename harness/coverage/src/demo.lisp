;;;; harness-demos-coverage: `cl-repo test --coverage` (cl-repo client 0.28.0,
;;;; cl-repository#320) on sample/, a tiny library with a Rove test system:
;;;; GRADE fully tested, SAFE-RATIO with a branch no test takes, GRADE-LABEL
;;;; never called. Each cl-repo run is a child process in sample/, one at a
;;;; time. Section 5 loads the client's own coverage module (the client this
;;;; cl-repo runs) to show COVERAGE-BELOW-MINIMUM and CONTINUE in Lisp.
;;;; Section 6 runs coverage.py on python/grades.py, the same module.

(in-package #:harness-demos-coverage)

;;; Output and checks ------------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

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
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

;;; Places and text ----------------------------------------------------------------

(defvar *here* nil "harness/coverage/.")
(defvar *sample* nil "harness/coverage/sample/, the project under test.")
(defvar *tmp* nil "This run's scratch directory, shown as <tmp>/.")

(defun native (p) (uiop:native-namestring p))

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
  "TEXT with <tmp>/, sample/ and ~/ for this run's paths, ANSI colours removed."
  (let ((text (strip-ansi text)))
    (loop for (dir . name) in (list (cons *tmp* "<tmp>/")
                                    (cons *sample* "sample/")
                                    (cons (user-homedir-pathname) "~/"))
          do (let ((plain (native dir))
                   (true (ignore-errors (native (truename dir)))))
               (dolist (form (sort (remove-duplicates (remove nil (list true plain)) :test #'string=)
                                   #'> :key #'length))
                 (setf text (replace-all text form name)))))
    text))

(defun strip-ansi (text)
  (with-output-to-string (s)
    (loop with i = 0 and n = (length text)
          while (< i n)
          do (let ((c (char text i)))
               (if (and (char= c (code-char 27)) (< (1+ i) n) (char= (char text (1+ i)) #\[))
                   (setf i (1+ (or (position-if #'alpha-char-p text :start (+ i 2)) (1- n))))
                   (progn (write-char c s) (incf i)))))))

(defun lines (text) (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))

(defun starts-with (prefix line)
  (and (>= (length line) (length prefix)) (string= prefix line :end2 (length prefix))))

(defparameter +noise+
  '("; compiling" "; wrote " "; compilation" "WARNING: System definition file"
    ";;; Computing Hangul" "; caught" ";   " "; in: " "; ")
  "Line starts not shown: compiler chatter and ASDF's warning about a
   dependency's .asd. cl-repo's own \"; cl-repo: ...\" lines stay.")

(defun shown-line-p (line)
  (and (plusp (length (string-trim " " line)))
       (or (starts-with "; cl-repo:" line)
           (notany (lambda (p) (starts-with p line)) +noise+))))

(defun show (text &key (prefix "  | ") (only nil))
  "Print the shown lines of TEXT; ONLY: a predicate on top of SHOWN-LINE-P."
  (dolist (l (lines text))
    (when (and (shown-line-p l) (or (null only) (funcall only l)))
      (out "~a~a~%" prefix l))))

;;; Child processes -------------------------------------------------------------------

(defun run (command directory &key env)
  "Run COMMAND (a list) in DIRECTORY, stderr into stdout. → (values code text)."
  (multiple-value-bind (code output)
      (proc:run (list* "/bin/sh" "-c" "exec \"$@\" </dev/null 2>&1" "sh" command)
                :directory directory :env env
                :output :string :timeout 900)
    (values code (scrub (or output "")))))

(defun shell-line (args)
  (format nil "~{~a~^ ~}"
          (mapcar (lambda (w) (if (every (lambda (c) (or (alphanumericp c) (find c "-_./<>~"))) w)
                                  w
                                  (format nil "'~a'" w)))
                  args)))

(defun cl-repo-test (&rest args)
  "`cl-repo test --no-lock ARGS` in sample/. → (values code text seconds)."
  (out "~&$ cd sample && ~a~%" (scrub (shell-line (list* "cl-repo" "test" args))))
  (let ((start (get-internal-real-time)))
    (multiple-value-bind (code text) (run (list* "cl-repo" "test" "--no-lock" args) *sample*)
      (values code text (/ (- (get-internal-real-time) start) internal-time-units-per-second 1.0)))))

;;; The summary table ------------------------------------------------------------------

(defun pairs (line)
  "The (hit all) pairs of a table row: \"(24/29)\" → (24 29)."
  (loop with start = 0
        for open = (position #\( line :start start)
        while open
        collect (let* ((slash (position #\/ line :start open))
                       (close (position #\) line :start open)))
                  (setf start (1+ close))
                  (list (parse-integer line :start (1+ open) :end slash)
                        (parse-integer line :start (1+ slash) :end close)))))

(defun total-row (text)
  "→ (expressions branches lines), each (hit all), from the `total` row."
  (let ((row (find-if (lambda (l) (starts-with "  total" l)) (lines text))))
    (and row (pairs row))))

(defun table-p (l)
  (or (starts-with "; cl-repo: coverage" l) (starts-with "  file " l)
      (starts-with "  src/" l) (starts-with "  total" l)))

(defun pct (pair) (if (zerop (second pair)) 0 (* 100.0 (/ (first pair) (second pair)))))

;;; 1-4: the CLI ------------------------------------------------------------------------

(defvar *cold* nil)
(defvar *warm* nil)

(defun coverage-fasl-root ()
  "Where the test image puts its fasls under --coverage (roswell/coverage.lisp)."
  (uiop:ensure-directory-pathname (uiop:xdg-cache-home "common-lisp" "cl-repo-coverage")))

(defun demo-cold ()
  (out "sample/: src/grades.lisp (GRADE: 4 branches, all tested; SAFE-RATIO: the zero~%")
  (out "divisor branch never taken; GRADE-LABEL: no test) and tests/grades-test.lisp (Rove).~%")
  (out "The coverage fasl root (~a) is emptied first,~%"
       (replace-all (native (coverage-fasl-root)) (native (user-homedir-pathname)) "~/"))
  (out "as on a first run or in CI.~%~%")
  (uiop:delete-directory-tree (coverage-fasl-root) :validate t :if-does-not-exist :ignore)
  (multiple-value-bind (code text secs) (cl-repo-test "--coverage")
    (show text)
    (out "  exit ~a after ~,1f s~%" code secs)
    (setf *cold* (total-row text))
    (check (eql code 0) "exit 0: the tests pass, no minimum asked")
    (check (search "All 1 test passed" text) "Rove ran the test system")
    (check (= 3 (length *cold*)) "a total row: expressions, branches, lines")))

(defun demo-warm ()
  (out "The same command again; the dependencies' fasls are in the coverage root now.~%~%")
  (multiple-value-bind (code text secs) (cl-repo-test "--coverage")
    (show text :only #'table-p)
    (out "  exit ~a after ~,1f s~%" code secs)
    (setf *warm* (total-row text))
    (check (equal *warm* '((24 29) (7 8) (17 22)))
           "expressions 24/29, branches 7/8, lines 17/22")
    (out "~%  cold run: expressions ~{~d/~d~}, lines ~{~d/~d~}; warm run: ~{~d/~d~}, ~{~d/~d~}~%"
         (first *cold*) (third *cold*) (first *warm*) (third *warm*))
    (if (equal *cold* *warm*)
        (out "  the same numbers cold and warm~%")
        (progn
          (out "  KNOWN ISSUE (cl-repository#342): on a cold root the load-time forms (the~%")
          (out "  defpackage, GRADE-LABEL's defun line) read as not run. Compiling rove in the~%")
          (out "  same image seems to drop their marks before the report. CI runs are cold.~%")))
    (check (equal (second *cold*) (second *warm*)) "branches agree cold and warm (7/8)")))

(defun demo-minimum ()
  (multiple-value-bind (code text) (cl-repo-test "--coverage-min" "90")
    (show text :only (lambda (l) (or (table-p l) (search "minimum" l) (starts-with "Error" l))))
    (out "  exit ~a~%" code)
    (check (eql code 1) "--coverage-min 90 → exit 1 (82.8% is under 90%)")
    (check (search "expression coverage 82.8% is under the minimum 90.0%" text)
           "the message names the metric, the total and the minimum"))
  (out "~%")
  (multiple-value-bind (code text) (cl-repo-test "--coverage-min" "80")
    (show text :only (lambda (l) (or (starts-with "  total" l) (search "minimum" l) (starts-with "Error" l))))
    (out "  exit ~a~%" code)
    (check (eql code 0) "--coverage-min 80 → exit 0"))
  (out "~%")
  (multiple-value-bind (code text) (cl-repo-test "--coverage-min" "150")
    (show text :only (lambda (l) (or (search "coverage-min" l) (starts-with "Error" l))))
    (out "  exit ~a~%" code)
    (check (and (eql code 1) (search "a percent from 0 to 100" text))
           "--coverage-min 150 is refused: a percent from 0 to 100")))

(defun read-text (path) (uiop:read-file-string path))

(defun lcov-summary (path source-lines)
  "Print what the LCOV file at PATH says: per file, the DA and branch lines,
   and the lines never run with their source text. → the lines never run."
  (let ((missed '()) (da 0) (da-hit 0) (branches '()))
    (dolist (l (lines (read-text path)))
      (cond ((starts-with "SF:" l) (out "  SF: ~a~%" (scrub (subseq l 3))))
            ((starts-with "DA:" l)
             (destructuring-bind (line count &rest checksum)
                 (mapcar (lambda (f) (parse-integer f :junk-allowed t)) (uiop:split-string (subseq l 3) :separator ","))
               (declare (ignore checksum))
               (incf da)
               (if (plusp count) (incf da-hit) (push line missed))))
            ((or (starts-with "BA:" l) (starts-with "BRDA:" l)) (push l branches))))
    (out "  DA lines ~d, ~d run, ~d never run~%" da da-hit (- da da-hit))
    (out "  branch lines: ~{~a~^ ~}~%" (reverse branches))
    (out "  never run:~%")
    (dolist (n (reverse missed))
      (out "    ~3d  ~a~%" n (nth (1- n) source-lines)))
    (reverse missed)))

(defvar *lisp-lcov* nil)

(defun demo-reports ()
  (let ((html (merge-pathnames "html/" *tmp*))
        (lcov (merge-pathnames "grades.lcov" *tmp*)))
    (setf *lisp-lcov* lcov)
    (multiple-value-bind (code text)
        (cl-repo-test "--coverage" "--coverage-html" (native html) "--coverage-lcov" (native lcov))
      (show text :only (lambda (l) (or (starts-with "; cl-repo: LCOV" l) (starts-with "; cl-repo: HTML" l))))
      (out "  exit ~a~%" code)
      (let ((pages (mapcar #'file-namestring (uiop:directory-files html))))
        (out "~%HTML (sb-cover's report, not committed): ~d files: ~{~a~^, ~}~%" (length pages) pages)
        (check (member "cover-index.html" pages :test #'string=) "cover-index.html written"))
      (check (probe-file lcov) "the LCOV file written")
      (out "~%LCOV (~d lines):~%" (length (lines (read-text lcov))))
      (let* ((src (lines (read-text (merge-pathnames "src/grades.lisp" *sample*))))
             (missed (lcov-summary lcov src)))
        (out "  sb-cover's BA: 2 = taken, 1 = not taken, 0 = not run~%")
        (out "  line 18 (SAFE-RATIO's NIL) reads as run: the constant has no code of its own.~%")
        (out "  The branch line BA:17,1 and the expression count (24/29) show the missed branch.~%")
        (check (equal missed '(24 25 26 27 28)) "never run: lines 24-28, GRADE-LABEL's body")))))

;;; 5: COVERAGE-BELOW-MINIMUM from Lisp ----------------------------------------------

(defun client-dir ()
  "The client this cl-repo runs (the launcher exports CL_REPOSITORY_CLIENT_DIR)."
  (let ((d (uiop:getenv "CL_REPOSITORY_CLIENT_DIR")))
    (and d (plusp (length d)) (uiop:ensure-directory-pathname d))))

(defun cov (name &rest args)
  (apply (find-symbol name "CL-REPOSITORY-CLIENT/COVERAGE") args))

(defun cov-sym (name) (find-symbol name "CL-REPOSITORY-CLIENT/COVERAGE"))

(defun demo-lisp ()
  (let ((dir (client-dir)))
    (unless (and dir (probe-file (merge-pathnames "cl-repository-client.asd" dir)))
      (error "CL_REPOSITORY_CLIENT_DIR is not set: run this under cl-repo run"))
    (out "(asdf:load-asd <client>/cl-repository-client.asd)  ; <client> = ~a~%"
         (car (last (pathname-directory dir))))
    (out "(asdf:load-system \"cl-repository-client/coverage\")~%")
    (asdf:load-asd (merge-pathnames "cl-repository-client.asd" dir))
    (let ((*error-output* (make-broadcast-stream)))
      (asdf:load-system "cl-repository-client/coverage"))
    (let* ((records (with-open-file (s *lisp-lcov*) (cov "READ-LCOV" s))))
      (out "~%(read-lcov <tmp>/grades.lcov) → ~d record; (print-coverage-summary records):~%" (length records))
      (let ((text (with-output-to-string (s)
                    (cov "PRINT-COVERAGE-SUMMARY" records :directory *sample* :stream s))))
        (show (scrub text) :prefix "  "))
      (out "  KNOWN ISSUE (cl-repository#343): with no expression counts the header shifts left:~%")
      (out "  the columns are branches and lines.~%")
      (multiple-value-bind (percent metric) (cov "COVERAGE-METRIC" records)
        (out "(coverage-metric records) → ~,2f, ~s (no expression counts in an LCOV file)~%" percent metric)
        (check (and (string= metric "line") (< 77.2 percent 77.3)) "the LCOV alone gives the line metric, 77.27%"))
      (let ((below (cov-sym "COVERAGE-BELOW-MINIMUM"))
            (seen nil))
        (out "~%(handler-bind ((coverage-below-minimum ...)) (check-coverage-minimum records 90)):~%")
        (let ((result
                (handler-bind ((condition
                                 (lambda (c)
                                   (when (typep c below)
                                     (setf seen c)
                                     (out "  signalled ~s, an ERROR: ~:[no~;yes~]~%" (type-of c) (typep c 'error))
                                     (out "  report: ~a~%" c)
                                     (out "  percent ~,2f, minimum ~a, metric ~s~%"
                                          (cov "COVERAGE-BELOW-MINIMUM-PERCENT" c)
                                          (cov "COVERAGE-BELOW-MINIMUM-MINIMUM" c)
                                          (cov "COVERAGE-BELOW-MINIMUM-METRIC" c))
                                     (let ((r (find-restart 'continue c)))
                                       (out "  restart CONTINUE: ~a → invoked~%" r)
                                       (invoke-restart r))))))
                  (cov "CHECK-COVERAGE-MINIMUM" records 90))))
          (out "  check-coverage-minimum returned ~,2f~%" result)
          (check (and seen (typep seen 'error)) "COVERAGE-BELOW-MINIMUM signalled, an ERROR")
          (check (and result (< 77.2 result 77.3)) "CONTINUE accepts the coverage: the percent comes back"))
        (out "~%without a handler (handler-case, as the CLI's exit 1):~%")
        (let ((r (handler-case (cov "CHECK-COVERAGE-MINIMUM" records 90)
                   (error (e) e))))
          (out "  → ~s~%" (type-of r))
          (check (typep r below) "unhandled, it is an error"))
        (let ((r (cov "CHECK-COVERAGE-MINIMUM" records 75)))
          (out "(check-coverage-minimum records 75) → ~,2f, no signal~%" r)
          (check (< 77.2 r 77.3) "above the minimum: no condition"))
        (let ((r (handler-case (cov "CHECK-COVERAGE-MINIMUM" '() 10) (error (e) e))))
          (out "(check-coverage-minimum '() 10) → ~a~%" r)
          (check (typep r below) "no data counts as under the minimum"))))))

;;; 6: coverage.py --------------------------------------------------------------------

(defparameter +coverage-py+ "coverage==7.18.0")

(defun uv (&rest args)
  (run (list* "uv" "run" "--no-project" "--quiet" "--with" +coverage-py+ "python" args)
       (merge-pathnames "python/" *here*)
       :env (list (cons "COVERAGE_FILE" (native (merge-pathnames ".coverage" *tmp*)))
                  (cons "PYTHONDONTWRITEBYTECODE" "1"))))

(defun demo-python ()
  (let ((lcov (merge-pathnames "python.lcov" *tmp*)))
    (out "python/grades.py: the same three functions, python/test_grades.py the same tests.~%")
    (out "$ uv run --no-project --with ~a python -m coverage run --branch --source=grades -m unittest -v test_grades~%" +coverage-py+)
    (multiple-value-bind (code text) (uv "-m" "coverage" "run" "--branch" "--source=grades" "-m" "unittest" "-v" "test_grades")
      (show text)
      (check (eql code 0) "the Python tests pass"))
    (out "$ ... python -m coverage report -m~%")
    (multiple-value-bind (code text) (uv "-m" "coverage" "report" "-m")
      (declare (ignore code))
      (show text)
      (check (search "21, 29" text) "coverage.py: missing lines 21 (return None) and 29 (grade_label's body)"))
    (out "$ ... python -m coverage lcov -o <tmp>/python.lcov~%")
    (uv "-m" "coverage" "lcov" "-o" (native lcov))
    (let* ((src (lines (read-text (merge-pathnames "python/grades.py" *here*))))
           (lisp (first (with-open-file (s *lisp-lcov*) (cov "READ-LCOV" s))))
           (py (first (with-open-file (s lcov) (cov "READ-LCOV" s)))))
      (out "~%The Python LCOV:~%")
      (lcov-summary lcov src)
      (out "~%Side by side (both LCOV files read by the client's READ-LCOV):~%")
      (out "  ~28a ~30a ~a~%" "" "cl-repo (sb-cover)" "coverage.py 7.18.0")
      (flet ((row (name lh la ph pa)
               (out "  ~28a ~30a ~a~%" name
                    (format nil "~d/~d  ~5,1f%" lh la (pct (list lh la)))
                    (format nil "~d/~d  ~5,1f%" ph pa (pct (list ph pa))))))
        (row "lines (Python: statements)"
             (cov "FILE-COVERAGE-LINES-HIT" lisp) (cov "FILE-COVERAGE-LINES" lisp)
             (cov "FILE-COVERAGE-LINES-HIT" py) (cov "FILE-COVERAGE-LINES" py))
        (row "branches"
             (cov "FILE-COVERAGE-BRANCHES-HIT" lisp) (cov "FILE-COVERAGE-BRANCHES" lisp)
             (cov "FILE-COVERAGE-BRANCHES-HIT" py) (cov "FILE-COVERAGE-BRANCHES" py))
        (out "  ~28a ~30a ~a~%" "expressions" (format nil "~{~d/~d~}  ~5,1f%" (first *warm*) (pct (first *warm*)))
             "-")
        (out "  ~28a ~30a ~a~%" "never run" "SAFE-RATIO's NIL, GRADE-LABEL" "safe_ratio's None, grade_label"))
      (check (and (= 7 (cov "FILE-COVERAGE-BRANCHES-HIT" lisp) (cov "FILE-COVERAGE-BRANCHES-HIT" py))
                  (= 8 (cov "FILE-COVERAGE-BRANCHES" lisp) (cov "FILE-COVERAGE-BRANCHES" py)))
             "branches agree: 7 of 8 taken on both sides, the zero divisor the one missed")
      (out "  Lines differ in kind: a Lisp line counts every line a form spans (GRADE-LABEL's~%")
      (out "  case is 5 lines), coverage.py counts statements (its dict lookup is 1).~%"))))

;;; Entry --------------------------------------------------------------------------------

(defun version-line (command)
  (multiple-value-bind (code text) (run command *here*)
    (declare (ignore code))
    (or (find-if (lambda (l) (and (shown-line-p l) (notany (lambda (p) (search p l)) '("WARNING"))))
                 (lines text))
        "?")))

(defun run-demos ()
  (let* ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
         (*here* (asdf:system-source-directory "harness-demos-coverage"))
         (*sample* (merge-pathnames "sample/" *here*))
         (*tmp* (uiop:ensure-directory-pathname
                 (merge-pathnames (format nil "coverage-demo-~36r" (random (expt 36 8) (make-random-state t)))
                                  (uiop:temporary-directory)))))
    (ensure-directories-exist *tmp*)
    (unwind-protect
         (progn
           (out "~a~%" (scrub (version-line '("cl-repo" "--version"))))
           (out "~a ~a on ~a, ~a~%" (lisp-implementation-type) (lisp-implementation-version)
                (software-type) (version-line '("uv" "--version")))
           (section "1. cl-repo test --coverage, cold: the per-file and total table" (demo-cold))
           (section "2. The same, warm" (demo-warm))
           (section "3. --coverage-min: exit 1 under the minimum" (demo-minimum))
           (section "4. --coverage-html and --coverage-lcov" (demo-reports))
           (section "5. COVERAGE-BELOW-MINIMUM and CONTINUE, from Lisp" (demo-lisp))
           (section "6. coverage.py on the same module" (demo-python)))
      (uiop:delete-directory-tree *tmp* :validate t :if-does-not-exist :ignore))
    (banner "Summary")
    (out "~d checks, ~d failed~@[, sections stopped on an error: ~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (and (zerop *mismatches*) (null *failed-sections*))))
