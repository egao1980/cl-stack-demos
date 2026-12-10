;;;; The pipeline: real data in DuckDB → Arrow over DuckDB's buffers → numpy
;;;; with no copy → scipy → numbers back in Lisp, checked against SQL →
;;;; SVG charts → an A4 PDF report. RUN-DEMOS returns NIL when a check fails.

(in-package #:harness-demos-python-data-report)

(defvar *failed-sections* '())


(defmacro section (title &body body)
  `(progn
     (heading ,title)
     (handler-case (progn ,@body)
       (error (c)
         (incf *mismatches*)
         (push ,title *failed-sections*)
         (format t "~&  !! section stopped: ~a (~s)~%" c (type-of c))))
     (finish-output)))

(defun views-of (arrays)
  "Python memoryviews over ARRAYS' data, one per batch (each holds its own slice)."
  (mapcar (lambda (a) (sb:with-buffer (slice (chunk-buffer a)) (py:py-memoryview slice)))
          arrays))

(defun lisp-addresses (arrays)
  (mapcar (lambda (a) (sb:with-buffer (slice (chunk-buffer a))
                        (cffi:pointer-address (sb:buffer-pointer slice))))
          arrays))

;;; 1. Data in DuckDB

(defun data-in-duckdb ()
  (let ((csv (here *penguins-csv*)))
    (note "Palmer Penguins: ~a, SHA-256 ~a" *penguins-csv* (file-sha256 csv))
    (multiple-value-bind (rows complete) (load-penguins *conn*)
      (check "penguins rows (read_csv, NA = NULL)" rows 344)
      (check "penguins with body mass and flipper length" complete 342)))
  (note "NYC TLC yellow taxi trips, January 2024: ~a" *taxi-url*)
  (let ((path (handler-case (ensure-dataset *taxi-url* *taxi-file* *taxi-sha256*)
                (download-failed (c)
                  (skipped "taxi sections: ~a" c)
                  nil))))
    (when path
      (multiple-value-bind (counts ms) (timed (multiple-value-list (load-taxi *conn* path)))
       (destructuring-bind (in-file kept) counts
        (check "rows in the Parquet file (read_parquet, no httpfs)" in-file 2964624)
        (note "table trips: ~:d rows kept (January pickups, 0 < distance < 100 mi, 0 < fare < $500), ~,1f s"
              kept (/ ms 1000))
        (setf (result :taxi-rows) kept)))))
  (note "MIT-BIH ECG from scipy.datasets.electrocardiogram() (pooch caches the download)")
  (multiple-value-bind (n ms) (timed (handler-case (py:py-call "load_ecg")
                                       (py:python-error (c)
                                         (skipped "ECG sections: ~a" c)
                                         nil)))
    (when n
      (check "ECG samples (5 min at 360 Hz)" n 108000)
      (note "loaded in Python in ~d ms" (round ms))
      (setf (result :ecg) t))))

;;; 2. Arrow on the Lisp side

(defparameter *taxi-arrow-sql*
  "SELECT distance, fare, tip FROM trips")

(defun duckdb-taxi-aggregates ()
  "The numbers scipy is checked against, computed by DuckDB."
  (destructuring-bind (n avg-fare var-fare slope intercept corr avg-dist sum-dist avg-tip sd-fare)
      (sql-row *conn* "SELECT count(*), avg(fare), var_samp(fare), regr_slope(fare, distance),
                              regr_intercept(fare, distance), corr(fare, distance),
                              avg(distance), sum(distance), avg(tip), stddev_pop(fare)
                       FROM trips")
    (let ((outliers (sql-value *conn* (format nil "SELECT count(*) FROM trips WHERE abs(fare - ~,17f) / ~,17f > 4"
                                              avg-fare sd-fare))))
      (list :n n :avg-fare avg-fare :var-fare var-fare :slope slope :intercept intercept
            :corr corr :avg-distance avg-dist :sum-distance sum-dist :avg-tip avg-tip
            :outliers outliers))))

(defun arrow-side ()
  (unless (result :taxi-rows)
    (return-from arrow-side (skipped "no taxi data")))
  (multiple-value-bind (table ms)
      (timed (dda:query-arrow *conn* *taxi-arrow-sql* nil :storage :foreign))
    (unwind-protect
         (progn
           (note "(query-arrow conn ~s :storage :foreign): ~,1f ms" *taxi-arrow-sql* ms)
           (describe-table table)
           (check "Arrow rows = table rows" (arrow:arrow-table-num-rows table) (result :taxi-rows))
           (check "every buffer is DuckDB's (:foreign)"
                  (every (lambda (a) (eq (sb:buffer-kind (arrow:arrow-array-data a)) :foreign))
                         (column-chunks table "fare"))
                  t))
      (arrow:release-arrow table)))
  (multiple-value-bind (lisp-table ms) (timed (dda:query-arrow *conn* *taxi-arrow-sql*))
    (note "the same query with :storage :lisp (one more copy, into Lisp vectors): ~,1f ms" ms)
    (check "first fare, both storages"
           (dda:with-query-arrow (tb *conn* "SELECT fare FROM trips")
             (arrow:array-ref (first (column-chunks tb "fare")) 0))
           (arrow:array-ref (first (column-chunks lisp-table "fare")) 0)))
  (multiple-value-bind (aggregates ms) (timed (duckdb-taxi-aggregates))
    (setf (result :duckdb-taxi) aggregates)
    (note "DuckDB aggregates for the cross-check (count, avg, var_samp, regr_slope, regr_intercept, corr, ...): ~,1f ms" ms)))

;;; 3. Columns to numpy with no copy

(defun zero-copy ()
  (unless (result :taxi-rows)
    (return-from zero-copy (skipped "no taxi data")))
  (dda:with-query-arrow (tb *conn* *taxi-arrow-sql*)
    (let* ((chunks (column-chunks tb "distance"))
           (views (views-of chunks)))
      (multiple-value-bind (numpy ms) (timed (py:py-call "batch_addresses" views))
        (check (format nil "numpy ctypes.data = Arrow buffer address, all ~:d batches" (length chunks))
               (equal numpy (lisp-addresses chunks)) t)
        (note "first batch: numpy 0x~x, DuckDB buffer 0x~x; ~:d views handed over in ~,1f ms"
              (first numpy) (first (lisp-addresses chunks)) (length views) ms))
      (check-close "sum(distance) over the batch views"
                   (py:py-call "batch_sum" views) (getf (result :duckdb-taxi) :sum-distance)
                   :tolerance 1d-12))
    ;; scipy wants one contiguous column; a DuckDB result is one batch per 2,048-row chunk.
    (note "scipy needs each column in one piece. Three ways to get it:")
    (multiple-value-bind (columns ms)
        (timed (mapcar (lambda (name) (arrow:table-column tb name :storage :static))
                       '("distance" "fare" "tip")))
      (note "  arrow:table-column :storage :static (one memcpy per batch from DuckDB's buffers, 3 columns): ~,1f ms" ms)
      (setf (result :taxi-columns) columns))
    (multiple-value-bind (batch ms) (timed (arrow:combine-batches tb :storage :static))
      (note "  arrow:combine-batches :storage :static (all 3 columns): ~,1f ms" ms)
      (arrow:release-arrow batch))
    (multiple-value-bind (batch ms) (timed (arrow:combine-batches tb :storage :lisp))
      (declare (ignore batch))
      (note "  arrow:combine-batches :storage :lisp (into Lisp vectors, all 3 columns): ~,1f ms" ms))
    (let ((views (views-of (column-chunks tb "distance"))))
      (multiple-value-bind (array ms) (timed (py-call-raw "concat_views" views))
        (declare (ignore array))
        (note "  numpy.concatenate over the batch views (one column): ~,1f ms" ms))))
  (let* ((columns (result :taxi-columns))
         (buffers (mapcar #'column-data columns))
         (distance (first buffers)))
    (check "table-column :static buffers" (mapcar #'sb:buffer-kind buffers) '(:static :static :static))
    (let ((mv (py:py-memoryview distance)))
      (check "numpy ctypes.data = the :static buffer"
             (= (py:py-call "address" mv) (cffi:pointer-address (sb:buffer-pointer distance))) t))
    (note "column addresses: ~{0x~x~^, ~}" (mapcar (lambda (b) (cffi:pointer-address (sb:buffer-pointer b))) buffers))
    (if (sb:static-alignment-supported-p 64)
        (check "every :static column 64-byte aligned (static-alignment-supported-p 64)"
               (every (lambda (b) (aligned-p b 64)) buffers) t)
        (note "static-alignment-supported-p 64 is false here: static-vectors' default alignment"))
    (check "gathered column length" (sb:buffer-length distance) (result :taxi-rows))))

;;; 4. scipy

(defun taxi-scipy ()
  (destructuring-bind (distance fare tip) (mapcar #'column-data (result :taxi-columns))
    (multiple-value-bind (stats ms)
        (timed (py:py-call "taxi_stats" (py:py-memoryview distance) (py:py-memoryview fare)
                           (py:py-memoryview tip)))
      (let ((s (py-dict stats))
            (d (result :duckdb-taxi)))
        (setf (result :taxi-stats) s)
        (note "taxi_stats (describe, linregress, pearsonr, spearmanr, zscore) over ~:d trips: ~,1f s"
              (funcall s "n") (/ ms 1000))
        (note "fare: mean $~,2f, sd $~,2f, skewness ~,2f, excess kurtosis ~,1f, range $~,2f to $~,2f"
              (funcall s "mean") (sqrt (funcall s "variance")) (funcall s "skewness")
              (funcall s "kurtosis") (funcall s "min") (funcall s "max"))
        (note "fare = $~,2f + $~,3f × miles (r = ~,4f, stderr ~,1e); Spearman rho ~,4f"
              (funcall s "intercept") (funcall s "slope") (funcall s "r") (funcall s "stderr")
              (funcall s "spearman"))
        (check "count (describe nobs = count(*))" (funcall s "n") (getf d :n))
        (check-close "mean fare = avg(fare)" (funcall s "mean") (getf d :avg-fare))
        (check-close "variance = var_samp(fare)" (funcall s "variance") (getf d :var-fare))
        (check-close "linregress slope = regr_slope" (funcall s "slope") (getf d :slope))
        (check-close "linregress intercept = regr_intercept" (funcall s "intercept") (getf d :intercept))
        (check-close "pearsonr = corr" (funcall s "pearson") (getf d :corr))
        (check-close "linregress r = corr" (funcall s "r") (getf d :corr))
        (check-close "mean distance = avg(distance)" (funcall s "distance_mean") (getf d :avg-distance))
        (check-close "mean tip = avg(tip)" (funcall s "tip_mean") (getf d :avg-tip))
        (check (format nil "fares with |z| > 4 (over $~,2f), scipy zscore = SQL" (funcall s "outlier_cut"))
               (funcall s "outliers") (getf d :outliers))))
    (destructuring-bind (mids density grid kde sample)
        (py:py-call "distance_density" (py:py-memoryview distance))
      (setf (result :distance-density) (list mids density grid kde))
      (note "distance histogram (40 bins to 20 mi) and gaussian_kde on every 50th trip (~:d points)" sample))
    (setf (result :fare-sample)
          (py:py-call "scatter_sample" (py:py-memoryview distance) (py:py-memoryview fare))))
  ;; Hourly counts: aggregated in DuckDB, one Arrow batch, read by numpy in place.
  (dda:with-query-arrow (tb *conn* "SELECT date_trunc('hour', pickup) AS hour, count(*) AS trips
                                    FROM trips GROUP BY 1 ORDER BY 1")
    (let* ((chunks (column-chunks tb "trips"))
           (views (views-of chunks))
           (counts (py-call-raw "concat_views" views)))
      (check "hours in January (one Arrow batch per 2,048 rows)" (list (arrow:arrow-table-num-rows tb) (length chunks)) '(744 1))
      (check "numpy reads the int64 counts in place"
             (= (py:py-call "address" (first views)) (first (lisp-addresses chunks))) t)
      (destructuring-bind (periods slope intercept day hourly) (py:py-call "hourly_seasonality" counts)
        (note "FFT of hourly trips: strongest periods ~{~,1f~^, ~} h; trend ~,2f trips/h per hour from ~/harness-demos-python-data-report::r0/"
              periods slope intercept)
        (check "the strongest period is the day (24 h)" (< (abs (- (first periods) 24)) 0.5) t)
        (check "its 12 h harmonic is among the 3 strongest"
               (some (lambda (p) (< (abs (- p 12)) 0.5)) periods) t)
        (check-close "sum of hourly counts = trips" (py:py-call "float" (py:py-method counts "sum"))
                     (result :taxi-rows))
        (setf (result :hourly)
              (list hourly day slope intercept periods))))))

(defun penguins-scipy ()
  (let ((means (sql-rows *conn* "SELECT species, count(*), avg(body_mass_g), stddev_samp(body_mass_g)
                                 FROM penguins WHERE body_mass_g IS NOT NULL GROUP BY 1 ORDER BY 1")))
    (dda:with-query-arrow (tb *conn* "SELECT dense_rank() OVER (ORDER BY species) AS species,
                                             body_mass_g::DOUBLE AS mass, flipper_length_mm::DOUBLE AS flipper
                                      FROM penguins WHERE body_mass_g IS NOT NULL ORDER BY species")
      (destructuring-bind (species mass flipper)
          (mapcar (lambda (name) (first (views-of (column-chunks tb name)))) '("species" "mass" "flipper"))
        (let ((s (py-dict (py:py-call "penguin_tests" species mass flipper))))
          (setf (result :penguins) (list s means))
          (note "one-way ANOVA on body mass by species: F = ~,1f, p = ~,1e" (funcall s "f") (funcall s "f_p"))
          (note "Kruskal-Wallis: H = ~,1f, p = ~,1e" (funcall s "h") (funcall s "h_p"))
          (note "flipper length vs body mass: r = ~,3f, mass = ~,1f g/mm × flipper ~,1f g"
                (funcall s "r") (funcall s "slope") (funcall s "intercept"))
          (check "group counts (numpy masks = SQL GROUP BY)" (funcall s "counts")
                 (mapcar (lambda (row) (svref row 1)) means))
          (loop for row in means
                for mean in (funcall s "means")
                for sd in (funcall s "sds")
                do (check-close (format nil "~a mean mass" (svref row 0)) mean (svref row 2))
                   (check-close (format nil "~a sd mass" (svref row 0)) sd (svref row 3)))
          (check-close "pearsonr = corr(flipper, mass)" (funcall s "r")
                       (sql-value *conn* "SELECT corr(body_mass_g, flipper_length_mm) FROM penguins"))
          (check-close "linregress slope = regr_slope"
                       (funcall s "slope")
                       (sql-value *conn* "SELECT regr_slope(body_mass_g, flipper_length_mm) FROM penguins"))
          (check "species differ in mass (ANOVA p < 1e-10)" (< (funcall s "f_p") 1d-10) t))))))

(defun ecg-round-trip ()
  (unless (result :ecg)
    (return-from ecg-round-trip (skipped "no ECG data")))
  ;; numpy → Lisp, no copy: a :foreign buffer over the numpy array.
  (let* ((signal (py:py-buffer "ecg"))
         (index (py:py-buffer "ecg_t")))
    (check "py-buffer over numpy: same address"
           (= (py:py-eval "ecg.ctypes.data") (cffi:pointer-address (sb:buffer-pointer signal))) t)
    (check "buffer kind and element type" (list (sb:buffer-kind signal) (sb:buffer-element-type signal))
           '(:foreign :f64))
    ;; Lisp → DuckDB over the Arrow C Data Interface: the buffers are shared.
    (let* ((n (sb:buffer-length signal))
           (schema (arrow:make-arrow-schema (list (arrow:make-arrow-field :name "t" :type :int64)
                                                  (arrow:make-arrow-field :name "mv" :type :float64))))
           (batch (arrow:make-record-batch schema (list (arrow:make-typed-arrow-array :int64 index :length n)
                                                        (arrow:make-typed-arrow-array :float64 signal :length n))))
           (table (arrow:make-table schema :batches (list batch))))
      (multiple-value-bind (rows ms) (timed (dda:append-arrow-table *conn* "ecg" table :create t))
        (check "append-arrow-table ecg (Arrow over numpy's memory → DuckDB)" rows 108000)
        (note "appended in ~,1f ms (C Data Interface, numpy's buffers referenced in place)" ms)))
    ;; SQL on the signal: windows and aggregates.
    (destructuring-bind (n avg sd) (sql-row *conn* "SELECT count(*), avg(mv), stddev_pop(mv) FROM ecg")
      (check "SQL count(*)" n 108000)
      (setf (result :ecg-sql) (list avg sd)))
    (dda:with-query-arrow (tb *conn* "SELECT avg(mv) OVER (ORDER BY t ROWS BETWEEN CURRENT ROW AND 35 FOLLOWING) AS ma
                                      FROM ecg QUALIFY t <= 108000 - 36 ORDER BY t")
      (arrow:with-arrow-storage (col (arrow:table-column tb "ma" :storage :static))
        (let* ((ma (column-data col))
               (diff (py:py-call "ma_diff" (py:py-memoryview ma))))
          (check "SQL moving average (36-sample window) = numpy convolve, max |diff| < 1e-12"
                 (< diff 1d-12) t)
          (note "max |SQL - numpy| = ~,1e over ~:d windows" diff (sb:buffer-length ma)))))
    ;; scipy on the Lisp view of numpy's array (memoryview over the :foreign buffer).
    (let* ((mv (py:py-memoryview signal))
           (s (py-dict (py:py-call "ecg_analysis" mv))))
      (check "the memoryview is numpy's own memory again" (= (py:py-call "address" mv) (py:py-eval "ecg.ctypes.data")) t)
      (destructuring-bind (avg sd) (result :ecg-sql)
        (check-close "mean (numpy) = avg(mv)" (funcall s "mean") avg :tolerance 1d-9)
        (check-close "sd (numpy) = stddev_pop(mv)" (funcall s "sd") sd :tolerance 1d-9))
      (note "Butterworth band-pass 0.5-40 Hz (filtfilt), find_peaks: ~d R peaks" (funcall s "peaks"))
      (note "~,1f beats a minute (peaks / 5 min); beat-to-beat rate median ~/harness-demos-python-data-report::r0/ bpm, range ~/harness-demos-python-data-report::r0/ to ~/harness-demos-python-data-report::r0/, RR sd ~/harness-demos-python-data-report::r0/ ms"
            (funcall s "bpm") (funcall s "hr_median") (funcall s "hr_min") (funcall s "hr_max") (funcall s "rr_sd_ms"))
      (note "Welch PSD: filtered signal peaks at ~,2f Hz; the raw signal at ~,2f Hz (baseline drift the filter removes)"
            (funcall s "dominant") (funcall s "drift"))
      (check "beats a minute in 60-130 (record 208 has frequent PVCs)" (< 60 (funcall s "bpm") 130) t)
      (check "median beat-to-beat rate within 25% of beats a minute"
             (< (abs (- (funcall s "hr_median") (funcall s "bpm"))) (* 0.25 (funcall s "bpm"))) t)
      ;; The filtered array back in Lisp, no copy.
      (let ((filtered (py:py-buffer "ecg_filtered")))
        (check "filtered signal back through py-buffer: same address"
               (= (py:py-eval "ecg_filtered.ctypes.data") (cffi:pointer-address (sb:buffer-pointer filtered))) t)
        (setf (result :ecg-analysis) s
              (result :ecg-trace)
              (loop for i from (* 360 10) below (* 360 16) by 2
                    collect (list (/ i 360d0) (sb:buffer-ref signal i) (sb:buffer-ref filtered i))))
        (sb:release filtered)))
    (sb:release signal)
    (sb:release index)))

;;; Run

(defun library-versions ()
  (mapcar (lambda (s) (format nil "~a ~a" s (version-of s)))
          '("python-backend-cffi" "asdf-python" "buffer-protocol" "cl-stack-duckdb" "arrow-protocol"
            "canvas-protocol" "canvas-backend-svg" "html-protocol" "browser-protocol"
            "doc-extract-backend-pdf" "http-backend-async" "crypto-protocol")))

(defun run-demos (&key (dir (here "output/")))
  "Run the pipeline; write DIR/report.pdf and DIR/report-page-1.png. Returns T
when every check matched and no section stopped."
  (let ((*checks* 0) (*mismatches* 0) (*skipped* '()) (*failed-sections* '())
        (*results* (make-hash-table))
        (*print-right-margin* 110)
        (*read-default-float-format* 'double-float))
    (ensure-directories-exist dir)
    (format t "python-backend-cffi ~a, cl-stack-duckdb ~a (DuckDB ~a), SBCL ~a, ~a ~a~%"
            (version-of "python-backend-cffi") (version-of "cl-stack-duckdb") (ddb:library-version)
            (lisp-implementation-version) (software-type) (machine-type))
    (py:py-exec *python-setup*)
    (ddb:with-database (db)
      (ddb:with-open-connection (conn db)
        (let ((*conn* conn))
          (section "1. Data in DuckDB" (data-in-duckdb))
          (section "2. Arrow on the Lisp side (DuckDB's buffers, :storage :foreign)" (arrow-side))
          (section "3. Columns to numpy with no copy" (zero-copy))
          (section "4a. scipy on 2.9M taxi trips, checked against DuckDB SQL"
            (if (result :taxi-columns) (taxi-scipy) (skipped "no taxi data")))
          (section "4b. scipy on the penguins: group tests, checked against SQL" (penguins-scipy))
          (section "4c. ECG: numpy → Lisp → DuckDB (Arrow) → SQL windows → scipy signal" (ecg-round-trip))
          (section "5. Charts in Lisp (canvas-backend-svg)" (charts-section))
          (section "6. PDF report (html-protocol → headless Chrome print-pdf)" (pdf-section dir))
          (when (result :taxi-columns)
            (arrow:release-arrow (result :taxi-columns))
            (check "taxi :static columns released (release-arrow)"
                   (every #'arrow:arrow-released-p (result :taxi-columns)) t))
          (setf (result :taxi-columns) nil))))
    (heading "Summary")
    (destructuring-bind (python numpy scipy) (package-versions)
      (format t "Python ~a, numpy ~a, scipy ~a, DuckDB ~a~%" python numpy scipy (ddb:library-version)))
    (format t "~{~a~^, ~}~%" (library-versions))
    (when *skipped*
      (format t "skipped: ~{~a~^; ~}~%" (reverse *skipped*)))
    (when *failed-sections*
      (format t "sections that stopped: ~{~a~^; ~}~%" (reverse *failed-sections*)))
    (format t "~d checks, ~d mismatches~%" *checks* *mismatches*)
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
