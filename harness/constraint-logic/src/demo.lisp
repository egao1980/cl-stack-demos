;;;; A tour of constraint-logic-protocol on constraint-logic-backend-datalog
;;;; (constraint Datalog, slice CL0, cl-stack#1192).
;;;;
;;;; One story: the panels and slots of a user interface that is put together
;;;; while it runs.  A panel has a minimum and a preferred width, a slot has a
;;;; width, and rules with linear constraints say which panel fits which slot
;;;; at which width.  An answer is a set of constraints, not a point, and
;;;; everything printed under a "=>" is data an agent can read back.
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
    (out "~%A write that is accepted evaluates the program again: the drawer may now~%")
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
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%"
            *checks* *mismatches*)
    (finish-output)
    (zerop *mismatches*)))
