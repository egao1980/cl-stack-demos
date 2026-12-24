;;;; json-path 0.1.0: RFC 9535 JSONPath over the json-protocol mapping.
;;;; Every result with a known answer is checked: RUN-DEMOS returns NIL when
;;;; one differs or a section stops on an error.

(in-package #:harness-demos-json-path)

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

(defun show (query result)
  (let ((*print-pretty* nil))
    (out "  ~a~%    => ~s~%" query result))
  result)

(defun run-query (query document expected)
  (check (show query (jp:query query document)) expected query))

;;; The document ----------------------------------------------------------------

(defparameter *bookstore-text*
  "{\"store\": {
    \"book\": [
      {\"category\": \"reference\", \"author\": \"Nigel Rees\",
       \"title\": \"Sayings of the Century\", \"price\": 8.95},
      {\"category\": \"fiction\", \"author\": \"Evelyn Waugh\",
       \"title\": \"Sword of Honour\", \"price\": 12.99},
      {\"category\": \"fiction\", \"author\": \"Herman Melville\",
       \"title\": \"Moby Dick\", \"isbn\": \"0-553-21311-3\", \"price\": 8.99},
      {\"category\": \"fiction\", \"author\": \"J. R. R. Tolkien\",
       \"title\": \"The Lord of the Rings\", \"isbn\": \"0-395-19395-8\",
       \"price\": 22.99}],
    \"bicycle\": {\"color\": \"red\", \"price\": 399}}}"
  "The RFC 9535 section 1.5 example, as JSON text.")

(defun bookstore ()
  (let ((json:*json-backend* (json-backend-jzon:make-jzon-backend)))
    (json:decode *bookstore-text*)))

;;; Sections --------------------------------------------------------------------

(defun selectors (doc)
  (run-query "$.store.book[*].author" doc
             '("Nigel Rees" "Evelyn Waugh" "Herman Melville" "J. R. R. Tolkien"))
  ;; A hash table's members go by code point: "bicycle" before "book".
  (run-query "$..price" doc '(399 8.95d0 12.99d0 8.99d0 22.99d0))
  (run-query "$.store.book[-1].title" doc '("The Lord of the Rings"))
  (run-query "$.store.book[0:4:2].title" doc '("Sayings of the Century" "Moby Dick"))
  (run-query "$.store.book[?@.price < 10].title" doc
             '("Sayings of the Century" "Moby Dick"))
  (run-query "$.store.book[?@.isbn && @.price > 20].title" doc
             '("The Lord of the Rings"))
  (run-query "$.store.book[?!@.isbn].author" doc '("Nigel Rees" "Evelyn Waugh"))
  (run-query "$.store['bicycle', 'boat'].color" doc '("red")))

(defun normalized-paths (doc)
  (check (show "query-paths $..book[?@.isbn]"
               (jp:query-paths "$..book[?@.isbn]" doc))
         '("$['store']['book'][2]" "$['store']['book'][3]")
         "query-paths")
  (let ((nodes (jp:query-nodes "$.store.bicycle.*" doc)))
    (check (show "query-nodes $.store.bicycle.*" nodes)
           '(("$['store']['bicycle']['color']" . "red")
             ("$['store']['bicycle']['price']" . 399))
           "query-nodes"))
  ;; Values are the document's own objects, never copies.
  (let ((book (first (jp:query "$.store.book[0]" doc))))
    (check (show "(eq book (aref (gethash \"book\" store) 0))"
                 (eq book (aref (gethash "book" (gethash "store" doc)) 0)))
           t "identity"))
  ;; Names that need escaping in a normalized path.
  (check (show "query-paths $.* over {\"it's\": 1, \"tab\\tthere\": 2}"
               (jp:query-paths "$.*" (list (cons "it's" 1)
                                           (cons (format nil "tab~Cthere" #\Tab) 2))))
         '("$['it\\'s']" "$['tab\\tthere']")
         "escaped names"))

(defun functions (doc)
  (run-query "$.store.book[?length(@.title) > 15].title" doc
             '("Sayings of the Century" "The Lord of the Rings"))
  (run-query "$.store[?count(@.*) == 2].color" doc '("red"))
  ;; match is anchored at both ends, search is not.
  (run-query "$.store.book[?match(@.author, 'H.*')].author" doc '("Herman Melville"))
  (run-query "$.store.book[?search(@.author, 'R\\\\.')].author" doc
             '("J. R. R. Tolkien"))
  (run-query "$.store.book[?match(@.category, '\\\\p{Ll}+')].category" doc
             '("reference" "fiction" "fiction" "fiction"))
  (run-query "$.store.book[?value(@..isbn) == '0-553-21311-3'].title" doc
             '("Moby Dick"))
  ;; Not an I-Regexp (a back-reference): LogicalFalse, never an error.
  (run-query "$.store.book[?match(@.author, '(a)\\\\1')].author" doc '()))

(defun mapping ()
  ;; :null is null, NIL is false: JSONPath tells them apart.
  (let ((rows (list '(("id" . 1) ("flag" . :null))
                    '(("id" . 2) ("flag" . nil))
                    '(("id" . 3) ("flag" . t))
                    '(("id" . 4)))))
    (run-query "$[?@.flag == null].id" rows '(1))
    (run-query "$[?@.flag == false].id" rows '(2))
    (run-query "$[?@.flag].id" rows '(1 2 3)))
  ;; One compiled path, reused over an alist and a hash table.
  (let ((path (jp:compile-path "$.items[?@.qty >= 2].sku"))
        (table (make-hash-table :test 'equal)))
    (setf (gethash "items" table)
          (vector (let ((h (make-hash-table :test 'equal)))
                    (setf (gethash "sku" h) "B-2" (gethash "qty" h) 5)
                    h)))
    (out "  compiled: ~s~%" path)
    (check (show "alist" (jp:query path '(("items" . ((("sku" . "A-1") ("qty" . 1))
                                                     (("sku" . "A-2") ("qty" . 3)))))))
           '("A-2") "alist")
    (check (show "hash table" (jp:query path table)) '("B-2") "hash table")))

(defun compile-user-path (string)
  "Compile STRING, a query typed by a user. The caller may supply a path
of its own through USE-VALUE."
  (restart-case (jp:compile-path string)
    (use-value (path)
      :report "Use another JSONPath query."
      :interactive (lambda () (list (jp:compile-path (read-line))))
      path)))

(defun errors (doc)
  (let ((bad "$.store.book[?@.price <]"))
    (handler-case (jp:compile-path bad)
      (jp:json-path-syntax-error (c)
        (let ((pos (jp:json-path-syntax-error-position c)))
          (out "  ~a~%  ~a~%  ~a^~%" c bad (make-string pos :initial-element #\Space))
          (check (type-of c) 'jp:json-path-syntax-error "condition type")
          (check pos 23 "position")
          (check (jp:json-path-syntax-error-query c) bad "query slot")))))
  ;; Function well-typedness is checked at compile time too.
  (check (show "$[?length(@.*) > 1] is ill-typed"
               (handler-case (progn (jp:compile-path "$[?length(@.*) > 1]") :compiled)
                 (jp:json-path-syntax-error () :syntax-error)))
         :syntax-error "well-typedness")
  ;; The caller's USE-VALUE restart: a bad user query falls back to $..title.
  (let ((path (handler-bind ((jp:json-path-syntax-error
                               (lambda (c)
                                 (out "  handler: ~a -> use-value $..title~%" c)
                                 (use-value (jp:compile-path "$..title") c))))
                (compile-user-path "$..title["))))
    (check (show "query with the fallback" (jp:query path doc))
           '("Sayings of the Century" "Sword of Honour" "Moby Dick"
             "The Lord of the Rings")
           "use-value"))
  ;; A path that is neither a string nor a json-path.
  (check (show "(query 42 doc)"
               (handler-case (jp:query 42 doc) (type-error () :type-error)))
         :type-error "type-error"))

(defun run-demos ()
  "Run every section. True when every check agreed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (let ((doc (bookstore)))
    (section "1. Selectors on the RFC 9535 bookstore" (selectors doc))
    (section "2. Normalized paths and nodes" (normalized-paths doc))
    (section "3. Functions: length, count, match, search, value" (functions doc))
    (section "4. The json-protocol mapping: null, false, alists, hash tables" (mapping))
    (section "5. Errors: position, well-typedness, the caller's USE-VALUE" (errors doc)))
  (banner "Summary")
  (out "  ~d checks, ~d mismatches, ~d sections stopped~%"
       *checks* *mismatches* (length *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
