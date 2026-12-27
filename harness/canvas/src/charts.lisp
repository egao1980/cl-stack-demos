(in-package #:harness-demos-canvas)

;;; canvas-protocol 0.15.0 and 0.16.0: chart kinds, grids with common axes, Mod and key
;;; sequences, a component's missing options. The numbers of the charts are made up (PSEUDO).

(defparameter +frames+ 80 "The frames of charts.mp4: 8 seconds at 10 a second.")

(defun pseudo (n limit)
  "A number below LIMIT that looks random and is the same in every run."
  (mod (ash (* (+ n 11) (+ n 11) 7919) -5) limit))

(defun ramp (value part)
  "VALUE grown to PART (0 to 1) of itself."
  (round (* value part)))

(defparameter +days+ '("Mon" "Tue" "Wed" "Thu" "Fri"))

(defun stacked-chart (part)
  "Tests a day by outcome; what was fixed goes below 0."
  (flet ((outcome (name base spread sign seed)
           (canvas:make-series name
                               (loop for day in +days+
                                     for n from seed
                                     collect (cons day (* sign (ramp (+ base (pseudo n spread)) part)))))))
    (canvas:make-chart :stacked-bar :title "Tests a day"
                                    :series (list (outcome "passed" 40 30 1 0)
                                                  (outcome "skipped" 5 10 1 20)
                                                  (outcome "fixed" 5 15 -1 40))
                                    :y-axis (canvas:make-axis :min -20 :max 100)
                                    :width 480 :height 300)))

(defun run-times (seed count)
  (loop for n below count
        collect (+ 20 (* 6 seed) (pseudo (+ n (* 100 seed)) 25)
                   (if (= 9 (mod n 17)) 45 0))))        ; a slow run now and then

(defun box-chart (part)
  (let ((count (max 2 (ramp 34 part))))
    (canvas:make-chart :box :title "Seconds a run"
                            :series (list (canvas:make-series
                                           "runs"
                                           (loop for lisp in '("SBCL" "CCL" "ABCL")
                                                 for seed from 0
                                                 collect (cons lisp (run-times seed count)))))
                            :y-axis (canvas:make-axis :min 0 :max 120)
                            :width 480 :height 300)))

(defun heat-chart (part)
  "Commits by day and part of the day, a cell after the other."
  (let ((cells (loop for hours in '("morning" "afternoon" "evening" "night")
                     for row from 0
                     append (loop for day in +days+
                                  for column from 0
                                  collect (cons (cons day hours)
                                                (pseudo (+ column (* 7 row)) 30))))))
    (canvas:make-chart :heatmap :title "Commits"
                                :series (list (canvas:make-series
                                               "commits" (subseq cells 0 (max 1 (ramp (length cells) part)))))
                                :color-axis (canvas:make-axis :label "commits" :min 0 :max 30)
                                :width 480 :height 300)))

(defun histogram-chart (part)
  (canvas:make-chart :histogram :title "Seconds, all runs" :bins 12
                                :series (list (canvas:make-series
                                               "runs"
                                               (loop for seed below 3
                                                     append (run-times seed (max 2 (ramp 34 part))))))
                                :x-axis (canvas:make-axis :min 0 :max 120)
                                :y-axis (canvas:make-axis :min 0 :max 40)
                                :width 480 :height 300))

(defun charts-grid (&optional (part 1))
  (canvas:make-chart-grid (list (stacked-chart part) (box-chart part)
                                (heat-chart part) (histogram-chart part))
                          :columns 2 :title "Four charts in a grid"))

(defun before-and-after ()
  "Two line charts whose own y axes would hide that one is ten times the other."
  (flet ((line (title factor)
           (canvas:make-chart :line :title title :width 480 :height 240
                              :y-axis (canvas:make-axis :min 0)
                              :series (list (canvas:make-series
                                             "ms" (loop for x below 12
                                                        collect (cons x (* factor (+ 8 (pseudo x 6))))))))))
    (list (line "Before" 10) (line "After" 1))))

(defun charts-page ()
  (canvas:el :main nil
             (canvas:heading (format nil "Charts of canvas-protocol ~A"
                                     (asdf:component-version (asdf:find-system "canvas-protocol")))
                             :level 1)
             (charts-grid)
             (canvas:make-chart-grid (before-and-after) :columns 2 :share-y t
                                                        :title "The same y axis for both")))

(defun write-page (html path)
  (with-open-file (out path :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string html out))
  path)

(defun write-frames (dir)
  "The pages of charts.mp4, frame-000.html on, for record-charts.sh."
  (setf canvas:*canvas-theme* :engels)
  (dotimes (n +frames+)
    ;; grown after three quarters, still for the rest
    (let ((part (min 1 (/ (1+ n) (* 3/4 +frames+)))))
      (write-page (canvas:freeze (lambda () (canvas:el :main nil (charts-grid part)))
                                 :title "Charts")
                  (merge-pathnames (format nil "frame-~3,'0d.html" n)
                                   (uiop:ensure-directory-pathname dir))))))

(defun demo-charts (dir)
  (banner "10. Charts (canvas-protocol 0.16.0): stacked bars, box plots, heat maps, grids")
  (let ((stack (canvas:make-chart :stacked-bar
                                  :series (list (canvas:make-series "a" '(("x" . 2) ("y" . 4)))
                                                (canvas:make-series "b" '(("x" . 3) ("y" . -1)))))))
    (format t "chart-stacks (category from to), a list a series:~%  ~s~%" (canvas:chart-stacks stack))
    (check :chart-stacks (equal '(("x" 2 5) ("y" 0 -1)) (second (canvas:chart-stacks stack)))))
  (let ((summary (canvas:box-summary '(1 2 3 4 20))))
    (format t "box-summary of 1 2 3 4 20:~%  ~s~%" summary)
    (check :box-summary (equal '(20) (getf summary :outliers))))
  (multiple-value-bind (color low high) (canvas:chart-color-scale (heat-chart 1))
    (format t "chart-color-scale from ~d to ~d: ~{~a~^ ~}~%" low high
            (mapcar color (list low (/ (+ low high) 2) high))))
  (let ((axes (mapcar #'canvas:chart-y-axis
                      (canvas:chart-grid-charts
                       (canvas:make-chart-grid (before-and-after) :share-y t)))))
    (format t "y axes with :share-y t: ~{~s~^ and ~}~%"
            (loop for axis in axes collect (list (canvas:axis-min axis) (canvas:axis-max axis))))
    (check :shared-axis (apply #'= (mapcar #'canvas:axis-max axes))))
  (let ((html (canvas:freeze 'charts-page :title "Charts")))
    (write-page html (merge-pathnames "charts.html" dir))
    (format t "wrote charts.html: ~d chars, ~d charts~%" (length html) (count-of "<svg" html))
    (check :charts-deterministic (string= html (canvas:freeze 'charts-page :title "Charts")))
    (check :charts-csp (null (canvas:csp-violations (charts-page)))))
  ;; the same charts for a backend that draws
  (multiple-value-bind (draw-list width height) (canvas:chart-grid-draw-list (charts-grid))
    (format t "chart-grid-draw-list: ~d operations, ~d by ~d~%" (length draw-list) width (round height)))
  (format t "~%refused:~%")
  (flet ((refusal (label thunk field)
           (handler-case (funcall thunk)
             (canvas:invalid-chart (c)
               (format t "  ~a~%    ~a~%" label c)
               (check :chart-refusals (eq field (canvas:invalid-chart-field c))))
             (:no-error (value)
               (declare (ignore value))
               (check :chart-refusals nil)))))
    (refusal "a common x axis for categories"
             (lambda () (canvas:make-chart-grid (list (stacked-chart 1) (box-chart 1)) :share-x t))
             :share-x)
    (refusal "a stack on a log scale"
             (lambda ()
               (canvas:make-chart :stacked-bar :series (list (canvas:make-series "a" '(("x" . 1))))
                                  :y-axis (canvas:make-axis :scale :log)))
             :y-axis))
  ;; no chart backend: a restart puts the data there instead
  (let ((html (let ((canvas:*chart-backend* nil))
                (handler-bind ((canvas:chart-backend-missing
                                 (lambda (c)
                                   (format t "  a grid with no chart backend~%    ~a~%" c)
                                   (canvas:use-placeholder c))))
                  (canvas:to-html (canvas:make-chart-grid (list (stacked-chart 1))))))))
    (format t "    (use-placeholder c) → ~a~%" (clip html 260))
    (check :placeholder (zerop (count-of "<svg" html)))))

(defun demo-chords ()
  (banner "11. Chords (canvas-protocol 0.15.0): Mod, sequences, a chord from an event")
  (format t "Mod+k: ~a on Apple platforms, ~a elsewhere~%"
          (canvas:resolve-key-chord "Mod+k" :apple) (canvas:resolve-key-chord "Mod+k" :other))
  (check :mod (string= "Ctrl+k" (canvas:resolve-key-chord "Mod+k" :other)))
  (format t "key-sequence \"mod+k ctrl+s\": ~s~%" (canvas:key-sequence "mod+k ctrl+s"))
  (format t "key-event-chord \"K\" :ctrl t :shift t: ~s~%"
          (canvas:key-event-chord "K" :ctrl t :shift t))
  (let ((image (make-instance 'canvas:image)))
    (format t "component-missing-options of an image with no :alt: ~s~%"
            (canvas:component-missing-options image))
    (check :missing-options (equal '(:alt) (canvas:component-missing-options image)))))
