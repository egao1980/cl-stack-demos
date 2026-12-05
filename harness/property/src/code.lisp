;;;; The code under test. python/xcheck.py has the same functions, so
;;;; Hypothesis shrinks the same bugs.

(in-package #:harness-demos-property/code)

(defun rle-encode (string)
  "\"aaab\" => \"3a1b\": each run as its length in decimal, then the character."
  (with-output-to-string (out)
    (loop with i = 0
          while (< i (length string))
          do (let* ((c (char string i))
                    (j (or (position c string :start i :test-not #'char=)
                           (length string))))
               (format out "~d~c" (- j i) c)
               (setf i j)))))

(defun rle-decode (code)
  "Inverse of RLE-ENCODE: reads every digit of a count."
  (with-output-to-string (out)
    (loop with i = 0
          while (< i (length code))
          do (let ((end (position-if-not #'digit-char-p code :start i)))
               (loop repeat (parse-integer code :start i :end end)
                     do (write-char (char code end) out))
               (setf i (1+ end))))))

(defun rle-decode-buggy (code)
  "The bug: reads one digit per count, so a run of 10 or more breaks."
  (with-output-to-string (out)
    (loop with i = 0
          while (< i (length code))
          do (loop repeat (digit-char-p (char code i))
                   do (write-char (char code (1+ i)) out))
             (incf i 2))))

(defun merge-sorted (a b)
  "Merge two ascending lists of integers."
  (loop with out = '()
        while (and a b)
        do (if (<= (first a) (first b))
               (push (pop a) out)
               (push (pop b) out))
        finally (return (nconc (nreverse out) a b))))

(defun merge-sorted-buggy (a b)
  "The bug: on a tie it keeps one copy and drops the other."
  (loop with out = '()
        while (and a b)
        do (cond ((< (first a) (first b)) (push (pop a) out))
                 ((< (first b) (first a)) (push (pop b) out))
                 (t (push (pop a) out) (pop b)))
        finally (return (nconc (nreverse out) a b))))
