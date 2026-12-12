;;;; Section 5: jinja2.ext.i18n (template-backend-jinja 0.8.0 on i18n-protocol
;;;; 0.2.0). One page, two locales from in-memory catalogs, a plural and a
;;;; context string. Expected outputs: Jinja 3.1.6 with jinja2.ext.i18n and
;;;; newstyle gettext over the same catalogs (tools/gen_i18n.py writes
;;;; i18n-expected.sexp).

(in-package #:harness-demos-template-jinja)

(defparameter *shop-page*
  "<title>{% trans \"page\" %}Shop{% endtrans %}</title>
<h1>{% trans user=name %}Welcome, {{ user }}!{% endtrans %}</h1>
<p>{% trans count=items|length %}You have {{ count }} item in your cart.{% pluralize %}You have {{ count }} items in your cart.{% endtrans %}</p>
<button>{{ pgettext('verb', 'Order') }}</button> <span>{{ pgettext('noun', 'Order') }} #{{ order }}</span>
<p>{{ _('Thanks for shopping!') }}</p>")

(defun shop-catalog (locale)
  (stack-i18n:make-memory-catalog
   :locale locale
   :messages
   (if (string= locale "de")
       '(("Shop" "Laden" :context "page")
         ("Welcome, %(user)s!" "Willkommen, %(user)s!")
         ("You have %(count)s item in your cart."
          #("Sie haben %(count)s Position im Warenkorb." "Sie haben %(count)s Positionen im Warenkorb."))
         ("Order" "Bestellen" :context "verb")
         ("Order" "Bestellung" :context "noun")
         ("Thanks for shopping!" "Danke für Ihren Einkauf!"))
       '(("Shop" "Магазин" :context "page")
         ("Welcome, %(user)s!" "Добро пожаловать, %(user)s!")
         ("You have %(count)s item in your cart."
          #("В корзине %(count)s товар." "В корзине %(count)s товара." "В корзине %(count)s товаров."))
         ("Order" "Заказать" :context "verb")
         ("Order" "Заказ" :context "noun")))))

(defun jinja-shop ()
  "Jinja 3.1.6's output per (LOCALE COUNT), from i18n-expected.sexp."
  (with-open-file (in (asdf:system-relative-pathname "harness-demos-template-jinja"
                                                     "i18n-expected.sexp")
                      :external-format :utf-8)
    (let ((*read-eval* nil))
      (loop for form = (read in nil in) until (eq form in) collect form))))

(defun shop-data (n)
  (h "name" "Ada" "items" (coerce (loop for i below n collect i) 'vector) "order" 42))

(defun demo-i18n ()
  (out "a) one compiled template, catalogs bound per render (with-catalog), compiled and interpreted:~%")
  (let ((expected (jinja-shop)))
    (dolist (mode '(:compile :interpret))
      (let* ((tp:*template-compile-mode* mode)
             (template (tp:compile-template *shop-page*
                                            :env (j:make-jinja-environment :i18n t :cache nil))))
        (dolist (locale '("de" "ru"))
          (let ((catalog (shop-catalog locale)))
            (dolist (n '(1 3 5 21))
              (let ((page (stack-i18n:with-catalog catalog
                            (tp:render-template template (shop-data n)))))
                (when (and (eq mode :compile) (member n '(1 5)))
                  (out "~%--- ~a, ~d item~:p ---~%~a~%" locale n page))
                (check page (cdr (assoc (list locale n) expected :test #'equal))
                       (format nil "~a ~d (~(~a~)) = Jinja 3.1.6" locale n mode)))))))))
  (out "~%ru has no entry for \"Thanks for shopping!\": gettext falls back to the msgid, as Jinja.~%")
  (out "~%b) the catalog fixed in the environment (:catalog), the gettext globals in an expression:~%")
  (let ((page (tp:render-template
               (tp:compile-template
                "{{ ngettext('%(num)d apple', '%(num)d apples', n) }} / {{ npgettext('verb', 'Order', 'Orders', 1) }}"
                :env (j:make-jinja-environment :i18n t :cache nil :catalog (shop-catalog "de")))
               (h "n" 2))))
    (out "  => ~s~%" page)
    (check page "2 apples / Bestellen" "ngettext untranslated, npgettext hit"))
  (out "~%c) i18n is opt-in: a plain Jinja environment does not know {% trans %}:~%")
  (handler-case (tp:compile-template "{% trans %}Shop{% endtrans %}"
                                     :env (j:make-jinja-environment :cache nil))
    (tp:template-syntax-error (c) (show-condition c)))
  (out "~%d) no catalog in the environment nor bound per render: TEMPLATE-RENDER-ERROR caused by~%   I18N-CATALOG-ERROR, answered with USE-VALUE (the expression's value):~%")
  (let* ((stack-i18n:*message-catalog* nil)
         (page (handler-bind ((tp:template-render-error
                                (lambda (c)
                                  (show-condition c)
                                  (out "  cause ~s: ~a~%" (type-of (tp:template-error-cause c))
                                       (tp:template-error-cause c))
                                  (use-value "[untranslated]" c))))
                 (tp:render-template
                  (tp:compile-template "<h1>{% trans %}Shop{% endtrans %}</h1>"
                                       :env (j:make-jinja-environment :i18n t :cache nil))
                  nil))))
    (out "  => ~s~%" page)
    (check page "<h1>[untranslated]</h1>" "use-value"))
  (out "~%e) i18n-protocol directly: TRANSLATE of a missing key signals I18N-MISSING-MESSAGE, USE-VALUE a pattern:~%")
  (let ((s (handler-bind ((stack-i18n:i18n-missing-message
                            (lambda (c) (show-condition c) (use-value "Danke!" c))))
             (stack-i18n:translate "Thanks!" nil :catalog (shop-catalog "de")))))
    (out "  => ~s~%" s)
    (check s "Danke!" "i18n-missing-message use-value")))
