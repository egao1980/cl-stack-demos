;;;; Section 11: an ordinary Rove suite for the app, with mocks for the HTTP
;;;; client and the clock. Five tests hold; CACHE-NEVER-REFETCHES is wrong
;;;; on purpose, to show how Rove reports a failing mock check.

(in-package #:harness-demos-mocks/suite)

(defun fake-response (status body)
  (make-instance 'http-protocol:http-response
                 :status status :body body
                 :headers (let ((h (make-hash-table :test 'equal)))
                            (setf (gethash "content-type" h) "text/plain")
                            h)))

(defun clock-at (&rest seconds)
  "A DT:NOW replacement reading SECONDS one call at a time."
  (lambda (&optional clock)
    (declare (ignore clock))
    (dt:make-instant (pop seconds))))

(defparameter +eur+ "http://rates.test/rate/EUR")

(deftest fetch-rate-asks-the-rates-service
  (with-mocked-functions ((http:get (lambda (url &rest keys)
                                      (declare (ignore url keys))
                                      (fake-response 200 "1.0842"))
                                    :as get))
    (ok (= 5421/5000 (fetch-rate "EUR")))
    (ok (mock-called-once-with-p get +eur+ :headers '(("Accept" . "text/plain"))))))

(deftest cache-expires-after-max-age
  (clear-cache)
  (with-mocked-functions ((dt:now (clock-at 1000 1030 1059 1060 1090))
                          (http:get :returns (fake-response 200 "1.0842") :as get))
    (dotimes (i 5) (quote-price 1999 "EUR"))
    (ok (= 2 (mock-call-count get)) "fetched at t=1000 and t=1060 only")))

(deftest fetch-rates-uses-one-thread-per-currency
  (with-mocked-functions ((http:get :returns (fake-response 200 "1.0") :as get))
    (fetch-rates '("EUR" "GBP" "JPY" "CHF"))
    (let ((threads (mapcar #'mock-call-thread (mock-calls get))))
      (ok (= 4 (length (remove-duplicates threads))))
      (ok (not (member (bt2:current-thread) threads))))))

(deftest outage-pages-oncall
  (clear-cache)
  (with-mocked-functions ((http:get (lambda (&rest args)
                                      (declare (ignore args))
                                      (error "connection refused")))
                          (page-oncall :create t :as page))
    (ok (null (quote-or-page 1999 "EUR")))
    (ok (mock-called-once-with-p page "rates down for EUR")))
  (ok (not (fboundp 'page-oncall)) "PAGE-ONCALL is unbound again"))

(deftest unknown-currency-signals
  (with-mocked-functions ((http:get :returns (fake-response 404 "unknown currency")))
    (ok (signals (fetch-rate "XXX") 'http:http-error))))

(deftest cache-never-refetches
  ;; Wrong on purpose: the clock passes *MAX-AGE*, so the rate is fetched twice.
  (clear-cache)
  (with-mocked-functions ((dt:now (clock-at 0 120))
                          (http:get :returns (fake-response 200 "1.0842") :as get))
    (quote-price 100 "EUR")
    (quote-price 100 "EUR")
    (ok (mock-called-once-with-p get +eur+ :headers '(("Accept" . "text/plain"))))))
