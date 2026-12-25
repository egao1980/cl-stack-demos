;;;; A tour of constraint-logic-protocol on constraint-logic-backend-datalog
;;;; (constraint Datalog, slices CL0 and CL1, cl-stack#1192 and cl-stack#1197).
;;;;
;;;; One story: the panels and slots of a user interface that is put together
;;;; while it runs.  A panel has a minimum and a preferred width, a slot has a
;;;; width, and rules with linear constraints say which panel fits which slot
;;;; at which width.  An answer is a set of constraints, not a point, and
;;;; everything printed under a "=>" is data an agent can read back.  Sections 9
;;;; to 14 change the interface while it runs: UPDATE and its deltas.
;;;;
;;;; Exported symbols only.  Every expected value is compared with CHECK and
;;;; the summary line reports the mismatches.

(in-package #:harness-demos-constraint-logic)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")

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
  "Run BODY under a banner."
  `(progn (banner ,title) ,@body (finish-output)))

(defun data (x)
  "X as plain data: a constrained fact as the form MAKE-PROGRAM reads in
:facts, a rule as its form, an integer of more than 64 bits as (expt 2 n) or
its size in bits."
  (typecase x
    (constrained-fact
     (if (constrained-fact-ground-p x)
         (constrained-fact-pattern x)
         `(:constrained ,(constrained-fact-pattern x)
                        ,@(data (constrained-fact-constraints x)))))
    (rule (rule-form x))
    (integer
     (cond ((<= (integer-length x) 64) x)
           ((= (logcount (abs x)) 1)
            (let ((power `(expt 2 ,(1- (integer-length (abs x))))))
              (if (minusp x) `(- ,power) power)))
           (t `(:integer-of-bits ,(integer-length x)))))
    (cons (cons (data (car x)) (data (cdr x))))
    (t x)))

(defun show (label x)
  "Print X as data under LABEL."
  (out "  ~a~%    => ~s~%" label (data x)))

(defun show-list (label items)
  "Print ITEMS as data, one a line, under LABEL."
  (out "  ~a~:[~;  => ()~]~%" label (null items))
  (dolist (item items)
    (out "    => ~s~%" (data item))))

(defun print-plist (plist &optional (stream *standard-output*))
  "Print PLIST one key a line; the values of :premises and :reasons are lists
of plists and are printed the same way."
  (pprint-logical-block (stream plist :prefix "(" :suffix ")")
                        (loop
                          (pprint-exit-if-list-exhausted)
                          (let ((key (pprint-pop))
                                (value (pprint-pop)))
                            (write key :stream stream)
                            (write-char #\Space stream)
                            (if (and (member key '(:premises :reasons)) (consp value))
                                (pprint-logical-block (stream value :prefix "(" :suffix ")")
                                                      (loop
                                                        (print-plist (pprint-pop) stream)
                                                        (pprint-exit-if-list-exhausted)
                                                        (pprint-newline :mandatory stream)))
                                (write value :stream stream)))
                          (pprint-exit-if-list-exhausted)
                          (pprint-newline :mandatory stream))))

(defun report (condition)
  "CONDITION's report on one line."
  (let ((*print-pretty* nil))
    (princ-to-string condition)))

(defun backend ()
  (make-instance 'datalog:datalog-backend))

;;; The layout ----------------------------------------------------------------

(defparameter *layout-rules*
  '((rule (fits ?panel ?slot ?w) :-
      (panel ?panel ?lo ?pref) (slot ?slot ?hi)
      (:where (<= ?lo ?w) (<= ?w ?hi)))
    (rule (share ?a ?b ?slot ?wa ?wb) :-
      (beside ?a ?b) (fits ?a ?slot ?wa) (fits ?b ?slot ?wb) (slot ?slot ?hi)
      (:where (<= (+ ?wa ?wb 8) ?hi))))
  "A panel fits a slot at any width from its minimum to the slot's width. Two
panels that may stand beside each other share a slot with a gap of 8.")

(defparameter *layout-facts*
  '((panel nav 200 280) (panel main 400 720) (panel inspector 240 320)
    (beside nav main) (beside main inspector)
    (slot left 320) (slot centre 900)
    (:constrained (slot drawer ?w) (>= ?w 180) (<= ?w 360)))
  "(panel name minimum preferred), (slot name width). The drawer is a slot the
user resizes: its width is not a number but a range, a constrained fact.")

(defun layout (&optional (backend (backend)))
  (make-program :rules *layout-rules* :facts *layout-facts* :backend backend))

;;; 1. Rules, facts, a program --------------------------------------------------

(defun demo-program ()
  (let* ((backend (backend))
         (rule (parse-rule (first *layout-rules*))))
    (out "The rules are data. A (:where ...) literal holds linear constraints:~%~%")
    (out "~{  ~s~%~}~%" *layout-rules*)
    (out "PARSE-RULE of the first one:~%")
    (show "rule-head" (rule-head rule))
    (show "rule-body (the literals without the :where ones)" (rule-body rule))
    (show "rule-constraints" (rule-constraints rule))
    (show "rule-variables" (rule-variables rule))
    (check (rule-constraints rule) '((<= ?lo ?w) (<= ?w ?hi)) "rule-constraints")
    (out "~%The facts. The last one is a constrained fact, a slot whose width is a range:~%~%")
    (out "~{  ~s~%~}~%" *layout-facts*)
    (let ((program (layout backend)))
      (out "MAKE-PROGRAM on a datalog-backend, capabilities ~s, evaluates it:~%"
           (backend-capabilities backend))
      (show "program-complete-p" (program-complete-p program))
      (show "program-termination" (program-termination program))
      (show "open-positions (where a relation can hold a number that is not known)"
            (open-positions *layout-rules* *layout-facts*))
      (show "datalog-backend-statistics" (datalog:datalog-backend-statistics backend))
      (show-list "program-facts :relation fits" (program-facts program :relation 'fits))
      (show-list "program-facts :relation share" (program-facts program :relation 'share))
      (check (program-complete-p program) t "the layout is complete")
      (check (length (program-facts program)) 17 "facts of the model")
      (check (length (program-facts program :relation 'fits)) 7 "fits facts")
      (check (open-positions *layout-rules* *layout-facts*)
             '((fits 2) (share 3 4) (slot 1)) "open positions"))))

;;; 2. A query answered by constraint sets --------------------------------------

(defun show-answer (program answer expressions)
  "Print ANSWER, the bounds of EXPRESSIONS over it, and a sample."
  (out "    => ~s~%" (data answer))
  (dolist (expression expressions)
    (multiple-value-bind (lower upper status) (fact-bounds answer expression)
      (out "         fact-bounds ~s => ~s ~s ~s~%" expression lower upper status)
      (check status :bounds "fact-bounds status")))
  (multiple-value-bind (sample status) (fact-sample answer)
    (out "         fact-sample => ~s ~s, holds-p of it => ~s~%"
         sample status (holds-p program sample))
    (check status :sample "fact-sample status")
    (check (holds-p program sample) t "a sample holds")))

(defun demo-query ()
  (let ((program (layout)))
    (out "Where does nav fit, and how wide?  (query program '(fits nav ?slot ?w))~%")
    (multiple-value-bind (answers complete-p) (query program '(fits nav ?slot ?w))
      (dolist (answer answers)
        (show-answer program answer '(?w)))
      (out "  complete-p => ~s~%" complete-p)
      (check (length answers) 3 "answers for nav")
      (check (multiple-value-list (fact-bounds (third answers) '?w)) '(200 320 :bounds)
             "nav in the left slot"))
    (out "~%Which slot can nav and main share?  (query program '(share nav main ?slot ?wa ?wb))~%")
    (let ((answers (query program '(share nav main ?slot ?wa ?wb))))
      (dolist (answer answers)
        (show-answer program answer '(?wa ?wb (+ ?wa ?wb) (- ?wb ?wa))))
      (check (length answers) 1 "one slot is wide enough")
      (check (multiple-value-list (fact-bounds (first answers) '(+ ?wa ?wb)))
             '(600 892 :bounds) "both widths together"))
    (out "~%The same with a wish of the caller, main at least twice as wide as nav:~%")
    (out "  (query program '(share nav main centre ?wa ?wb) :where '((>= ?wb (* 2 ?wa))))~%")
    (let ((answers (query program '(share nav main centre ?wa ?wb)
                          :where '((>= ?wb (* 2 ?wa))))))
      (dolist (answer answers)
        (show-answer program answer '(?wa ?wb)))
      (check (multiple-value-list (fact-bounds (first answers) '?wa))
             '(200 892/3 :bounds) "nav under the wish"))
    (out "~%No slot holds main and the inspector under 600:~%")
    (let ((answers (query program '(share main inspector ?slot ?wa ?wb)
                          :where '((<= (+ ?wa ?wb) 600)))))
      (show-list "(query program '(share main inspector ?slot ?wa ?wb) :where '((<= (+ ?wa ?wb) 600)))"
                 answers)
      (check answers '() "no answer"))))

;;; 3. holds-p, explain, why-not ------------------------------------------------

(defun proof-data (proof)
  "PROOF as a plist; a base fact is its own proof."
  (if (null (proof-rule proof))
      (list :base-fact (data (proof-fact proof)))
      (list :fact (data (proof-fact proof))
            :rule (data (proof-rule proof))
            :bindings (proof-bindings proof)
            :constraints (proof-constraints proof)
            :negated (proof-negated proof)
            :builtins (proof-builtins proof)
            :premises (mapcar #'proof-data (proof-premises proof)))))

(defun why-not-data (program why-not)
  "WHY-NOT as a plist; a rule is named by its position in PROGRAM."
  (list :fact (why-not-fact why-not)
        :reasons (mapcar (lambda (reason)
                           (list :rule (position (reason-rule reason) (program-rules program))
                                 :kind (reason-kind reason)
                                 :literal (reason-literal reason)
                                 :index (reason-index reason)
                                 :core (data (reason-core reason))))
                         (why-not-reasons why-not))))

(defun show-why-not (program atom)
  "Print the why-not of ATOM; returns it."
  (multiple-value-bind (why-not decided-p) (why-not program atom)
    (progn
      (out "  (why-not program '~s), second value ~s~%    => " atom decided-p)
      (if why-not
          (print-plist (why-not-data program why-not))
          (out "~s" why-not))
      (out "~%"))
    why-not))

(defun check-core (program why-not)
  "Ask the store about the core of WHY-NOT's first reason: it cannot hold, and
can with any one constraint left out."
  (let* ((core (mapcar #'car (reason-core (first (why-not-reasons why-not)))))
         (store (program-store program))
         (whole (store-satisfiable-p store core))
         (without (mapcar (lambda (constraint)
                            (store-satisfiable-p store (remove constraint core)))
                          core)))
    (out "         the store on the core: satisfiable ~s; with one left out ~s~%" whole without)
    (check whole nil "a core cannot hold")
    (check (every #'identity without) t "a core is irreducible")))

(defun demo-explain ()
  (let ((program (layout)))
    (out "HOLDS-P takes a ground atom: is this layout allowed?~%")
    (dolist (case '(((fits nav left 250) t)
                    ((share nav main centre 250 600) t)
                    ((share nav main centre 300 700) nil)
                    ((fits nav drawer 370) nil)))
      (destructuring-bind (atom expected) case
        (out "  (holds-p program '~s) => ~s~%" atom (holds-p program atom))
        (check (holds-p program atom) expected atom)))
    (out "~%EXPLAIN of one that holds is a proof, here printed from its readers~%")
    (out "(proof-fact, proof-rule, proof-bindings, proof-constraints, proof-premises):~%~%")
    (let ((proof (explain program '(share nav main centre 250 600))))
      (progn (out "  ") (print-plist (proof-data proof)) (out "~%~%"))
      (show-list "proof-base-facts (what the answer rests on)" (proof-base-facts proof))
      (show "proof-rules, as positions in program-rules"
            (mapcar (lambda (rule) (position rule (program-rules program)))
                    (proof-rules proof)))
      (check (length (proof-premises proof)) 4 "premises of the share rule")
      (check (proof-constraints proof) '((<= (+ ?wa ?wb 8) 900)) "constraints of the step")
      (check (mapcar #'data (proof-base-facts proof))
             '((beside nav main) (panel main 400 720) (panel nav 200 280) (slot centre 900))
             "base facts of the proof"))
    (out "~%WHY-NOT of one that does not hold: one reason per rule whose head agrees.~%")
    (out "Too wide together. The core is the one constraint of rule 1, with the~%")
    (out "numbers of the atom and of the chosen facts in it:~%")
    (let ((why-not (show-why-not program '(share nav main centre 300 700))))
      (check-core program why-not)
      (check (reason-kind (first (why-not-reasons why-not))) :constraints "kind")
      (check (reason-core (first (why-not-reasons why-not)))
             '(((<= (+ 300 700 8) 900) :rule 0)) "core of the share rule"))
    (out "~%Nav narrower than its minimum. The core is a constraint of a premise, the~%")
    (out "fact chosen for the literal at index 1:~%")
    (let ((why-not (show-why-not program '(share nav main centre 100 600))))
      (check-core program why-not))
    (out "~%Wider than the drawer can be. The core has a constraint of the rule and~%")
    (out "one of the constrained fact; neither alone is a reason:~%")
    (let ((why-not (show-why-not program '(fits nav drawer 370))))
      (check-core program why-not)
      (check (length (reason-core (first (why-not-reasons why-not)))) 2 "two constraints"))
    (out "~%Not a matter of numbers: nobody said nav may stand beside the inspector.~%")
    (let ((why-not (show-why-not program '(share nav inspector centre 250 250))))
      (check (reason-kind (first (why-not-reasons why-not))) :no-match "no-match"))
    (out "~%An atom that holds has no why-not:~%")
    (check (show-why-not program '(fits nav left 250)) nil "why-not of a fact that holds")))

;;; 4. Subsumption ----------------------------------------------------------------

(defparameter *preferred-rule*
  '(rule (fits ?panel ?slot ?w) :-
    (panel ?panel ?lo ?pref) (slot ?slot ?hi)
    (:where (= ?w ?pref) (<= ?pref ?hi)))
  "A panel fits a slot at its preferred width when the slot is that wide.")

(defun demo-subsumption ()
  (let ((range-rule (first *layout-rules*))
        (facts '((panel nav 200 280) (panel main 400 720) (slot left 320) (slot centre 900))))
    (out "A second rule for the same relation: a panel fits at its preferred width.~%~%")
    (out "  ~s~%~%" *preferred-rule*)
    (out "It derives (fits nav left 280), (fits nav centre 280) and (fits main centre 720).~%")
    (out "Each is one point of a range the first rule derives, so the model keeps the~%")
    (out "ranges only: no fact of a model covers another.~%~%")
    (flet ((run (label rules)
             (let* ((backend (backend))
                    (program (make-program :rules rules :facts facts :backend backend))
                    (statistics (datalog:datalog-backend-statistics backend)))
               (out "~a:~%" label)
               (show-list "program-facts :relation fits" (program-facts program :relation 'fits))
               (show "datalog-backend-statistics" statistics)
               (check (length (program-facts program :relation 'fits)) 3 "ranges kept")
               (check (holds-p program '(fits nav left 280)) t "the point still holds")
               statistics)))
      (let ((points-first (run "The points first, then the ranges that cover them"
                               (list *preferred-rule* range-rule)))
            (ranges-first (run "The ranges first" (list range-rule *preferred-rule*))))
        (check (getf points-first :derived) 6 "derived, points first")
        (check (getf ranges-first :derived) 6 "derived, ranges first")
        (out "~%:derived counts the heads derived, :kept those that entered the model,~%")
        (out ":subsumed the facts taken out again because a later one covers them.~%")))
    (out "~%FACT-COVERS-P is the test, on canonical facts (CANONICAL-FACT):~%")
    (let ((range (canonical-fact '(fits nav left ?w) '((>= ?w 200) (<= ?w 320))))
          (point (canonical-fact '(fits nav left ?w) '((= ?w 280))))
          (wider (canonical-fact '(fits nav left ?x) '((>= ?x 250) (<= ?x 400)))))
      (show "range" range)
      (show "point, (fits nav left ?w) with (= ?w 280): a fixed variable becomes its number" point)
      (show "wider" wider)
      (flet ((covers (general-name general specific-name specific expected)
               (multiple-value-bind (covers-p decided-p) (fact-covers-p general specific)
                 (out "  (fact-covers-p ~a ~a) => ~s, decided ~s~%"
                      general-name specific-name covers-p decided-p)
                 (check (list covers-p decided-p) (list expected t)
                        (list general-name specific-name)))))
        (covers "range" range "point" point t)
        (covers "point" point "range" range nil)
        (covers "range" range "wider" wider nil)
        (covers "wider" wider "range" range nil))
      (multiple-value-bind (fact status)
          (canonical-fact '(fits nav left ?w) '((>= ?w 400) (<= ?w 320)))
        (out "  (canonical-fact '(fits nav left ?w) '((>= ?w 400) (<= ?w 320))) => ~s ~s~%"
             fact status)
        (check status :infeasible "constraints that cannot hold")))))

;;; 5. The termination check --------------------------------------------------------

(defparameter *grow-rules*
  '((rule (size ?panel ?w) :- (panel ?panel ?lo ?pref) (:where (= ?w ?lo)))
    (rule (size ?panel ?w) :- (size ?panel ?w0)
      (:where (= ?w (+ ?w0 40)) (<= ?w 480))))
  "The sizes a panel snaps to: its minimum, then steps of 40 up to 480. The
second rule computes a new number from an old one of the same relation.")

(defparameter *grow-facts* '((panel nav 200 280)))

(defun demo-termination ()
  (out "CHECK-TERMINATION reads the rules, not the numbers. The layout has no~%")
  (out "recursion at all:~%")
  (multiple-value-bind (verdict relations) (check-termination *layout-rules* :facts *layout-facts*)
    (out "  (check-termination layout-rules :facts layout-facts) => ~s ~s~%" verdict relations)
    (check (list verdict relations) '(:static nil) "the layout is static"))
  (out "~%The sizes a panel snaps to, each computed from the one before:~%~%")
  (out "~{  ~s~%~}~%" *grow-rules*)
  (multiple-value-bind (verdict relations) (check-termination *grow-rules* :facts *grow-facts*)
    (out "  (check-termination grow-rules :facts grow-facts) => ~s ~s~%" verdict relations)
    (check (list verdict relations) '(:budget (size)) "the sizes need a budget"))
  (out "~%The bound (<= ?w 480) ends this program, but the check does not look at~%")
  (out "numbers: a relation that recurs through an open position runs under a budget.~%")
  (out "~%:termination :static asks for a program that needs none, and is refused:~%")
  (handler-case (make-program :rules *grow-rules* :facts *grow-facts* :backend (backend)
                              :termination :static)
    (constraint-logic-unbounded-recursion (c)
      (out "  CONSTRAINT-LOGIC-UNBOUNDED-RECURSION: ~a~%    relations ~s~%"
           (report c) (constraint-logic-unbounded-recursion-relations c))
      (check (constraint-logic-unbounded-recursion-relations c) '(size) "relations")
      (check (typep c 'constraint-logic-error) t "it is a constraint-logic-error"))
    (:no-error (program)
      (declare (ignore program))
      (check :returned :signalled ":termination :static on the sizes")))
  (out "~%Its restart CONTINUE goes on under the budget:~%")
  (let* ((signalled '())
         (program (handler-bind ((constraint-logic-unbounded-recursion
                                   (lambda (c)
                                     (push (type-of c) signalled)
                                     (continue c))))
                    (make-program :rules *grow-rules* :facts *grow-facts* :backend (backend)
                                  :termination :static))))
    (out "  signalled ~s, then CONTINUE:~%" signalled)
    (show "program-complete-p, program-steps"
          (list (program-complete-p program) (program-steps program)))
    (show-list "program-facts :relation size" (program-facts program :relation 'size))
    (check signalled '(constraint-logic-unbounded-recursion) "signalled once")
    (check (program-complete-p program) t "the sizes end")
    (check (program-steps program) 8 "steps of the sizes"))
  (out "~%The same :termination :static on the layout signals nothing:~%")
  (let ((program (make-program :rules *layout-rules* :facts *layout-facts* :backend (backend)
                               :termination :static)))
    (show "program-complete-p, program-steps"
          (list (program-complete-p program) (program-steps program)))
    (check (program-steps program) 0 "a static program takes no steps")))

;;; 6. The step budget --------------------------------------------------------------

(defun demo-budget ()
  (out "A step is one kept fact of a budgeted relation. The sizes with :budget 3;~%")
  (out "CONSTRAINT-LOGIC-BUDGET-EXCEEDED is a condition, not an error, and nobody~%")
  (out "handles it here (the handler only takes notes):~%")
  (let* ((reports '())
         (program (handler-bind ((constraint-logic-budget-exceeded
                                   (lambda (c)
                                     (push (list (constraint-logic-budget-exceeded-reason c)
                                                 (constraint-logic-budget-exceeded-budget c))
                                           reports))))
                    (make-program :rules *grow-rules* :facts *grow-facts* :backend (backend)
                                  :budget 3))))
    (show "signalled (reason budget)" (reverse reports))
    (show "program-complete-p, program-steps"
          (list (program-complete-p program) (program-steps program)))
    (show-list "program-facts :relation size (every one of them holds)"
               (program-facts program :relation 'size))
    (multiple-value-bind (answers complete-p) (query program '(size nav ?w))
      (out "  (query program '(size nav ?w)) => ~d answers, complete-p ~s~%"
           (length answers) complete-p)
      (check complete-p nil "an answer of a stopped program is not complete"))
    (check reports '((:steps 3)) "the budget is reported once")
    (check (program-complete-p program) nil "stopped")
    (check (program-steps program) 3 "three steps")
    (out "~%What a stopped program says about a size it did not reach. 320 is one step~%")
    (out "from 280, which was derived: the second rule answers :incomplete, not \"no\".~%")
    (let ((why-not (show-why-not program '(size nav 320))))
      (check (mapcar #'reason-kind (why-not-reasons why-not)) '(:constraints :incomplete)
             "kinds on the stopped program"))
    (out "  (holds-p program '(size nav 320)) => ~s, from what was derived~%"
         (holds-p program '(size nav 320)))
    (progn
      (out "~%360 is two steps from 280. The stopped program gives it the reasons it gives~%")
      (out "330, which is no size at all: a why-not without :incomplete is a \"never\" only~%")
      (out "when program-complete-p is true.~%")
      (let ((why-not (show-why-not program '(size nav 360))))
        (check (mapcar #'reason-kind (why-not-reasons why-not)) '(:constraints :constraints)
               "360 on the stopped program")))
    (let ((why-not (show-why-not program '(size nav 330))))
      (check (mapcar #'reason-kind (why-not-reasons why-not)) '(:constraints :constraints)
             "330 on the stopped program")))
  (out "~%The same write with a handler that calls (STORE-VALUE 10), ten more steps:~%")
  (let* ((reports '())
         (restarts '())
         (program (handler-bind ((constraint-logic-budget-exceeded
                                   (lambda (c)
                                     (push (list (constraint-logic-budget-exceeded-reason c)
                                                 (constraint-logic-budget-exceeded-budget c))
                                           reports)
                                     (setf restarts
                                           (and (find-restart 'store-value c) '(store-value)))
                                     (store-value 10 c))))
                    (make-program :rules *grow-rules* :facts *grow-facts* :backend (backend)
                                  :budget 3))))
    (show "signalled (reason budget)" (reverse reports))
    (show "restart offered" restarts)
    (show "program-complete-p, program-steps"
          (list (program-complete-p program) (program-steps program)))
    (show-list "program-facts :relation size" (program-facts program :relation 'size))
    (check reports '((:steps 3)) "reported once, then enough")
    (check (program-complete-p program) t "complete after store-value")
    (check (program-steps program) 8 "eight steps")
    (out "~%On the complete program 320 holds, and 520 is refused by the bound:~%")
    (out "  (holds-p program '(size nav 320)) => ~s~%" (holds-p program '(size nav 320)))
    (check (holds-p program '(size nav 320)) t "320 on the complete program")
    (let ((why-not (show-why-not program '(size nav 520))))
      (check (mapcar #'reason-kind (why-not-reasons why-not)) '(:constraints :constraints)
             "520 on the complete program"))))

;;; 7. The size limit ---------------------------------------------------------------

(defparameter *squaring-rules* '((rule (p ?x ?y) :- (p ?x ?z) (p ?z ?y))))

(defparameter *squaring-facts*
  '((:constrained (p ?x ?y) (<= (* 2 ?x) ?y) (<= ?x 0) (<= ?y 0))))

(defun run-squaring (handler)
  "The squaring program with HANDLER for the budget condition:
(values program reports statistics)."
  (let* ((reports '())
         (backend (backend))
         (program (handler-bind ((constraint-logic-budget-exceeded
                                   (lambda (c)
                                     (push (list (constraint-logic-budget-exceeded-reason c)
                                                 (constraint-logic-budget-exceeded-budget c))
                                           reports)
                                     (funcall handler c (length reports)))))
                    (make-program :rules *squaring-rules* :facts *squaring-facts*
                                  :backend backend))))
    (values program (reverse reports) (datalog:datalog-backend-statistics backend))))

(defun show-squaring (program reports statistics)
  (show "signalled (reason budget)" reports)
  (show "program-complete-p, program-steps"
        (list (program-complete-p program) (program-steps program)))
  (show-list "program-facts" (program-facts program))
  (show "fact-size of each (bits of its largest number)"
        (mapcar #'fact-size (program-facts program)))
  (show "datalog-backend-statistics" statistics))

(defun demo-size ()
  (out "A program of one rule and one constrained fact (constraint-logic-protocol 0.1.1):~%~%")
  (out "~{  ~s~%~}~{  ~s~%~}~%" *squaring-rules* *squaring-facts*)
  (out "p holds for 2x <= y, then 4x <= y, 16x, 256x: each round squares the coefficient,~%")
  (out "and each new fact covers the one before, so the model stays one fact.~%")
  (out "After nine steps the coefficient has 513 bits. The step budget is ~d and~%"
       *constraint-logic-budget*)
  (out "would not stop this before the numbers fill the memory.~%")
  (out "*constraint-logic-size-limit* is ~d bits. Nobody handles the condition:~%"
       *constraint-logic-size-limit*)
  (multiple-value-bind (program reports statistics)
      (run-squaring (lambda (c count) (declare (ignore c count)) nil))
    (show-squaring program reports statistics)
    (check reports '((:size 1024)) "stopped for the size")
    (check (program-complete-p program) nil "the squaring program is incomplete")
    (check (mapcar #'fact-size (program-facts program)) '(513) "bits of the last fact kept")
    (check (getf statistics :kept) (program-steps program) "kept facts are the steps"))
  (out "~%A handler that calls (STORE-VALUE 4096) once gives a new limit, and declines~%")
  (out "the second time:~%")
  (multiple-value-bind (program reports statistics)
      (run-squaring (lambda (c count) (when (= count 1) (store-value 4096 c))))
    (show-squaring program reports statistics)
    (check reports '((:size 1024) (:size 4096)) "stopped again at the new limit")
    (check (program-complete-p program) nil "still incomplete"))
  (out "~%With (let ((*constraint-logic-size-limit* 64)) ...) the stop comes sooner:~%")
  (let ((*constraint-logic-size-limit* 64))
    (multiple-value-bind (program reports statistics)
        (run-squaring (lambda (c count) (declare (ignore c count)) nil))
      (show-squaring program reports statistics)
      (check reports '((:size 64)) "stopped at 64 bits"))))

;;; 8. Conditions and restarts ----------------------------------------------------------

(defun refused (label thunk expected)
  "Call THUNK, which must signal one of the two conditions of a refused form;
print what the condition carries and compare its reason or feature."
  (out "~?~%" label '())
  (handler-case (funcall thunk)
    (constraint-logic-syntax-error (c)
      (out "  CONSTRAINT-LOGIC-SYNTAX-ERROR: ~a~%    reason ~s~%    form   ~s~%"
           (report c) (constraint-logic-syntax-error-reason c)
           (constraint-logic-syntax-error-form c))
      (check (constraint-logic-syntax-error-reason c) expected label))
    (constraint-logic-unsupported (c)
      (out "  CONSTRAINT-LOGIC-UNSUPPORTED: ~a~%    feature ~s~%    form    ~s~%"
           (report c) (constraint-logic-unsupported-feature c)
           (constraint-logic-unsupported-form c))
      (check (constraint-logic-unsupported-feature c) expected label))
    (:no-error (&rest values)
      (declare (ignore values))
      (check :returned :signalled label))))

(defun demo-conditions ()
  (let ((program (layout)))
    (refused "An unsafe rule: ?slot of the head is in no body atom and no constraint."
             (lambda ()
               (make-program :backend (backend)
                             :rules '((rule (fits ?panel ?slot ?w) :-
                                            (panel ?panel ?lo ?pref)
                                            (:where (<= ?lo ?w) (<= ?w ?pref))))))
             :unsafe)
    (refused "~%A constraint that is not linear, the area of a panel:"
             (lambda ()
               (make-program :backend (backend)
                             :rules '((rule (area ?panel ?a) :-
                                        (panel ?panel ?lo ?pref)
                                        (:where (= ?a (* ?w ?h)) (>= ?w ?lo) (>= ?h 100))))))
             :non-linear)
    (refused "~%A strict inequality in :where; the store has none:"
             (lambda ()
               (make-program :backend (backend)
                             :rules '((rule (fits ?panel ?slot ?w) :-
                                        (panel ?panel ?lo ?pref) (slot ?slot ?hi)
                                        (:where (<= ?lo ?w) (< ?w ?hi))))))
             :strict-inequality)
    (refused "~%HOLDS-P of an atom with a variable (that is a question for QUERY):"
             (lambda () (holds-p program '(fits nav left ?w)))
             :not-ground)
    (let ((before (length (program-base-facts program))))
      (refused "~%ASSERT-FACT of a slot that cannot be, at least 400 and at most 300 wide:"
               (lambda ()
                 (assert-fact program '(slot ghost ?w) :where '((>= ?w 400) (<= ?w 300))))
               :infeasible-fact)
      (out "  the program is as it was: ~d base facts before, ~d after~%"
           before (length (program-base-facts program)))
      (check (length (program-base-facts program)) before "a refused write changes nothing"))
    (out "~%A write that is accepted changes the answers: the drawer may now~%")
    (out "be up to 520 wide.~%")
    (retract-fact program '(slot drawer ?w) :where '((>= ?w 180) (<= ?w 360)))
    (assert-fact program '(slot drawer ?w) :where '((>= ?w 180) (<= ?w 520)))
    (show-list "(query program '(fits ?panel drawer ?w))" (query program '(fits ?panel drawer ?w)))
    (check (length (query program '(fits ?panel drawer ?w))) 3 "main fits the wider drawer")
    (out "~%No backend: this demo binds *constraint-logic-backend* to NIL and names a~%")
    (out "backend in every call. Without one, CONSTRAINT-LOGIC-NO-BACKEND:~%")
    (handler-case (make-program :rules *layout-rules* :facts *layout-facts*)
      (constraint-logic-no-backend (c)
        (out "  CONSTRAINT-LOGIC-NO-BACKEND: ~a~%" (report c))
        (check (typep c 'constraint-logic-error) t "no-backend is a constraint-logic-error"))
      (:no-error (program)
        (declare (ignore program))
        (check :returned :signalled "make-program with no backend")))
    (out "A handler that calls USE-BACKEND supplies one, and the write goes on:~%")
    (let* ((signalled '())
           (program (handler-bind ((constraint-logic-no-backend
                                     (lambda (c)
                                       (push (type-of c) signalled)
                                       (use-backend (backend) c))))
                      (make-program :rules *layout-rules* :facts *layout-facts*))))
      (out "  signalled ~s, then USE-BACKEND => a program on a ~(~a~), ~d facts for fits~%"
           signalled (type-of (program-backend program))
           (length (program-facts program :relation 'fits)))
      (check signalled '(constraint-logic-no-backend) "no-backend signalled once")
      (check (length (program-facts program :relation 'fits)) 7 "use-backend result"))))

;;; 9. One write and its delta -------------------------------------------------

(defun same-facts-p (a b)
  "True when the lists of constrained facts A and B are the same, in order."
  (and (= (length a) (length b)) (every #'constrained-fact= a b)))

(defun show-delta (delta)
  "Print DELTA-FORM of DELTA, one fact a line. Returns DELTA."
  (destructuring-bind (&key added removed) (delta-form delta)
    (out "    => (:removed (~@<~{~s~^~:@_~}~:>)~%" removed)
    (out "        :added   (~@<~{~s~^~:@_~}~:>))~%" added))
  delta)

(defun show-update (program &rest write &key assert retract)
  "Do WRITE on PROGRAM; print it, its delta and whether APPLY-DELTA on the facts
before gives the facts after. Returns the delta."
  (out "  (update program~@[~%    :retract '~s~]~@[~%    :assert '~s~])~%" retract assert)
  (let* ((before (program-facts program))
         (delta (apply #'update program write))
         (law (same-facts-p (apply-delta before delta) (program-facts program))))
    (show-delta delta)
    (out "  ~d facts before, ~d after; (apply-delta before delta) is the facts after => ~s~%"
         (length before) (length (program-facts program)) law)
    (check law t "apply-delta gives the facts after")
    (check (same-facts-p (delta-added (program-delta program)) (delta-added delta)) t
           "program-delta is the delta of the write")
    delta))

(defun demo-update ()
  (let ((program (layout)))
    (out "The user drags the left slot from 320 to 450. The old width goes and the new~%")
    (out "one comes in one write, evaluated once, so no reader sees a layout without a~%")
    (out "left slot. The value is the delta: what changed in the model, base facts and~%")
    (out "derived facts. It is printed from DELTA-FORM:~%~%")
    (let ((delta (show-update program :retract '((slot left 320)) :assert '((slot left 450)))))
      (check (list (length (delta-removed delta)) (length (delta-added delta))) '(3 4)
             "three facts out, four in"))
    (out "~%Nav and the inspector keep the slot with a wider range, one fact removed and~%")
    (out "one added each; main, at least 400 wide, fits it for the first time. Nothing~%")
    (out "about the centre slot or the drawer is in the delta.~%")
    (out "~%PROGRAM-DELTA keeps the delta of the last write:~%")
    (show "(length (delta-removed (program-delta program))), the same of delta-added"
          (list (length (delta-removed (program-delta program)))
                (length (delta-added (program-delta program)))))
    (out "~%A write that changes no base fact has an empty delta:~%")
    (let ((delta (update program :assert '((slot left 450)))))
      (show "(delta-empty-p (update program :assert '((slot left 450))))" (delta-empty-p delta))
      (check (delta-empty-p delta) t "nothing changed"))))

;;; 10. A constrained base fact ------------------------------------------------

(defparameter *chat* '(:constrained (panel chat ?lo 300) (>= ?lo 220) (<= ?lo 260))
  "A panel whose minimum width is not settled: somewhere from 220 to 260.")
(defparameter *chat-wider* '(:constrained (panel chat ?lo 300) (>= ?lo 180) (<= ?lo 260))
  "The same with a wider range, which covers *CHAT*.")

(defun demo-constrained-write ()
  (let* ((program (layout))
         (start (program-facts program)))
    (out "A chat panel arrives. Its minimum width is not settled, 220 to 260, so the~%")
    (out "base fact is a constrained one:~%~%")
    (check (length (delta-added (show-update program :assert (list *chat*)))) 4 "chat arrives")
    (out "~%Its designer now allows a minimum from 180. Nothing is retracted, but the new~%")
    (out "fact covers the old one, and a fact that widens is one removed and one added:~%~%")
    (let ((delta (show-update program :assert (list *chat-wider*))))
      (check (list (length (delta-removed delta)) (length (delta-added delta))) '(4 4)
             "four facts widen"))
    (out "~%That is taken back. The first range was covered, not forgotten: it is still a~%")
    (out "base fact, and it comes back with what it derives:~%~%")
    (let ((delta (show-update program :retract (list *chat-wider*))))
      (check (and (member '(fits chat left ?w) (delta-added delta)
                          :key #'constrained-fact-pattern :test #'equal)
                  t)
             t "the covered facts are back"))
    (out "~%And the panel leaves:~%~%")
    (check (length (delta-removed (show-update program :retract (list *chat*)))) 4 "chat leaves")
    (out "  the facts are those of the start => ~s~%"
         (check (same-facts-p start (program-facts program)) t "back at the start"))))

;;; 11. The delta as data ------------------------------------------------------

(defun send-delta (delta)
  "DELTA as text, as it would go to another process."
  (let ((*print-pretty* nil))
    (prin1-to-string (delta-form delta))))

(defun receive-delta (mirror text)
  "Read TEXT and do it as one write on MIRROR."
  (destructuring-bind (&key added removed)
      (let ((*read-eval* nil)) (read-from-string text))
    (update mirror :assert added :retract removed)))

(defun demo-mirror ()
  (let ((program (layout))
        (mirror (make-program :rules '() :facts '() :backend (backend))))
    (flet ((follow (label)
             (let ((text (send-delta (program-delta program))))
               (receive-delta mirror text)
               (out "  ~a~%    ~d added, ~d removed; the mirror has ~d facts, the program's => ~s~%"
                    label (length (delta-added (program-delta program)))
                    (length (delta-removed (program-delta program)))
                    (length (program-facts mirror))
                    (check (same-facts-p (program-facts program) (program-facts mirror)) t label))
               text)))
      (out "Another component, a view or an agent, wants the layout but not its rules. It~%")
      (out "has a program with no rules and no facts, and gets deltas as text, DELTA-FORM~%")
      (out "printed and read back:~%~%")
      (out "  (update mirror :assert added :retract removed)~%~%")
      (follow "after make-program, whose delta is the whole model:")
      (update program :retract '((slot left 320)) :assert '((slot left 450)))
      (let ((text (follow "the left slot goes from 320 to 450:")))
        (update program :assert (list *chat*) :retract '((beside main inspector)))
        (follow "chat arrives, and main and the inspector no longer stand together:")
        (out "~%The second one, as the mirror reads it:~%~%")
        (out "  ~s~%" (read-from-string text))))
    (out "~%The mirror answers as the program does, with no rule in it:~%")
    (let ((there (query program '(fits ?panel left ?w)))
          (here (query mirror '(fits ?panel left ?w))))
      (show-list "(query mirror '(fits ?panel left ?w))" here)
      (out "  the program's answers to the same query are the same => ~s~%"
           (check (same-facts-p there here) t "the mirror's answers")))))

;;; 12. Incremental against from nothing ---------------------------------------

(defun large-facts (n)
  "A layout of N panels, each beside the next, and N slots, named by numbers."
  (append (loop for i from 1 to n collect `(panel ,i ,(+ 180 (* 20 i)) ,(+ 240 (* 20 i))))
          (loop for i from 1 below n collect `(beside ,i ,(1+ i)))
          (loop for i from 1 to n collect `(slot ,(+ 100 i) ,(+ 300 (* 60 i))))))

(defun call-counting (program thunk)
  "Call THUNK, which evaluates and returns a program, PROGRAM when that is not
NIL. Return the counts of the evaluation as a plist, and the program."
  (let* ((before (if program (conformance:counting-store-calls (program-store program)) 0))
         (program (funcall thunk))
         (work (datalog:datalog-backend-statistics (program-backend program)))
         (update (datalog:datalog-backend-update-statistics (program-backend program))))
    (values (list :mode (getf update :mode) :derived (getf work :derived) :kept (getf work :kept)
                  :retracted (getf update :retracted)
                  :store-calls (- (conformance:counting-store-calls (program-store program))
                                  before))
            program)))

(defun make-counted (facts)
  (call-counting nil (lambda ()
                       (make-program :rules *layout-rules* :facts facts :backend (backend)
                                     :store (conformance:make-counting-store)))))

(defun compare-write (program &rest write)
  "Do WRITE on PROGRAM and print its counts beside those of MAKE-PROGRAM on the
same rules and base facts."
  (out "  (update program~{ ~(~s~) '~s~})~%" write)
  (let ((counts (call-counting program (lambda () (apply #'update program write) program))))
    (multiple-value-bind (counts-from-nothing other) (make-counted (program-base-facts program))
      (out "    update       => ~s~%    make-program => ~s~%" counts counts-from-nothing)
      (out "    ~d facts, the same model => ~s~%" (length (program-facts program))
           (check (same-facts-p (program-facts program) (program-facts other)) t
                  "the model from nothing"))
      (check (getf counts :mode) :incremental "the write is incremental")
      (check (getf counts-from-nothing :mode) :from-nothing "make-program is from nothing")
      (check (< (* 10 (getf counts :derived)) (getf counts-from-nothing :derived)) t
             "a tenth of the work")
      (check (< (* 10 (getf counts :store-calls)) (getf counts-from-nothing :store-calls)) t
             "a tenth of the store calls"))))

(defun demo-counts ()
  (out "The same two rules on 12 panels and 12 slots, on a store that counts its~%")
  (out "questions (COUNTING-STORE of constraint-logic-protocol/conformance). :mode and~%")
  (out ":retracted are from DATALOG-BACKEND-UPDATE-STATISTICS, :derived and :kept from~%")
  (out "DATALOG-BACKEND-STATISTICS; both are of the last evaluation.~%~%")
  (multiple-value-bind (counts program) (make-counted (large-facts 12))
    (out "  make-program, ~d base facts, ~d facts in the model~%    => ~s~%"
         (length (program-base-facts program)) (length (program-facts program)) counts)
    (out "~%One more slot, and the same end state made from nothing:~%")
    (compare-write program :assert '((slot 113 620)))
    (out "~%The slot is taken away again:~%")
    (compare-write program :retract '((slot 113 620)))))

;;; 13. A budgeted write -------------------------------------------------------

(defun call-noting (thunk &optional allowance)
  "Call THUNK, noting each CONSTRAINT-LOGIC-BUDGET-EXCEEDED as (reason budget);
with ALLOWANCE answer it with STORE-VALUE. Return the notes."
  (let ((notes '()))
    (handler-bind ((constraint-logic-budget-exceeded
                     (lambda (c)
                       (push (list (constraint-logic-budget-exceeded-reason c)
                                   (constraint-logic-budget-exceeded-budget c))
                             notes)
                       (when allowance (store-value allowance c)))))
      (funcall thunk))
    (nreverse notes)))

(defun demo-budgeted-write ()
  (flet ((sizes () (make-program :rules *grow-rules* :facts *grow-facts* :backend (backend)))
         (show-state (program)
           (show "program-complete-p, program-steps"
                 (list (program-complete-p program) (program-steps program)))
           (show "datalog-backend-update-statistics"
                 (datalog:datalog-backend-update-statistics (program-backend program)))))
    (let ((program (sizes)))
      (out "The sizes of section 5, a recursive relation, complete for nav. Main arrives,~%")
      (out "with five sizes from 320 to 480, and the write may take two steps:~%~%")
      (out "  (update program :assert '((panel main 320 720)) :budget 2)~%")
      (let ((notes (call-noting (lambda ()
                                  (update program :assert '((panel main 320 720)) :budget 2)))))
        (show "signalled constraint-logic-budget-exceeded (reason budget), not handled" notes)
        (check notes '((:steps 2)) "the write is stopped once"))
      (show-state program)
      (out "  the delta, what was derived before the stop~%")
      (show-delta (program-delta program))
      (check (program-complete-p program) nil "the program is not complete")
      (check (length (delta-added (program-delta program))) 3 "the delta of a stopped write")
      (out "~%The budget is of the write: the eight sizes of nav were there and cost nothing.~%")
      (out "The next write that changes something starts from nothing, because the program~%")
      (out "is not complete, and its delta has the sizes that were missing:~%~%")
      (out "  (update program :assert '((panel inspector 440 460)))~%")
      (update program :assert '((panel inspector 440 460)))
      (show-state program)
      (show-delta (program-delta program))
      (check (program-complete-p program) t "complete after the next write"))
    (let ((program (sizes)))
      (out "~%The first write again on a fresh program, with a handler that calls~%")
      (out "(STORE-VALUE 10), ten more steps. The write goes on where it was:~%~%")
      (let ((notes (call-noting (lambda ()
                                  (update program :assert '((panel main 320 720)) :budget 2))
                                10)))
        (show "signalled (reason budget), then STORE-VALUE" notes)
        (check notes '((:steps 2)) "signalled once, then enough"))
      (show-state program)
      (show-delta (program-delta program))
      (check (list (program-complete-p program) (program-steps program)) '(t 5)
             "complete in five steps"))))

;;; 14. A refused write --------------------------------------------------------

(defun demo-refused-write ()
  (let ((program (layout)))
    (update program :retract '((slot left 320)) :assert '((slot left 450)))
    (let ((facts (program-facts program))
          (base-facts (program-base-facts program))
          (delta (program-delta program))
          (ghost '(:constrained (slot ghost ?w) (>= ?w 400) (<= ?w 300))))
      (flet ((unchanged (label)
               (out "  facts, base facts and program-delta as before => ~s~%"
                    (check (list (same-facts-p facts (program-facts program))
                                 (same-facts-p base-facts (program-base-facts program))
                                 (equal (delta-form delta) (delta-form (program-delta program))))
                           '(t t t) label))))
        (out "One write with a retraction, a good slot and a slot that cannot be, at least~%")
        (out "400 and at most 300 wide:~%~%")
        (out "  (update program~%    :retract '((slot left 450))~%    :assert '((slot right 500)~%~14t~s))~%"
             ghost)
        (handler-case (update program :retract '((slot left 450))
                                      :assert (list '(slot right 500) ghost))
          (constraint-logic-syntax-error (c)
            (out "  CONSTRAINT-LOGIC-SYNTAX-ERROR~%    reason ~s~%    form   ~s~%"
                 (constraint-logic-syntax-error-reason c) (constraint-logic-syntax-error-form c))
            (check (constraint-logic-syntax-error-reason c) :infeasible-fact "reason")
            (check (constraint-logic-syntax-error-form c) ghost "the form is the bad element"))
          (:no-error (&rest values)
            (declare (ignore values))
            (check :returned :signalled "a write with a bad element")))
        (unchanged "a refused write changes nothing")
        (out "~%The left slot is still there and the right one is not. Without the bad element~%")
        (out "the same write goes through:~%~%")
        (let ((delta (update program :retract '((slot left 450)) :assert '((slot right 500)))))
          (show-delta delta)
          (check (length (delta-added delta)) 4 "the write without the bad element"))))))

;;; run-demos -------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched."
  (let ((*checks* 0) (*mismatches* 0)
        (*print-right-margin* 100)
        (*print-pretty* t)
        (*print-case* :downcase)
        ;; Symbols of the programs print without a package prefix.
        (*package* (find-package '#:harness-demos-constraint-logic))
        ;; No default backend: every call below names its own.
        (*constraint-logic-backend* nil))
    (format t "~&constraint-logic-protocol ~a, constraint-logic-backend-datalog ~a (~a ~a)~%"
            (asdf:component-version (asdf:find-system "constraint-logic-protocol"))
            (asdf:component-version (asdf:find-system "constraint-logic-backend-datalog"))
            (lisp-implementation-type) (lisp-implementation-version))
    (format t "logic-protocol ~a, optimize-protocol ~a, optimize-backend-simplex ~a~%"
            (asdf:component-version (asdf:find-system "logic-protocol"))
            (asdf:component-version (asdf:find-system "optimize-protocol"))
            (asdf:component-version (asdf:find-system "optimize-backend-simplex")))
    (section "1. Rules with :where, facts with constraints, a program" (demo-program))
    (section "2. A query answered by constraint sets: bounds and a sample" (demo-query))
    (section "3. HOLDS-P, EXPLAIN (a proof as data), WHY-NOT and its infeasible core"
      (demo-explain))
    (section "4. Subsumption: a fact another covers is not kept" (demo-subsumption))
    (section "5. The termination check, and :termination :static" (demo-termination))
    (section "6. The step budget: a stopped program, STORE-VALUE, :incomplete" (demo-budget))
    (section "7. The size limit: numbers that are squared at every step" (demo-size))
    (section "8. Conditions and restarts" (demo-conditions))
    (section "9. UPDATE: one write, and the delta it causes" (demo-update))
    (section "10. A constrained base fact comes, widens, and goes" (demo-constrained-write))
    (section "11. The delta as data: a second program follows the first" (demo-mirror))
    (section "12. Incremental against from nothing, in counts" (demo-counts))
    (section "13. A write stopped at its budget, and continued" (demo-budgeted-write))
    (section "14. A refused write changes nothing" (demo-refused-write))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%"
            *checks* *mismatches*)
    (finish-output)
    (zerop *mismatches*)))
