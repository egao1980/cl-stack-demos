(in-package #:harness-demos-ui-impeller-text)

;;; The application: the order form of a print shop. An ordinary ui-protocol program that knows
;;; nothing of keys, carets, input methods or the window: it hears whole values.

(defparameter *cities*
  '(("haifa" . "Haifa") ("kyoto" . "Kyoto") ("oslo" . "Oslo") ("oxford" . "Oxford")
    ("porto" . "Porto") ("tokyo" . "Tokyo")))

(defclass order ()
  ((heard :initform '() :accessor order-heard
          :documentation "The events not yet written to the transcript, newest first."))
  (:documentation "The model is a plist: the fields :NAME :NOTE :REFERENCE :AMOUNT :CITY :CODE, what
is typed into the city's field as :SEARCH, the :LOG, newest first, the :CAPTION and :SAVED."))

(defmethod ui:ui-init ((program order))
  (list :name "" :note "" :reference "" :amount "" :city nil :search "" :code ""
        :log '() :caption "An order form" :saved nil))

(defun with (model &rest changes)
  (append changes (loop for (name value) on model by #'cddr
                        unless (loop for key in changes by #'cddr thereis (eq key name))
                          append (list name value))))

(defun one-line (text)
  "TEXT for one line of a log: a sign for each line break."
  (substitute (code-char #x21B5) #\Newline text))

(defun entry (count field event value)
  "One line of the event log. Of the access code it says only that something came."
  (format nil "~d  ~(~a~) ~(~s~) ~a" count field event
          (if (eq field :code) "(not shown)" (format nil "\"~a\"" (one-line value)))))

(defun hear (program model field event value)
  "MODEL with the event in its log."
  (let ((line (entry (1+ (length (getf model :log))) field event value)))
    (push line (order-heard program))
    (with model :log (cons line (getf model :log)))))

(defmethod ui:ui-update ((program order) model message)
  (destructuring-bind (name &optional value) (if (consp message) message (list message))
    (values
     (ecase name
       ((:name :note :amount :code) (with (hear program model name :change value) name value))
       ;; a program that answers with another text than it was told
       (:reference (with (hear program model name :change value) :reference (string-upcase value)))
       (:search (with (hear program model :city :search value) :search value))
       (:city (with (hear program model name :change value) :city value :search ""))
       (:save (with model :saved t))
       (:caption (with model :caption value)))
     nil)))

(defun matching-cities (model)
  (remove-if-not (lambda (city) (search (getf model :search) (cdr city) :test #'char-equal))
                 *cities*))

(defun number-problem (amount)
  (unless (every #'digit-char-p amount) "Digits only"))

(defun order-form (model)
  (ui:stack
   (list (ui:text-input "name" :label "Name" :value (getf model :name) :on-change :name
                               :key "name")
         (ui:textarea "note" :label "Note" :rows 5 :value (getf model :note) :on-change :note
                             :key "note")
         (ui:grid (list (ui:text-input "reference" :label "Reference" :key "reference"
                                                   :value (getf model :reference)
                                                   :on-change :reference)
                        (ui:number-input "amount" :label "Amount" :key "amount" :min 0 :step 50
                                                  :value (getf model :amount) :on-change :amount
                                                  :error (number-problem (getf model :amount)))
                        (ui:combobox "city" (loop for (key . label) in (matching-cities model)
                                                                          collect (ui:option label :key key))
                                     :label "Deliver to" :key "city" :value (getf model :city)
                                     :text (getf model :search)
                                     :on-search :search :on-change :city)
                        (ui:text-input "code" :label "Access code" :key "code"
                                              :value (getf model :code) :on-change :code
                                              :a11y '(:secret t)))
                  :columns 2 :key "rest")
         (ui:button (if (getf model :saved) "Saved" "Save order") :on-click :save :key "save"))
   :key "form"))

(defconstant +log-lines+ 13)

(defun log-line (line)
  "LINE as it fits into the log: of a long value its end, where the typing goes on."
  (let ((quote (position #\" line)))
    (if (and quote (> (- (length line) quote) 30))
        (uiop:strcat (subseq line 0 (1+ quote)) "…" (subseq line (- (length line) 27)))
        line)))

(defun event-log (model)
  (ui:card (loop for line in (reverse (subseq (getf model :log)
                                              0 (min +log-lines+ (length (getf model :log)))))
                 for row from 0
                 collect (ui:text (log-line line) :key (format nil "line-~d" row)))
           :title "What the program hears" :key "log"))

(defmethod ui:ui-view ((program order) model)
  (ui:window (list (ui:heading (getf model :caption) :level 2 :key "caption")
                   (ui:grid (list (order-form model) (event-log model)) :columns 2 :key "page"))
             :key "main" :title "Print shop: new order"))

(defparameter *name* '("main" "page" "form" "name"))
(defparameter *note* '("main" "page" "form" "note"))
(defparameter *reference* '("main" "page" "form" "rest" "reference"))
(defparameter *amount* '("main" "page" "form" "rest" "amount"))
(defparameter *city* '("main" "page" "form" "rest" "city"))
(defparameter *code* '("main" "page" "form" "rest" "code"))
(defparameter *save* '("main" "page" "form" "save"))

(defun order-rules ()
  "The backend's own rules and one more: in the note, Ctrl with the Cyrillic zhe takes a word away."
  (append (core:rendered-rules)
          '((logic:rule (:edit-binding :textarea "Ctrl+ж" :delete-word-back)))))
