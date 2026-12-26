;;;; optimize-protocol 0.5.0 and optimize-backend-simplex 0.2.0 (slice OP3):
;;;; integer and Boolean variables solved by branch and bound over exact
;;;; relaxations, an answer that is not proven optimal with its bound and gap,
;;;; judged for its purpose by optimize-protocol/acceptance, 0-1 problems
;;;; through the bridge to sat-protocol and back, coarseness relative to an
;;;; estimate, conditions and restarts, and times.
;;;;
;;;; Sections 16 to 21 of the tour; the helpers OUT, CHECK, SECTION, TIMED, MS,
;;;; SIMPLEX, REFERENCE, PAIRS, SHOW-DATA and CHANGE-ENTRY are those of
;;;; demo.lisp and quadratic.lisp.

(in-package #:harness-demos-optimize)

(defun bridge ()
  (make-instance 'bridge:sat-bridge-backend))

(defun relaxation (problem)
  "PROBLEM with its integer variables real, a Boolean a real in [0, 1]."
  (flet ((real-form (variable)
           (let* ((name (if (consp variable) (first variable) variable))
                  (options (copy-list (when (consp variable) (rest variable))))
                  (kind (getf options :kind :real)))
             (remf options :kind)
             (if (eq kind :boolean)
                 (list name :lower (max 0 (getf options :lower 0))
                            :upper (min 1 (getf options :upper 1)))
                 (cons name options)))))
    (let ((rest (copy-list (rest (problem-form problem)))))
      (remf rest :variables)
      (read-problem (list* :problem
                           :variables (mapcar #'real-form (problem-variables problem))
                           rest)))))

(defun nonzero (values)
  "The entries of VALUES that are not 0, for a reader."
  (pairs (remove 0 values :key #'cdr)))

(defun show-judgement (judgement)
  "Print the explanation of JUDGEMENT. Returns whether it is accepted."
  (with-input-from-string (in (acceptance:judgement-explanation judgement))
    (loop for line = (read-line in nil)
          while line do (out "    ~a~%" line)))
  (acceptance:judgement-accepted-p judgement))

(defun nodes-and-iterations (backend)
  (values (simplex:simplex-backend-nodes backend)
          (getf (simplex:simplex-backend-statistics backend) :iterations)))

;;; The problems ---------------------------------------------------------------

(defparameter *parcels* '((anvil 9 13) (books 6 8) (crate 5 6) (drum 4 5) (easel 3 3))
  "Parcels for the van: (name kg worth).")

(defun van (&optional (capacity 14))
  "Load a van of CAPACITY kg with the parcels worth most: a Boolean a parcel."
  (make-problem
   :variables (loop for (name) in *parcels* collect `(,name :kind :boolean))
   :constraints `((:constraint weight
                   (<= (+ ,@(loop for (name kg) in *parcels* collect `(* ,kg ,name)))
                       ,capacity)))
   :objective `(:maximize (+ ,@(loop for (name nil worth) in *parcels*
                                     collect `(* ,worth ,name))))))

(defun knapsack (count &optional (seed 7))
  "A knapsack of COUNT Boolean items: weights 10 to 49, each worth its weight
and up to 14 more, room for half the total weight. Deterministic in SEED."
  (let ((state seed))
    (flet ((next (n)
             (setf state (mod (+ (* state 1103515245) 12345) 2147483648))
             (mod (floor state 65536) n)))
      (let* ((weights (loop repeat count collect (+ 10 (next 40))))
             (worths (loop for weight in weights collect (+ weight (next 15))))
             (names (loop for i from 1 to count
                          collect (intern (format nil "I~d" i) :harness-demos-optimize))))
        (make-problem
         :variables (loop for name in names collect `(,name :kind :boolean))
         :constraints `((:constraint capacity
                         (<= (+ ,@(loop for name in names for weight in weights
                                        collect `(* ,weight ,name)))
                             ,(floor (reduce #'+ weights) 2))))
         :objective `(:maximize (+ ,@(loop for name in names for worth in worths
                                           collect `(* ,worth ,name)))))))))

(defparameter *workers* '(ana ben cy dee))
(defparameter *tasks* '(saw sand glue paint))
(defparameter *job-costs* '((9 2 7 8) (6 4 3 7) (5 8 1 8) (7 6 9 4))
  "What each worker (a row) costs on each task (a column).")
(defparameter *job-hours* '((2 7 3 4) (3 6 8 2) (4 2 9 5) (3 3 2 8))
  "The hours each worker needs for each task.")

(defun job-variable (worker task)
  (intern (format nil "~a-~a" worker task) :harness-demos-optimize))

(defun jobs (&optional hours)
  "Give each worker one task and each task one worker at the least cost; with
HOURS, the side row: the hours of the whole assignment are at most HOURS.
The rows are named by their worker or task."
  (flet ((over (table)
           (loop for worker in *workers* for row in table
                 append (loop for task in *tasks* for entry in row
                              collect `(* ,entry ,(job-variable worker task))))))
    (make-problem
     :variables (loop for worker in *workers*
                      append (loop for task in *tasks*
                                   collect `(,(job-variable worker task) :kind :boolean)))
     :constraints
     `(,@(loop for worker in *workers*
               collect `(:constraint ,worker
                         (= (+ ,@(loop for task in *tasks*
                                       collect (job-variable worker task)))
                            1)))
       ,@(loop for task in *tasks*
               collect `(:constraint ,task
                         (= (+ ,@(loop for worker in *workers*
                                       collect (job-variable worker task)))
                            1)))
       ,@(when hours `((:constraint hours (<= (+ ,@(over *job-hours*)) ,hours)))))
     :objective `(:minimize (+ ,@(over *job-costs*))))))

(defun set-cover (elements sets &optional (seed 11))
  "Cover ELEMENTS elements with the cheapest of SETS sets: a Boolean a set, a
row an element (named by its number). Deterministic in SEED."
  (let ((state seed))
    (flet ((next (n)
             (setf state (mod (+ (* state 1103515245) 12345) 2147483648))
             (mod (floor state 65536) n)))
      (let* ((names (loop for i from 1 to sets
                          collect (intern (format nil "S~d" i) :harness-demos-optimize)))
             (members (loop repeat sets
                            collect (loop for element from 1 to elements
                                          when (zerop (next 3)) collect element)))
             (costs (loop for set in members collect (+ 2 (length set) (next 3)))))
        (make-problem
         :variables (loop for name in names collect `(,name :kind :boolean))
         :constraints
         (loop for element from 1 to elements
               collect `(:constraint ,element
                         (>= (+ ,@(or (loop for name in names for set in members
                                            when (member element set) collect name)
                                      ;; in no set: one takes it
                                      (list (nth (mod element sets) names))))
                             1)))
         :objective `(:minimize (+ ,@(loop for name in names for cost in costs
                                           collect `(* ,cost ,name)))))))))

;;; 16. Integer and Boolean variables ------------------------------------------

(defun demo-integer ()
  (let* ((problem (van))
         (backend (simplex))
         (relaxed (solve (relaxation problem) :backend (simplex)))
         (solution (solve problem :backend backend))
         (certificate (solution-certificate solution)))
    (out "A van carries 14 kg. A parcel goes or stays: one :BOOLEAN variable each.~%")
    (show-data (problem-form problem))
    (out "  PROBLEM-REQUIREMENTS ~s, PROBLEM-INTEGER-VARIABLES ~(~s~)~%"
         (problem-requirements problem) (problem-integer-variables problem))
    (out "  A Boolean is an integer variable with the range [0, 1], two rows of PROBLEM-ROWS:~%    ~(~s~)~%"
         (remove-if-not (lambda (row) (member (first row) '((:lower anvil) (:upper anvil))
                                              :test #'equal))
                        (problem-rows problem)))
    (check (problem-requirements problem) '(:linear :integer) "van requirements")
    (out "~%The relaxation, the same rows with every variable real in [0, 1]:~%")
    (out "  status ~s, ~a, objective ~a~%"
         (solution-status relaxed) (nonzero (solution-values relaxed))
         (solution-objective relaxed))
    (multiple-value-bind (integral name) (problem-integral-p problem (solution-values relaxed))
      (out "  PROBLEM-INTEGRAL-P of that point: ~s, ~(~s~) is not an integer~%" integral name)
      (check integral nil "the relaxation is fractional"))
    (out "~%The integer problem, by branch and bound over exact relaxations:~%")
    (out "  status ~s, ~a, objective ~a~%"
         (solution-status solution) (nonzero (solution-values solution))
         (solution-objective solution))
    (out "  SOLUTION-BOUND ~a, SOLUTION-GAP ~a: proven, as the status says~%"
         (solution-bound solution) (solution-gap solution))
    (multiple-value-bind (nodes iterations) (nodes-and-iterations backend)
      (out "  SIMPLEX-BACKEND-NODES ~d (relaxations solved), ~d simplex iterations over them~%"
           nodes iterations))
    (out "  duals ~s: an optimum found by search has none~%" (solution-duals solution))
    (out "  certificate ~(~s~)~%" certificate)
    (out "  CHECK-CERTIFICATE => ~s: the point is feasible and integral; the claim is~%~
          ~2@t:FEASIBLE, the optimality is the search's word~%"
         (check-certificate problem certificate))
    (check (solution-status solution) :optimal "van status")
    (check (solution-objective solution) 19 "van objective")
    (check (solution-gap solution) 0 "van gap")
    (check (first certificate) :feasible "van certificate claim")
    (check (check-certificate problem certificate) t "van certificate")
    (let ((taken (car (find 1 (solution-values solution) :key #'cdr))))
      (multiple-value-bind (accepted reason)
          (check-certificate problem (change-entry certificate :values taken 1/2))
        (out "  the same claim with half of ~(~a~): ~s, ~s~%" taken accepted reason)
        (check reason :not-integral "half a parcel")))
    (let ((oracle (solve problem :backend (reference))))
      (out "  the reference backend, which tries every 0-1 assignment: ~s, objective ~a~%"
           (solution-status oracle) (solution-objective oracle))
      (check (solution-objective oracle) (solution-objective solution) "van oracle")))
  (out "~%An :INTEGER variable has the bounds it is given. 4 hours a table, 30 hours:~%")
  (let* ((tables (make-problem :variables '((tables :lower 0 :kind :integer))
                               :constraints '((<= (* 4 tables) 30))
                               :objective '(:maximize tables)))
         (backend (simplex))
         (solution (solve tables :backend backend)))
    (out "  relaxation ~a, integer answer ~s ~a, ~d nodes~%"
         (solution-objective (solve (relaxation tables) :backend (simplex)))
         (solution-status solution) (solution-objective solution)
         (simplex:simplex-backend-nodes backend))
    (check (solution-objective solution) 7 "tables"))
  (out "~%A relaxation that is already integral: four workers, four tasks, one each,~%~
        at the least cost. The root is the answer, with duals and the :OPTIMAL~%~
        certificate, a full proof.~%")
  (let* ((problem (jobs))
         (backend (simplex))
         (solution (solve problem :backend backend))
         (certificate (solution-certificate solution)))
    (out "  status ~s, ~a, objective ~a~%"
         (solution-status solution) (nonzero (solution-values solution))
         (solution-objective solution))
    (multiple-value-bind (nodes iterations) (nodes-and-iterations backend)
      (out "  nodes ~d, iterations ~d~%" nodes iterations)
      (check nodes 1 "assignment nodes"))
    (out "  duals ~a~%" (pairs (solution-duals solution)))
    (out "  certificate claim ~s with ~d duals, CHECK-CERTIFICATE => ~s~%"
         (first certificate) (length (getf (rest certificate) :duals))
         (check-certificate problem certificate))
    (check (solution-objective solution) 13 "assignment objective")
    (check (first certificate) :optimal "assignment certificate claim")
    (check (check-certificate problem certificate) t "assignment certificate")))

;;; 17. A budgeted run, judged for its purpose ---------------------------------

(defparameter *proven-goal*
  '(and (:answered) (:status :optimal) (not (:contradicted)) (not (:unsure)) (not (:coarse)))
  "The default goal and one more atom: the answer is proven optimal.")

(defun proven-criteria ()
  (acceptance:extend-criteria acceptance:*default-criteria* :goal *proven-goal*))

(defun judge-for (solution label expected &rest keys)
  "Judge SOLUTION with KEYS of JUDGE, print the purpose and the explanation."
  (out "~%  ~a:~%" label)
  (check (show-judgement (apply #'acceptance:judge solution keys)) expected label))

(defun demo-budgeted ()
  (let* ((problem (knapsack 25))
         (limited (make-instance 'simplex:simplex-backend :node-limit 40))
         (found (solve problem :backend limited)))
    (out "A knapsack of 25 items (25 Booleans, one row), and a backend that may~%~
          solve 40 nodes: (make-instance 'simplex-backend :node-limit 40).~%")
    (out "  status ~s, objective ~a, SOLUTION-BOUND ~a (~,2f), SOLUTION-GAP ~a (~,2f)~%"
         (solution-status found) (solution-objective found)
         (solution-bound found) (solution-bound found)
         (solution-gap found) (solution-gap found))
    (out "  nodes ~d, certificate claim ~s, CHECK-CERTIFICATE => ~s, duals ~s~%"
         (simplex:simplex-backend-nodes limited) (first (solution-certificate found))
         (check-certificate problem (solution-certificate found)) (solution-duals found))
    (out "  The answer is the best point found, not proven optimal; the bound is the~%~
          ~2@tbest any point can be worth, proven by the open nodes.~%")
    (check (solution-status found) :feasible "node limit status")
    (check (solution-objective found) 507 "node limit objective")
    (check (solution-bound found) 11980/23 "node limit bound")
    (check (check-certificate problem (solution-certificate found)) t "node limit certificate")
    (out "  the facts a purpose can speak about: ~(~s~)~%"
         (remove-if-not (lambda (fact) (member (second fact) '(:bound :gap :relative-gap)))
                        (acceptance:answer-facts found)))
    (out "~%Is it good enough? No option of the solver says: there is no gap tolerance.~%~
          The purpose says, as acceptance criteria (optimize-protocol/acceptance).~%")
    (judge-for found "the default criteria: there is an answer, nothing required is contradicted" t)
    (judge-for found "within a tenth of the best possible, (:at-most :relative-gap 0 1/10)" t
               :facts '((:at-most :relative-gap 0 1/10)))
    (judge-for found "worth at least 500, (:at-least :objective 0 500)" t
               :facts '((:at-least :objective 0 500)))
    (judge-for found "within a thousandth, (:at-most :relative-gap 0 1/1000)" nil
               :facts '((:at-most :relative-gap 0 1/1000)))
    (judge-for found "proven optimal, the goal atom (:status :optimal)" nil
               :criteria (proven-criteria))
    (out "~%The same problem with no limit, solved to proof:~%")
    (let* ((backend (simplex))
           (proven (solve problem :backend backend)))
      (multiple-value-bind (nodes iterations) (nodes-and-iterations backend)
        (out "  status ~s, objective ~a, bound ~a, gap ~a, nodes ~d, iterations ~d~%"
             (solution-status proven) (solution-objective proven) (solution-bound proven)
             (solution-gap proven) nodes iterations))
      (out "  the limited answer was ~a short of it, inside its gap of ~a~%"
           (- (solution-objective proven) (solution-objective found)) (solution-gap found))
      (check (solution-status proven) :optimal "proof status")
      (check (solution-objective proven) 519 "proof objective")
      (check (<= (solution-objective found) (solution-objective proven) (solution-bound found))
             t "the objective and the bound bracket the optimum")
      (judge-for proven "within a thousandth, (:at-most :relative-gap 0 1/1000)" t
                 :facts '((:at-most :relative-gap 0 1/1000)))
      (judge-for proven "proven optimal, the goal atom (:status :optimal)" t
                 :criteria (proven-criteria)))
    (out "~%The protocol's :BUDGET counts simplex iterations over all nodes.~%")
    (let* ((backend (simplex))
           (short (solve problem :backend backend :budget 2000)))
      (out "  :budget 2000, unhandled => ~s, objective ~a, bound ~a, gap ~a, nodes ~d~%"
           (solution-status short) (solution-objective short) (solution-bound short)
           (solution-gap short) (simplex:simplex-backend-nodes backend))
      (check (solution-status short) :feasible "budget 2000 status"))
    (let* ((backend (simplex))
           (none (solve problem :backend backend :budget 200)))
      (out "  :budget 200, unhandled  => ~s, values ~s, bound ~a: no integer point yet~%"
           (solution-status none) (solution-values none) (solution-bound none))
      (check (solution-status none) :budget "budget 200 status"))
    (let* ((backend (simplex))
           (reports '())
           (resumed (handler-bind ((optimize-budget-exceeded
                                     (lambda (c)
                                       (push (optimize-budget-exceeded-budget c) reports)
                                       (store-value 20000 c))))
                      (solve problem :backend backend :budget 2000))))
      (out "  :budget 2000 with a handler that calls (STORE-VALUE 20000): reported ~s,~%~
            ~2@tthe same search goes on => ~s, objective ~a, nodes ~d~%"
           (reverse reports) (solution-status resumed) (solution-objective resumed)
           (simplex:simplex-backend-nodes backend))
      (check (solution-status resumed) :optimal "store-value status")
      (check (solution-objective resumed) 519 "store-value objective")
      (check (length reports) 1 "budget reported once"))))

;;; 18. The SAT bridge ---------------------------------------------------------

(defun formula-data (formula)
  (sat:formula->sexp formula))

(defun demo-bridge ()
  (let* ((problem (jobs 20))
         (backend (simplex))
         (bridge (bridge))
         (searched (solve problem :backend backend))
         (bridged (solve problem :backend bridge)))
    (out "The assignment of section 16 with a side row: at most 20 hours in all.~%~
          Its relaxation is fractional. The same problem is solved twice: by branch~%~
          and bound, and by sat-protocol's pseudo-Boolean MINIMIZE on sat-backend-cdcl~%~
          through (make-instance 'sat-bridge-backend), capabilities ~s.~%"
         (backend-capabilities bridge))
    (out "  relaxation       objective ~a~%"
         (solution-objective (solve (relaxation problem) :backend (simplex))))
    (multiple-value-bind (nodes iterations) (nodes-and-iterations backend)
      (out "  branch and bound ~s, objective ~a, ~a~%                   ~d nodes, ~d iterations~%"
           (solution-status searched) (solution-objective searched)
           (nonzero (solution-values searched)) nodes iterations))
    (out "  the bridge       ~s, objective ~a, ~a~%"
         (solution-status bridged) (solution-objective bridged)
         (nonzero (solution-values bridged)))
    (out "                   bound ~a, duals ~s, certificate claim ~s, CHECK-CERTIFICATE => ~s~%"
         (solution-bound bridged) (solution-duals bridged)
         (first (solution-certificate bridged))
         (check-certificate problem (solution-certificate bridged)))
    (check (solution-status searched) :optimal "assignment by search")
    (check (solution-status bridged) :optimal "assignment by the bridge")
    (check (solution-objective searched) 21 "assignment with hours")
    (check (solution-objective bridged) (solution-objective searched) "equal objectives")
    (check (check-certificate problem (solution-certificate bridged)) t "bridge certificate"))
  (out "~%The mapping as data, PROBLEM-PSEUDO-BOOLEAN of the van of section 16 with one~%~
        more row (the easel only with the drum):~%")
  (let* ((problem (make-problem
                   :variables (problem-variables (van))
                   :constraints '((:constraint weight
                                   (<= (+ (* 9 anvil) (* 6 books) (* 5 crate) (* 4 drum) (* 3 easel))
                                       14))
                                  (:constraint stand (<= (- easel drum) 0)))
                   :objective '(:maximize (+ (* 13 anvil) (* 8 books) (* 6 crate) (* 5 drum)
                                           (* 3 easel)))))
         (pb (bridge:problem-pseudo-boolean problem))
         (solution (solve problem :backend (bridge)))
         (best (bridge:pseudo-boolean-cost pb 0)))
    (out "  PSEUDO-BOOLEAN-FORMULA~%    ~(~s~)~%" (formula-data (bridge:pseudo-boolean-formula pb)))
    (out "  PSEUDO-BOOLEAN-NAMED, a formula per row of PROBLEM-ROWS:~%")
    (loop for (id . formula) in (bridge:pseudo-boolean-named pb)
          for data = (formula-data formula)
          unless (eq data :true)
            do (out "    ~(~s~)  ~(~s~)~%" id data)
          finally (out "    and ~d bound rows, each :true: a SAT variable is 0 or 1 already~%"
                       (count :true (bridge:pseudo-boolean-named pb)
                              :key (lambda (entry) (formula-data (cdr entry))))))
    (out "  PSEUDO-BOOLEAN-OBJECTIVE, to minimise (maximising is paying for what stays):~%    ~(~s~)~%"
         (loop for (weight . literal) in (bridge:pseudo-boolean-objective pb)
               collect (cons weight (formula-data literal))))
    (out "  PSEUDO-BOOLEAN-COST maps a SAT cost back, exactly: cost 0 is ~a, the worth of~%~
          ~2@tevery parcel; the answer ~a is the cost ~a~%"
         best (solution-objective solution) (- best (solution-objective solution)))
    (out "  the bridge's answer: ~s, ~a, objective ~a~%"
         (solution-status solution) (nonzero (solution-values solution))
         (solution-objective solution))
    (check (bridge:pseudo-boolean-cost pb (- best (solution-objective solution)))
           (solution-objective solution) "cost maps back")
    (check (solution-objective solution)
           (solution-objective (solve problem :backend (simplex))) "van with a stand"))
  (out "~%Infeasible: the assignment in at most 7 hours.~%")
  (let* ((problem (jobs 7))
         (bridge (bridge))
         (bridged (solve problem :backend bridge))
         (searched (solve problem :backend (simplex))))
    (out "  the bridge       ~s, certificate ~s (UNSAT has no Farkas certificate)~%"
         (solution-status bridged) (solution-certificate bridged))
    (out "  branch and bound ~s, certificate claim ~s: the relaxation itself is infeasible~%"
         (solution-status searched) (first (solution-certificate searched)))
    (multiple-value-bind (core irreducible) (infeasible-core problem :backend bridge)
      (out "  INFEASIBLE-CORE on the bridge, sat-protocol's UNSAT-CORE, by row id:~%~
            ~4@t~(~s~), irreducible ~s~%" core irreducible)
      (out "    every task needs a worker, and the quickest worker of each takes 2 hours: 8 in all~%")
      (let ((without (solve (restrict-problem problem (remove 'hours core)) :backend bridge)))
        (out "    the core without the hours row: ~s~%" (solution-status without))
        (check (solution-status without) :optimal "core without hours"))
      (check core '(saw sand glue paint hours) "core by row id")
      (check irreducible t "core is irreducible"))
    (check (solution-status bridged) :infeasible "bridge infeasible")
    (check (solution-status searched) :infeasible "search infeasible"))
  (out "~%And back: a sat-protocol formula and a MINIMIZE objective as a 0-1 problem.~%")
  (let* ((x (sat:sat-var 'x))
         (y (sat:sat-var 'y))
         (z (sat:sat-var 'z))
         (formula (sat:sat-and (sat:sat-or x y)
                               (sat:sat-or (sat:sat-not x) z)
                               (sat:sat-pb-at-most (list (cons 2 x) (cons 3 y) (cons 2 z)) 4)))
         (objective (list (cons 3 x) (cons 2 y) (cons 2 z)))
         (problem (bridge:pseudo-boolean-problem formula objective))
         (backend (simplex))
         (solution (solve problem :backend backend)))
    (out "  the formula   ~(~s~)~%  the objective ~(~s~)~%"
         (formula-data formula)
         (loop for (weight . literal) in objective collect (cons weight (formula-data literal))))
    (out "  PSEUDO-BOOLEAN-PROBLEM, as data:")
    (show-data (problem-form problem))
    (out "  branch and bound: ~s, ~a, objective ~a, ~d node~:p~%"
         (solution-status solution) (pairs (solution-values solution))
         (solution-objective solution) (simplex:simplex-backend-nodes backend))
    (multiple-value-bind (model cost optimal-p)
        (sat:minimize formula objective :backend (make-instance 'cdcl:cdcl-backend))
      (out "  sat-protocol's MINIMIZE on the formula: cost ~a, optimal ~s, true: ~(~s~)~%"
           cost optimal-p (loop for (name . value) in model when value collect name))
      (check (solution-objective solution) cost "the objective is the SAT cost"))))

;;; 19. Coarseness relative to an estimate -------------------------------------

(defun batch ()
  "Lots of 3 machine hours each and extra hours sold as they are, 20 hours."
  (make-problem
   :variables '((lots :kind :integer :lower 0 :upper 8) (extra :lower 0))
   :constraints '((:constraint machine (<= (+ (* 3 lots) extra) 20)))
   :objective '(:maximize (+ (* 7 lots) (* 2 extra)))))

(defun demo-coarseness ()
  (let* ((problem (batch))
         (exact (solve problem :backend (simplex)))
         (values (solution-values exact)))
    (flet ((stand-in (accuracy)
             (make-solution problem :optimal :values values :exact-p nil :accuracy accuracy)))
      (out "A float backend states an accuracy, and every number of its answer is an~%~
            interval. Whether an interval is too wide is judged against the size to~%~
            expect of the quantity, an estimate derived from the problem.~%")
      (show-data (problem-form problem))
      (out "  the exact answer: ~a, objective ~a~%" (pairs values) (solution-objective exact))
      (out "~%A stand-in for a float backend's answer: the same values with :exact-p nil~%~
            and :accuracy 2 (each number within twice its size).~%")
      (let* ((rough (stand-in 2))
             (judgement (acceptance:judge rough)))
        (out "  the estimates and the widths over them, of ANSWER-FACTS:~%")
        (loop for fact in (acceptance:answer-facts rough)
              when (member (first fact) '(:expected :coarseness :no-estimate))
                do (out "    ~(~s~)~%" fact))
        (out "  judged by the default criteria:~%")
        (check (show-judgement judgement) nil "a wide answer is refused")
        (out "  every wide quantity, (judgement-query j '(:wide ?kind ?subject)): ~(~s~)~%"
             (sort (loop for binding in (acceptance:judgement-query judgement '(:wide ?kind ?subject))
                         collect (mapcar #'cdr binding))
                   #'string< :key #'prin1-to-string)))
      (out "~%The same values with :accuracy 1/1000:~%")
      (check (show-judgement (acceptance:judge (stand-in 1/1000))) t "a fine answer is accepted")
      (out "  extra has no upper bound, so it has no estimate, and the objective that~%~
            ~2@tmentions it has none: they are not judged for coarseness, and the last line says so.~%")
      (out "~%The caller knows better and states an estimate, (:expected :value extra 10):~%")
      (check (show-judgement (acceptance:judge (stand-in 1/1000)
                                               :facts '((:expected :value extra 10))))
             t "a stated estimate")
      (out "~%A stricter limit is one more fact, (:coarseness-limit 1/2000):~%")
      (check (show-judgement (acceptance:judge (stand-in 1/1000)
                                               :facts '((:coarseness-limit 1/2000))))
             nil "a stricter limit"))))

;;; 20. Conditions and restarts ------------------------------------------------

(defun demo-integer-conditions ()
  (out "The bridge takes 0-1 problems. One :REAL variable is OPTIMIZE-NOT-ZERO-ONE, an~%~
        OPTIMIZE-UNSUPPORTED, with the restart USE-BACKEND:~%")
  (let* ((problem (make-problem
                   :variables '((a :kind :boolean) (b :kind :boolean) (r :lower 0 :upper 3/2))
                   :constraints '((:constraint cap (<= (+ (* 2 a) b r) 3)))
                   :objective '(:maximize (+ (* 3 a) (* 2 b) r))))
         (bridge (bridge))
         (backend (simplex))
         (signalled '())
         (solution (handler-bind ((bridge:optimize-not-zero-one
                                    (lambda (c)
                                      (push (type-of c) signalled)
                                      (out "  OPTIMIZE-NOT-ZERO-ONE: ~a~%" c)
                                      (out "    variable ~(~s~), reason ~s, missing ~s, an OPTIMIZE-UNSUPPORTED: ~s~%"
                                           (bridge:optimize-not-zero-one-variable c)
                                           (bridge:optimize-not-zero-one-reason c)
                                           (optimize-unsupported-missing c)
                                           (typep c 'optimize-unsupported))
                                      (out "    restarts offered: ~(~s~)~%" (offered c))
                                      (use-backend backend c))))
                     (solve problem :backend bridge))))
    (out "  (USE-BACKEND simplex) => ~s, ~a, objective ~a, ~d node~:p~%"
         (solution-status solution) (pairs (solution-values solution))
         (solution-objective solution) (simplex:simplex-backend-nodes backend))
    (check (length signalled) 1 "not-zero-one signalled once")
    (check (solution-status solution) :optimal "use-backend from the bridge")
    (check (solution-objective solution) 5 "mixed objective")
    (handler-case (bridge:problem-pseudo-boolean problem)
      (bridge:optimize-not-zero-one (c)
        (out "  PROBLEM-PSEUDO-BOOLEAN signals it too: ~a~%" c))
      (:no-error (&rest values)
        (declare (ignore values))
        (check :returned :signalled "problem-pseudo-boolean of a mixed problem"))))
  (out "~%An integer with a wider range is refused the same way:~%")
  (handler-case (solve (make-problem :variables '((n :kind :integer :lower 0 :upper 3))
                                     :objective '(:maximize n))
                       :backend (bridge))
    (bridge:optimize-not-zero-one (c)
      (out "  OPTIMIZE-NOT-ZERO-ONE: ~a~%" c)
      (check (bridge:optimize-not-zero-one-variable c) 'n "wide integer"))
    (:no-error (&rest values)
      (declare (ignore values))
      (check :returned :signalled "a wide integer on the bridge")))
  (out "~%A quadratic objective over integer variables: no backend of this tour has~%~
        both :INTEGER and :QUADRATIC.~%")
  (let ((problem (make-problem :variables '((n :kind :integer :lower 0 :upper 5))
                               :objective '(:minimize (square (- n 7/3))))))
    (out "  PROBLEM-REQUIREMENTS ~s~%" (problem-requirements problem))
    (loop for (name backend) in (list (list "simplex" (simplex)) (list "qp" (qp))
                                      (list "the bridge" (bridge)))
          do (handler-case (solve problem :backend backend)
               (optimize-unsupported (c)
                 (out "  ~a: OPTIMIZE-UNSUPPORTED, missing ~s~%" name (optimize-unsupported-missing c)))
               (:no-error (&rest values)
                 (declare (ignore values))
                 (check :returned :signalled (format nil "integer quadratic on ~a" name))))))
  (out "~%A limit that is not a count is a TYPE-ERROR when the backend is made:~%")
  (handler-case (make-instance 'simplex:simplex-backend :node-limit -1)
    (type-error (c)
      (out "  (make-instance 'simplex-backend :node-limit -1): TYPE-ERROR, datum ~s~%"
           (type-error-datum c)))
    (:no-error (&rest values)
      (declare (ignore values))
      (check :returned :signalled "node limit -1"))))

;;; 21. Times ------------------------------------------------------------------

(defparameter *bridge-decisions* 100000
  "The budget, in SAT decisions, of a bridge run that is not left to finish.")

(defun demo-integer-times ()
  (out "0-1 problems on the exact simplex backend (branch and bound, every node~%~
        solved cold) and on the bridge (sat-backend-cdcl). One run each. Rows counts~%~
        constraints and bounds. Where both prove an optimum the objectives are equal.~%~%")
  (out "~35a | ~51a | ~a~%" "" "branch and bound" "SAT bridge")
  (out "  ~22a  ~4@a ~4@a | ~9a  ~9a  ~5@a  ~10@a  ~10a | ~9a  ~9a  ~a~%"
       "problem" "vars" "rows" "status" "objective" "nodes" "iterations" "time"
       "status" "objective" "time")
  (loop for (label problem budget)
          in (list (list "knapsack, 10 items" (knapsack 10) nil)
                   (list "knapsack, 20 items" (knapsack 20) nil)
                   (list "knapsack, 25 items" (knapsack 25) nil)
                   (list "knapsack, 30 items" (knapsack 30) *bridge-decisions*)
                   (list "assignment 4x4, hours" (jobs 20) nil)
                   (list "set cover, 12 by 10" (set-cover 12 10) nil)
                   (list "set cover, 30 by 20" (set-cover 30 20) nil))
        for backend = (simplex)
        do (multiple-value-bind (seconds searched) (timed (solve problem :backend backend))
             (multiple-value-bind (bridge-seconds bridged)
                 (timed (if budget
                            (solve problem :backend (bridge) :budget budget)
                            (solve problem :backend (bridge))))
               (multiple-value-bind (nodes iterations) (nodes-and-iterations backend)
                 (out "  ~22a  ~4d ~4d | ~9s  ~9a  ~5d  ~10d  ~10a | ~9s  ~9a  ~a~%"
                      label (length (problem-variables problem)) (length (problem-rows problem))
                      (solution-status searched) (solution-objective searched) nodes iterations
                      (ms seconds)
                      (solution-status bridged) (solution-objective bridged) (ms bridge-seconds)))
               (check (solution-status searched) :optimal (format nil "~a by search" label))
               (if budget
                   (check (solution-status bridged) :feasible (format nil "~a on the bridge" label))
                   (check (solution-objective bridged) (solution-objective searched)
                          (format nil "~a, equal objectives" label))))))
  (out "~%The bridge's run on 30 items was stopped at ~d SAT decisions (:budget): it holds~%~
        a point and the trivial bound. Without a budget it proves 661 in about 25 s~%~
        (before sat-protocol 0.8.0 it did not finish). Each five items more take it ten~%~
        times longer: a knapsack row with large weights is hard for a SAT encoding and~%~
        easy for a relaxation; rows of ones (assignment, cover) are the other way round.~%"
       *bridge-decisions*))
