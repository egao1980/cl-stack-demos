(in-package #:harness-demos-data)

;;; Demo 8 -- arrow-protocol 0.7.0: a table that says what is in it. A title and
;;; the query are stored with the schema, a description with each field, the
;;; origin with the file. DuckDB reads the footer back as an outside check.

(defun described-table ()
  (arrow:make-table
   (arrow:make-arrow-schema
    (list (arrow:make-arrow-field :name "day" :type :date32
                                  :metadata '(("description" . "day of the reading, UTC")))
          (arrow:make-arrow-field :name "temp" :type :float64
                                  :metadata '(("description" . "mean air temperature") ("unit" . "°C"))))
    :metadata '(("title" . "Zürich, daily means")
                ("source" . "(select day (avg temp) from readings group by day)")))
   :columns (list (arrow:make-arrow-array :date32 '(20814 20815 20816))
                  (arrow:make-arrow-array :float64 '(1.5d0 :null -0.25d0)))))

(defun show-metadata (schema)
  (loop for (key . value) in (arrow:arrow-schema-metadata schema)
        do (say "schema  ~A = ~A" key value))
  (dolist (field (arrow:arrow-schema-fields schema))
    (loop for (key . value) in (arrow:arrow-field-metadata field)
          do (say "~7A ~A = ~A" (arrow:arrow-field-name field) key value))))

(defun same-metadata-p (a b)
  (flet ((all (schema)
           (cons (arrow:arrow-schema-metadata schema)
                 (mapcar #'arrow:arrow-field-metadata (arrow:arrow-schema-fields schema)))))
    (equal (all a) (all b))))

(defun demo-arrow-metadata ()
  (banner "Demo 8: arrow-protocol 0.7.0, metadata of a file, a schema and a field")
  (let* ((table (described-table))
         (schema (arrow:arrow-table-schema table))
         (origin '(("origin" . "station 7"))))
    (demo-step ("8a. what the table says about itself")
      (show-metadata schema))
    (demo-step ("8b. Parquet: read from the footer, no column decoded")
      (let ((octets (arrow:encode table :format :parquet :key-value-metadata origin)))
        (loop for (key . value) in (arrow:parquet-key-value-metadata octets)
              do (say "footer  ~A = ~A" key
                      (if (string= key "ARROW:schema")
                          (format nil "(~:D characters, the library's)" (length value))
                          value)))
        (check "schema and fields as written" (same-metadata-p schema (arrow:parquet-schema octets)))
        (check "one column read, its description kept"
               (equal "°C" (cdr (assoc "unit"
                                      (arrow:arrow-field-metadata
                                       (first (arrow:arrow-schema-fields
                                               (arrow:arrow-table-schema
                                                (arrow:decode-parquet octets :columns '("temp"))))))
                                      :test #'string=))))))
    (demo-step ("8c. DuckDB reads the same footer")
      (uiop:with-temporary-file (:pathname path :stream out :type "parquet" :element-type '(unsigned-byte 8))
        (write-sequence (arrow:encode table :format :parquet :key-value-metadata origin) out)
        :close-stream
        (ddb:with-database (db)
          (ddb:with-open-connection (c db)
            (ddb:with-result (r (ddb:query c (format nil "SELECT decode(key), decode(value) FROM parquet_kv_metadata('~A') WHERE decode(key) <> 'ARROW:schema' ORDER BY 1"
                                                     (uiop:native-namestring path))))
              (ddb:map-result-rows (lambda (row) (say "duckdb  ~A = ~A" (aref row 0) (aref row 1))) r))))))
    (demo-step ("8d. Arrow IPC file")
      (let ((octets (arrow:encode table :format :arrow :key-value-metadata origin)))
        (check "schema and fields as written"
               (same-metadata-p schema (arrow:arrow-table-schema (arrow:decode octets :format :arrow))))
        (check "origin, from the footer" (equal origin (arrow:ipc-key-value-metadata octets)))))
    (demo-step ("8e. a key the library writes itself is refused")
      (handler-case (arrow:encode table :format :parquet :key-value-metadata '(("ARROW:schema" . "mine")))
        (arrow:arrow-schema-error (e) (check (format nil "~A" e) t))))))

(defun demo-parquet-float16 ()
  (banner "Demo 9: arrow-protocol 0.8.0, float16 columns in Parquet")
  (let* ((values '(1.5f0 :null -2.0f0 65504.0f0 0.1f0))
         (table (arrow:make-table
                 (arrow:make-arrow-schema '(("weight" :float16)))
                 :columns (list (arrow:make-arrow-array :float16 values))))
         (octets (arrow:encode table :format :parquet :store-schema nil))
         (schema (arrow:parquet-schema octets)))
    (demo-step ("9a. written with the FLOAT16 logical type, read back from it")
      (check "the column is float16, with no ARROW:schema in the file"
             (equal '(:float16) (mapcar #'arrow:arrow-field-type (arrow:arrow-schema-fields schema))))
      (say "cells  ~{~A~^  ~}"
           (coerce (arrow:arrow-array-values (arrow:table-column (arrow:decode octets :format :parquet) "weight"))
                   'list)))
    (demo-step ("9b. DuckDB reads the same file")
      (uiop:with-temporary-file (:pathname path :stream out :type "parquet" :element-type '(unsigned-byte 8))
        (write-sequence octets out)
        :close-stream
        (ddb:with-database (db)
          (ddb:with-open-connection (c db)
            (ddb:with-result (r (ddb:query c (format nil "SELECT weight, typeof(weight) FROM '~A'"
                                                     (uiop:native-namestring path))))
              (ddb:map-result-rows (lambda (row) (say "duckdb  ~A  ~A" (aref row 0) (aref row 1))) r))))))))
