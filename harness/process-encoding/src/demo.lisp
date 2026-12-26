(in-package #:harness-demos-process-encoding)

;;;; process-protocol 0.17.0 (process-protocol#48): text pipes take their
;;;; default encoding from the current locale's :encoding (locale-protocol).
;;;; The child is printf writing raw octets in a legacy encoding.

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok      ~]  ~a~%" ok label)
  ok)

(defun section (title) (format t "~%== ~a~%" title))

(defun show (label value) (format t "  ~a~%    -> ~s~%" label value))

;;; "日本語" in EUC-JP and Shift_JIS, "Привет" in windows-1251, as printf octal escapes.
(defparameter *samples*
  '(("ja_JP.eucJP" :euc-jp "\\306\\374\\313\\334\\270\\354" "日本語")
    ("ja_JP.SJIS" :shift_jis "\\223\\372\\226\\173\\214\\352" "日本語")
    ("ru_RU.CP1251" :windows-1251 "\\317\\360\\350\\342\\345\\362" "Привет")))

(defun child-output (octal &rest keys)
  "Run printf OCTAL and return its stdout as a string, decoded per KEYS."
  (nth-value 1 (apply #'proc:run (list "printf" octal) :output :string keys)))

(defun section-default ()
  (section "1. default-external-format follows the locale")
  (show "(default-external-format) in this process's OS locale"
        (loc:with-locale (loc:os-locale) (proc:default-external-format)))
  (check "no codeset in the locale -> :utf-8"
         (eq :utf-8 (proc:default-external-format "de-DE")))
  (dolist (row *samples*)
    (destructuring-bind (lang want &rest _) row
      (declare (ignore _))
      (let ((l (loc:os-locale :environment (list (cons "LANG" lang)))))
        (check (format nil "LANG=~a -> ~s" lang (proc:default-external-format l))
               (eq want (proc:default-external-format l))))))
  (loc:with-locale-parameters (:encoding :euc-jp)
    (check "with-locale-parameters (:encoding :euc-jp) -> :euc-jp"
           (eq :euc-jp (proc:default-external-format))))
  (check "read at each call: a new binding is seen at once, nothing cached"
         (equal '(:euc-kr :windows-1251)
                (list (loc:with-locale-parameters (:encoding :euc-kr)
                        (proc:default-external-format))
                      (loc:with-locale-parameters (:encoding :windows-1251)
                        (proc:default-external-format))))))

(defun section-pipes ()
  (section "2. A child writes legacy octets; the locale's encoding decodes them")
  (dolist (row *samples*)
    (destructuring-bind (lang enc octal want) row
      (let* ((l (loc:os-locale :environment (list (cons "LANG" lang))))
             (got (child-output octal :external-format (proc:default-external-format l))))
        (check (format nil "~a: printf ~a decoded as ~s -> ~s" lang octal enc got)
               (equal want got)))))
  (loc:with-locale-parameters (:encoding :euc-jp)
    (check "explicit :external-format wins over the locale (:utf-8 under an EUC-JP locale)"
           (equal "日本語" (child-output "\\346\\227\\245\\346\\234\\254\\350\\252\\236"
                                       :external-format :utf-8))))
  (check ":octets capture is never decoded"
         (equalp #(198 252)
                 (loc:with-locale-parameters (:encoding :euc-jp)
                   (nth-value 1 (proc:run '("printf" "\\306\\374") :output :octets))))))

(defun section-backend-default ()
  (section "3. The backend half: process-backend-uiop 0.7.0 reads the locale (#63)")
  (dolist (sample *samples*)
    (destructuring-bind (lang encoding octal text) sample
      (declare (ignore lang))
      (let ((out (loc:with-locale-parameters (:encoding encoding)
                   (child-output octal))))
        (show (format nil "~(~s~) locale, :external-format left out" encoding) out)
        (check (format nil "decodes as ~(~s~) -> ~s" encoding text) (equal text out)))))
  (let ((octets (loc:with-locale-parameters (:encoding :euc-jp)
                  (nth-value 1 (proc:run '("cat") :input "日本語" :output :octets)))))
    (show "EUC-JP locale, :input \"日本語\" through cat, :octets" octets)
    (check "string input is encoded with the locale's encoding"
           (equalp octets #(198 252 203 220 184 236))))
  (let ((line (loc:with-locale-parameters (:encoding :shift_jis)
                (let ((h (proc:launch '("printf" "\\223\\372\\226\\173\\214\\352\\n")
                                      :output :stream)))
                  (prog1 (read-line (proc:stdout h)) (proc:wait h))))))
    (show "Shift_JIS locale, launch :output :stream, read-line" line)
    (check "launch character streams use the locale's encoding too" (equal "日本語" line))))

(defun section-failures ()
  (section "4. Failures")
  (let ((c (handler-case (loc:os-locale :environment '(("LANG" . "uk_UA.KOI8-Q")))
             (loc:unknown-codeset (c) c))))
    (show "os-locale with LANG=uk_UA.KOI8-Q" (princ-to-string c))
    (check "unknown-codeset names the codeset" (equal "KOI8-Q" (loc:unknown-codeset-name c))))
  (let ((l (handler-bind ((loc:unknown-codeset (lambda (c) (use-value :koi8-r c))))
             (loc:os-locale :environment '(("LANG" . "uk_UA.KOI8-Q"))))))
    (check "use-value :koi8-r -> default-external-format is :koi8-r"
           (eq :koi8-r (proc:default-external-format l)))
    (check "and the child's KOI8-R octets decode with it -> \"Привет\""
           (equal "Привет" (child-output "\\360\\322\\311\\327\\305\\324"
                                         :external-format (proc:default-external-format l)))))
  (let ((l (handler-bind ((loc:unknown-codeset #'continue))
             (loc:os-locale :environment '(("LANG" . "uk_UA.KOI8-Q"))))))
    (check "continue keeps the tag, the encoding falls back to :utf-8"
           (and (equal "uk-UA" (loc:locale-tag l))
                (eq :utf-8 (proc:default-external-format l)))))
  (let ((c (loc:with-locale-parameters (:encoding :x-bogus)
             (handler-case (child-output "x" :external-format (proc:default-external-format))
               (proc:process-error (c) c)))))
    (show "locale :encoding :x-bogus, passed to the backend" (princ-to-string c))
    (check "a keyword the backend cannot map is a process-error" (typep c 'proc:process-error)))
  (let ((c (loc:with-locale-parameters (:encoding :x-bogus)
             (handler-case (child-output "x") (proc:process-error (c) c)))))
    (show "locale :encoding :x-bogus, :external-format left out" (princ-to-string c))
    (check "the backend's own default refuses it: process-error" (typep c 'proc:process-error))
    (check "an :octets run never reads the locale's encoding"
           (loc:with-locale-parameters (:encoding :x-bogus)
             (equalp #(120) (nth-value 1 (proc:run '("printf" "x") :output :octets)))))))

(defun section-replacement ()
  (section "5. Text that does not transcode: (ENCODING :replacement CHAR) (process-backend-uiop#71)")
  ;; Octet 303 starts a two-octet UTF-8 character that "(" does not finish.
  (flet ((out (format) (child-output "a\\303(b" :external-format format)))
    (let ((strict (handler-case (out :utf-8) (proc:process-error (c) c))))
      (show "a, a broken UTF-8 octet, (b as plain :utf-8" (princ-to-string strict))
      (check "plain :utf-8 is strict: process-error" (typep strict 'proc:process-error)))
    (let ((text (out '(:utf-8 :replacement #\?))))
      (show "(:utf-8 :replacement #\\?)" text)
      (check "the bad octet becomes ?" (equal "a?(b" text)))
    (let ((text (out '(:utf-8 :replacement nil))))
      (show "(:utf-8 :replacement nil)" text)
      (check "NIL drops it" (equal "a(b" text))))
  (let* ((h (proc:launch '("printf" "a\\303(b\\n")
                         :external-format '(:utf-8 :replacement #\?)))
         (line (read-line (proc:stdout h))))
    (proc:wait h)
    (show "launch, read-line from the live pipe" line)
    (check "launch pipes replace too" (equal "a?(b" line)))
  (let ((h (proc:launch '("cat") :external-format '(:us-ascii :replacement #\?))))
    (write-line "中a文" (proc:stdin h))
    (close (proc:stdin h))
    (let ((line (read-line (proc:stdout h))))
      (proc:wait h)
      (show "\"中a文\" written to cat in :us-ascii" line)
      (check "stdin: ? for what ASCII lacks" (equal "?a?" line)))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (format t "~a ~a on ~a, process-protocol ~a, process-backend-uiop ~a, locale-protocol ~a~%"
          (lisp-implementation-type) (lisp-implementation-version) (software-type)
          (asdf:component-version (asdf:find-system "process-protocol"))
          (asdf:component-version (asdf:find-system "process-backend-uiop"))
          (asdf:component-version (asdf:find-system "locale-protocol")))
  (section-default)
  (section-pipes)
  (section-backend-default)
  (section-failures)
  (section-replacement)
  (format t "~%~d checks, ~d mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
