(defpackage #:coverage-sample/tests
  (:use #:cl #:rove #:coverage-sample))
(in-package #:coverage-sample/tests)

(deftest grade-test
  (ok (eq :a (grade 95)))
  (ok (eq :b (grade 80)))
  (ok (eq :c (grade 60)))
  (ok (eq :f (grade 10))))

(deftest safe-ratio-test
  (ok (= 2 (safe-ratio 6 3)))
  (ok (= 1/2 (safe-ratio 1 2))))
