(in-package #:harness-demos-ui-impeller-widgets)

;;; A person at the depot: pointer, wheel and keys, as the events a window gets ------

(defparameter *parcels-path* '("main" "panes" "work" "parcels"))
(defparameter *halls-path* '("main" "panes" "side" "halls"))

(defun name-of (stage key-path)
  (getf (ui:ui-tree :run (stage-run stage) :root key-path :depth 0) :name))

(defun chosen (stage)
  "Which alternative the parcel's details have, :CARD or :LINE."
  (getf (first (ui:ui-choices :run (stage-run stage))) :chosen))

(defun pane-width (stage)
  "What the backend told the run about the right pane, a fact about a node."
  (car (last (first (ui:ui-node-facts (stage-run stage) :display '("main" "panes" "work"))))))

(defun scroll-of (stage key-path)
  (second (core:rendered-scroll (stage-run stage) key-path)))

(defun person-scene ()
  (with-stage (stage (make-instance 'depot) :images #'plan-image :name "depot")
    (let ((run (stage-run stage)))
      (pause stage 0.6)
      ;; a row: the card, the plan and a button change with the model
      (check (not (prop stage '("main" "bar" "send") :enabled)) "nothing to send yet")
      (click stage *parcels-path* :part :row :index 2)
      (out "a click on a row: ~a, the image is ~s" (name-of stage '("main" "panes" "work" "details"))
           (prop stage '("main" "panes" "side" "plan") :source))
      (check (equal (prop stage *parcels-path* :selected) '(2)) "the row is selected")
      (check (equal (prop stage '("main" "panes" "side" "plan") :source) "plan/dock-a/3")
             "the plan marks the parcel's bay")
      (check (prop stage '("main" "bar" "send") :enabled) "now it can be sent")
      (pause stage 0.5)
      ;; the wheel
      (wheel stage *parcels-path* 6)
      (out "the wheel over the table: scrolled by ~d units" (round (scroll-of stage *parcels-path*)))
      (check (plusp (scroll-of stage *parcels-path*)) "the table scrolled")
      (check (zerop (scroll-of stage '("main"))) "and the window did not")
      ;; the divider: a narrow pane has another layout
      (let ((before (list (pane-width stage) (chosen stage)))
            (divider (middle stage '("main" "panes") :divider)))
        (glide stage divider)
        (check (eq (core:rendered-cursor run) :resize-horizontal) "the divider has its cursor")
        (drag stage divider (list 500 (second divider)) 1.2)
        (out "the divider dragged: the pane was ~d wide with a ~(~a~), now ~d with a ~(~a~)"
             (first before) (second before) (pane-width stage) (chosen stage))
        (check (and (eq (second before) :card) (eq (chosen stage) :line))
               "the rules chose the other layout")
        (check (< (pane-width stage) +wide+ (first before)) "because of the width of the pane"))
      (pause stage 0.4)
      ;; the tree
      (click stage *halls-path* :part :toggle :index 3)
      (click stage *halls-path* :part :row :index 5 :seconds 0.4)
      (out "another hall from the tree: ~a, the plan is ~s" (name-of stage *parcels-path*)
           (prop stage '("main" "panes" "side" "plan") :source))
      (check (equal (prop stage '("main" "panes" "side" "plan") :source) "plan/cold/0")
             "the plan of the other hall")
      (pause stage 0.4)
      ;; the popover
      (click stage '("main" "bar" "filter"))
      (let ((thumb (middle stage '("main" "filters" "heaviest") :thumb)))
        (drag stage thumb (list (- (first thumb) 50) (second thumb)) 1))
      (out "the slider in the popover: ~a, ~a" (name-of stage '("main" "filters" "heaviest"))
           (name-of stage *parcels-path*))
      (check (< (prop stage '("main" "filters" "heaviest") :value) 30) "the slider moved")
      (check (< (length (prop stage *parcels-path* :rows)) 10) "fewer parcels are shown")
      (pause stage 0.3)
      (key stage "Escape")
      (check (not (mounted-p stage '("main" "filters"))) "Escape closes the popover")
      ;; keys alone: Tab moves the ring, the arrows the row, Enter presses
      (let ((order (core:rendered-focus-order run)))
        (loop until (equal (core:rendered-focus run) *parcels-path*)
              repeat (length order)
              do (key stage "Tab" 0.25))
        (check (equal (core:rendered-focus run) *parcels-path*) "Tab reaches the table"))
      (key stage "Space")
      (key stage "ArrowDown")
      (out "Tab to the table, an arrow and Space: row ~{~d~}, ~a"
           (prop stage *parcels-path* :selected)
           (name-of stage '("main" "panes" "work" "details")))
      (check (prop stage *parcels-path* :selected) "the keys picked a row")
      (loop until (equal (core:rendered-focus run) '("main" "bar" "send"))
            repeat 10
            do (key stage "Tab" 0.25))
      (key stage "Enter" 0.6)
      (check (equal (core:rendered-surface run) '("main" "send")) "Enter opened the dialog")
      (key stage "Tab")
      (key stage "Tab")
      (check (equal (core:rendered-focus run) '("main" "send" "answers" "yes"))
             "Tab stays in the dialog")
      (key stage "Enter" 0.8)
      (out "Tab and Enter: the dialog answered, ~a" (name-of stage '("main" "van")))
      (check (= (prop stage '("main" "van") :value) 2) "the van has one parcel more")
      (check (null (core:rendered-layout-report run)) "every layout had a solution"))))

(defun demo-person ()
  (banner "4. The depot, used by a person")
  (person-scene))
