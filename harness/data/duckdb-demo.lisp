(in-package #:harness-demos-data)

;;; Demo 7 — DuckDB's own tutorial, "SQL Introduction"
;;; (https://duckdb.org/docs/2.0/sql/introduction.html), statement by
;;; statement, through the stack: the sql-query DSL compiles each statement
;;; with sql-query-duckdb (picked from the :duckdb connection), sql-protocol
;;; runs it on sql-backend-duckdb, cl-stack-duckdb carries DuckDB v2.0.1.
;;; Every result is checked against the output the tutorial prints.

(defun cell-text (v)
  (cond ((null v) "NULL")
        ((eq v t) "true")
        ((stringp v) v)
        ((floatp v) (format nil "~F" v))
        ((rationalp v) (if (integerp v) (princ-to-string v) (format nil "~,3F" v)))
        (t (prin1-to-string v))))

(defun print-table (rows)
  "ROWS are alists (column . value) as sql-protocol :alist fetch returns them."
  (if (null rows)
      (say "(0 rows)")
      (let* ((names (mapcar #'car (first rows)))
             (cells (mapcar (lambda (r) (mapcar (lambda (c) (cell-text (cdr c))) r)) rows))
             (widths (loop for i from 0 below (length names)
                           collect (reduce #'max (cons (length (nth i names))
                                                       (mapcar (lambda (r) (length (nth i r))) cells))))))
        (flet ((line (items) (say "│ ~{~A~^ │ ~} │"
                                  (loop for x in items for w in widths
                                        collect (format nil "~vA" w x)))))
          (line names)
          (say "├─~{~A~^─┼─~}─┤" (mapcar (lambda (w) (make-string w :initial-element #\─)) widths))
          (mapc #'line cells)))))

(defun duck (c stmt &key (show t))
  "Compile STMT with C's dialect, print the SQL, run it, print and return the rows (alists)."
  (let ((sql (values (q:compile-sql stmt :dialect (q:dialect-for-connection c)))))
    (say "SQL> ~A" sql)
    (let ((rows (sql:fetch-all (q:execute-query c stmt) :format :alist)))
      (when show (print-table rows))
      rows)))

(defun duck-sql (c sql)
  "Run raw SQL (the tutorial's text) through sql-protocol; print and return the rows."
  (say "SQL> ~A" sql)
  (let ((rows (sql:fetch-all (sql:execute c sql) :format :alist)))
    (print-table rows)
    rows))

(defun row-values (rows) (mapcar (lambda (r) (mapcar #'cdr r)) rows))

(defun same-rows (rows expected &key ordered)
  "ROWS (alists) hold EXPECTED (value lists): in order when ORDERED, else as a multiset."
  (let ((got (row-values rows)))
    (if ordered
        (equalp got expected)
        (flet ((key (r) (format nil "~S" r)))
          (equalp (sort (copy-list got) #'string< :key #'key)
                  (sort (copy-list expected) #'string< :key #'key))))))

;;; The tutorial's output tables, as values. FLOAT 0.25 arrives as a
;;; single-float, DATE as its ISO text, NULL as NIL, DECIMAL exactly.
(defparameter +weather-3+
  '(("San Francisco" 46 50 0.25 "1994-11-27")
    ("San Francisco" 43 57 0.0 "1994-11-29")
    ("Hayward" 37 54 nil "1994-11-29")))

(defun weather-csv ()
  (uiop:native-namestring
   (asdf:system-relative-pathname "harness-demos-data" "fixtures/duckdb/weather.csv")))

(defun arrow-type-text (type)
  "TYPE with struct fields shown as (name type)."
  (cond ((arrow:arrow-field-p type)
         (list (arrow:arrow-field-name type) (arrow-type-text (arrow:arrow-field-type type))))
        ((consp type) (mapcar #'arrow-type-text type))
        (t type)))

(defun arrow-col (table name)
  (coerce (arrow:arrow-array-values (arrow:table-column table name)) 'list))

(orm:defmodel duck-station ()
  (id :integer :primary-key t :autoincrement t)
  (name :text :not-null t :unique t)
  (lat (:decimal 9 6))
  (:table stations))

(orm:defmodel duck-station-v2 ()
  "DUCK-STATION with an elevation column (same table)."
  (id :integer :primary-key t :autoincrement t)
  (name :text :not-null t :unique t)
  (lat (:decimal 9 6))
  (elevation :double)
  (:table stations))

(defun demo-duckdb ()
  (banner "Demo 7 — DuckDB SQL Introduction (duckdb.org tutorial) on sql-query-duckdb + sql-backend-duckdb")
  (say "cl-stack-duckdb ~A, DuckDB library ~A" (asdf:component-version (asdf:find-system "cl-stack-duckdb"))
       (ddb:library-version))
  (sql:with-connection (c :driver :duckdb)
    (say "connection driver ~S → dialect ~A" (sql:connection-driver c)
         (class-name (class-of (q:dialect-for-connection c))))

    (demo-step ("Creating a New Table")
      (duck c (q:create-table :weather
                (q:column :city :type '(:varchar 80))
                (q:column :temp_lo :type :integer)
                (q:column :temp_hi :type :integer)
                (q:column :prcp :type :float)
                (q:column :date :type :date))
            :show nil)
      (duck c (q:create-table :cities
                (q:column :name :type '(:varchar 80))
                (q:column :lat :type :decimal)
                (q:column :lon :type :decimal))
            :show nil)
      (check "tables" (equal '(("cities") ("weather"))
                             (row-values (duck c (q:select (q:columns :table_name)
                                                           (q:from (q:sql-raw "information_schema.tables"))
                                                           (q:order-by :table_name))
                                               :show nil)))))

    (demo-step ("Populating a Table with Rows")
      (duck c (q:insert-into :weather (q:sql-values "San Francisco" 46 50 0.25 (q:sql-cast "1994-11-27" :date))) :show nil)
      (duck c (q:insert-into :cities (q:sql-values "San Francisco" -194.0 53.0)) :show nil)
      (duck c (q:insert-into :weather (q:columns :city :temp_lo :temp_hi :prcp :date)
                             (q:sql-values "San Francisco" 43 57 0.0 (q:sql-cast "1994-11-29" :date)))
            :show nil)
      (duck c (q:insert-into :weather (q:columns :date :city :temp_hi :temp_lo)
                             (q:sql-values (q:sql-cast "1994-11-29" :date) "Hayward" 54 37))
            :show nil)
      ;; The tutorial's COPY, from its own weather.csv (fixtures/duckdb/), into a
      ;; second table so the queries below see the three rows it prints.
      (duck-sql c "CREATE TABLE weather_csv AS SELECT * FROM weather LIMIT 0")
      (duck c (qd:copy-from :weather_csv (weather-csv)) :show nil)
      (check "COPY weather FROM 'weather.csv' loads the same three rows"
             (same-rows (duck c (q:select (q:columns :*) (q:from :weather_csv)) :show nil) +weather-3+)))

    (demo-step ("Querying a Table")
      (check "SELECT * FROM weather"
             (same-rows (duck c (q:select (q:columns :*) (q:from :weather))) +weather-3+))
      (check "SELECT city, (temp_hi + temp_lo) / 2 AS temp_avg, date"
             (same-rows (duck c (q:select (q:columns :city
                                                     (q:label (:/ (:+ :temp_hi :temp_lo) 2) :temp_avg)
                                                     :date)
                                          (q:from :weather)))
                        '(("San Francisco" 48.0d0 "1994-11-27")
                          ("San Francisco" 50.0d0 "1994-11-29")
                          ("Hayward" 45.5d0 "1994-11-29"))))
      (check "WHERE city = 'San Francisco' AND prcp > 0.0"
             (same-rows (duck c (q:select (q:columns :*) (q:from :weather)
                                          (q:where (q:sql-and (:= :city "San Francisco") (:> :prcp 0.0)))))
                        (list (first +weather-3+))))
      (check "ORDER BY city, temp_lo"
             (same-rows (duck c (q:select (q:columns :*) (q:from :weather) (q:order-by :city :temp_lo)))
                        (list (third +weather-3+) (second +weather-3+) (first +weather-3+))
                        :ordered t))
      (check "SELECT DISTINCT city ORDER BY city"
             (same-rows (duck c (q:select (q:distinct) (q:columns :city) (q:from :weather) (q:order-by :city)))
                        '(("Hayward") ("San Francisco")) :ordered t)))

    (demo-step ("Joins between Tables")
      (check "the tutorial's implicit join, verbatim: SELECT * FROM weather, cities WHERE city = name"
             (same-rows (duck-sql c "SELECT * FROM weather, cities WHERE city = name")
                        '(("San Francisco" 46 50 0.25 "1994-11-27" "San Francisco" -194 53)
                          ("San Francisco" 43 57 0.0 "1994-11-29" "San Francisco" -194 53))))
      (check "qualified columns, INNER JOIN … ON weather.city = cities.name"
             (same-rows (duck c (q:select (q:columns (q:col :city :weather) (q:col :temp_lo :weather)
                                                     (q:col :temp_hi :weather) (q:col :prcp :weather)
                                                     (q:col :date :weather) (q:col :lon :cities)
                                                     (q:col :lat :cities))
                                          (q:from :weather)
                                          (q:inner-join :cities (q:on (:= (q:col :city :weather)
                                                                          (q:col :name :cities))))))
                        '(("San Francisco" 46 50 0.25 "1994-11-27" 53 -194)
                          ("San Francisco" 43 57 0.0 "1994-11-29" 53 -194))))
      (check "LEFT OUTER JOIN keeps Hayward with NULL city columns"
             (same-rows (duck c (q:select (q:columns :*) (q:from :weather)
                                          (q:left-join :cities (q:on (:= (q:col :city :weather)
                                                                         (q:col :name :cities))))))
                        '(("San Francisco" 46 50 0.25 "1994-11-27" "San Francisco" -194 53)
                          ("San Francisco" 43 57 0.0 "1994-11-29" "San Francisco" -194 53)
                          ("Hayward" 37 54 nil "1994-11-29" nil nil nil)))))

    (demo-step ("Aggregate Functions")
      (check "SELECT max(temp_lo) → 46"
             (same-rows (duck c (q:select (q:columns (q:sql-func :max :temp_lo)) (q:from :weather)))
                        '((46))))
      (say "the tutorial's deliberate mistake — an aggregate in WHERE:")
      (handler-case
          (progn (duck c (q:select (q:columns :city) (q:from :weather)
                                   (q:where (:= :temp_lo (q:sql-func :max :temp_lo)))))
                 (check "signalled" nil))
        (sql:sql-programming-error (e)
          (say "signalled ~A:" (type-of e))
          (say "  ~A" (sql:sql-error-message e))
          (check "the Binder Error the tutorial shows"
                 (and (search "WHERE clause cannot contain aggregates" (sql:sql-error-message e)) t))))
      (check "… and its fix, a subquery → San Francisco"
             (same-rows (duck c (q:select (q:columns :city) (q:from :weather)
                                          (q:where (:= :temp_lo (q:subquery (q:select (q:columns (q:sql-func :max :temp_lo))
                                                                                      (q:from :weather)))))))
                        '(("San Francisco"))))
      (check "GROUP BY city"
             (same-rows (duck c (q:select (q:columns :city (q:sql-func :max :temp_lo)) (q:from :weather)
                                          (q:group-by :city)))
                        '(("San Francisco" 46) ("Hayward" 37))))
      (check "… HAVING max(temp_lo) < 40"
             (same-rows (duck c (q:select (q:columns :city (q:sql-func :max :temp_lo)) (q:from :weather)
                                          (q:group-by :city) (q:having (:< (q:sql-func :max :temp_lo) 40))))
                        '(("Hayward" 37))))
      (check "… WHERE city LIKE 'S%' … HAVING max(temp_lo) < 40 → no rows"
             (null (duck c (q:select (q:columns :city (q:sql-func :max :temp_lo)) (q:from :weather)
                                     (q:where (q:sql-like :city "S%"))
                                     (q:group-by :city) (q:having (:< (q:sql-func :max :temp_lo) 40)))))))

    (demo-step ("Updates")
      (duck c (q:update :weather
                (q:sql-set (:= :temp_hi (:- :temp_hi 2)) (:= :temp_lo (:- :temp_lo 2)))
                (q:where (:> :date (q:sql-cast "1994-11-28" :date))))
            :show nil)
      (check "rows after UPDATE"
             (same-rows (duck c (q:select (q:columns :*) (q:from :weather)))
                        '(("San Francisco" 46 50 0.25 "1994-11-27")
                          ("San Francisco" 41 55 0.0 "1994-11-29")
                          ("Hayward" 35 52 nil "1994-11-29")))))

    (demo-step ("Deletions")
      (duck c (q:delete-from :weather (q:where (:= :city "Hayward"))) :show nil)
      (check "rows after DELETE"
             (same-rows (duck c (q:select (q:columns :*) (q:from :weather)))
                        '(("San Francisco" 46 50 0.25 "1994-11-27")
                          ("San Francisco" 41 55 0.0 "1994-11-29")))))

    (demo-step ("Beyond the tutorial: Parquet, QUALIFY, the columnar API")
      (let ((path (uiop:native-namestring (uiop:tmpize-pathname
                                           (merge-pathnames "duckdb-demo.parquet" (uiop:temporary-directory))))))
        (unwind-protect
             (progn
               (duck c (qd:copy-to :weather_csv path :format :parquet :compression :zstd) :show nil)
               (check "warmest day per city, from the Parquet file (QUALIFY, * EXCLUDE)"
                      (same-rows (duck c (q:select (q:columns (qd:star :exclude '(:prcp)))
                                                   (q:from (qd:read-parquet path))
                                                   (qd:qualify (:= (q:sql-raw "row_number() OVER (PARTITION BY city ORDER BY temp_hi DESC)") 1))
                                                   (q:order-by :city)))
                                 '(("Hayward" 37 54 "1994-11-29") ("San Francisco" 43 57 "1994-11-29"))
                                 :ordered t)))
          (uiop:delete-file-if-exists path)))
      ;; Under sql-protocol: the cl-stack-duckdb connection, its appender and data chunks.
      (let ((native (sql:raw-connection c)))
        (sql:execute c "CREATE TABLE readings (city VARCHAR, day INTEGER, temp DOUBLE)")
        (ddb:with-appender (a native "readings")
          (dotimes (i 100000)
            (ddb:append-row a (list (if (evenp i) "San Francisco" "Hayward") (mod i 365)
                                    (+ 40d0 (* 20d0 (sin (/ i 1000d0))))))))
        (let ((chunks 0) (rows 0))
          (ddb:with-result (r (ddb:query native "SELECT temp FROM readings"))
            (ddb:do-chunks (chunk r)
              (incf chunks)
              (incf rows (length (ddb:chunk-column-values chunk 0)))))
          (say "appended 100000 rows; read back column-wise in ~D chunks of ≤ 2048" chunks)
          (check "100000 rows" (= rows 100000)))
        (check "avg / min / max per city"
               (= 2 (length (duck c (q:select (q:columns :city (q:label (q:sql-func :round (q:sql-func :avg :temp) 2) :avg)
                                                        (q:label (q:sql-func :round (q:sql-func :min :temp) 2) :min)
                                                        (q:label (q:sql-func :round (q:sql-func :max :temp) 2) :max))
                                             (q:from :readings) (q:group-by :city) (q:order-by :city))))))))

    (demo-step ("Beyond the tutorial: PIVOT / UNPIVOT, ASOF JOIN, sql-orm on DuckDB")
      (check "PIVOT (SELECT city, temp_hi …) ON city USING max(temp_hi) → one column per city"
             (same-rows (duck c (qd:pivot (q:select (q:columns :city :temp_hi) (q:from :weather_csv)) :on :city :using (q:sql-func :max :temp_hi)))
                        '((54 57))))
      (check "… GROUP BY date, the SQL-standard form (FROM … PIVOT (… FOR city IN (…)))"
             (same-rows (duck c (q:select (q:columns :*)
                                          (q:from (qd:pivot-from :weather_csv (q:label (q:sql-func :max :temp_hi) :hi)
                                                                 :for (qd:pivot-in :city "San Francisco" "Hayward")
                                                                 :group-by :date))
                                          (q:order-by :date)))
                        '(("1994-11-27" 50 nil) ("1994-11-29" 57 54))
                        :ordered t))
      (check "UNPIVOT temp_lo, temp_hi back to rows"
             (= 6 (length (duck c (q:select (q:columns :*)
                                            (q:from (q:subquery (qd:unpivot :weather_csv :on '(:temp_lo :temp_hi)
                                                                                         :into-name :kind :value :temp)))
                                            (q:order-by :city :date :kind))))))
      (duck c (q:create-table :alerts
                (q:column :city :type '(:varchar 80))
                (q:column :day :type :date))
            :show nil)
      (sql:execute c "INSERT INTO alerts VALUES ('San Francisco', '1994-11-28'), ('San Francisco', '1994-11-30'), ('Hayward', '1994-11-28')")
      (check "ASOF LEFT JOIN: the latest weather on or before each alert (Hayward had none yet)"
             (same-rows (duck c (q:select (q:columns :a.city :a.day (q:label :w.date :as_of) :w.temp_hi)
                                          (q:from :alerts :a)
                                          (qd:asof-left-join :weather_csv :w
                                                             (q:on (q:sql-and (:= :a.city :w.city) (:>= :a.day :w.date))))
                                          (q:order-by :a.city :a.day)))
                        '(("Hayward" "1994-11-28" nil nil)
                          ("San Francisco" "1994-11-28" "1994-11-27" 50)
                          ("San Francisco" "1994-11-30" "1994-11-29" 57))
                        :ordered t))
      ;; sql-orm: a model, ensure-schema, the live catalog read back.
      (let ((orm:*orm-connection* c))
        (orm:ensure-schema c 'duck-station)
        (say "ensure-schema → ~A" (q:compile-sql (q:create-table-from (orm:model-sql-table 'duck-station) :if-not-exists t)
                                                 :dialect (q:dialect-for-connection c)))
        (orm:persist (make-instance 'duck-station :name "San Francisco" :lat 37.7749d0))
        (let* ((hayward (orm:persist (make-instance 'duck-station :name "Hayward" :lat 37.6688d0)))
               (live (orm:reflect-schema c :exclude (lambda (name) (string/= name "stations"))))
               (model (orm:schema-snapshot '(duck-station))))
          (dolist (col (cdr (first live)))
            (say "  reflected ~A ~A~:[~; pk~]~:[~; autoincrement~]~:[~; not-null~]~:[~; unique~]"
                 (orm:column-info-name col) (orm:column-info-type col)
                 (orm:column-info-primary-key col) (orm:column-info-autoincrement col)
                 (orm:column-info-not-null col) (orm:column-info-unique col)))
          (check "persist reads the sequence key back (RETURNING)" (eql 2 (slot-value hayward 'id)))
          (check "reflect-schema = the model snapshot" (orm:schema-snapshot-equal live model :dialect :duckdb))
          (check "diff-schema live → model :complete t has nothing to do"
                 (null (orm:diff-schema live model :complete t :dialect :duckdb)))
          (let ((ops (orm:diff-schema model (orm:schema-snapshot '(duck-station-v2))
                                      :complete t :dialect :duckdb)))
            (orm:upgrade-schema c ops)
            (check "add a column with upgrade-schema → reflected"
                   (equal '("id" "name" "lat" "elevation")
                          (mapcar #'orm:column-info-name
                                  (cdr (first (orm:reflect-schema c :exclude (lambda (name) (string/= name "stations"))))))))))))

    (demo-step ("Phase 5: Arrow tables (cl-stack-duckdb/arrow, arrow-protocol)")
      (let* ((native (sql:raw-connection c))
             (tb (dda:query-arrow native "SELECT city, temp_lo, temp_hi, prcp, date FROM weather_csv ORDER BY city, temp_lo")))
        (say "query-arrow → ~D rows in ~D record batch(es); schema:" (arrow:arrow-table-num-rows tb)
             (length (arrow:arrow-table-batches tb)))
        (dolist (f (arrow:arrow-schema-fields (arrow:arrow-table-schema tb)))
          (say "  ~A: ~S" (arrow:arrow-field-name f) (arrow-type-text (arrow:arrow-field-type f))))
        (check "date is date32 days since 1970 (1994-11-29 = 9098)" (equal '(9098 9098 9096) (arrow-col tb "date")))
        (let* ((ipc (arrow:encode tb :format :arrow))
               (back (arrow:decode ipc :format :arrow)))
          (say "Arrow IPC file: ~D bytes" (length ipc))
          (check "IPC round trip keeps every column" (every (lambda (n) (equalp (arrow-col tb n) (arrow-col back n)))
                                                         '("city" "temp_lo" "temp_hi" "prcp" "date")))
          (dda:append-arrow-table native "weather_arrow" back :create t)
          (check "append-arrow-table (C Data Interface) → the same rows back in DuckDB"
                 (same-rows (duck c (q:select (q:columns :*) (q:from :weather_arrow)) :show nil) +weather-3+))))
      (let* ((native (sql:raw-connection c))
             (nested (dda:query-arrow native "SELECT city, list(temp_hi ORDER BY date) AS highs, {'lo': min(temp_lo), 'hi': max(temp_hi)} AS range FROM weather_csv GROUP BY city ORDER BY city")))
        (say "nested columns: highs ~S, range ~S"
             (arrow-type-text (arrow:arrow-field-type (second (arrow:arrow-schema-fields (arrow:arrow-table-schema nested)))))
             (arrow-type-text (arrow:arrow-field-type (third (arrow:arrow-schema-fields (arrow:arrow-table-schema nested))))))
        (dda:append-arrow-table native "weather_nested" nested :create t)
        (check "nested table back into DuckDB (C Data Interface: list and struct children)"
               (same-rows (duck c (q:select (q:columns :*) (q:from :weather_nested) (q:order-by :city)))
                          '(("Hayward" (54) (("lo" . 37) ("hi" . 54)))
                            ("San Francisco" (50 57) (("lo" . 43) ("hi" . 57))))
                          :ordered t))))

    (demo-step ("Phase 6: zero copy, the Arrow C Data Interface (arrow-protocol/c-data)")
      (demo-duckdb-zero-copy c))))

;;; Phase 6: zero copy through the Arrow C Data Interface.

(defun measure (fn)
  "(values result seconds megabytes-consed) of FN, after a full GC."
  (trivial-garbage:gc :full t)
  (let ((b0 #+sbcl (sb-ext:get-bytes-consed) #-sbcl 0)
        (t0 (get-internal-real-time)))
    (let ((result (funcall fn)))
      (values result
              (/ (- (get-internal-real-time) t0) (float internal-time-units-per-second))
              (/ (- #+sbcl (sb-ext:get-bytes-consed) #-sbcl 0 b0) 1d6)))))

(defun duckdb-arrow-pointer (native sql column)
  "Run SQL, convert its first chunk with duckdb_data_chunk_to_arrow (DuckDB's
   own call) and import it: (values address-duckdb-exposed column-of-the-import
   import-release-count-inside-the-scope) — the low-level route, to show the
   import keeps DuckDB's buffer."
  (ddb:with-result (r (ddb:query native sql))
    (let* ((chunk (ddb:fetch-chunk r))
           (options (ddb::%result-arrow-options (ddb::%result r))))
      (unwind-protect
           (cffi:with-foreign-objects ((a '(:struct c:c-arrow-array))
                                       (s '(:struct c:c-arrow-schema)))
             (dda::%check-error-data (ddb::%chunk-to-arrow options (ddb::%handle chunk) a)
                                     "duckdb_data_chunk_to_arrow")
             (let* ((children (cffi:foreign-slot-value a '(:struct c:c-arrow-array) 'c::children))
                    (child (cffi:mem-aref children :pointer column))
                    (buffers (cffi:foreign-slot-value child '(:struct c:c-arrow-array) 'c::buffers))
                    (duckdb-address (cffi:pointer-address (cffi:mem-aref buffers :pointer 1)))
                    (schema (arrow:make-arrow-schema
                             (loop for name in (ddb:result-column-names r)
                                   for i from 0
                                   collect (list name (ddb::with-logical-type
                                                          (ty (ddb::%column-logical-type (ddb::%result r) i))
                                                        (dda:arrow-type-of ty))))))
                    (released (c:import-release-count)))
               (ddb:destroy-chunk chunk)
               (c:with-imported-arrow (batch (c:import-record-batch a schema))
                 (let ((col (nth column (arrow:arrow-record-batch-columns batch))))
                   (values duckdb-address
                           (cffi:pointer-address (buf:buffer-pointer (arrow:arrow-array-data col)))
                           (buf:buffer-kind (arrow:arrow-array-data col))
                           (- (c:import-release-count) released)
                           (arrow:array-ref col 1))))))
        (cffi:with-foreign-object (box :pointer)
          (setf (cffi:mem-ref box :pointer) options)
          (ddb::%destroy-arrow-options box))))))

(defun demo-duckdb-zero-copy (c)
  (let* ((native (sql:raw-connection c))
         (n 10000000)
         (sql "SELECT i, d FROM big"))
    (sql:execute c (format nil "CREATE TABLE big AS SELECT i, CASE WHEN i % 10 = 0 THEN NULL ELSE i * 0.5::DOUBLE END AS d FROM range(~D) t(i)" n))
    (say "big: ~:D rows of BIGINT i, DOUBLE d (every 10th NULL)" n)
    ;; 1. Import: the boxed decode, the 2.0.1.2 typed copy, the C Data import.
    (multiple-value-bind (cells s1 m1)
        (measure (lambda ()
                   (let ((cells 0))
                     (ddb:with-result (r (ddb:query native sql))
                       (ddb:do-chunks (chunk r)
                         (incf cells (length (ddb:chunk-column-values chunk 0)))
                         (incf cells (length (ddb:chunk-column-values chunk 1)))))
                     cells)))
      (say "boxed decode (chunk-column-values):        ~6,3F s  ~8,1F MB consed  (~:D cells)" s1 m1 cells)
      (multiple-value-bind (tb s2 m2) (measure (lambda () (let ((dda:*c-data* nil)) (dda:query-arrow native sql))))
        (declare (ignore tb))
        (say "query-arrow, 2.0.1.2 path (memcpy):        ~6,3F s  ~8,1F MB consed" s2 m2))
      (let ((before (c:import-release-count)))
        (multiple-value-bind (stats s3 m3)
            (measure (lambda ()
                       (dda:with-query-arrow (tb native sql)
                         (list (arrow:arrow-table-num-rows tb) (length (arrow:arrow-table-batches tb))
                               (- (c:import-release-count) before)))))
          (destructuring-bind (rows batches inside) stats
            (say "with-query-arrow, C Data (zero-copy):      ~6,3F s  ~8,1F MB consed  (~:D rows, ~:D batches)"
                 s3 m3 rows batches)
            (check "every row imported" (= rows n))
            (say "  ~,2F bytes consed per row: per-batch headers only (the columns are 16 bytes per row)"
                 (/ (* m3 1d6) rows))
            (check "no per-value allocation (< 2 bytes consed per row)" (< (* m3 1d6) (* 2 rows)))
            (check "no DuckDB release while the table is in scope" (= 0 inside))
            (check "DuckDB's release ran once per batch, at scope exit"
                   (= batches (- (c:import-release-count) before)))))))
    ;; 2. Proof of sharing: the import's buffer is the one DuckDB's ArrowArray exposes.
    (multiple-value-bind (duckdb-address our-address kind released-inside value)
        (duckdb-arrow-pointer native "SELECT i * 0.5::DOUBLE AS d, 'r' || i AS s FROM range(4000) t(i)" 0)
      (say "duckdb_data_chunk_to_arrow buffers[1] = #x~X; imported column data = #x~X (~(~S~))"
           duckdb-address our-address kind)
      (check "the imported column is a :foreign view of DuckDB's buffer" (and (eq kind :foreign) (= duckdb-address our-address)))
      (check "value read in place" (= value 0.5d0))
      (check "release not called inside with-imported-arrow" (= 0 released-inside)))
    ;; 3. Export back: DuckDB's buffers go back to DuckDB, no Lisp copy.
    (let ((live (c:export-live-count)))
      (multiple-value-bind (rows s4 m4)
          (measure (lambda ()
                     (dda:with-query-arrow (tb native sql)
                       (dda:append-arrow-table native "big_copy" tb :create t :via :c-data))))
        (say "append-arrow-table :via :c-data of the zero-copy table: ~:D rows, ~,3F s, ~,1F MB consed" rows s4 m4)
        (check "exported without a Lisp-side copy (< 4 bytes consed per row; the data is 16)" (< (* m4 1d6) (* 4 n)))
        (check "DuckDB released every exported slice" (= live (c:export-live-count)))))
    ;; 4. The aggregate, computed by DuckDB on the copy, and by Lisp on the foreign column.
    (let ((src (first (row-values (duck c (q:select (q:columns (q:label (q:sql-func :count :d) :n)
                                                               (q:label (q:sql-func :sum :i) :sum_i)
                                                               (q:label (q:sql-func :sum :d) :sum_d))
                                                    (q:from :big))))))
          (copy (first (row-values (duck c (q:select (q:columns (q:label (q:sql-func :count :d) :n)
                                                                (q:label (q:sql-func :sum :i) :sum_i)
                                                                (q:label (q:sql-func :sum :d) :sum_d))
                                                     (q:from :big_copy)))))))
      (check "count / sum(i) / sum(d) on big_copy = on big" (equalp src copy))
      (let ((sum 0d0) (nulls 0))
        (dda:do-arrow-batches (b native "SELECT d FROM big")
          (let ((col (first (arrow:arrow-record-batch-columns b))))
            (incf nulls (arrow:arrow-array-null-count col))
            (dotimes (k (arrow:arrow-array-length col))
              (unless (arrow:array-null-p col k) (incf sum (arrow:array-ref col k))))))
        (say "Lisp sum of the foreign DOUBLE column, batch by batch: ~,1F (~:D nulls)" sum nulls)
        (check "Lisp's sum over DuckDB's buffers = DuckDB's sum(d)" (= sum (third copy)))))))
