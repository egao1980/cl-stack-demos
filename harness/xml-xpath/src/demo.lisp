;;;; xml-protocol 0.3.1's XPath 1.0 over a namespaced
;;;; book catalogue, side by side with lxml. Every result with a known answer
;;;; is checked: RUN-DEMOS returns NIL when one differs or a section stops
;;;; on an error.

(in-package #:harness-demos-xml-xpath)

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

;;; The catalogue -------------------------------------------------------------

(defparameter *catalog*
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<catalog xmlns=\"urn:books\"
         xmlns:dc=\"http://purl.org/dc/elements/1.1/\"
         xmlns:p=\"urn:price\">
  <book id=\"b1\" lang=\"en\">
    <dc:title>Practical Common Lisp</dc:title>
    <dc:creator>Peter Seibel</dc:creator>
    <p:price currency=\"EUR\">39.99</p:price>
    <year>2005</year>
  </book>
  <book id=\"b2\" lang=\"en\">
    <dc:title>On Lisp</dc:title>
    <dc:creator>Paul Graham</dc:creator>
    <p:price currency=\"USD\">0</p:price>
    <year>1993</year>
  </book>
  <book id=\"b3\" lang=\"ja\">
    <dc:title>実践Common Lisp</dc:title>
    <dc:creator>Peter Seibel</dc:creator>
    <p:price currency=\"JPY\">4800</p:price>
    <year>2008</year>
  </book>
  <book id=\"b4\" lang=\"en\">
    <dc:title>Let Over Lambda</dc:title>
    <dc:creator>Doug Hoyte</dc:creator>
    <p:price currency=\"USD\">40</p:price>
    <year>2008</year>
  </book>
</catalog>
")

(defparameter *ns*
  '(("b" . "urn:books")
    ("dc" . "http://purl.org/dc/elements/1.1/")
    ("p" . "urn:price"))
  "XPath 1.0 has no default namespace: the catalogue's urn:books needs a prefix.")

(defparameter *vars* '(("since" . 2000) ("lang" . "en")))

(defun node-text (node)
  (cond ((xml:xml-element-p node) (xml:xml-element-text node))
        ((xml:xml-attribute-p node) (xml:xml-attribute-value node))
        ((xml:xml-text-p node) (xml:xml-text-data node))
        (t (princ-to-string node))))

(defun texts (nodes) (mapcar #'node-text nodes))

(defun number-text (x)
  "X as Python's repr prints a float."
  (let ((*read-default-float-format* 'double-float))
    (prin1-to-string x)))

(defun show (value type)
  "One line in the format of python/lxml_check.py."
  (ecase type
    (:node-set (format nil "nodes: ~{~a~^ | ~}" (texts value)))
    (:string (format nil "string: ~a" value))
    (:number (format nil "number: ~a" (number-text value)))
    (:boolean (format nil "boolean: ~:[false~;true~]" value))))

(defun value (expr doc &rest keys)
  (apply #'xml:xpath-value expr doc :namespaces *ns* :variables *vars* keys))

;;; Sections -------------------------------------------------------------------

(defun section-select (doc)
  (let ((root (xml:document-root-element doc)))
    (out "  root: {~a}~a, ~d namespace decls~%"
         (xml:xml-element-namespace-uri root) (xml:xml-element-local-name root)
         (length (xml:xml-element-namespace-decls root)))
    (out "  prefixes passed: ~{~a~^, ~}~%~%"
         (mapcar (lambda (c) (format nil "~a=~a" (car c) (cdr c))) *ns*)))
  (flet ((sel (label expr expected &rest keys)
           (let ((got (texts (apply #'xml:xpath-select expr doc :namespaces *ns* keys))))
             (out "  ~a~%    ~a~%    -> ~s~%" label expr got)
             (check got expected expr))))
    (sel "no prefix: XPath 1.0 has no default namespace, so nothing matches"
         "//book" '())
    (sel "predicate on a child"
         "//b:book[b:year > 2000]/dc:title"
         '("Practical Common Lisp" "実践Common Lisp" "Let Over Lambda"))
    (sel "following:: from the second book (document order)"
         "//b:book[@id='b2']/following::dc:title"
         '("実践Common Lisp" "Let Over Lambda"))
    (sel "preceding-sibling:: and an attribute"
         "//b:book[@id='b3']/preceding-sibling::b:book/@id"
         '("b1" "b2"))
    (sel "variables $since and $lang"
         "//b:book[b:year >= $since and @lang = $lang]/dc:title"
         '("Practical Common Lisp" "Let Over Lambda")
         :variables *vars*)
    (sel "a node-set variable"
         "$picked/dc:creator"
         '("Paul Graham")
         :variables (list (cons "picked" (xml:xpath-select "//b:book[@id='b2']" doc
                                                           :namespaces *ns*))))))

(defparameter *value-cases*
  ;; expr, :as, expected line
  '(("count(//b:book)" nil "number: 4.0")
    ("string(//b:book[last()]/dc:creator)" nil "string: Doug Hoyte")
    ("boolean(//p:price[@currency='JPY'])" nil "boolean: true")
    ("boolean(//p:price[@currency='GBP'])" nil "boolean: false")
    ("sum(//p:price[@currency='USD'])" nil "number: 40.0")
    ("//b:book[1]/b:year" :number "number: 2005.0")
    ("//b:book/@id" :string "string: b1")
    ("count(//dc:creator[. = 'Peter Seibel']) = 2" nil "boolean: true")
    ("concat(//b:book[@lang='ja']/dc:title, ' (', //b:book[@lang='ja']/b:year, ')')" nil
     "string: 実践Common Lisp (2008)")
    ("//b:book[p:price = 0]" :boolean "boolean: true")))

(defun section-value (doc)
  (loop for (expr as expected) in *value-cases*
        do (multiple-value-bind (v type) (value expr doc :as as)
             (out "  ~a~@[ :as ~(~s~)~]~%    -> ~s  ~(~s~)~%" expr as v type)
             (check (show v type) expected expr)))
  (let ((compiled (xml:xpath-compile "//b:book[b:year = $y]/dc:title" :namespaces *ns*)))
    (out "~%  compiled once: ~a~%" (xml:xpath-expression-source compiled))
    (dolist (y '(1993 2005 2008))
      (let ((got (texts (xml:xpath-select compiled doc :variables (list (cons "y" y))))))
        (out "    $y = ~d -> ~s~%" y got)
        (check (length got) (if (= y 2008) 2 1) (format nil "compiled $y=~d" y))))))

(defun section-restarts (doc)
  (handler-case (xml:xpath-select "//x:book" doc :namespaces *ns*)
    (xml:xpath-unbound-prefix (e)
      (out "  //x:book -> ~(~a~): ~a (prefix ~s)~%" (type-of e) e (xml:xpath-error-prefix e))))
  (let ((got (handler-bind ((xml:xpath-unbound-prefix
                              (lambda (c)
                                (out "    handler: prefix ~s -> use-value \"urn:books\"~%"
                                     (xml:xpath-error-prefix c))
                                (use-value "urn:books" c))))
               (xml:xpath-select "//x:book/@id" doc :namespaces *ns*))))
    (out "    -> ~s~%" (texts got))
    (check (texts got) '("b1" "b2" "b3" "b4") "use-value prefix"))
  ;; x: used twice in one expression: one signal (xml-protocol#20).
  (let* ((calls 0)
         (got (handler-bind ((xml:xpath-unbound-prefix
                               (lambda (c) (incf calls) (use-value "urn:books" c))))
                (xml:xpath-value "count(//x:book | //x:book/self::x:book)" doc
                                 :namespaces *ns*))))
    (out "  count(//x:book | //x:book/self::x:book) -> ~s; prefix handler ran ~d time~:p~%"
         got calls)
    (check (list got calls) '(4d0 1) "unbound prefix used twice, signalled once"))
  (let* ((calls 0)
         (got (handler-bind ((xml:xpath-unbound-variable
                              (lambda (c)
                                (out "  $currency unbound: handler -> use-value \"USD\" (name ~s)~%"
                                     (xml:xpath-error-name c))
                                (incf calls)
                                (use-value "USD" c))))
               (xml:xpath-value "count(//p:price[@currency = $currency])" doc
                                :namespaces *ns*))))
    (out "    count(//p:price[@currency = $currency]) -> ~s~%" got)
    (out "    the handler ran ~d time~:p for 4 p:price nodes (xml-protocol#20, fixed in 0.3.1)~%"
         calls)
    (check (list got calls) '(2d0 1) "use-value variable, signalled once"))
  (let* ((vars (make-hash-table :test 'equal))
         (expr "count(//p:price[@currency = $currency])")
         (calls 0)
         (got (handler-bind ((xml:xpath-unbound-variable
                               (lambda (c)
                                 (incf calls)
                                 (out "  free variables: ~s~%"
                                      (xml:xpath-expression-variables
                                       (xml:xpath-compile expr :namespaces *ns*)))
                                 (out "  $~a unbound, :variables is an EQUAL hash table: ~
                                       handler -> store-value \"EUR\"~%"
                                      (xml:xpath-error-name c))
                                 (store-value "EUR" c))))
                (xml:xpath-value expr doc :namespaces *ns* :variables vars))))
    (out "    ~a -> ~s (handler ran ~d time~:p)~%" expr got calls)
    (out "    table now: ~s~%" (table-alist vars))
    (check (list got calls (gethash "currency" vars)) '(1d0 1 "EUR") "store-value")
    (let ((again (xml:xpath-value expr doc :namespaces *ns* :variables vars)))
      (out "    second run, same table, no handler -> ~s~%" again)
      (check again 1d0 "store-value persists")))
  (dolist (bad '("//b:book[" "nosuch(1)" "count(//b:book)"))
    (handler-case (progn (xml:xpath-select bad doc :namespaces *ns*)
                         (check :no-error :error bad))
      (xml:xpath-error (e)
        (out "  ~a -> ~(~a~)~%" bad (type-of e))
        (check t t bad)))))

(defun table-alist (table)
  "TABLE's entries as an alist, keys sorted."
  (sort (loop for k being the hash-keys of table using (hash-value v) collect (cons k v))
        #'string< :key #'car))

(defun tmp-file (name)
  (merge-pathnames (format nil "~d-~a" (random 1000000) name) (uiop:temporary-directory)))

(defun lxml-lines (exprs)
  "(values header result-lines) from python/lxml_check.py, or NIL without uv."
  (let ((xml (tmp-file "catalog.xml"))
        (script (asdf:system-relative-pathname "harness-demos-xml-xpath"
                                               "python/lxml_check.py")))
    (with-open-file (o xml :direction :output :external-format :utf-8)
      (write-string *catalog* o))
    (unwind-protect
         (multiple-value-bind (code stdout stderr)
             (handler-case
                 (proc:run (list* "uv" "run" "--no-project" "--quiet" "--with" "lxml"
                                  "python" "-I" (uiop:native-namestring script)
                                  (uiop:native-namestring xml) exprs)
                           :input nil :output :string :error-output :string :timeout 300)
               (error () (values -1 "" "uv not found")))
           (if (zerop code)
               (let ((ls (uiop:split-string (string-right-trim '(#\Newline) stdout)
                                            :separator '(#\Newline))))
                 (values (first ls) (rest ls)))
               (progn (out "  lxml run failed (~d): ~a~%" code stderr) nil)))
      (uiop:delete-file-if-exists xml))))

(defparameter *lxml-exprs*
  '("//b:book[b:year > 2000]/dc:title"
    "//b:book[@id='b2']/following::dc:title"
    "//b:book[b:year >= $since and @lang = $lang]/dc:title"
    "count(//b:book)"
    "string(//b:book[last()]/dc:creator)"
    "boolean(//p:price[@currency='JPY'])"
    "sum(//p:price)"
    "number(//p:price[@currency='EUR']) * 3"
    "0.1 + 0.2"
    "string(0.1 + 0.2)"
    "string(1 div 3)"
    "string(sum(//p:price))"))

(defun section-lxml (doc)
  (multiple-value-bind (header lines) (lxml-lines *lxml-exprs*)
    (when header
      (out "  ~a (uv run --with lxml)~%~%" header)
      (let ((agree 0))
        (loop for expr in *lxml-exprs*
              for theirs in lines
              for ours = (multiple-value-call #'show (value expr doc))
              for same = (string= ours theirs)
              do (when same (incf agree))
                 (out "  ~a~%    xml-protocol ~a~%    lxml         ~a~:[   <- differs~;~]~%"
                      expr ours theirs same))
        (out "~%  ~d of ~d agree~%" agree (length *lxml-exprs*))
        (check agree (- (length *lxml-exprs*) 2) "lxml agreement")))))

(defun section-float (doc)
  (out "  XPath 1.0 section 4.2: string() of a number is its decimal form with as~%")
  (out "  many digits as tell the double apart. libxml2 formats with 15 digits.~%~%")
  (dolist (expr '("string(0.1 + 0.2)" "string(1 div 3)" "string(2 div 3)"
                  "string(1 div 0)" "string(0 div 0)" "string(-0)" "string(1e0)" "string(1.0)"
                  "string(100000000000000000000)"))
    (handler-case
        (let ((v (value expr doc)))
          (out "  ~32a -> ~s~%" expr v))
      (xml:xpath-error (e) (out "  ~32a -> ~(~a~)~%" expr (type-of e)))))
  (check (value "string(0.1 + 0.2)" doc) "0.30000000000000004" "spec digits")
  (out "~%  in lxml-parity: \"0.3\" (libxml2) vs \"0.30000000000000004\" (spec),~%")
  (out "  one of the 13 recorded departures.~%"))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "xml-protocol ~a + xml-backend-native 0.1.2 (~a ~a, ~a): XPath 1.0~%"
       (asdf:component-version (asdf:find-system "xml-protocol")) (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (let ((doc (xml:decode *catalog*)))
    (section "1. xpath-select: namespaces, predicates, axes, variables" (section-select doc))
    (section "2. xpath-value: count, string, boolean, sum, :as" (section-value doc))
    (section "3. Restarts: unbound prefix and variable" (section-restarts doc))
    (section "4. The same expressions through lxml" (section-lxml doc))
    (section "5. string(0.1 + 0.2): the XPath 1.0 text vs libxml2" (section-float doc)))
  (banner "Parity")
  (out "  xml-protocol's own tests: tests/xpath-parity.sexp, 451 cases recorded from~%")
  (out "  lxml (tests/gen-xpath-parity.py). 438 agree; 13 follow the XPath 1.0 text~%")
  (out "  where libxml2 departs (number formatting, attribute following::,~%")
  (out "  xmlns=\"\", top-level position()).~%")
  (out "~%~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
