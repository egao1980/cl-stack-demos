;;;; The datasets and DuckDB: loading, SQL helpers, Arrow columns over DuckDB's
;;;; buffers and what we can say about them.

(in-package #:harness-demos-python-data-report)

;;; Datasets

(defparameter *taxi-url*
  "https://d37ci6vzurychx.cloudfront.net/trip-data/yellow_tripdata_2024-01.parquet"
  "NYC TLC yellow taxi trip records, January 2024 (Parquet, 2,964,624 rows).")

(defparameter *taxi-file* "yellow_tripdata_2024-01.parquet")

(defparameter *taxi-sha256*
  "c4d59da7bbc8abaeeeb1727947ee93d9891a71acb42854bd80db1571b2030510"
  "SHA-256 of the file as downloaded on 2026-12-10.")

(defparameter *penguins-csv* "fixtures/penguins.csv"
  "Palmer Penguins (CC0), committed: see fixtures/PROVENANCE.md.")

;;; SQL helpers

(defun sql-rows (conn sql)
  "Every row of SQL on CONN as a list of simple-vectors."
  (let ((rows '()))
    (ddb:with-result (r (ddb:query conn sql))
      (ddb:map-result-rows (lambda (row) (push row rows)) r))
    (nreverse rows)))

(defun sql-row (conn sql)
  "The first row of SQL as a list."
  (coerce (first (sql-rows conn sql)) 'list))

(defun sql-value (conn sql)
  (first (sql-row conn sql)))

(defun sql (conn control &rest args)
  "Run the statement (format nil CONTROL ARGS) for its effect."
  (ddb:with-result (r (ddb:query conn (apply #'format nil control args)))
    (ddb:result-rows-changed r)))

(defun quote-path (pathname)
  "PATHNAME as a SQL string literal."
  (with-output-to-string (s)
    (write-char #\' s)
    (loop for ch across (namestring pathname)
          do (when (char= ch #\') (write-char #\' s))
             (write-char ch s))
    (write-char #\' s)))

;;; Loading

(defun load-taxi (conn path)
  "Table TRIPS: January 2024 pickups with a plausible distance and fare.
→ (values rows-in-file rows-kept)."
  (let ((file (quote-path path)))
    (sql conn "CREATE TABLE trips AS
               SELECT tpep_pickup_datetime AS pickup,
                      trip_distance AS distance, fare_amount AS fare, tip_amount AS tip,
                      payment_type, PULocationID AS zone
               FROM read_parquet(~a)
               WHERE tpep_pickup_datetime >= TIMESTAMP '2024-01-01'
                 AND tpep_pickup_datetime <  TIMESTAMP '2024-02-01'
                 AND trip_distance > 0 AND trip_distance < 100
                 AND fare_amount > 0 AND fare_amount < 500" file)
    (values (sql-value conn (format nil "SELECT count(*) FROM read_parquet(~a)" file))
            (sql-value conn "SELECT count(*) FROM trips"))))

(defun load-penguins (conn)
  "Table PENGUINS from the committed CSV (NA = NULL). → (values rows complete-rows)."
  (sql conn "CREATE TABLE penguins AS
             SELECT * FROM read_csv(~a, header = true, nullstr = 'NA')"
       (quote-path (here *penguins-csv*)))
  (values (sql-value conn "SELECT count(*) FROM penguins")
          (sql-value conn "SELECT count(*) FROM penguins WHERE body_mass_g IS NOT NULL
                                                         AND flipper_length_mm IS NOT NULL")))

;;; Arrow columns

(defun table-field-names (table)
  (mapcar #'arrow:arrow-field-name (arrow:arrow-schema-fields (arrow:arrow-table-schema table))))

(defun column-index (table name)
  (or (position name (table-field-names table) :test #'string=)
      (error "no column ~s in ~s" name (table-field-names table))))

(defun column-chunks (table name)
  "The arrow arrays of column NAME, one per record batch."
  (let ((i (column-index table name)))
    (mapcar (lambda (batch) (nth i (arrow:arrow-record-batch-columns batch)))
            (arrow:arrow-table-batches table))))

(defun chunk-buffer (array)
  "ARRAY's data buffer as a slice starting at ARRAY's first element; release it."
  (let ((data (arrow:arrow-array-data array))
        (offset (arrow:arrow-array-offset array)))
    (sb:buffer-slice data offset (+ offset (arrow:arrow-array-length array)))))

(defun describe-table (table)
  "Print the schema, rows, batches and the buffer kinds of TABLE."
  (let ((batches (arrow:arrow-table-batches table)))
    (note "schema: ~{~a~^, ~}"
          (mapcar (lambda (f) (format nil "~a ~(~a~)" (arrow:arrow-field-name f) (arrow:arrow-field-type f)))
                  (arrow:arrow-schema-fields (arrow:arrow-table-schema table))))
    (note "~:d rows in ~:d record batches (one per DuckDB data chunk, ~:d rows at most)"
          (arrow:arrow-table-num-rows table) (length batches)
          (reduce #'max batches :key #'arrow:arrow-record-batch-length :initial-value 0))
    (note "buffer kinds: ~{~a~^, ~}"
          (mapcar (lambda (name)
                    (format nil "~a ~(~s~)" name
                            (remove-duplicates
                             (mapcar (lambda (a) (sb:buffer-kind (arrow:arrow-array-data a)))
                                     (column-chunks table name)))))
                  (table-field-names table)))))

(defun gather-static (table name)
  "Column NAME of TABLE (fixed-width, no nulls) in one :static buffer, filled
by one memcpy per record batch. Release it."
  (let* ((chunks (column-chunks table name))
         (type (sb:buffer-element-type (arrow:arrow-array-data (first chunks))))
         (size (sb:element-size type))
         (n (reduce #'+ chunks :key #'arrow:arrow-array-length))
         (out (sb:make-buffer n :element-type type :kind :static)))
    (let ((dst (cffi:pointer-address (sb:buffer-pointer out)))
          (pos 0))
      (dolist (a chunks)
        (assert (zerop (arrow:arrow-array-null-count a)) () "column ~a has nulls" name)
        (sb:with-buffer (slice (chunk-buffer a))
          (let ((m (arrow:arrow-array-length a)))
            (sb:memcpy (cffi:make-pointer (+ dst (* pos size))) (sb:buffer-pointer slice) (* m size))
            (incf pos m)))))
    out))
