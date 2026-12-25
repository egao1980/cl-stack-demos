(in-package #:harness-demos-ui-hello-world)

;;;; The whole application: a greeter. Read this file top to bottom.
;;;;
;;;;   model   a plist: the name typed so far and how often Greet was pressed
;;;;   rules   Datalog: what follows from the model (may we greet? which hint?)
;;;;   update  a message from the UI -> the next model
;;;;   view    the model -> one tree of nodes, the same for every backend
;;;;
;;;; Nothing here names a backend.

(defclass hello () ()
  (:documentation "The greeter program."))

;;; 1. The model ----------------------------------------------------------------

(defmethod ui:ui-init ((program hello))
  (list :name "" :greetings 0))

;;; 2. The program's decisions, as rules -------------------------------------------
;;;
;;; The model is turned into two facts, (name-length N) and (greetings N).
;;; Everything the view needs to decide is derived from them here, so there is
;;; no IF about the state anywhere else in this file.

(defparameter *hello-rules*
  '((logic:rule (ready) :- (name-length ?n) (> ?n 0))
    (logic:rule (greeted) :- (greetings ?g) (> ?g 0))
    (logic:rule (style "loud") :- (greetings ?g) (>= ?g 3))
    (logic:rule (style "plain") :- (greeted) (greetings ?g) (< ?g 3))
    (logic:rule (hint "Type a name to be greeted.") :- (not (ready)))
    (logic:rule (hint "Press Greet.") :- (ready) (not (greeted)))
    (logic:rule (hint "Greet three times and see what happens.") :- (style "plain"))
    (logic:rule (hint "That is loud enough. Reset to start again.") :- (style "loud")))
  "What follows from the model.")

(defvar *hello-logic* (logic:make-program :rules *hello-rules*)
  "The rules, compiled once. Each view copies it with the model's facts.")

(defun decisions (model)
  "The rules with MODEL's facts: ask it with HOLDS-P and ANSWER."
  (logic:copy-program *hello-logic*
                      :facts `((name-length ,(length (getf model :name)))
                               (greetings ,(getf model :greetings)))))

(defun answer (decisions relation)
  "The one value of (RELATION ?x) that holds, or NIL."
  (cdr (assoc '?x (first (logic:query decisions (list relation '?x))))))

;;; 3. Update ---------------------------------------------------------------------

(defmethod ui:ui-update ((program hello) model message)
  (destructuring-bind (kind &optional value) (if (consp message) message (list message))
    (ecase kind
      (:name (list :name value :greetings 0))
      (:greet (list :name (getf model :name) :greetings (1+ (getf model :greetings))))
      (:reset (list :name "" :greetings 0)))))

;;; 4. The view -------------------------------------------------------------------

(defun greeting (model decisions)
  "The line under the form."
  (let ((style (answer decisions 'style))
        (name (getf model :name)))
    (cond ((equal style "loud") (format nil "HELLO, ~:@(~a~)!" name))
          ((equal style "plain") (format nil "Hello, ~a." name))
          (t ""))))

(defun controls (model decisions direction)
  "The name field and the two buttons, laid out in DIRECTION."
  (ui:stack (list (ui:text-input "name" :key "name" :label "Name"
                                        :value (getf model :name) :on-change :name)
                  (ui:button "Greet" :key "greet" :on-click :greet
                                     :enabled (logic:holds-p decisions '(ready)))
                  (ui:button "Reset" :key "reset" :on-click :reset
                                     :enabled (logic:holds-p decisions '(greeted))))
            :direction direction :gap :s))

(defmethod ui:ui-view ((program hello) model)
  (let ((decisions (decisions model)))
    (ui:window
     (list
      ;; One place, two alternatives. The program does not pick: the run does,
      ;; with *VIEW-RULES* below, for each view, from what that view says of
      ;; itself. A view that changes its mind (a window resized) gets the other
      ;; alternative without this method being called again.
      (ui:choose (list (ui:alternative (controls model decisions :horizontal)
                                       :when '(:wide ?view) :name :one-row)
                       (ui:alternative (controls model decisions :vertical)
                                       :name :stacked))
                 :key "form")
      (ui:text (greeting model decisions) :key "greeting")
      (ui:text (answer decisions 'hint) :key "hint"))
     :key "hello" :title "Hello")))

;;; 5. The layout decision, as a rule ------------------------------------------------

(defparameter *view-rules*
  '((logic:rule (:wide ?view) :- (:view-fact ?view :columns ?c) (>= ?c 60)))
  "A view is wide when it reports room for 60 columns of text. A view that
reports nothing is not wide. Given to every run as :VIEW-RULES.")
