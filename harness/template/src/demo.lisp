;;;; A tour of template-backend-mustache 0.2.0 on template-protocol 0.4.0:
;;;; Mustache templates rendered through the template-protocol IR. Every
;;;; result with a known answer is checked: RUN-DEMOS returns NIL when one
;;;; differs or a section stops on an error.

(in-package #:harness-demos-template)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defun contains (string part label)
  (check (and (search part string) t) t (format nil "~a contains ~s" label part)))

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

;;; Data and templates ----------------------------------------------------------

(defun h (&rest keys-and-values)
  "A mapping (an EQUAL hash table) from alternating names and values."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (k v) on keys-and-values by #'cddr
          do (setf (gethash k table) v))
    table))

(defparameter *templates*
  '(("layout" . "<html><head><title>{{$title}}Shop{{/title}}</title></head>
<body>
{{$content}}nothing here{{/content}}
{{> footer}}
</body></html>
")
    ("footer" . "<footer>{{shop}} | open: {{open}} | closed: {{closed}}</footer>
")
    ("item" . "<li>{{name}} x{{qty}}{{#gift}} (gift){{/gift}}</li>
")
    ("order" . "{{<layout}}
{{$title}}Order {{id}}{{/title}}
{{$content}}
<h1>Order {{id}} for {{customer}}</h1>
<p>{{{note}}}</p>
<ul>
{{#items}}
  {{> item}}
{{/items}}
</ul>
{{^items}}<p>No items.</p>{{/items}}
{{#bold}}Total: {{total}}{{/bold}}
{{/content}}
{{/layout}}"))
  "Mustache sources by name, served by a string loader. ORDER extends
LAYOUT and overrides its two blocks; LAYOUT includes FOOTER; ORDER
includes ITEM once per list element.")

(defun make-env (&key (undefined :lenient) (templates *templates*))
  (tp:make-template-environment :syntax :mustache
                                :undefined undefined
                                :cache nil
                                :loader (tp:make-string-loader templates)))

(defun order-data (&key (items t))
  (h "shop" "Corner Shop" "open" t "closed" nil
     "id" 42 "customer" "Ann & <Bob>"
     "note" "<em>leave at the door</em>"
     "total" "12.50"
     "items" (if items
                 (vector (h "name" "Tea" "qty" 2 "gift" nil)
                         (h "name" "Cups \"blue\"" "qty" 1 "gift" t))
                 (vector))
     "bold" (lambda (text) (format nil "<strong>~a</strong>" text))))

(defun render-named (name data &key (env (make-env)) (mode :compile))
  (let ((tp:*template-compile-mode* mode))
    (tp:render-template (tp:get-template name :env env) data :env env)))

(defun render-source (source data &key (env (make-env)) (mode :compile))
  (let ((tp:*template-compile-mode* mode))
    (tp:render-template (tp:compile-template source :syntax :mustache :env env :name "inline")
                        data :env env)))

;;; 1. A page --------------------------------------------------------------------

(defun demo-page ()
  (out "Templates in the string loader: ~{~a~^, ~}~%" (mapcar #'car *templates*))
  (out "~%order:~%~a~%" (cdr (assoc "order" *templates* :test #'string=)))
  (let ((page (render-named "order" (order-data))))
    (out "~%Rendered (compiled):~%~a" page)
    (check (render-named "order" (order-data) :mode :interpret) page
           "interpreted = compiled")
    (contains page "<title>Order 42</title>" "block override {{$title}}")
    (contains page "Ann &amp; &lt;Bob&gt;" "{{customer}} escaped")
    (contains page "<p><em>leave at the door</em></p>" "{{{note}}} raw")
    (contains page "  <li>Tea x2</li>" "partial per list element, indented")
    (contains page "<li>Cups &quot;blue&quot; x1 (gift)</li>" "section on true")
    (contains page "<strong>Total: 12.50</strong>" "lambda result rendered as Mustache")
    (contains page "<footer>Corner Shop | open: true | closed: false</footer>"
              "partial of the parent, true / false")
    (check (search "nothing here" page) nil "layout's default block replaced")
    (check (search "No items." page) nil "inverted section skipped"))
  (let ((empty (render-named "order" (order-data :items nil))))
    (out "~%With an empty item list, the <ul> part:~%")
    (out "~a" (subseq empty (search "<ul>" empty) (search "<strong>" empty)))
    (contains empty "<p>No items.</p>" "inverted section on an empty list")))

;;; 2. true, false, null, missing --------------------------------------------

(defparameter +values-source+ "on={{on}} off={{off}} null=[{{none}}] missing=[{{missing}}] deep=[{{a.b.c}}]")

(defun demo-values ()
  (let ((data (h "on" t "off" nil "none" :null "a" (h "b" 1))))
    (out "Source: ~a~%Data:   on T, off NIL, none :NULL, a {b: 1}~%" +values-source+)
    (dolist (undefined '(:lenient :strict))
      (dolist (mode '(:compile :interpret))
        (let ((got (render-source +values-source+ data
                                  :env (make-env :undefined undefined) :mode mode)))
          (out "  ~(~9a ~9a~) ~a~%" undefined mode got)
          (check got "on=true off=false null=[] missing=[] deep=[]"
                 (format nil "values (~(~a, ~a~))" undefined mode))))))
  (out "~%TEMPLATE-VALUE-STRING: core default (no syntax) vs :mustache~%")
  (let ((mustache (tp:find-syntax :mustache)))
    (dolist (value (list t nil :null 3 "x"))
      (out "  ~8s ~8s ~8s~%" value
           (tp:template-value-string nil value)
           (tp:template-value-string mustache value)))
    (check (tp:template-value-string mustache t) "true" "mustache true")
    (check (tp:template-value-string mustache nil) "false" "mustache false")
    (check (tp:template-value-string nil t) "True" "core true (Jinja rule)")))

;;; 3. :undefined :strict ----------------------------------------------------

(defun demo-strict ()
  (out "The whole order page in an environment with :undefined :strict:~%")
  (let ((env (make-env :undefined :strict)))
    (check (render-named "order" (order-data) :env env)
           (render-named "order" (order-data))
           "strict page = lenient page")
    (out "  same output as :lenient, no TEMPLATE-UNDEFINED-ERROR~%")
    (out "A missing partial and a missing name under :strict: ~s~%"
         (check (render-source "[{{> nowhere}}][{{#nobody}}x{{/nobody}}][{{nobody}}]" (h)
                               :env env)
                "[][][]" "strict misses"))))

;;; 4. Lisp data: lists iterate, mappings push ------------------------------

(defun demo-data-model ()
  (let ((alist '(("name" . "Tea") ("qty" . 2)))
        (source "{{#x}}<{{name}}:{{qty}}>{{/x}}"))
    (out "Source: ~a~%" source)
    (let ((plain (render-source source (h "x" alist)))
          (dict (render-source source (h "x" (tp:template-dict alist))))
          (ns (render-source source (h "x" (tp:make-template-namespace (h "name" "Mug" "qty" 1))))))
      (out "  x = plain alist              -> ~s (a list: one pass per entry)~%" plain)
      (out "  x = (tp:template-dict alist) -> ~s (a mapping: pushed once)~%" dict)
      (out "  x = a template-namespace     -> ~s~%" ns)
      (check plain "<:><:>" "alist iterates")
      (check dict "<Tea:2>" "template-dict pushes")
      (check ns "<Mug:1>" "namespace pushes"))))

;;; 5. Failures --------------------------------------------------------------

(defun demo-failures ()
  (out "An unclosed section:~%")
  (handler-case (progn (tp:compile-template (format nil "<ul>~%{{#items}}<li>{{name}}</li>~%</ul>")
                                            :syntax :mustache :name "broken"
                                            :env (make-env))
                       (check :no-error :template-syntax-error "unclosed section signals"))
    (tp:template-syntax-error (e)
      (out "  ~s in ~s, line ~a: ~a~%" (type-of e) (tp:template-error-name e)
           (tp:template-error-line e) (tp:template-error-message e))
      (check (tp:template-error-line e) 2 "syntax error line")
      (check (tp:template-error-name e) "broken" "syntax error name")))
  (out "~%A template the loader does not have (TP:GET-TEMPLATE \"receipt\"):~%")
  (out "  ({{> receipt}} in Mustache renders \"\" by the spec; GET-TEMPLATE signals)~%")
  (let* ((env (make-env))
         (template
           (handler-bind ((tp:template-not-found
                            (lambda (c)
                              (out "  ~s for ~s; restarts: ~{~(~a~)~^, ~}~%" (type-of c)
                                   (tp:template-error-name c)
                                   (mapcar #'restart-name (compute-restarts c)))
                              (out "  invoking USE-VALUE with a Mustache source~%")
                              (use-value "Receipt for {{customer}}: {{#items}}{{name}} {{/items}}" c))))
             (tp:get-template "receipt" :env env))))
    (let ((got (tp:render-template template (order-data) :env env)))
      (out "  rendered: ~s~%" got)
      (check got "Receipt for Ann &amp; &lt;Bob&gt;: Tea Cups &quot;blue&quot; " "use-value source"))))

;;; Entry point ----------------------------------------------------------------

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 110))
    (format t "~&template-backend-mustache ~a on template-protocol ~a (~a ~a, ~a)~%"
            (version-of "template-backend-mustache") (version-of "template-protocol")
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. A page: partials, a list, a lambda, a parent with block overrides, escaping"
             (demo-page))
    (section "2. true, false, null and missing names" (demo-values))
    (section "3. An environment with :undefined :strict" (demo-strict))
    (section "4. Lisp data: lists iterate, mappings push" (demo-data-model))
    (section "5. Failures: TEMPLATE-SYNTAX-ERROR, TEMPLATE-NOT-FOUND + USE-VALUE" (demo-failures))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
