(in-package #:harness-demos-locale)

;;;; locale-protocol 0.1.0 (cl-stack#1083). The setting: a web service that
;;;; picks a response locale from the request or the process environment, and a
;;;; small formatting layer whose explicit arguments default from that locale.

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok      ~]  ~a~%" ok label)
  ok)

(defun section (title) (format t "~%== ~a~%" title))

(defun show (label value) (format t "  ~a~%    -> ~s~%" label value))

(defun section-canonical ()
  (section "1. BCP 47 tags in canonical form (reference: Java Locale)")
  (dolist (row '(("EN-us" "en-US") ("zh-hant-tw" "zh-Hant-TW") ("zh-yue-HK" "yue-HK")
                 ("iw-IL" "he-IL") ("i-klingon" "tlh") ("en-GB-oed" "en-GB-x-oed")
                 ("de-u-co-phonebk-ca-gregory" "de-u-ca-gregory-co-phonebk")
                 ("sl-ROZAJ-biske" "sl-rozaj-biske")))
    (destructuring-bind (in out) row
      (let ((tag (loc:locale-tag in)))
        (check (format nil "~s -> ~s" in tag) (string= tag out)))))
  (let ((l (loc:parse-locale "de-AT-u-ca-buddhist-cu-eur")))
    (show "readers of de-AT-u-ca-buddhist-cu-eur"
          (list (loc:locale-language l) (loc:locale-region l)
                (loc:locale-unicode-keywords l)))
    (check "-u- keywords come back sorted, as (key . type)"
           (equal '(("ca" . "buddhist") ("cu" . "eur")) (loc:locale-unicode-keywords l))))
  (check "locale= compares canonical tags" (loc:locale= "EN-us" "en-US")))

(defun section-parents ()
  (section "2. Parent chain by truncation")
  (dolist (row '(("zh-Hant-TW" ("zh-Hant-TW" "zh-Hant" "zh" "und"))
                 ("de-DE-u-co-phonebk" ("de-DE-u-co-phonebk" "de-DE" "de" "und"))))
    (destructuring-bind (tag chain) row
      (let ((got (mapcar #'loc:locale-tag (loc:locale-parents tag))))
        (show tag got)
        (check (format nil "~a falls back to the root" tag) (equal got chain))))))

(defun section-os ()
  (section "3. OS discovery: LC_ALL > LC_<category> > LANG > root")
  (let ((env '(("LC_ALL" . "") ("LC_MESSAGES" . "fr_CA.UTF-8") ("LANG" . "de_DE.UTF-8@euro"))))
    (show "messages" (loc:os-locale :environment env))
    (show "monetary" (loc:os-locale :category :monetary :environment env))
    (check "empty LC_ALL is unset, LC_MESSAGES wins for messages"
           (equal "fr-CA" (loc:locale-tag (loc:os-locale :environment env))))
    (check "LANG for other categories, @euro -> -u-cu-eur"
           (equal "de-DE-u-cu-eur" (loc:locale-tag (loc:os-locale :category :monetary :environment env)))))
  (check "C.UTF-8 is the root" (loc:locale-root-p (loc:os-locale :environment '(("LANG" . "C.UTF-8")))))
  (check "sr_RS@latin -> sr-Latn-RS" (loc:locale= "sr-Latn-RS" (loc:parse-posix-locale "sr_RS@latin")))
  (let* ((env '(("LC_ALL" . "en-US") ("LANG" . "pt_BR.UTF-8")))
         (seen nil)
         (l (handler-bind ((loc:malformed-locale-tag
                             (lambda (c)
                               (setf seen (loc:malformed-locale-tag-string c))
                               (continue c))))
              (loc:os-locale :environment env))))
    (show "LC_ALL=en-US (a BCP 47 tag, not POSIX), restart continue" (list seen l))
    (check "continue skips the bad variable and LANG decides" (equal "pt-BR" (loc:locale-tag l))))
  (show "this process (no environment seam)" (loc:locale-tag (loc:current-locale))))

(defun section-negotiate ()
  (section "4. Accept-Language negotiation (RFC 4647 Lookup, then filtering)")
  (let ((available '("en-US" "de" "fr-FR" "pt-BR")))
    (dolist (row '(("de-AT,de;q=0.9,en;q=0.8" "de")
                   ("en" "en-US")
                   ("fr-CA;q=0.9, pt;q=0.95" "pt-BR")
                   ("ja, *;q=0.1" "en-US")
                   ("en-US;q=abc, fr;q=0.5, ;;" "fr-FR")))
      (destructuring-bind (header want) row
        (let ((got (loc:negotiate-locale header available)))
          (check (format nil "~s -> ~a" header (and got (loc:locale-tag got)))
                 (and got (loc:locale= got want))))))
    (check "no match: NIL, or :default"
           (and (null (loc:negotiate-locale "ja" available))
                (loc:locale= "en-US" (loc:negotiate-locale "ja" available :default "en-US"))))))

;;; A toy formatting layer. It owns the parameter names and the data; the
;;; protocol only resolves them.

(defun keyword-type (s) (intern (string-upcase s) :keyword))

(loc:define-locale-parameter :week-start :unicode-key "fw" :parse #'keyword-type)
(loc:define-locale-parameter :currency :unicode-key "cu" :parse #'string-upcase)
(loc:define-locale-parameter :calendar :unicode-key "ca" :parse #'keyword-type :default :gregory)

(defmethod loc:locale-default ((key (eql :week-start)) locale)
  (cond ((member (loc:locale-region locale) '("US" "CA" "BR") :test #'equal) (values :sun t))
        ((loc:locale-root-p locale) (values :mon t))
        (t (values nil nil))))

(defmethod loc:locale-default ((key (eql :currency)) locale)
  (let ((r (loc:locale-region locale)))
    (cond ((equal r "US") (values "USD" t))
          ((member r '("DE" "AT" "FR") :test #'equal) (values "EUR" t))
          (t (values nil nil)))))

(defun describe-week (&key (locale (loc:current-locale))
                        (week-start (loc:locale-parameter :week-start locale))
                        (currency (loc:locale-parameter :currency locale))
                        (calendar (loc:locale-parameter :calendar locale)))
  "Explicit arguments; each one left out comes from LOCALE."
  (list :week-start week-start :currency currency :calendar calendar))

(defun source-of (key locale)
  (let ((s (nth-value 1 (loc:locale-parameter key locale))))
    (if (typep s 'loc:locale) (loc:locale-tag s) s)))

(defun section-parameters ()
  (section "5. Locale parameters: the locale supplies explicit arguments")
  (dolist (tag '("en-US" "de-AT" "th-TH-u-ca-buddhist" "en-US-u-fw-mon-cu-cad"))
    (loc:with-locale tag
      (show (format nil "~a: week-start from ~a, calendar from ~a" tag
                    (source-of :week-start tag) (source-of :calendar tag))
            (handler-bind ((loc:missing-locale-parameter
                             (lambda (c) (use-value "XXX" c))))
              (describe-week)))))
  (loc:with-locale "de-AT"
    (check "de-AT: week start from the root's data, currency from de-AT's own"
           (and (equal (source-of :week-start "de-AT") "und")
                (equal (source-of :currency "de-AT") "de-AT")))
    (check "an explicit argument still wins"
           (eq :sun (getf (describe-week :week-start :sun) :week-start)))
    (loc:with-locale-parameters (:calendar :iso8601)
      (check "with-locale-parameters overrides one default in a dynamic scope"
             (and (eq :iso8601 (getf (describe-week) :calendar))
                  (eq :override (source-of :calendar (loc:current-locale)))))
      (show "prin1 of the current locale" (loc:current-locale))
      (loc:with-locale "de-AT"
        (check "a nested with-locale drops the overrides"
               (eq :gregory (getf (describe-week) :calendar))))))
  (check "-u-fw-mon / -u-cu-cad in the tag beat the data"
         (equal '(:week-start :mon :currency "CAD" :calendar :gregory)
                (describe-week :locale "en-US-u-fw-mon-cu-cad"))))

(defun section-failures ()
  (section "6. Failure paths: conditions and restarts")
  (let ((c (handler-case (loc:parse-locale "en-US-1996-1996")
             (loc:malformed-locale-tag (c) c))))
    (show "(parse-locale \"en-US-1996-1996\")" (princ-to-string c))
    (check "malformed-locale-tag carries the input and the position of the repeat"
           (and (equal "en-US-1996-1996" (loc:malformed-locale-tag-string c))
                (eql 11 (loc:malformed-locale-tag-position c)))))
  (let ((l (handler-bind ((loc:malformed-locale-tag
                            (lambda (c) (use-value "en" c))))
             (loc:locale "en_US!"))))
    (show "a bad ?lang= query value, use-value \"en\"" l)
    (check "use-value supplies a designator in its place" (loc:locale= "en" l)))
  (let ((c (handler-case (loc:locale-parameter :currency "ja")
             (loc:missing-locale-parameter (c) c))))
    (show "(locale-parameter :currency \"ja\") with no data" (princ-to-string c))
    (check "missing-locale-parameter names the key and the locale"
           (and (eq :currency (loc:locale-parameter-error-key c))
                (loc:locale= "ja" (loc:locale-parameter-error-locale c)))))
  (check "use-value answers a missing parameter"
         (equal "JPY" (handler-bind ((loc:missing-locale-parameter
                                      (lambda (c) (use-value "JPY" c))))
                        (loc:locale-parameter :currency "ja"))))
  (check "an unregistered key is unknown-locale-parameter"
         (typep (handler-case (loc:locale-parameter :no-such-key "en")
                  (loc:unknown-locale-parameter (c) c))
                'loc:unknown-locale-parameter)))

(defun section-encoding ()
  (section "7. Text encoding and line end as locale parameters (0.2.0)")
  (dolist (row '(("UTF-8" :utf-8) ("utf8" :utf-8) ("eucJP" :euc-jp) ("SJIS" :shift_jis)
                 ("ISO8859-15" :iso-8859-15) ("CP1251" :windows-1251) ("GB18030" :gb18030)))
    (destructuring-bind (codeset want) row
      (let ((got (loc:codeset-encoding codeset)))
        (check (format nil "codeset ~s -> ~s" codeset got) (eq got want)))))
  (let ((l (loc:parse-posix-locale "de_DE.ISO8859-15@euro")))
    (show "(parse-posix-locale \"de_DE.ISO8859-15@euro\")" l)
    (check "the codeset becomes :encoding, @euro only the currency"
           (and (eq :iso-8859-15 (loc:locale-parameter :encoding l))
                (equal "EUR" (loc:locale-parameter :currency l)))))
  (let* ((env '(("LC_CTYPE" . "ja_JP.eucJP") ("LC_MESSAGES" . "en_US.UTF-8") ("LANG" . "fr_FR.UTF-8")))
         (l (loc:os-locale :environment env)))
    (show "os-locale, LC_CTYPE=ja_JP.eucJP LC_MESSAGES=en_US.UTF-8" l)
    (check "messages locale en-US, encoding from LC_CTYPE (as nl_langinfo(CODESET))"
           (and (equal "en-US" (loc:locale-tag l))
                (eq :euc-jp (loc:locale-parameter :encoding l))))
    (check "an OS locale carries overrides, so it is not locale= its bare tag (compare locale-tag)"
           (and (not (loc:locale= "en-US" l)) (equal "en-US" (loc:locale-tag l)))))
  (check "C / POSIX / no codeset -> UTF-8"
         (every (lambda (v)
                  (eq :utf-8 (loc:locale-parameter
                              :encoding (loc:os-locale :environment (list (cons "LANG" v))))))
                '("C" "POSIX" "pt_BR")))
  (check "platform-line-end: :crlf on Windows, :lf elsewhere"
         (and (eq :crlf (loc:platform-line-end :win))
              (eq :lf (loc:platform-line-end :macosx))
              (eq :lf (loc:platform-line-end :linux))))
  (show "this process: encoding and line end"
        (loc:with-locale (loc:os-locale)
          (list (loc:locale-parameter :encoding) (loc:locale-parameter :line-end))))
  (loc:with-locale "ja-JP"
    (loc:with-locale-parameters (:encoding :shift_jis :line-end :crlf)
      (show "with-locale-parameters (:encoding :shift_jis :line-end :crlf)" (loc:current-locale))
      (check "an explicit override wins, source :override"
             (equal '(:shift_jis :override :crlf)
                    (multiple-value-bind (e s) (loc:locale-parameter :encoding)
                      (list e s (loc:locale-parameter :line-end)))))))
  (let ((c (handler-case (loc:codeset-encoding "KOI8-Q")
             (loc:unknown-codeset (c) c))))
    (show "(codeset-encoding \"KOI8-Q\")" (princ-to-string c))
    (check "unknown-codeset names the codeset"
           (equal "KOI8-Q" (loc:unknown-codeset-name c))))
  (check "use-value supplies an encoding for an unknown codeset"
         (eq :koi8-r (handler-bind ((loc:unknown-codeset (lambda (c) (use-value :koi8-r c))))
                       (loc:codeset-encoding "KOI8-Q"))))
  (let ((l (handler-bind ((loc:unknown-codeset #'continue))
             (loc:os-locale :environment '(("LANG" . "uk_UA.KOI8-Q"))))))
    (show "os-locale with LANG=uk_UA.KOI8-Q, restart continue" l)
    (check "continue: the tag stays, the encoding falls back to UTF-8"
           (and (equal "uk-UA" (loc:locale-tag l))
                (eq :utf-8 (loc:locale-parameter :encoding l))))))

;;; datetime-protocol reads the locale parameter :first-day-of-week. The library
;;; with the CLDR data will register it (l10n-protocol#8); here the demo does.
(defun register-week-data ()
  (loc:define-locale-parameter :first-day-of-week))

(defmethod loc:locale-default ((key (eql :first-day-of-week)) locale)
  (cond ((equal (loc:locale-region locale) "US") (values :sunday t))
        ((loc:locale-root-p locale) (values :monday t))
        (t (values nil nil))))

(defun range-text (phrase &rest arguments)
  "PHRASE as start/end days, read on Wednesday 23 December 2026."
  (let ((range (apply #'dt:parse-time-range phrase
                      :now (dt:zoned-moment-to-instant (dt:parse-rfc3339 "2026-12-23T12:00:00Z")) :zone dt:+utc+ arguments)))
    (format nil "~a/~a"
            (subseq (dt:print-rfc3339 (dt:interval-start range)) 0 10)
            (subseq (dt:print-rfc3339 (dt:interval-end range)) 0 10))))

(defun rule-days (&rest arguments)
  "Days in August 1997 of every other week's Tuesday and Sunday (RFC 5545, 3.8.5.3)."
  (mapcar #'dt:date-day
          (dt:occurrences (apply #'dt:weekly :on '(:tuesday :sunday) :every 2
                                             :from (dt:make-date 1997 8 5) :count 4 arguments))))

(defun section-week-start ()
  (section "8. First day of the week in datetime-protocol 0.11.0")
  (check "nothing registered: \"last week\" starts on Monday, also for en-US"
         (equal "2026-12-14/2026-12-21" (range-text "last week" :locale "en-US")))
  (register-week-data)
  (dolist (tag '("en-US" "de-AT"))
    (show (format nil "last week, ~a, read on Wednesday 2026-12-23" tag)
          (range-text "last week" :locale tag)))
  (check "en-US: Sunday to Sunday"
         (equal "2026-12-13/2026-12-20" (range-text "last week" :locale "en-US")))
  (check "de-AT: Monday to Monday"
         (equal "2026-12-14/2026-12-21" (range-text "last week" :locale "de-AT")))
  (check "without :locale the current locale answers"
         (loc:with-locale "en-US" (equal "2026-12-13/2026-12-20" (range-text "last week"))))
  (check "an explicit :week-start wins over the locale"
         (equal "2026-12-14/2026-12-21"
                (range-text "last week" :locale "en-US" :week-start :monday)))
  (show "every other week on Tuesday and Sunday from 5 August 1997, week from Monday"
        (rule-days))
  (show "the same rule, :locale \"en-US\"" (rule-days :locale "en-US"))
  (check "RFC 5545 example, WKST=MO: 5, 10, 19, 24 August" (equal '(5 10 19 24) (rule-days)))
  (check "RFC 5545 example, WKST=SU: 5, 17, 19, 31 August"
         (equal '(5 17 19 31) (rule-days :locale "en-US")))
  (check "a rule ignores the current locale: it is stored data"
         (loc:with-locale "en-US" (equal '(5 10 19 24) (rule-days)))))

(defun run-demos ()
  (let ((*checks* 0) (*mismatches* 0))
    (dolist (system '("locale-protocol" "datetime-protocol"))
      (format t "~a ~a~%" system (asdf:component-version (asdf:find-system system))))
    (section-canonical)
    (section-parents)
    (section-os)
    (section-negotiate)
    (section-parameters)
    (progn (section-failures) (section-encoding) (section-week-start))
    (format t "~%~d checks, ~d mismatches~%" *checks* *mismatches*)
    (zerop *mismatches*)))
