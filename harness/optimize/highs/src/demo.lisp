;;;; optimize-backend-highs 0.1.0 on cl-stack-highs 1.16.1.0 (slice OP5a,
;;;; egao1980/cl-stack#1068): the problems of the OP0 tour (../src/demo.lisp)
;;;; on the native HiGHS solver, next to the exact simplex backend.
;;;;
;;;; Every number printed comes from the run. HiGHS computes in doubles, the
;;;; backend turns them into rationals, and CHECK-CERTIFICATE, which is exact
;;;; and uses no backend, says whether the answer is proved.

(in-package #:harness-demos-optimize-highs)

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
  (format nil "~,1f ms" (* 1000 seconds)))

(defun seconds (seconds)
  (format nil "~,2f s" seconds))

(defun verdict (problem solution)
  "What the exact checker says of SOLUTION's certificate, as a string."
  (multiple-value-bind (accepted reason)
      (check-certificate problem (solution-certificate solution))
    (format nil "~s~@[, ~s~]" accepted reason)))

;;; The plan of the OP0 tour ----------------------------------------------------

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

(defun simplex ()
  (make-instance 'simplex:simplex-backend))

(defun highs (&rest initargs)
  (apply #'make-instance 'highs:highs-backend initargs))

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

;;; Generated problems ----------------------------------------------------------

(defun generated-problem (seed variables constraints)
  "The generator of the OP0 tour, form for form, so that the same SEED and
sizes give the same problem: every variable in [0, 10], each row holds at a
point chosen first, a random objective."
  (let ((state (+ 12345 (* 7919 seed))))
    (flet ((next (n)
             (setf state (mod (+ (* state 1103515245) 12345) 2147483648))
             (mod (floor state 65536) n)))
      (let* ((names (loop for j below variables
                          collect (intern (format nil "X~d" j) :harness-demos-optimize-highs)))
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

(defun transportation-problem (seed sources sinks)
  "Minimise the cost of shipping from SOURCES supplies to SINKS demands:
variables Xi-j >= 0, one equality per source and per sink. The optimum is
known before any solver runs: a flow is chosen first (north-west corner rule),
then prices u_i and v_j, and each cost is u_i + v_j on a used cell and more on
an unused one, so the flow is optimal and the prices prove it. Two values:
the problem and its optimal objective. It is the construction of the tests of
optimize-backend-highs."
  (let ((state (mod (+ (* (1+ seed) 2654435761) 12345) 4294967296)))
    (flet ((next (n)
             (setf state (mod (+ (* state 1103515245) 12345) 4294967296))
             (mod (ash state -16) n))
           (cell (i j) (intern (format nil "X~d-~d" i j) :harness-demos-optimize-highs))
           (line (prefix i) (intern (format nil "~a~d" prefix i) :harness-demos-optimize-highs)))
      (let* ((supplies (loop repeat sources collect (+ 5 (next 26))))
             (demands (loop repeat sinks collect (+ 5 (next 26))))
             (difference (- (reduce #'+ supplies) (reduce #'+ demands))))
        (if (plusp difference)
            (incf (car (last demands)) difference)
            (incf (car (last supplies)) (- difference)))
        (let ((flow (make-array (list sources sinks) :initial-element 0))
              (cost (make-array (list sources sinks))))
          ;; north-west corner: a feasible flow whose support is a forest
          (let ((left (coerce supplies 'vector)) (wanted (coerce demands 'vector)) (i 0) (j 0))
            (loop while (and (< i sources) (< j sinks))
                  do (let ((amount (min (aref left i) (aref wanted j))))
                       (setf (aref flow i j) amount)
                       (decf (aref left i) amount)
                       (decf (aref wanted j) amount)
                       (if (zerop (aref left i)) (incf i) (incf j)))))
          (let ((u (loop repeat sources collect (- (next 21) 10)))
                (v (loop repeat sinks collect (- (next 21) 10))))
            (dotimes (i sources)
              (dotimes (j sinks)
                (setf (aref cost i j)
                      (+ (nth i u) (nth j v)
                         (if (plusp (aref flow i j)) 0 (1+ (next 9))))))))
          (values
           (make-problem
            :variables (loop for i below sources
                             append (loop for j below sinks collect (list (cell i j) :lower 0)))
            :constraints
            (append
             (loop for i below sources for supply in supplies
                   collect `(:constraint ,(line "S" i)
                                         (= (+ ,@(loop for j below sinks collect (cell i j))) ,supply)))
             (loop for j below sinks for demand in demands
                   collect `(:constraint ,(line "D" j)
                                         (= (+ ,@(loop for i below sources collect (cell i j))) ,demand))))
            :objective `(:minimize (+ ,@(loop for i below sources
                                              append (loop for j below sinks
                                                           collect `(* ,(aref cost i j) ,(cell i j)))))))
           (loop for i below sources
                 sum (loop for j below sinks sum (* (aref cost i j) (aref flow i j))))))))))

;;; Child Lisps ----------------------------------------------------------------
;;;
;;; Two things cannot be shown inside this image: the exact simplex on a
;;; problem it does not finish (it cannot be stopped from outside), and a
;;; load of cl-stack-highs without its native library (it is loaded already).
;;; Each runs in a child Lisp started with process-protocol.

(defun dependency-name (spec)
  "The system name in an ASDF dependency SPEC, or NIL when it does not apply."
  (etypecase spec
    ((or string symbol) (asdf:coerce-name spec))
    (cons (ecase (first spec)
            (:version (asdf:coerce-name (second spec)))
            (:feature (and (uiop:featurep (second spec)) (dependency-name (third spec))))
            (:require nil)))))

(defun system-directories (name &key except)
  "The source directories of the system NAME and of all it depends on, as
namestrings, without those of the systems named in EXCEPT."
  (let ((seen '()) (directories '()))
    (labels ((visit (name)
               (unless (member name seen :test #'string=)
                 (push name seen)
                 (let ((system (asdf:find-system name nil)))
                   (when system
                     (let ((directory (asdf:system-source-directory system)))
                       (when (and directory
                                  (not (member (asdf:primary-system-name name) except
                                               :test #'string=)))
                         (pushnew (namestring directory) directories :test #'string=)))
                     (dolist (spec (append (asdf:system-defsystem-depends-on system)
                                           (asdf:system-depends-on system)))
                       (let ((dependency (dependency-name spec)))
                         (when dependency (visit dependency)))))))))
      (visit name))
    (nreverse directories)))

(defun source-registry (directories)
  "A CL_SOURCE_REGISTRY value: DIRECTORIES and nothing else."
  (with-standard-io-syntax
      (prin1-to-string `(:source-registry
                         ,@(loop for directory in directories collect `(:directory ,directory))
                         :ignore-inherited-configuration))))

(defun run-child (script directories &key environment (timeout 300) ros-options)
  "Load SCRIPT, a file of this system, in a child Lisp that finds systems in
DIRECTORIES only. Three values: the exit code, standard output and error
output as strings. At TIMEOUT seconds the child and its descendants are
killed and the values are :TIMEOUT, NIL, NIL."
  ;; The path goes with forward slashes: ros doubles an argument's backslashes.
  (let ((path (namestring (asdf:system-relative-pathname "harness-demos-optimize-highs" script))))
    (handler-case
        (stack-process:run
         `("ros" ,@ros-options "+Q" "run" "--" "--non-interactive" "--load" ,path)
         :env `(("CL_SOURCE_REGISTRY" . ,(source-registry directories)) ,@environment)
         :output :string :error-output :string
         :process-group t :timeout timeout)
      (stack-process:process-timeout-error () (values :timeout nil nil)))))

(defun error-summary (error-output)
  "The first line of a child's ERROR-OUTPUT that is not blank and not a
compiler note."
  (with-input-from-string (lines (or error-output ""))
    (loop for line = (read-line lines nil)
          while line
          do (let ((text (string-trim '(#\Space #\Tab #\Return) line)))
               (unless (or (string= text "") (char= (char text 0) #\;))
                 (return text)))
          finally (return "no error output"))))

(defun relative-difference (a b)
  "|A - B| relative to |B|, as a single float for printing."
  (float (abs (/ (- a b) b)) 1f0))

;;; 1. The plan on HiGHS --------------------------------------------------------

(defun demo-plan ()
  (let* ((problem (plan))
         (backend (highs)))
    (out "The production plan of the OP0 tour (chairs, tables, shelves; hours and wood~%~
          are limited, one contract is fixed), unchanged. The only difference is the~%~
          backend: (make-instance 'highs-backend), capabilities ~s,~%tolerance ~a.~%~%"
         (backend-capabilities backend) (highs:highs-backend-tolerance backend))
    (check (backend-capabilities backend) '(:linear :duals :certificate) "capabilities")
    (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
      (show-solution solution)
      (out "  statistics ~s, ~a~%" (highs:highs-backend-statistics backend) (ms seconds))
      (out "  exact-p    ~s~%" (solution-exact-p solution))
      (check (solution-status solution) :optimal "plan status")
      (check (solution-objective solution) 2010 "plan objective" :test #'eql)
      (check (solution-exact-p solution) nil "plan exact-p")
      (out "~%HiGHS computes in doubles. The backend returns, for each of them, the~%~
            fraction with the smallest denominator within its tolerance:~%")
      (out "  (simplest-rational 0.3333333333333333d0 1d-9) => ~a~%"
           (check (highs:simplest-rational 0.3333333333333333d0 1d-9) 1/3 "simplest 1/3" :test #'eql))
      (out "  (simplest-rational 20.999999999999996d0 1d-9) => ~a~%"
           (check (highs:simplest-rational 20.999999999999996d0 1d-9) 21 "simplest 21" :test #'eql))
      (out "  (simplest-rational 3.14159d0 1/100)           => ~a~%"
           (check (highs:simplest-rational 3.14159d0 1/100) 22/7 "simplest 22/7" :test #'eql))
      (out "~%SOLUTION-EXACT-P is false on every answer of this backend: it does not prove~%~
            its own answer. The proof is the certificate, checked in Lisp with exact~%~
            arithmetic and without HiGHS:~%~%")
      (let ((*print-case* :downcase) (*print-right-margin* 78))
        (pprint (solution-certificate solution))
        (terpri))
      (multiple-value-bind (check-seconds accepted)
          (timed (check-certificate problem (solution-certificate solution)))
        (out "~%  CHECK-CERTIFICATE => ~s (~a)~%" accepted (ms check-seconds))
        (check accepted t "plan certificate accepted"))
      (let ((exact (solve problem :backend (simplex))))
        (out "~%The exact simplex backend on the same plan: values ~:[differ~;equal~], ~
              objective ~:[differs~;equal~], duals ~:[differ~;equal~].~%"
             (check (equal (solution-values solution) (solution-values exact)) t "plan values")
             (check (eql (solution-objective solution) (solution-objective exact)) t "plan objective, exact")
             (check (equal (solution-duals solution) (solution-duals exact)) t "plan duals"))))))

;;; 2. Infeasible ---------------------------------------------------------------

(defun demo-infeasible ()
  (let* ((problem (big-order-plan))
         (backend (highs))
         (solution (solve problem :backend backend)))
    (out "The same plan with an order for 35 tables, on HiGHS:~%")
    (show-solution solution)
    (out "  statistics ~s~%" (highs:highs-backend-statistics backend))
    (out "  exact-p    ~s~%" (solution-exact-p solution))
    (check (solution-status solution) :infeasible "big order status")
    (let ((certificate (solution-certificate solution)))
      (out "~%HiGHS gives a dual ray; the backend scales it, turns it into rationals and~%~
            computes the multipliers of the bounds itself. The result is a Farkas~%~
            certificate in the protocol's form:~%~%")
      (let ((*print-case* :downcase) (*print-right-margin* 78))
        (pprint certificate)
        (terpri))
      (let ((sum 0) (rows (problem-rows problem)))
        (loop for (id . y) in (getf (rest certificate) :multipliers)
              do (incf sum (* y (fourth (find id rows :key #'first :test #'equal)))))
        (out "~%  sum of multiplier x right-hand side = ~a (the rows add up to 0 <= ~a)~%" sum sum)
        (check (minusp sum) t "Farkas sum is negative"))
      (out "  CHECK-CERTIFICATE => ~s~%"
           (check (check-certificate problem certificate) t "Farkas certificate accepted"))
      (let* ((mine (getf (rest certificate) :multipliers))
             (exact (getf (rest (solution-certificate (solve problem :backend (simplex))))
                          :multipliers))
             (ratios (remove-duplicates
                      (loop for (id . y) in mine
                            collect (/ (or (cdr (assoc id exact :test #'equal)) 0) y)))))
        (out "~%The exact simplex backend's multipliers for the same rows: ~{~a~^, ~}.~%~
              ~:[Another proof.~;The same proof, ~a times as large: a Farkas certificate has no scale~%~
              of its own.~]~%"
             (mapcar #'cdr exact)
             (and (= (length mine) (length exact)) (null (rest ratios)))
             (first ratios))))
    (out "~%INFEASIBLE-CORE with this backend (the protocol's default method, which~%~
          re-solves on HiGHS):~%~%")
    (multiple-value-bind (core infeasible-p) (infeasible-core problem :backend backend)
      (let ((*print-case* :downcase))
        (out "  irreducible core  ~s~%" core))
      (check infeasible-p t "core second value")
      (check (solution-status (solve (restrict-problem problem core) :backend backend))
             :infeasible "the core alone is infeasible")
      (dolist (id core)
        (let ((status (solution-status
                       (solve (restrict-problem problem (remove id core :test #'equal))
                              :backend backend))))
          (let ((*print-case* :downcase))
            (out "  without ~22s => ~s~%" id status))
          (check (eq status :infeasible) nil (format nil "core without ~s" id))))
      (let ((exact (infeasible-core problem :backend (simplex)))
            (*print-case* :downcase))
        (out "~%Irreducible: the core alone is infeasible, and without any one of its rows~%~
              the rest can hold. A problem can have several such cores. The exact simplex~%~
              backend names ~:[~s.~;the same one.~]~%"
             (equal core exact) exact)))))

;;; 3. Solve times --------------------------------------------------------------

(defparameter *sizes* '((5 5) (10 10) (20 20) (30 40) (40 60) (60 80))
  "Variables and constraints of the generated problems the OP0 tour times.")

(defun demo-timing ()
  (out "The generated problems the OP0 tour times, same seeds and sizes: every~%~
        variable in [0, 10], rows that hold at a known point, so each is feasible~%~
        and bounded. One run each. `objective' compares HiGHS's objective with the~%~
        exact one; `proved' is CHECK-CERTIFICATE on HiGHS's answer.~%~%")
  (out "  variables  constraints  simplex      HiGHS     iterations  status    objective           proved~%")
  (loop for (variables constraints) in *sizes*
        for problem = (generated-problem variables variables constraints)
        for backend = (highs)
        do (multiple-value-bind (exact-seconds exact) (timed (solve problem :backend (simplex)))
             (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
               (multiple-value-bind (accepted reason)
                   (check-certificate problem (solution-certificate solution))
                 (let ((same (eql (solution-objective solution) (solution-objective exact))))
                   (out "  ~9d  ~11d  ~11a  ~8a  ~10d  ~8s  ~18a  ~:[no, ~s~;yes~]~%"
                        variables constraints (ms exact-seconds) (ms seconds)
                        (getf (highs:highs-backend-statistics backend) :iterations)
                        (solution-status solution)
                        (if same
                            "equal"
                            (format nil "within ~,1e"
                                    (relative-difference (solution-objective solution)
                                                         (solution-objective exact))))
                        accepted reason)
                   (check (solution-status solution) (solution-status exact)
                          (format nil "status ~dx~d" variables constraints))
                   (check (< (relative-difference (solution-objective solution)
                                                  (solution-objective exact))
                             1/1000000)
                          t (format nil "objective ~dx~d" variables constraints))
                   ;; an accepted certificate proves the objective is the exact one
                   (check (and accepted (not same)) nil
                          (format nil "proved but different ~dx~d" variables constraints)))))))
  (out "~%Statuses agree on every row and the objectives agree to at least six digits.~%~
        From 20 variables on, the exact optimum has denominators too large for a~%~
        double to pin down, and the checker says so: section 5.~%"))

;;; 4. A larger problem -----------------------------------------------------------

(defparameter *large* '(7 100 150)
  "Seed, sources and sinks of the large transportation problem: the largest
problem of the tests of optimize-backend-highs.")

(defun simplex-child (budget &key ros-options (timeout 300))
  "The exact simplex on the large problem with BUDGET steps, in a child Lisp.
Two values: the child's plist (:status :objective :seconds :statistics), or
:TIMEOUT, or (:failed exit-code first-line-of-error-output); and the seconds
the child process took in all."
  (destructuring-bind (seed sources sinks) *large*
    (multiple-value-bind (seconds code output error-output)
        (timed (run-child "src/simplex-budget-child.lisp"
                          (system-directories "harness-demos-optimize-highs")
                          :environment `(("HIGHS_DEMO_SEED" . ,(princ-to-string seed))
                                         ("HIGHS_DEMO_SOURCES" . ,(princ-to-string sources))
                                         ("HIGHS_DEMO_SINKS" . ,(princ-to-string sinks))
                                         ("HIGHS_DEMO_BUDGET" . ,(princ-to-string budget)))
                          :ros-options ros-options :timeout timeout))
      (values (cond ((eq code :timeout) :timeout)
                    ((eql code 0)
                     (with-standard-io-syntax
                         (let ((*read-eval* nil)) (read-from-string output))))
                    (t (list :failed code (error-summary error-output))))
              seconds))))

(defun show-simplex-child (label budget &rest keys &key (timeout 300) &allow-other-keys)
  "Run SIMPLEX-CHILD and print what came of it. Returns its first value."
  (multiple-value-bind (answer seconds) (apply #'simplex-child budget keys)
    (out "  ~a, :budget ~d~%" label budget)
    (cond ((eq answer :timeout)
           (out "    => no answer in ~d s: the child was stopped~%" timeout))
          ((eq (first answer) :failed)
           (out "    => the child Lisp died, exit code ~d, after ~a:~%       ~a~%"
                (second answer) (seconds seconds) (third answer)))
          (t
           (out "    => ~s~@[, objective ~a~], ~s, solve ~a~%"
                (getf answer :status) (getf answer :objective)
                (getf answer :statistics) (seconds (getf answer :seconds)))))
    answer))

(defun demo-large ()
  (destructuring-bind (seed sources sinks) *large*
    (out "A transportation problem: ~d sources, ~d sinks, one variable per route.~%~
          The optimum is known before any solver runs: a flow is chosen first, then~%~
          prices, and each cost is made of the prices so that the flow is optimal.~%~%"
         sources sinks)
    (multiple-value-bind (build-seconds problem optimum)
        (timed (transportation-problem seed sources sinks))
      (out "  ~d variables, ~d constraints, ~d rows with the bounds (built in ~a)~%"
           (length (problem-variables problem)) (length (problem-constraints problem))
           (length (problem-rows problem)) (seconds build-seconds))
      (out "  optimum by construction: ~a~%~%" optimum)
      (let* ((backend (highs))
             (highs-seconds
               (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
                 (out "HiGHS, in this image:~%")
                 (out "  status     ~s~%" (solution-status solution))
                 (out "  objective  ~a~%" (solution-objective solution))
                 (out "  routes used ~d of ~d; ~d non-zero duals~%"
                      (count-if #'plusp (solution-values solution) :key #'cdr)
                      (length (solution-values solution)) (length (solution-duals solution)))
                 (out "  statistics ~s~%" (highs:highs-backend-statistics backend))
                 (out "  solve      ~a~%" (seconds seconds))
                 (check (solution-status solution) :optimal "large status")
                 (check (solution-objective solution) optimum "large objective" :test #'eql)
                 (multiple-value-bind (check-seconds accepted reason)
                     (timed (check-certificate problem (solution-certificate solution)))
                   (out "  CHECK-CERTIFICATE => ~s~@[, ~s~] (~a): the answer is proved, exactly, in Lisp~%"
                        accepted reason (seconds check-seconds))
                   (check accepted t "large certificate accepted"))
                 seconds)))
        (out "~%The exact simplex backend on the same problem. It runs in a child Lisp: a~%~
              child can be given another heap and stopped at a time limit, and a solve~%~
              inside this image can not be stopped. Every run has a step budget.~%~%")
        (show-simplex-child "the child's default heap" 2000)
        (let ((answer (show-simplex-child "a heap of 8 GB" 2000
                                          :ros-options '("dynamic-space-size=8192"))))
          (check (and (consp answer) (getf answer :status)) :budget "simplex budget answer")
          (out "       a :BUDGET answer: no values, no certificate~%"))
        (let ((answer (show-simplex-child "a heap of 8 GB" 30000
                                          :ros-options '("dynamic-space-size=8192"))))
          (check (or (eq answer :timeout)
                     (and (eq (getf answer :status) :optimal)
                          (eql (getf answer :objective) optimum)))
                 t "simplex answer on the large problem")
          (when (and (consp answer) (eq (getf answer :status) :optimal))
            (out "~%Both reach ~a. HiGHS takes ~a and ~d iterations, the exact simplex ~a and~%~
                  ~d: ~d times as long.~%"
                 optimum (seconds highs-seconds)
                 (getf (highs:highs-backend-statistics backend) :iterations)
                 (seconds (getf answer :seconds))
                 (getf (getf answer :statistics) :iterations)
                 (round (getf answer :seconds) highs-seconds))))))))

;;; 5. Not exact ----------------------------------------------------------------

(defun worst-violation (problem values)
  "The largest amount by which VALUES misses a row of PROBLEM; 0 when none."
  (loop for (nil relation terms rhs) in (problem-rows problem)
        for lhs = (loop for (name . coefficient) in terms
                        sum (* coefficient (cdr (assoc name values))))
        maximize (cond ((string= relation '<=) (max 0 (- lhs rhs)))
                       ((string= relation '>=) (max 0 (- rhs lhs)))
                       (t (abs (- lhs rhs))))))

(defun demo-inexact ()
  (let* ((problem (generated-problem 20 20 20))
         (exact (solve problem :backend (simplex)))
         (objective (solution-objective exact)))
    (out "The 20 x 20 problem of section 3. Its exact optimum, from the simplex backend:~%")
    (out "  objective  ~a (about ~,9f)~%" objective (float objective 1d0))
    (out "  largest denominator among the values: ~d~%"
         (loop for (nil . value) in (solution-values exact) maximize (denominator value)))
    (out "  CHECK-CERTIFICATE => ~a~%~%" (verdict problem exact))
    (check (check-certificate problem (solution-certificate exact)) t "exact certificate")
    (out "The values are fractions with denominators in the millions. A double near~%~
          such a fraction names it only when it is right to about 14 digits, and~%~
          HiGHS works to a feasibility tolerance, not to the last digit. The same~%~
          problem on HiGHS, at four tolerances of the backend:~%~%")
    (out "  tolerance  values equal  objective off by  worst row missed by  CHECK-CERTIFICATE~%")
    (dolist (tolerance '(1d-6 1d-9 1d-12 0))
      (let* ((solution (solve problem :backend (highs :tolerance tolerance)))
             (equal-values (loop for (nil . a) in (solution-values solution)
                                 for (nil . b) in (solution-values exact)
                                 count (= a b))))
        (out "  ~9a  ~5d of ~2d  ~16,1e  ~19,1e  ~a~%"
             tolerance equal-values (length (solution-values exact))
             (relative-difference (solution-objective solution) objective)
             (float (worst-violation problem (solution-values solution)) 1f0)
             (verdict problem solution))
        (check (solution-status solution) :optimal (format nil "inexact status at ~a" tolerance))
        (check (solution-exact-p solution) nil (format nil "inexact exact-p at ~a" tolerance))
        (check (< (relative-difference (solution-objective solution) objective) 1/1000000)
               t (format nil "inexact objective at ~a" tolerance))))
    (out "~%The answer is good to many digits and it is not proved: the point lies a~%~
          hair outside a row, and the exact checker does not round. The backend never~%~
          said otherwise (SOLUTION-EXACT-P is false), and the checker names the~%~
          reason. A tighter tolerance does not help; a looser one moves the point~%~
          further out. For a proved answer to such a problem use the exact backend.~%")))

;;; 6. The step budget ----------------------------------------------------------

(defun demo-budget ()
  (let* ((problem (plan))
         (backend (highs))
         (iterations (progn (solve problem :backend backend)
                       (getf (highs:highs-backend-statistics backend) :iterations))))
    (out "A step is one HiGHS simplex iteration, plus one closing step. The plan takes~%~
          ~d iterations, so ~d steps.~%~%" iterations (1+ iterations))
    (flet ((status (&rest keys)
             (solution-status (apply #'solve problem :backend backend keys))))
      (out "  :budget 0  => ~s (HiGHS is not run)~%" (check (status :budget 0) :budget "budget 0"))
      (let ((solution (solve problem :backend backend :budget iterations)))
        (out "  :budget ~d  => ~s, values ~s, certificate ~s, exact-p ~s~%"
             iterations (check (solution-status solution) :budget "budget N")
             (solution-values solution) (solution-certificate solution)
             (solution-exact-p solution)))
      (out "  :budget ~d  => ~s~%" (1+ iterations)
           (check (status :budget (1+ iterations)) :optimal "budget N+1"))
      (out "~%OPTIMIZE-BUDGET-EXCEEDED is a condition, not an error, with a STORE-VALUE~%~
            restart that allows further steps:~%~%")
      (let* ((reported '())
             (solution (handler-bind ((optimize-budget-exceeded
                                        (lambda (condition)
                                          (push (optimize-budget-exceeded-budget condition) reported)
                                          (store-value 100 condition))))
                         (solve problem :backend backend :budget 1))))
        (out "  :budget 1, handler calls (STORE-VALUE 100): signalled ~d time~:p (budget ~{~a~^, ~}),~%    ~
              then ~s, objective ~a, ~s~%"
             (length reported) (reverse reported) (solution-status solution)
             (solution-objective solution) (highs:highs-backend-statistics backend))
        (check (length reported) 1 "store-value 100 signals")
        (check (solution-objective solution) 2010 "store-value objective" :test #'eql))
      (let* ((signals 0)
             (solution (handler-bind ((optimize-budget-exceeded
                                        (lambda (condition)
                                          (incf signals)
                                          (store-value 1 condition))))
                         (solve problem :backend backend :budget 0))))
        (out "  :budget 0, one step allowed at a time: signalled ~d times, then ~s~%"
             signals (solution-status solution))
        (check signals (1+ iterations) "one step at a time")
        (check (solution-status solution) :optimal "one step at a time status")))))

;;; 7. The native library is missing ------------------------------------------------

(defun copy-binding-sources (directory)
  "Copy cl-stack-highs.asd and its Lisp files, and nothing else, under
DIRECTORY: the binding as a checkout in which the native library was never
built."
  (let* ((system (asdf:find-system "cl-stack-highs"))
         (root (asdf:system-source-directory system)))
    (flet ((copy (file)
             (let ((target (merge-pathnames (enough-namestring file root) directory)))
               (ensure-directories-exist target)
               (uiop:copy-file file target))))
      (copy (asdf:system-source-file system))
      (dolist (component (asdf:component-children system))
        (when (typep component 'asdf:cl-source-file)
          (copy (asdf:component-pathname component)))))))

(defun replace-all (string old new)
  (with-output-to-string (result)
    (loop with start = 0
          for position = (search old string :start2 start)
          do (write-string string result :start start :end (or position (length string)))
          while position
          do (write-string new result)
             (setf start (+ position (length old))))))

(defun demo-missing-library ()
  (let ((library (asdf-native:library-loaded-path "cl-stack-highs" "highs"))
        (copy (merge-pathnames "harness-demos-optimize-highs/cl-stack-highs/"
                               (uiop:temporary-directory))))
    (out "In this image cl-stack-highs ~a loaded HiGHS ~a from its own directory~%(~a).~%~%"
         (asdf:component-version (asdf:find-system "cl-stack-highs"))
         (cl-stack-highs:highs-version)
         (if library
             (enough-namestring library (asdf:system-source-directory "cl-stack-highs"))
             "no path recorded"))
    (check (and library t) t "library loaded path")
    (out "A child Lisp is given a copy of the binding's sources with no library beside~%~
          them, and CL_STACK_HIGHS_NATIVE unset. It loads cl-stack-highs under a handler~%~
          for ASDF-NATIVE:NATIVE-LIBRARY-NOT-FOUND that prints the condition and calls~%~
          USE-VALUE with the path of the library this image loaded. Its output~%~
          (<copy> stands for the directory of the copy):~%~%")
    (uiop:delete-directory-tree (uiop:pathname-parent-directory-pathname copy)
                                :validate t :if-does-not-exist :ignore)
    (unwind-protect
         (progn
           (copy-binding-sources copy)
           (multiple-value-bind (code output error-output)
               (run-child "src/missing-library-child.lisp"
                          (cons (namestring copy)
                                (system-directories "cl-stack-highs" :except '("cl-stack-highs")))
                          :environment `(("CL_STACK_HIGHS_NATIVE" . nil)
                                         ("HIGHS_DEMO_LIBRARY" . ,(uiop:native-namestring library))))
             (let ((text (or output "")))
               (dolist (form (list (uiop:native-namestring copy) (namestring copy)))
                 (setf text (replace-all text form "<copy>/")))
               (with-input-from-string (lines text)
                 (loop for line = (read-line lines nil)
                       while line
                       do (out "  | ~a~%" (string-right-trim '(#\Return) line))))
               (unless (eql code 0)
                 (out "  child exit code ~s~@[: ~a~]~%" code (and error-output (error-summary error-output))))
               (check code 0 "missing-library child exit code")
               (check (and (search "NATIVE-LIBRARY-NOT-FOUND" text) t) t "condition signalled in the child")
               (check (and (search (format nil "=> ~s" (cl-stack-highs:highs-version)) text) t) t
                      "child loaded the library through USE-VALUE"))))
      (uiop:delete-directory-tree (uiop:pathname-parent-directory-pathname copy)
                                  :validate t :if-does-not-exist :ignore))
    (out "~%Without a handler the load fails with that error: there is no fall-back to~%~
          a system HiGHS and none to another backend.~%")))

;;; 8. Costs of very different sizes ----------------------------------------------

(defun demo-scaling ()
  (let ((backend (highs))
        (problem (make-problem
                  :variables '((x :lower 0) (y :lower 0))
                  :constraints '((:constraint demand (>= (+ x y) 3))
                                 (:constraint blend (<= (- x (* 2 y)) 0)))
                  :objective `(:minimize (+ (* ,(expt 10 30) x) (* ,(* 4 (expt 10 30)) y))))))
    (out "Costs of 10^30 and 4 x 10^30. The backend scales costs and rows exactly~%~
          before HiGHS sees them, and scales the answer back:~%")
    (let ((solution (solve problem :backend backend)))
      (show-solution solution)
      (out "  CHECK-CERTIFICATE => ~a~%" (verdict problem solution))
      (check (solution-status solution) :optimal "scaled status")
      (check (solution-objective solution) (* 6 (expt 10 30)) "scaled objective" :test #'eql)
      (check (check-certificate problem (solution-certificate solution)) t
             "scaled certificate accepted")
      (check (equal (solution-values solution)
                    (solution-values (solve problem :backend (simplex))))
             t "scaled values equal the exact simplex's"))
    (out "~%Costs too far apart for doubles are refused, not guessed at: 10^30 x + y.~%")
    (let ((refused (make-problem
                    :variables '((x :lower 0) (y :lower 0))
                    :constraints '((:constraint demand (>= (+ x y) 3)))
                    :objective `(:minimize (+ (* ,(expt 10 30) x) y)))))
      (handler-case
          (let ((solution (solve refused :backend backend)))
            (out "  answered: ~s~%" (solution-status solution))
            (check :answered :refused "cost range refused"))
        (optimize-error (condition)
          (out "  refused with an OPTIMIZE-ERROR:~%  ~a~%" condition)))
      (let ((exact (solve refused :backend (simplex))))
        (out "  the exact simplex backend on the same problem: ~s, objective ~a~%"
             (solution-status exact) (solution-objective exact))))))

;;; 9. Good enough -------------------------------------------------------------

(defun indented (text)
  "Print TEXT, each line four spaces in."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line do (out "    ~a~%" line))))

(defun crossing-count (judgement)
  "How many quantities of JUDGEMENT have a limit inside their interval."
  (length (acceptance:judgement-query judgement '(:crossing ?kind ?subject))))

(defun demo-accept ()
  (let* ((problem (generated-problem 20 20 20))
         (exact (solve problem :backend (simplex)))
         (optimum (solution-objective exact))
         (solution (solve problem :backend (highs))))
    (out "The answer of section 5: the 20 x 20 problem on HiGHS.~%")
    (out "  status ~s, exact-p ~s, stated accuracy ~s~%"
         (solution-status solution) (solution-exact-p solution) (solution-accuracy solution))
    (out "  CHECK-CERTIFICATE => ~a~%~%" (verdict problem solution))
    (check (check-certificate problem (solution-certificate solution)) nil "accept: not proved")
    (out "It is not a proved optimum. Whether it will do is another question, and the~%~
          answer is data: facts of the answer, each number an interval of rationals,~%~
          and criteria in Datalog. The backend stated no accuracy, so the facts use~%~
          the default, ~a. A few of the ~d facts:~%~%"
         acceptance:+default-accuracy+ (length (acceptance:answer-facts solution)))
    (let ((facts (acceptance:answer-facts solution)))
      (dolist (pattern '((:status) (:accuracy) (:measured :objective) (:measured :row) (:at-most :row)))
        (let ((fact (find-if (lambda (fact) (equal (subseq fact 0 (length pattern)) pattern)) facts)))
          (when fact (out "    ~(~s~)~%" fact)))))
    (out "~%(JUDGE solution), the default criteria: there is an answer, and no row or~%~
          bound lies wholly outside its limit.~%~%")
    (let ((judgement (acceptance:judge solution)))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) t "accept: default criteria")
      (out "~%  status ~s and accepted ~s are two things. ~d row~:p and bound~:p have their limit~%~
            inside their interval: within the accuracy they may hold, which is good enough.~%~%"
           (acceptance:judgement-status judgement) (acceptance:judgement-accepted-p judgement)
           (crossing-count judgement))
      (check (plusp (crossing-count judgement)) t "accept: something crosses"))
    (out "The purpose of this run, as two more facts: worth at least 480, and no~%~
          coarser than 1/1000.~%~%")
    (let ((judgement (acceptance:judge solution :facts '((:at-least :objective 0 480)
                                                         (:accuracy-limit 1/1000)))))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) t "accept: purpose met"))
    (out "~%One more fact, (:strict :row): a row that only may hold is not good enough.~%~%")
    (let ((judgement (acceptance:judge solution :facts '((:strict :row)))))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) nil "accept: strict rows refused"))
    (out "~%Or a purpose the answer cannot meet: worth at least 500.~%~%")
    (let ((judgement (acceptance:judge solution :facts '((:at-least :objective 0 500)))))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) nil "accept: 500 refused"))
    (out "~%Criteria of the caller's own: a rule and a Boolean goal over it, added to the~%~
          default rules. \"Near the known optimum, or exact\":~%~%")
    (let* ((criteria (acceptance:extend-criteria
                      acceptance:*default-criteria*
                      :rules '((rule (:near-optimum) :- (:measured :objective 0 ?lo ?hi)
                                     (:optimum ?o) (<= ?lo ?o) (>= ?hi ?o)))
                      :facts (list (list :optimum optimum))
                      :goal '(and (:answered) (not (:contradicted)) (or (:near-optimum) (:exact)))))
           (judgement (acceptance:judge solution :criteria criteria)))
      (out "    ~(~s~)~%    ~(~s~)~%~%" (first (last (acceptance:criteria-rules criteria)))
           (acceptance:criteria-goal criteria))
      (indented (acceptance:judgement-explanation judgement))
      (check (acceptance:judgement-accepted-p judgement) t "accept: near optimum"))
    (out "~%ACCEPT returns the solution or signals OPTIMIZE-NOT-ACCEPTED. With (:strict :row):~%~%")
    (let* ((restarts '())
           (answer (handler-bind ((acceptance:optimize-not-accepted
                                    (lambda (condition)
                                      (out "  ~a signalled; its report:~%" (type-of condition))
                                      (indented (princ-to-string condition))
                                      (setf restarts
                                            (loop for name in '(continue use-value use-backend)
                                                  when (find-restart name condition) collect name))
                                      (out "  restarts: ~{~a~^, ~}~%" restarts)
                                      (out "  the handler calls (USE-BACKEND simplex): solve again, exactly~%~%")
                                      (use-backend (simplex) condition))))
                     (multiple-value-list (acceptance:accept solution :facts '((:strict :row)))))))
      (destructuring-bind (accepted judgement) answer
        (indented (acceptance:judgement-explanation judgement))
        (out "~%  the answer returned: exact-p ~s, objective ~a, CHECK-CERTIFICATE => ~a~%"
             (solution-exact-p accepted) (solution-objective accepted) (verdict problem accepted))
        (check restarts '(continue use-value use-backend) "accept: restarts")
        (check (solution-exact-p accepted) t "accept: exact after use-backend")
        (check (acceptance:judgement-accepted-p judgement) t "accept: accepted after use-backend")
        (check (solution-objective accepted) optimum "accept: optimum after use-backend" :test #'=)))
    (out "~%An exact point on its limit crosses nothing, so the strict criteria hold.~%")))

;;; run-demos -------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 120)
        ;; Symbols of the problems print without a package prefix.
        (*package* (find-package '#:harness-demos-optimize-highs))
        ;; No default backend: every call below names its own.
        (*optimize-backend* nil))
    (flet ((version (system) (asdf:component-version (asdf:find-system system))))
      (format t "~&optimize-protocol ~a, optimize-backend-highs ~a, cl-stack-highs ~a (HiGHS ~a),~%~
                 optimize-backend-simplex ~a (~a ~a)~%"
              (version "optimize-protocol") (version "optimize-backend-highs")
              (version "cl-stack-highs") (cl-stack-highs:highs-version)
              (version "optimize-backend-simplex")
              (lisp-implementation-type) (lisp-implementation-version)))
    (section "1. The production plan on HiGHS: doubles in, rationals and a proof out" (demo-plan))
    (section "2. Infeasible on HiGHS: Farkas certificate and core" (demo-infeasible))
    (section "3. Solve times: HiGHS and the exact simplex" (demo-timing))
    (section "4. 15000 variables: HiGHS, and the exact simplex in a child Lisp" (demo-large))
    (section "5. Not exact: an answer the checker refuses" (demo-inexact))
    (section "6. The step budget: :BUDGET and STORE-VALUE" (demo-budget))
    (section "7. The native library is missing: NATIVE-LIBRARY-NOT-FOUND and USE-VALUE"
      (demo-missing-library))
    (progn
      (section "8. Costs of very different sizes: exact scaling, and a refusal" (demo-scaling))
      (section "9. Good enough: acceptance criteria for an answer that is not proved" (demo-accept)))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
