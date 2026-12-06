(defpackage #:coverage-sample
  (:use #:cl)
  (:export #:grade #:safe-ratio #:grade-label))
(in-package #:coverage-sample)

;;; Well tested: every branch has a test.
(defun grade (score)
  "The letter for a 0-100 SCORE."
  (cond ((>= score 90) :a)
        ((>= score 75) :b)
        ((>= score 50) :c)
        (t :f)))

;;; Tested, but never with a zero divisor: the first branch is never taken.
(defun safe-ratio (a b)
  "A / B, or NIL when B is zero."
  (if (zerop b)
      nil
      (/ a b)))

;;; No test at all.
(defun grade-label (letter)
  "A word for LETTER."
  (case letter
    (:a "excellent")
    (:b "good")
    (:c "pass")
    (t "fail")))
