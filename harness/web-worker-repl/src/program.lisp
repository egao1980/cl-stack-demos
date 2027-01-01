(in-package #:web-worker-repl)

;;; The user interface: a ui-protocol program. It knows nothing of threads, wires or pages.
;;; What it asks of the evaluator goes through its ASK function (the requests of
;;; evaluator.lisp), and the evaluator's reports come back as messages (:report ...).
;;;
;;; Model, a plist:
;;;   :entries    newest first, each (:id :prompt :text :results :state): RESULTS, newest
;;;               first, are (:output text), (:values texts), (:stopped level type report) and
;;;               (:chose text); STATE is :running, :done or :aborted
;;;   :stops      the debugger, innermost first, each (:level :condition :report :restarts)
;;;   :busy       true while the evaluator works
;;;   :input      what is in the field; :value the same for the value of a restart
;;;   :unfinished the lines of a form that does not end yet, or NIL
;;;   :history    texts, newest first; :recalled which of them is in the field, or NIL;
;;;               :draft what was there before
;;;   :prompt     the package; :next-id; :dropped how many entries are not kept

(defclass repl-program ()
  ((ask :initarg :ask :reader program-ask)
   (keep :initarg :keep :initform (constantly nil) :reader program-keep))
  (:documentation "ASK: a function that takes a request for the evaluator. KEEP: a function
that takes the history, a list of texts, when it has changed."))

(defparameter *kept-entries* 40 "How many evaluations the transcript shows.")
(defparameter *kept-history* 200)

(defparameter *examples*
  '(("A function" "(defun fib (n) (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))")
    ("Output" "(dotimes (i 5) (format t \"~d squared is ~d~%\" i (* i i)))")
    ("An error" "(+ 1 (restart-case (error \"No price for ~a.\" :tea) (use-value (price) price)))")
    ("An endless loop" "(loop)"))
  "Labels and the texts they put in the field.")

(defun with (plist &rest keys-and-values)
  "PLIST with KEYS-AND-VALUES in place of what it has for these keys."
  (append keys-and-values
          (loop for (key value) on plist by #'cddr
                unless (loop for (new) on keys-and-values by #'cddr thereis (eq new key))
                  append (list key value))))

(defmethod ui:ui-init ((program repl-program))
  (list :entries '() :stops '() :busy nil :input "" :value "" :unfinished nil
        :history '() :recalled nil :draft "" :prompt "CL-USER" :next-id 1 :dropped 0))

;;; Messages

(defun change-entry (model id function)
  "MODEL with the entry ID as FUNCTION returns it."
  (with model :entries (loop for entry in (getf model :entries)
                             collect (if (eql (getf entry :id) id)
                                         (funcall function entry)
                                         entry))))

(defun add-result (model id &rest result)
  (change-entry model id (lambda (entry)
                           (with entry :results (cons result (getf entry :results))))))

(defun add-entry (model &rest entry)
  (let* ((entries (cons (list* :id (getf model :next-id) :prompt (getf model :prompt) entry)
                        (getf model :entries)))
         (excess (max 0 (- (length entries) *kept-entries*))))
    (with model
      :entries (butlast entries excess)
      :dropped (+ excess (getf model :dropped))
      :next-id (1+ (getf model :next-id)))))

(defun remember (text history)
  (if (equal text (first history))
      history
      (let ((history (cons text history)))
        (subseq history 0 (min (length history) *kept-history*)))))

(defun submit (program model text)
  (let* ((unfinished (getf model :unfinished))
         (whole (format nil "~@[~a~%~]~a" unfinished text))
         (id (getf model :next-id))
         ;; The field has one line. The lines of one form are one text of the history.
         (history (remember (substitute #\Space #\Newline whole)
                            (if unfinished (rest (getf model :history)) (getf model :history)))))
    (if (blank-p text)
        model
        (values (add-entry (with model :input "" :unfinished nil :recalled nil :draft "" :busy t
                                       :history history)
                           :text whole :results '() :state :running)
                (ui:effect (lambda ()
                             (funcall (program-keep program) history)
                             (funcall (program-ask program) :evaluate id whole)
                             nil))))))                     ; no message

(defun recall (model step)
  "Put an older (STEP 1) or a newer (-1) text of the history in the field."
  (let* ((history (getf model :history))
         (recalled (getf model :recalled))
         (wanted (+ step (or recalled -1))))
    (cond ((>= wanted (length history)) model)
          ((and (minusp wanted) recalled)
           (with model :recalled nil :input (getf model :draft)))
          ((minusp wanted) model)
          (t (with model :recalled wanted
                         :input (nth wanted history)
                         :draft (if recalled (getf model :draft) (getf model :input)))))))

(defun take-report (model event)
  (destructuring-bind (kind id &rest arguments) event
    (flet ((end (state)
             (with (change-entry model id (lambda (entry) (with entry :state state)))
               :busy nil :prompt (first arguments))))
      (ecase kind
        (:begin (with model :busy t))
        (:output (add-result model id :output (first arguments)))
        (:values (add-result model id :values (first arguments)))
        (:done (end :done))
        (:aborted (end :aborted))
        ;; The beginning of a form goes back to the field's side: the next line continues it.
        (:unfinished
         (let ((entry (find id (getf model :entries) :key (lambda (entry) (getf entry :id)))))
           (with (if (getf entry :results)
                     (change-entry model id (lambda (entry) (with entry :state :done)))
                     (with model :entries (remove entry (getf model :entries))))
             :busy nil :unfinished (first arguments))))
        (:stopped
         (destructuring-bind (level condition report restarts) arguments
           (with (add-result model id :stopped level condition report)
             :busy nil :value ""
             :stops (cons (list :id id :level level :condition condition :report report
                                :restarts restarts)
                          (getf model :stops)))))
        (:resumed
         (let ((stop (first (getf model :stops))))
           (with (add-result model (getf stop :id) :chose
                             (first (nth (first arguments) (getf stop :restarts))))
             :busy t)))
        (:left (with model :stops (remove id (getf model :stops)
                                          :key (lambda (stop) (getf stop :level)))))))))

(defmethod ui:ui-update ((program repl-program) model message)
  (destructuring-bind (kind &rest arguments) message
    (ecase kind
      (:typed (with model :input (first arguments)))
      (:submit (submit program model (if arguments (first arguments) (getf model :input))))
      (:evaluate (submit program model (getf model :input)))
      (:older (recall model 1))
      (:newer (recall model -1))
      (:example (with model :input (first arguments) :recalled nil))
      (:forget (with model :unfinished nil))
      (:value (with model :value (first arguments)))
      (:restart
       (destructuring-bind (level index) arguments
         (let ((value (getf model :value)))
           (values (with model :busy t)
                   (ui:effect (lambda ()
                                (funcall (program-ask program) :restart level index value)
                                nil))))))
      (:report (take-report model arguments))
      ;; From the page, at the start: what was typed on earlier visits, and the text whose
      ;; evaluation was stopped with its world, or NIL.
      (:earlier-world
       (destructuring-bind (history stopped) arguments
         (let ((model (with model :history history)))
           (if stopped
               (add-entry model :text stopped :results '() :state :lost)
               model)))))))

;;; The view

(defun key (&rest parts)
  (format nil "~(~{~a~^-~}~)" parts))

(defun result-node (result index)
  (destructuring-bind (kind &rest arguments) result
    (let ((key (key kind index)))
      (ecase kind
        (:output (ui:code-block (first arguments) :key key))
        (:values (ui:code-block (format nil "~:[; no values~;~:*~{=> ~a~^~%~}~]" (first arguments))
                                :key key))
        (:stopped (destructuring-bind (level condition report) arguments
                    (ui:code-block (format nil "~a, debugger level ~d~%~a" condition level report)
                                   :key key)))
        (:chose (ui:text (format nil "restart ~a" (first arguments)) :key key))))))

(defun entry-node (entry)
  (ui:stack
   (append
    (list (ui:code-block (format nil "~a> ~a" (getf entry :prompt) (getf entry :text))
                         :key "form"))
    (loop for result in (reverse (getf entry :results))
          for index from 0
          collect (result-node result index))
    (case (getf entry :state)
      (:aborted (list (ui:text "given up" :key "state")))
      (:lost (list (ui:text "This evaluation was stopped together with its world. This is a new world: what was defined in the old one is gone. The history is still there."
                            :key "lost")))))
   :key (key :entry (getf entry :id)) :gap :s))

(defun restart-button (stop restart index value busy)
  (destructuring-bind (name report needs-value) restart
    (ui:button (format nil "~a: ~a" name report)
               :key (key :restart index)
               :on-click (list :restart (getf stop :level) index)
               :enabled (not (or busy (and needs-value (blank-p value)))))))

(defun stop-node (stop value busy)
  (ui:stack
   (list (ui:heading (format nil "Debugger, level ~d: ~a" (getf stop :level)
                             (getf stop :condition))
                     :key "condition" :level 2)
         (ui:text (getf stop :report) :key "report")
         (ui:text-input "value" :key "value" :label "Value for the restart, a form"
                                :value value :on-change '(:value)
                                :placeholder "(* 2 21)"
                                :visible (and (some #'third (getf stop :restarts)) t))
         (ui:stack (loop for restart in (getf stop :restarts)
                         for index from 0
                         collect (restart-button stop restart index value busy))
                   :key "restarts" :gap :s))
   :key "debugger" :gap :s))

(defun status-text (model)
  (let ((stop (first (getf model :stops))))
    (cond ((getf model :busy) "Evaluating…")
          (stop (format nil "Stopped at level ~d. Choose a restart, or evaluate more forms: the stack is kept."
                        (getf stop :level)))
          ((getf model :unfinished) "The form does not end yet. The next line continues it.")
          (t "Ready."))))

(defmethod ui:ui-view ((program repl-program) model)
  (let ((stop (first (getf model :stops)))
        (unfinished (getf model :unfinished))
        (dropped (getf model :dropped)))
    (ui:window
     (list
      (ui:text (format nil "~d older evaluations are not shown." dropped)
               :key "dropped" :visible (plusp dropped))
      (ui:item-list (mapcar #'entry-node (reverse (getf model :entries))) :key "transcript")
      (ui:stack (and stop (list (stop-node stop (getf model :value) (getf model :busy))))
                :key "stop" :visible (and stop t))
      (ui:stack (list (ui:code-block (or unfinished "") :key "lines")
                      (ui:button "Forget these lines" :key "forget" :on-click '(:forget)))
                :key "unfinished" :gap :s :visible (and unfinished t))
      (ui:stack
       (list (ui:text-input "form" :key "form"
                                   :label (format nil "~a>" (getf model :prompt))
                                   :value (getf model :input)
                                   :on-change '(:typed) :on-submit '(:submit))
             (ui:button "Evaluate" :key "evaluate" :on-click '(:evaluate))
             (ui:button "↑" :key "older" :on-click '(:older)
                            :a11y '(:label "Older form of the history"))
             (ui:button "↓" :key "newer" :on-click '(:newer)
                            :a11y '(:label "Newer form of the history")))
       :key "input" :direction :horizontal :gap :s)
      (ui:text (status-text model) :key "status")
      (ui:stack (loop for (label text) in *examples*
                      for index from 0
                      collect (ui:button label :key (key :example index)
                                               :on-click (list :example text)))
                :key "examples" :direction :horizontal :gap :s))
     :key "main" :title "Common Lisp")))
