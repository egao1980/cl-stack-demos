;;;; A tour of template-backend-html 0.5.0 (template-protocol milestone T2):
;;;; one :jinja-html page rendered through the markup emitter and the
;;;; html-protocol nodes emitter, escaping by position, safe-html
;;;; passthrough, the XML emitter, two failure paths, (0.2.0) the URL
;;;; scheme check through a policy-protocol policy and (0.3.0) that check on
;;;; hand-written IR, safe-html with + and ~, an error position after merged
;;;; text, (0.4.0) i18n and (0.5.0) safe values by context. RUN-DEMOS returns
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

(defparameter *links*
  "<ul>{% for l in links %}<li><a href=\"{{ l.url }}\">{{ l.label }}</a></li>{% endfor %}</ul>"
  "A list of user-supplied links: each href is a value that decides the scheme.")

(defun link (label url) (h "label" label "url" url))

(defun url-attributes ()
  (section "6. URL attributes (0.2.0): scheme check through a policy"
    (let* ((links (vector (link "hostile" "javascript:alert(document.cookie)")
                          (link "mixed case + control" (format nil "~C JaVaScRiPt:alert(1)" (code-char 1)))
                          (link "entity colon" "javascript&#58;alert(1)")
                          (link "data:" "data:text/html,<script>alert(1)</script>")
                          (link "https" "https://example.com/?a=1&b=2")
                          (link "relative" "/docs/start")
                          (link "phone" "tel:+15551234")))
           (got (render *links* (h "links" links))))
      (out "a) default policy (http, https, mailto; relative URLs allowed):~%~a~%~%" got)
      (check got "<ul><li><a href=\"#unsafe-url\">hostile</a></li><li><a href=\"#unsafe-url\">mixed case + control</a></li><li><a href=\"#unsafe-url\">entity colon</a></li><li><a href=\"#unsafe-url\">data:</a></li><li><a href=\"https://example.com/?a=1&amp;b=2\">https</a></li><li><a href=\"/docs/start\">relative</a></li><li><a href=\"#unsafe-url\">phone</a></li></ul>"
             "default policy")
      (check (render *links* (h "links" links) :mode :interpret) got "interpreted = compiled")
      (let ((nodes (tp:render-template (tp:compile-template *links* :env (th:make-jinja-html-environment)
                                                                    :emitter :html-nodes)
                                       (h "links" links))))
        (check (html:serialize nodes) got "nodes emitter = markup"))
      ;; the environment's own policy: tel: allowed, http refused
      (let* ((policy (th:make-url-policy :schemes '("https" "tel")))
             (env (th:make-jinja-html-environment :url-policy policy))
             (got (render *links* (h "links" (vector (link "phone" "tel:+15551234")
                                                     (link "plain http" "http://example.com")
                                                     (link "https" "https://example.com")))
                          :env env)))
        (out "b) an environment with (make-url-policy :schemes '(\"https\" \"tel\")):~%~a~%~%" got)
        (check got "<ul><li><a href=\"tel:+15551234\">phone</a></li><li><a href=\"#unsafe-url\">plain http</a></li><li><a href=\"https://example.com\">https</a></li></ul>"
               "per-environment policy"))
      ;; a policy that sees the element and attribute: data: images in <img src> only
      (let* ((policy (stack-policy:make-policy
                      :name "data-images"
                      :default '(forbid :id "url-scheme" :feedback "scheme not allowed here")
                      :rules '((permit :id "https" :action "url" :resource (:exact "https"))
                               (permit :id "data-image" :action "url" :resource (:exact "data")
                                       :when (and ("element" "img") ("attribute" "src"))))))
             (pixel "data:image/gif;base64,R0lGODlhAQABAAAAACw=")
             (got (render "<img src=\"{{ p }}\"><a href=\"{{ p }}\">open</a>" (h "p" pixel)
                          :env (th:make-jinja-html-environment :url-policy policy))))
        (out "c) data: only in <img src> (policy context: element, attribute):~%~a~%~%" got)
        (check got (format nil "<img src=\"~a\"><a href=\"#unsafe-url\">open</a>" pixel)
               "element-scoped policy"))
      ;; trusted: safe-url (the safe_url filter); safe-html is not a trusted URL
      (let ((got (render "<a href=\"{{ u|safe_url }}\">ok</a><a href=\"{{ u|safe }}\">no</a>"
                         (h "u" "javascript:void(0)"))))
        (out "d) |safe_url is trusted, |safe (markup) is not:~%~a~%~%" got)
        (check got "<a href=\"javascript:void(0)\">ok</a><a href=\"#unsafe-url\">no</a>" "trust"))
      ;; the failure path: UNSAFE-URL is signalled; a handler logs it and answers USE-VALUE
      (out "e) UNSAFE-URL handled: logged, replaced through USE-VALUE:~%")
      (let* ((log '())
             (got (handler-bind ((th:unsafe-url
                                   (lambda (c)
                                     (push (th:unsafe-url-scheme c) log)
                                     (out "  ~s: ~a~%" (type-of c) c)
                                     (use-value "about:blank" c))))
                    (render *links* (h "links" (vector (link "hostile" "vbscript:msgbox(1)")
                                                       (link "ok" "mailto:me@example.com")))))))
        (out "  rendered: ~a~%" got)
        (check log '("vbscript") "one refusal")
        (check got "<ul><li><a href=\"about:blank\">hostile</a></li><li><a href=\"mailto:me@example.com\">ok</a></li></ul>"
               "use-value"))
      (multiple-value-bind (allowed-p scheme decision) (th:url-decision "javascript:x" :attribute "href" :element "a")
        (out "~%f) why: (url-decision \"javascript:x\") => ~s ~s~%~a~%" allowed-p scheme
             (stack-policy:policy-proof-text decision))
        (check (list allowed-p scheme) '(nil "javascript") "decision")))))

(defun other-fixes ()
  (section "7. Other 0.2.0 fixes"
    (let ((got (render "<a id=\"first\" id=\"second\">x</a>" (h))))
      (out "duplicate attribute, the first wins: ~a~%" got)
      (check got "<a id=\"first\">x</a>" "first wins"))
    (let ((got (render "{% macro tip(t) %}<b>{{ t }}</b>{% endmacro %}<abbr title=\"{{ tip(x) }}\">?</abbr>"
                       (h "x" "a<b"))))
      (out "macro call in an attribute value: ~a~%" got)
      (check got "<abbr title=\"&lt;b>a&amp;lt;b&lt;/b>\">?</abbr>" "macro in attribute"))
    (let ((got (render "<p>{{ s ~ x }}</p>" (h "s" (html:safe-html "<em>hi</em> ") "x" "<script>"))))
      (out "safe-html ~~ text (Markup semantics): ~a~%" got)
      (check got "<p><em>hi</em> &lt;script&gt;</p>" "concat"))))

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

(defparameter *ir-page*
  '(:template ()
    (:element "nav" ()
              (:for ("l" (:var "links"))
                    ((:element "a" ((:attr "href" (:get (:var "l") "url"))
                                    (:attr "title" (:get (:var "l") "url")))
                               (:value (:get (:var "l") "name")))))))
  "Hand-written IR, no Jinja: one link per entry, href and title from data.")

(defun new-in-0-3-0 ()
  (section "8. 0.3.0: URL check for any front end, safe-html + and ~, merged-text positions"
    (out "a) hand-written IR (no :jinja-html), the URL check is in the emitters:~%~s~%" *ir-page*)
    (let* ((links (vector (h "name" "hostile" "url" "javascript:alert(1)")
                          (h "name" "home" "url" "https://example.com/?a=1&b=2")
                          (h "name" "vb" "url" " VBScript:msgbox(1)")))
           (env (tp:make-template-environment :profile :trusted))
           (expected "<nav><a href=\"#unsafe-url\" title=\"javascript:alert(1)\">hostile</a><a href=\"https://example.com/?a=1&amp;b=2\" title=\"https://example.com/?a=1&amp;b=2\">home</a><a href=\"#unsafe-url\" title=\" VBScript:msgbox(1)\">vb</a></nav>"))
      (dolist (mode '(:compile :interpret))
        (let ((got (render *ir-page* (h "links" links) :mode mode :env env)))
          (out "  ~(~a~), markup: ~a~%" mode got)
          (check got expected (format nil "IR markup ~a" mode))))
      (let ((got (html:serialize (render *ir-page* (h "links" links) :emitter :html-nodes :env env))))
        (out "  nodes, serialized: ~a~%" got)
        (check got expected "IR nodes"))
      (out "  failure path: UNSAFE-URL from IR, answered with USE-VALUE:~%")
      (let ((got (handler-bind ((th:unsafe-url
                                  (lambda (c)
                                    (out "    ~s: ~a~%" (type-of c) c)
                                    (use-value "about:blank" c))))
                   (render *ir-page* (h "links" (vector (aref links 0))) :env env))))
        (out "    rendered: ~a~%" got)
        (check got "<nav><a href=\"about:blank\" title=\"javascript:alert(1)\">hostile</a></nav>"
               "IR use-value")))
    (out "~%b) safe-html with + and ~~ (Jinja Markup, checked against Jinja 3.1.6):~%")
    (let ((data (h "s" (html:safe-html "<em>hi</em> ") "x" "<script>" "n" 3)))
      (dolist (row '(("<p>{{ s + x }}</p>" "<p><em>hi</em> &lt;script&gt;</p>")
                     ("<p>{{ x + s }}</p>" "<p>&lt;script&gt;<em>hi</em> </p>")
                     ("{% set m = s + x %}<p>{{ m ~ n }}</p>" "<p><em>hi</em> &lt;script&gt;3</p>")))
        (destructuring-bind (source expected) row
          (let ((got (render source data)))
            (out "  ~a  =>  ~a~%" source got)
            (check got expected source))))
      (let ((v (tp:template-add nil (html:safe-html "<b>") "<i>")))
        (out "  (tp:template-add nil (safe-html \"<b>\") \"<i>\") => safe-html ~s~%"
             (html:safe-html-string v))
        (check (html:safe-html-string v) "<b>&lt;i&gt;" "template-add"))
      (out "  failure path: {{ s + n }} (Markup + int is an error in Jinja too):~%")
      (handler-case (progn (render "<p>{{ s + n }}</p>" data)
                      (check nil t "render error expected"))
        (tp:template-render-error (c)
          (let ((*print-pretty* nil))
            (out "    ~s: ~a~%" (type-of c) (substitute #\Space #\Newline (princ-to-string c))))
          (check t t "render error"))))
    (out "~%c) an error position after a comment (text Jinja merged):~%")
    (let ((source (format nil "<div>{# a note~%   over two lines #}~%  <p>unclosed~%</div>")))
      (out "~a~%" source)
      (handler-case (progn (tp:compile-template source :env (th:make-jinja-html-environment)
                                                       :name "note.html")
                      (check nil t "syntax error expected"))
        (tp:template-syntax-error (c)
          (out "  ~s at line ~a, column ~a:~%    ~a~%" (type-of c)
               (tp:template-error-line c) (tp:template-error-column c) c)
          (check (list (tp:template-error-line c) (tp:template-error-column c)) '(3 3)
                 "position of the open <p>"))))))

(defparameter *shop-i18n*
  "<h1>{{ _('Hello %(User)s!', User=user) }}</h1><p>{% trans count=n %}{{ count }} item in <b>your cart</b>{% pluralize %}{{ count }} items in <b>your cart</b>{% endtrans %}</p><a>{{ _('Checkout & pay') }}</a>"
  "A :jinja-html snippet with jinja2.ext.i18n: a gettext call with a keyword
argument whose name has a capital letter (Python **kwargs), a trans tag with
a plural, markup and & in the translations.")

(defun shop-catalog ()
  (stack-i18n:make-memory-catalog
   :locale "de"
   :messages '(("Hello %(User)s!" "Hallo %(User)s!")
               ("%(count)s item in <b>your cart</b>"
                #("%(count)s Artikel in <b>Ihrem Warenkorb</b>"
                  "%(count)s Artikel in <b>Ihrem Warenkorb</b>"))
               ("Checkout & pay" "Kasse & bezahlen"))))

(defun i18n-0-4-0 ()
  (section "9. 0.4.0: i18n under :jinja-html (template-protocol 0.10.0 :rest-keywords)"
    (let ((env (th:make-jinja-html-environment :catalog (shop-catalog) :cache nil))
          (data (h "user" "<script>x</script>" "n" 3))
          (jinja "<h1>Hallo &lt;script&gt;x&lt;/script&gt;!</h1><p>3 Artikel in <b>Ihrem Warenkorb</b></p><a>Kasse & bezahlen</a>"))
      (out "a) a :catalog alone turns i18n on; Markup(rv) % variables: translation as written, the user name escaped~%~a~%" *shop-i18n*)
      (dolist (mode '(:compile :interpret))
        (let ((got (render *shop-i18n* data :env env :mode mode)))
          (out "  ~(~a~): ~a~%" mode got)
          (check got jinja (format nil "~(~a~) = Jinja 3.1.6 (autoescape)" mode))))
      (out "~%b) a template variable named _ wins over the i18n global (template-backend-jinja#26)~%")
      (let ((got (render "{% macro _(s) %}[{{ s }}]{% endmacro %}<p>{{ _('Hello %(User)s!') }}</p>"
                         (h) :env env)))
        (out "  ~a~%" got)
        (check got "<p>[Hello %(User)s!]</p>" "macro _ shadows gettext (= Jinja)"))
      (out "~%c) template-protocol 0.10.0: any keyword name reaches a global registered with :rest-keywords t~%")
      (let* ((summary (lambda (&key rest-keywords)
                        (format nil "~{~a~^; ~}"
                                (sort (loop for k being the hash-keys of rest-keywords
                                              using (hash-value v)
                                            collect (format nil "~a=~a" k (tp:template-string v)))
                                      #'string<))))
             (env (th:make-jinja-html-environment
                   :globals (list (list "summary" summary :safe t :rest-keywords t))))
             (got (render "<p>{{ summary(Total=3, user_id=7, Note='<x>') }}</p>" (h) :env env)))
        (out "  {{ summary(Total=3, user_id=7, Note='<x>') }} => ~a~%" got)
        (check got "<p>Note=&lt;x&gt;; Total=3; user_id=7</p>" "names as written, value escaped"))
      (out "~%d) failure path: no catalog anywhere~%")
      (let ((stack-i18n:*message-catalog* nil)
            (cause nil))
        (let ((got (handler-bind ((tp:template-render-error
                                    (lambda (c)
                                      (setf cause (tp:template-error-cause c))
                                      (use-value "Hello"))))
                     (render "<p>{{ _('Hello') }}</p>" (h)
                             :env (th:make-jinja-html-environment :i18n t :cache nil)))))
          (out "  template-render-error, cause ~s; answered with use-value: ~a~%" (type-of cause) got)
          (check (list (typep cause 'stack-i18n:i18n-catalog-error) got)
                 (list t "<p>Hello</p>") "i18n-catalog-error + use-value")))
      (out "~%e) :catalog with :i18n nil is refused, not ignored~%")
      (handler-case (progn (th:make-jinja-html-environment :i18n nil :catalog (shop-catalog))
                      (check nil t "error expected"))
        (error (c)
          (out "  ~s: ~a~%" (type-of c) c)
          (check t t "refused"))))))

;;; 0.5.0: safe values by context ---------------------------------------------

(defparameter *safe-cases*
  '(("i18n" "_('Hi <b>%(n)s</b>', n=user)")
    ("e" "x|e")
    ("concat" "m ~ x")
    ("hand-built" "s")
    ("quote" "_('Say %(n)s', n=user)"))
  "Section 10 expressions, each rendered in text and in an attribute.
 Same data and catalog as tools/gen_safe_contexts.py.")

(defun safe-catalog ()
  (stack-i18n:make-memory-catalog
   :locale "de"
   :messages '(("Hi <b>%(n)s</b>" "Hallo <b>%(n)s</b>")
               ("Say %(n)s" "Sag \"%(n)s\""))))

(defun safe-data ()
  (h "user" "\"><script>alert('x')</script>"
     "x" "Say \"hi\" & 'bye' <b>"
     "m" (html:safe-markup "Tom &amp; Jerry: ")
     "s" (html:safe-html "<em onmouseover=\"x\">hi</em>")))

(defun jinja-safe-expected ()
  "Jinja 3.1.6 output per (CASE POSITION), from safe-contexts-expected.sexp."
  (with-open-file (in (asdf:system-relative-pathname "harness-demos-template-html"
                                                     "safe-contexts-expected.sexp")
                      :external-format :utf-8)
    (let ((*read-eval* nil))
      (loop for form = (read in nil in)
            until (eq form in)
            collect form))))

(defclass vetted-title (html:safe-html) ()
  (:documentation "A title the app has already escaped, quotes included."))

(defmethod html:safe-in-context-p ((value vetted-title) (context (eql :attribute)))
  t)

(defun safe-contexts-0-5-0 ()
  (section "10. New in 0.5.0: safe values by context (html-protocol 0.6.0)"
    (flet ((line (got expected label)
             (check got expected label)
             (out "  ~:[FAIL~;OK  ~]  ~a~%" (equal got expected) label))
           (renders (source data env)
             ;; markup compiled, markup interpreted, nodes serialized
             (list (render source data :env env :mode :compile)
                   (render source data :env env :mode :interpret)
                   (html:serialize (render source data :env env :emitter :html-nodes)))))
      (let ((env (th:make-jinja-html-environment :catalog (safe-catalog) :cache nil))
            (data (safe-data))
            (jinja (jinja-safe-expected))
            ;; where Jinja breaks the attribute, ours escapes the value's string
            (ours '((("hand-built" :attribute)
                     . "<p title=\"&lt;em onmouseover=&quot;x&quot;>hi&lt;/em>\">x</p>")
                    (("quote" :attribute)
                     . "<p title=\"Sag &quot;&amp;#34;&amp;gt;&amp;lt;script&amp;gt;alert(&amp;#39;x&amp;#39;)&amp;lt;/script&amp;gt;&quot;\">x</p>")))
            (same 0) (total 0))
        (out "a), b) each value in text and in an attribute; markup compiled / interpreted, nodes + serialize~%")
        (out "  user = ~s, x = ~s~%  m = (safe-markup ~s), s = (safe-html ~s)~%"
             (gethash "user" data) (gethash "x" data)
             (html:safe-value-string (gethash "m" data))
             (html:safe-value-string (gethash "s" data)))
        (loop for (name expr) in *safe-cases*
              do (loop for (position template) in '((:text "<p>{{ ~a }}</p>")
                                                    (:attribute "<p title=\"{{ ~a }}\">x</p>"))
                       for key = (list name position)
                       for source = (format nil template expr)
                       for expected-jinja = (cdr (assoc key jinja :test #'equal))
                       for divergence = (cdr (assoc key ours :test #'equal))
                       for (compiled interpreted nodes) = (renders source data env)
                       do (out "~%  ~a~%    ours:  ~a~%" source compiled)
                          (incf total)
                          (cond (divergence
                                 (out "    Jinja: ~a   (breaks the attribute)~%" expected-jinja)
                                 (line compiled divergence "escaped: the \" cannot end the attribute"))
                                (t
                                 (when (equal compiled expected-jinja) (incf same))
                                 (line compiled expected-jinja "= Jinja 3.1.6")))
                          (line interpreted compiled "interpreted = compiled")
                          (line nodes compiled "nodes + serialize = markup")))
        (out "~%  ~d of ~d renders = Jinja 3.1.6; ~d fail-safe divergences (text-only values in an attribute)~%"
             same total (length ours))
        (out "~%  safe-in-context-p :text / :attribute:~%")
        (loop for (label v) in (list (list "a string" "plain")
                                     (list "(safe-html …)" (gethash "s" data))
                                     (list "(safe-markup …)" (gethash "m" data))
                                     (list "(escape-markup \"\\\"\")" (html:escape-markup "\""))
                                     (list "(safe-attribute …)" (html:safe-attribute "a")))
              do (out "    ~24a ~a / ~a~%" label
                      (and (html:safe-in-context-p v :text) t)
                      (and (html:safe-in-context-p v :attribute) t)))
        (out "~%c) extension: a safe-html subclass with a safe-in-context-p method for :attribute~%")
        (let* ((title (make-instance 'vetted-title :string "Tom &amp; Jerry &#34;live&#34;"))
               (source "<p title=\"{{ t }}\">{{ t }}</p>")
               (expected "<p title=\"Tom &amp; Jerry &#34;live&#34;\">Tom &amp; Jerry &#34;live&#34;</p>"))
          (out "  ~a with t = (make-instance 'vetted-title :string ~s)~%" source
               (html:safe-value-string title))
          (destructuring-bind (compiled interpreted nodes) (renders source (h "t" title) env)
            (out "    ~a~%" compiled)
            (line compiled expected "vetted title as is in the attribute")
            (line interpreted expected "interpreted")
            (line nodes expected "nodes + serialize"))
          (let ((plain (render source (h "t" (html:safe-html (html:safe-value-string title))) :env env)))
            (out "    the same string as plain safe-html: ~a~%" plain)
            (line plain "<p title=\"Tom &amp;amp; Jerry &amp;#34;live&amp;#34;\">Tom &amp; Jerry &#34;live&#34;</p>"
                  "plain safe-html escaped in the attribute")))
        (out "~%d) failure path: ~~ with no shared context~%")
        (let ((a (html:safe-attribute "a&amp;b"))
              (s (html:safe-html "<b>x</b>")))
          (handler-case (progn (html:markup-concat a s)
                          (line nil t "html-encode-error expected"))
            (html:html-encode-error (c)
              (out "  (html:markup-concat attribute-only text-only): ~s~%    ~a~%" (type-of c) c)
              (line t t "markup-concat signals html-encode-error")))
          (let* ((cause nil)
                 (got (handler-bind ((tp:template-render-error
                                       (lambda (c)
                                         (setf cause (tp:template-error-cause c))
                                         (use-value "?" c))))
                        (render "<p title=\"{{ a ~ s }}\">x</p>" (h "a" a "s" s) :env env))))
            (out "  <p title=\"{{ a ~~ s }}\">: template-render-error, cause ~s; use-value \"?\": ~a~%"
                 (type-of cause) got)
            (line (list (typep cause 'html:html-encode-error) got)
                  (list t "<p title=\"?\">x</p>")
                  "template-render-error + use-value")))))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "template-backend-html ~a, template-backend-jinja ~a, template-protocol ~a, html-protocol ~a, policy-protocol ~a~%"
       (version-of "template-backend-html") (version-of "template-backend-jinja")
       (version-of "template-protocol") (version-of "html-protocol")
       (version-of "policy-protocol"))
  (page-markup)
  (page-nodes)
  (escaping-by-position)
  (xml-output)
  (failures)
  (url-attributes)
  (other-fixes)
  (new-in-0-3-0)
  (i18n-0-4-0)
  (safe-contexts-0-5-0)
  (banner "Summary")
  (out "~d checks, ~d mismatches, ~d sections stopped~%"
       *checks* *mismatches* (length *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
