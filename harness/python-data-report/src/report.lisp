;;;; Charts (canvas-backend-svg) and the A4 report: an html-protocol document
;;;; printed by headless Chrome (browser-protocol print-pdf), then checked and
;;;; rendered back with doc-extract-backend-pdf.

(in-package #:harness-demos-python-data-report)

(defun el (tag attrs &rest children)
  (apply #'canvas:el tag attrs children))

(defun pts (xs ys)
  "Line / scatter points from two lists of reals."
  (map 'list (lambda (x y) (cons (float x 1d0) (float y 1d0))) xs ys))

(defun line-points (pairs)
  "Line / scatter points from (x y) lists or #(x y) vectors."
  (map 'list (lambda (p) (cons (float (elt p 0) 1d0) (float (elt p 1) 1d0))) pairs))

(defun chart (kind title description series &key x-label y-label (y-scale :linear) x-min x-max y-min y-max
                                                 (width 640) (height 300))
  (canvas:make-chart kind :title title :description description :series series
                          :width width :height height
                          :x-axis (canvas:make-axis :label x-label :min x-min :max x-max)
                          :y-axis (canvas:make-axis :label y-label :scale y-scale :min y-min :max y-max)))

;;; The charts, from the section results

(defun taxi-charts ()
  (append
   (when (result :hourly)
     (destructuring-bind (hourly day slope intercept periods) (result :hourly)
       (declare (ignore slope intercept))
       (list (chart :line "Taxi trips per hour, January 2024"
                    (format nil "Hourly pickups from DuckDB GROUP BY; FFT periods ~{~,1f~^, ~} h" periods)
                    (list (canvas:make-series "trips per hour"
                                              (pts (loop for i below (length hourly) collect (/ i 24d0)) hourly)
                                              :markers nil)
                          (canvas:make-series "24 h moving average"
                                              (pts (loop for i below (length day) collect (/ (+ i 12) 24d0)) day)
                                              :markers nil))
                    :x-label "day of January" :y-label "trips" :x-min 0 :x-max 31))))
   (when (result :distance-density)
     (destructuring-bind (mids density grid kde) (result :distance-density)
       (let ((half (/ (- (second mids) (first mids)) 2)))
         (list (chart :line "Trip distance: histogram and KDE"
                      "numpy histogram (density, 0.5 mi bins) and scipy gaussian_kde"
                      ;; :step goes step-after: each bin's left edge, then the last bin's right edge.
                      (list (canvas:make-series "histogram (density)"
                                                (append (pts (mapcar (lambda (m) (- m half)) mids) density)
                                                        (pts (last (mapcar (lambda (m) (+ m half)) mids)) (last density)))
                                                :mark :step :markers nil)
                            (canvas:make-series "gaussian KDE" (pts grid kde) :mark :line :markers nil))
                      :x-label "miles" :y-label "density" :x-min 0 :x-max 20)))))
   (when (result :taxi-stats)
     (let* ((s (result :taxi-stats))
            (sample (line-points (result :fare-sample)))
            (top 30d0))
       (list (chart :scatter "Fare against distance"
                    (format nil "Every 1,500th trip and the scipy linregress fit over all ~:d trips" (funcall s "n"))
                    (list (canvas:make-series "trips (every 1,500th)"
                                              (remove-if (lambda (p) (or (> (car p) top) (> (cdr p) 150))) sample))
                          (canvas:make-series (format nil "fit: $~,2f + $~,2f/mi" (funcall s "intercept") (funcall s "slope"))
                                              (loop for x in (list 0d0 top)
                                                    collect (cons x (+ (funcall s "intercept") (* x (funcall s "slope")))))
                                              :mark :line :markers nil))
                    :x-label "miles" :y-label "fare ($)" :x-min 0 :x-max top :y-min 0 :y-max 150))))))

(defun penguin-charts ()
  (when (result :penguins)
    (destructuring-bind (s means) (result :penguins)
      (declare (ignore s))
      (list (chart :bar "Penguin body mass by species"
                   "Mean body mass per species (DuckDB GROUP BY, = numpy group means)"
                   (list (canvas:make-series "mean body mass (g)"
                                             (mapcar (lambda (row) (cons (svref row 0) (float (svref row 2) 1d0)))
                                                     means)))
                   :y-label "grams" :y-min 0 :width 310 :height 240)
            (chart :scatter "Flipper length and body mass"
                   "One series per species, from the penguins table"
                   (loop for row in means
                         for species = (svref row 0)
                         collect (canvas:make-series
                                  species
                                  (line-points
                                   (sql-rows *conn* (format nil "SELECT flipper_length_mm::DOUBLE, body_mass_g::DOUBLE
                                                                FROM penguins WHERE species = '~a'
                                                                AND body_mass_g IS NOT NULL" species)))))
                   :x-label "flipper (mm)" :y-label "body mass (g)" :width 310 :height 240)))))

(defun ecg-charts ()
  (when (result :ecg-analysis)
    (let ((s (result :ecg-analysis))
          (trace (result :ecg-trace)))
      (list (chart :line "ECG, seconds 10 to 16"
                   "MIT-BIH record 208 at 360 Hz: raw, and Butterworth 0.5-40 Hz band-passed (filtfilt)"
                   (list (canvas:make-series "raw (mV)" (pts (mapcar #'first trace) (mapcar #'second trace)) :markers nil)
                         (canvas:make-series "filtered (mV)" (pts (mapcar #'first trace) (mapcar #'third trace)) :markers nil))
                   :x-label "seconds" :y-label "mV")
            (chart :line "Beat-to-beat heart rate"
                   (format nil "60 / RR interval from scipy find_peaks, ~d beats" (funcall s "peaks"))
                   (list (canvas:make-series "bpm" (pts (funcall s "peak_times") (funcall s "hr")) :markers nil))
                   :x-label "seconds" :y-label "bpm" :y-min 0 :width 310 :height 240)
            (chart :line "Power spectrum (Welch)"
                   "scipy.signal.welch of the filtered signal, 4,096-sample segments"
                   (list (canvas:make-series "PSD (mV²/Hz)"
                                             (remove-if-not (lambda (p) (plusp (cdr p)))
                                                            (pts (funcall s "welch_f") (funcall s "welch_p")))
                                             :markers nil))
                   :x-label "Hz" :y-label "mV²/Hz" :y-scale :log :width 310 :height 240)))))

(defun build-charts ()
  "Every chart as (title . svg-node)."
  (mapcar (lambda (c) (list (canvas:chart-title c) (canvas:chart-width c) (canvas:chart-node c)))
          (append (penguin-charts) (taxi-charts) (ecg-charts))))

;;; The report document

(defparameter *report-css* "
@page { size: A4; margin: 14mm 14mm 16mm 14mm; }
body { font: 9.5pt/1.35 Helvetica, Arial, sans-serif; color: #1d2433; margin: 0; }
h1 { font-size: 18pt; margin: 0 0 2mm; color: #12355b; }
h2 { font-size: 12pt; margin: 5mm 0 2mm; color: #12355b; border-bottom: 0.4mm solid #c9d3e0; break-after: avoid; }
p.meta { color: #5a6475; margin: 0 0 3mm; font-size: 8.5pt; }
table { border-collapse: collapse; width: 100%; margin: 2mm 0; font-size: 8.5pt; }
th, td { border-bottom: 0.2mm solid #dde3ea; padding: 0.55mm 1.5mm; text-align: left; }
td.n { text-align: right; font-variant-numeric: tabular-nums; }
th { background: #eef2f7; }
figure { margin: 0 0 3mm; break-inside: avoid; }
.row { display: flex; gap: 4mm; break-inside: avoid; }
.row figure { flex: 1 1 0; }
figure svg { width: 100%; height: auto; }
.findings { background: #f4f7fb; padding: 2mm 3mm; border-left: 1mm solid #12355b; }
")

(defun fmt (control &rest args) (apply #'format nil control args))

(defun summary-rows ()
  "(label value source) rows of the summary table."
  (let ((rows '()))
    (flet ((row (&rest cells) (push cells rows)))
      (when (result :taxi-stats)
        (let ((s (result :taxi-stats)))
          (row "Taxi trips analysed" (fmt "~:d" (funcall s "n")) "DuckDB, read_parquet")
          (row "Mean fare" (fmt "$~,2f" (funcall s "mean")) "scipy describe = SQL avg")
          (row "Fare per mile (slope)" (fmt "$~,3f" (funcall s "slope")) "linregress = regr_slope")
          (row "Base fare (intercept)" (fmt "$~,2f" (funcall s "intercept")) "linregress = regr_intercept")
          (row "Pearson r / Spearman rho" (fmt "~,4f / ~,4f" (funcall s "pearson") (funcall s "spearman")) "scipy.stats")
          (row "Fares with |z| > 4" (fmt "~:d" (funcall s "outliers")) "zscore = SQL count")))
      (when (result :hourly)
        (row "Strongest periods of hourly trips" (fmt "~{~,1f~^, ~} h" (fifth (result :hourly))) "numpy FFT"))
      (when (result :penguins)
        (let ((s (first (result :penguins))))
          (row "Penguins: ANOVA F (body mass ~ species)" (fmt "~,1f (p = ~,1e)" (funcall s "f") (funcall s "f_p")) "scipy f_oneway")
          (row "Penguins: Kruskal-Wallis H" (fmt "~,1f (p = ~,1e)" (funcall s "h") (funcall s "h_p")) "scipy kruskal")
          (row "Penguins: flipper vs mass r" (fmt "~,3f" (funcall s "r")) "pearsonr = SQL corr")))
      (when (result :ecg-analysis)
        (let ((s (result :ecg-analysis)))
          (row "ECG beats (5 min)" (fmt "~d (~,1f a minute)" (funcall s "peaks") (funcall s "bpm")) "find_peaks")
          (row "ECG beat-to-beat rate, median" (fmt "~/harness-demos-python-data-report::r0/ bpm" (funcall s "hr_median")) "RR intervals")))
      (row "Checks so far" (fmt "~d, ~d mismatched" *checks* *mismatches*) "this run"))
    (nreverse rows)))

(defun findings-text ()
  "A paragraph written from the numbers."
  (with-output-to-string (o)
    (when (result :taxi-stats)
      (let ((s (result :taxi-stats)))
        (format o "Across ~:d yellow-cab trips in January 2024 the fare follows distance closely (r = ~,3f): ~
each mile adds about $~,2f to a base of $~,2f. Fares are right-skewed (skewness ~,1f), and ~:d trips ~
(~,2f%) sit more than four standard deviations above the mean. "
                (funcall s "n") (funcall s "r") (funcall s "slope") (funcall s "intercept")
                (funcall s "skewness") (funcall s "outliers")
                (* 100 (/ (funcall s "outliers") (funcall s "n"))))))
    (when (result :hourly)
      (destructuring-bind (hourly day slope intercept periods) (result :hourly)
        (declare (ignore day intercept))
        (format o "Demand repeats every ~/harness-demos-python-data-report::r0/ hours, with its ~/harness-demos-python-data-report::r0/-hour harmonic next; the busiest hour had ~:d pickups ~
and the hourly trend moves by ~,2f trips per hour over the month. "
                (first periods) (second periods) (reduce #'max hourly) slope)))
    (when (result :penguins)
      (let ((s (first (result :penguins))))
        (format o "Gentoo penguins weigh about ~:d g more than Adelie and Chinstrap (ANOVA F = ~/harness-demos-python-data-report::r0/, Kruskal-Wallis H = ~/harness-demos-python-data-report::r0/), ~
and flipper length explains ~/harness-demos-python-data-report::r0/% of body-mass variance. "
                (round (- (third (funcall s "means")) (first (funcall s "means"))))
                (funcall s "f") (funcall s "h") (* 100 (expt (funcall s "r") 2)))))
    (when (result :ecg-analysis)
      (let ((s (result :ecg-analysis)))
        (format o "The ECG shows ~d beats in five minutes (~/harness-demos-python-data-report::r0/ a minute); beat-to-beat rates range from ~/harness-demos-python-data-report::r0/ to ~/harness-demos-python-data-report::r0/ bpm, ~
as expected for a record with frequent premature beats."
                (funcall s "peaks") (funcall s "bpm") (funcall s "hr_min") (funcall s "hr_max"))))))

(defun report-document (charts)
  (destructuring-bind (python numpy scipy) (package-versions)
    (html:make-html-document
     :children
     (list (el :html '(:lang "en")
               (el :head nil
                   (el :meta '(:charset "utf-8"))
                   (el :title nil "Data report: DuckDB, Arrow, numpy and scipy from Common Lisp")
                   (html:make-html-element "style" :children (list (make-instance 'html:html-text :data (concatenate 'string *report-css* (canvas:chart-css))))))
               (el :body nil
                   (el :h1 nil "Data report: DuckDB → Arrow → numpy/scipy → Lisp")
                   (el :p '(:class "meta")
                       (fmt "Made by harness-demos-python-data-report on ~a. SBCL ~a; Python ~a, numpy ~a, scipy ~a; DuckDB ~a; python-backend-cffi ~a, cl-stack-duckdb ~a, canvas-backend-svg ~a."
                            (multiple-value-bind (s m h d mo y) (decode-universal-time (get-universal-time) 0)
                              (declare (ignore s m h))
                              (fmt "~d-~2,'0d-~2,'0d" y mo d))
                            (lisp-implementation-version) python numpy scipy (ddb:library-version)
                            (version-of "python-backend-cffi") (version-of "cl-stack-duckdb")
                            (version-of "canvas-backend-svg")))
                   (el :p '(:class "meta")
                       "Data: NYC TLC yellow taxi trip records, January 2024 (NYC Taxi & Limousine Commission, open data); "
                       "Palmer Penguins (Horst, Hill and Gorman, CC0); "
                       "ECG: MIT-BIH Arrhythmia Database record 208 via scipy.datasets (PhysioNet, ODC-By 1.0).")
                   (el :h2 nil "Summary")
                   (el :table nil
                       (el :tr nil (el :th nil "Measure") (el :th nil "Value") (el :th nil "Computed by"))
                       (mapcar (lambda (r) (el :tr nil (el :td nil (first r)) (el :td '(:class "n") (second r))
                                               (el :td nil (third r))))
                               (summary-rows)))
                   (el :h2 nil "Findings")
                   (el :p '(:class "findings") (findings-text))
                   (el :h2 nil "Charts")
                   (chart-rows charts)))))))

;;; Printing

(defun write-octets (octets path)
  (with-open-file (o path :direction :output :element-type '(unsigned-byte 8) :if-exists :supersede)
    (write-sequence octets o))
  path)

(defun print-report (html-path)
  "The PDF octets of HTML-PATH printed by headless Chrome, or NIL and the reason."
  (unless (b:find-browser-executable)
    (return-from print-report (values nil "no Chrome, Chromium or Edge found (set CHROME_PATH)")))
  (let ((browser (handler-case (b:launch-browser)
                   (error (c)
                     (return-from print-report
                       (values nil (format nil "headless Chrome did not start: ~a" c)))))))
    (unwind-protect
         (progn
           (b:navigate browser (concatenate 'string "file://" (namestring html-path)))
           (b:print-pdf browser :prefer-css-page-size t :print-background t))
      (b:close-browser browser))))

(defun charts-section ()
  (multiple-value-bind (charts ms) (timed (build-charts))
    (setf (result :charts) charts)
    (check "charts drawn" (length charts) 8)
    (dolist (c charts)
      (let ((svg (html:serialize (html:make-html-document :children (list (third c))))))
        (note "~a: ~:d characters of SVG" (first c) (length svg))))
    (note "built in ~,1f ms by canvas-backend-svg ~a" ms (version-of "canvas-backend-svg"))
    (check "no inline scripts or style= in the charts (canvas:csp-violations)"
           (loop for c in charts sum (length (canvas:csp-violations (third c)))) 0)))

(defun pdf-section (dir)
  (let* ((document (report-document (result :charts)))
         (html-text (html:serialize document))
         (html-path (merge-pathnames "report.html" (uiop:ensure-directory-pathname
                                                    (merge-pathnames "harness-demos-python-data-report/"
                                                                     (uiop:temporary-directory)))))
         (pdf-path (merge-pathnames "report.pdf" dir))
         (png-path (merge-pathnames "report-page-1.png" dir)))
    (ensure-directories-exist html-path)
    (with-open-file (o html-path :direction :output :if-exists :supersede :external-format :utf-8)
      (write-string html-text o))
    (note "report HTML: ~:d characters (html-protocol serialize), written to the temporary directory" (length html-text))
    (multiple-value-bind (pdf reason) (timed-print html-path)
      (unless pdf
        (return-from pdf-section (skipped "PDF report: ~a. The other sections do not need a browser." reason)))
      (write-octets pdf pdf-path)
      (note "browser-protocol ~a print-pdf (:prefer-css-page-size t, @page { size: A4 }): ~:d octets → output/report.pdf"
            (version-of "browser-protocol") (length pdf))
      (check "PDF header" (map 'string #'code-char (subseq pdf 0 5)) "%PDF-")
      (let* ((meta (dx:extract-metadata (pdf:make-pdf-doc-extract-backend) pdf-path :format :pdf))
             (pages (getf meta :page-count)))
        (note "extract-metadata: ~d pages, producer ~s" pages (getf meta :producer))
        (check "page count 2 to 4" (and (integerp pages) (<= 2 pages 4)) t)
        (setf (result :pages) pages))
      (let* ((image (pdf:render-page pdf 0 :dpi 110 :format :rgb))
             (size (list (img:image-width image) (img:image-height image)))
             (png (img:encode-image image :png)))
        (write-octets png png-path)
        (note "page 1 at 110 dpi: ~{~d x ~d~} px → output/report-page-1.png (~:d octets)" size (length png))
        (check "page 1 is A4 (210 x 297 mm, ±1 mm)"
               (every (lambda (px mm) (<= (abs (- (* px 25.4 (/ 110)) mm)) 1)) size '(210 297)) t)))))

(defun timed-print (html-path)
  (multiple-value-bind (values ms) (timed (multiple-value-list (print-report html-path)))
    (when (first values)
      (note "headless Chrome: launch, load, print in ~,1f s" (/ ms 1000)))
    (values-list values)))

(defun chart-rows (charts)
  "Wide charts as figures; consecutive half-width charts two to a row."
  (loop while charts
        collect (let ((c (pop charts)))
                  (if (and (< (second c) 400) charts (< (second (first charts)) 400))
                      (el :div '(:class "row")
                          (el :figure nil (third c))
                          (el :figure nil (third (pop charts))))
                      (el :figure nil (third c))))))
