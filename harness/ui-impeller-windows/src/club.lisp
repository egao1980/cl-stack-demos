(in-package #:harness-demos-ui-impeller-windows)

;;; The application: the desk of a walking club, an ordinary ui-protocol program. One run shows two
;;; windows, the routes and the map, and a tray.

(defparameter *routes*
  '(("harbour" "Harbour path" 4200 35)
    ("moor" "Moor crossing" 14800 380)
    ("cliff" "Cliff stairs" 3100 210)
    ("mill" "Old mill loop" 7500 120))
  "(ID NAME METRES CLIMB) each.")

(defclass club () ()
  (:documentation "The model is a plist: :ROUTES; :SORT, a column's name, with a minus in front
for the largest first; :PICKED, the id of a route; :SUNDAY, ids; :NOTE and :PINNED, texts; :POINTS,
the line on the map; :DRAWING, true while the button is down; :AT, how far the walker is, 0 to 1;
:WALKING; :NEWS, the line at the foot of the first window."))

(defmethod ui:ui-init ((program club))
  (list :routes *routes* :sort nil :picked nil :sunday '() :note "" :pinned nil
        :points '() :drawing nil :at nil :walking t :news "Four routes"))

(defun with (model &rest changes)
  (loop with new = (copy-list model)
        for (name value) on changes by #'cddr
        do (setf (getf new name) value)
        finally (return new)))

(defun route (model id) (assoc id (getf model :routes) :test #'equal))
(defun route-name (model id) (second (route model id)))
(defun kilometres (metres) (format nil "~,1f" (/ metres 1000)))

;;; ---- a file from the desktop ----

(defun read-route (path)
  "The route in the file at PATH, three lines: a name, metres, metres of climb; or NIL when that is
not what the file says. It comes from anywhere, so nothing in it is evaluated."
  (with-open-file (in path :external-format :utf-8 :if-does-not-exist nil)
    (when in
      (flet ((line () (string-trim '(#\Return #\Space) (read-line in nil ""))))
        (let* ((name (line))
               (metres (parse-integer (line) :junk-allowed t))
               (climb (parse-integer (line) :junk-allowed t)))
          (when (and (plusp (length name)) metres climb)
            (list (string-downcase (pathname-name path)) name metres climb)))))))

(defun take-files (model paths)
  (let ((new (remove nil (mapcar #'read-route paths))))
    (with model
      :routes (append (getf model :routes)
                      (remove-if (lambda (route) (route model (first route))) new))
      :news (if new
                (format nil "~{~a~^, ~} came from a file" (mapcar #'second new))
                "No route in that file"))))

;;; ---- what happens ----

(defun on-map (x y)
  (list (max 0 (min +map-width+ x)) (max 0 (min +map-height+ y))))

(defun draw-with (model kind x y button)
  "MODEL after the pointer event KIND on the map: a line is drawn with the left button down."
  (cond ((and (eq kind :down) (eq button :left))
         (with model :drawing t :at nil :points (list (on-map x y))))
        ((not (getf model :drawing)) model)
        ((eq kind :move)
         (with model :points (append (getf model :points) (list (on-map x y)))))
        ((eq kind :up)
         (let ((points (getf model :points)))
           (with model :drawing nil :at (and (rest points) 0)
                       :news (if (rest points)
                                 (format nil "A line of ~a km"
                                         (kilometres (* 10 (line-length points))))
                                 "A point is no walk"))))
        (t model)))

(defmethod ui:ui-update ((program club) model message)
  (destructuring-bind (name &rest values) (if (consp message) message (list message))
    (let ((value (first values)))
      (ecase name
        (:sort (with model :sort value))
        (:pick (with model :picked (first value)))
        (:plan (with model :sunday (append (remove value (getf model :sunday) :test #'equal)
                                           (list value))
                           :news (format nil "~a is planned for Sunday" (route-name model value))))
        (:files (take-files model value))
        (:note (with model :note value))
        (:pinned (with model :pinned value))
        (:draw (destructuring-bind (kind x y button modifiers) values
                 (declare (ignore modifiers))
                 (draw-with model kind x y button)))
        (:tick (with model :at (mod (+ (getf model :at) 1/150) 1)))
        (:walk (with model :walking (not (getf model :walking))))
        (:clear (with model :points '() :at nil :news "The map is empty"))
        (:quit (values model :quit))))))

(defmethod ui:ui-subscriptions ((program club) model)
  (when (and (getf model :walking) (getf model :at))
    (list (ui:every 1/30 '(:tick)))))

;;; ---- the first window ----

(defun route-table (model)
  "The table sorts its rows itself, by what a column reads and not by the text it shows."
  (ui:table (getf model :routes)
            (list (canvas:column "Route" #'second :name "name" :sortable t)
                  (canvas:column "km" #'third :format #'kilometres :name "km" :sortable t)
                  (canvas:column "Climb, m" #'fourth :name "climb" :sortable t))
            :key "table" :caption "Routes" :row-key #'first
            :sort (getf model :sort) :on-sort :sort
            :selection-mode :single :on-select :pick
            :selected (and (getf model :picked) (list (getf model :picked)))))

(defun plan-tree ()
  (flet ((walk (key label &rest options)
           (apply #'ui:tree-item label nil :key key :drag key options)))
    (ui:tree (list (ui:tree-item "Spring" (list (walk "harbour" "Harbour path")
                                                (walk "mill" "Old mill loop"))
                                 :key "spring" :initial-expanded t)
                   (ui:tree-item "Autumn" (list (walk "moor" "Moor crossing")
                                                (walk "cliff" "Cliff stairs (closed)" :busy t))
                                 :key "autumn" :initial-expanded t))
             :key "tree" :label "By season")))

(defun sunday-card (model)
  (ui:card (or (loop for id in (getf model :sunday)
                     collect (ui:text (route-name model id) :key id))
               (list (ui:text "Drag a walk here" :key "empty")))
           :key "sunday" :title "Next Sunday" :on-drop :plan))

(defparameter *desk*
  '((= (left "table") 0) (= (right "table") (width :self)) (= (top "table") 0)
    (= (left "tree") 0) (= (top "tree") (+ (bottom "table") 16))
    (= (left "sunday") (+ (right "tree") 16)) (= (right "sunday") (width :self))
    (= (top "sunday") (top "tree"))
    ;; the card has three parts of the width where the tree has two
    (= (* 2 (width "sunday")) (* 3 (width "tree")))
    (= (left "news") 0) (= (right "news") (width :self)) (= (bottom "news") (height :self))
    (>= (top "news") (+ (bottom "tree") 16)) (>= (top "news") (+ (bottom "sunday") 16)))
  "Where the parts of the first window stand.")

(defconstant +routes-width+ 540)
(defconstant +map-window-width+ 524)
(defconstant +height+ 540)

(defun routes-window (model)
  (ui:window (list (layout:constrained (list (route-table model) (plan-tree) (sunday-card model)
                                             (ui:text (getf model :news) :key "news"))
                                       :key "desk" :constraints *desk*))
             :key "routes" :title "Walking club: routes" :width +routes-width+ :height +height+
             :on-drop :files :on-close :quit))

;;; ---- the second window ----

(defun map-window (model)
  (let ((points (getf model :points)) (at (getf model :at)))
    (ui:window
     (list (ui:text-input "note" :key "note" :label "Note for the walkers" :on-change :note
                                 :value (getf model :note))
           (ui:drawing-view :key "map" :width +map-width+ :height +map-height+
                            :draw-list (map-drawing points at) :on-pointer :draw
                            :a11y '(:label "Map"))
           (ui:drawing-view :key "profile" :width +map-width+ :height +profile-height+
                            :draw-list (profile-drawing points at)
                            :a11y (list :label (if (rest points)
                                                   (format nil "Profile, ~d m of climb" (climb points))
                                                   "Profile, no line yet")))
           (ui:text (if (getf model :pinned)
                        (format nil "Pinned: ~a" (getf model :pinned))
                        "Nothing pinned")
                    :key "pinned"))
     :key "map" :title "Walking club: map" :width +map-window-width+ :height +height+
     :on-drop-text :pinned)))

;;; ---- the tray ----

(defun club-tray (model)
  (ui:tray :key "tray" :tooltip "Walking club"
           :menu (ui:menu "Club"
                          (list (ui:menu-item "The walker walks" :key "walk" :kind :check
                                              :checked (getf model :walking) :on-click :walk)
                                (ui:menu-item "Clear the map" :key "clear" :on-click :clear
                                              :enabled (and (getf model :points) t))
                                (ui:menu-separator :key "line")
                                (ui:menu-item "Quit" :key "quit" :on-click :quit))
                          :key "menu")))

(defmethod ui:ui-view ((program club) model)
  (list (routes-window model) (map-window model) (club-tray model)))

;;; ---- the rule ----

(defun club-rules ()
  "ui-protocol's rules for events and one of the club: a path that is under repair, a busy node, is
not planned."
  (append (ui:ui-event-rules)
          (list '(logic:rule (:refused ?e 45 :closed)
                  :- (:drop ?e ?source ?position) (:busy ?source)))))
