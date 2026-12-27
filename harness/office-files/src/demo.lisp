;;;; doc-extract-render-ooxml 0.3.0: one extracted-document, built in code,
;;;; rendered to XLSX and DOCX, read by openpyxl / python-docx and by
;;;; PARSE-DOCUMENT. Every result with a known answer is checked:
;;;; RUN-DEMOS returns NIL when one differs or a section stops on an error.

(in-package #:harness-demos-office-files)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun sha256-hex (octets)
  (string-downcase (stack-encoding:encode (crypto:digest octets :algorithm :sha256)
                                          :encoding :base16)))

;;; The document ----------------------------------------------------------------

(defun tx (text &rest attrs)
  (dx:make-text-block :text text :attrs attrs))

(defun para (text &key (kind :para) annotations)
  (dx:make-text-block :text text :kind kind :annotations annotations))

(defun span (start end kind &optional target)
  (dx:make-annotation-span :start start :end end :kind kind :target target))

(defun cell (row col content &key header)
  (dx:make-table-cell :row row :col col :header-p header
                      :content (list (if (stringp content) (tx content) content))))

(defun sales-table ()
  (dx:make-table-block
   :rows 4 :cols 5
   :cells
   (list (cell 0 0 "Region" :header t) (cell 0 1 "Units" :header t)
         (cell 0 2 "Share" :header t) (cell 0 3 "Booked" :header t)
         (cell 0 4 "Shipped" :header t)
         (cell 1 0 "North and the Northern Isles") (cell 1 1 (tx "120" :value-type :number :value 120))
         (cell 1 2 (tx "62.5%" :value-type :number :value 0.625d0 :number-format "0.0%"))
         (cell 1 3 (tx "2026-11-30" :value-type :date :value "2026-11-30"))
         (cell 1 4 (tx "TRUE" :value-type :boolean :value t))
         (cell 2 0 "South") (cell 2 1 (tx "72" :value-type :number :value 72))
         (cell 2 2 (tx "37.5%" :value-type :number :value 0.375d0 :number-format "0.0%"))
         (cell 2 3 (tx "2026-12-01 14:05:09" :value-type :datetime :value "2026-12-01T14:05:09"))
         (cell 2 4 (tx "FALSE" :value-type :boolean :value nil))
         (cell 3 0 "Code 007") (cell 3 1 (tx "007" :value-type :string)))))

(defun report ()
  "A short quarterly report: title, two heading levels, styled runs, a
bulleted list with a nested numbered list, a table with typed cells."
  (dx:make-extracted-document
   :metadata (dx:make-document-metadata :title "Q4 report" :authors '("Ada"))
   :blocks
   (list
    (para "Q4 report" :kind :title)
    (dx:make-section-block
     :title "Sales" :level 1
     :children
     (list
      (para "Units are up, mostly in the north."
            :annotations (list (span 10 12 :strong) (span 28 33 :emphasis)))
      (sales-table)
      (dx:make-section-block
       :title "Next steps" :level 2
       :children
       (list
        (dx:make-list-block
         :items (list (para "Restock the north")
                      (dx:make-list-block :ordered-p t
                                          :items (list (para "order") (para "ship")))
                      (para "Review prices")))))))
    (dx:make-section-block
     :title "Notes" :level 1
     :children (list (para "Figures are provisional."))))))

;;; 1. Render: sizes and SHA-256 -------------------------------------------------

(defvar *xlsx* nil)
(defvar *docx* nil)

(defun output-path (name)
  (asdf:system-relative-pathname "harness-demos-office-files" (format nil "output/~a" name)))

(defun write-octets (octets name)
  (let ((path (output-path name)))
    (ensure-directories-exist path)
    (with-open-file (o path :direction :output :element-type '(unsigned-byte 8)
                            :if-exists :supersede)
      (write-sequence octets o))
    path))

(defun section-render ()
  (setf *xlsx* (render:render-document (report) :xlsx)
        *docx* (render:render-document (report) :docx))
  (dolist (f (list (list "report.xlsx" *xlsx* :xlsx) (list "report.docx" *docx* :docx)))
    (destructuring-bind (name octets format) f
      (write-octets octets name)
      (let ((again (render:render-document (report) format)))
        (out "  ~a: ~:d bytes~%    run 1 sha256 ~a~%    run 2 sha256 ~a~%"
             name (length octets) (sha256-hex octets) (sha256-hex again))
        (check (sha256-hex again) (sha256-hex octets) (format nil "~a byte-stable" name))
        (check (list (aref octets 0) (aref octets 1)) '(80 75) (format nil "~a is a zip" name)))))
  (out "  (zip entries carry the fixed date *package-date*, so the bytes never change)~%"))

;;; 2. openpyxl and python-docx -----------------------------------------------------

(defun python-lines ()
  "Lines printed by python/read_office.py, or NIL when uv is missing."
  (let ((script (asdf:system-relative-pathname "harness-demos-office-files"
                                               "python/read_office.py")))
    (multiple-value-bind (code stdout stderr)
        (handler-case
            (proc:run (list "uv" "run" "--no-project" "--quiet"
                            "--with" "openpyxl" "--with" "python-docx"
                            "python" "-I" (uiop:native-namestring script)
                            (uiop:native-namestring (output-path "report.xlsx"))
                            (uiop:native-namestring (output-path "report.docx")))
                      :input nil :output :string :error-output :string :timeout 300)
          (error () (values -1 "" "uv not found")))
      (if (zerop code)
          (uiop:split-string (string-right-trim '(#\Newline) stdout) :separator '(#\Newline))
          (progn (out "  python run failed (~d): ~a~%" code stderr) nil)))))

(defun section-python ()
  (let ((lines (python-lines)))
    (dolist (l lines) (out "  ~a~%" l))
    (flet ((has (text label)
             (check (and (find-if (lambda (l) (search text l)) lines) t) t label)))
      (has "sheet 'Sales' state=visible dims=A1:E4" "one sheet named after the section")
      (has "B2 int 120 fmt='General'" "general number")
      (has "C2 float 0.625 fmt='0.0%'" "percent number")
      (has "D2 datetime datetime.datetime(2026, 11, 30, 0, 0) fmt='yyyy-mm-dd'" "date")
      (has "D3 datetime datetime.datetime(2026, 12, 1, 14, 5, 9)" "datetime")
      (has "E2 bool True" "boolean")
      (has "A4 str 'Code 007'" "string kept")
      (has "B4 str '007'" ":value-type :string")
      (has "A1 str 'Region' fmt='General' bold" "header bold")
      (has "column widths {'A': 30" "column A width from its longest text")
      (has "Title          'Q4 report'" "title style")
      (has "Heading 1      'Sales'" "heading 1")
      (has "Heading 2      'Next steps'" "heading 2")
      (has "List Bullet    'Restock the north'" "bullet list")
      (has "List Number 2  'order'" "nested numbered list")
      (has "runs up[b] north[i]" "bold and italic runs")
      (has "table Table Grid, 4 rows" "docx table"))))

;;; 3. parse-document reads the files back ------------------------------------------

(defun walk (blocks fn &optional (depth 0))
  (dolist (b blocks)
    (funcall fn b depth)
    (typecase b
      (dx:section (walk (dx:section-children b) fn (1+ depth)))
      (dx:list-block (walk (dx:list-block-items b) fn (1+ depth))))))

(defun section-parse ()
  (let* ((xdoc (render:parse-document *xlsx* :xlsx))
         (table (find-if (lambda (b) (typep b 'dx:table-block))
                         (dx:section-children (first (dx:extracted-document-blocks xdoc))))))
    (out "  report.xlsx: title ~s, sections ~s~%"
         (dx:document-metadata-title (dx:extracted-document-metadata xdoc))
         (mapcar #'dx:section-title (dx:extracted-document-blocks xdoc)))
    (dolist (rc '((1 0) (1 1) (1 2) (1 3) (1 4) (2 3) (3 1)))
      (let* ((c (find-if (lambda (c) (and (= (first rc) (dx:table-cell-row c))
                                          (= (second rc) (dx:table-cell-col c))))
                         (dx:table-block-cells table)))
             (b (first (dx:table-cell-content c))))
        (out "    cell ~a: ~s ~s~%" rc (dx:block-plain-text b) (dx:block-attrs b))))
    (out "    (booleans and General numbers come back as text with no attrs, and :date as~%     ~
           :datetime: open issue egao1980/doc-extract-protocol#14 covers the first two)~%")
    (check (mapcar #'dx:section-title (dx:extracted-document-blocks xdoc)) '("Sales")
           "xlsx sections")
    (check (getf (dx:block-attrs (first (dx:table-cell-content
                                         (find-if (lambda (c) (and (= 1 (dx:table-cell-row c))
                                                                   (= 2 (dx:table-cell-col c))))
                                                  (dx:table-block-cells table)))))
                 :value)
           0.625d0 "percent cell value read back"))
  (let ((ddoc (render:parse-document *docx* :docx))
        (seen '()))
    (out "~%  report.docx: title ~s~%"
         (dx:document-metadata-title (dx:extracted-document-metadata ddoc)))
    (walk (dx:extracted-document-blocks ddoc)
          (lambda (b depth)
            (let ((line (typecase b
                          (dx:section (format nil "section ~d ~s" (dx:section-level b)
                                              (dx:section-title b)))
                          (dx:list-block (format nil "list ~:[bulleted~;numbered~]"
                                                 (dx:list-block-ordered-p b)))
                          (dx:table-block (format nil "table ~dx~d" (dx:table-block-rows b)
                                                  (dx:table-block-cols b)))
                          (t (format nil "~(~a~) ~s" (if (typep b (quote dx:text-block)) (dx:text-block-kind b) (type-of b))
                                     (dx:block-plain-text b))))))
              (push line seen)
              (out "    ~a~a~%" (make-string (* 2 depth) :initial-element #\Space) line))))
    (setf seen (reverse seen))
    (check (remove-if-not (lambda (l) (search "section" l)) seen)
           '("section 1 \"Sales\"" "section 2 \"Next steps\"" "section 1 \"Notes\"")
           "docx sections")
    (check (count-if (lambda (l) (search "list " l)) seen) 2 "docx lists")
    (check (and (member "table 4x5" seen :test #'equal) t) t "docx table")))

;;; Run ---------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "~&doc-extract-render-ooxml ~a (~a ~a, ~a)~%" (version-of "doc-extract-render-ooxml")
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (section "1. Render one document to XLSX and DOCX" (section-render))
  (section "2. openpyxl and python-docx read the files" (section-python))
  (section "3. parse-document reads them back" (section-parse))
  (banner "LibreOffice")
  (out "  Not installed here: the headless soffice check is skipped. The library's~%")
  (out "  own tests run it when soffice is present.~%")
  (out "~%~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
