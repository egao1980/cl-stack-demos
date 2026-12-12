;;;; A tour of template-backend-html 0.1.0 (template-protocol milestone T2):
;;;; one :jinja-html page rendered through the markup emitter and the
;;;; html-protocol nodes emitter, escaping by position, safe-html
;;;; passthrough, the XML emitter, and two failure paths. RUN-DEMOS returns
;;;; NIL when a check fails or a section stops on an error.

(in-package #:harness-demos-template-html)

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

(defun h (&rest keys-and-values)
  "A mapping (an EQUAL hash table) from alternating names and values."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (k v) on keys-and-values by #'cddr
          do (setf (gethash k table) v))
    table))

(defun strip-at (x)
  "X with every (:at LINE COLUMN) removed."
  (if (consp x)
      (mapcar #'strip-at (remove-if (lambda (y) (and (consp y) (eq (car y) :at))) x))
      x))

(defun render (source data &key (emitter :html-markup) (mode :compile)
                                (env (th:make-jinja-html-environment)))
  (let ((tp:*template-compile-mode* mode))
    (tp:render-template (tp:compile-template source :env env :emitter emitter) data)))

;;; The page -------------------------------------------------------------------

(defparameter *page* "<!DOCTYPE html>
<html lang=\"en\">
<head><title>{{ title }}</title></head>
<body>
{% macro badge(text) %}<span class=\"badge\">{{ text }}</span>{% endmacro %}
{% set footer %}<small>{{ shop }} &copy; 2026</small>{% endset %}
<h1>{{ title }}</h1>
<ul class=\"comments\" data-count=\"{{ comments|length }}\">
{% for c in comments %}  <li class=\"comment\" id=\"c-{{ loop.index }}\">
    <a href=\"/users/{{ c.user }}?ref=list&amp;page=1\" title=\"{{ c.user }}\">{{ c.user }}</a>{% if c.staff %} {{ badge('staff') }}{% endif %}
    <p>{{ c.text }}</p>
    <input type=\"checkbox\" name=\"ok-{{ loop.index }}\"{% if c.approved %} checked{% endif %}>
  </li>
{% endfor %}</ul>
<div class=\"bio\">{{ bio }}</div>
<div class=\"note\">{{ note|safe }}</div>
<div id=\"app\" data-config=\"{{ config|tojson }}\"></div>
<footer>{{ footer }}</footer>
</body>
</html>"
  "One :jinja-html page: a macro, a captured footer, a loop with a
conditional attribute, safe-html from the data and from |safe, JSON in an
attribute.")

(defun page-data ()
  (h "title" "Comments & <Replies>"
     "shop" "Café <Lisp>"
     "comments" (vector (h "user" "ann" "text" "<script>alert('x')</script>"
                           "staff" t "approved" t)
                        (h "user" "bob\"><img src=x onerror=alert(1)>"
                           "text" "a & b < c" "staff" nil "approved" nil))
     "bio" (html:safe-html "<em>Trusted</em> markup from the application")
     "note" "<b>marked safe in the template</b>"
     "config" (h "theme" "dark" "close" "</div>")))

(defun page-markup ()
  (section "1. One :jinja-html page through the markup emitter"
    (let ((compiled (render *page* (page-data) :mode :compile))
          (interpreted (render *page* (page-data) :mode :interpret)))
      (out "~a~%" compiled)
      (check interpreted compiled "compiled = interpreted")
      (out "~%compiled = interpreted: ~a~%" (equal compiled interpreted))
      (dolist (probe '("<title>Comments &amp; &lt;Replies&gt;</title>"
                       "<p>&lt;script&gt;alert('x')&lt;/script&gt;</p>"
                       "title=\"bob&quot;>&lt;img src=x onerror=alert(1)>\""
                       "<em>Trusted</em> markup"
                       "<b>marked safe in the template</b>"
                       "<span class=\"badge\">staff</span>"
                       "name=\"ok-1\" checked=\"\">"
                       "<small>Café &lt;Lisp&gt; &copy; 2026</small>"))
        (check (and (search probe compiled) t) t probe)))))

(defun page-nodes ()
  (section "2. The same page through the html-protocol nodes emitter"
    (let* ((doc (render *page* (page-data) :emitter :html-nodes))
           (markup (render *page* (page-data)))
           (items (html:select doc "li.comment"))
           (link (first (html:select (second items) "a")))
           (bio (first (html:select doc "div.bio"))))
      (out "result: ~a with ~d top-level nodes~%" (type-of doc)
           (length (html:html-document-children doc)))
      (out "(select doc \"li.comment\"): ~d elements~%" (length items))
      (out "second comment's link title, as data (unescaped): ~s~%"
           (html:element-attr link "title"))
      (out "its text node: ~s~%" (html:element-text link))
      (out "bio children: ~{~a~^, ~}~%"
           (mapcar #'type-of (html:html-element-children bio)))
      (check (length items) 2 "two comments")
      (check (html:element-attr link "title") "bob\"><img src=x onerror=alert(1)>" "attribute data")
      (check (html:safe-html-p (first (html:html-element-children bio))) t "bio stays safe-html")
      (let ((serialized (html:serialize doc)))
        (check serialized markup "serialize(nodes) = markup")
        (out "serialize(nodes) = markup output: ~a~%" (equal serialized markup))))))

(defun escaping-by-position ()
  (section "3. Escaping by position"
    (let* ((source "<p title=\"{{ v }}\">{{ v }}</p><p title=\"{{ s }}\">{{ s }}</p>")
           (data (h "v" "<\"&'>" "s" (html:safe-html "<i>ok</i>")))
           (got (render source data)))
      (out "template: ~a~%v = ~s (a string), s = (safe-html ~s)~%~a~%"
           source "<\"&'>" "<i>ok</i>" got)
      (check got "<p title=\"&lt;&quot;&amp;'>\">&lt;\"&amp;'&gt;</p><p title=\"&lt;i>ok&lt;/i>\"><i>ok</i></p>"
             "positions")
      (out "~%IR (positions dropped):~%")
      (let ((*print-right-margin* 100))
        (pprint (strip-at (cddr (tp:parse-template (tp:find-syntax :jinja-html) source)))))
      (terpri))))

(defun xml-output ()
  (section "4. The XML markup emitter (raw IR)"
    (let ((got (render '(:template ()
                         (:element "svg" ((:attr "xmlns" "http://www.w3.org/2000/svg")
                                           (:attr "viewBox" "0 0 10 10"))
                          (:for ("x" (:var "xs"))
                                ((:element "circle" ((:attr "cx" (:var "x")) (:attr "r" "1")))))
                          (:element "text" () (:value (:var "label")))))
                       (h "xs" (vector 2 5 8) "label" "a < b")
                       :emitter :xml-markup
                       :env (tp:make-template-environment :profile :trusted))))
      (out "~a~%" got)
      (check got "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"><circle cx=\"2\" r=\"1\"/><circle cx=\"5\" r=\"1\"/><circle cx=\"8\" r=\"1\"/><text>a &lt; b</text></svg>"
             "xml"))))

(defparameter *broken*
  "<div>
{% if user %}
  <p class=\"greeting\">Hello {{ user }}
{% endif %}
</p>
</div>")

(defun failures ()
  (section "5. Failures"
    (out "a) an element left open inside {% if %}:~%~a~%~%" *broken*)
    (handler-case (progn (tp:compile-template *broken* :env (th:make-jinja-html-environment)
                                                       :name "broken.html")
                         (out "!! compiled~%")
                         (check nil t "syntax error expected"))
      (tp:template-syntax-error (c)
        (out "~s at line ~a, column ~a:~%  ~a~%" (type-of c)
             (tp:template-error-line c) (tp:template-error-column c) c)
        (check (tp:template-error-line c) 3 "line of the open <p>")))
    (out "~%b) plain :jinja (text-only IR) given to the nodes emitter:~%")
    (let* ((attempts '())
           (template
             (handler-bind ((tp:template-unsupported-emitter
                              (lambda (c)
                                (push (tp:template-error-reason c) attempts)
                                (out "  ~s (reason ~s); restart USE-VALUE :html-markup~%"
                                     (type-of c) (tp:template-error-reason c))
                                (use-value :html-markup c))))
               (tp:compile-template "<p>{{ x }}</p>" :env (j:make-jinja-environment)
                                                     :emitter :html-nodes)))
           (got (tp:render-template template (h "x" "<b>"))))
      (out "  rendered with ~s: ~a~%" (class-name (tp:template-emitter-class template)) got)
      (check attempts '(:text-only) "refused once")
      (check got "<p>&lt;b&gt;</p>" "rendered with markup"))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "template-backend-html ~a, template-backend-jinja ~a, template-protocol ~a, html-protocol ~a~%"
       (version-of "template-backend-html") (version-of "template-backend-jinja")
       (version-of "template-protocol") (version-of "html-protocol"))
  (page-markup)
  (page-nodes)
  (escaping-by-position)
  (xml-output)
  (failures)
  (banner "Summary")
  (out "~d checks, ~d mismatches, ~d sections stopped~%"
       *checks* *mismatches* (length *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
