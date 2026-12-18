(in-package #:harness-demos-exit-hooks-lisps)

(defvar *checks* 0)
(defvar *bad* 0)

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

(defun say (text)
  "An exit hook body: print TEXT and flush, the image is going away."
  (format t "  exit hook: ~A~%" text)
  (finish-output))

(defun close-log () (say "close the log (added first, runs last)"))
(defun stop-workers () (say "stop the workers"))
(defun broken-hook () (error "disk full while saving state"))
(defun flush-metrics () (say "flush metrics (added last, runs first)"))
(defun never-runs () (say "this hook was removed and must not run"))

(defun exit-hooks ()
  (section "exit hooks")
  (format t "  exit-hooks-supported-p: ~S~%" (proc:exit-hooks-supported-p))
  (proc:add-exit-hook 'close-log)
  (proc:add-exit-hook 'stop-workers)
  (proc:add-exit-hook 'broken-hook)
  (proc:add-exit-hook 'never-runs)
  (proc:add-exit-hook 'flush-metrics)
  (proc:add-exit-hook 'stop-workers)
  (check "adding stop-workers again keeps one entry in its place"
         (= 1 (count 'stop-workers (proc:exit-hooks))))
  (check "remove-exit-hook never-runs -> T" (eq t (proc:remove-exit-hook 'never-runs)))
  (check "removing it again -> NIL" (null (proc:remove-exit-hook 'never-runs)))
  (format t "  run order at exit: ~(~{~A~^ ~}~)~%" (proc:exit-hooks))
  (check "newest first"
         (equal '(flush-metrics broken-hook stop-workers close-log) (proc:exit-hooks))))

(defun bad-designator ()
  (section "a bad hook designator, fixed with the store-value restart")
  (let ((hook (handler-bind ((type-error
                               (lambda (e)
                                 (format t "  ~A: ~A~%" (type-of e)
                                         (one-line e))
                                 (format t "  restart store-value #'close-log~%")
                                 (invoke-restart 'store-value #'close-log))))
                (proc:add-exit-hook 42))))
    (check "store-value registered the function"
           (and (eq hook #'close-log) (member #'close-log (proc:exit-hooks))))
    (proc:remove-exit-hook #'close-log)))

(defun wait-for (place-fn)
  (loop repeat 100 until (funcall place-fn) do (sleep 0.05)))

(defun ctrl-c-caught ()
  (let ((caught (handler-case
                    (progn (proc:raise-signal :int)
                      (wait-for (constantly nil))
                      nil)
                  (proc:user-interrupt (c)
                    (format t "  handler-case caught ~A~%" (type-of c))
                    t))))
    (check "handler-case on user-interrupt catches raise-signal :int" caught)))

(defun ctrl-c ()
  (section "Ctrl-C (SIGINT) as user-interrupt")
  (format t "  user-interrupt-supported-p: ~S~%" (proc:user-interrupt-supported-p))
  (ctrl-c-caught)
  (let ((seen 0) (resumed nil))
    (handler-bind ((proc:user-interrupt
                     (lambda (c)
                       (incf seen)
                       (format t "  handler-bind saw ~A, restarts: ~(~{~A~^ ~}~)~%" (type-of c)
                               (mapcar #'restart-name (compute-restarts c)))
                       (format t "  restart continue~%")
                       (continue c))))
      (proc:raise-signal :int)
      (wait-for (lambda () (plusp seen)))
      (setf resumed t))
    (check "continue resumed the interrupted code" (and (= seen 1) resumed))))

(defun ctrl-c-catch-only ()
  "Miser: Ctrl-C is caught, but Miser offers CONTINUE only after the handlers
ran, so USER-INTERRUPT-SUPPORTED-P is NIL and nothing resumes."
  (section "Ctrl-C (SIGINT) as user-interrupt: catch only")
  (format t "  user-interrupt-supported-p: ~S~%" (proc:user-interrupt-supported-p))
  (ctrl-c-caught)
  (let ((restart :unseen))
    (handler-case
        (handler-bind ((proc:user-interrupt
                         (lambda (c) (setf restart (find-restart 'continue c)))))
          (proc:raise-signal :int)
          (wait-for (constantly nil)))
      (proc:user-interrupt () nil))
    (format t "  continue restart while the handlers run: ~:[none~;~:*~A~]~%" restart)
    (check "no continue to resume with: the handler unwinds instead" (null restart))))

(defun run-demos ()
  (setf *checks* 0 *bad* 0)
  (format t "~A ~A on ~A ~A, process-protocol ~A~%"
          (lisp-implementation-type) (lisp-implementation-version)
          (software-type) (machine-type)
          (asdf:component-version (asdf:find-system "process-protocol")))
  (exit-hooks)
  (bad-designator)
  (cond ((proc:user-interrupt-supported-p) (ctrl-c))
        ((find :miser *features*) (ctrl-c-catch-only))
        (t (format t "~%  no user-interrupt on this Lisp~%")))
  (format t "~%~D checks, ~D failed; now quitting, the hooks run next~%" *checks* *bad*)
  (finish-output)
  (zerop *bad*))
