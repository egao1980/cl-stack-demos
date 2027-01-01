(in-package #:web-worker-repl)

;;; One thread reads, evaluates and prints. It takes requests (ASK):
;;;   (:evaluate ID TEXT)          every form of TEXT, in order
;;;   (:restart LEVEL INDEX VALUE) the restart INDEX of the stop at LEVEL, with the value of
;;;                                the form in the text VALUE, unless that is blank
;;; and says what happens to its REPORT function, in its own thread:
;;;   (:begin ID TEXT)             TEXT is being evaluated
;;;   (:output ID TEXT)            what it printed
;;;   (:values ID TEXTS)           the values of one form
;;;   (:stopped ID LEVEL CONDITION REPORT RESTARTS)
;;;                                an unhandled condition: its type, its text, and a list
;;;                                (NAME REPORT NEEDS-VALUE-P) for each restart
;;;   (:resumed LEVEL INDEX)       that restart is being invoked
;;;   (:left LEVEL)                the stop is over
;;;   (:done ID PROMPT)            all forms were evaluated; PROMPT names the package
;;;   (:unfinished ID TEXT)        TEXT, the rest, is the beginning of a form
;;;   (:aborted ID PROMPT)         the evaluation was given up
;;; A stop is inside the signal: the stack is there, the thread waits for the next request,
;;; and a form evaluated meanwhile sees the image as the failed one left it.

(defclass evaluator ()
  ((report :initarg :report :reader evaluator-report)
   (session :initarg :session :accessor evaluator-session
            :documentation "The values that *SESSION-VARIABLES* had at the last prompt.")
   (lock :initform (conc:make-lock :name "repl requests") :reader evaluator-lock)
   (arrived :initform (conc:make-semaphore :name "repl requests") :reader evaluator-arrived)
   (requests :initform '() :accessor evaluator-requests)
   (working :initform nil :accessor evaluator-working-p
            :documentation "True from a request to evaluate until the prompt is reached again.")
   (thread :accessor evaluator-thread)))

(defvar *level* 0 "How many stops the evaluator's thread is in.")
(defvar *outer-restarts* '() "The restarts that were there before the evaluator.")
(defvar *flush-output* (constantly nil) "Reports what the current evaluation has printed.")

(defparameter *text-limit* 20000 "The most characters of one output or value that are shown.")

;;; What a REPL binds for itself. A thread ends with its image, so a saved image keeps these
;;; values beside the global ones, for the thread of the next one.
(defparameter *session-variables*
  '(*package* *readtable* *print-circle* *print-length* - + ++ +++ * ** *** / // ///))

(defun new-session ()
  (list* (find-package '#:common-lisp-user)
         (copy-readtable nil)
         t                              ; a circular list would print for ever
         1000
         (make-list (- (length *session-variables*) 4) :initial-element nil)))

(defun ask (evaluator &rest request)
  (conc:with-lock ((evaluator-lock evaluator))
    (when (eq (first request) :evaluate)
      (setf (evaluator-working-p evaluator) t))
    (setf (evaluator-requests evaluator)
          (append (evaluator-requests evaluator) (list request))))
  (conc:signal-semaphore (evaluator-arrived evaluator)))

(defun next-request (evaluator)
  (conc:wait-on-semaphore (evaluator-arrived evaluator))
  (conc:with-lock ((evaluator-lock evaluator))
    (pop (evaluator-requests evaluator))))

(defun at-prompt (evaluator)
  "Keep the session. Nothing is evaluated any more, unless more was asked for."
  (setf (evaluator-session evaluator) (mapcar #'symbol-value *session-variables*))
  (conc:with-lock ((evaluator-lock evaluator))
    (when (null (evaluator-requests evaluator))
      (setf (evaluator-working-p evaluator) nil))))

(defun evaluator-idle-p (evaluator)
  "True when EVALUATOR is at its prompt: no form is being evaluated or waits in a stop."
  (conc:with-lock ((evaluator-lock evaluator))
    (not (evaluator-working-p evaluator))))

(defun report (evaluator &rest event)
  (funcall (evaluator-report evaluator) event))

;;; Texts

(defun clipped (text)
  (if (> (length text) *text-limit*)
      (format nil "~a… (~:d more characters)" (subseq text 0 *text-limit*)
              (- (length text) *text-limit*))
      text))

(defun text-of (object printer)
  "OBJECT as PRINTER prints it. A print method that fails does not break the REPL."
  (handler-case (clipped (funcall printer object))
    (error (condition)
      (format nil "#<~s that cannot be printed: ~s>" (type-of object) (type-of condition)))))

(defun prompt ()
  (let ((name (package-name *package*)))
    (if (string= name "COMMON-LISP-USER") "CL-USER" name)))

(defun blank-p (text)
  (every (lambda (char) (member char '(#\Space #\Tab #\Newline #\Return))) text))

;;; Stops

(defun active-restarts (condition)
  (remove-if (lambda (restart) (member restart *outer-restarts*)) (compute-restarts condition)))

(defun describe-restart (restart)
  (list (princ-to-string (or (restart-name restart) "restart"))
        (text-of restart #'princ-to-string)
        (and (member (restart-name restart) '(use-value store-value)) t)))

(defun value-of-text (text)
  "A list with the value of the form in TEXT, or of nothing when it is blank; :ABORTED when
that failed and was given up."
  (let ((level *level*))
    (if (blank-p text)
        '()
        (restart-case (list (eval (read-from-string text)))
          (abort ()
            :report (lambda (stream)
                      (format stream "Give up the value, return to debugger level ~d." level))
            :aborted)))))

(defun stop (evaluator id condition)
  "Show CONDITION and serve requests until one of them is a restart. Never returns."
  (funcall *flush-output*)
  (let* ((*level* (1+ *level*))
         (restarts (active-restarts condition)))
    (report evaluator :stopped id *level* (princ-to-string (type-of condition))
            (text-of condition #'princ-to-string) (mapcar #'describe-restart restarts))
    (unwind-protect
         (loop
           (destructuring-bind (kind &rest arguments) (next-request evaluator)
             (ecase kind
               (:evaluate (apply #'evaluate evaluator arguments))
               (:restart
                (destructuring-bind (level index value) arguments
                  ;; A click on a stop that is over does nothing.
                  (when (and (= level *level*) (< -1 index (length restarts)))
                    (report evaluator :resumed level index)
                    (let ((values (call-with-stops evaluator id
                                                   (lambda () (value-of-text value)))))
                      (unless (eq values :aborted)
                        (apply #'invoke-restart (nth index restarts) values)))))))))
      (report evaluator :left *level*))))

(defun call-with-stops (evaluator id function)
  "Call FUNCTION. A condition that nobody handles is a stop."
  (flet ((stop (condition &optional hook)
           (declare (ignore hook))
           (stop evaluator id condition)))
    ;; The thread's own handler takes an unhandled error before the debugger is called, so
    ;; errors are taken here. The price: SIGNAL of an error stops too, where it should return
    ;; NIL. BREAK binds *DEBUGGER-HOOK* to NIL and comes through the Lisp's own hook.
    (let ((*debugger-hook* #'stop)
          #+miser (miser-ext:*invoke-debugger-hook* #'stop)
          #+sbcl (sb-ext:*invoke-debugger-hook* #'stop))
      (handler-bind ((serious-condition #'stop)) (funcall function)))))

;;; Evaluation

(defun evaluate-forms (evaluator id text)
  "Evaluate the forms of TEXT. Returns the text of a form that does not end, or NIL."
  (loop with start = 0
        do (multiple-value-bind (form end)
               (handler-case (read-from-string text nil text :start start)
                 (end-of-file () (return (subseq text start))))
             (when (eq form text) (return nil))
             (setf start end
                   - form)
             (let ((values (multiple-value-list (eval form))))
               (shiftf *** ** * (first values))
               (shiftf /// // / values)
               (shiftf +++ ++ + form)
               (funcall *flush-output*)
               (report evaluator :values id
                       (loop for value in values
                             collect (text-of value #'prin1-to-string)))))))

(defun evaluate (evaluator id text)
  (report evaluator :begin id text)
  (let* ((level *level*)                 ; a restart is described deeper in the stack
         (output (make-string-output-stream))
         (input (make-string-input-stream ""))
         (terminal (make-two-way-stream input output))
         (*flush-output* (lambda ()
                           (let ((text (get-output-stream-string output)))
                             (when (plusp (length text))
                               (report evaluator :output id (clipped text))))))
         (*standard-input* input)
         (*standard-output* output)
         (*error-output* output)
         (*trace-output* output)
         (*query-io* terminal)
         (*debug-io* terminal)
         (*terminal-io* terminal))
    (restart-case
        (let ((rest (call-with-stops evaluator id
                                     (lambda () (evaluate-forms evaluator id text)))))
          (funcall *flush-output*)
          (if rest
              (report evaluator :unfinished id rest)
              (report evaluator :done id (prompt))))
      (abort ()
        :report (lambda (stream)
                  (format stream "Give up, return to ~:[debugger level ~d~;the prompt~]."
                          (zerop level) level))
        (funcall *flush-output*)
        (report evaluator :aborted id (prompt))))))

(defun serve-requests (evaluator)
  (let ((*outer-restarts* (compute-restarts))
        (*level* 0))
    (progv *session-variables* (evaluator-session evaluator)
      (loop
        (destructuring-bind (kind &rest arguments) (next-request evaluator)
          (ecase kind
            (:evaluate (apply #'evaluate evaluator arguments)
                       (at-prompt evaluator))
            (:restart)                  ; too late
            (:quit (return))))))))

(defun start-evaluator (report &optional (session (new-session)))
  "An evaluator that says what happens to the function REPORT. With the EVALUATOR-SESSION of
an earlier one it continues that one: its package, its *, and so on."
  (let ((evaluator (make-instance 'evaluator :report report :session session)))
    (setf (evaluator-thread evaluator)
          (conc:make-thread (lambda () (serve-requests evaluator)) :name "repl"))
    evaluator))

(defun stop-evaluator (evaluator)
  "End EVALUATOR, which must be at its prompt."
  (ask evaluator :quit)
  (conc:join-thread (evaluator-thread evaluator)))
