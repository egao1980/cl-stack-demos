;;;; The tour. Section 4 runs the desk of desk.lisp in a second Lisp on a real
;;;; pty; a terminal emulator plays the screen.

(in-package #:harness-demos-tui-loop)

;;; Output and checks --------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (format t "~&~?~%" control args))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check and print it. Returns ACTUAL."
  (incf *checks*)
  (cond ((funcall test expected actual) (out "  ok  ~A" label))
        (t (incf *mismatches*)
           (out "  !!  ~A~%      expected ~S~%      got      ~S" label expected actual)))
  actual)

(defmacro section (title &body body)
  `(progn
     (out "~%== ~A" ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "!! section stopped on an error: ~A (~S)" c (type-of c))))
     (finish-output)))

(defun show (lines)
  (dolist (line lines) (out "  | ~A" (string-right-trim " " line))))

;;; 1. Tables ----------------------------------------------------------------

(defun demo-tables ()
  (let ((table (release-table)))
    (dolist (width '(60 36))
      (out "  width ~D:" width)
      (show (w:table-lines table width)))
    (multiple-value-bind (lines kinds runs) (w:table-render table 60)
      (declare (ignore lines))
      (check (count :footer kinds) 1 "one footer line")
      (check (loop for run in (nth (position :row kinds) runs)
                   when (eql 2 (tp:style-foreground (w:text-run-style run)))
                     collect (w:text-run-text run))
             '("done") "only the word 'done' is green in the first row"))))

;;; 2. bar_format --------------------------------------------------------------

(defparameter *bar-formats*
  ;; recorded: tqdm 4.70.1, tqdm.format_meter(17, 40, 8.0, prefix="Copy", bar_format=...)
  '(("{desc}: {percentage:3.0f}%|{bar:20}| {n_fmt}/{total_fmt} {rate_fmt}{postfix}"
     "Copy:  42%|████████▌           | 17/40  2.12it/s")
    ("{desc:<12}[{bar}] {elapsed_s:7.2f}s"
     "Copy        [████▎     ]    8.00s")))

(defun demo-bar-format ()
  (loop for (format expected) in *bar-formats*
        do (out "  ~A" format)
           (show (list (check (values (w:format-meter 17 40 8d0 :prefix "Copy" :bar-format format))
                              expected "equals tqdm 4.70.1"))))
  (show (list (check (handler-bind ((w:meter-format-error
                                      (lambda (c)
                                        (out "  condition: ~A" c)
                                        (use-value "soon" c))))
                       (values (w:format-meter 17 40 8d0 :bar-format "{n}/{total}, ready {eta}")))
                     "17/40, ready soon" "a wrong field, answered by USE-VALUE"))))

;;; 3. The end of a program ------------------------------------------------------

(defclass probe ()
  ((ends :initform '() :accessor probe-ends)))

(defmethod tui:tui-init ((probe probe))
  ;; a tick far away: a sent message must not wait for it
  (values :ready (tui:tick 60)))

(defmethod tui:tui-update ((probe probe) model message)
  (cond ((eq message :fail) (error "the update failed"))
        ((eq message :stop) (values :stopped :quit))
        (t model)))

(defmethod tui:tui-view ((probe probe) model canvas)
  (tui:draw-text canvas 0 0 (string model)))

(defmethod tui:tui-end ((probe probe) model reason)
  (push (list model reason) (probe-ends probe)))

(defclass sender (probe) ((message :initarg :message :reader sender-message))
  (:documentation "A probe that gets MESSAGE from another thread."))

(defmethod tui:tui-init ((sender sender))
  (let ((message (sender-message sender)))
    (values :ready (tui:batch (tui:tick 60) (tui:task (if (functionp message) message (lambda () message)))))))

(defun run-to-end (message)
  "A headless run that gets MESSAGE. → (values ends seconds condition)."
  (let* ((probe (make-instance 'sender :message message))
         (start (get-internal-real-time))
         (tui (headless:make-headless-tui probe :cols 20 :rows 2))
         (condition (handler-case (progn (headless:tui-result tui :timeout 20) nil)
                      (error (c) c))))
    (values (probe-ends probe)
            (/ (- (get-internal-real-time) start) internal-time-units-per-second)
            condition)))

(defun demo-end ()
  (multiple-value-bind (ends seconds condition) (run-to-end :stop)
    (check condition nil "the run ended without a condition")
    (check ends '((:stopped :quit)) "TUI-END once, with the last model and :QUIT")
    (check (< seconds 5) t "the message did not wait for the tick due in 60 s"))
  (multiple-value-bind (ends seconds condition) (run-to-end :fail)
    (declare (ignore seconds))
    (check ends '((:ready :error)) "an error in TUI-UPDATE: TUI-END gets :ERROR")
    (check (princ-to-string condition) "the update failed" "and the caller still gets the error"))
  (multiple-value-bind (ends seconds condition)
      (run-to-end (lambda () (error "the worker failed")))
    (declare (ignore seconds))
    (check ends '((:ready :error)) "an error in a TASK ends the run the same way")
    (check (princ-to-string condition) "the worker failed" "with the worker's own condition")))

;;; 4. The desk on a pty -----------------------------------------------------------

(defstruct session pty terminal)

(defparameter *desk-command*
  '("cl-repo" "run" "--" "sbcl" "--noinform" "--non-interactive" "--no-userinit"
    "--eval" "(require :asdf)"
    "--eval" "(let ((*standard-output* (make-broadcast-stream)) (*error-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-tui-loop))"
    "--eval" "(harness-demos-tui-loop:run-desk)"))

(defun screen (session)
  (getf (tp:terminal-snapshot (session-terminal session) :cells nil) :lines))

(defun on-screen-p (session text)
  (some (lambda (line) (search text line)) (screen session)))

(defun pump (session)
  "Hand on what the program wrote. → NIL when it is gone."
  (let ((octets (pty:pty-read (session-pty session) :timeout 0.05)))
    (when octets
      (tp:terminal-feed (session-terminal session) octets)
      (let ((replies (tp:terminal-take-replies (session-terminal session))))
        (when (plusp (length replies)) (pty:pty-write (session-pty session) replies)))
      t)))

(defun wait-for (session text &key (timeout 60))
  (loop with deadline = (+ (get-internal-real-time) (* timeout internal-time-units-per-second))
        until (on-screen-p session text)
        do (unless (pump session)
             (error "The program ended before ~S was on the screen:~%~{~A~%~}" text (screen session)))
           (when (> (get-internal-real-time) deadline)
             (error "No ~S on the screen after ~D s:~%~{~A~%~}" text timeout (screen session)))))

(defun send-keys (session string)
  (pty:pty-write (session-pty session)
                 (map '(vector (unsigned-byte 8)) #'char-code string)))

(defun ctrl (letter)
  (string (code-char (logand 31 (char-code letter)))))

(defun desk-session (after-step)
  "Play the session. AFTER-STEP is called with a label and the SESSION's terminal."
  (tp:with-terminal (terminal :cols 60 :rows 19)
    (pty:with-pty (pty *desk-command*
                       :cols 60 :rows 19)
      (let ((session (make-session :pty pty :terminal terminal)))
        (flet ((step-done (label) (funcall after-step label terminal)))
          (wait-for session "^Q quit")
          (step-done "The desk starts")
          (send-keys session "see @tui-b")
          (wait-for session "@tui-backend-tty")
          (step-done "The names arrive after the typing: the menu opens by itself")
          (send-keys session (string #\Return))
          (send-keys session (ctrl #\O))
          (wait-for session "note:")
          (step-done "^O: a child process has the terminal")
          (pty:pty-resize pty 72 19)
          (tp:terminal-resize terminal 72 19)
          (send-keys session "ship it today")
          (wait-for session "ship it today")
          (step-done "Typed into the child; the window got wider meanwhile")
          (send-keys session (string #\Return))
          (wait-for session "now 72 columns")
          (step-done "The desk is back, 72 columns wide, with the note")
          (send-keys session (ctrl #\X))
          (wait-for session "ended with code 3")
          (step-done "^X: a child that fails; CONTINUE keeps the desk")
          (send-keys session (ctrl #\B))
          (loop for part in '(" 20%" " 60%" "100%")
                do (wait-for session part)
                   (step-done (format nil "^B: the build at ~A" (string-left-trim " " part))))
          (send-keys session (ctrl #\Q))
          (wait-for session "desk closed")
          (step-done "^Q: TUI-END writes to the shell's screen")
          (loop while (pump session))
          (values (pty:pty-wait pty :timeout 20)))))))

(defun demo-desk ()
  (let ((screens '()))
    (let ((code (desk-session
                 (lambda (label terminal)
                   (let ((snapshot (tp:terminal-snapshot terminal)))
                     (push (cons label snapshot) screens)
                     (out "~%  ~A" label)
                     (show (let ((lines (getf snapshot :lines)))
                             (subseq lines 0 (1+ (or (position "" lines :test #'string/=
                                                                        :from-end t)
                                                     0))))))))))
      (setf screens (nreverse screens))
      (out "")
      (flet ((lines (n) (getf (cdr (nth n screens)) :lines))
             (kind (n) (getf (cdr (nth n screens)) :screen)))
        (check code 0 "the program ended with code 0")
        (check (list (kind 0) (kind 2) (kind 4) (kind 9)) '(:alternate :primary :alternate :primary)
               "the child and the shell get the normal screen, the desk the alternate one")
        (check (and (find "child: terminal 19 60, line mode" (lines 2) :test #'string=) t) t
               "the child found the terminal at 19x60 in line mode")
        (check (length (first (lines 0))) 60 "the table was 60 columns wide")
        (check (length (first (lines 4))) 72 "and 72 after the child")
        (check (every (lambda (cell) (tp:style-inverse (tp:cell-style cell)))
                      (aref (getf (cdr (nth 0 screens)) :cells) 18))
               t "the status line fills its row")
        (check (nth 10 (lines 4)) "notes   ship it today" "the note after its tab stop")
        (check (and (find "desk closed (quit), notes ship it today" (lines 9) :test #'string=) t) t
               "TUI-END's line is on the normal screen")))))

;;; Run ------------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check held and no section failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (section "1. Tables: ratio columns, a footer, row styles, styled cells" (demo-tables))
  (section "2. Progress: tqdm's bar_format" (demo-bar-format))
  (section "3. TUI-END and messages from other threads" (demo-end))
  (section "4. A program on a real pty that lends its terminal to a child" (demo-desk))
  (out "~%~D checks, ~D failed; ~D section~:P stopped." *checks* *mismatches*
       (length *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
