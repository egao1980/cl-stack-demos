;;;; A tour of template-backend-jinja 0.3.0 on template-protocol 0.4.0:
;;;; Jinja template inheritance and include. Expected outputs were recorded
;;;; once with Jinja 3.1.6 (SandboxedEnvironment + DictLoader over the same
;;;; templates). RUN-DEMOS returns NIL when a result differs or a section
;;;; stops on an error.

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
             '(:include-depth 64) "limit")))
  (out "~%g) include without context is not supported yet:~%")
  (handler-case (render "{% include 'nav.html' without context %}")
    (tp:template-syntax-error (c) (show-condition c)
      (check (and (search "template-protocol#24" (princ-to-string c)) t) t "names the issue"))))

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
    (section "3. Failures: TEMPLATE-NOT-FOUND + USE-VALUE / CONTINUE, syntax errors, include depth"
             (demo-failures))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
