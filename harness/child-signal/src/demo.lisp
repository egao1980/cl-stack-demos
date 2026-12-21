(in-package #:harness-demos-child-signal)

(defvar *checks* 0)
(defvar *bad* 0)
(defvar *outer-restarts* nil)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *bad*))
  (format t "  [~:[FAIL~;ok~]] ~A~%" ok label)
  ok)

(defun section (title)
  (format t "~%== ~A~%" title))

(defun one-line (condition)
  "CONDITION's text on one line, runs of blanks squeezed."
  (let ((*print-pretty* nil))
    (with-output-to-string (out)
      (let ((blank nil))
        (loop for ch across (princ-to-string condition)
              do (if (member ch '(#\Space #\Newline #\Tab))
                     (setf blank t)
                     (progn (when blank (write-char #\Space out) (setf blank nil))
                       (write-char ch out))))))))

(defun restart-names (condition)
  "Names of the restarts CONDITION offers, without the toplevel ones."
  (loop for r in (compute-restarts condition)
        for name = (restart-name r)
        when (and name (not (member r *outer-restarts*))) collect name))

(defun child-script ()
  "The child program shipped with this demo."
  (uiop:native-namestring
   (merge-pathnames "child.sh"
                    (asdf:system-source-directory "harness-demos-child-signal"))))

(defun launch-child (mode &rest keys)
  "Launch the demo's own child script in MODE."
  (apply #'proc:launch (list "/bin/sh" (child-script) mode) keys))

(defun drain-lines (stream)
  "All lines left on STREAM up to EOF; blocks until the child closes it."
  (loop for line = (read-line stream nil :eof)
        until (eq line :eof)
        collect line))

(defun await-ready (handle)
  (let ((line (read-line (proc:stdout handle) nil :eof)))
    (check "the child printed ready before any signal"
           (equal line "ready"))))

(defun call-with-child (mode fn &rest keys)
  "Run FN on a child in MODE, stopping the child if FN unwinds early."
  (let ((handle (apply #'launch-child mode keys)))
    (unwind-protect (funcall fn handle)
      (when (proc:alive-p handle)
        (handler-case (proc:kill handle :force t)
          (proc:process-error () nil))
        (handler-case (proc:wait handle :timeout 5)
          (proc:process-error () nil))))))

(defun direct-int ()
  (section "explicit :signal :int to a child, with :force t present")
  (call-with-child "int"
    (lambda (h)
      (await-ready h)
      (format t "  handle ~S, pid ~S~%" h (proc:pid h))
      (let ((result (proc:kill h :signal :int :force t)))
        (format t "  (kill h :signal :int :force t) => ~S~%" result)
        (check "kill returned T" (eq result t)))
      (let ((lines (drain-lines (proc:stdout h)))
            (code (proc:wait h :timeout 5)))
        (format t "  stdout ~S, exit code ~S~%" lines code)
        (check "the executed child caught SIGINT and exited 40 (not killed by :force t)"
               (and (equal lines '("child caught INT")) (eql code 40)))))))

(defun direct-by-number ()
  (section "numeric signal number")
  (call-with-child "int"
    (lambda (h)
      (await-ready h)
      (let ((number (proc:signal-number :int)))
        (format t "  signal-number :int => ~S~%" number)
        (check "kill returned T for a number"
               (eq (proc:kill h :signal number) t)))
      (let ((lines (drain-lines (proc:stdout h)))
            (code (proc:wait h :timeout 5)))
        (format t "  stdout ~S, exit code ~S~%" lines code)
        (check "the child caught SIGINT and exited 40"
               (and (equal lines '("child caught INT")) (eql code 40)))))))

(defun group-signal ()
  (section "explicit :signal :term with :tree t to the child's process group")
  (call-with-child "group"
                   (lambda (h)
                     (await-ready h)
                     (format t "  supports-p :process-group => ~S, pid ~S~%"
                             (proc:supports-p :process-group) (proc:pid h))
                     (check "kill :signal :term :tree t returned T"
                            (eq (proc:kill h :signal :term :tree t) t))
                     (let ((lines (drain-lines (proc:stdout h)))
                           (code (proc:wait h :timeout 5)))
                       (format t "  stdout ~S, exit code ~S~%" lines code)
                       (check "parent and grandchild both caught SIGTERM"
                              (and (member "parent caught TERM" lines :test #'equal)
                                   (member "grandchild caught TERM" lines :test #'equal)))
                       (check "parent exited 42 from its trap" (eql code 42))))
                   :process-group t))

(defun tree-without-group ()
  (section "a failure path: :tree t on a handle launched without :process-group, fixed with continue")
  (call-with-child "term"
    (lambda (h)
      (await-ready h)
      (let ((signalled nil))
        (handler-bind ((proc:process-group-error
                         (lambda (c)
                           (setf signalled (type-of c))
                           (format t "  signalled ~S~%" signalled)
                           (format t "  report: ~A~%" (one-line c))
                           (format t "  restarts: ~S~%" (restart-names c))
                           (format t "  continue → send the same signal to the direct child only~%")
                           (continue c))))
          (let ((result (proc:kill h :signal :term :tree t)))
            (check "kill returned T after continue" (eq result t))))
        (check "the condition was PROCESS-GROUP-ERROR"
               (eq signalled 'proc:process-group-error))
        (let ((lines (drain-lines (proc:stdout h)))
              (code (proc:wait h :timeout 5)))
          (format t "  stdout ~S, exit code ~S~%" lines code)
          (check "the direct child caught SIGTERM and exited 41"
                 (and (equal lines '("child caught TERM")) (eql code 41))))))))

(defun unknown-signal ()
  (section "a failure path: an unknown signal name, fixed with use-value")
  (call-with-child "term"
    (lambda (h)
      (await-ready h)
      (let ((signalled nil))
        (handler-bind ((proc:process-signal-error
                         (lambda (c)
                           (setf signalled (type-of c))
                           (format t "  signalled ~S~%" signalled)
                           (format t "  report: ~A~%" (one-line c))
                           (format t "  restarts: ~S~%" (restart-names c))
                           (format t "  use-value :term~%")
                           (invoke-restart 'use-value :term))))
          (let ((result (proc:kill h :signal :sigbogus)))
            (check "kill returned T after use-value" (eq result t))))
        (check "the condition was PROCESS-SIGNAL-ERROR"
               (eq signalled 'proc:process-signal-error))
        (let ((lines (drain-lines (proc:stdout h)))
              (code (proc:wait h :timeout 5)))
          (format t "  stdout ~S, exit code ~S~%" lines code)
          (check "use-value :term sent SIGTERM; the child exited 41"
                 (and (equal lines '("child caught TERM")) (eql code 41))))))))

(defun run-demos ()
  "Run the explicit child-signal demos and return true when every check passed."
  (setf *checks* 0 *bad* 0)
  (format t "~A ~A on ~A ~A, process-protocol ~A, process-backend-uiop ~A~%"
          (lisp-implementation-type) (lisp-implementation-version)
          (software-type) (machine-type)
          (asdf:component-version (asdf:find-system "process-protocol"))
          (asdf:component-version (asdf:find-system "process-backend-uiop")))
  (let ((*outer-restarts* (compute-restarts)))
    (if (uiop:os-windows-p)
        (format t "~%  skipped on Windows: explicit child signals need targeted Ctrl+Break (egao1980/process-backend-uiop#45); POSIX signals are delivered on Linux and macOS~%")
        (progn
          (direct-int)
          (direct-by-number)
          (group-signal)
          (tree-without-group)
          (unknown-signal))))
  (format t "~%~D checks, ~D failed~%" *checks* *bad*)
  (finish-output)
  (zerop *bad*))
