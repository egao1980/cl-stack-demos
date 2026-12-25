(in-package #:harness-demos-ui-app)

;;;; The ticket desk: one ui-protocol program. Nothing in this file names a
;;;; backend. The model is a plist; what may be done to a ticket is decided by
;;;; logic-protocol rules over facts taken from the model, never by a COND here.

;;; The rules ----------------------------------------------------------------

(defparameter *people* '("Ada" "Bo" "Cy")
  "Who a ticket can be assigned to.")

(defparameter *capacity* 2
  "Open tickets one person may hold.")

(defparameter *desk-rules*
  '((logic:rule (assigned ?t) :- (assignee ?t ?p))
    (logic:rule (load ?p ?n) :- (person ?p)
                (aggregate :count ?n (assignee ?t ?p) (status ?t "open")))
    ;; a person takes another ticket while under the capacity
    (logic:rule (available ?p) :- (load ?p ?n) (capacity ?c) (< ?n ?c))
    ;; an open, high-priority ticket nobody holds
    (logic:rule (urgent ?t) :- (status ?t "open") (priority ?t "high") (not (assigned ?t)))
    (logic:rule (can "resolve" ?t) :- (status ?t "open") (assigned ?t))
    (logic:rule (can "reopen" ?t) :- (status ?t "resolved"))
    (logic:rule (can "delete" ?t) :- (status ?t "resolved"))
    (logic:rule (hint ?t "Assign the ticket before resolving it.")
                :- (status ?t "open") (not (assigned ?t)))
    (logic:rule (hint ?t "Only a resolved ticket can be deleted.")
                :- (status ?t "open") (assigned ?t)))
  "What the desk allows, as logic-protocol rules. Facts: (ticket ID),
(status ID S), (priority ID P), (assignee ID PERSON), (person P), (capacity N).")

(defvar *desk-program* nil
  "A program holding *DESK-RULES* and no facts: each model is a copy with facts.")

(defun desk-program ()
  (or *desk-program*
      (setf *desk-program* (logic:make-program :rules *desk-rules*))))

;;; The model ----------------------------------------------------------------

(defun make-ticket (id title priority &optional (assignee "") (status "open"))
  (list :id id :title title :priority priority :status status :assignee assignee))

(defparameter *first-tickets*
  (list (make-ticket 1 "Printer on floor 2 jams" "low" "Ada")
        (make-ticket 2 "VPN drops every hour" "high")
        (make-ticket 3 "New laptop for Dana" "normal" "Bo")
        (make-ticket 4 "Payroll export fails" "high")
        (make-ticket 5 "Printer on floor 2 jams again" "low")
        (make-ticket 6 "Badge reader offline" "normal" "Ada" "resolved"))
  "The tickets a new desk starts with.")

(defun put (plist key value)
  "A copy of PLIST with KEY set to VALUE."
  (let ((copy (copy-list plist)))
    (setf (getf copy key) value)
    copy))

(defun ticket (model id)
  (find id (getf model :tickets) :key (lambda (ticket) (getf ticket :id))))

(defun selected-ticket (model)
  (ticket model (getf model :selected)))

(defun model-facts (model)
  "The facts the rules read, from MODEL."
  (append (list (list 'capacity *capacity*))
          (mapcar (lambda (person) (list 'person person)) *people*)
          (loop for ticket in (getf model :tickets)
                for id = (getf ticket :id)
                collect (list 'ticket id)
                collect (list 'status id (getf ticket :status))
                collect (list 'priority id (getf ticket :priority))
                unless (equal (getf ticket :assignee) "")
                  collect (list 'assignee id (getf ticket :assignee)))))

(defun model-logic (model)
  "The rules over MODEL's facts: a logic-protocol program to query."
  (logic:copy-program (desk-program) :facts (model-facts model)))

(defun answers (program pattern variable)
  "The values of VARIABLE in the answers to PATTERN, in the protocol's order."
  (mapcar (lambda (answer) (cdr (assoc variable answer)))
          (logic:query program pattern)))

(defun can-p (program action id)
  (logic:holds-p program (list 'can action id)))

(defun change-ticket (model id key value)
  (put model :tickets
       (mapcar (lambda (ticket)
                 (if (eql (getf ticket :id) id) (put ticket key value) ticket))
               (getf model :tickets))))

(defun shown-tickets (model)
  "The tickets the filter lets through, in id order."
  (let ((filter (getf model :filter)))
    (remove-if-not (lambda (ticket)
                     (or (equal filter "all") (equal filter (getf ticket :status))))
                   (getf model :tickets))))

;;; The program --------------------------------------------------------------

(defclass desk ()
  ((tickets :initarg :tickets :initform *first-tickets* :reader desk-tickets))
  (:documentation "The ticket desk. The model is a plist: :tickets :next-id
:selected :filter :new-title :confirm :note."))

(defun make-desk (&key (tickets *first-tickets*))
  (make-instance 'desk :tickets tickets))

(defmethod ui:ui-init ((program desk))
  (let ((tickets (desk-tickets program)))
    (values (list :tickets tickets
                  :next-id (1+ (reduce #'max tickets :key (lambda (ticket) (getf ticket :id))
                                                     :initial-value 0))
                  :selected nil :filter "all" :layout "auto" :new-title "" :confirm nil
                  :note "Pick a ticket to work on it.")
            (ui:set-fact :layout "auto"))))

(defun note (model control &rest arguments)
  (put model :note (apply #'format nil control arguments)))

(defun assign (model id person)
  "Give ticket ID to PERSON (\"\" for nobody) when the rules say PERSON is
available; the model with a note otherwise."
  (let ((ticket (ticket model id)))
    (if (or (equal person "") (equal person (getf ticket :assignee))
            (equal (getf ticket :status) "resolved")
            (logic:holds-p (model-logic model) (list 'available person)))
        (note (change-ticket model id :assignee person)
              "Ticket #~d ~:[is unassigned~;went to ~:*~a~]." id
              (unless (equal person "") person))
        (note model "~a already holds ~d open tickets." person *capacity*))))

(defun act-on-selected (model action)
  "ACTION (\"resolve\", \"reopen\", \"delete\") on the selected ticket, when the
rules permit it. Delete only asks: the alert's answer deletes."
  (let ((id (getf model :selected)))
    (if (and id (can-p (model-logic model) action id))
        (cond ((equal action "resolve")
               (note (change-ticket model id :status "resolved") "Ticket #~d is resolved." id))
              ((equal action "reopen")
               (note (change-ticket model id :status "open") "Ticket #~d is open again." id))
              (t (put model :confirm id)))
        model)))

(defmethod ui:ui-update ((program desk) model message)
  (destructuring-bind (kind &rest arguments) (if (consp message) message (list message))
    (values
     (case kind
       (:filter (put (put model :filter (first arguments)) :selected nil))
       (:layout (put model :layout (first arguments)))
       (:open (let ((ticket (ticket model (first arguments))))
                (if ticket
                    (note (put model :selected (getf ticket :id))
                          "Ticket #~d is open in the form." (getf ticket :id))
                    model)))
       (:pick (let ((ticket (nth (first arguments) (shown-tickets model))))
                (if ticket
                    (note (put model :selected (getf ticket :id))
                          "Ticket #~d is open in the form." (getf ticket :id))
                    model)))
       (:set (destructuring-bind (key value) arguments
               (let ((id (getf model :selected)))
                 (cond ((null id) model)
                       ((eq key :assignee) (assign model id value))
                       (t (change-ticket model id key value))))))
       ((:resolve :reopen :delete) (act-on-selected model (string-downcase kind)))
       (:delete-yes (let ((id (getf model :confirm)))
                      (note (put (put (put model :tickets
                                           (remove id (getf model :tickets)
                                                   :key (lambda (ticket) (getf ticket :id))))
                                      :confirm nil)
                                 :selected nil)
                            "Ticket #~d is deleted." id)))
       (:delete-no (put model :confirm nil))
       (:new-title (put model :new-title (first arguments)))
       (:add (let ((title (string-trim " " (getf model :new-title)))
                   (id (getf model :next-id)))
               (if (string= title "")
                   model
                   (note (put (put (put (put model :tickets
                                             (append (getf model :tickets)
                                                     (list (make-ticket id title "normal"))))
                                        :next-id (1+ id))
                                   :new-title "")
                              :selected id)
                         "Ticket #~d is added." id))))
       (t model))
     (when (eq kind :layout)
       (ui:set-fact :layout (first arguments))))))

(defun ticket-rows (model program)
  "The table's rows: the shown tickets, an urgent one marked."
  (let ((urgent (answers program '(urgent ?t) '?t)))
    (mapcar (lambda (ticket)
              (list :id (getf ticket :id)
                    :title (getf ticket :title)
                    :priority (if (member (getf ticket :id) urgent)
                                  (format nil "~a !" (getf ticket :priority))
                                  (getf ticket :priority))
                    :status (getf ticket :status)
                    :assignee (if (equal (getf ticket :assignee) "")
                                  "-"
                                  (getf ticket :assignee))))
            (shown-tickets model))))

(defun summary (model program)
  (let ((tickets (getf model :tickets)))
    (format nil "~d ticket~:p, ~d open, ~d urgent" (length tickets)
            (count "open" tickets :key (lambda (ticket) (getf ticket :status)) :test #'equal)
            (length (answers program '(urgent ?t) '?t)))))

(defparameter *desk-view-rules*
  '((logic:rule (:roomy ?v) :- (:view-fact ?v :surface "pixels") (:view-fact ?v :width ?w) (>= ?w 900))
    (logic:rule (:roomy ?v) :- (:view-fact ?v :surface "cells") (:view-fact ?v :width ?w) (>= ?w 110))
    (logic:rule (:fits-board ?v) :- (:view-fact ?v :surface "pixels"))
    (logic:rule (:fits-board ?v) :- (:view-fact ?v :surface "cells") (:roomy ?v))
    (logic:rule (:board ?v) :- (:fact :layout "board") (:fits-board ?v))
    (logic:rule (:board ?v) :- (:fact :layout "auto") (:roomy ?v))
    (logic:rule (:modal ?v) :- (:view-fact ?v :dialogs "modal")))
  "The run's rules over what a view says of itself: its :surface (\"pixels\",
\"cells\"), its :width in that unit, and whether it has :dialogs (\"modal\").
The tickets are a board when the person asked for one and the view can fit
one (any pixel surface wraps the cards; a grid of cells needs 110 columns), or,
left to the desk, when the view is roomy. A question is a modal dialog where
the view has them and a card in the page where it has not.")

(defun desk-run-options ()
  "What every run of the desk is made with, whatever its backend."
  (list :view-rules *desk-view-rules*))

(defun ticket-board (model program)
  "The shown tickets as one card per person, a button per ticket."
  (let ((urgent (answers program '(urgent ?t) '?t))
        (shown (shown-tickets model)))
    (ui:stack
     (loop for person in (cons "" *people*)
           for mine = (remove person shown :key (lambda (ticket) (getf ticket :assignee))
                                           :test-not #'equal)
           collect (ui:card
                    (or (loop for ticket in mine
                              for id = (getf ticket :id)
                              collect (ui:button (format nil "#~d ~a~:[~; !~] (~a)" id
                                                         (getf ticket :title)
                                                         (member id urgent)
                                                         (getf ticket :status))
                                                 :key (format nil "t~d" id)
                                                 :on-click (list :open id)))
                        (list (ui:text "Nothing" :key "none")))
                    :key (if (equal person "") "unassigned" (string-downcase person))
                    :title (if (equal person "")
                               "Unassigned"
                               (format nil "~a~:[ (full)~;~]" person
                                       (logic:holds-p program `(available ,person))))))
     :direction :horizontal :gap :m)))

(defun ticket-table (model program)
  (ui:table (ticket-rows model program)
            (list (canvas-protocol:column "#" :id :name "id")
                  (canvas-protocol:column "Title" :title :name "title")
                  (canvas-protocol:column "Priority" :priority :name "priority")
                  (canvas-protocol:column "Status" :status :name "status")
                  (canvas-protocol:column "Assignee" :assignee :name "assignee"))
            :caption "Tickets" :empty "No tickets"
            :on-activate :pick))

(defun confirm-card (question)
  "The delete question for a view without modal dialogs."
  (ui:card (list (ui:text question :key "question")
                 (ui:stack (list (ui:button "Delete" :key "delete" :on-click :delete-yes)
                                 (ui:button "Keep" :key "keep" :on-click :delete-no))
                           :key "answers" :direction :horizontal :gap :s))
           :title "Delete"))

(defun assignee-options (ticket program)
  "Nobody, the ticket's holder, and whoever the rules say is available."
  (let ((available (answers program '(available ?p) '?p)))
    (cons "" (remove-if-not (lambda (person)
                              (or (equal person (getf ticket :assignee))
                                  (member person available :test #'equal)))
                            *people*))))

(defun ticket-form (ticket program)
  (let* ((id (getf ticket :id))
         (open-p (equal (getf ticket :status) "open"))
         (hint (first (answers program (list 'hint id '?text) '?text))))
    (ui:card
     (list (ui:text-input "title" :key "title" :label "Title" :value (getf ticket :title)
                                  :on-change '(:set :title))
           (ui:select-input "priority" '("low" "normal" "high") :key "priority"
                                                                :label "Priority" :value (getf ticket :priority)
                                                                :on-change '(:set :priority))
           (ui:select-input "assignee" (assignee-options ticket program) :key "assignee"
                                                                         :label "Assignee" :value (getf ticket :assignee)
                                                                         :on-change '(:set :assignee))
           (ui:stack (list (if open-p
                               (ui:button "Resolve" :key "resolve" :on-click :resolve
                                                    :enabled (can-p program "resolve" id))
                               (ui:button "Reopen" :key "reopen" :on-click :reopen
                                                   :enabled (can-p program "reopen" id)))
                           (ui:button "Delete" :key "delete" :on-click :delete
                                               :enabled (can-p program "delete" id)))
                     :key "actions" :direction :horizontal :gap :s)
           (ui:text (or hint "") :key "hint"))
     :key "ticket" :title (format nil "Ticket #~d (~a)" id (getf ticket :status)))))

(defmethod ui:ui-view ((program desk) model)
  "One tree for every backend. The two places that depend on what a view can
show are CHOOSE nodes, decided by *DESK-VIEW-RULES* over the view's facts."
  (let* ((logic (model-logic model))
         (ticket (selected-ticket model))
         (confirm (ticket model (getf model :confirm))))
    (ui:window
     (append
      (list (ui:stack (list (ui:select-input "filter" '("all" "open" "resolved") :key "filter"
                                                                                 :label "Show" :value (getf model :filter)
                                                                                 :on-change :filter)
                            (ui:select-input "layout" '("auto" "table" "board") :key "layout"
                                                                                :label "Layout" :value (getf model :layout)
                                                                                :on-change :layout)
                            (ui:text (summary model logic) :key "summary"))
                      :key "bar" :direction :horizontal :gap :m)
            (ui:choose (list (ui:alternative (ticket-board model logic)
                                             :when '(:board ?view) :name :board)
                             (ui:alternative (ticket-table model logic) :name :table))
                       :key "tickets")
            (if ticket
                (ticket-form ticket logic)
                (ui:text "No ticket is open in the form." :key "ticket"))
            (ui:card (list (ui:text-input "new-title" :key "title" :label "Title"
                                                      :value (getf model :new-title)
                                                      :on-change :new-title)
                           (ui:button "Add" :key "add" :on-click :add
                                            :enabled (string/= (string-trim
                                                                " " (getf model :new-title))
                                                               "")))
                     :key "new" :title "New ticket")
            (ui:text (getf model :note) :key "note"))
      (when confirm
        (let ((question (format nil "Delete ticket #~d, \"~a\"?" (getf confirm :id)
                                (getf confirm :title))))
          (list (ui:choose (list (ui:alternative
                                  (ui:alert question :title "Delete" :kind :question
                                                     :buttons '(("Delete" . :delete-yes)
                                                                ("Keep" . :delete-no))
                                                     :on-close :delete-no)
                                  :when '(:modal ?view) :name :dialog)
                                 (ui:alternative (confirm-card question) :name :inline))
                           :key "confirm")))))
     :key "desk" :title "Ticket desk")))

;;; A second class of view on the same run: the wallboard, which only reads.

(defmethod ui:ui-view-classes ((program desk)) '(:wallboard))

(defmethod ui:ui-view-as ((program desk) model (class (eql :wallboard)))
  (let* ((logic (model-logic model))
         (urgent (answers logic '(urgent ?t) '?t)))
    (ui:window
     (list (ui:text (summary model logic) :key "summary")
           (ui:stack (or (loop for id in (sort (copy-list urgent) #'<)
                               collect (ui:text (format nil "Urgent: #~d ~a" id
                                                        (getf (ticket model id) :title))
                                                :key (format nil "t~d" id)))
                         (list (ui:text "Nothing urgent." :key "none")))
                     :key "urgent"))
     :key "desk" :title "Ticket desk: wallboard")))
