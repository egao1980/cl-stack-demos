(defpackage #:harness-demos-property/code
  (:use #:cl)
  (:documentation "The code under test: a run-length codec and a sorted merge,
each in a correct and a buggy version.")
  (:export #:rle-encode #:rle-decode #:rle-decode-buggy
           #:merge-sorted #:merge-sorted-buggy))

(defpackage #:harness-demos-property/suite
  (:use #:cl #:rove #:rove/property #:harness-demos-property/code)
  (:documentation "A plain Rove suite of FOR-ALL and DEFPROPERTY tests (section 8)."))

(defpackage #:harness-demos-property
  (:use #:cl #:rove/property #:harness-demos-property/code)
  (:local-nicknames (#:proc #:process-protocol))
  (:export #:run-demos))
