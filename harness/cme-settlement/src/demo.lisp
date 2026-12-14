(in-package #:harness-demos-cme-settlement)

;;;; cl-stack-calendars 0.76.0 (cl-stack-calendars#147): a back office books
;;;; CME futures trades by trade date. Most days a session clears on its own
;;;; date; a Globex holiday halt (MLK Day) clears on the next trade date; an
;;;; abbreviated Good Friday equity session clears on that Friday but is not
;;;; settled (prices roll forward from Thursday).

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *mismatches*))
  (format t "  ~:[MISMATCH~;ok      ~]  ~a~%" ok label)
  ok)

(defun section (title) (format t "~%== ~a~%" title))

(defun ymd (y m d) (dt:make-date y m d))

(defun iso (date)
  (if date
      (format nil "~4,'0d-~2,'0d-~2,'0d" (dt:date-year date) (dt:date-month date) (dt:date-day date))
      "-"))

(defun same-day-p (a b) (and a b (dt:= a b)))

(defun day-line (exchange date &optional group)
  "One line: does DATE trade, settle, is it unsettled, and its trade date."
  (multiple-value-bind (unsettled note) (cal:exchange-unsettled-p exchange date :product-group group)
    (format t "  ~a ~14a trades ~:[no ~;yes~]  settles ~:[no ~;yes~]  unsettled ~:[no ~;yes~]  trade date ~a~@[~%      ~a~]~%"
            (iso date) (string-downcase (or group (cal:exchange-hours-product-group exchange)))
            (cal:exchange-trading-day-p exchange date :product-group group)
            (cal:exchange-settlement-day-p exchange date :product-group group)
            unsettled
            (iso (cal:exchange-trade-date exchange date :product-group group))
            note)))

(defun section-good-friday ()
  (section "1. Good Friday 2026 on XCME, per product group")
  (let ((cme (cal:find-exchange "XCME"))
        (gf (ymd 2026 4 3)))
    (dolist (group '(:equity :interest-rate :fx))
      (day-line cme gf group))
    (check "equity trades for Friday's trade date" (same-day-p (cal:exchange-trade-date cme gf) gf))
    (check "equity is not settled" (not (cal:exchange-settlement-day-p cme gf)))
    (check "equity is unsettled, not a halt" (cal:exchange-unsettled-p cme gf))
    (check "interest-rate settles" (cal:exchange-settlement-day-p cme gf :product-group :interest-rate))
    (check "equity halts 08:15 CT" (cal:exchange-early-close cme gf))))

(defun section-all-unsettled ()
  (section "2. Every unsettled equity session in the CME data")
  (let ((cme (cal:find-exchange "XCME")))
    (dolist (d (list (ymd 2021 4 2) (ymd 2023 4 7) (ymd 2025 1 9) (ymd 2026 4 3)))
      (day-line cme d)
      (check (format nil "~a is its own trade date" (iso d)) (same-day-p (cal:exchange-trade-date cme d) d)))
    (check "calendar level: CME-EQUITY 2021-04-02 unsettled"
           (cal:exchange-calendar-unsettled-p (cal:find-calendar "CME-EQUITY") (ymd 2021 4 2)))
    (check "calendar level: CME-INTEREST-RATE 2021-04-02 settled"
           (not (cal:exchange-calendar-unsettled-p (cal:find-calendar "CME-INTEREST-RATE") (ymd 2021 4 2))))))

(defun section-halt ()
  (section "3. A Globex holiday halt, for contrast (MLK Day 2024)")
  (let ((cme (cal:find-exchange "XCME"))
        (mlk (ymd 2024 1 15)))
    (day-line cme mlk)
    (check "no settlement on MLK Day" (cal:exchange-no-settlement-p cme mlk))
    (check "but not unsettled: trades go to Tuesday"
           (and (not (cal:exchange-unsettled-p cme mlk))
                (same-day-p (cal:exchange-trade-date cme mlk) (ymd 2024 1 16))))
    (day-line cme (ymd 2024 3 29))
    (check "Good Friday 2024 closed: no trade date" (null (cal:exchange-trade-date cme (ymd 2024 3 29))))))

(defun section-booking ()
  (section "4. Booking a week of trades (Mon 2026-03-30 .. Mon 2026-04-06)")
  (let ((cme (cal:find-exchange "XCME"))
        (books '()))
    ;; BOOKS: (trade-date session …), newest first while collecting.
    (loop for d = (ymd 2026 3 30) then (dt:+ d 1)
          until (dt:> d (ymd 2026 4 6))
          do (let* ((td (cal:exchange-trade-date cme d))
                    (entry (and td (find td books :key #'first :test #'same-day-p))))
               (cond (entry (setf (cdr entry) (append (cdr entry) (list d))))
                     (td (push (list td d) books)))))
    (setf books (reverse books))
    (dolist (entry books)
      (format t "  trade date ~a <- sessions ~{~a~^, ~}~:[~;   (unsettled: marks from the day before)~]~%"
              (iso (first entry)) (mapcar #'iso (rest entry))
              (cal:exchange-unsettled-p cme (first entry))))
    (check "six trade dates, Good Friday among them"
           (and (= (length books) 6)
                (find (ymd 2026 4 3) books :key #'first :test #'same-day-p)))))

(defun section-restart ()
  (section "5. Failure path: a product group the MIC does not have")
  (let ((condition nil))
    (handler-case (cal:find-exchange "XNYM" :product-group :equity)
      (cal:exchange-product-group-not-found (c) (setf condition c)))
    (format t "  (find-exchange \"XNYM\" :product-group :equity)~%    -> ~(~a~): ~a~%" (type-of condition) condition)
    (check "signals exchange-product-group-not-found" condition))
  (let ((ex (handler-bind ((cal:exchange-product-group-not-found
                             (lambda (c) (declare (ignore c)) (invoke-restart 'use-value nil))))
              (cal:find-exchange "XNYM" :product-group :equity))))
    (format t "  with (use-value nil): headline group ~(~a~)~%" (cal:exchange-hours-product-group ex))
    (day-line ex (ymd 2026 4 3))
    (check "use-value NIL falls back to energy, closed on Good Friday"
           (and (eq (cal:exchange-hours-product-group ex) :energy)
                (null (cal:exchange-trade-date ex (ymd 2026 4 3)))))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (format t "cl-stack-calendars ~a~%"
          (asdf:component-version (asdf:find-system "cl-stack-calendars")))
  (section-good-friday)
  (section-all-unsettled)
  (section-halt)
  (section-booking)
  (section-restart)
  (format t "~%~d checks, ~d mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
