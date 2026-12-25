(in-package #:harness-demos-ui-hello-world)

;;;; Two ways to start: the greeter for a person on one backend, or the tour,
;;;; which takes the same steps on all four and prints what happened.

;;; Reading a run, the way a test or an agent does ----------------------------------

(defun text-at (run key-path)
  "The string of the text node at KEY-PATH (an empty text has no name)."
  (or (getf (ui:ui-tree :run run :root key-path) :name) ""))

(defun layout (run)
  "The alternative the run's rules chose for the form: :ONE-ROW or :STACKED."
  (getf (first (ui:ui-choices :run run)) :chosen))

(defun enabled-p (run key-path)
  "True unless the node at KEY-PATH is disabled."
  (getf (ui:ui-tree :run run :root key-path) :enabled t))

;;; The script: the same calls for every backend ---------------------------------------

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (ok what)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "    FAILED: ~a~%" what)))

(defun script (run expected-layout &key (after-step (constantly nil)))
  "Use the greeter through UI-ACT and check what it shows. AFTER-STEP, a function
of a label, is called when the greeter opens and after each step (a recorder
takes its frame there). -> the layouts the form had: as the run started, and
after its display said it had room for only 20 columns."
  (flet ((act (key action &optional value)
           (if value
               (ui:ui-act (list "hello" "form" key) action :value value :run run)
               (ui:ui-act (list "hello" "form" key) action :run run)))
         (shown (label)
           (format t "    ~22a ~s~%" label (text-at run '("hello" "greeting"))))
         (step-done (label)
           (funcall after-step label)))
    (let ((first-layout (layout run)))
      (check (eq first-layout expected-layout) "the layout the rule gives this backend")
      (check (not (enabled-p run '("hello" "form" "greet"))) "Greet is disabled without a name")
      (check (equal (text-at run '("hello" "hint")) "Type a name to be greeted.") "the first hint")
      (step-done "The greeter opens")
      (act "name" :change "Ada")
      (check (enabled-p run '("hello" "form" "greet")) "Greet is enabled with a name")
      (step-done "Type a name")
      (act "greet" :click)
      (shown "after one Greet:")
      (check (equal (text-at run '("hello" "greeting")) "Hello, Ada.") "the plain greeting")
      (step-done "Greet")
      (act "greet" :click)
      (step-done "Greet again")
      (act "greet" :click)
      (shown "after three:")
      (check (equal (text-at run '("hello" "greeting")) "HELLO, ADA!") "the loud greeting")
      (step-done "Greet a third time")
      ;; A fact changes, not the model: the display now has 20 columns.
      (ui:ui-call (lambda () (ui:ui-set-view-fact run :display :columns 20)) :run run :wait t)
      (check (eq (layout run) :stacked) "a narrow display gets the stacked form")
      (check (equal (text-at run '("hello" "greeting")) "HELLO, ADA!") "the model is untouched")
      (step-done "The display reports 20 columns")
      (let ((narrow-layout (layout run)))
        (act "reset" :click)
        (check (equal (text-at run '("hello" "greeting")) "") "Reset clears the greeting")
        (step-done "Reset")
        (list first-layout narrow-layout)))))

;;; The tour ---------------------------------------------------------------------------

(defclass quiet-log (log:log-backend) ()
  (:documentation "Drops the record UI-ACT logs for each action."))

(defmethod log:backend-log ((backend quiet-log) level logger-name message &key fields layout format)
  (declare (ignore level logger-name message fields layout format))
  nil)

(defun expected-layout (name)
  "What *VIEW-RULES* say for backend NAME's columns, worked out by hand."
  (let ((columns (backend-columns name)))
    (if (and columns (>= columns 60)) :one-row :stacked)))

(defun visit (name)
  "Run the script on backend NAME and print a line about it."
  (destructuring-bind (&key columns about) (rest (assoc name *backends*))
    (format t "~%~(~a~): ~a; reports ~:[no columns~;~:*~d columns~]~%" name about columns)
    (let ((layouts
            (if (member name '(:headless :tui))
                (let ((run (make-stepped-run name)))
                  (unwind-protect
                       (progn
                         (when (eq name :tui)
                           (format t "~{    |~a|~%~}" (tui:ui-tui-screen run)))
                         (script run (expected-layout name)))
                    (ui:ui-stop run)))
                (run-with-loop name :script (lambda (run)
                                              (script run (expected-layout name)))))))
      (check layouts "the script ran")
      (format t "    form: ~{~(~a~), then ~(~a~) at 20 columns~}~%" layouts))))

(defun tour ()
  "The script on every backend. Call it on the process's main thread.
-> true when every check held."
  (setf *checks* 0 *failures* 0)
  (let ((log:*log-backend* (make-instance 'quiet-log))
        (log:*log-async* nil))
    (dolist (entry *backends*)
      (handler-case (visit (first entry))
        (error (condition)
          (incf *failures*)
          (format t "    STOPPED: ~a~%" condition)))))
  (format t "~%~d checks, ~d failed~%" *checks* *failures*)
  (zerop *failures*))

;;; main ------------------------------------------------------------------------------

(defun main (&optional (arguments (uiop:command-line-arguments)))
  "With tui, webview or iup: the greeter for you on that backend, until you
close it. With no argument: the tour."
  (let ((name (first arguments)))
    (cond ((null name)
           (uiop:quit (if (tour) 0 1)))
          ((member name '("tui" "webview" "iup") :test #'equal)
           (run-with-loop (intern (string-upcase name) :keyword))
           (uiop:quit 0))
          (t
           (format *error-output* "usage: [tui | webview | iup]~%")
           (uiop:quit 2)))))
