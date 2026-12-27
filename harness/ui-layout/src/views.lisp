(in-package #:harness-demos-ui-layout)

;;;; 11. Two views of one run, each behind a wire, each with its own layout
;;;; (ui-layout, ui-layout#4). The rectangles come in ui-wire's message LAYOUT.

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

;;; The run's end -------------------------------------------------------------

(defun layout-endpoint (run)
  "An endpoint for RUN that tells each view its rectangles: the recipe of ui-layout's
README. -> the endpoint and its view layouts"
  (let (endpoint layouts)
    (setf endpoint (wire:make-wire-endpoint
                    run :after-turn (lambda (lost)
                                      (dolist (view lost)
                                        (repeat-view-layouts layouts view))
                                      (update-view-layouts layouts)))
          layouts (make-view-layouts
                   run (lambda (view commit rectangles)
                         (wire:wire-send-layout endpoint view commit rectangles))))
    (values endpoint layouts)))

;;; A view behind the wire ----------------------------------------------------
;;;
;;; It knows the wire and no layout: it measures, reports sizes, and puts things
;;; where it is told.

(defclass remote-view ()
  ((name :initarg :name :reader view-name)
   (width :initarg :width :accessor view-width)
   (height :initarg :height :reader view-height)
   (wire :initarg :wire :reader view-wire)
   (connection :initform nil :accessor view-connection)
   (texts :initform '() :accessor view-texts
          :documentation "The messages LAYOUT read since VIEW-TURN gave them, the last first.")
   (reported :initform '() :accessor view-reported
             :documentation "The width of the text whose height was reported.")))

(defclass shown-channel (wire:wire-channel)
  ((inner :initarg :inner :reader inner-channel)
   (view :initarg :view :reader channel-view))
  (:documentation "INNER, with the messages LAYOUT that VIEW reads kept to be shown."))

(defmethod wire:channel-receive ((channel shown-channel) &key (timeout 0))
  (let ((text (wire:channel-receive (inner-channel channel) :timeout timeout)))
    (when (and (stringp text) (equal "layout" (gethash "type" (json:decode text))))
      (push text (view-texts (channel-view channel))))
    text))

(defmethod wire:channel-send ((channel shown-channel) text)
  (wire:channel-send (inner-channel channel) text))

(defmethod wire:channel-close ((channel shown-channel))
  (wire:channel-close (inner-channel channel)))

(defmethod wire:channel-open-p ((channel shown-channel))
  (wire:channel-open-p (inner-channel channel)))

(defun link-view (endpoint view)
  "VIEW on a new link: the first one, or after BREAK-LINK."
  (multiple-value-bind (run-end view-end) (wire:make-memory-channel-pair)
    (setf (view-connection view) (wire:wire-accept endpoint run-end))
    (wire:wire-view-connect (view-wire view)
                            (make-instance 'shown-channel :inner view-end :view view)))
  (wire:wire-pump (view-connection view))
  (wire:wire-view-pump (view-wire view))
  view)

(defun break-link (view)
  (wire:wire-connection-close (view-connection view))
  (wire:wire-view-pump (view-wire view)))

(defun connect-view (endpoint name width height &key (minor 3))
  (link-view endpoint (make-instance 'remote-view :name name :width width :height height
                                                  :wire (wire:make-wire-view :minor minor))))

(defun pane-rectangle (view key)
  "Where VIEW has the pane KEY; NIL before it was told."
  (wire:wire-view-rectangle (view-wire view) (list "w" "walk" key)))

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

(defun run-turn (views)
  "The run reads what came, and answers."
  (dolist (view views)
    (wire:wire-pump (view-connection view))))

(defun view-turn (view)
  "VIEW takes what came. -> the messages LAYOUT among it"
  (wire:wire-view-pump (view-wire view))
  (reverse (shiftf (view-texts view) '())))

;;; Section 11 ----------------------------------------------------------------

(defun show-view (view expected)
  (out "  ~A, ~D x ~D" (view-name view) (view-width view) (view-height view))
  (check (show-rectangles (loop for key in '("stops" "map" "about")
                                collect (cons key (pane-rectangle view key))))
         expected (view-name view)))

(defun answers (views)
  "One turn of the run and of VIEWS. -> ((VIEW . TEXT) ...), what they were told"
  (run-turn views)
  (loop for view in views
        append (loop for text in (view-turn view)
                     collect (cons view text))))

(defun show-answers (answers)
  (loop for (view . text) in answers
        do (out "  to the ~A: ~A" (view-name view) text)))

(defun round-trip (views)
  (let ((answers (answers views)))
    (check (length answers) 1 "one view is answered")
    (show-answers answers)))

(defun settled-answers (view views)
  "What VIEWS are told until there is no more, VIEW wrapping its text on the way."
  (loop repeat 4
        append (answers views)
        do (report-wrapped view)))

(defun show-log (text)
  "TEXT, one line of a log, without its time and without the rest of the report."
  (let ((report "cannot hold together"))
    (check (count #\Newline text) 1 "it is logged once")
    (out "  ~A..." (subseq text (search "WARN" text) (+ (search report text) (length report))))))

(defun demo-views ()
  (let ((run (headless:make-headless-ui (make-instance 'walk) :name "walk-demo")))
    (unwind-protect
         (multiple-value-bind (endpoint layouts) (layout-endpoint run)
           (let* ((desktop (connect-view endpoint "desktop" 900 400))
                  (phone (connect-view endpoint "phone" 360 600))
                  (old (connect-view endpoint "old view" 360 600 :minor 2))
                  (views (list desktop phone old)))
             (out "Three views of one run behind ui-wire. Each reports its sizes as facts:")
             (mapc #'report-all views)
             (check (mapcar #'first (answers views)) (list desktop phone) "two views are answered")
             (show-view desktop '(("stops" 0 0 180 400) ("map" 188 0 712 352)
                                  ("about" 188 360 712 40)))
             (show-view phone '(("stops" 0 0 360 84) ("map" 0 92 360 420)
                                ("about" 0 520 360 80)))
             (check (loop for key in '("stops" "map" "about") collect (pane-rectangle old key))
                    '(nil nil nil) "a view of an older wire")
             (out "The third speaks wire 1.2, is told nothing, and shows a stack.")
             (out "The text of the desktop is ~D wide, not 900, so its height is said again:"
                  (third (pane-rectangle desktop "about")))
             (out "  ~:[nothing new~;reported~], ~D high" (report-wrapped desktop)
                  (text-height (third (pane-rectangle desktop "about"))))
             (check (answers views) '() "the same height")
             (report-wrapped phone)
             (out "~%The phone gets narrower, 360 to 240. First round trip, the widths:")
             (let ((commit (ui:ui-run-commit run)))
               (resize-view phone 240)
               (round-trip views)
               (out "Second round trip, because the text wraps at the new width:")
               (report-wrapped phone)
               (round-trip views)
               (check (ui:ui-run-commit run) commit "a resize is no commit"))
             (show-view phone '(("stops" 0 0 240 84) ("map" 0 92 240 400)
                                ("about" 0 500 240 100)))
             (out "The desktop's window crosses the breakpoint of the rules, 900 to 500:")
             (resize-view desktop 500)
             (round-trip views)
             (report-wrapped desktop)
             (round-trip views)
             (show-view desktop '(("stops" 0 0 500 84) ("map" 0 92 500 240)
                                  ("about" 0 340 500 60)))
             (out "~%The phone loses its link and is 600 wide when it is back. Until then it keeps~%~
      what it had, and then it is told everything:")
             (break-link phone)
             (resize-view phone 600)
             (check (answers (list desktop old)) '() "nobody hears of it")
             (check (pane-rectangle phone "map") '(0 92 240 400) "away, the phone keeps what it had")
             (link-view endpoint phone)
             (show-answers (settled-answers phone views))
             (show-view phone '(("stops" 0 0 180 600) ("map" 188 0 412 532)
                                ("about" 188 540 412 60)))
             (out "~%A slow phone: its window goes from 600 to 501 in steps of one, and it reads nothing~%~
      meanwhile. Then it reads what there is, and wraps its text:")
             (loop for width from 600 downto 501
                   do (resize-view phone width)
                      (run-turn views))
             (show-answers (settled-answers phone views))
             (out "~%A view that lies: the phone says it is -5 wide, then that its map cannot be~%~
      lower than 5000. The log of the run has one line of it:")
             (resize-view phone -5)
             (check (answers views) '() "no size, no answer")
             (resize-view phone 501)
             (say-size phone '("w" "walk" "map") :min-height 5000)
             (show-log (with-output-to-string (stream)
                         (let ((log:*log-backend* (log:make-stream-log-backend :stream stream)))
                           (check (answers views) '() "no layout, no answer"))))
             (loop for (path condition) in (view-layouts-problems
                                            layouts
                                            (wire:wire-connection-view (view-connection phone)))
                   do (out "  ~A keeps its rectangles:" (text path))
                      (show-text (layout-report-text (layout-infeasible-report condition))))
             (show-view phone '(("stops" 0 0 501 84) ("map" 0 92 501 440)
                                ("about" 0 540 501 60)))
             (out "The desktop heard nothing of it.")))
      (ui:ui-stop run))))
