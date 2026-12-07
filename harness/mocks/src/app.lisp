;;;; The code under test: a small rate-quoting service.
;;;; - FETCH-RATE asks a rates service over HTTP (cl-stack-http's GET).
;;;; - CACHED-RATE keeps each rate for *MAX-AGE* seconds, read off the
;;;;   datetime-protocol clock (DT:NOW).
;;;; - QUOTE-PRICE converts US cents with the inlined TO-CENTS.
;;;; - FETCH-RATES asks for several currencies, one thread each.
;;;; - QUOTE-OR-PAGE pages on-call through PAGE-ONCALL, which the ops module
;;;;   defines; it is not loaded here, so tests have to create it.
;;;; The tests and the demo live in other files: SBCL may trust the derived
;;;; return type of a function compiled in the same file (rove README).

(in-package #:harness-demos-mocks/app)

(defvar *rates-url* "http://rates.test" "Base URL of the rates service.")
(defvar *max-age* 60 "Seconds a cached rate stays fresh.")

(defvar *cache* (make-hash-table :test 'equal) "currency -> (rate . fetched-at)")
(defvar *cache-lock* (bt2:make-lock :name "rate cache"))

(defun clear-cache ()
  (bt2:with-lock-held (*cache-lock*) (clrhash *cache*)))

(defun rate-url (currency)
  (format nil "~a/rate/~a" *rates-url* currency))

(defun parse-rate (text)
  "\"1.0842\" -> 5421/5000, exactly."
  (let* ((text (string-trim '(#\Space #\Newline #\Return) text))
         (dot (position #\. text))
         (whole (parse-integer text :end dot))
         (frac (if dot (subseq text (1+ dot)) "")))
    (+ whole (if (plusp (length frac))
                 (/ (parse-integer frac) (expt 10 (length frac)))
                 0))))

(defun fetch-rate (currency)
  "Ask the rates service for CURRENCY per US dollar (a rational)."
  (let ((response (http:get (rate-url currency)
                            :headers '(("Accept" . "text/plain")))))
    (http:raise-for-status response)
    (parse-rate (http:response-text response))))

(defun now-seconds ()
  "Unix seconds from the datetime-protocol clock."
  (dt:instant-seconds (dt:now)))

(defun cached-rate (currency)
  "The rate for CURRENCY, fetched again once it is *MAX-AGE* seconds old."
  (let* ((now (now-seconds))
         (hit (bt2:with-lock-held (*cache-lock*) (gethash currency *cache*))))
    (if (and hit (< (- now (cdr hit)) *max-age*))
        (car hit)
        (let ((rate (fetch-rate currency)))
          (bt2:with-lock-held (*cache-lock*)
            (setf (gethash currency *cache*) (cons rate now)))
          rate))))

(declaim (inline to-cents))
(defun to-cents (usd-cents rate)
  (round (* usd-cents rate)))

(defun quote-price (usd-cents currency)
  "USD-CENTS in CURRENCY: (values cents currency rate)."
  (let ((rate (cached-rate currency)))
    (values (to-cents usd-cents rate) currency rate)))

(defun fetch-rates (currencies)
  "Fetch every currency at once, one thread each: ((currency . rate) ...)."
  (let ((threads (mapcar (lambda (c)
                           (bt2:make-thread (lambda () (fetch-rate c))
                                            :name (format nil "rate ~a" c)))
                         currencies)))
    (mapcar (lambda (c th) (cons c (bt2:join-thread th))) currencies threads)))

(defun quote-or-page (usd-cents currency)
  "QUOTE-PRICE, or NIL after paging on-call when the rates service fails."
  (handler-case (quote-price usd-cents currency)
    (error ()
      ;; PAGE-ONCALL comes from the ops module, called through the symbol.
      (funcall 'page-oncall (format nil "rates down for ~a" currency))
      nil)))
