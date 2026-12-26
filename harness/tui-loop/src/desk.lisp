;;;; A small release desk for a real terminal: a table, a progress bar and an
;;;; input line. Ctrl-O lends the terminal to a child process that asks for a
;;;; note; Ctrl-X starts a child that fails; Ctrl-B runs the bar; Ctrl-Q quits.

(in-package #:harness-demos-tui-loop)

(defparameter *releases*
  '(("tui-protocol" "done" 61) ("tui-backend-tty" "waiting" 18)
    ("tui-markdown" "done" 44) ("ui-backend-tui" "waiting" 97)))

(defparameter *child-script*
  "if stty -a | grep -q -e '-icanon'; then mode=raw; else mode=line; fi
echo \"child: terminal $(stty size), $mode mode\"
printf 'note: '
IFS= read -r line
printf '%s' \"$line\" > \"$1\""
  "Tells what terminal it was given, then reads one line into the file $1.")

(define-condition child-failed (error)
  ((code :initarg :code :reader child-failed-code))
  (:report (lambda (c s) (format s "the child ended with code ~D" (child-failed-code c)))))

(defun run-child (script &rest args)
  "Run SCRIPT with sh on this process's own terminal."
  (let ((code (process:run (list* "sh" "-c" script "sh" args)
                           :input :inherit :output :inherit :error-output :inherit)))
    (unless (eql code 0) (error 'child-failed :code code))))

(defun ask-for-note ()
  "The note the user typed into the child, as the message (:NOTE text)."
  (uiop:with-temporary-file (:pathname file)
    (run-child *child-script* (uiop:native-namestring file))
    (list :note (uiop:read-file-string file))))

(defclass desk ()
  ((names :initform '() :accessor desk-names :documentation "Completion candidates, once loaded.")
   (loading :initform nil :accessor desk-loading-p)
   (note :initform (format nil "notes~Cnone yet" #\Tab) :accessor desk-note)
   (status :initform "^O note  ^X failing child  ^B build  ^Q quit" :accessor desk-status)
   (table :initform (release-table) :reader desk-table)
   (advance :reader desk-advance :documentation "Does one step of the build.")
   (bar :reader desk-bar)
   (input :reader desk-input)))

(defun release-table ()
  (let ((green (tp:make-style :foreground 2)) (yellow (tp:make-style :foreground 3)))
    (w:make-table
     :columns `(("Package" :ratio 2 :footer "4 packages")
                ("State" :ratio 1 :footer "2 of 4")
                ("kB" :justify :right :footer ,(reduce #'+ *releases* :key #'third)))
     :rows (loop for (name state size) in *releases*
                 collect (list name
                               (w:text-run state :style (if (string= state "done") green yellow))
                               size))
     :box :rounded :expand t :show-footer t
     :row-styles (list tp:+default-style+ (tp:make-style :background (tp:make-rgb 38 38 46)))
     :border-style (tp:make-style :faint t))))

(defmethod initialize-instance :after ((desk desk) &key)
  (with-slots (advance bar input) desk
    (let ((built 0))
      ;; the clock follows the work, so that every run shows the same rate
      (setf bar (make-instance 'w:progress-bar
                               :total 40000000 :unit "B" :unit-scale t :description "build"
                               :clock (lambda () (/ built 8)) :smoothing 0
                               :bar-style (tp:make-style :foreground 6)
                               :bar-format "{desc} {percentage:3.0f}% [{bar}] {n_fmt}B of {total_fmt}B, {remaining} left")
            advance (lambda () (incf built) (w:progress-update bar 4000000))))
    (setf input (make-instance 'w:text-input
                               :placeholder "@ names a package"
                               :completion-function (lambda (token) (complete desk token))))))

(defun complete (desk token)
  (loop for name in (desk-names desk)
        for candidate = (concatenate 'string "@" name)
        when (eql 0 (search token candidate)) collect candidate))

(defun load-names ()
  "A slow source of names, on its own thread."
  (sleep 0.5)
  (list :names (mapcar #'first *releases*)))

(defun ctrl-key-p (message key)
  (and (tui:key-message-p message)
       (eq key (tui:key-message-key message))
       (member :ctrl (tui:key-message-modifiers message))))

(defmethod tui:tui-init ((desk desk)) desk)

(defmethod tui:tui-update ((program desk) (desk desk) message)
  (values
   desk
   (cond ((ctrl-key-p message :q) :quit)
         ((ctrl-key-p message :o) (tui:suspend #'ask-for-note))
         ((ctrl-key-p message :x) (tui:suspend (lambda () (run-child "exit 3"))))
         ((ctrl-key-p message :b) (tui:tick 0.1))
         ((tui:tick-message-p message)
          (funcall (desk-advance desk))
          (unless (w:progress-finished-p (desk-bar desk)) (tui:tick 0.1)))
         ((tui:resize-message-p message)
          (setf (desk-status desk) (format nil "now ~D columns wide"
                                           (tui:resize-message-cols message)))
          nil)
         ((and (consp message) (eq (first message) :note))
          (setf (desk-note desk) (format nil "notes~C~A" #\Tab (second message)))
          nil)
         ((and (consp message) (eq (first message) :names))
          (setf (desk-names desk) (second message))
          (w:text-input-refresh-completion (desk-input desk))
          nil)
         (t
          (w:widget-update (desk-input desk) message)
          (when (and (not (desk-loading-p desk))
                     (find #\@ (w:text-input-value (desk-input desk))))
            (setf (desk-loading-p desk) t)
            (tui:task #'load-names))))))

(defmethod tui:tui-view ((program desk) (desk desk) canvas)
  (let ((cols (tui:canvas-cols canvas)) (rows (tui:canvas-rows canvas)))
    (flet ((show (widget y height)
             (w:widget-view widget (tui:sub-canvas canvas 0 y cols height))))
      (show (desk-table desk) 0 10)
      (tui:draw-text canvas 0 10 (desk-note desk))
      (show (desk-bar desk) 11 1)
      (show (desk-input desk) 12 (- rows 13))
      (show (make-instance 'w:status-line :left (desk-status desk)
                                          :style (tp:make-style :inverse t))
            (1- rows) 1))))

(defmethod tui:tui-end ((program desk) (desk desk) reason)
  ;; The terminal is the shell's again: plain output is fine here.
  (format t "desk closed (~(~A~)), ~A~%" reason (substitute #\Space #\Tab (desk-note desk)))
  (finish-output))

(defun run-desk ()
  "The desk on this process's terminal."
  (let ((desk (make-instance 'desk)))
    (handler-bind ((child-failed
                     (lambda (c)
                       (setf (desk-status desk) (format nil "~A; the desk goes on" c))
                       (continue c))))
      (tui:run-tui desk :backend (tty:make-tty-backend)))))
