;;;; A tour of constraint-logic-protocol on constraint-logic-backend-datalog
;;;; (constraint Datalog, slices CL0 to CL3, cl-stack#1192, cl-stack#1197,
;;;; cl-stack#1210 and cl-stack#1195).
;;;;
;;;; One story: the panels and slots of a user interface that is put together
;;;; while it runs.  A panel has a minimum and a preferred width, a slot has a
;;;; width, and rules with linear constraints say which panel fits which slot
;;;; at which width.  An answer is a set of constraints, not a point, and
;;;; everything printed under a "=>" is data an agent can read back.  Sections 9
;;;; to 14 change the interface while it runs: UPDATE and its deltas.
;;;;
;;;; Sections 15 to 20 are a second story, a workshop with two machines and a
;;;; clock of whole slots: integer and Boolean variables.
;;;;
;;;; Sections 21 to 24 ask both for the best: an objective in a query, and
;;;; what is preferred, by strength.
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
      (check (delta-empty-p delta) t "nothing changed")))
  (let ((*print-pretty* nil))
    (out "~%A delta prints as its two counts; DELTA-FORM is the data:~%")
    (out "  (program-delta (layout))~%    => ~a~%" (program-delta (layout)))))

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

;;; 15. Integer slots and a Boolean choice -----------------------------------

(defparameter *shop-rules*
  '((rule (start ?job ?m ?s) :- (job ?job ?len)
          (:where (:boolean ?m) (:integer ?s)
                  (>= (* 30 ?s) (* 180 ?m))
                  (<= (+ (* 30 ?s) ?len) (+ 120 (* 240 ?m)))))
    (rule (chain ?a ?b ?m ?s ?t) :-
          (before ?a ?b) (job ?a ?len) (start ?a ?m ?s) (start ?b ?m ?t)
          (:where (<= (+ (* 30 ?s) ?len) (* 30 ?t))))
    (rule (tight ?a ?b ?m ?s) :- (chain ?a ?b ?m ?s ?t) (job ?a ?len)
          (:where (<= (* 30 ?t) (+ (* 30 ?s) ?len 10))))
    (rule (split ?p ?f ?d) :- (shift ?day)
          (:where (:boolean ?p) (:boolean ?f) (:boolean ?d)
                  (<= (+ (* 45 ?p) (* 75 ?f) (* 90 ?d)) 180)
                  (>= (+ (* 45 ?p) (* 75 ?f) (* 90 ?d)) 90))))
  "A job starts at a whole slot of 30 minutes on machine 0 or 1; two jobs follow
each other on one machine; they do so with at most 10 minutes between; and which
of the three jobs go to machine 1.")

(defparameter *shop-facts*
  '((job paint 45) (job fold 75) (job drill 90)
    (before paint fold) (before fold drill)
    (shift monday))
  "(job name minutes), (before first second), (shift day).")

(defun shop (&key (rules *shop-rules*) store)
  (apply #'make-program :rules rules :facts *shop-facts* :backend (backend)
         (when store (list :store store))))

(defun relaxed (rule)
  "RULE over the reals: no (:integer x), and (:boolean x) as its two bounds."
  (flet ((relax (constraint)
           (case (first constraint)
             (:integer '())
             (:boolean `((>= ,(second constraint) 0) (<= ,(second constraint) 1)))
             (t (list constraint)))))
    (mapcar (lambda (literal)
              (if (and (consp literal) (eq (first literal) :where))
                  `(:where ,@(mapcan #'relax (rest literal)))
                  literal))
            rule)))

(defun demo-integers ()
  (out "A workshop. Machine 0 runs from minute 0 to 120, machine 1 from 180 to 360. A~%")
  (out "job starts at a whole slot of 30 minutes. ?m is the machine, 0 or 1, ?s and ?t~%")
  (out "are slots. (:boolean ?m) and (:integer ?s) are constraints like the others:~%~%")
  (out "~{  ~s~%~}~%" *shop-rules*)
  (out "~{  ~s~%~}~%" *shop-facts*)
  (let ((program (shop))
        (real (shop :rules (mapcar #'relaxed *shop-rules*))))
    (check (program-complete-p program) t "the workshop is complete")
    (out "One fact holds both machines. An answer names its integers first; a Boolean~%")
    (out "is an integer from 0 to 1:~%")
    (show-list "(query program '(start fold ?m ?s))" (query program '(start fold ?m ?s)))
    (show-list "(query program '(start fold 0 ?s))" (query program '(start fold 0 ?s)))
    (show-list "(query program '(start fold 1 ?s))" (query program '(start fold 1 ?s)))
    (check (data (query program '(start fold 0 ?s)))
           '((:constrained (start fold 0 ?s) (:integer ?s) (>= ?s 0) (<= ?s 1)))
           "slots of fold on machine 0")
    (out "~%A whole slot, a slot and a half, half a machine. Beside it the same rules over~%")
    (out "the reals, without (:integer ...) and with 0 <= ?m <= 1 for (:boolean ?m):~%")
    (loop for (atom whole relaxation) in '(((start fold 0 1) t t)
                                           ((start fold 0 3/2) nil t)
                                           ((start fold 1/2 3) nil t)
                                           ((start fold 0 2) nil nil))
          do (out "  (holds-p program '~s) => ~s, over the reals ~s~%"
                  atom (holds-p program atom) (holds-p real atom))
             (check (holds-p program atom) whole "holds over the integers")
             (check (holds-p real atom) relaxation "holds over the reals"))
    (out "~%Paint, then fold, on one machine. Together they are 120 minutes, as long as~%")
    (out "machine 0 runs, but fold would have to start at minute 45, which is no slot:~%")
    (show-list "(query program '(chain paint fold ?m ?s ?t))"
               (query program '(chain paint fold ?m ?s ?t)))
    (show-list "(query program '(chain paint fold 0 ?s ?t))"
               (query program '(chain paint fold 0 ?s ?t)))
    (show-list "the same over the reals, a plan nobody can carry out"
               (query real '(chain paint fold 0 ?s ?t)))
    (check (query program '(chain paint fold 0 ?s ?t)) '() "no whole slots on machine 0")
    (check (data (query real '(chain paint fold 0 ?s ?t))) '((chain paint fold 0 0 3/2))
           "the relaxation's plan")))

;;; 16. The zero-one backend ---------------------------------------------------

(defclass noting ()
  ((questions :initform '() :accessor questions))
  (:documentation "Notes the integer variables of every problem it solves."))

(defclass noting-bridge (noting bridge:sat-bridge-backend) ())

(defclass noting-simplex (noting simplex:simplex-backend) ())

(defmethod optimize:backend-solve :before ((backend noting) problem &key &allow-other-keys)
  (push (sort (copy-list (optimize:problem-integer-variables problem)) #'string<)
        (questions backend)))

(defun question-counts (backend)
  "((variables count) ...) of the problems BACKEND solved."
  (let ((questions (questions backend)))
    (sort (mapcar (lambda (variables)
                    (list variables (count variables questions :test #'equal)))
                  (remove-duplicates questions :test #'equal))
          #'string< :key #'princ-to-string)))

(defun demo-zero-one ()
  (let* ((alone (make-instance 'noting-simplex))
         (exact (make-instance 'noting-simplex))
         (sat (make-instance 'noting-bridge))
         (one (shop :store (make-store :backend alone)))
         (two (shop :store (make-store :backend exact :zero-one-backend sat)))
         (same (same-facts-p (program-facts one) (program-facts two)))
         (counts (mapcar #'question-counts (list alone exact sat))))
    (out "The last rule of the workshop has Booleans only: 1 sends a job to machine 1. A~%")
    (out "store may have a second backend for such 0-1 questions, here the bridge to~%")
    (out "sat-protocol:~%~%")
    (out "  (make-store :zero-one-backend (make-instance 'sat-bridge-backend))~%~%")
    (out "Two subclasses of the public backends note the integer variables of every~%")
    (out "problem they are given to solve, as (variables count), while MAKE-PROGRAM runs:~%")
    (show "one store, simplex only" (first counts))
    (show "with the bridge, to simplex" (second counts))
    (show "with the bridge, to the bridge" (third counts))
    (check (mapcar #'first (third counts)) '((?d ?f ?p)) "the bridge gets the 0-1 questions")
    (check (find '(?d ?f ?p) (second counts) :key #'first :test #'equal) nil
           "simplex gets no 0-1 question")
    (check (length (questions alone)) (+ (length (questions exact)) (length (questions sat)))
           "as many questions in all")
    (out "  the two models are the same => ~s, ~d facts~%" same (length (program-facts two)))
    (check same t "one model on both stores")
    (out "~%Paint 45, fold 75 and drill 90 minutes, at most 180 on machine 1 and 120 on~%")
    (out "machine 0. If fold is on machine 0, drill cannot be there too:~%")
    (show-list "(query program '(split ?p 0 ?d))" (query two '(split ?p 0 ?d)))
    (check (data (query two '(split ?p 0 ?d)))
           '((:constrained (split ?p 0 1) (:integer ?p) (>= ?p 0) (<= ?p 1)))
           "drill goes to machine 1")))

;;; 17. A write ----------------------------------------------------------------

(defun demo-shop-write ()
  (let* ((program (shop))
         (start (program-facts program)))
    (out "A job is added: varnish, 60 minutes, before paint.~%~%")
    (show-update program :assert '((job varnish 60) (before varnish paint)))
    (check (length (delta-added (program-delta program))) 5 "facts added with varnish")
    (check (delta-removed (program-delta program)) '() "nothing removed")
    (check (holds-p program '(chain varnish paint 0 0 2)) t "varnish and paint on machine 0")
    (out "~%Varnish ends on a slot, so paint can follow it at once, on either machine:~%")
    (dolist (atom '((tight varnish paint 0 0) (tight varnish paint 1 6)))
      (out "  (holds-p program '~s) => ~s~%" atom
           (check (holds-p program atom) t "paint follows at once")))
    (let ((delta (update program :retract '((job varnish 60) (before varnish paint)))))
      (out "~%And withdrawn: ~d facts removed, ~d added; the facts are those of the start => ~s~%"
           (length (delta-removed delta)) (length (delta-added delta))
           (check (same-facts-p (program-facts program) start) t "back at the start")))))

;;; 18. Why not at this slot ---------------------------------------------------

(defun demo-shop-why-not ()
  (let ((program (shop))
        (real (shop :rules (mapcar #'relaxed *shop-rules*)))
        (atom '(tight paint fold 1 7)))
    (out "Fold should start within 10 minutes of the end of paint. Paint at slot 7 of~%")
    (out "machine 1, minute 210, does not allow it:~%")
    (let* ((why-not (show-why-not program atom))
           (core (mapcar #'first (reason-core (first (why-not-reasons why-not))))))
      (check core '((<= (* 30 ?t) (+ (* 30 7) 45 10)) (<= (+ (* 2 7) (* -2 ?t)) -3) (:integer ?t))
             "the core and its kind")
      (check-core program why-not))
    (out "~%It says: fold may start at 8 5/6 at the latest, by the rule, and at 8 1/2 at the~%")
    (out "earliest, by the fact of the premise, and its slot ?t is a whole number. There is~%")
    (out "none between the two. The kind is part of the reason: over the reals the atom~%")
    (out "holds.~%  (holds-p real '~s) => ~s~%" atom
         (check (holds-p real atom) t "the slot is allowed over the reals"))
    (out "~%A slot that is no whole number has its kind alone as the core:~%")
    (check (mapcar #'first
                   (reason-core (first (why-not-reasons (show-why-not program '(start fold 0 3/2))))))
           '((:integer 3/2)) "a kind alone")))

;;; 19. An objective, proven and stopped early ---------------------------------

(defparameter *batch-rules*
  '((rule (batch ?a ?b ?c ?d) :- (window ?machine ?minutes)
          (:where (:integer ?a) (:integer ?b) (:integer ?c) (:integer ?d)
                  (>= ?a 0) (>= ?b 0) (>= ?c 0) (>= ?d 0)
                  (<= ?a 4) (<= ?b 4) (<= ?c 4) (<= ?d 4)
                  (<= (+ (* 45 ?a) (* 75 ?b) (* 90 ?c) (* 35 ?d)) ?minutes))))
  "How many pieces of four kinds, 45, 75, 90 and 35 minutes each, fit a window.")

(defun show-solution (label solution)
  (out "  ~a~%    => ~s ~s~%       objective ~s, bound ~s, gap ~s~%" label
       (optimize:solution-status solution) (optimize:solution-values solution)
       (optimize:solution-objective solution) (optimize:solution-bound solution)
       (optimize:solution-gap solution)))

(defun show-judgement (solution limit expected)
  "Judge SOLUTION for a purpose that needs a gap, measured and at most LIMIT."
  (let ((judgement (acceptance:judge
                    solution
                    :criteria (acceptance:extend-criteria
                               acceptance:*default-criteria*
                               :goal '(and (:answered) (:measured :gap 0 ?lo ?hi)
                                       (not (:contradicted))))
                    :facts `((:at-most :gap 0 ,limit)))))
    (out "~%  (:at-most :gap 0 ~s)~%" limit)
    (dolist (line (uiop:split-string (string-right-trim '(#\Newline)
                                                        (acceptance:judgement-explanation judgement))
                                     :separator '(#\Newline)))
      (out "    ~a~%" line))
    (check (acceptance:judgement-accepted-p judgement) expected "the verdict")))

(defun demo-objective ()
  (let* ((program (make-program :rules *batch-rules* :facts '((window long 370))
                                :backend (backend)))
         (fact (first (query program '(batch ?a ?b ?c ?d))))
         (worth '(+ (* 28 ?a) (* 47 ?b) (* 57 ?c) (* 21 ?d)))
         (best (fact-optimum fact :maximize worth))
         (stopped (fact-optimum fact :maximize worth :budget 100)))
    (out "Four kinds of pieces take 45, 75, 90 and 35 minutes; which fit a window of 370?~%")
    (show-list "(query program '(batch ?a ?b ?c ?d))" (list fact))
    (out "~%They are worth 28, 47, 57 and 21. FACT-OPTIMUM of the answer, whose variables~%")
    (out "are named a for ?a:~%")
    (show-solution (format nil "(fact-optimum fact :maximize '~s)" worth) best)
    (check (optimize:solution-status best) :optimal "proven")
    (check (optimize:solution-objective best) 231 "the optimum")
    (out "~%The search stopped after 100 steps. It has a plan, and a proof that no plan is~%")
    (out "worth more than the bound; it does not call the plan optimal:~%")
    (show-solution "the same with :budget 100" stopped)
    (check (optimize:solution-status stopped) :feasible "stopped with a plan")
    (check (<= (optimize:solution-objective stopped) 231 (optimize:solution-bound stopped)) t
           "the optimum is between the plan and the bound")
    (check (holds-p program `(batch ,@(mapcar (lambda (name)
                                                (optimize:solution-value stopped name))
                                              '(a b c d))))
           t "the plan holds")
    (out "~%Is it good enough? That is for the caller's purpose to say, as a fact, and JUDGE of~%")
    (out "optimize-protocol/acceptance decides it by rules. No solver has a tolerance.~%")
    (show-judgement stopped 10 t)
    (show-judgement stopped 1 nil)
    (out "~%The proven optimum meets the strict purpose too:~%")
    (show-judgement best 1 t)))

;;; 20. A variable that cannot be left out -------------------------------------

(defun demo-elimination ()
  (flet ((begins (head)
           (shop :rules (list (first *shop-rules*)
                              `(rule ,head :- (start ?job ?m ?s) (:where (= ?t (* 30 ?s))))))))
    (out "The minute a job starts at, 30 times its slot, with the slot left out:~%~%")
    (out "  (rule (begins ?job ?m ?t) :- (start ?job ?m ?s) (:where (= ?t (* 30 ?s))))~%~%")
    (refused "The fact would have to say that ?t is a multiple of 30, and no list of linear~%constraints says that. It is not approximated; the evaluation stops:"
             (lambda () (begins '(begins ?job ?m ?t)))
             :integer-elimination)
    (out "~%The way out is to keep the slot in the head:~%~%")
    (out "  (rule (begins ?job ?m ?s ?t) :- (start ?job ?m ?s) (:where (= ?t (* 30 ?s))))~%~%")
    (let ((program (begins '(begins ?job ?m ?s ?t))))
      (show-list "(query program '(begins fold 0 ?s ?t))" (query program '(begins fold 0 ?s ?t)))
      (loop for (minute expected) in '((30 1) (45 0))
            for answers = (query program `(begins fold 0 ?s ,minute))
            do (show-list (format nil "(query program '(begins fold 0 ?s ~d))" minute) answers)
               (check (length answers) expected "a job begins on a slot")))))

;;; 21. An objective in a query ------------------------------------------------

(defun show-optima (label optima)
  "Print each optimum: its atom, status and value, and what it violates."
  (out "  ~a~%" label)
  (if optima
      (dolist (optimum optima)
        (let ((solution (optimum-solution optimum)))
          (out "    => ~s ~s~@[ ~s~]~@[ violates ~s~]~%"
               (or (optimum-atom optimum)
                   (constrained-fact-pattern (optimum-answer optimum)))
               (optimize:solution-status solution) (optimize:solution-objective solution)
               (optimize:solution-violations solution))))
      (out "    => ()~%"))
  optima)

(defun show-best (label best)
  "Print what BEST proves of the relation, the optima that attain it and the undecided ones."
  (destructuring-bind (&key status value bound gap complete-p optima undecided) (best-answer-form best)
    (declare (ignore optima undecided))
    (out "  ~a~%    => ~s, value ~s, bound ~s, gap ~s, complete ~s~%" label status value bound gap complete-p))
  (when (best-answer-optima best)
    (show-optima "  the best known" (best-answer-optima best)))
  (when (best-answer-undecided best)
    (show-optima "  undecided" (best-answer-undecided best)))
  best)

(defun atoms (optima)
  (mapcar #'optimum-atom optima))

(defun status (best)
  (optimize:solution-status (best-answer-solution best)))

(defun demo-query-optima ()
  (let ((program (layout)))
    (out "How wide can each panel be in each slot? One optimum for each answer of the query:~%~%")
    (let ((optima (show-optima "(query-optima program '(fits ?panel ?slot ?w) '(:maximize ?w))"
                               (query-optima program '(fits ?panel ?slot ?w) '(:maximize ?w)))))
      (check (length optima) (length (query program '(fits ?panel ?slot ?w))) "one for each answer")
      (check (every (lambda (atom) (holds-p program atom)) (atoms optima)) t "every optimum holds"))
    (out "~%Which panel in which slot is the widest? One optimum over the whole relation, with~%")
    (out "every answer that attains it:~%~%")
    (let ((best (show-best "(query-best program '(fits ?panel ?slot ?w) '(:maximize ?w))"
                           (query-best program '(fits ?panel ?slot ?w) '(:maximize ?w)))))
      (check (status best) :optimal "proven of the relation")
      (check (atoms (best-answer-optima best))
             '((fits inspector centre 900) (fits main centre 900) (fits nav centre 900))
             "three panels tie"))
    (out "~%Two panels beside each other in one slot: the most that main can have when nav~%")
    (out "keeps 250 or more:~%~%")
    (let* ((best (show-best "(query-best program '(share nav main ?slot ?wa ?wb) '(:maximize ?wb) :where '((>= ?wa 250)))"
                            (query-best program '(share nav main ?slot ?wa ?wb) '(:maximize ?wb)
                                        :where '((>= ?wa 250)))))
           (atom (first (atoms (best-answer-optima best)))))
      (check atom '(share nav main centre 250 642) "the optimum")
      (check (nth-value 0 (holds-p program atom)) t "it holds")
      (check (holds-p program '(share nav main centre 250 643)) nil "one more does not"))
    (out "~%A write changes the answers, and the delta says that the relation changed. An optimum~%")
    (out "that was handed out stays what it was; ask again:~%~%")
    (let ((before (query-best program '(fits ?panel ?slot ?w) '(:maximize ?w)))
          (delta (update program :retract '((slot centre 900)) :assert '((slot centre 700)))))
      (out "  (update program :retract '((slot centre 900)) :assert '((slot centre 700)))  => ~a~%" delta)
      (check (getf (best-answer-form before) :value) 900 "the old answer is as it was")
      (let ((after (show-best "(query-best program '(fits ?panel ?slot ?w) '(:maximize ?w))"
                              (query-best program '(fits ?panel ?slot ?w) '(:maximize ?w)))))
        (check (getf (best-answer-form after) :value) 700 "the new optimum")))))

;;; 22. Strengths --------------------------------------------------------------

(defun demo-strengths ()
  (let ((program (layout))
        (ideal '(:constraint ideal (= ?w 280) :strength :medium))
        (roomy '(:constraint roomy (>= ?w 340) :strength :weak)))
    (out "A soft constraint ranks the answers and removes none. Nav would like to be 280 wide;~%")
    (out "with less strength, whoever arranges the window would like 340 or more:~%~%")
    (out "  soft: ~s~%        ~s~%~%" ideal roomy)
    (let ((optima (show-optima "(query-optima program '(fits nav ?slot ?w) nil :soft soft)"
                               (query-optima program '(fits nav ?slot ?w) nil :soft (list ideal roomy)))))
      (check (mapcar #'fourth (atoms optima)) '(280 280 280) "medium comes first"))
    (out "~%The other way round, :weak named as the stronger level. The left slot, 320 wide, cannot~%")
    (out "meet it, so the best of the relation is in the other two:~%~%")
    (let ((best (show-best "(query-best program '(fits nav ?slot ?w) nil :soft soft :levels '(:weak :medium))"
                           (query-best program '(fits nav ?slot ?w) nil :soft (list ideal roomy)
                                                                        :levels '(:weak :medium)))))
      (check (atoms (best-answer-optima best)) '((fits nav centre 340) (fits nav drawer 340)) "two slots")
      (check (optimize:solution-violations (best-answer-solution best)) '((ideal . 60)) "60 too wide"))
    (out "~%Every panel in the left slot, and an objective after the levels: it should keep within 250,~%")
    (out "and among those that come closest the widest wins. Main needs 400 and does not fit:~%~%")
    (let ((best (show-best "(query-best program '(fits ?panel left ?w) '(:maximize ?w) :soft '((:constraint small (<= ?w 250) :strength :strong)))"
                           (query-best program '(fits ?panel left ?w) '(:maximize ?w)
                                       :soft '((:constraint small (<= ?w 250) :strength :strong))))))
      (check (atoms (best-answer-optima best)) '((fits inspector left 250) (fits nav left 250)) "both at 250"))))

;;; 23. What is proven ---------------------------------------------------------

(defparameter *plan-rules*
  '((rule (plan ?machine ?a ?b ?c ?d) :- (window ?machine ?minutes)
          (:where (:integer ?a) (:integer ?b) (:integer ?c) (:integer ?d)
                  (>= ?a 0) (>= ?b 0) (>= ?c 0) (>= ?d 0)
                  (<= ?a 4) (<= ?b 4) (<= ?c 4) (<= ?d 4)
                  (<= (+ (* 45 ?a) (* 75 ?b) (* 90 ?c) (* 35 ?d)) ?minutes))))
  "The pieces of section 19, on each machine that has a window.")

(defun demo-proven ()
  (let* ((program (make-program :rules *plan-rules* :facts '((window long 370) (window short 200))
                                :backend (backend)))
         (pattern '(plan ?machine ?a ?b ?c ?d))
         (worth '(:maximize (+ (* 28 ?a) (* 47 ?b) (* 57 ?c) (* 21 ?d))))
         (best (query-best program pattern worth))
         (stopped (query-best program pattern worth :budget 100)))
    (out "The pieces of section 19, now on two machines with windows of 370 and 200 minutes.~%")
    (out "On which machine is the best plan, and what is it worth?~%~%")
    (show-best (format nil "(query-best program '~s~%      '~s)" pattern worth) best)
    (check (status best) :optimal "proven")
    (check (getf (best-answer-form best) :value) 231 "the optimum of section 19")
    (out "~%Each search stopped after 100 steps. The status, the bound and the gap are those of~%")
    (out "the relation, and a machine that might still have a better plan is undecided:~%~%")
    (show-best "the same with :budget 100" stopped)
    (check (status stopped) :feasible "a plan, not proven")
    (check (<= (getf (best-answer-form stopped) :value) 231 (getf (best-answer-form stopped) :bound)) t
           "the optimum is between the plan and the bound")
    (out "~%JUDGE reads the solution of the relation as it reads any other:~%")
    (show-judgement (best-answer-solution stopped) 10 t)
    (show-judgement (best-answer-solution stopped) 1 nil))
  (out "~%A program that stopped at its step budget may lack answers. The sizes of section 5, the~%")
  (out "greatest one asked: every size derived is proven to hold, the greatest is not proven:~%~%")
  (flet ((greatest (budget)
           (show-best (format nil "with :budget ~d: (query-best program '(size nav ?w) '(:maximize ?w))" budget)
                      (query-best (make-program :rules *grow-rules* :facts *grow-facts* :backend (backend)
                                                :budget budget)
                                  '(size nav ?w) '(:maximize ?w)))))
    (let ((stopped (greatest 3))
          (complete (greatest 100)))
      (check (list (status stopped) (best-answer-complete-p stopped)) '(:feasible nil) "not proven")
      (check (list (status complete) (best-answer-complete-p complete)) '(:optimal t) "proven")
      (check (< (getf (best-answer-form stopped) :value) (getf (best-answer-form complete) :value)) t
             "there was a greater one"))))

;;; 24. No optimum, and what is refused ----------------------------------------

(defun demo-no-optimum ()
  (let ((program (make-program :rules *layout-rules* :facts (cons '(:constrained (slot canvas ?w) (>= ?w 500))
                                                                  *layout-facts*)
                               :backend (backend))))
    (out "A canvas that scrolls has no greatest width, and no panel fits a slot at 100:~%~%")
    (check (status (show-best "(query-best program '(fits nav ?slot ?w) '(:maximize ?w))"
                              (query-best program '(fits nav ?slot ?w) '(:maximize ?w))))
           :unbounded "no greatest width")
    (check (status (show-best "(query-best program '(fits ?panel ?slot ?w) '(:maximize ?w) :where '((<= ?w 100)))"
                              (query-best program '(fits ?panel ?slot ?w) '(:maximize ?w) :where '((<= ?w 100)))))
           :infeasible "no answer")
    (out "~%A question that cannot be asked is refused before any answer is computed:~%~%")
    (flet ((ask (objective &rest keys)
             (lambda () (apply #'query-best program '(fits nav ?slot ?w) objective keys))))
      (refused "An objective over a variable the pattern does not have, (:maximize ?h):"
               (ask '(:maximize ?h)) :non-linear)
      (refused "No objective and no soft constraint:" (ask nil) :malformed)
      (refused "A soft constraint that is :required (that is a :where):"
               (ask nil :soft '((:constraint ideal (= ?w 280) :strength :required))) :malformed)
      (refused "A strict inequality, which no optimum attains:"
               (ask '(:maximize ?w) :where '((< ?w 300))) :strict-inequality))))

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
    (section "15. Whole slots and a choice of machine: (:integer x), (:boolean x)" (demo-integers))
    (section "16. The same rules with the SAT bridge as zero-one backend" (demo-zero-one))
    (section "17. A job comes and goes: the delta with kinds" (demo-shop-write))
    (section "18. Why not at this slot: a core that needs the kind" (demo-shop-why-not))
    (section "19. FACT-OPTIMUM: proven, or stopped early and judged" (demo-objective))
    (section "20. An integer variable that cannot be left out" (demo-elimination))
    (section "21. An objective in a query: of each answer, and of the whole relation" (demo-query-optima))
    (section "22. Strengths: what is preferred, by level" (demo-strengths))
    (section "23. What is proven of the relation, and what is not" (demo-proven))
    (section "24. No optimum, and questions that are refused" (demo-no-optimum))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%"
            *checks* *mismatches*)
    (finish-output)
    (zerop *mismatches*)))
