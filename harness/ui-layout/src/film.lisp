;;;; rules.mp4: the mail program of section 10 while its window changes. Each
;;;; picture is an SVG of the rectangles ui-layout answers, taken by a headless
;;;; browser. See record-rules.sh.

(defpackage #:harness-demos-ui-layout/film
  (:use #:cl #:ui-layout #:harness-demos-ui-layout)
  (:local-nicknames (#:ui #:ui-protocol)
                    (#:headless #:ui-protocol/headless)
                    (#:canvas #:canvas-protocol)
                    (#:json #:json-protocol)
                    (#:browser #:stack-browser))
  (:export #:write-film))

(in-package #:harness-demos-ui-layout/film)

(defconstant +height+ 470 "The height of the program's window.")
(defconstant +frame+ 8/100 "Seconds a picture is shown while the window moves.")

(defvar *run*)
(defvar *browser*)
(defvar *frames* nil "The directory of the pictures.")
(defvar *shots* '() "(file . seconds) of each picture, the last first.")
(defvar *width* 1100)
(defvar *session* nil)

(defvar *rectangles* '() "Where the panes are. They stay there while no layout holds.")
(defvar *caption* "")

;;; Drawing ----------------------------------------------------------------------

(defun label (x y string &rest attributes &key (size 15) (fill "#1f2937") (weight 400) family)
  (declare (ignore attributes))
  (canvas:el :text (list :x x :y y :font-size size :fill fill :font-weight weight
                         :font-family (or family "Segoe UI, sans-serif"))
             string))

(defun rect (x y width height fill &optional (stroke "none") (radius 6))
  (canvas:el :rect (list :x x :y y :width width :height height :rx radius
                         :fill fill :stroke stroke)))

(defparameter *folders* '(("Inbox" "#2563eb") ("Sent" "#059669") ("Drafts" "#d97706") ("Archive" "#7c3aed")))
(defparameter *mails* '(("Ada" "Rent") ("Grace" "Minutes of Monday") ("Alan" "A question")
                        ("Barbara" "Lunch on Friday?") ("Edsger" "Your draft") ("John" "Re: Your draft")))
(defparameter *letter* '("Hello," "" "the rent for January is due on the 3rd."
                         "The account is the same as last year." "" "Ada"))

(defun folders-pane (width height)
  (loop for (name colour) in *folders*
        for i from 0
        for along = (if (> width height) (+ 16 (floor (* i width) 4)) 16)
        for down = (if (> width height) 12 (+ 16 (* i 40)))
        collect (rect along down 24 24 colour)
        when (if (> width height) (> width 440) (> width 100))
          collect (label (+ along 34) (+ down 18) name)))

(defun list-pane (width open)
  (loop for (who what) in *mails*
        for i from 0
        for y = (* i 62)
        when (equal what open)
          collect (rect 0 y width 61 "#dbeafe" "none" 0)
        collect (label 16 (+ y 25) who :weight 600)
        collect (label 16 (+ y 46) what :size 14 :fill "#6b7280")
        collect (rect 0 (+ y 61) width 1 "#e5e7eb" "none" 0)))

(defun letter-pane (open)
  (if open
      (cons (label 24 44 open :size 22 :weight 600)
            (loop for line in *letter*
                  for i from 0
                  collect (label 24 (+ 84 (* i 24)) line)))
      (list (label 24 44 "No letter is open" :fill "#9ca3af"))))

(defun pane (key x y width height)
  (let ((open (getf (ui:ui-model *run*) :open)))
    (apply #'canvas:el :svg (list :x x :y y :width width :height height)
           (rect 0 0 width height "#ffffff" "none" 0)
           (cond ((equal key "folders") (folders-pane width height))
                 ((equal key "list") (list-pane width open))
                 (t (letter-pane open))))))

(defun picture-of (status report)
  "The window, the caption, the width, and what the rules say."
  (let ((failed (eq status :infeasible))
        (layout (layout-session-layout *session*)))
    (canvas:el :svg (list :width 1200 :height 720 :view-box "0 0 1200 720")
               (rect 0 0 1200 720 "#eef1f5" "none" 0)
               (label 40 40 *caption* :size 21 :weight 600)
               (apply #'canvas:el :svg (list :x 40 :y 62 :width *width* :height +height+)
                      (rect 0 0 *width* +height+ "#cbd5e1" "none" 0)
                      (loop for (key . rectangle)
                              in *rectangles*
                            unless (zerop (third rectangle))
                              collect (apply #'pane key rectangle)))
               (canvas:el :rect (list :x 40 :y 62 :width *width* :height +height+ :fill "none"
                                      :stroke (if failed "#dc2626" "#64748b")
                                      :stroke-width (if failed 4 2)))
               (label 40 562 (format nil "~D wide" *width*) :size 17 :weight 600)
               (lines (if failed
                          (remove-if-not (lambda (line) (search "pin" line))
                                         (text-lines (layout-report-text report)))
                          (applying-rules layout))
                      (if failed "#b91c1c" "#334155")))))

(defun text-lines (text)
  (with-input-from-string (in text)
    (loop for line = (read-line in nil)
          while line
          collect line)))

(defun lines (strings fill)
  (apply #'canvas:el :g nil
         (loop for string in strings
               for y from 590 by 22
               collect (label 40 y (string-trim " " string) :size 15 :fill fill
                                                            :family "Consolas, monospace"))))

(defun applying-rules (layout)
  "The rules that put the constraints of LAYOUT there, each once."
  (remove-duplicates
   (loop for (nil id) in (layout-ruled-constraints layout)
         collect (find-if (lambda (line) (search "rule: " line))
                          (text-lines (layout-why-text layout id))))
   :test #'equal :from-end t))

;;; Taking the pictures ----------------------------------------------------------

(defun take (seconds)
  "Lay the program out at *WIDTH* and take a picture, shown for SECONDS."
  (setf *session* (show-panes *run* *width* +height+ *session*))
  (let ((status (handler-bind ((layout-infeasible #'continue))
                  (nth-value 1 (update-layout *session*))))
        (file (format nil "~4,'0D.png" (length *shots*))))
    (unless (eq status :infeasible)
      (setf *rectangles* (pixel-rectangles (layout-session-rectangles *session*))))
    (browser:eval-js *browser*
                     (format nil "document.body.innerHTML = ~A; 0"
                             (json:encode
                              (canvas:to-html
                               (picture-of status (layout-session-report *session*))))))
    (with-open-file (out (merge-pathnames file *frames*) :direction :output :if-exists :supersede
                                                         :element-type '(unsigned-byte 8))
      (write-sequence (browser:screenshot *browser*) out))
    (push (cons file seconds) *shots*)))

(defun widen (to &optional (step 12))
  "Move the window's edge to TO."
  (loop until (= *width* to)
        do (setf *width* (if (< *width* to)
                             (min to (+ *width* step))
                             (max to (- *width* step))))
           (take +frame+)))

(defun say (caption seconds)
  (setf *caption* caption)
  (take seconds))

(defun scenes ()
  (say "One program, one list of rules" 2)
  (widen 860)
  (say "Below 900 the folders are icons" 1.5)
  (widen 480)
  (say "Below 560 there is room for one pane: the list" 1.5)
  (ui:ui-send '(:open "Rent") *run*)
  (say "A letter is opened: the program states the fact, the rules do the rest" 2)
  (widen 566)
  (setf *caption* "The edge trembles at 560: medium is entered at 584, so nothing jumps")
  (dolist (width '(556 564 558 566 555 563 557 565 556 564 558 566))
    (setf *width* width)
    (take 15/100))
  (widen 640)
  (say "From 584 on the panes stand side by side again" 1.5)
  (ui:ui-send '(:pins (("folders" 220))) *run*)
  (say "Folders pinned at 220: no room. The report names the rule and the fact" 3)
  (setf *caption* "With more room the pin holds")
  (widen 1100)
  (take 1)
  (ui:ui-send '(:pins ()) *run*)
  (ui:ui-send '(:open nil) *run*)
  (say "An agent reads the rules ..." 1.5)
  (agent-change-constraints '("mail" "panes") (agent-rules (shown-constraints *run*)) :run *run*)
  (say "... and adds one: a broad list while no letter is open" 2.5)
  (ui:ui-send '(:open "Rent") *run*)
  (say "A letter is opened, and the agent's rule does not apply" 2.5))

(defun write-list ()
  "The pictures and their times, for ffmpeg's concat demuxer."
  (with-open-file (out (merge-pathnames "frames.txt" *frames*) :direction :output
                                                               :if-exists :supersede)
    (loop for (file . seconds) in (reverse *shots*)
          do (format out "file '~A'~%duration ~,2F~%" file seconds))
    ;; the demuxer passes over the time of the last picture
    (format out "file '~A'~%" (car (first *shots*)))))

(defun write-film (directory)
  "The pictures of rules.mp4 and their list, in DIRECTORY."
  (let ((*frames* directory)
        (*shots* '())
        (*width* 1100)
        (*session* nil)
        (*rectangles* '())
        (*run* (headless:make-headless-ui (make-instance 'open-mail)
                                          :agent-access :act :name "mail-film")))
    (unwind-protect
         (browser:with-browser (*browser* :timeout 20)
           (browser:cdp-call *browser* "Emulation.setDeviceMetricsOverride"
                             '(:width 1200 :height 720 :device-scale-factor 1 :mobile nil))
           (browser:eval-js *browser* "document.body.style.margin = 0; 0")
           (scenes)
           (write-list))
      (ui:ui-stop *run*))
    (length *shots*)))
