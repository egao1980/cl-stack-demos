(in-package #:harness-demos-ui-layout)

;;;; 11. Two views of one run, each behind a wire, each with its own layout
;;;; (ui-layout 0.7.0, ui-layout#4).

;;; The program ---------------------------------------------------------------

(defparameter *walk-rules*
  (layout-rules
   :breakpoints '((:width (narrow 0) (wide 560)))
   :rules '((rule (:apply beside) :- (:width wide))
            (rule (:apply below) :- (:width narrow)))
   :constraints
   '((beside (= (left "stops") 0) (= (top "stops") 0)
             (= (bottom "stops") (height :self)) (= (width "stops") 180)
             (= (left "map") (+ (right "stops") 8)) (= (right "map") (width :self))
             (= (top "map") 0)
             (= (left "about") (left "map")) (= (right "about") (width :self))
             (= (top "about") (+ (bottom "map") 8)) (= (bottom "about") (height :self)))
     (below (= (left "stops") 0) (= (width "stops") (width :self)) (= (top "stops") 0)
            (= (left "map") 0) (= (width "map") (width :self))
            (= (top "map") (+ (bottom "stops") 8))
            (= (left "about") 0) (= (width "about") (width :self))
            (= (top "about") (+ (bottom "map") 8)) (= (bottom "about") (height :self)))))
  "Where the panes \"stops\", \"map\" and \"about\" of a walk go.")

(defparameter *walk-stops* '("Old harbour" "Rope works" "Lighthouse"))

(defparameter *walk-text*
  (format nil "~@{~A~^ ~}" "The path follows the sea wall from the harbour to the light."
          "At high tide the last steps are wet. The keeper's house has a tap and a bench."))

(defclass walk () ())

(defmethod ui:ui-init ((program walk))
  '())

(defmethod ui:ui-update ((program walk) model message)
  (declare (ignore message))
  model)

(defmethod ui:ui-view ((program walk) model)
  (declare (ignore model))
  (ui:window
   (list (constrained (list (ui:stack (loop for stop in *walk-stops*
                                            collect (ui:text stop :key stop))
                                      :key "stops")
                            (ui:image "map" :alt "Map" :key "map")
                            (ui:text *walk-text* :key "about"))
                      :key "walk" :constraints (list *walk-rules*)))
   :title "Walk" :key "w"))

;;; A view behind the wire ----------------------------------------------------
;;;
;;; It knows the wire and no layout: it measures, reports sizes, and puts things
;;; where it is told. ui-wire has no message for rectangles yet, so a channel beside
;;; the wire stands in for that one.

(defclass remote-view ()
  ((name :initarg :name :reader view-name)
   (width :initarg :width :accessor view-width)
   (height :initarg :height :reader view-height)
   (wire :initform (wire:make-wire-view) :reader view-wire)
   (connection :accessor view-connection)
   (answers-out :accessor view-answers-out :documentation "The run's end.")
   (answers-in :accessor view-answers-in)
   (rectangles :initform '() :accessor view-rectangles
               :documentation "((HANDLE LEFT TOP WIDTH HEIGHT) ...), as last told.")
   (reported :initform '() :accessor view-reported
             :documentation "The width of the text whose height was reported.")))

(defun connect-view (endpoint name width height)
  (let ((view (make-instance 'remote-view :name name :width width :height height)))
    (multiple-value-bind (run-end view-end) (wire:make-memory-channel-pair)
      (setf (view-connection view) (wire:wire-accept endpoint run-end))
      (wire:wire-view-connect (view-wire view) view-end))
    (setf (values (view-answers-out view) (view-answers-in view))
          (wire:make-memory-channel-pair))
    (wire:wire-pump (view-connection view))
    (wire:wire-view-pump (view-wire view))
    view))

(defun created-handles (view)
  "((KEY . HANDLE) ...) of the panes, read from the frame VIEW was sent."
  (let ((children (loop for (nil ops) in (wire:wire-view-frames (view-wire view))
                        append (loop for (kind parent handle) in ops
                                     when (eq :insert kind)
                                       collect (cons parent handle)))))
    ;; the panes are the children of the only child of the window
    (let* ((window (cdr (assoc 0 children)))
           (container (cdr (assoc window children))))
      (loop for key in '("stops" "map" "about")
            for (nil . handle) in (remove container children :key #'car :test-not #'eql)
            collect (cons key handle)))))

(defun pane-rectangle (view key)
  "Where VIEW has the pane KEY; NIL before it was told."
  (cdr (assoc (cdr (assoc key (created-handles view) :test #'equal)) (view-rectangles view))))

(defun text-height (width)
  "A character of the text is 8 wide, a line 20 high."
  (* 20 (ceiling (* 8 (length *walk-text*)) width)))

(defun say-size (view key-path what value)
  (wire:wire-view-set-fact (view-wire view) (layout-fact-name key-path what) value))

(defun resize-view (view width)
  "The person moves the edge of VIEW's window."
  (setf (view-width view) width)
  (say-size view '("w" "walk") :width width))

(defun report-all (view)
  "What VIEW says after its first frame."
  (resize-view view (view-width view))
  (say-size view '("w" "walk") :height (view-height view))
  (say-size view '("w" "walk" "stops") :natural-height 84)
  (say-size view '("w" "walk" "about") :natural-height (text-height (view-width view))))

(defun report-wrapped (view)
  "VIEW reports the height of its text again when it got another width. -> true when
there was something to say"
  (let ((width (third (pane-rectangle view "about"))))
    (unless (or (null width) (eql width (view-reported view)))
      (setf (view-reported view) width)
      (say-size view '("w" "walk" "about") :natural-height (text-height width))
      t)))

(defun send-answer (views)
  "The ANSWER of view layouts for VIEWS: it stands in for a message of the wire."
  (lambda (id commit rectangles)
    (let ((view (find id views :key (lambda (view)
                                      (wire:wire-connection-view (view-connection view)))
                               :test #'equal)))
      (wire:channel-send (view-answers-out view)
                         (json:encode (wire:wire-value (cons commit rectangles)))))))

(defun run-turn (views layouts)
  "The run reads what came, and answers. -> the number of views answered"
  (dolist (view views)
    (wire:wire-pump (view-connection view)))
  (update-view-layouts layouts))

(defun view-turn (view)
  "VIEW takes what came. -> the texts of the answers"
  (wire:wire-view-pump (view-wire view))
  (loop for text = (wire:channel-receive (view-answers-in view))
        while (stringp text)
        collect text
        do (destructuring-bind (commit . rectangles) (wire:wire-datum (json:decode text))
             (declare (ignore commit))
             (loop for (handle . rectangle) in rectangles
                   do (setf (view-rectangles view)
                            (cons (cons handle rectangle)
                                  (remove handle (view-rectangles view) :key #'first)))))))

;;; Section 11 ----------------------------------------------------------------

(defun show-view (view expected)
  (out "  ~A, ~D x ~D" (view-name view) (view-width view) (view-height view))
  (check (show-rectangles (loop for key in '("stops" "map" "about")
                                collect (cons key (pane-rectangle view key))))
         expected (view-name view)))

(defun round-trip (views layouts)
  (check (run-turn views layouts) 1 "one view is answered")
  (dolist (view views)
    (dolist (text (view-turn view))
      (out "  to the ~A: ~A" (view-name view) text))))

(defun demo-views ()
  (let ((run (headless:make-headless-ui (make-instance 'walk) :name "walk-demo")))
    (unwind-protect
         (let* ((endpoint (wire:make-wire-endpoint run))
                (desktop (connect-view endpoint "desktop" 900 400))
                (phone (connect-view endpoint "phone" 360 600))
                (plain (connect-view endpoint "old view" 360 600))
                (views (list desktop phone plain))
                (layouts (make-view-layouts run (send-answer views))))
           (out "Three views of one run behind ui-wire. Two report sizes as facts:")
           (report-all desktop)
           (report-all phone)
           (check (run-turn views layouts) 2 "two views are answered")
           (mapc #'view-turn views)
           (show-view desktop '(("stops" 0 0 180 400) ("map" 188 0 712 352)
                                ("about" 188 360 712 40)))
           (show-view phone '(("stops" 0 0 360 84) ("map" 0 92 360 420)
                              ("about" 0 520 360 80)))
           (check (view-rectangles plain) '() "a view that reports nothing")
           (out "The third says nothing, is told nothing, and shows a stack.")
           (out "The text of the desktop is ~D wide, not 900, so its height is said again:"
                (third (pane-rectangle desktop "about")))
           (out "  ~:[nothing new~;reported~], ~D high" (report-wrapped desktop)
                (text-height (third (pane-rectangle desktop "about"))))
           (check (run-turn views layouts) 0 "the same height")
           (report-wrapped phone)
           (out "~%The phone gets narrower, 360 to 240. First round trip, the widths:")
           (let ((commit (ui:ui-run-commit run)))
             (resize-view phone 240)
             (round-trip views layouts)
             (out "Second round trip, because the text wraps at the new width:")
             (report-wrapped phone)
             (round-trip views layouts)
             (check (ui:ui-run-commit run) commit "a resize is no commit"))
           (show-view phone '(("stops" 0 0 240 84) ("map" 0 92 240 400)
                              ("about" 0 500 240 100)))
           (out "The desktop's window crosses the breakpoint of the rules, 900 to 500:")
           (resize-view desktop 500)
           (round-trip views layouts)
           (report-wrapped desktop)
           (round-trip views layouts)
           (show-view desktop '(("stops" 0 0 500 84) ("map" 0 92 500 240)
                                ("about" 0 340 500 60)))
           (out "~%A view that lies: the phone says it is -5 wide, then that its map cannot be~%~
      lower than 5000.")
           (resize-view phone -5)
           (check (run-turn views layouts) 0 "no size, no answer")
           (resize-view phone 240)
           (say-size phone '("w" "walk" "map") :min-height 5000)
           (check (run-turn views layouts) 0 "no layout, no answer")
           (loop for (path condition) in (view-layouts-problems
                                          layouts
                                          (wire:wire-connection-view (view-connection phone)))
                 do (out "  ~A keeps its rectangles:" (text path))
                    (show-text (layout-report-text (layout-infeasible-report condition))))
           (show-view phone '(("stops" 0 0 240 84) ("map" 0 92 240 400)
                              ("about" 0 500 240 100)))
           (out "The desktop hears nothing of it.")
           (check (view-turn desktop) '() "nothing for the desktop"))
      (ui:ui-stop run))))
