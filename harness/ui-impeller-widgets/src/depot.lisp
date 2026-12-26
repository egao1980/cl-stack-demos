(in-package #:harness-demos-ui-impeller-widgets)

;;; The application: the parcel desk of a depot. An ordinary ui-protocol program; nothing in
;;; this file names a backend.

(defparameter *cities* '("Oslo" "Bergen" "Turku" "Riga" "Gdansk" "Malmo" "Tartu"))

(defparameter *parcels*
  (loop for number from 0 below 40
        for (place nil bays) = (elt *places* (mod (* number 7) 4))
        collect (list :id (format nil "P-~d" (+ 101 number))
                      :to (elt *cities* (mod (* number 3) 7))
                      :kg (+ 2 (mod (* number 11) 29))
                      :place place
                      :bay (+ 1 (mod (floor number 4) bays))
                      :late (zerop (mod number 5))))
  "What waits in the halls. The same list in every run.")

(defconstant +van-load+ 6)
(defconstant +wide+ 520 "From this width of the right pane on, a parcel's details are a card.")

(defparameter *carrier-key* "swordfish-9 " "A secret: no picture and no agent sees it.")

(defclass depot () ()
  (:documentation "The model is a plist: :PLACE :OPEN (regions) :PICKED (a parcel's id) :SORT
:SPLIT :HEAVIEST :LATE :FILTER and :ASKING (what is open) :SENT (ids) :KEY :AGENT (a line)."))

(defmethod ui:ui-init ((program depot))
  (values (list :place "dock-a" :open '("north") :picked nil :sort nil :split 30 :heaviest 30
                :late nil :filter nil :asking nil :sent '("P-111") :key *carrier-key* :agent nil)
          nil))

(defun with (model &rest changes)
  (append changes (loop for (key value) on model by #'cddr
                        unless (member key changes) append (list key value))))

(defun sent-p (model parcel)
  (and (member (getf parcel :id) (getf model :sent) :test #'equal) t))

(defun shown-parcels (model)
  (remove-if-not (lambda (parcel)
                   (and (equal (getf parcel :place) (getf model :place))
                        (<= (getf parcel :kg) (getf model :heaviest))
                        (or (getf parcel :late) (not (getf model :late)))))
                 *parcels*))

(defun picked-parcel (model)
  (find (getf model :picked) *parcels* :key (lambda (parcel) (getf parcel :id)) :test #'equal))

(defun sendable-p (model)
  (let ((parcel (picked-parcel model)))
    (and parcel (not (sent-p model parcel)) (< (length (getf model :sent)) +van-load+))))

(defmethod ui:ui-update ((program depot) model message)
  (destructuring-bind (name &optional value open-p) (if (consp message) message (list message))
    (values
     (ecase name
       (:place (let ((place (car (last (first value)))))
                 (if (place-label place) (with model :place place :picked nil) model)))
       (:region (with model :open (if open-p
                                      (adjoin value (getf model :open) :test #'equal)
                                      (remove value (getf model :open) :test #'equal))))
       (:pick (with model :picked (and value (getf (elt (shown-parcels model) (first value)) :id))))
       (:sort (with model :sort value))
       (:split (with model :split value))
       (:heaviest (with model :heaviest value :picked nil))
       (:late (with model :late value :picked nil))
       (:filter (with model :filter (not (getf model :filter))))
       (:close-filter (with model :filter nil))
       (:ask (with model :asking t))
       (:never-mind (with model :asking nil))
       (:send (if (sendable-p model)
                  (with model :asking nil :sent (cons (getf model :picked) (getf model :sent)))
                  model))
       (:unload (with model :sent '()))
       (:key (with model :key value))
       (:agent (with model :agent value)))
     nil)))

(defun place-tree (model)
  (flet ((region (key label places)
           (ui:tree-item label
                         (loop for place in places
                               collect (ui:tree-item (place-label place) nil :key place))
                         :key key :on-toggle (list :region key)
                         :expanded (and (member key (getf model :open) :test #'equal) t))))
    (ui:tree (list (region "north" "North" '("dock-a" "dock-b"))
                   (region "south" "South" '("yard" "cold")))
             :label "Halls" :key "halls" :on-select :place
             :selected (list (list (if (member (getf model :place) '("dock-a" "dock-b")
                                               :test #'equal)
                                       "north" "south")
                                   (getf model :place))))))

(defun parcel-table (model)
  (let ((shown (shown-parcels model)))
    (ui:table (loop for parcel in shown
                    collect (list* :state (cond ((sent-p model parcel) "in the van")
                                                ((getf parcel :late) "late")
                                                (t "waiting"))
                                   parcel))
              (list (canvas:column "Parcel" :id :name "id" :sortable t)
                    (canvas:column "To" :to :name "to" :sortable t)
                    (canvas:column "Weight, kg" :kg :name "kg" :sortable t)
                    (canvas:column "Bay" :bay :name "bay")
                    (canvas:column "State" :state :name "state"))
              :key "parcels" :sort (getf model :sort) :on-sort :sort
              :caption (format nil "~a: ~d parcel~:p" (place-label (getf model :place))
                               (length shown))
              :empty "No parcel fits the filter"
              :selection-mode :single :on-select :pick
              :selected (let ((at (position (getf model :picked) shown
                                            :key (lambda (parcel) (getf parcel :id))
                                            :test #'equal)))
                          (and at (list at))))))

(defun parcel-details (model)
  "A card where the pane is wide, one line where it is not: the backend tells the run how wide
the pane is, a fact about a node, and the run's rules choose."
  (destructuring-bind (&key id to kg place bay &allow-other-keys) (picked-parcel model)
    (ui:choose
     (list (ui:alternative
            (if id
                (ui:card (list (ui:kv-list (list (cons "To" to)
                                                 (cons "Where" (format nil "~a, bay ~d"
                                                                       (place-label place) bay)))
                                           :key "facts"))
                         :title (format nil "Parcel ~a, ~d kg" id kg))
                (ui:card (list (ui:text "Pick one in the table." :key "hint"))
                         :title "No parcel picked"))
            :when `((:node-fact ?view "main/panes/work" :width ?width) (>= ?width ,+wide+))
            :name :card)
           (ui:alternative
            (ui:text (if id
                         (format nil "~a to ~a, ~d kg, bay ~d" id to kg bay)
                         "No parcel picked"))
            :name :line))
     :key "details")))

(defun filter-popover (model)
  (ui:popover (list (ui:slider "heaviest" :label (format nil "Up to ~d kg" (getf model :heaviest))
                                          :min 2 :max 30 :step 1 :value (getf model :heaviest)
                                          :on-change :heaviest :key "heaviest")
                    (ui:switch "late" :label "Only late ones" :checked (getf model :late)
                                      :on-change :late :key "late"))
              :anchor "bar" :on-close :close-filter :key "filters" :a11y '(:label "Filter")))

(defun send-dialog (model)
  (destructuring-bind (&key id to kg &allow-other-keys) (picked-parcel model)
    (ui:dialog (list (ui:text (format nil "~a, ~d kg, goes to ~a with the next van." id kg to)
                              :key "question")
                     (ui:text-input "key" :label "Carrier key" :value (getf model :key)
                                          :read-only t :a11y '(:secret t) :key "key")
                     (ui:stack (list (ui:button "Not now" :on-click :never-mind :key "no")
                                     (ui:button "Send" :on-click :send :key "yes"))
                               :direction :horizontal :key "answers"))
               :title "Send this parcel?" :on-close :never-mind :key "send")))

(defmethod ui:ui-view ((program depot) model)
  (let ((sent (length (getf model :sent))) (parcel (picked-parcel model)))
    (ui:window
     (list (ui:toolbar (list (ui:button "Filter" :on-click :filter :key "filter"
                                                 :tooltip "Weight and lateness")
                             (ui:button "Send parcel" :on-click :ask :enabled (sendable-p model)
                                                      :key "send")
                             (ui:button "Unload the van" :on-click :unload :key "unload"
                                                         :enabled (plusp sent)))
                       :label "Tools" :key "bar")
           (ui:progress :value sent :max +van-load+ :key "van"
                        :label (format nil "Next van: ~d of ~d" sent +van-load+))
           (ui:split (list (ui:stack (list (place-tree model)
                                           (ui:image (plan-name (getf model :place)
                                                                (and parcel (getf parcel :bay)))
                                                     :alt (format nil "Plan of ~a"
                                                                  (place-label (getf model :place)))
                                                     :width +plan-width+ :height +plan-height+
                                                     :key "plan"))
                                     :key "side")
                           (ui:stack (list (parcel-table model) (parcel-details model))
                                     :key "work"))
                     :position (getf model :split) :on-change :split :key "panes")
           (and (getf model :filter) (filter-popover model))
           (and (getf model :asking) parcel (send-dialog model))
           (ui:status-bar (list (ui:badge "Agent" :key "who"
                                                  :status (if (getf model :agent) :info :neutral))
                                (ui:text (or (getf model :agent) "not here") :key "agent"))
                          :key "foot"))
     :key "main" :title "Depot")))
