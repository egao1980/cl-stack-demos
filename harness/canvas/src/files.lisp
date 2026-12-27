(defpackage #:harness-demos-canvas-files
  (:use #:cl)
  (:export #:write-files))

(in-package #:harness-demos-canvas-files)

;;; canvas-backend-svg 0.5.0: charts as SVG files that need no page (canvas-backend-svg#6).
;;; The numbers are made up and the same in every run.

(defun weekly ()
  "Closed and opened issues a week, as a report has them; closed ones go down."
  (canvas:make-chart
   :stacked-bar :title "Issues by week" :width 640 :height 300
   :description "Issues opened (up) and closed (down) in six weeks. More were closed than opened from W49 on."
   :y-axis (canvas:make-axis :label "issues")
   :series (list (canvas:make-series "features" '(("W46" . 14) ("W47" . 22) ("W48" . 19) ("W49" . 12) ("W50" . 9) ("W51" . 7)))
                 (canvas:make-series "bugs" '(("W46" . 9) ("W47" . 13) ("W48" . 11) ("W49" . 8) ("W50" . 6) ("W51" . 5)))
                 (canvas:make-series "closed" '(("W46" . -11) ("W47" . -20) ("W48" . -27) ("W49" . -31) ("W50" . -25) ("W51" . -18))))))

(defun trend ()
  "Open issues by day on a time axis."
  (flet ((day (n) (+ (encode-universal-time 0 0 0 1 12 2026 0) (* n 86400))))
    (canvas:make-chart
     :line :title "Open issues in every repository of the stack, first half of December" :width 480 :height 260
     :x-axis (canvas:make-axis :scale :time)
     :series (list (canvas:make-series
                    "open" (loop for n from 0 to 14
                                 collect (cons (day n) (+ 120 (* 9 n) (- (* n n)) (mod (* n 7) 5)))))
                   (canvas:make-series
                    "goal" (list (cons (day 0) 100) (cons (day 14) 60))
                    :markers nil :color "#7c5cff")))))

(defun hours ()
  "A heat map: its colours are its data, the same in both schemes."
  (canvas:make-chart
   :heatmap :title "Commits by hour" :width 480 :height 240
   :series (list (canvas:make-series
                  "commits"
                  (loop for day in '("Mon" "Tue" "Wed" "Thu" "Fri") for y from 1
                        append (loop for part in '("night" "morning" "noon" "evening") for x from 1
                                     collect (cons (cons part day) (mod (* x y 7) 23))))))))

(defun hostile ()
  "Labels that would break a file written by hand."
  (canvas:make-chart
   :bar :title "<script>alert(\"title\")</script>" :width 640 :height 260
   :x-axis (canvas:make-axis :label "</text></svg>")
   :series (list (canvas:make-series
                  "]]>" (list (cons "R&D" 3) (cons "<b>bold</b>" 5) (cons "--&gt;" 2)
                              (cons (format nil "bell ~C" (code-char 7)) 4)
                              (cons (map 'string #'code-char '(#x416 #x443 #x43A #x20 #x7532)) 6))))))

;;; canvas-protocol 0.19.0, canvas-backend-svg 0.6.0: horizontal bars, values at the ends of the
;;; bars, lines at the values (canvas-protocol#80). The numbers are made up.

(defun downloads ()
  "One series, the longest name cut; the chart is as high as its rows need."
  (canvas:make-chart
   :bar :orientation :horizontal :title "Downloads by package" :width 640 :value-labels t
   :series (list (canvas:make-series
                  "downloads" '(("json-protocol" . 1840) ("http-backend-async" . 1312)
                                ("canvas-backend-svg" . 655)
                                ("a-package-whose-name-is-much-longer-than-anyone-would-like-it" . 208)
                                ("docs" . 12))))))

(defun change ()
  "Groups of two bars, up and down."
  (canvas:make-chart
   :bar :orientation :horizontal :title "Change against November" :width 640
   :value-labels t :value-lines t :x-axis (canvas:make-axis :label "downloads" :format "~@D")
   :series (list (canvas:make-series "Linux" '(("json-protocol" . 220) ("http-backend-async" . -45) ("canvas-backend-svg" . 310)))
                 (canvas:make-series "Windows" '(("json-protocol" . 64) ("http-backend-async" . 18) ("canvas-backend-svg" . -9))))))

(defun backlog ()
  "Stacks with their totals, as a progress report has them."
  (canvas:make-chart
   :stacked-bar :orientation :horizontal :title "Open items by kind and priority" :width 640
   :value-labels t :value-lines t
   :series (loop for (name color . counts) in '(("P1" "#0b3c7a" 2 34 0 1) ("P2" "#257de0" 79 103 37 1)
                                                ("P3" "#7fb3ee" 62 1 11 7))
                 collect (canvas:make-series name (mapcar #'cons '("feature" "bug" "parity" "docs") counts)
                                             :color color))))

(defun hostile-rows ()
  "Names at the left that would break out of a file written by hand, one of them cut."
  (canvas:make-chart
   :bar :orientation :horizontal :title "</title><script>alert(1)</script>" :width 640 :value-labels t
   :x-axis (canvas:make-axis :format "~D <b>")
   :series (list (canvas:make-series
                  "s" '(("<script>alert(\"name\")</script>" . 3) ("\"><img src=x onerror=alert(1)><script>alert(2)</script>" . 5)
                        ("R&D ]]>" . 2))))))

(defclass old-backend (canvas:chart-backend) ()
  (:documentation "A chart backend from before 0.19.0: it says nothing of horizontal bars."))

(defmethod canvas:render-chart ((backend old-backend) chart &key)
  (canvas:el :figure nil (canvas:chart-title chart)))

(defun report-bars ()
  "What another backend gets of horizontal bars, and what one that cannot draw them says."
  (format t "~%backlog.svg for a backend that draws pixels (chart-draw-list):~%")
  (let ((parts (canvas:chart-draw-parts (backlog))))
    (format t "  size ~{~D x ~D~}, ~D operations, totals ~{~A~^ ~}~%" (getf parts :size)
            (length (canvas:chart-draw-list (backlog)))
            (mapcar #'fourth (canvas:chart-bar-labels (backlog)))))
  (handler-case (canvas:render-chart (make-instance 'old-backend) (backlog))
    (canvas:invalid-chart (condition) (format t "  a chart backend that cannot: ~A~%" condition))))

(defun paper ()
  "A theme of one's own."
  (canvas:derive-theme
   canvas:*default-theme*
   :tokens (list (canvas:make-theme-token :bg :color (canvas:parse-theme-color "#fbf3e0")
                                          (canvas:parse-theme-color "#241d12"))
                 (canvas:make-theme-token :fg :color (canvas:parse-theme-color "#3b2f1c")
                                          (canvas:parse-theme-color "#f0e4cc"))
                 (canvas:make-theme-token :font :font-family '("Georgia" "serif")))))

(defun write-svg (dir name text)
  (with-open-file (out (merge-pathnames name dir) :direction :output :if-exists :supersede
                                                  :external-format :utf-8)
    (write-string text out)))

(defun elements (node)
  "NODE and the elements below it."
  (cons node (loop for child in (xml-protocol:xml-element-children node)
                   when (xml-protocol:xml-element-p child) append (elements child))))

(defun report (dir name again)
  "Read the file NAME back and print what is in it; AGAIN is the text of a second call."
  (let* ((text (uiop:read-file-string (merge-pathnames name dir) :external-format :utf-8))
         (root (xml-protocol:document-root-element (xml-protocol:decode text)))
         (all (elements root)))
    (flet ((named (name) (remove name all :key #'xml-protocol:xml-element-local-name :test-not #'string=)))
      (format t "~&~22A ~4A x ~4A ~3D elements, ~D style, ~D script, ~D link~:P; same again: ~A~%" name
              (xml-protocol:xml-attr root "width") (xml-protocol:xml-attr root "height")
              (length all) (length (named "style")) (length (named "script"))
              (count-if (lambda (e) (xml-protocol:xml-attr e "href")) all)
              (string= text again))
      (format t "  title: ~A~%  desc:  ~A~%"
              (xml-protocol:xml-element-text (first (named "title")))
              (xml-protocol:xml-element-text (first (named "desc")))))))

(defun write-files (&optional (dir (asdf:system-relative-pathname "harness-demos-canvas" "svg/")))
  "Write the SVG files into DIR and say what is in them."
  (ensure-directories-exist dir)
  (format t "Charts as SVG files (canvas-protocol ~A, canvas-backend-svg ~A)~2%"
          (asdf:component-version (asdf:find-system "canvas-protocol"))
          (asdf:component-version (asdf:find-system "canvas-backend-svg")))
  (loop for (name make . keys) in `(("weekly.svg" weekly)
                                    ("weekly-light.svg" weekly :scheme :light)
                                    ("weekly-dark.svg" weekly :scheme :dark)
                                    ("weekly-paper.svg" weekly :theme ,(paper))
                                    ("trend.svg" trend)
                                    ("hours.svg" hours)
                                    ("hostile.svg" hostile)
                                    ("downloads.svg" downloads)
                                    ("change.svg" change)
                                    ("backlog.svg" backlog)
                                    ("hostile-rows.svg" hostile-rows))
        do (flet ((text () (apply #'canvas-backend-svg:chart-document (funcall make) keys)))
             (write-svg dir name (text))
             (report dir name (text))))
  (report-bars)
  (format t "~%What weekly.svg changes for a reader who prefers a dark scheme:~%  ~A~%"
          (let ((root (xml-protocol:document-root-element
                       (xml-protocol:decode (canvas-backend-svg:chart-document (weekly))))))
            (xml-protocol:xml-element-text
             (find "style" (elements root) :key #'xml-protocol:xml-element-local-name :test #'string=))))
  (format t "~%refused:~%")
  (handler-case (canvas-backend-svg:chart-document
                 (canvas:make-chart :line :series (list (canvas:make-series "s" '((0 . 1)) :color "url(x)"))))
    (canvas:invalid-chart (condition) (format t "  a colour that is none~%    ~A~%" condition)))
  (handler-case (canvas-backend-svg:chart-document (weekly) :scheme :sepia)
    (type-error (condition) (format t "  a scheme that is none~%    ~S is not a ~S~%"
                                    (type-error-datum condition) (type-error-expected-type condition))))
  (handler-case (canvas:make-chart :line :orientation :horizontal
                                   :series (list (canvas:make-series "s" '((0 . 1)))))
    (canvas:invalid-chart (condition) (format t "  a line that lies~%    ~A~%" condition)))
  ;; the colour of a series from the theme, with the token's name misspelt
  (let ((colour (handler-bind ((canvas:canvas-unknown-token
                                 (lambda (condition)
                                   (format t "  a misspelt token~%    ~A~%" condition)
                                   (use-value (canvas:theme-value canvas:*default-theme* :accent) condition))))
                  (canvas:theme-color-hex (canvas:theme-value canvas:*default-theme* :acent)))))
    (format t "    (use-value accent) -> ~A, in the file: ~A~%" colour
            (and (search (format nil "color=\"~A\"" colour)
                         (canvas-backend-svg:chart-document
                          (canvas:make-chart :line :series (list (canvas:make-series "s" '((0 . 1) (1 . 2))
                                                                                     :color colour)))))
                 t)))
  (values))
