(in-package #:harness-demos-ui-impeller-a11y)

;;; The application: the front desk of a small library. An ordinary ui-protocol program; nothing
;;; in it is there for accessibility but the mark of the secret.

(defparameter *readers* '(("Ada" 36) ("Bob" 40) ("Eve" 29)) "Name and age.")
(defparameter *places* '(("desk" . "Main desk") ("shelf" . "Night shelf") ("bus" . "Book bus")))
(defparameter *grin* (string (code-char #x1F600)))
(defparameter *note* (format nil "Reads a lot ~a these days.~%Likes maps and old atlases." *grin*))

(defclass desk ()
  ((heard :initform '() :accessor desk-heard
          :documentation "The messages of the widgets, the newest first; of the PIN only that it came.")
   (lock :initform (bt:make-lock) :reader desk-lock))
  (:documentation "The model is a plist: :READER (the index of a row), :BOOK, :WEEKS, :REMIND, :PLACE,
:PIN, :NOTE, :ASKING (the dialog is open) and :STATUS."))

(defmethod ui:ui-init ((program desk))
  (list :reader 0 :book "Emma" :weeks 2 :remind nil :place "desk" :pin "" :note *note*
        :asking nil :status "Nothing lent yet."))

(defun with (model &rest changes)
  "A copy of MODEL with CHANGES, a plist."
  (let ((copy (copy-list model)))
    (loop for (key value) on changes by #'cddr do (setf (getf copy key) value))
    copy))

(defun reader-name (model)
  (first (nth (getf model :reader) *readers*)))

(defmethod ui:ui-update ((program desk) model message)
  "(:SET key value) comes from a widget; (:PUT key value) from the program's own side."
  (destructuring-bind (what &optional key value) (if (consp message) message (list message))
    (unless (eq what :put)
      (bt:with-lock-held ((desk-lock program))
        (push (cond ((eq key :pin) '(:set :pin "(not shown)")) (t message)) (desk-heard program))))
    (ecase what
      (:put (with model key value))
      (:set (if (eq key :reader)
                (if value (with model :reader (first value)) model)
                (with model key value)))
      (:ask (with model :asking t))
      (:not-now (with model :asking nil))
      (:lend (with model :asking nil
                         :status (format nil "Lent to ~a: ~a, ~d weeks." (reader-name model)
                                         (getf model :book) (getf model :weeks)))))))

(defun readers-part (model)
  (ui:stack
   (list (ui:table *readers* (list (canvas:column "Name" #'first :name "name")
                                   (canvas:column "Age" #'second :name "age"))
                   :caption "Readers" :selection-mode :single :selected (list (getf model :reader))
                   :on-select '(:set :reader) :key "readers")
         (ui:text-input "card" :label "Card number" :value (format nil "LX-204~d" (getf model :reader))
                               :read-only t :on-change '(:set :card) :key "card")
         (ui:textarea "note" :label "Note" :rows 3 :value (getf model :note)
                             :on-change '(:set :note) :key "note")
         (ui:text-input "pin" :label "Staff password" :value (getf model :pin) :a11y '(:secret t)
                              :on-change '(:set :pin) :key "pin"))
   :key "reader"))

(defun loan-part (model)
  (ui:stack
   (list (ui:text-input "book" :label "Book" :value (getf model :book) :on-change '(:set :book)
                               :key "book")
         (ui:slider "weeks" :label "Weeks" :min 1 :max 8 :step 1 :value (getf model :weeks)
                            :on-change '(:set :weeks) :key "weeks")
         (ui:checkbox "remind" :label "Remind by e-mail" :checked (getf model :remind)
                               :on-change '(:set :remind) :key "remind")
         (ui:select-input "place" *places* :label "Bring back to" :value (getf model :place)
                                           :on-change '(:set :place) :key "place")
         (ui:stack (list (ui:button "Lend" :on-click :ask :key "lend")
                         (ui:button "Take back" :on-click :take-back :enabled nil :key "back"))
                   :direction :horizontal :key "buttons")
         (ui:text (getf model :status) :key "status"))
   :key "loan"))

(defun lend-dialog (model)
  (ui:dialog (list (ui:text (format nil "~a takes ~a for ~d weeks." (reader-name model)
                                    (getf model :book) (getf model :weeks))
                            :key "question")
                   (ui:stack (list (ui:button "Not now" :on-click :not-now :key "no")
                                   (ui:button "Lend it" :on-click :lend :key "yes"))
                             :direction :horizontal :key "answers"))
             :title "Lend this book?" :on-close :not-now :key "ask"))

(defmethod ui:ui-view ((program desk) model)
  (ui:window (list (ui:grid (list (readers-part model) (loan-part model)) :columns 2 :key "page")
                   (and (getf model :asking) (lend-dialog model)))
             :key "main" :title "Library: front desk"))
