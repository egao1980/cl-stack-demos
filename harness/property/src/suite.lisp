;;;; Section 8: an ordinary Rove suite. Two properties hold, two fail.
;;;; RUN-DEMOS runs it with ROVE:RUN-SUITE and prints Rove's own report.

(in-package #:harness-demos-property/suite)

(defproperty reverse-twice ((l (gen-list (gen-integer))))
  :examples 200
  (equal l (reverse (reverse l))))

(deftest sort-is-idempotent-and-ordered
  (for-all ((l (gen-list (gen-integer :min -50 :max 50))))
    :examples 200
    (let ((once (sort (copy-list l) #'<)))
      (and (equal once (sort (copy-list once) #'<))
           (apply #'<= most-negative-fixnum once)))))

(defproperty rle-round-trip ((s (gen-string :alphabet "ab")))
  :seed 20261205 :examples 1000
  (string= s (rle-decode-buggy (rle-encode s))))

;; Rove assertions inside the body: the shrunk example is rerun with
;; them reported, so Rove shows the failing OK with its values.
(deftest merge-keeps-every-element
  (for-all ((a (gen-list (gen-integer))) (b (gen-list (gen-integer))))
    :seed 20261205 :examples 1000
    (let ((a (sort (copy-list a) #'<))
          (b (sort (copy-list b) #'<)))
      (ok (equal (merge-sorted-buggy a b)
                 (sort (append (copy-list a) (copy-list b)) #'<)))
      t)))
