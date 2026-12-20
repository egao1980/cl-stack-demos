;;;; A plain Rove suite for section 4. COUNTER wraps every deftest, STORE
;;;; (with its TMP-DIR) the whole package. PUT-THEN-GET-WRONG fails on
;;;; purpose: its COUNTER is still torn down, and the suite goes on.

(in-package #:harness-demos-fixtures/suite)

(use-fixtures :suite store)
(use-fixtures :each counter)

(deftest put-then-get
  (let ((file (fixture-value 'store)))
    (store-put file :a 1)
    (ok (eql 1 (store-get file :a)))))

(deftest put-then-get-wrong
  (let ((file (fixture-value 'store)))
    (store-put file :b 2)
    (ok (eql 3 (store-get file :b))
        "wrong on purpose")))

(deftest same-store-new-counter
  (ok (eql 2 (store-get (fixture-value 'store) :b))
      "the :suite store is shared")
  (ok (integerp (fixture-value 'counter)) "a fresh :each counter"))
