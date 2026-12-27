(in-package #:harness-demos-datetime-rfc3339)

;;;; datetime-protocol 0.7.0 (datetime-protocol#19): an API that takes
;;;; timestamps, times of day and durations from untrusted JSON, checked the
;;;; way JSON Schema `format` asks for.

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok      ~]  ~a~%" ok label)
  ok)

(defun section (title) (format t "~%== ~a~%" title))

(defun outcome (fn &rest args)
  "FN's values as a list, or the datetime condition it signalled."
  (handler-case (multiple-value-list (apply fn args))
    (dt:datetime-error (e) e)))

(defun accepted-p (fn &rest args) (listp (apply #'outcome fn args)))

(defun show (label result)
  (if (typep result 'condition)
      (format t "  ~a~%    -> ~(~a~): ~a~%" label (type-of result) result)
      (format t "  ~a~%    -> ~{~a~^, ~}~%" label
              (mapcar (lambda (v)
                        (typecase v
                          (dt:zoned-moment (dt:print-rfc3339 v))
                          (cons (prin1-to-string v))
                          (t v))) result))))

(defun section-strict ()
  (section "1. Lenient ISO 8601 profile vs strict RFC 3339")
  (dolist (row '(("2026-03-28T09:00:00+01:00" t t) ("2026-03-28 09:00:00+01:00" t nil)
                 ("2026-03-28T09:00:00+0100" t nil) ("2026-02-29T09:00:00Z" nil nil)
                 ("2026-03-28T24:00:00Z" nil nil) ("1998-12-31T23:59:60Z" t t)
                 ("1998-12-31T23:58:60Z" nil nil) ("1985-04-12T23:20:50.Z" nil nil)))
    (destructuring-bind (text lenient strict) row
      (show (format nil "~s :strict t" text) (outcome #'dt:parse-rfc3339 text :strict t))
      (check (format nil "~s lenient ~:[rejects~;accepts~], strict ~:[rejects~;accepts~]"
                     text lenient strict)
             (and (eq lenient (accepted-p #'dt:parse-rfc3339 text))
                  (eq strict (accepted-p #'dt:parse-rfc3339 text :strict t))))))
  (check "a leap second reads as 23:59:59 of the same instant"
         (dt:value= (dt:zoned-moment-to-instant (dt:parse-rfc3339 "1998-12-31T23:59:60Z"))
                    (dt:zoned-moment-to-instant (dt:parse-rfc3339 "1998-12-31T23:59:59Z")))))

(defun section-suffixes ()
  (section "2. RFC 9557 suffixes: a zone and tags")
  (let ((text "2026-03-28T09:00:00+01:00[Europe/Paris][u-ca=gregory][!x-ticket=ab-12]"))
    (multiple-value-bind (zm tags) (dt:parse-rfc3339 text :strict t)
      (show text (list zm (dt:zone-name (dt:zoned-moment-zone zm)) tags))
      (check "zone suffix gives a named zone" (string= "Europe/Paris" (dt:zone-name (dt:zoned-moment-zone zm))))
      (check "tags come back as (key value critical-p)"
             (equal '(("u-ca" "gregory" nil) ("x-ticket" "ab-12" t)) tags))))
  (let ((zm (dt:parse-rfc3339 "2022-07-08T00:14:07Z[America/Argentina/ComodRivadavia]")))
    (show "tzdata link" (list (dt:zone-name (dt:zoned-moment-zone zm))))
    (check "a tzdata link resolves to its canonical zone"
           (string= "America/Argentina/Catamarca" (dt:zone-name (dt:zoned-moment-zone zm)))))
  (let ((elective "2026-07-08T09:00:00+01:00[Europe/Paris]")
        (critical "2026-07-08T09:00:00+01:00[!Europe/Paris]"))
    (show elective (outcome #'dt:parse-rfc3339 elective))
    (show critical (outcome #'dt:parse-rfc3339 critical))
    (check "Paris is +02:00 in July: an elective zone keeps the offset, a critical one fails"
           (and (accepted-p #'dt:parse-rfc3339 elective)
                (not (accepted-p #'dt:parse-rfc3339 critical)))))
  (dolist (bad '("2022-07-08T00:14:07Z[U-CA=chinese]" "2022-07-08T00:14:07Z[u-ca=chinese][Europe/London]"))
    (show bad (outcome #'dt:parse-rfc3339 bad))
    (check "bad suffix grammar is a parse error" (not (accepted-p #'dt:parse-rfc3339 bad)))))

(defun section-unknown-zone ()
  (section "3. An unknown zone: condition and restart")
  (let ((text "2026-03-28T09:00:00+01:00[Europe/Atlantis]"))
    (let ((c (outcome #'dt:parse-rfc3339 text)))
      (show text c)
      (check "signals ZONE-SUFFIX-NOT-FOUND, also a DATETIME-PARSE-ERROR and a ZONE-NOT-FOUND"
             (and (typep c 'dt:zone-suffix-not-found) (typep c 'dt:datetime-parse-error)
                  (typep c 'dt:zone-not-found))))
    (let ((zm (handler-bind ((dt:zone-suffix-not-found #'dt:use-offset-zone))
                (dt:parse-rfc3339 text))))
      (show "with (handler-bind ((zone-suffix-not-found #'use-offset-zone)) ...)" (list zm))
      (check "restart USE-OFFSET-ZONE keeps +01:00 as a fixed-offset zone"
             (= 3600 (dt:zone-offset-seconds (dt:zoned-moment-zone zm)))))))

(defun section-full-time ()
  (section "4. RFC 3339 full-time")
  (dolist (text '("08:30:06.25-08:00" "15:59:60-08:00" "16:59:60-08:00" "08:30:06+0130" "12:00:00"))
    (show text (outcome #'dt:parse-rfc3339-time text)))
  (check "15:59:60-08:00 is 23:59:60 UTC: a leap second, reads as 15:59:59"
         (dt:value= (dt:make-time-of-day 15 59 59) (first (outcome #'dt:parse-rfc3339-time "15:59:60-08:00"))))
  (check "16:59:60-08:00 is not at 23:59 UTC" (not (accepted-p #'dt:parse-rfc3339-time "16:59:60-08:00")))
  (show "15:59:60-08:00 :leap-seconds nil" (outcome #'dt:parse-rfc3339-time "15:59:60-08:00" :leap-seconds nil))
  (check ":leap-seconds nil refuses :60 (JSON Schema 2020-12+ time)"
         (not (accepted-p #'dt:parse-rfc3339-time "15:59:60-08:00" :leap-seconds nil))))

(defun section-durations ()
  (section "5. Durations: calendar part and exact part, across a DST change")
  (let ((start (dt:parse-rfc3339 "2026-03-28T09:00:00+01:00[Europe/Paris]")))
    (dolist (row '(("P1D" "2026-03-29T09:00:00+02:00") ("PT24H" "2026-03-29T10:00:00+02:00")
                   ("P1DT2H30M" "2026-03-29T11:30:00+02:00") ("P1W" "2026-04-04T09:00:00+02:00")))
      (destructuring-bind (text want) row
        (multiple-value-bind (period duration) (dt:parse-iso-duration text :strict t)
          (let ((end (dt:plus (dt:plus start period) duration)))
            (format t "  ~a + ~a = ~a  (~a, ~a)~%" (dt:print-rfc3339 start) text (dt:print-rfc3339 end)
                    period duration)
            (check (format nil "~a lands on ~a" text want) (string= want (dt:print-rfc3339 end))))))))
  (dolist (row '(("PT0.5S" t nil) ("PT0,5S" t nil) ("-P1D" t nil) ("P1Y2D" t nil)
                 ("P2W3D" t nil) ("P1Y2M" t t) ("PT1D" nil nil) ("P" nil nil)))
    (destructuring-bind (text lenient strict) row
      (show (format nil "~s" text) (outcome #'dt:parse-iso-duration text))
      (check (format nil "~s ISO 8601 ~:[rejects~;accepts~], RFC 3339 App. A ~:[rejects~;accepts~]"
                     text lenient strict)
             (and (eq lenient (accepted-p #'dt:parse-iso-duration text))
                  (eq strict (accepted-p #'dt:parse-iso-duration text :strict t)))))))

(defun read-suite-cases ()
  (with-open-file (in (asdf:system-relative-pathname "harness-demos-datetime-rfc3339" "suite-cases.sexp")
                      :external-format :utf-8)
    (let ((*read-eval* nil) (*package* (find-package '#:harness-demos-datetime-rfc3339)))
      (list (read in) (read in) (read in)))))

(defun section-suite ()
  (section "6. JSON-Schema-Test-Suite e2a68a15 format cases")
  (destructuring-bind (date-times times durations) (read-suite-cases)
    (flet ((agree (name cases fn &rest args)
             (let ((wrong (remove-if (lambda (c) (eq (second c) (apply #'accepted-p fn (first c) args)))
                                     cases)))
               (check (format nil "~a: ~d of ~d agree" name (- (length cases) (length wrong)) (length cases))
                      (null wrong))
               (dolist (c wrong) (format t "      disagrees: ~s (~a)~%" (first c) (third c))))))
      (agree "date-time (parse-rfc3339 :strict t)" date-times #'dt:parse-rfc3339 :strict t)
      (agree "time (parse-rfc3339-time :leap-seconds nil)" times #'dt:parse-rfc3339-time :leap-seconds nil)
      (agree "duration (parse-iso-duration :strict t)" durations #'dt:parse-iso-duration :strict t))))

(defun section-invalid-date ()
  (section "7. Choosing what to do with February 31")
  (let ((problem (outcome #'dt:make-date 2026 2 31)))
    (check "INVALID-DATE preserves the supplied year, month and day"
           (and (typep problem 'dt:invalid-date)
                (= 2026 (dt:invalid-date-year problem))
                (= 2 (dt:invalid-date-month problem))
                (= 31 (dt:invalid-date-day problem)))))
  (let ((date (handler-bind ((dt:invalid-date
                               (lambda (c)
                                 (invoke-restart (find-restart 'dt:normalize-date c)))))
                (dt:make-date 2026 2 31))))
    (check "NORMALIZE-DATE carries the extra days into March 3"
           (dt:value= date (dt:make-date 2026 3 3)))))

(defun delivery-dates (first days zone)
  "The dates ZONE had among the DAYS dates from FIRST on."
  (loop for i below days
        for date = (dt:date+ first (dt:days i))
        when (dt:local-date-exists-p date zone)
          collect (dt:print-iso-date date)))

(defun section-skipped-date ()
  (section "8. A delivery calendar for the week Samoa lost a day")
  (let* ((apia (dt:resolve-zone-id "Pacific/Apia"))
         (first (dt:make-date 2011 12 28))
         (in-apia (delivery-dates first 4 apia))
         (in-pago-pago (delivery-dates first 4 (dt:resolve-zone-id "Pacific/Pago_Pago")))
         (noon (dt:make-moment (dt:make-date 2011 12 30) (dt:make-time-of-day 12 0 0))))
    (format t "  Apia       ~{~a~^ ~}~%  Pago Pago  ~{~a~^ ~}~%" in-apia in-pago-pago)
    (check "Apia went from 29 to 31 December 2011"
           (equal in-apia '("2011-12-28" "2011-12-29" "2011-12-31")))
    (check "Pago Pago, the neighbour, had all four days" (= 4 (length in-pago-pago)))
    (check "a delivery at noon on the 30th moves to the 31st in Apia"
           (string= "2011-12-31T12:00:00+14:00"
                    (dt:print-rfc3339 (dt:moment-in-zone noon apia))))
    (check "with :on-gap :strict it signals NONEXISTENT-LOCAL-TIME"
           (typep (outcome #'dt:moment-in-zone noon apia :on-gap :strict)
                  'dt:nonexistent-local-time))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (format t "datetime-protocol ~a, cl-stack-tzdata ~a~%"
          (asdf:component-version (asdf:find-system "datetime-protocol"))
          (asdf:component-version (asdf:find-system "cl-stack-tzdata")))
  (section-strict)
  (section-suffixes)
  (section-unknown-zone)
  (section-full-time)
  (section-durations)
  (section-suite)
  (section-invalid-date)
  (section-skipped-date)
  (format t "~%~d checks, ~d mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
