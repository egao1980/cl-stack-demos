;;;; A tour of template-backend-jinja 0.6.0 on template-protocol 0.7.0:
;;;; Jinja template inheritance, include and imports. Expected outputs were
;;;; recorded once with Jinja 3.1.6 (SandboxedEnvironment + DictLoader over
;;;; the same templates). RUN-DEMOS returns NIL when a result differs or a
;;;; section stops on an error.

(in-package #:harness-demos-template-jinja)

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

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

;;; Data and templates ----------------------------------------------------------

(defun h (&rest keys-and-values)
  "A mapping (an EQUAL hash table) from alternating names and values."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (k v) on keys-and-values by #'cddr
          do (setf (gethash k table) v))
    table))

(defparameter *templates*
  '(("base.html" . "<html>
<head><title>{% block title %}Shop{% endblock %}</title></head>
<body>
{% include 'nav.html' %}
<h1>{{ self.title() }}</h1>
{% block content %}nothing here{% endblock %}
{% include ['promo.html', 'footer.html'] %}
{% include 'analytics.html' ignore missing %}
</body>
</html>
")
    ("nav.html" . "<nav>{% for link in links %}<a href=\"{{ link.url }}\">{{ link.label }}</a>{% if not loop.last %} | {% endif %}{% endfor %}</nav>")
    ("footer.html" . "<footer>{{ shop }} | {{ items | length }} items</footer>")
    ("card.html" . "  <li>{{ loop_index }}. {{ item.name }} x{{ item.qty }}{% if item.gift %} (gift){% endif %}</li>
")
    ("order.html" . "{% extends 'base.html' %}
{% set shop = 'Corner Shop' %}
{% block title %}Order {{ id }} - {{ super() }}{% endblock %}
{% block content %}
<ul>
{% for item in items %}{% set loop_index = loop.index %}{% include 'card.html' %}{% endfor %}
</ul>
{% endblock %}
"))
  "Jinja sources by name. ORDER.HTML extends BASE.HTML: it overrides the
title (calling super()) and the content block, and sets SHOP at the top
level, which the parent's footer sees. BASE.HTML includes the nav, repeats
the title with self.title(), includes the first of promo.html / footer.html
that exists, and analytics.html only if it exists. The content includes
CARD.HTML once per item; the include sees the loop's variables.")

(defun context ()
  (h "id" 42
     "items" (vector (h "name" "Tea" "qty" 2 "gift" nil)
                     (h "name" "Cups" "qty" 4 "gift" t))
     "links" (vector (h "url" "/" "label" "Home")
                     (h "url" "/orders" "label" "Orders"))))

(defun make-env (&optional (templates *templates*))
  (j:make-jinja-environment :cache nil :loader (tp:make-string-loader templates)))

(defun render (source &key (templates *templates*) (mode :compile) (data (context)))
  "Render SOURCE (a string, or the name of a template in TEMPLATES) in MODE."
  (let* ((tp:*template-compile-mode* mode)
         (named (assoc source templates :test #'string=))
         (env (make-env templates)))
    (tp:render-template (if named
                            (tp:get-template source :env env)
                            (tp:compile-template source :env env))
                        data)))

(defparameter +jinja-order+
  "<html>
<head><title>Order 42 - Shop</title></head>
<body>
<nav><a href=\"/\">Home</a> | <a href=\"/orders\">Orders</a></nav>
<h1>Order 42 - Shop</h1>

<ul>
  <li>1. Tea x2</li>  <li>2. Cups x4 (gift)</li>
</ul>

<footer>Corner Shop | 2 items</footer>

</body>
</html>"
  "Jinja 3.1.6's rendering of order.html over (CONTEXT).")

(defparameter +jinja-order-promo+
  "<html>
<head><title>Order 42 - Shop</title></head>
<body>
<nav><a href=\"/\">Home</a> | <a href=\"/orders\">Orders</a></nav>
<h1>Order 42 - Shop</h1>

<ul>
  <li>1. Tea x2</li>  <li>2. Cups x4 (gift)</li>
</ul>

<aside>10% off</aside>

</body>
</html>"
  "The same with promo.html in the loader: the list include takes it first.")

;;; Sections ----------------------------------------------------------------------

(defun demo-page ()
  (let ((compiled (render "order.html"))
        (interpreted (render "order.html" :mode :interpret)))
    (out "order.html (compiled):~%~a~%" compiled)
    (check compiled +jinja-order+ "order.html = Jinja 3.1.6")
    (check interpreted compiled "interpreted = compiled")
    (out "~%Same as Jinja 3.1.6: ~a; interpreted = compiled: ~a~%"
         (equal compiled +jinja-order+) (equal interpreted compiled))
    (out "~%IR of order.html (positions dropped):~%")
    (let ((*print-right-margin* 100))
      (pprint (remove-positions (tp:parse-template :jinja (cdr (assoc "order.html" *templates*
                                                                        :test #'string=))
                                                   :name "order.html"))))
    (terpri)))

(defun remove-positions (x)
  (if (consp x)
      (mapcar #'remove-positions
              (remove-if (lambda (e) (and (consp e) (eq (car e) :at))) x))
      x))

(defun demo-fallback ()
  (let* ((templates (acons "promo.html" "<aside>10% off</aside>" *templates*))
         (page (render "order.html" :templates templates)))
    (out "With promo.html in the loader, {% include ['promo.html', 'footer.html'] %} takes it:~%~a~%"
         (subseq page (search "<aside>" page)))
    (check page +jinja-order-promo+ "order.html with promo = Jinja 3.1.6")))

(defun show-condition (c)
  (out "  signalled ~s: ~a~%" (type-of c) c))

(defun demo-failures ()
  (out "a) {% include 'sidebar.html' %} with no such template, USE-VALUE a source:~%")
  (let ((page (handler-bind ((tp:template-not-found
                               (lambda (c)
                                 (show-condition c)
                                 (use-value "<aside>{{ shop }} sidebar</aside>" c))))
                (render "a{% include 'sidebar.html' %}b" :data (h "shop" "Corner Shop")))))
    (out "  => ~s~%" page)
    (check page "a<aside>Corner Shop sidebar</aside>b" "use-value"))
  (out "~%b) the same, CONTINUE (render nothing):~%")
  (let ((page (handler-bind ((tp:template-not-found (lambda (c) (show-condition c) (continue c))))
                (render "a{% include 'sidebar.html' %}b"))))
    (out "  => ~s~%" page)
    (check page "ab" "continue"))
  (out "~%c) without a handler (Jinja: TemplateNotFound: sidebar.html):~%")
  (handler-case (render "a{% include 'sidebar.html' %}b")
    (tp:template-not-found (c) (show-condition c)
      (check (tp:template-error-name c) "sidebar.html" "not-found name")))
  (out "~%d) {% extends 'missing.html' %}, USE-VALUE a parent source:~%")
  (let ((page (handler-bind ((tp:template-not-found
                               (lambda (c) (show-condition c)
                                 (use-value "[{% block b %}parent{% endblock %}]" c))))
                (render "{% extends 'missing.html' %}{% block b %}child{% endblock %}"))))
    (out "  => ~s~%" page)
    (check page "[child]" "extends use-value"))
  (out "~%e) a block defined twice (Jinja: TemplateAssertionError at line 2):~%")
  (handler-case (render (format nil "{% block a %}{% endblock %}~%{% block a %}{% endblock %}"))
    (tp:template-syntax-error (c) (show-condition c)
      (check (tp:template-error-line c) 2 "line")))
  (out "~%f) a template that includes itself stops at :include-depth 64:~%")
  (handler-case (render "{% include 'loop.html' %}"
                        :templates '(("loop.html" . "x{% include 'loop.html' %}")))
    (tp:template-limit-exceeded (c) (show-condition c)
      (check (list (tp:template-error-limit c) (tp:template-error-limit-value c))
             '(:include-depth 64) "limit"))))

;;; Imports and macro values (template-backend-jinja 0.4.0) ------------------------

(defparameter *import-templates*
  '(("base.html" . "<title>{% block title %}Shop{% endblock %}</title>
{% block content %}{% endblock %}
")
    ("forms.html" . "{% macro input(name, value='', type='text') %}<input type=\"{{ type }}\" name=\"{{ name }}\" value=\"{{ value }}\">{% endmacro %}
{% macro field(label) %}<label>{{ label }} {{ caller() }}</label>{% endmacro %}
{% macro fieldset(legend) %}<fieldset><legend>{{ legend }}</legend>
{{ caller() }}</fieldset>{% endmacro %}
{% set version = '2' %}{% set _token = 'secret' %}")
    ("user.html" . "{% extends layout %}
{% import 'forms.html' as forms %}
{% from 'forms.html' import input as i, field %}
{% macro row(widget, name) %}  <p>{{ widget(name, user[name]) }}</p>
{% endmacro %}
{% block title %}Edit {{ user.name }} (forms v{{ forms.version }}){% endblock %}
{% block content %}{% call forms.fieldset('Account') %}
{% for name in ['name', 'email'] %}{{ row(i, name) }}{% endfor %}{% call field('Admin') %}{{ forms.input('admin', type='checkbox') }}{% endcall %}
{% endcall %}
{% endblock %}"))
  "FORMS.HTML is a macro library. USER.HTML extends the layout named by the
render data, imports the library as a module (forms.fieldset, forms.input,
forms.version) and by from-import (input as i, field), passes the imported
macro I to its own ROW macro as a value, and fills call blocks.")

(defparameter +jinja-user+
  "<title>Edit Ann (forms v2)</title>
<fieldset><legend>Account</legend>

  <p><input type=\"text\" name=\"name\" value=\"Ann\"></p>
  <p><input type=\"text\" name=\"email\" value=\"ann@example.org\"></p>
<label>Admin <input type=\"checkbox\" name=\"admin\" value=\"\"></label>
</fieldset>
"
  "Jinja 3.1.6's rendering of user.html with layout = base.html.")

(defun user-data ()
  (h "layout" "base.html" "user" (h "name" "Ann" "email" "ann@example.org")))

(defun demo-imports ()
  (let ((compiled (render "user.html" :templates *import-templates* :data (user-data)))
        (interpreted (render "user.html" :templates *import-templates* :data (user-data)
                                         :mode :interpret)))
    (out "user.html (compiled):~%~a~%" compiled)
    (check compiled +jinja-user+ "user.html = Jinja 3.1.6")
    (check interpreted compiled "interpreted = compiled")
    (out "Same as Jinja 3.1.6: ~a; interpreted = compiled: ~a~%"
         (equal compiled +jinja-user+) (equal interpreted compiled))
    (out "~%IR of the import tags and a module call (positions dropped):~%")
    (let ((*print-right-margin* 100))
      (pprint (subseq (remove-positions
                       (tp:parse-template :jinja (cdr (assoc "user.html" *import-templates*
                                                             :test #'string=))
                                          :name "user.html"))
                      2)))
    (terpri)
    (let ((private (render "{% import 'forms.html' as f %}[{{ f._token is defined }}][{{ f.nope is defined }}]"
                           :templates *import-templates*)))
      (out "~%Private (_token) and missing names are not exported: ~a~%" private)
      (check private "[False][False]" "exports = Jinja 3.1.6"))))

(defun demo-import-failures ()
  (out "~%g) {% import 'widgets.html' as w %} with no such template, USE-VALUE a source:~%")
  (let ((page (handler-bind ((tp:template-not-found
                               (lambda (c)
                                 (show-condition c)
                                 (use-value "{% macro badge(t) %}<b>{{ t }}</b>{% endmacro %}" c))))
                (render "{% import 'widgets.html' as w %}{{ w.badge('new') }}"
                        :templates *import-templates*))))
    (out "  => ~s~%" page)
    (check page "<b>new</b>" "import use-value"))
  (out "~%h) the same, CONTINUE (the module is undefined; the page tests for it):~%")
  (let ((page (handler-bind ((tp:template-not-found (lambda (c) (show-condition c) (continue c))))
                (render "{% import 'widgets.html' as w %}{% if w is defined %}{{ w.badge('new') }}{% else %}(no widgets){% endif %}"
                        :templates *import-templates*))))
    (out "  => ~s~%" page)
    (check page "(no widgets)" "import continue"))
  (out "~%i) from-import of a private name (Jinja: TemplateAssertionError):~%")
  (handler-case (render "{% from 'forms.html' import _token %}" :templates *import-templates*)
    (tp:template-syntax-error (c) (show-condition c)
      (check (tp:template-error-line c) 1 "line"))))

;;; Blocks and includes for Jinja (template-backend-jinja 0.5.0, template-protocol 0.6.0)

(defparameter *block-templates*
  '(("layout.html" . "<header>{% block brand %}Corner Shop{% endblock %}</header>
<main>{% block content %}{% endblock %}</main>
<footer>{% block footer %}(c) {{ self.brand() }}{% endblock %}</footer>
")
    ("help.html" . "{% extends 'layout.html' %}{% set shop = 'Corner Shop Ltd' %}{% block content %}<p>Questions? Ask {{ self.brand() }}.</p>
{% include 'tip.html' without context %}
{% include 'tip.html' %}{% endblock %}")
    ("tip.html" . "<small>shop={{ shop | default('(not passed)') }} pages={{ range(3) | list }}</small>")
    ("loops.html" . "{% for i in [1, 2] %}{% block plain %}[{{ i }}]{% endblock %}{% endfor %} {% for i in [1, 2] %}{% block scoped_b scoped %}[{{ i }}]{% endblock %}{% endfor %}"))
  "HELP.HTML overrides only the content block of LAYOUT.HTML and calls
self.brand(), a block only the layout defines. It includes TIP.HTML twice:
without context (globals only: no data, no child sets) and with context.
LOOPS.HTML: a plain block in a loop sees only top-level names, a scoped one
the loop variable.")

(defparameter +jinja-help+
  "<header>Corner Shop</header>
<main><p>Questions? Ask Corner Shop.</p>
<small>shop=(not passed) pages=[0, 1, 2]</small>
<small>shop=Corner Shop Ltd pages=[0, 1, 2]</small></main>
<footer>(c) Corner Shop</footer>"
  "Jinja 3.1.6's rendering of help.html with shop = \"Data Shop\".")

(defun demo-blocks ()
  (flet ((both (name)
           (let ((c (render name :templates *block-templates* :data (h "shop" "Data Shop")))
                 (i (render name :templates *block-templates* :data (h "shop" "Data Shop")
                                 :mode :interpret)))
             (check i c (format nil "~a interpreted = compiled" name))
             c)))
    (let ((help (both "help.html")))
      (out "help.html (self.brand() of an ancestor block, include without context / with context):~%~a~%"
           help)
      (check help +jinja-help+ "help.html = Jinja 3.1.6"))
    (let ((loops (both "loops.html")))
      (out "~%loops.html (plain block vs block scoped in a loop): ~a~%" loops)
      (check loops "[][] [1][2]" "loops.html = Jinja 3.1.6"))
    (out "~%IR of help.html (positions dropped):~%")
    (let ((*print-right-margin* 100))
      (pprint (remove-positions
               (tp:parse-template :jinja (cdr (assoc "help.html" *block-templates* :test #'string=))
                                  :name "help.html"))))
    (terpri)))

(defun demo-block-failures ()
  (out "~%j) super() in a block with no parent block (Jinja: UndefinedError: there is no parent block called 'b'.):~%")
  (handler-case (render "{% block b %}[{{ super() }}]{% endblock %}")
    (tp:template-undefined-error (c) (show-condition c)
      (check (tp:template-error-variable c) "b" "names the block")
      (check (tp:template-error-message c) "there is no parent block called 'b'."
             "Jinja's message, from template-protocol")))
  (out "~%k) the same, CONTINUE (super() renders nothing):~%")
  (let ((page (handler-bind ((tp:template-undefined-error
                               (lambda (c) (show-condition c) (continue c))))
                (render "{% block b %}[{{ super() }}]{% endblock %}"))))
    (out "  => ~s~%" page)
    (check page "[]" "continue")))

(defparameter *lookup-templates*
  '(("catalog.html" . "{% macro price(p) %}${{ p }}{% endmacro %}{% macro badge(t) %}[{{ t }}]{% endmacro %}<ul>
{% for item in items %}{% include 'line.html' %}{% endfor %}</ul>
{% for badge in ['sale'] %}{% include 'shadow.html' %}{% endfor %}")
    ("line.html" . "<li>{{ item.name }} {{ price(item.qty * 3) }}{% if item.gift %} {{ badge('gift') }}{% endif %} (loop passed: {{ loop is defined }})</li>
")
    ("shadow.html" . "<p>badge here is the loop variable: {{ badge }}</p>")
    ("oops.html" . "<p>{{ nope() }}</p>"))
  "CATALOG.HTML defines PRICE and BADGE and includes LINE.HTML per item:
the partial calls the includer's macros by name and never sees the loop.
SHADOW.HTML is included in a loop whose target is BADGE: the local wins
over the macro. OOPS.HTML calls a name nobody defines.")

(defparameter +jinja-catalog+
  "<ul>
<li>Tea $6 (loop passed: False)</li><li>Cups $12 [gift] (loop passed: False)</li></ul>
<p>badge here is the loop variable: sale</p>"
  "Jinja 3.1.6's rendering of catalog.html over (CONTEXT).")

(defun demo-name-lookup ()
  (let ((compiled (render "catalog.html" :templates *lookup-templates*))
        (interpreted (render "catalog.html" :templates *lookup-templates* :mode :interpret)))
    (out "catalog.html (macros reached from an included template, loop hidden, local wins):~%~a~%"
         compiled)
    (check compiled +jinja-catalog+ "catalog.html = Jinja 3.1.6")
    (check interpreted compiled "catalog.html interpreted = compiled"))
  (out "~%IR of line.html and catalog.html (positions dropped):~%")
  (let ((*print-right-margin* 100))
    (dolist (name '("line.html" "catalog.html"))
      (pprint (remove-positions
               (tp:parse-template :jinja (cdr (assoc name *lookup-templates* :test #'string=))
                                  :name name)))))
  (terpri)
  (out "~%l) {% include 'oops.html' %}: nope() is neither a variable nor a global (Jinja: UndefinedError: 'nope' is undefined):~%")
  (handler-case (render "{% include 'oops.html' %}" :templates *lookup-templates*)
    (tp:template-undefined-error (c) (show-condition c)
      (check (tp:template-error-variable c) "nope" "names the callee")))
  (out "~%m) the same, USE-VALUE \"(n/a)\":~%")
  (let ((page (handler-bind ((tp:template-undefined-error
                               (lambda (c) (show-condition c) (use-value "(n/a)" c))))
                (render "{% include 'oops.html' %}" :templates *lookup-templates*))))
    (out "  => ~s~%" page)
    (check page "<p>(n/a)</p>" "use-value")))

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 110))
    (format t "~&template-backend-jinja ~a on template-protocol ~a (~a ~a, ~a)~%"
            (version-of "template-backend-jinja") (version-of "template-protocol")
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. A layout and a child page: extends, block, super(), self.title(), include"
             (demo-page))
    (section "2. A list include takes the first template the loader has" (demo-fallback))
    (section "2b. Imports: a macro library as a module and by from-import, call blocks, macro values, extends of a variable"
      (demo-imports))
    (section "3. Blocks: self.b() of an ancestor block, include without context, plain vs scoped blocks"
      (demo-blocks))
    (section "3b. Name lookup (0.6.0): macros called from an included template, loop hidden, locals win, unknown callee"
      (demo-name-lookup))
    (section "4. Failures: TEMPLATE-NOT-FOUND + USE-VALUE / CONTINUE, syntax errors, include depth, super() with no parent"
      (demo-failures)
      (demo-import-failures)
      (demo-block-failures))
    (section "5. i18n (0.8.0): trans / pluralize / context strings and gettext globals in two locales"
      (demo-i18n))
    (section "6. center, keyword keys and the render's value budget (0.11.0 on template-protocol 0.12.0)"
      (demo-budget))
    (section "7. Operators dispatch on the syntax (0.12.0 on template-protocol 0.13.0): Jinja, Lisp IR and a front end of our own"
      (demo-operators))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
