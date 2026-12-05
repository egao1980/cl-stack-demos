;;;; A tour of rove 0.12.1's rove/property: property-based tests with
;;;; shrinking (egao1980/rove#9, cl-stack#589). Failing properties are the
;;;; point, so every run goes through CHECK-PROPERTY (a PROPERTY-RESULT) or a
;;;; Rove run whose report is captured: nothing here makes the demo exit
;;;; nonzero. Results with a known answer are checked; the summary reports
;;;; the mismatches.

(in-package #:harness-demos-property)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun show (value &optional (width 64))
  "VALUE printed readably on one line, cut to WIDTH characters."
  (let ((s (let ((*print-pretty* nil)) (prin1-to-string value))))
    (if (> (length s) width)
        (format nil "~a... (~d chars)" (subseq s 0 (- width 4)) (length s))
        s)))

(defun show-unreadable (x)
  "X on one line, with SBCL object addresses {...} dropped so runs compare."
  (let ((s (if (stringp x) x (let ((*print-pretty* nil)) (princ-to-string x)))))
    (with-output-to-string (o)
      (loop with skip = nil for c across s
            do (cond ((char= c #\{) (setf skip t))
                     ((char= c #\}) (setf skip nil))
                     ((not skip) (write-char c o)))))))

(defun one-line (condition)
  "CONDITION's report with runs of whitespace (SBCL's multi-line type errors) as one space."
  (let ((words '()) (word '()))
    (flet ((flush () (when word (push (coerce (nreverse word) 'string) words) (setf word '()))))
      (loop for c across (princ-to-string condition)
            do (if (member c '(#\Space #\Newline #\Tab)) (flush) (push c word)))
      (flush))
    (format nil "~{~a~^ ~}" (nreverse words))))

(defconstant +seed+ 20261205
  "The fixed seed of the shrinking sections (rove's own gold tests use it too).")

(defun run-prop (generators function &rest options)
  "CHECK-PROPERTY with the fixed seed and 1000 examples unless OPTIONS say otherwise."
  (apply #'check-property generators function
         (append options (list :seed +seed+ :examples 1000))))

(defun report (result)
  "Print a PROPERTY-RESULT: object, original, shrunk, shrink count, condition."
  (out "  result:          ~a~%" result)
  (unless (property-result-passed-p result)
    (out "  first failure:   ~a~%" (show (property-result-original result)))
    (out "  shrunk to:       ~a   (~d shrink~:p)~%"
         (show (property-result-counterexample result))
         (property-result-shrinks result))
    (let ((c (property-result-condition result)))
      (when c (out "  condition:       ~a: ~a~%" (type-of c) (one-line c))))))

;;; 1. Generators ---------------------------------------------------------------

(defclass point ()
  ((x :initarg :x :reader point-x)
   (y :initarg :y :reader point-y)))

(defun point-plist (p) (list :x (point-x p) :y (point-y p)))

(defun demo-generators ()
  (out "SAMPLE draws COUNT values from a generator; the same :SEED gives the same list.~%~
        Eight values from each, seed 7:~%~%")
  (flet ((row (label gen &optional (key #'identity) (width 58))
           (out "  ~38a ~a~%" label (show (mapcar key (sample gen :count 8 :seed 7)) width))))
    (row "(gen-integer)" (gen-integer))
    (row "(gen-integer :min -5 :max 5)" (gen-integer :min -5 :max 5))
    (row "(gen-integer :min 10)" (gen-integer :min 10))
    (row "(gen-integer :max -100)" (gen-integer :max -100))
    (row "(gen-float :min 0 :max 1)" (gen-float :min 0 :max 1)
         (lambda (x) (/ (round x 1/1000) 1000.0)))
    (row "(gen-float)" (gen-float) (lambda (x) (/ (round x 1/100) 100.0)))
    (row "(gen-boolean)" (gen-boolean))
    (row "(gen-character :alphabet \"xyz\")" (gen-character :alphabet "xyz"))
    (row "(gen-string :alphabet \"ab\" :max-length 5)" (gen-string :alphabet "ab" :max-length 5))
    (row "(gen-string :max-length 4)" (gen-string :max-length 4))
    (row "(gen-list (gen-integer :min 0 :max 9)" (gen-list (gen-integer :min 0 :max 9) :max-length 4))
    (out "  ~38a~%" "           :max-length 4)")
    (row "(gen-alist (gen-element '(:a :b :c))" (gen-alist (gen-element '(:a :b :c))
                                                           (gen-integer :min 0 :max 9)
                                                           :max-length 2))
    (out "  ~38a~%" "           (gen-integer :min 0 :max 9) ...)")
    (row "(gen-instance 'point :x .. :y ..)"
         (gen-instance 'point :x (gen-integer :min 0 :max 9) :y (gen-integer :min 0 :max 9))
         (lambda (p) (list (point-x p) (point-y p))))
    (row "(gen-element '(:red :green :blue))" (gen-element '(:red :green :blue)))
    (row "(gen-constant :k)" (gen-constant :k))
    (row "(gen-one-of int-0-9 (gen-string ..))"
         (gen-one-of (gen-integer :min 0 :max 9) (gen-string :alphabet "xy" :max-length 3)))
    (row "(gen-tuple (gen-boolean) int-0-9)" (gen-tuple (gen-boolean) (gen-integer :min 0 :max 9)))
    (row "(gen-map #'* die die)" (gen-map #'* (gen-integer :min 1 :max 6) (gen-integer :min 1 :max 6)))
    (row "(gen-such-that #'evenp int-0-99)" (gen-such-that #'evenp (gen-integer :min 0 :max 99)))
    (row "(gen-bind int-0-4 (n -> n copies of n))"
         (gen-bind (gen-integer :min 0 :max 4)
                   (lambda (n) (gen-list (gen-constant n) :min-length n :max-length n)))))
  (let* ((freq (gen-frequency (list 9 (gen-constant :common))
                              (list 1 (gen-constant :rare))
                              (list 0 (gen-constant :never))))
         (draws (sample freq :count 2000 :seed 7)))
    (out "~%  gen-frequency weights 9 : 1 : 0 over 2000 draws: :common ~d, :rare ~d, :never ~d~%"
         (count :common draws) (count :rare draws) (count :never draws))
    (check (count :never draws) 0 "weight 0 never drawn")
    (check (< 1700 (count :common draws) 1900) t ":common near 90%"))
  ;; Bounds and shapes over 500 draws each.
  (check (every (lambda (x) (<= -5 x 5)) (sample (gen-integer :min -5 :max 5) :count 500 :seed 1))
         t "integer bounds")
  (check (every (lambda (x) (>= x 10)) (sample (gen-integer :min 10) :count 500 :seed 1)) t "min 10")
  (check (every (lambda (x) (<= x -100)) (sample (gen-integer :max -100) :count 500 :seed 1)) t "max -100")
  (check (every (lambda (x) (and (typep x 'double-float) (<= 0 x 1)))
                (sample (gen-float :min 0 :max 1) :count 500 :seed 1))
         t "float bounds")
  (check (every (lambda (s) (and (<= (length s) 5) (every (lambda (c) (find c "ab")) s)))
                (sample (gen-string :alphabet "ab" :max-length 5) :count 500 :seed 1))
         t "string alphabet and length")
  (check (every #'evenp (sample (gen-such-that #'evenp (gen-integer)) :count 500 :seed 1)) t "such-that")
  (check (every (lambda (l) (and l (every (lambda (n) (= n (length l))) l)))
                (remove nil (sample (gen-bind (gen-integer :min 0 :max 4)
                                              (lambda (n) (gen-list (gen-constant n)
                                                                    :min-length n :max-length n)))
                                    :count 200 :seed 1)))
         t "bind: list of n copies of n")
  (let ((a (sample (gen-list (gen-integer)) :count 20 :seed 42))
        (b (sample (gen-list (gen-integer)) :count 20 :seed 42))
        (c (sample (gen-list (gen-integer)) :count 20 :seed 43)))
    (out "~%  seed 42 twice: ~:[different~;the same 20 lists~]; seed 43: ~:[the same lists~;different lists~]~%"
         (equal a b) (not (equal a c)))
    (check (equal a b) t "same seed, same sample")
    (check (equal a c) nil "other seed, other sample"))
  (out "  Bounds, alphabets, lengths, such-that and bind checked over 200-500 draws each.~%"))

;;; 2. Properties that hold --------------------------------------------------------

(defun demo-passing ()
  (out "CHECK-PROPERTY runs a function on values drawn from its generators and returns~%~
        a PROPERTY-RESULT. These hold, so every example passes.~%~%")
  (flet ((row (label gens fn &rest options)
           (let ((r (apply #'check-property gens fn :seed +seed+ options)))
             (out "  ~44a ~a~%" label r)
             (check (property-result-passed-p r) t label)
             (check (property-result-counterexample r) nil (format nil "~a: no counterexample" label))
             r)))
    (row "reverse of reverse is the list" (list (gen-list (gen-integer)))
         (lambda (l) (equal l (reverse (reverse l)))))
    (row "sort is idempotent" (list (gen-list (gen-integer)))
         (lambda (l) (let ((s (sort (copy-list l) #'<)))
                       (equal s (sort (copy-list s) #'<)))))
    (row "sort keeps elements, ascending" (list (gen-list (gen-integer :min -9 :max 9)))
         (lambda (l) (let ((s (sort (copy-list l) #'<)))
                       (and (every (lambda (x) (= (count x l) (count x s))) l)
                            (every #'<= s (rest s))))))
    (row "x + y = y + x (floats, :examples 500)" (list (gen-float) (gen-float))
         (lambda (x y) (= (+ x y) (+ y x))) :examples 500)
    (row "rle-decode undoes rle-encode (correct)" (list (gen-string :alphabet "ab"))
         (lambda (s) (string= s (rle-decode (rle-encode s)))) :examples 1000)
    (row "merge-sorted = sort of append (correct)" (list (gen-list (gen-integer)) (gen-list (gen-integer)))
         (lambda (a b) (let ((a (sort a #'<)) (b (sort b #'<)))
                         (equal (merge-sorted a b) (sort (append a b) #'<))))
         :examples 1000)
    (let ((r (row "assoc finds each key's first entry (alist)"
                  (list (gen-alist (gen-element '(:a :b :c)) (gen-integer)))
                  (lambda (a) (every (lambda (e) (eq (assoc (car e) a) (find (car e) a :key #'car))) a)))))
      (check (property-result-examples-run r) 100 "default *property-examples* = 100"))))

;;; 3. Real bugs, shrunk ------------------------------------------------------------

(defun rle-ok-p (s)
  (string= s (rle-decode-buggy (rle-encode s))))

(defun merge-ok-p (a b)
  (let ((a (sort (copy-list a) #'<)) (b (sort (copy-list b) #'<)))
    (equal (merge-sorted-buggy a b) (sort (append (copy-list a) (copy-list b)) #'<))))

(defparameter *cases*
  ;; name, generators thunk, property, key turning the counterexample
  ;; (argument list) into Hypothesis's shape, expected minimum
  (list
   (list "int-lt-1000" (lambda () (list (gen-integer))) (lambda (x) (< x 1000)) #'first 1000)
   (list "sum-lt-1000" (lambda () (list (gen-list (gen-integer :min 0))))
         (lambda (l) (< (reduce #'+ l) 1000)) #'first '(1000))
   (list "string-no-a" (lambda () (list (gen-string))) (lambda (s) (not (find #\a s))) #'first "a")
   (list "float-lt-1.5" (lambda () (list (gen-float))) (lambda (x) (< x 1.5d0)) #'first 2d0)
   (list "list-len-lt-3" (lambda () (list (gen-list (gen-integer))))
         (lambda (l) (< (length l) 3)) #'first '(0 0 0))
   (list "pair-ordered" (lambda () (list (gen-tuple (gen-integer) (gen-integer))))
         (lambda (p) (<= (first p) (second p))) #'first '(0 -1))
   (list "rle-roundtrip" (lambda () (list (gen-string :alphabet "ab"))) #'rle-ok-p #'first "aaaaaaaaaa")
   (list "merge-sorted" (lambda () (list (gen-list (gen-integer)) (gen-list (gen-integer))))
         #'merge-ok-p #'identity '((0) (0)))
   (list "error-above-10" (lambda () (list (gen-integer)))
         (lambda (x) (when (> x 10) (error "boom at ~d" x)) t) #'first 11)))

(defun run-case (name)
  (destructuring-bind (gens fn key expected) (rest (assoc name *cases* :test #'string=))
    (let ((r (run-prop (funcall gens) fn)))
      (values r (funcall key (property-result-counterexample r)) expected))))

(defun demo-bugs ()
  (out "Each property is false. The first failing example is random and often large;~%~
        shrinking replays the generators on smaller choices until no smaller example~%~
        fails. Seed ~d, up to 1000 examples.~%" +seed+)
  (dolist (spec '(("int-lt-1000" "(< x 1000), x from (gen-integer)")
                  ("sum-lt-1000" "sum of a list of naturals < 1000")
                  ("string-no-a" "a string has no #\\a")
                  ("float-lt-1.5" "(< x 1.5d0), x from (gen-float)")
                  ("list-len-lt-3" "a list has fewer than 3 elements")
                  ("pair-ordered" "(gen-tuple int int) is ordered: x <= y")
                  ("rle-roundtrip" "BUG: decode(encode(s)) = s, one-digit decoder")
                  ("merge-sorted" "BUG: merge of sorted a, b = sort (a ++ b), ties drop")))
    (destructuring-bind (name label) spec
      (multiple-value-bind (r minimum expected) (run-case name)
        (out "~%  ~a~%" label)
        (report r)
        (check (property-result-passed-p r) nil (format nil "~a fails" name))
        (check minimum expected (format nil "~a minimum" name)))))
  (multiple-value-bind (r) (run-case "rle-roundtrip")
    (let ((s (first (property-result-counterexample r))))
      (out "~%  The RLE bug, on the shrunk string: (rle-encode ~s) = ~s. The buggy decoder~%~
            ~2@Treads the count 1, writes #\\0, then reads #\\a as a count:~%  ~a~%"
           s (rle-encode s)
           (handler-case (format nil "(rle-decode-buggy ~s) = ~s"
                                 (rle-encode s) (rle-decode-buggy (rle-encode s)))
             (error (c) (format nil "(rle-decode-buggy ~s) signals ~a: ~a"
                                (rle-encode s) (type-of c) (one-line c)))))))
  (multiple-value-bind (r) (run-case "merge-sorted")
    (destructuring-bind (a b) (property-result-counterexample r)
      (out "  The merge bug, on the shrunk lists: (merge-sorted-buggy ~s ~s) = ~s~%"
           a b (merge-sorted-buggy a b)))))

;;; 4. Seed replay ------------------------------------------------------------------

(defun demo-seeds ()
  (out "With no seed (*PROPERTY-SEED* NIL) each run picks a fresh one and reports it.~%~
        Rerunning with that seed, by :SEED or by binding *PROPERTY-SEED*, replays the~%~
        same first failure and the same shrunk counterexample.~%~%")
  (let* ((gens (list (gen-list (gen-integer :min 0))))
         (fn (lambda (l) (< (reduce #'+ l) 1000)))
         (first-run (let ((*property-seed* nil)) (check-property gens fn)))
         (seed (property-result-seed first-run))
         (by-key (check-property gens fn :seed seed))
         (by-special (let ((*property-seed* seed)) (check-property gens fn))))
    (out "  fresh seed:   ~d~%" seed)
    (dolist (row (list (list "first run" first-run)
                       (list ":seed seed" by-key)
                       (list "*property-seed*" by-special)))
      (destructuring-bind (label r) row
        (out "  ~16a first failure ~a  shrunk ~a~%" label
             (show (property-result-original r) 40) (show (property-result-counterexample r)))))
    (check (property-result-seed by-key) seed "replay keeps the seed")
    (check (property-result-original by-key) (property-result-original first-run) ":seed replays the first failure")
    (check (property-result-original by-special) (property-result-original first-run)
           "*property-seed* replays the first failure")
    (check (property-result-counterexample by-key) (property-result-counterexample first-run)
           "same shrunk counterexample"))
  (out "~%  The RLE property on other seeds: different first failures, the same~%~
        ~2@Tminimum. A seed that finds no run of 10 in 1000 strings passes. Since~%~
        ~2@Trove 0.12.1 a run of b's shrinks to a's too (egao1980/cl-stack#606, see 9b):~%")
  (dolist (seed '(1 2 3 4 5 6))
    (let* ((r (check-property (list (gen-string :alphabet "ab")) #'rle-ok-p :seed seed :examples 1000))
           (shrunk (first (property-result-counterexample r))))
      (if (property-result-passed-p r)
          (out "    seed ~d  ~a~%" seed r)
          (progn
            (out "    seed ~d  first failure ~a  shrunk ~s~%" seed
                 (show (first (property-result-original r)) 36) shrunk)
            (check shrunk "aaaaaaaaaa" (format nil "seed ~d: RLE minimum" seed)))))))

;;; 5. Errors and Rove assertions as failures ------------------------------------------

(defun demo-failure-kinds ()
  (out "An example fails when the function returns NIL, signals an ERROR, or a Rove~%~
        assertion inside it fails. The condition of the shrunk example is kept.~%")
  (out "~%  (lambda (x) (when (> x 10) (error \"boom at ~~d\" x)) t)~%")
  (multiple-value-bind (r minimum) (run-case "error-above-10")
    (report r)
    (check minimum 11 "error minimum")
    (check (type-of (property-result-condition r)) 'simple-error "condition type")
    (check (princ-to-string (property-result-condition r)) "boom at 11" "condition of the shrunk example"))
  (out "~%  (lambda (s) (rove:ok (not (find #\\a s))) t): the body returns T, the OK fails~%")
  (let ((r (run-prop (list (gen-string)) (lambda (s) (rove:ok (not (find #\a s))) t))))
    (report r)
    (check (property-result-counterexample r) '("a") "Rove assertion minimum"))
  (out "~%  (lambda (v) (/ 10 v)) on (gen-integer :min -3 :max 3): DIVISION-BY-ZERO~%")
  (let ((r (run-prop (list (gen-integer :min -3 :max 3)) (lambda (v) (/ 10 v)))))
    (report r)
    (check (property-result-counterexample r) '(0) "division minimum")
    (check (typep (property-result-condition r) 'division-by-zero) t "division condition")))

;;; 6. Settings: :examples, :deadline, :max-shrinks -----------------------------------------

(defun demo-settings ()
  (out "Options go to CHECK-PROPERTY as keywords, or before the FOR-ALL body; the specials~%~
        *PROPERTY-EXAMPLES* *PROPERTY-DEADLINE* *PROPERTY-MAX-SHRINKS* are the defaults.~%~%")
  (let ((calls 0))
    (check-property (list (gen-integer)) (lambda (x) (incf calls) (integerp x)) :examples 37)
    (out "  :examples 37                  -> the function ran ~d times~%" calls)
    (check calls 37 ":examples 37"))
  (let ((calls 0))
    (let ((*property-examples* 5))
      (check-property (list (gen-integer)) (lambda (x) (declare (ignore x)) (incf calls))))
    (out "  *property-examples* 5         -> ~d times~%" calls)
    (check calls 5 "*property-examples* 5"))
  (out "~%  :deadline 0.225 s per example; the body sleeps 0.05 s per unit of x, x in 0..10.~%~
        ~2@TSo x >= 5 is too slow, and the slow example shrinks like any failure:~%")
  (let* ((start (get-internal-real-time))
         (r (check-property (list (gen-integer :min 0 :max 10))
                            (lambda (x) (sleep (* x 0.05)) t)
                            :deadline 0.225 :seed 3 :examples 30))
         (c (property-result-condition r)))
    (report r)
    (when (typep c 'deadline-exceeded)
      (out "  readers:         elapsed ~,3f s, deadline ~,3f s~%"
           (deadline-exceeded-elapsed c) (deadline-exceeded-deadline c)))
    (out "  the whole run, shrinking included, took ~,1f s~%"
         (/ (- (get-internal-real-time) start) internal-time-units-per-second))
    (check (typep c 'deadline-exceeded) t "deadline condition")
    (check (property-result-counterexample r) '(5) "deadline minimum"))
  (let ((r (let ((*property-deadline* 0.02))
             (check-property (list (gen-boolean))
                             (lambda (slow) (when slow (sleep 0.05)) t)
                             :seed 1 :examples 20))))
    (out "~%  *property-deadline* 0.02, body sleeps 0.05 s when its boolean is T:~%")
    (report r)
    (check (property-result-counterexample r) '(t) "special deadline"))
  (out "~%  :max-shrinks caps the shrink steps (sum of naturals < 1000, seed ~d):~%" +seed+)
  (let ((gens (list (gen-list (gen-integer :min 0))))
        (fn (lambda (l) (< (reduce #'+ l) 1000))))
    (dolist (n '(0 1 3 10 1000))
      (let ((r (check-property gens fn :seed +seed+ :max-shrinks n)))
        (out "    :max-shrinks ~4d  shrinks ~3d  counterexample ~a~%"
             n (property-result-shrinks r) (show (property-result-counterexample r) 50))
        (check (<= (property-result-shrinks r) n) t (format nil "max-shrinks ~d respected" n))
        (when (zerop n)
          (check (property-result-counterexample r) (property-result-original r)
                 ":max-shrinks 0 keeps the first failure"))
        (when (= n 1000)
          (check (property-result-counterexample r) '((1000)) "full shrink")))))
  (let ((r (let ((*property-max-shrinks* 2))
             (check-property (list (gen-integer)) (lambda (x) (< x 1000)) :seed +seed+))))
    (out "    *property-max-shrinks* 2  on (< x 1000): ~d shrinks, ~a~%"
         (property-result-shrinks r) (show (property-result-counterexample r) 50))
    (check (<= (property-result-shrinks r) 2) t "*property-max-shrinks*")))

;;; 7. Filters: exhaustion, SKIP-EXAMPLE, PROPERTY-UNSATISFIABLE ---------------------------

(defun demo-filters ()
  (out "GEN-SUCH-THAT redraws until its predicate holds. After :MAX-TRIES misses it~%~
        signals GENERATOR-EXHAUSTED; the runner invokes its SKIP-EXAMPLE restart and~%~
        the example is dropped. If every example is dropped, CHECK-PROPERTY signals~%~
        PROPERTY-UNSATISFIABLE.~%")
  ;; a. Some examples skipped.
  (out "~%a. Multiples of 50 from 1..1000 (2% of draws), :max-tries 3, 100 examples:~%")
  (let* ((seen '())
         (outer-calls 0)
         (r (handler-bind ((generator-exhausted (lambda (c) (declare (ignore c)) (incf outer-calls))))
              (check-property (list (gen-such-that (lambda (x) (zerop (mod x 50)))
                                                   (gen-integer :min 1 :max 1000)
                                                   :max-tries 3))
                              (lambda (x) (push x seen) t)
                              :seed +seed+ :examples 100))))
    (out "  ~a~%  examples run ~d of 100, the rest skipped; values seen: ~a~%"
         r (property-result-examples-run r) (show (sort (copy-list seen) #'<) 50))
    (out "  a HANDLER-BIND around CHECK-PROPERTY saw GENERATOR-EXHAUSTED ~d times: the~%~
          ~2@Trunner's own handler is inner, so it takes the condition first.~%" outer-calls)
    (check (< 0 (property-result-examples-run r) 100) t "some examples skipped")
    (check (every (lambda (x) (zerop (mod x 50))) seen) t "only multiples of 50 reach the body")
    (check outer-calls 0 "outer handler not reached"))
  ;; b. Shrinking keeps the filter.
  (out "~%b. Shrunk values still satisfy the filter: even x, property (< x 100):~%")
  (let ((r (run-prop (list (gen-such-that #'evenp (gen-integer))) (lambda (x) (< x 100)))))
    (report r)
    (check (property-result-counterexample r) '(100) "such-that minimum"))
  ;; c. Outside the runner, SAMPLE gives up and the condition reaches the caller.
  (out "~%c. SAMPLE on a filter that never holds: after its retries GENERATOR-EXHAUSTED~%~
        ~3@Treaches the caller, with no SKIP-EXAMPLE restart there:~%")
  (handler-case
      (handler-bind ((generator-exhausted
                       (lambda (c)
                         (out "  handler-bind saw ~a~%  report:  ~a~%  readers: generator ~a, tries ~d~%  skip-example restart: ~a~%"
                              (type-of c) (show-unreadable (one-line c)) (show-unreadable (generator-exhausted-generator c))
                              (generator-exhausted-tries c) (find-restart 'skip-example c))
                         (check (generator-exhausted-tries c) 5 "tries reader")
                         (check (find-restart 'skip-example c) nil "no restart outside the runner"))))
        (sample (gen-such-that (constantly nil) (gen-integer) :max-tries 5) :count 3 :seed 1)
        (out "  !! SAMPLE returned~%")
        (check :returned :signalled "sample signals"))
    (generator-exhausted (c)
      (out "  handler-case returned it: ~a~%" (type-of c))))
  ;; d. Every example skipped.
  (out "~%d. A filter that never holds inside CHECK-PROPERTY: every example skipped:~%")
  (handler-case
      (progn (check-property (list (gen-such-that (constantly nil) (gen-integer) :max-tries 5))
                             (constantly t) :examples 10 :seed 1)
             (out "  !! CHECK-PROPERTY returned~%")
             (check :returned :signalled "unsatisfiable signals"))
    (property-unsatisfiable (c)
      (out "  ~a, a ~a: ~a~%" (type-of c)
           (if (typep c 'property-error) "PROPERTY-ERROR" "?") c)
      (check (typep c 'property-error) t "unsatisfiable is a property-error")
      (check (princ-to-string c) "Property unsatisfiable: 10 examples skipped, none run" "report")
      (out "  (property-unsatisfiable-skipped c) => ~d   (exported since rove 0.12.1, cl-stack#607)~%"
           (property-unsatisfiable-skipped c))
      (check (property-unsatisfiable-skipped c) 10 "skipped reader")))
  ;; e. Invoking SKIP-EXAMPLE ourselves.
  (out "~%e. The SKIP-EXAMPLE restart is live while the generators draw, so a GEN-MAP~%~
        ~3@Tfunction can invoke it to reject a value (here: odd numbers):~%")
  (let* ((restart-text nil)
         (seen '())
         (evens (gen-map (lambda (x)
                           (if (oddp x)
                               (let ((restart (find-restart 'skip-example)))
                                 (setf restart-text (princ-to-string restart))
                                 (invoke-restart restart))
                               x))
                         (gen-integer :min 0 :max 99)))
         (body-restart :unset)
         (r (check-property (list evens)
                            (lambda (x)
                              (push x seen)
                              (setf body-restart (find-restart 'skip-example))
                              t)
                            :seed +seed+ :examples 100)))
    (out "  restart report:  ~s~%" restart-text)
    (out "  ~a: ~d of 100 examples ran, ~d odd values reached the body~%"
         r (property-result-examples-run r) (count-if #'oddp seen))
    (out "  (find-restart 'skip-example) in the property body: ~a (no `assume`; v1 scope)~%"
         body-restart)
    (check (count-if #'oddp seen) 0 "odd values skipped")
    (check (< 20 (property-result-examples-run r) 80) t "about half skipped")
    (check restart-text "Discard this example and go on with the next one." "restart report"))
  (out "~%  A GEN-MAP that always invokes it ends the same way as (d):~%")
  (handler-case
      (check-property (list (gen-map (lambda (x) (declare (ignore x))
                                       (invoke-restart 'skip-example))
                                     (gen-integer)))
                      (constantly t) :examples 25 :seed 1)
    (property-unsatisfiable (c)
      (out "  ~a: ~a~%  skipped: ~d~%" (type-of c) c (property-unsatisfiable-skipped c))
      (check (princ-to-string c) "Property unsatisfiable: 25 examples skipped, none run" "always skipped")
      (check (property-unsatisfiable-skipped c) 25 "always skipped, reader"))))

;;; 8. FOR-ALL and DEFPROPERTY in a Rove suite ----------------------------------------------

(defun demo-rove-suite ()
  (out "src/suite.lisp is an ordinary Rove test package: REVERSE-TWICE (DEFPROPERTY) and~%~
        SORT-IS-IDEMPOTENT-AND-ORDERED (DEFTEST + FOR-ALL) hold; RLE-ROUND-TRIP and~%~
        MERGE-KEEPS-EVERY-ELEMENT find the bugs of section 3. Each FOR-ALL is one Rove~%~
        assertion. On failure it reruns the shrunk example with its assertions shown,~%~
        and names the counterexample and the seed. ROVE:RUN-SUITE, :style :spec, colors~%~
        off; its report follows unedited.~%~%")
  (let* ((output (make-string-output-stream))
         (passed (let ((rove:*enable-colors* nil)
                       (*standard-output* output))
                   (rove:run-suite :harness-demos-property/suite :style :spec)))
         (text (get-output-stream-string output)))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil) while line
            do (out "  | ~a~%" (string-right-trim " " line))))
    (out "~%  ROVE:RUN-SUITE returned ~s (two of the four tests fail, as intended).~%" passed)
    (check passed nil "suite fails")
    (check (and (search "Property holds for 200 examples" text) t) t "passing property reported")
    (check (and (search "\"aaaaaaaaaa\"" text) (search "seed 20261205" text) t) t
           "RLE counterexample and seed reported")
    (check (and (search "((0) (0))" text) t) t "merge counterexample reported")))

;;; 9. Cross-check with Python Hypothesis -----------------------------------------------------

(defun uv-available-p ()
  (handler-case (zerop (proc:run '("uv" "--version") :output nil :error-output nil :timeout 60))
    (error () nil)))

(defun hypothesis-minima ()
  "(values hypothesis-version rows) from python/xcheck.py, or NIL."
  (let ((script (namestring (asdf:system-relative-pathname "harness-demos-property" "python/xcheck.py"))))
    (multiple-value-bind (code stdout stderr)
        (proc:run (list "uv" "run" "--no-project" "--with" "hypothesis" "python" "-I" script)
                  :output :string :error-output :string :timeout 900)
      (check code 0 "uv run exit code")
      (if (/= code 0)
          (progn (out "  uv run failed: ~a~%" stderr) nil)
          (let ((form (let ((*read-eval* nil)
                            (*package* (find-package '#:harness-demos-property)))
                        (read-from-string stdout))))
            (values (first form) (rest form)))))))

(defparameter *together-cases*
  ;; 9b (egao1980/cl-stack#606, fixed in rove 0.12.1): name, generators, property
  (list
   (list "equal-pair-ge-5" (lambda () (list (gen-list (gen-integer :min 0 :max 100))))
         (lambda (l) (not (and (= (length l) 2) (= (first l) (second l)) (>= (first l) 5)))))
   (list "run-of-3" (lambda () (list (gen-string :alphabet "ab")))
         (lambda (s) (not (or (search "aaa" s) (search "bbb" s)))))
   (list "rle-roundtrip" (lambda () (list (gen-string :alphabet "ab"))) #'rle-ok-p)))

(defun demo-together (rows)
  "9b: the cases where equal values must shrink together, on seeds 1-20.
Returns an alist (name . every-failing-seed-matched-p)."
  (out "~%9b. Values that must shrink together (egao1980/cl-stack#606, fixed in rove 0.12.1).~%~
        ~4@TTwo equal naturals >= 5, a run of 3 over \"ab\", and the RLE bug (a run of 10).~%~
        ~4@TLowering one of the equal values alone makes the example pass; rove 0.12.1~%~
        ~4@Tlowers equal choices together. Seeds 1-20, 1000 examples each:~%~%")
  (let* ((names (mapcar #'first *together-cases*))
         (theirs (mapcar (lambda (n) (second (assoc n rows :test #'string=))) names))
         (hits (make-list (length names) :initial-element 0))
         (fails (make-list (length names) :initial-element 0)))
    (out "    ~4a~{ ~18a~}~%" "seed" names)
    (out "    ~4a~{ ~18a~}~%" "Hyp." (mapcar (lambda (v) (show v 18)) theirs))
    (loop for seed from 1 to 20
          do (out "    ~4d" seed)
             (loop for (name gens fn) in *together-cases*
                   for want in theirs
                   for i from 0
                   do (let ((r (check-property (funcall gens) fn :seed seed :examples 1000)))
                        (if (property-result-passed-p r)
                            (out " ~18a" "passed")
                            (let ((got (first (property-result-counterexample r))))
                              (incf (nth i fails))
                              (when (equal got want) (incf (nth i hits)))
                              (out " ~18a" (show got 18))
                              (check got want (format nil "~a seed ~d vs Hypothesis" name seed))))))
             (out "~%"))
    (out "~%")
    (loop for name in names for want in theirs for h in hits for f in fails
          do (out "    ~16a ~d of ~d failing seeds reach ~a~%" name h f (show want 18)))
    (mapcar (lambda (name h f) (cons name (and (plusp f) (= h f)))) names hits fails)))

(defun demo-hypothesis ()
  (out "python/xcheck.py has the same strategies and the same buggy RLE decoder and~%~
        merge, and asks hypothesis.find for the minimal failing value. Rove runs each~%~
        case with seed ~d and 1000 examples.~%~%" +seed+)
  (if (not (uv-available-p))
      (out "  uv not found: Hypothesis side skipped.~%")
      (multiple-value-bind (version rows) (hypothesis-minima)
        (when version
          (out "  Hypothesis ~a (uv run --with hypothesis)~%~%" version)
          (out "  ~16a ~22a ~22a ~a~%" "case" "rove/property" "Hypothesis" "same")
          (let ((same 0) (n 0))
            (dolist (row rows)
              (destructuring-bind (name theirs) row
                (when (assoc name *cases* :test #'string=)
                  (multiple-value-bind (r ours) (run-case name)
                    (declare (ignore r))
                    (let ((eq (equal ours theirs)))
                      (incf n)
                      (when eq (incf same))
                      (out "  ~16a ~22a ~22a ~:[NO~;yes~]~%" name (show ours 22) (show theirs 22) eq)
                      (check ours theirs (format nil "~a: rove vs Hypothesis" name)))))))
            (out "~%  ~d of ~d minima agree (seed ~d).~%" same n +seed+)
            (check (second (assoc "equal-pair-ge-5" rows :test #'string=)) '(5 5) "Hypothesis pair")
            (check (second (assoc "run-of-3" rows :test #'string=)) "aaa" "Hypothesis run of 3")
            ;; 9b cases not already in the table above add to the count
            (let ((new (remove-if (lambda (c) (assoc (car c) *cases* :test #'string=))
                                  (demo-together rows))))
              (out "~%  All minima: ~d of ~d match Python Hypothesis.~%"
                   (+ same (count-if #'cdr new)) (+ n (length new)))
              (check (+ same (count-if #'cdr new)) (+ n (length new)) "all minima match")))))))

;;; Entry point --------------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 110))
    (format t "~&rove ~a with rove/property, process-protocol ~a (~a ~a, ~a)~%"
            (asdf:component-version (asdf:find-system "rove"))
            (asdf:component-version (asdf:find-system "process-protocol"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. Generators and combinators, sampled" (demo-generators))
    (section "2. Properties that hold" (demo-passing))
    (section "3. Real bugs, shrunk to a minimal counterexample" (demo-bugs))
    (section "4. Seed replay" (demo-seeds))
    (section "5. Errors and Rove assertions count as failures" (demo-failure-kinds))
    (section "6. :examples, :deadline, :max-shrinks" (demo-settings))
    (section "7. Filters: GENERATOR-EXHAUSTED, SKIP-EXAMPLE, PROPERTY-UNSATISFIABLE" (demo-filters))
    (section "8. FOR-ALL and DEFPROPERTY in a Rove suite: Rove's report" (demo-rove-suite))
    (section "9. Minimal counterexamples: rove/property against Python Hypothesis" (demo-hypothesis))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
