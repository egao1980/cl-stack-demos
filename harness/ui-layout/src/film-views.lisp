;;;; views.mp4: the two views of section 11 while their windows change. The link is
;;;; slow on purpose, a round trip takes a second and a half, so that what a person
;;;; sees between a resize and its answer can be seen. Loaded by record-views.sh.

(defpackage #:harness-demos-ui-layout/film-views
  (:use #:cl #:ui-layout #:harness-demos-ui-layout)
  (:local-nicknames (#:ui #:ui-protocol)
                    (#:headless #:ui-protocol/headless)
                    (#:wire #:ui-wire)
                    (#:canvas #:canvas-protocol)
                    (#:json #:json-protocol)
                    (#:browser #:stack-browser))
  (:export #:write-film))

(in-package #:harness-demos-ui-layout/film-views)

(defvar *browser*)
(defvar *frames* nil "The directory of the pictures.")
(defvar *shots* nil "(file . seconds) of each picture, the last first.")
(defvar *views*)
(defvar *endpoint*)
(defvar *caption* "")
(defvar *messages* '() "What went over the link last, by view: (NAME DIRECTION TEXT).")

;;; Drawing -------------------------------------------------------------------

(defun label (x y string &key (size 15) (fill "#1f2937") (weight 400)
                              (family "Segoe UI, sans-serif"))
  (canvas:el :text (list :x x :y y :font-size size :fill fill :font-weight weight
                         :font-family family)
             string))

(defun rect (x y width height fill &optional (stroke "none") (radius 6))
  (canvas:el :rect (list :x x :y y :width width :height height :rx radius
                         :fill fill :stroke stroke)))

(defun wrapped (width)
  "The walk's text in lines, a character 8 wide, words kept whole where they fit."
  (let ((room (max 1 (floor width 8))) (lines '()) (line ""))
    (dolist (word (uiop:split-string *walk-text* :separator " "))
      (let ((longer (if (string= "" line) word (concatenate 'string line " " word))))
        (cond ((<= (length longer) room) (setf line longer))
              (t (push line lines) (setf line word)))))
    (nreverse (cons line lines))))

(defun stops-pane ()
  (loop for stop in *walk-stops*
        for y from 24 by 27
        collect (canvas:el :circle (list :cx 16 :cy (- y 5) :r 5 :fill "#0f766e"))
        collect (label 30 y stop)))

(defun map-pane (width height)
  (list (canvas:el :path (list :d (format nil "M 0 ~D Q ~D ~D ~D ~D L ~D ~D L 0 ~D Z"
                                          (round height 2) (round width 3) (round height 5)
                                          width (round height 3) width height height)
                               :fill "#bae6fd"))
        (canvas:el :path (list :d (format nil "M 20 ~D Q ~D ~D ~D ~D"
                                          (round (* 2 height) 5) (round width 3) (round height 9)
                                          (- width 24) (round height 4))
                               :fill "none" :stroke "#0f766e" :stroke-width 4
                               :stroke-dasharray "9 6"))))

(defun text-pane (width)
  (loop for line in (wrapped width)
        for y from 15 by 20
        collect (label 2 y line :size 14 :family "Consolas, monospace")))

(defun pane (key rectangle)
  (destructuring-bind (x y width height) rectangle
    (apply #'canvas:el :svg (list :x x :y y :width width :height height)
           (rect 0 0 width height (if (string= key "map") "#dcfce7" "#ffffff"))
           (cond ((string= key "stops") (stops-pane))
                 ((string= key "map") (map-pane width height))
                 (t (text-pane width))))))

(defun stacked (key width)
  "Where a view that was told nothing has the pane KEY: a stack."
  (destructuring-bind (top height)
      (cdr (assoc key `(("stops" 0 84) ("map" 92 100)
                        ("about" 200 ,(* 20 (length (wrapped width)))))
                  :test #'string=))
    (list 0 top width height)))

(defun view-picture (view x)
  "VIEW as its person sees it: the panes where it was told, clipped to the window."
  (let ((width (view-width view)) (height (view-height view)))
    (list (label x 92 (format nil "~A, ~D wide" (view-name view) width) :size 17 :weight 600)
          (apply #'canvas:el :svg (list :x x :y 104 :width width :height height)
                 (rect 0 0 width height "#cbd5e1" "none" 0)
                 (loop for key in '("stops" "map" "about")
                       collect (pane key (or (pane-rectangle view key) (stacked key width)))))
          (canvas:el :rect (list :x x :y 104 :width width :height height :fill "none"
                                 :stroke "#64748b" :stroke-width 2)))))

(defun message-lines ()
  (loop for (name direction text) in *messages*
        for y from 636 by 26
        collect (label 40 y (format nil "~A ~A" name direction) :size 15 :weight 600
                                                                :fill "#0f766e")
        collect (label 230 y text :size 15 :family "Consolas, monospace")))

(defun picture ()
  (canvas:el :svg (list :width 1200 :height 720 :view-box "0 0 1200 720")
             (rect 0 0 1200 720 "#eef1f5" "none" 0)
             (label 40 46 *caption* :size 21 :weight 600)
             (view-picture (first *views*) 40)
             (view-picture (second *views*) 800)
             (message-lines)))

;;; Taking the pictures -------------------------------------------------------

(defun take (seconds)
  (let ((file (format nil "~4,'0D.png" (length *shots*))))
    (browser:eval-js *browser*
                     (format nil "document.body.innerHTML = ~A; 0"
                             (json:encode (canvas:to-html (picture)))))
    (with-open-file (out (merge-pathnames file *frames*) :direction :output :if-exists :supersede
                                                         :element-type '(unsigned-byte 8))
      (write-sequence (browser:screenshot *browser*) out))
    (push (cons file seconds) *shots*)))

(defun say (caption seconds)
  (setf *caption* caption)
  (take seconds))

(defun note (view direction text)
  (setf *messages* (append *messages* (list (list (view-name view) direction text)))))

(defun answer-comes (view)
  "The run answers and VIEW takes it."
  (run-turn *views*)
  (dolist (text (view-turn view))
    (note view "is told" text)))

(defun resize-slowly (view to between after)
  "One resize of VIEW and its two round trips, BETWEEN said before the answers."
  (setf *messages* '())
  (resize-view view to)
  (note view "says" (format nil "width ~D" to))
  (say between 1.8)
  (answer-comes view)
  (say "The answer: new widths. The text has the height of before." 1.5)
  (when (report-wrapped view)
    (note view "says" "the height of its text at that width")
    (answer-comes view)
    (say after 2.2)))

(defun lose-link (view to)
  "VIEW is TO wide when it comes back."
  (setf *messages* '())
  (break-link view)
  (resize-view view to)
  (note view "has no link" (format nil "width ~D" to))
  (say "The phone lost its link. Its window changes, and it keeps what it had." 2.4)
  (link-view *endpoint* view)
  (setf *messages* '())
  (loop repeat 3
        do (answer-comes view)
           (when (report-wrapped view)
             (note view "says" "the height of its text at that width")))
  (say "It is back, says its sizes again, and is told everything." 2.6))

(defun drag (view to step)
  "The person drags the edge of VIEW's window; the link is quick now."
  (setf *messages* '())
  (loop with from = (view-width view)
        for width = (if (< from to) (min to (+ (view-width view) step))
                        (max to (- (view-width view) step)))
        do (resize-view view width)
           (run-turn *views*)
           (view-turn view)
           (when (report-wrapped view)
             (run-turn *views*)
             (view-turn view))
           (take 0.05)
        until (= width to)))

(defun scenes ()
  (destructuring-bind (desktop phone) *views*
    (say "One run, two views behind a wire. Neither can solve a layout." 2.5)
    (report-all desktop)
    (report-all phone)
    (setf *messages* (list (list "both" "say" "how large they are")))
    (say "Each says how large it is. Until the answer it shows a stack." 1.8)
    (run-turn *views*)
    (setf *messages* (loop for view in *views*
                           append (loop for text in (view-turn view)
                                        collect (list (view-name view) "is told" text))))
    (mapc #'report-wrapped *views*)
    (mapc #'answer-comes *views*)
    (say "Each gets its own rectangles, by the same constraints and rules." 3)
    (resize-slowly phone 240
                   "The phone gets narrower. Until the answer it keeps what it had, clipped."
                   "The second answer: the text has the height it needs. The desktop did not move.")
    (resize-slowly desktop 500
                   "The desktop crosses a breakpoint of the rules."
                   "The panes stand below each other now. The phone did not move.")
    (lose-link phone 320)
    (setf *messages* '())
    (say "On a quick link the panes follow the edge." 1)
    (drag desktop 700 10)
    (take 0.6)
    (drag desktop 440 10)
    (take 0.6)
    (drag desktop 720 10)
    (drag phone 360 8)
    (say "Two views of one run, each with its own layout." 2.5)))

(defun write-list ()
  "The pictures and their times, for ffmpeg's concat demuxer."
  (with-open-file (out (merge-pathnames "frames.txt" *frames*) :direction :output
                                                               :if-exists :supersede)
    (loop for (file . seconds) in (reverse *shots*)
          do (format out "file '~A'~%duration ~,2F~%" file seconds))
    ;; the demuxer passes over the time of the last picture
    (format out "file '~A'~%" (car (first *shots*)))))

(defun write-film (directory)
  "The pictures of views.mp4 and their list, in DIRECTORY."
  (let* ((*frames* directory)
         (*shots* '())
         (*messages* '())
         (run (headless:make-headless-ui (make-instance 'walk) :name "walk-film"))
         (*endpoint* (layout-endpoint run))
         (*views* (list (connect-view *endpoint* "desktop" 720 400)
                        (connect-view *endpoint* "phone" 360 500))))
    (unwind-protect
         (browser:with-browser (*browser* :timeout 20)
           (browser:cdp-call *browser* "Emulation.setDeviceMetricsOverride"
                             '(:width 1200 :height 720 :device-scale-factor 1 :mobile nil))
           (browser:eval-js *browser* "document.body.style.margin = 0; 0")
           (scenes)
           (write-list))
      (ui:ui-stop run))
    (length *shots*)))
