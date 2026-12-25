;;;; optimize-backend-osqp 0.1.0 on cl-stack-osqp 1.0.0.0 (slice OP5b,
;;;; egao1980/cl-stack#1069): convex quadratic problems on the native OSQP
;;;; solver, next to the exact backends and to HiGHS.
;;;;
;;;; Every number printed comes from the run. OSQP computes in doubles and
;;;; iterates to a tolerance: no answer is exact, each states an accuracy, and
;;;; optimize-protocol/acceptance says whether it will do for a purpose.

(in-package #:harness-demos-optimize-osqp)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (out "~2&=== ~a ===~2%" title))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "~&!! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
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

(defmacro timed (&body body)
  "(values seconds . BODY's values)."
  (let ((start (gensym "START")) (values (gensym "VALUES")))
    `(let* ((,start (get-internal-real-time))
            (,values (multiple-value-list (progn ,@body))))
       (apply #'values
              (/ (- (get-internal-real-time) ,start) internal-time-units-per-second)
              ,values))))

(defun ms (seconds)
  (format nil "~,1f ms" (* 1000 seconds)))

(defun indented (text)
  "Print TEXT, each line four spaces in."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line do (out "    ~a~%" line))))

(defun show-problem (problem)
  "Print PROBLEM as the data it was made from, four spaces in."
  (indented (let ((*print-case* :downcase))
              (write-to-string (problem-form problem) :pretty t))))

(defun double (number)
  "NUMBER as a double, for reading."
  (float number 1d0))

(defun decimal (number)
  "NUMBER to nine decimals, as a string: the same text for doubles that
differ only in their last digits."
  (let ((text (format nil "~,9f" (double number))))
    (if (string= text "-0.000000000") "0.000000000" text)))

(defun decimals (alist)
  "ALIST, ((name . number) ...), with each number as DECIMAL gives it."
  (format nil "~{~a~^, ~}"
          (loop for (name . number) in alist
                collect (format nil "~(~a~) = ~a" name (decimal number)))))

(defun largest-difference (found expected)
  "The largest |f - e| / max(1, |e|) over two alists in the same order, as a
rational."
  (loop for (nil . f) in found
        for (nil . e) in expected
        maximize (/ (abs (- f e)) (max 1 (abs e)))))

(defun relative-difference (a b)
  "|A - B| relative to max(1, |B|)."
  (/ (abs (- a b)) (max 1 (abs b))))

(defun exponent (number)
  "NUMBER in scientific notation with one decimal; \"0\" for zero."
  (if (zerop number) "0" (format nil "~,1e" (float number 1f0))))

;;; Backends ------------------------------------------------------------------

(defun osqp (&rest initargs)
  (apply #'make-instance 'osqp:osqp-backend initargs))

(defun exact-qp ()
  (make-instance 'qp:qp-backend))

(defun simplex ()
  (make-instance 'simplex:simplex-backend))

(defun highs ()
  (make-instance 'highs:highs-backend))

(defun statistic (backend key)
  (getf (osqp:osqp-backend-statistics backend) key))

(defun show-statistics (backend)
  "The statistics of the last solve on BACKEND, one line."
  (let ((statistics (osqp:osqp-backend-statistics backend)))
    (out "  statistics: status ~s, polish ~s, ~d iteration~:p in ~d run~:p~%"
         (getf statistics :status) (getf statistics :polish)
         (getf statistics :iterations) (getf statistics :runs))
    (out "              primal residual ~a, dual residual ~a, duality gap ~a~%"
         (exponent (getf statistics :prim-res)) (exponent (getf statistics :dual-res))
         (exponent (getf statistics :duality-gap)))))

(defun solve-accepting (problem backend)
  "PROBLEM on BACKEND; an OSQP-NOT-CONVERGED is answered with ACCEPT-ANSWER.
Two values: the solution, and how often the condition was signalled."
  (let ((signalled 0))
    (values (handler-bind ((osqp:osqp-not-converged
                             (lambda (condition)
                               (incf signalled)
                               (osqp:accept-answer condition))))
              (solve problem :backend backend))
            signalled)))

;;; 1. A convex quadratic problem ---------------------------------------------

(defun mix-problem ()
  "The point of a region nearest to (3, 3, 0), with a cross term: minimise
(x - 3)^2 + (y - 3)^2 + z^2 + x z on x + 2y <= 4 (edge), x + y + z = 7/2
(level), x, y >= 0 and 0 <= z <= 1/2. The optimum is (5/2, 3/4, 1/4), worth
6, with the duals -15/4 on edge and 3 on level."
  (make-problem
   :variables '((x :lower 0) (y :lower 0) (z :lower 0 :upper 1/2))
   :constraints '((:constraint edge (<= (+ x (* 2 y)) 4))
                  (:constraint level (= (+ x y z) 7/2)))
   :objective '(:minimize (+ (square (- x 3)) (square (- y 3)) (square z) (* x z)))))

(defun demo-qp ()
  (let* ((problem (mix-problem))
         (backend (osqp))
         (solution (solve problem :backend backend))
         (exact (solve problem :backend (exact-qp))))
    (out "The problem, as data:~%~%")
    (show-problem problem)
    (out "~%  requirements ~s, capabilities of the backend ~s~%~%"
         (problem-requirements problem) (backend-capabilities backend))
    (out "(solve problem :backend (make-instance 'osqp-backend)):~%~%")
    (out "  status     ~s~%" (solution-status solution))
    (out "  values     ~a~%" (decimals (solution-values solution)))
    (out "  objective  ~a~%" (decimal (solution-objective solution)))
    (out "  duals      ~a~%" (decimals (solution-duals solution)))
    (out "  solution-exact-p ~s, solution-accuracy ~s (~a)~%"
         (solution-exact-p solution) (solution-accuracy solution)
         (exponent (solution-accuracy solution)))
    (show-statistics backend)
    (out "~%A value is the double OSQP gave, as the rational it is: x is~%  ~s~%~
          The accuracy is the 1d-6 the backend was made with, also as a rational, and~%~
          is relative to max(1, |number|).~%~%"
         (cdr (assoc 'x (solution-values solution))))
    (out "The exact backend optimize-backend-qp on the same problem:~%~%")
    (out "  values     ~{~(~a~) = ~a~^, ~}~%"
         (loop for (name . value) in (solution-values exact) collect name collect value))
    (out "  objective  ~a~%" (solution-objective exact))
    (out "  duals      ~{~(~a~) = ~a~^, ~}~%"
         (loop for (name . value) in (solution-duals exact) collect name collect value))
    (out "~%  largest difference of a value: ~:[more than 1e-9~;below 1e-9~], far inside the stated 1e-6:~%  ~
      OSQP polished the answer (polish ~s).~%"
         (< (largest-difference (solution-values solution) (solution-values exact)) 1/1000000000)
         (statistic backend :polish))
    (check (solution-status solution) :optimal "qp: status")
    (check (solution-exact-p solution) nil "qp: not exact")
    (check (solution-accuracy solution) (rational 1d-6) "qp: accuracy" :test #'=)
    (check (statistic backend :status) :solved "qp: OSQP status")
    (check (solution-values exact) '((x . 5/2) (y . 3/4) (z . 1/4)) "qp: exact values")
    (check (mapcar #'car (solution-duals solution)) (mapcar #'car (solution-duals exact))
           "qp: the same rows have duals")
    (check (< (largest-difference (solution-values solution) (solution-values exact)) 1/1000000)
           t "qp: values within the accuracy")
    (check (< (largest-difference (solution-duals solution) (solution-duals exact)) 1/1000000)
           t "qp: duals within the accuracy")
    (check (< (relative-difference (solution-objective solution) (solution-objective exact))
              1/1000000)
           t "qp: objective within the accuracy")))

;;; 2. Acceptance -------------------------------------------------------------

(defun demo-accept ()
  (let* ((problem (mix-problem))
         (solution (solve problem :backend (osqp))))
    (out "The answer of section 1 is not exact and carries no proof. Whether it will~%~
          do is a question about the purpose, answered by optimize-protocol/acceptance:~%~
          the facts of the answer, each number an interval of rationals as wide as the~%~
          stated accuracy, and criteria in Datalog. Three of the ~d facts:~%~%"
         (length (acceptance:answer-facts solution)))
    (let ((facts (acceptance:answer-facts solution)))
      (dolist (pattern '((:status) (:accuracy) (:at-most :row)))
        (let ((fact (find-if (lambda (fact) (equal (subseq fact 0 (length pattern)) pattern))
                             facts)))
          (when fact (out "    ~(~s~)~%" fact)))))
    (out "~%(judge solution), the default criteria: there is an answer, and no row or~%~
          bound lies wholly outside its limit.~%~%")
    (let ((judgement (acceptance:judge solution)))
      (with-input-from-string (in (with-output-to-string (s)
                                    (acceptance:explain-judgement judgement s)))
        (loop for line = (read-line in nil) while line do (out "    ~a~%" line)))
      (check (acceptance:judgement-accepted-p judgement) t "accept: default criteria"))
    (out "~%The purpose of this run, as two more facts: a cost of at most 6.01, and an~%~
          answer no coarser than 1/1000.~%~%")
    (let ((judgement (acceptance:judge solution :facts '((:at-most :objective 0 601/100)
                                                         (:accuracy-limit 1/1000)))))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) t "accept: purpose met"))
    (out "~%A stricter purpose, (:accuracy-limit 1/1000000000): the answer states 1e-6.~%~%")
    (let ((judgement (acceptance:judge solution :facts '((:accuracy-limit 1/1000000000)))))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) nil "accept: accuracy limit refused"))
    (out "~%Another, (:strict :row): a row that only may hold is not good enough. The row~%~
          `edge' is tight, so its limit 4 lies inside the interval of x + 2y.~%~%")
    (let ((judgement (acceptance:judge solution :facts '((:strict :row)))))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) nil "accept: strict rows refused"))
    (out "~%ACCEPT returns the solution or signals OPTIMIZE-NOT-ACCEPTED. With~%~
          (:accuracy-limit 1/1000000000):~%~%")
    (let* ((restarts '())
           (answer (handler-bind
                       ((acceptance:optimize-not-accepted
                          (lambda (condition)
                            (out "  ~a signalled; its report:~%" (type-of condition))
                            (indented (princ-to-string condition))
                            (setf restarts
                                  (loop for name in '(continue use-value use-backend)
                                        when (find-restart name condition) collect name))
                            (out "  restarts: ~{~a~^, ~}~%" restarts)
                            (out "  the handler calls (USE-BACKEND qp-backend): solve again, exactly~%~%")
                            (use-backend (exact-qp) condition))))
                     (multiple-value-list
                      (acceptance:accept solution :facts '((:accuracy-limit 1/1000000000)))))))
      (destructuring-bind (accepted judgement) answer
        (indented (acceptance:judgement-explanation judgement))
        (out "~%  the answer returned: exact-p ~s, accuracy ~s, values ~{~(~a~) = ~a~^, ~}, objective ~a~%"
             (solution-exact-p accepted) (solution-accuracy accepted)
             (loop for (name . value) in (solution-values accepted) collect name collect value)
             (solution-objective accepted))
        (check restarts '(continue use-value use-backend) "accept: restarts")
        (check (solution-exact-p accepted) t "accept: exact after use-backend")
        (check (acceptance:judgement-accepted-p judgement) t "accept: accepted after use-backend")
        (check (solution-objective accepted) 6 "accept: optimum after use-backend" :test #'=)))))

;;; 3. Least-squares layouts --------------------------------------------------
;;;
;;; N panels share a width, as in the tests of optimize-backend-osqp: each
;;; panel has a least width (a lower bound), the widths add up to the whole
;;; (the one required row), and each panel has a width it would like, a weak
;;; wish with a weight; the weak level is squared.

(defun make-generator (seed)
  "A function of one argument N: the next pseudo-random integer in [0, N)."
  (let ((state (mod (+ (* seed 7919) 104729) 2147483647)))
    (lambda (n)
      (setf state (mod (* state 48271) 2147483647))
      (mod (floor state 16) n))))

(defun numbered-name (prefix index)
  (intern (format nil "~a~d" prefix index) '#:harness-demos-optimize-osqp))

(defun layout-data (seed panels)
  "Four values for the layout SEED names: the least widths, the wished
widths, the weights and the whole width, with room above the least widths."
  (let* ((next (make-generator seed))
         (least (loop repeat panels collect (+ 20 (funcall next 40))))
         (wishes (loop for l in least collect (+ l (funcall next 200))))
         (weights (loop repeat panels collect (1+ (funcall next 4))))
         (width (+ (reduce #'+ least) (* panels (+ 10 (funcall next 60))))))
    (values least wishes weights width)))

(defun layout-problem (seed panels)
  "The layout SEED names, of PANELS panels PANEL0, PANEL1, ..."
  (multiple-value-bind (least wishes weights width) (layout-data seed panels)
    (let ((names (loop for i below panels collect (numbered-name "PANEL" i))))
      (make-problem
       :variables (loop for name in names for l in least collect (list name :lower l))
       :constraints (cons `(:constraint total (= (+ ,@names) ,width))
                          (loop for name in names
                                for wish in wishes
                                for weight in weights
                                for i from 0
                                collect `(:constraint ,(numbered-name "WISH" i)
                                                      (= ,name ,wish)
                                                      :strength (:weak ,weight))))
       :violation :squared))))

(defun layout-optimum (seed panels)
  "The optimal widths of the layout SEED names, exact, in panel order, worked
out without a solver: with a multiplier L on the sum, panel i takes
max(least_i, wish_i - L / (2 w_i)); the sum falls as L grows, piece by piece
linear, so the L at which it is the width is found in exact arithmetic."
  (multiple-value-bind (least wishes weights width) (layout-data seed panels)
    (flet ((widths (multiplier)
             (loop for l in least
                   for wish in wishes
                   for weight in weights
                   collect (max l (- wish (/ multiplier (* 2 weight)))))))
      (let* ((breaks (sort (remove-duplicates
                            (loop for l in least
                                  for wish in wishes
                                  for weight in weights
                                  collect (* 2 weight (- wish l))))
                           #'<))
             (multiplier
               (if (<= (reduce #'+ (widths (first breaks))) width)
                   (/ (- (reduce #'+ wishes) width)
                      (loop for weight in weights sum (/ 1 (* 2 weight))))
                   (loop for (low high) on breaks
                         for at-low = (reduce #'+ (widths low))
                         for at-high = (reduce #'+ (widths high))
                         when (<= at-high width)
                           return (+ low (* (- high low)
                                            (/ (- at-low width) (- at-low at-high))))))))
        (widths multiplier)))))

(defparameter *layout-sizes* '(25 50 100 200)
  "Panels of the layouts solved on both backends.")

(defparameter *exact-limit* 30
  "Seconds: a layout the exact backend is expected to take longer on is not
run on it.")

(defun demo-layout ()
  (let ((small (layout-problem 3 3)))
    (out "N panels share a width. Each has a least width (a lower bound), the widths~%~
          add up to the whole (the one required row), and each would like a width of~%~
          its own: a weak wish with a weight, the weak level squared. With 3 panels:~%~%")
    (show-problem small)
    (out "~%  requirements ~s~%~%" (problem-requirements small))
    (out "Neither backend has :strengths: the protocol solves the problem by stages,~%~
          the required rows first, then the weak level with what the first stage~%~
          fixed. A staged answer states no accuracy and has no duals:~%~%")
    (multiple-value-bind (solution signalled) (solve-accepting small (osqp))
      (let ((exact (solve small :backend (exact-qp))))
        (out "  OSQP   ~a~%         exact-p ~s, accuracy ~s, duals ~s, OSQP-NOT-CONVERGED ~d time~:p~%"
             (decimals (solution-values solution)) (solution-exact-p solution)
             (solution-accuracy solution) (solution-duals solution) signalled)
        (out "  exact  ~{~(~a~) = ~a~^, ~}~%~%"
             (loop for (name . value) in (solution-values exact) collect name collect value))
        (check (mapcar #'cdr (solution-values exact)) (layout-optimum 3 3) "layout: 3 panels exact")
        (check (< (largest-difference (solution-values solution) (solution-values exact)) 1/1000)
               t "layout: 3 panels on OSQP"))))
  (out "One SOLVE each, seed = panels. `difference' is the largest |OSQP - exact|~%~
        relative to max(1, |exact|) over the widths, against the exact backend's~%~
        answer and against the optimum worked out without a solver (LAYOUT-OPTIMUM).~%~
        `row' is how far OSQP's widths are from adding up to the whole. A handler~%~
        answers OSQP-NOT-CONVERGED with ACCEPT-ANSWER; `not conv.' counts the signals.~%~%")
  (out "  panels  rows  exact qp      OSQP        times faster  difference    to optimum    row         not conv.~%")
  (let ((last-exact nil) (total-signals 0) (solves 0))
    (flet ((row (panels exact-p)
             (let* ((problem (layout-problem panels panels))
                    (optimum (loop for i from 0
                                   for width in (layout-optimum panels panels)
                                   collect (cons (numbered-name "PANEL" i) width)))
                    (width (nth-value 3 (layout-data panels panels)))
                    (expected (and last-exact (* 16 last-exact)))
                    (run-exact (and exact-p (or (null expected) (<= expected *exact-limit*)))))
               (multiple-value-bind (exact-seconds exact)
                   (if run-exact (timed (solve problem :backend (exact-qp))) (values nil nil))
                 (multiple-value-bind (seconds solution signalled)
                     (timed (solve-accepting problem (osqp)))
                   (let* ((found (solution-values solution))
                          (to-optimum (largest-difference found optimum))
                          (sum (reduce #'+ found :key #'cdr)))
                     (incf total-signals signalled)
                     (incf solves)
                     (when exact-seconds (setf last-exact exact-seconds))
                     (out "  ~6d  ~4d  ~12a  ~10a  ~12a  ~12a  ~12a  ~10a  ~d~%"
                          panels (1+ panels)
                          (cond (exact-seconds (ms exact-seconds))
                                (exact-p "skipped")
                                (t "not run"))
                          (ms seconds)
                          (if (and exact-seconds (plusp seconds))
                              (format nil "~d" (round exact-seconds seconds))
                              "")
                          (if exact
                              (exponent (largest-difference found (solution-values exact)))
                              "")
                          (exponent to-optimum)
                          (exponent (relative-difference sum width))
                          signalled)
                     (when (and exact-p (not run-exact))
                       (out "          the exact backend was skipped at ~d panels: its time grows about 16 times~%          ~
      when the row doubles, so ~a at ~d panels would be more than ~d s here~%"
                            panels (ms last-exact) (floor panels 2) *exact-limit*))
                     (check (solution-status solution) :optimal (format nil "layout ~d: status" panels))
                     (check (solution-exact-p solution) nil (format nil "layout ~d: not exact" panels))
                     (check (< to-optimum 1/1000) t (format nil "layout ~d: within 1/1000 of the optimum" panels))
                     (when exact
                       (check (solution-values exact) optimum
                              (format nil "layout ~d: the exact backend finds the optimum" panels)))))))))
      (dolist (panels *layout-sizes*) (row panels t))
      (row 1000 nil))
    (out "~%OSQP-NOT-CONVERGED was signalled ~d time~:p in these ~d solves.~%" total-signals solves)
    (out "The exact backend is not run at 1000 panels: at 16 times a doubling it would~%~
          take hours. OSQP's answer there is compared with the optimum worked out by~%~
          hand, and is within 1/1000 of it, as at every size.~%")))

;;; 4. Linear problems --------------------------------------------------------

(defun generated-problem (seed variables constraints)
  "The generator of the optimize tour (../../src/demo.lisp), form for form:
every variable in [0, 10], each row holds at a point chosen first, a random
objective. Feasible and bounded by construction."
  (let ((state (+ 12345 (* 7919 seed))))
    (flet ((next (n)
             (setf state (mod (+ (* state 1103515245) 12345) 2147483648))
             (mod (floor state 65536) n)))
      (let* ((names (loop for j below variables collect (numbered-name "X" j)))
             (point (loop repeat variables collect (next 11))))
        (make-problem
         :variables (loop for name in names collect (list name :lower 0 :upper 10))
         :constraints
         (loop for i below constraints
               collect (let* ((coefficients (loop repeat variables collect (- (next 10) 3)))
                              (at-point (reduce #'+ (mapcar #'* coefficients point))))
                         `(<= (+ ,@(loop for c in coefficients for name in names
                                         unless (zerop c) collect `(* ,c ,name)))
                              ,(+ at-point (next 20)))))
         :objective `(:maximize (+ ,@(loop for name in names collect `(* ,(+ 1 (next 9)) ,name)))))))))

(defparameter *linear-sizes* '((10 10) (20 20) (40 60))
  "Variables and constraints of the generated linear problems.")

(defun demo-linear ()
  (out "A linear problem is a quadratic one without curvature, and OSQP takes it.~%~
        The generated problems of the optimize tour, same seeds and sizes, on the~%~
        exact simplex, on HiGHS (a simplex in doubles) and on OSQP (ADMM, a~%~
        first-order method). `objective' is the difference from the exact optimum,~%~
        relative to max(1, |optimum|). One run each.~%~%")
  (out "                          | time                                | objective              | OSQP~%")
  (out "  variables  constraints  | simplex      HiGHS       OSQP        | HiGHS       OSQP       | iterations  status   polish          accepted~%")
  (loop for (variables constraints) in *linear-sizes*
        for problem = (generated-problem variables variables constraints)
        for backend = (osqp)
        do (multiple-value-bind (exact-seconds exact) (timed (solve problem :backend (simplex)))
             (multiple-value-bind (highs-seconds highs) (timed (solve problem :backend (highs)))
               (multiple-value-bind (seconds solution signalled)
                   (timed (solve-accepting problem backend))
                 (let* ((optimum (solution-objective exact))
                        (difference (relative-difference (solution-objective solution) optimum))
                        (judgement
                          (acceptance:judge
                           solution
                           :facts `((:accuracy-limit 1/1000)
                                    (:at-least :objective 0 ,optimum)
                                    (:at-most :objective 0 ,optimum)))))
                   (out "  ~9d  ~11d  | ~11a  ~10a  ~10a  | ~10a  ~9a  | ~10d  ~7s  ~14s  ~:[no~;yes~]~[~:;, not converged~]~%"
                        variables constraints (ms exact-seconds) (ms highs-seconds) (ms seconds)
                        (exponent (relative-difference (solution-objective highs) optimum))
                        (exponent difference)
                        (statistic backend :iterations) (statistic backend :status)
                        (statistic backend :polish)
                        (acceptance:judgement-accepted-p judgement) signalled)
                   (check (solution-status solution) (solution-status exact)
                          (format nil "linear ~dx~d: status" variables constraints))
                   (check (< difference (solution-accuracy solution)) t
                          (format nil "linear ~dx~d: objective within the stated accuracy"
                                  variables constraints))
                   (check (acceptance:judgement-accepted-p judgement) t
                          (format nil "linear ~dx~d: accepted" variables constraints)))))))
  (out "~%`accepted' is JUDGE with the facts of the accepted conformance suite: no~%~
      coarser than 1/1000, and the interval of the objective holds the exact~%~
      optimum. OSQP is a first-order method: it takes thousands of iterations on~%~
      these problems, and its polishing step then lands on the vertex. Between~%~
      the two float solvers HiGHS is the one made for linear problems; the exact~%~
      simplex is the slow one from 40 variables on.~%"))

;;; 5. Failure paths ----------------------------------------------------------

(defun crowded-problem ()
  "x + y <= 2 (a), x >= 2 (b), 2y >= 1 (c): b and c need x + y >= 5/2."
  (make-problem
   :variables '(x y)
   :constraints '((:constraint a (<= (+ x y) 2))
                  (:constraint b (>= x 2))
                  (:constraint c (>= (* 2 y) 1)))
   :objective '(:minimize (+ (square x) (square y)))))

(defun downhill-problem ()
  "Minimise x + y^2 on x <= 3 (c), y >= 0: curvature in y only, and x falls
for ever."
  (make-problem
   :variables '(x (y :lower 0))
   :constraints '((:constraint c (<= x 3)))
   :objective '(:minimize (+ x (square y)))))

(defun demo-failures ()
  (out "Infeasible: x + y <= 2 (a), x >= 2 (b), 2y >= 1 (c).~%~%")
  (let* ((problem (crowded-problem))
         (backend (osqp))
         (solution (solve problem :backend backend))
         (exact (solve problem :backend (exact-qp)))
         (multipliers (getf (rest (solution-certificate solution)) :multipliers)))
    (out "  status ~s (the exact backend: ~s), values ~s, accuracy ~a~%"
         (solution-status solution) (solution-status exact) (solution-values solution)
         (exponent (solution-accuracy solution)))
    (out "  multipliers  ~a~%" (decimals multipliers))
    (show-statistics backend)
    (out "~%  OSQP's certificate of primal infeasibility, divided by its largest entry:~%  ~
      a - b - c/2 reads x + y - x - y <= 2 - 2 - 1/2, that is 0 <= -1/2.~%~%")
    (check (solution-status solution) :infeasible "infeasible: status")
    (check (solution-status exact) :infeasible "infeasible: exact status")
    (check (statistic backend :status) :primal-infeasible "infeasible: OSQP status")
    (check (mapcar #'car multipliers) '(a b c) "infeasible: rows of the certificate")
    (check (< (largest-difference multipliers '((a . 1) (b . -1) (c . -1/2))) 1/1000) t
           "infeasible: multipliers"))
  (out "Unbounded: minimise x + y^2 on x <= 3, y >= 0.~%~%")
  (let* ((problem (downhill-problem))
         (backend (osqp))
         (solution (solve problem :backend backend))
         (exact (solve problem :backend (exact-qp)))
         (certificate (rest (solution-certificate solution)))
         (ray (getf certificate :ray)))
    (out "  status ~s (the exact backend: ~s), accuracy ~a~%"
         (solution-status solution) (solution-status exact)
         (exponent (solution-accuracy solution)))
    (out "  point  ~{~(~a~) = ~a~^, ~}~%  ray    ~a (zeros are left out)~%"
         (loop for (name . value) in (getf certificate :values) collect name collect value)
         (decimals ray))
    (out "  statistics: ~d runs, the last with status ~s~%"
         (statistic backend :runs) (statistic backend :status))
    (out "~%  OSQP reports a direction of descent without end; the backend then runs the~%  ~
      rows with a zero objective for a feasible point, so two runs.~%~%")
    (check (solution-status solution) :unbounded "unbounded: status")
    (check (solution-status exact) :unbounded "unbounded: exact status")
    (check (statistic backend :runs) 2 "unbounded: runs")
    (check (and (equal (mapcar #'car ray) '(x)) (< (largest-difference ray '((x . -1))) 1/1000))
           t "unbounded: ray"))
  (out "Not converged: the problem of section 1 with :settings '(:max-iter 5). The~%~
        backend never returns an unconverged answer on its own: it signals~%~
        OSQP-NOT-CONVERGED, an error, inside the restarts CONTINUE and ACCEPT-ANSWER.~%~%")
  (let* ((problem (mix-problem))
         (backend (osqp :settings '(:max-iter 5)))
         (restarts '())
         (solution
           (handler-bind
               ((osqp:osqp-not-converged
                  (lambda (condition)
                    (out "  ~a signalled; its report:~%" (type-of condition))
                    (out "    status ~s after ~d iterations, primal residual ~a, dual residual ~a~%"
                         (osqp:osqp-not-converged-status condition)
                         (getf (osqp:osqp-not-converged-statistics condition) :iterations)
                         (exponent (getf (osqp:osqp-not-converged-statistics condition) :prim-res))
                         (exponent (getf (osqp:osqp-not-converged-statistics condition) :dual-res)))
                    (setf restarts (loop for name in '(continue osqp:accept-answer)
                                         when (find-restart name condition) collect name))
                    (out "  restarts: ~{~a~^, ~}~%" restarts)
                    (out "  the handler calls (ACCEPT-ANSWER condition)~%~%")
                    (osqp:accept-answer condition))))
             (solve problem :backend backend))))
    (out "  status ~s, values ~a~%" (solution-status solution) (decimals (solution-values solution)))
    (out "  stated accuracy ~a: 100 times the largest of the residuals and the gap OSQP~%  ~
      measured. The answer says how little it is worth: y and z are below their~%  ~
      lower bound 0.~%~%"
         (exponent (solution-accuracy solution)))
    (out "  (judge solution), the default criteria. Intervals that wide contradict nothing:~%~%")
    (let ((judgement (acceptance:judge solution)))
      (indented (first (uiop:split-string (acceptance:judgement-explanation judgement)
                                          :separator '(#\Newline))))
      (check (acceptance:judgement-accepted-p judgement) t "not converged: default criteria"))
    (out "~%  (judge solution :facts '((:accuracy-limit 1/1000))), a purpose that names an accuracy:~%~%")
    (let ((judgement (acceptance:judge solution :facts '((:accuracy-limit 1/1000)))))
      (indented (first (uiop:split-string (acceptance:judgement-explanation judgement)
                                          :separator '(#\Newline))))
      (dolist (result (acceptance:judgement-results judgement))
        (out "      ~:[failed~;held~] ~(~s~)~%" (cdr result) (car result)))
      (check (acceptance:judgement-accepted-p judgement) nil "not converged: accuracy limit refused"))
    (check restarts '(continue osqp:accept-answer) "not converged: restarts")
    (check (solution-status solution) :optimal "not converged: accepted status")
    (check (> (solution-accuracy solution) 1/1000) t "not converged: coarse"))
  (out "~%The same solve with a handler that calls (CONTINUE condition): OSQP runs on~%~
        from where it stopped, 5 iterations more each time.~%~%")
  (let* ((problem (mix-problem))
         (backend (osqp :settings '(:max-iter 5)))
         (signalled 0)
         (solution (handler-bind ((osqp:osqp-not-converged
                                    (lambda (condition)
                                      (incf signalled)
                                      (continue condition))))
                     (solve problem :backend backend))))
    (out "  OSQP-NOT-CONVERGED signalled ~d time~:p, each answered with CONTINUE~%" signalled)
    (out "  status ~s, values ~a~%" (solution-status solution) (decimals (solution-values solution)))
    (out "  stated accuracy ~a~%" (exponent (solution-accuracy solution)))
    (show-statistics backend)
    (check (plusp signalled) t "continue: signalled")
    (check (solution-status solution) :optimal "continue: status")
    (check (solution-accuracy solution) (rational 1d-6) "continue: accuracy" :test #'=)
    (check (< (largest-difference (solution-values solution) '((x . 5/2) (y . 3/4) (z . 1/4)))
              1/1000000)
           t "continue: values")))

;;; run-demos -----------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 120)
        ;; Symbols of the problems print without a package prefix.
        (*package* (find-package '#:harness-demos-optimize-osqp))
        ;; No default backend: every call below names its own.
        (*optimize-backend* nil))
    (flet ((version (system) (asdf:component-version (asdf:find-system system))))
      (format t "~&optimize-protocol ~a, optimize-backend-osqp ~a, cl-stack-osqp ~a (OSQP ~a),~%~
                 optimize-backend-qp ~a, optimize-backend-simplex ~a, optimize-backend-highs ~a (~a ~a)~%"
              (version "optimize-protocol") (version "optimize-backend-osqp")
              (version "cl-stack-osqp") (cl-stack-osqp:version)
              (version "optimize-backend-qp") (version "optimize-backend-simplex")
              (version "optimize-backend-highs")
              (lisp-implementation-type) (lisp-implementation-version)))
    (section "1. A convex quadratic problem on OSQP: doubles, a stated accuracy, statistics"
      (demo-qp))
    (section "2. Good enough: the acceptance criteria judge the answer" (demo-accept))
    (section "3. Least-squares layouts: OSQP and the exact QP backend" (demo-layout))
    (section "4. Linear problems: OSQP, HiGHS and the exact simplex" (demo-linear))
    (section "5. Failure paths: infeasible, unbounded, OSQP-NOT-CONVERGED and its restarts"
      (demo-failures))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
