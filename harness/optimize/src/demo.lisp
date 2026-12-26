;;;; A tour of optimize-protocol on optimize-backend-simplex. Sections 1 to 6
;;;; (slice OP0, egao1980/cl-stack#1065, protocol 0.1.0): a production plan
;;;; written as data, its exact optimum, duals and certificate; an infeasible
;;;; variant with its Farkas certificate and irreducible core; an unbounded
;;;; variant with its ray; the conditions and their restarts; solve times.
;;;; Sections 7 to 10 (slice OP1, protocol 0.2.0) are in layout.lisp,
;;;; sections 11 to 15 (slice OP2, protocol 0.3.0) in quadratic.lisp,
;;;; sections 16 to 21 (slice OP3, protocol 0.5.0) in integer.lisp and
;;;; sections 22 to 27 (slice OP7, protocol 0.6.0) in region.lisp;
;;;; RUN-DEMOS below runs them all.
;;;;
;;;; Every number printed comes from the run. Each answer of the simplex
;;;; backend is checked by CHECK-CERTIFICATE, and the small ones against the
;;;; reference backend of optimize-protocol/conformance (vertex enumeration).

(in-package #:harness-demos-optimize)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (out "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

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
  (format nil "~,1f ms" (* 1000.0 seconds)))

;;; The plan ------------------------------------------------------------------

(defparameter *variables*
  '((chairs :lower 0) (tables :lower 0) (shelves :lower 0)))

(defparameter *capacity*
  '((:constraint carpentry (<= (+ (* 2 chairs) (* 4 tables) (* 3 shelves)) 120))
    (:constraint finishing (<= (+ chairs (* 2 tables) (* 2 shelves)) 70))
    (:constraint wood      (<= (+ (* 3 chairs) (* 6 tables) (* 2 shelves)) 150))))

(defparameter *contract*
  '((:constraint shelf-contract (>= shelves 5))))

(defparameter *profit*
  '(:maximize (+ (* 30 chairs) (* 70 tables) (* 45 shelves))))

(defun plan ()
  "A week in a workshop: hours and wood are limited, one contract is fixed."
  (make-problem :variables *variables*
                :constraints (append *capacity* *contract*)
                :objective *profit*))

(defun big-order-plan ()
  "The plan with an order for 35 tables: more carpentry than the week has."
  (make-problem :variables *variables*
                :constraints (append *capacity* *contract*
                                     '((:constraint big-order (>= tables 35))))
                :objective *profit*))

(defun unlimited-plan ()
  "The plan with no capacity rows: profit has no bound."
  (make-problem :variables *variables* :constraints *contract* :objective *profit*))

(defun simplex ()
  (make-instance 'simplex:simplex-backend))

(defun reference ()
  (make-instance 'conf:reference-backend))

(defun show-solution (solution)
  (out "  status     ~s~%" (solution-status solution))
  (when (solution-values solution)
    (out "  values     ~{~a~^, ~}~%"
         (loop for (name . value) in (solution-values solution)
               collect (format nil "~(~a~) = ~a" name value))))
  (when (solution-objective solution)
    (out "  objective  ~a~%" (solution-objective solution)))
  (when (solution-duals solution)
    (out "  duals      ~{~a~^, ~}~%"
         (loop for (id . dual) in (solution-duals solution)
               collect (format nil "~(~s~) ~a" id dual)))))

;;; 1. The plan ---------------------------------------------------------------

(defun demo-plan ()
  (let* ((problem (plan))
         (backend (simplex)))
    (out "The problem is data. PROBLEM-FORM:~%~%")
    (let ((*print-case* :downcase) (*print-right-margin* 78))
      (pprint (problem-form problem))
      (terpri))
    (check (problem-form (read-problem (problem-form problem))) (problem-form problem)
           "round trip through READ-PROBLEM")
    (out "~%PROBLEM-ROWS, the normal form every backend and the checker share~%~
          (constraints, then bounds):~%")
    (let ((*print-case* :downcase))
      (dolist (row (problem-rows problem))
        (destructuring-bind (id relation terms rhs) row
          (out "  ~22s ~{~a~^ + ~} ~a ~a~%" id
               (loop for (name . coefficient) in terms
                     collect (format nil "~a ~(~a~)" coefficient name))
               relation rhs))))
    (out "~%SOLVE on a simplex-backend, capabilities ~s:~%" (backend-capabilities backend))
    (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
      (show-solution solution)
      (out "  statistics ~s, ~a~%" (simplex:simplex-backend-statistics backend) (ms seconds))
      (check (solution-status solution) :optimal "plan status")
      (check (solution-exact-p solution) t "plan is exact")
      (check (every #'rationalp (mapcar #'cdr (solution-values solution))) t "rational values")
      (out "~%A dual is what one more unit of a row's right-hand side is worth:~%")
      (loop for (id . dual) in (solution-duals solution)
            do (out "  one more unit of ~(~s~) changes the profit by ~a~%" id dual))
      (let ((oracle (solve problem :backend (reference))))
        (out "~%The reference backend (vertex enumeration) agrees: ~s, objective ~a.~%"
             (solution-status oracle) (solution-objective oracle))
        (check (solution-objective solution) (solution-objective oracle) "plan optimum" :test #'eql))
      (out "~%Exact arithmetic: maximise x + y under 3x + y <= 1 and x + 3y <= 1 gives~%")
      (let ((third (solve (make-problem :variables '(x y)
                                        :constraints '((<= (+ (* 3 x) y) 1) (<= (+ x (* 3 y)) 1))
                                        :objective '(:maximize (+ x y)))
                          :backend backend)))
        (out "  x = ~a, y = ~a, objective ~a (rationals, not 0.25 and 0.5).~%"
             (solution-value third 'x) (solution-value third 'y) (solution-objective third))
        (check (solution-objective third) 1/2 "exact half" :test #'eql)
        (check (solution-value third 'x) 1/4 "exact quarter" :test #'eql))
      (out "A float in a problem is read as its exact value: 0.5d0 is ~s.~%"
           (nth-value 1 (linear-form '(+ x 0.5d0)))))))

;;; 2. The certificate --------------------------------------------------------

(defun verdict (problem certificate)
  (multiple-value-list (check-certificate problem certificate)))

(defun change-entry (certificate key name new)
  "CERTIFICATE with the entry NAME under KEY set to NEW."
  (let ((copy (copy-tree certificate)))
    (setf (cdr (assoc name (getf (rest copy) key) :test #'equal)) new)
    copy))

(defun demo-certificate ()
  (let* ((problem (plan))
         (solution (solve problem :backend (simplex)))
         (certificate (solution-certificate solution)))
    (out "SOLUTION-CERTIFICATE is a plain list: the values and a dual solution.~%~%")
    (let ((*print-case* :downcase) (*print-right-margin* 78))
      (pprint certificate)
      (terpri))
    (out "~%CHECK-CERTIFICATE needs no backend and no search: every row holds at the~%~
          values, the dual signs are right, the duals combine the rows into the~%~
          objective, and both sides give the same number.~%~%")
    (multiple-value-bind (seconds accepted) (timed (check-certificate problem certificate))
      (out "  the backend's certificate          => ~s (~a)~%" accepted (ms seconds))
      (check accepted t "certificate accepted"))
    (flet ((refused (label damaged reason)
             (let ((result (verdict problem damaged)))
               (out "  ~36a => ~{~s~^, ~}~%" label result)
               (check result (list nil reason) label))))
      (let* ((values (getf (rest certificate) :values))
             (duals (getf (rest certificate) :duals))
             (tables (cdr (assoc 'tables values)))
             (first-dual (first duals)))
        (refused "one more table than the optimum"
                 (change-entry certificate :values 'tables (+ tables 1)) :infeasible-point)
        (refused "one table fewer (feasible, worse)"
                 (change-entry certificate :values 'tables (- tables 1)) :duality-gap)
        (refused "a dual with the wrong sign"
                 (change-entry certificate :duals (car first-dual) (- (cdr first-dual))) :dual-sign)
        (refused "a dual doubled"
                 (change-entry certificate :duals (car first-dual) (* 2 (cdr first-dual))) :stationarity)
        (refused "a variable left out"
                 (list :optimal :values (rest values) :duals duals) :malformed)
        (refused "an unknown row id"
                 (list :optimal :values values :duals (acons 'no-such-row 1 duals)) :malformed)))))

;;; 3. Infeasible: why not ----------------------------------------------------

(defun demo-infeasible ()
  (let* ((problem (big-order-plan))
         (backend (simplex))
         (solution (solve problem :backend backend)))
    (out "The same plan with an order for 35 tables. Infeasible is an answer, not an~%error:~%")
    (show-solution solution)
    (check (solution-status solution) :infeasible "big order status")
    (check (solution-status (solve problem :backend (reference))) :infeasible "oracle status")
    (let ((certificate (solution-certificate solution)))
      (out "~%The certificate is a set of Farkas multipliers. Multiply each row by its~%~
            multiplier and add them up: the variables cancel and what is left reads~%~
            0 <= a negative number.~%~%")
      (let ((*print-case* :downcase) (*print-right-margin* 78))
        (pprint certificate)
        (terpri))
      (let ((sum 0) (rows (problem-rows problem)))
        (loop for (id . y) in (getf (rest certificate) :multipliers)
              do (incf sum (* y (fourth (find id rows :key #'first :test #'equal)))))
        (out "~%  sum of multiplier x right-hand side = ~a~%" sum)
        (check (minusp sum) t "Farkas sum is negative"))
      (out "  CHECK-CERTIFICATE => ~s~%"
           (check (check-certificate problem certificate) t "Farkas certificate accepted")))
    (out "~%INFEASIBLE-CORE names the rows that cannot hold together. Bounds are rows~%~
          too, with the ids (:lower x) and (:upper x).~%~%")
    (multiple-value-bind (core infeasible-p) (infeasible-core problem :backend backend)
      (let ((*print-case* :downcase))
        (out "  irreducible core (:minimal t)  ~s~%" core)
        (out "  any core (:minimal nil)        ~s~%"
             (infeasible-core problem :backend backend :minimal nil)))
      (check infeasible-p t "core second value")
      (check (solution-status (solve (restrict-problem problem core) :backend backend))
             :infeasible "the core alone is infeasible")
      (out "~%Irreducible: without any one of its rows the rest can hold.~%")
      (dolist (id core)
        (let ((status (solution-status
                       (solve (restrict-problem problem (remove id core :test #'equal))
                              :backend backend))))
          (let ((*print-case* :downcase))
            (out "  without ~22s => ~s~%" id status))
          (check (eq status :infeasible) nil (format nil "core without ~s" id)))))
    (multiple-value-bind (core infeasible-p) (infeasible-core (plan) :backend backend)
      (out "~%The feasible plan has no core: ~s, ~s.~%" core infeasible-p)
      (check (list core infeasible-p) '(nil nil) "feasible plan core"))))

;;; 4. Unbounded --------------------------------------------------------------

(defun demo-unbounded ()
  (let* ((problem (unlimited-plan))
         (solution (solve problem :backend (simplex)))
         (certificate (solution-certificate solution)))
    (out "The plan with no capacity rows. Unbounded is an answer too:~%")
    (show-solution solution)
    (check (solution-status solution) :unbounded "unlimited status")
    (check (solution-status (solve problem :backend (reference))) :unbounded "oracle status")
    (out "~%Its certificate is a feasible point and a ray: a direction that keeps every~%~
          row and improves the objective for ever.~%~%")
    (let ((*print-case* :downcase) (*print-right-margin* 78))
      (pprint certificate)
      (terpri))
    (out "~%  CHECK-CERTIFICATE => ~s~%"
         (check (check-certificate problem certificate) t "ray certificate accepted"))
    (let ((result (verdict (plan) certificate)))
      (out "  the same certificate against the plan with capacity rows => ~{~s~^, ~}~%" result)
      (check (first result) nil "ray refused on the bounded plan"))))

;;; 5. Conditions and restarts ------------------------------------------------

(defun demo-conditions ()
  (let ((problem (plan))
        (backend (simplex)))
    (out "A problem that is not linear is refused when it is made:~%")
    (handler-case (make-problem :variables '(x y) :constraints '((<= (* x y) 4)))
      (optimize-syntax-error (c)
        (out "  OPTIMIZE-SYNTAX-ERROR: ~a~%    form   ~s~%    reason ~a~%"
             c (optimize-syntax-error-form c) (optimize-syntax-error-reason c))
        (check (typep c 'optimize-error) t "syntax error is an optimize-error")))
    (out "~%No backend: OPTIMIZE-NO-BACKEND, and the restart USE-BACKEND supplies one.~%")
    (let* ((*optimize-backend* nil)
           (signalled '())
           (solution (handler-bind ((optimize-no-backend
                                      (lambda (c)
                                        (push (type-of c) signalled)
                                        (use-backend backend c))))
                       (solve problem))))
      (out "  signalled ~s, then USE-BACKEND => ~s, objective ~a~%"
           signalled (solution-status solution) (solution-objective solution))
      (check signalled '(optimize-no-backend) "no-backend signalled once")
      (check (solution-status solution) :optimal "use-backend result"))
    (out "~%An integer variable needs a backend with :INTEGER. The simplex backend has it~%~
          since 0.2.0 (section 16); the Cassowary backend does not:~%")
    (let ((integer-plan (make-problem :variables '((tables :lower 0 :kind :integer))
                                      :constraints '((<= (* 4 tables) 30))
                                      :objective '(:maximize tables))))
      (out "  PROBLEM-REQUIREMENTS ~s~%" (problem-requirements integer-plan))
      (handler-case (solve integer-plan :backend (cassowary))
        (optimize-unsupported (c)
          (out "  OPTIMIZE-UNSUPPORTED: ~a~%    missing ~s~%" c (optimize-unsupported-missing c))
          (check (optimize-unsupported-missing c) '(:integer) "missing capability"))
        (:no-error (&rest values)
          (declare (ignore values))
          (check :returned :signalled "an integer problem on the Cassowary backend"))))
    (out "~%A budget counts simplex iterations. Unhandled, the answer is a :BUDGET~%~
          solution; OPTIMIZE-BUDGET-EXCEEDED is not an error.~%")
    (let ((short (solve problem :backend backend :budget 1)))
      (out "  :budget 1 => ~s, values ~s~%" (solution-status short) (solution-values short))
      (check (solution-status short) :budget "budget 1 status"))
    (let* ((reports '())
           (solution (handler-bind ((optimize-budget-exceeded
                                      (lambda (c)
                                        (push (optimize-budget-exceeded-budget c) reports)
                                        (store-value 100 c))))
                       (solve problem :backend backend :budget 1))))
      (out "  :budget 1 with a handler that calls (STORE-VALUE 100): reported ~s,~%~
            then ~s, objective ~a, ~s~%"
           (reverse reports) (solution-status solution) (solution-objective solution)
           (simplex:simplex-backend-statistics backend))
      (check (solution-status solution) :optimal "store-value result")
      (check (length reports) 1 "budget reported once"))))

;;; 6. Solve times ------------------------------------------------------------

(defun generated-problem (seed variables constraints)
  "A feasible, bounded problem: every variable in [0, 10], each row holds at
a point chosen first, a random objective. Deterministic in SEED."
  (let ((state (+ 12345 (* 7919 seed))))
    (flet ((next (n)
             (setf state (mod (+ (* state 1103515245) 12345) 2147483648))
             (mod (floor state 65536) n)))
      (let* ((names (loop for j below variables collect (intern (format nil "X~d" j) :harness-demos-optimize)))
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

(defun demo-timing ()
  (out "Generated problems: every variable in [0, 10], rows that hold at a known~%~
        point, so each is feasible and bounded. Rows counts constraints and bounds.~%~
        One run each; the check is CHECK-CERTIFICATE on the answer.~%~%")
  (out "  variables  constraints  rows  status    iterations  solve       check~%")
  (loop for (variables constraints) in '((5 5) (10 10) (20 20) (30 40) (40 60) (60 80))
        for problem = (generated-problem variables variables constraints)
        for backend = (simplex)
        do (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
             (multiple-value-bind (check-seconds accepted)
                 (timed (check-certificate problem (solution-certificate solution)))
               (out "  ~9d  ~11d  ~4d  ~8s  ~10d  ~10a  ~a~%"
                    variables constraints (length (problem-rows problem))
                    (solution-status solution)
                    (getf (simplex:simplex-backend-statistics backend) :iterations)
                    (ms seconds) (ms check-seconds))
               (check (solution-status solution) :optimal (format nil "generated ~dx~d" variables constraints))
               (check accepted t (format nil "certificate ~dx~d" variables constraints)))))
  (out "~%The reference backend on the small ones (it enumerates bases):~%")
  (loop for (variables constraints) in '((2 3) (3 3))
        for problem = (generated-problem variables variables constraints)
        do (multiple-value-bind (seconds oracle) (timed (solve problem :backend (reference)))
             (let ((solution (solve problem :backend (simplex))))
               (out "  ~dx~d: reference ~a, objective ~a; simplex objective ~a~%"
                    variables constraints (ms seconds)
                    (solution-objective oracle) (solution-objective solution))
               (check (solution-objective solution) (solution-objective oracle)
                      (format nil "oracle ~dx~d" variables constraints) :test #'eql)))))

;;; run-demos -----------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 120)
        ;; Symbols of the problems print without a package prefix.
        (*package* (find-package '#:harness-demos-optimize))
        ;; No default backend: every call below names its own.
        (*optimize-backend* nil))
    (format t "~&optimize-protocol ~a, optimize-backend-simplex ~a, optimize-backend-cassowary ~a, ~
               optimize-backend-qp ~a (~a ~a)~%"
            (asdf:component-version (asdf:find-system "optimize-protocol"))
            (asdf:component-version (asdf:find-system "optimize-backend-simplex"))
            (asdf:component-version (asdf:find-system "optimize-backend-cassowary"))
            (asdf:component-version (asdf:find-system "optimize-backend-qp"))
            (lisp-implementation-type) (lisp-implementation-version))
    (format t "sat-protocol ~a, sat-backend-cdcl ~a, logic-protocol ~a, logic-backend-datalog ~a~%"
            (asdf:component-version (asdf:find-system "sat-protocol"))
            (asdf:component-version (asdf:find-system "sat-backend-cdcl"))
            (asdf:component-version (asdf:find-system "logic-protocol"))
            (asdf:component-version (asdf:find-system "logic-backend-datalog")))
    (section "1. A production plan: data in, exact optimum and duals out" (demo-plan))
    (section "2. The certificate, checked and damaged" (demo-certificate))
    (section "3. Infeasible: Farkas certificate and irreducible core" (demo-infeasible))
    (section "4. Unbounded: a point and a ray" (demo-unbounded))
    (section "5. Conditions and restarts: USE-BACKEND, STORE-VALUE" (demo-conditions))
    (section "6. Solve times" (demo-timing))
    ;; 0.2.0, in layout.lisp.
    (section "7. Strengths and :LEX objectives, by stages and natively" (demo-strengths))
    (section "8. A layout session: window sizes, a dragged divider, an impossible width"
      (demo-layout-session))
    (section "9. Session conditions and restarts" (demo-session-conditions))
    (section "10. Times of the layout case: per pointer move, and the core" (demo-layout-times))
    ;; 0.3.0 and the QP backend, in quadratic.lisp.
    (section "11. A quadratic objective: least squares, a projection, KKT certificates"
      (demo-quadratic))
    (section "12. Squared against absolute levels: share the space" (demo-squared-levels))
    (section "13. The layout with squared wishes, a re-solving session on the QP backend"
      (demo-squared-layout))
    (section "14. Not convex, not quadratic: conditions and restarts" (demo-quadratic-conditions))
    (section "15. Times of the exact QP backend" (demo-quadratic-times))
    ;; 0.5.0, branch and bound and the SAT bridge, in integer.lisp.
    (section "16. Integer and Boolean variables: branch and bound to a proof" (demo-integer))
    (section "17. A budgeted run: :FEASIBLE, a bound and a gap, judged for its purpose"
      (demo-budgeted))
    (section "18. 0-1 problems through the SAT bridge, and back" (demo-bridge))
    (section "19. Coarseness relative to an estimate" (demo-coarseness))
    (section "20. Integer problems: conditions and restarts" (demo-integer-conditions))
    (section "21. Times of branch and bound and of the SAT bridge" (demo-integer-times))
    ;; 0.6.0, the region of a problem, in region.lisp.
    (section "22. Implied bounds: the range a width can take" (demo-implied-bounds))
    (section "23. Entailment: a constraint that follows, and evidence a checker reads"
      (demo-entailment))
    (section "24. Projection: some of the variables alone, in one canonical form" (demo-projection))
    (section "25. Why a row of a projection holds" (demo-why))
    (section "26. The region: conditions and restarts" (demo-region-conditions))
    (section "27. Times of bounds, entailment and projection" (demo-region-times))
    ;; 0.9.0, in short-form.lisp.
    (section "28. The short form: WITH-SOLUTION" (demo-short-form))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
