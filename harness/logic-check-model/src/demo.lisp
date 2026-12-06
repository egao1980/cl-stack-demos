;;;; A tour of CHECK-MODEL, the independent model and proof checker of
;;;; logic-protocol 0.5.0 (logic-protocol/conformance, egao1980/logic-protocol#13),
;;;; run against logic-backend-datalog 0.4.2.
;;;;
;;;; The program is a small access policy: who can reach which host through a
;;;; network with a cycle, and who is allowed or denied there by clearance (a >=
;;;; built-in) and suspension (stratified negation). The checker must accept the
;;;; backend's model, its proofs and its why-not traces, and refuse wrong ones
;;;; planted by hand. Every expected value below was worked out by hand; the
;;;; summary reports the mismatches.

(in-package #:harness-demos-logic-check-model)

;;; Bookkeeping -----------------------------------------------------------------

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
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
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

(defun seconds-since (start)
  (/ (float (- (get-internal-real-time) start) 1d0) internal-time-units-per-second))

;;; Running the checker -----------------------------------------------------------

(defun verdict (thunk)
  "Call THUNK, a check. :ACCEPTED when it returns T, else the problem list of
the MODEL-CHECK-FAILURE it signals."
  (handler-case (if (funcall thunk) :accepted :returned-nil)
    (check:model-check-failure (c) (check:model-check-problems c))))

(defun kinds (problems)
  "The problem kinds, each once, in order."
  (if (listp problems)
      (remove-duplicates (mapcar #'car problems) :from-end t)
      problems))

(defun show-problems (problems &key (limit 8))
  (if (eq problems :accepted)
      (out "    accepted (T)~%")
      (progn
        (out "    refused: ~d problem~:p, kinds ~s~%" (length problems) (kinds problems))
        (loop for p in problems for i from 0
              while (< i limit)
              do (out "      ~s~%" p))
        (when (> (length problems) limit)
          (out "      ... ~d more~%" (- (length problems) limit))))))

(defmacro try-check (label expected-kinds form)
  "Run the check FORM, print LABEL and what came back, and compare the
problem kinds with EXPECTED-KINDS (:ACCEPTED or a list that must all appear)."
  (let ((v (gensym "V")) (want (gensym "WANT")))
    `(let ((,v (verdict (lambda () ,form)))
           (,want ,expected-kinds))
       (out "~%  ~a~%" ,label)
       (show-problems ,v)
       (if (eq ,want :accepted)
           (check ,v :accepted ,label)
           (check (and (listp ,v) (subsetp ,want (kinds ,v))) t ,label))
       ,v)))

;;; The program -----------------------------------------------------------------

(defparameter *rules*
  '((rule (reach ?x ?y) :- (link ?x ?y))
    (rule (reach ?x ?z) :- (link ?x ?y) (reach ?y ?z))
    (rule (entry ?u ?h) :- (member ?u ?g) (grants ?g ?h))
    (rule (can-reach ?u ?h) :- (entry ?u ?h))
    (rule (can-reach ?u ?h) :- (entry ?u ?e) (reach ?e ?h))
    (rule (allowed ?u ?h) :- (can-reach ?u ?h) (clearance ?u ?c) (sensitivity ?h ?s)
                             (>= ?c ?s) (not (suspended ?u)))
    (rule (denied ?u ?h) :- (can-reach ?u ?h) (not (allowed ?u ?h))))
  "Reachability (recursive), entry points by group, then a decision: allowed
needs clearance >= sensitivity and no suspension; denied is reachable and not
allowed (a negation one stratum up).")

(defparameter *facts*
  '(;; the network: app talks back to web, so links have a cycle
    (link gw web) (link web app) (link app db) (link app web) (link app logs)
    (link gw vpn) (link vpn admin) (link admin logs)
    (sensitivity gw 0) (sensitivity web 1) (sensitivity app 2) (sensitivity db 3)
    (sensitivity vpn 1) (sensitivity admin 3) (sensitivity logs 2)
    ;; groups and their entry points
    (grants dev web) (grants ops vpn) (grants contractor web)
    ;; people
    (member alice dev) (clearance alice 3)
    (member bob dev) (clearance bob 2)
    (member carol ops) (clearance carol 2)
    (member dave contractor) (clearance dave 1)
    (member erin ops) (clearance erin 3) (suspended erin)))

(defun make-policy ()
  (logic:make-program :rules *rules* :facts *facts* :budget :unlimited))

(defun rule-no (program n)
  "The Nth rule object (1-based) of PROGRAM."
  (nth (1- n) (logic:program-rules program)))

(defun facts-of (program relation)
  (logic:program-facts program :relation relation))

(defun pairs (facts)
  "((u h) ...) -> \"u→h u→h ...\" grouped by first argument."
  (let ((groups '()))
    (dolist (f facts)
      (let ((e (assoc (second f) groups)))
        (if e (push (third f) (cdr e)) (push (list (second f) (third f)) groups))))
    (format nil "~{~a~^~%      ~}"
            (mapcar (lambda (g) (format nil "~(~a~): ~{~(~a~)~^ ~}" (car g) (reverse (cdr g))))
                    (reverse groups)))))

;;; 1. The program and its model, checked ---------------------------------------

(defvar *p* nil "The policy program of sections 1 to 4.")

(defun demo-model ()
  (let ((p (make-policy)))
    (setf *p* p)
    (out "Rules (logic-protocol rule DSL):~%")
    (dolist (r *rules*) (out "  ~s~%" r))
    (out "~%STRATIFY puts them in ~d strata:~%" (length (logic:stratify (logic:program-rules p))))
    (loop for s in (logic:stratify (logic:program-rules p)) for i from 0
          do (out "  ~d: ~(~{~a~^ ~}~)~%" i s))
    (out "~%~d base facts: ~d links, 7 hosts with a sensitivity 0..3, 3 groups, 5 people~%"
         (length (logic:program-base-facts p)) (length (facts-of p 'link)))
    (out "(clearance alice 3, bob 2, carol 2, dave 1, erin 3; erin is suspended).~%")
    (out "~%The model has ~d facts. Derived relations:~%" (length (logic:program-facts p)))
    (dolist (rel '(reach can-reach allowed denied))
      (let ((fs (facts-of p rel)))
        (out "  ~(~a~) (~d)~%      ~a~%" rel (length fs) (pairs fs))))
    ;; By hand: reach admin 1, app 4, gw 6, vpn 2, web 4; can-reach 4 each for the
    ;; web users, 3 each for the vpn users; allowed alice 4, bob 3, carol 2, dave 1,
    ;; erin 0 (suspended); denied = 18 - 10; 29 + 5 entry + 17 + 18 + 10 + 8 = 87.
    (check (length (logic:program-facts p)) 87 "model size")
    (check (length (facts-of p 'reach)) 17 "reach count")
    (check (length (facts-of p 'can-reach)) 18 "can-reach count")
    (check (length (facts-of p 'allowed)) 10 "allowed count")
    (check (length (facts-of p 'denied)) 8 "denied count")
    (out "~%CHECK-MODEL evaluates every rule body itself (naive nested loop, its own~%~
          built-ins, no backend code), stratum by stratum:~%~
          - closed: no rule instance with a true body has its head outside the model;~%~
          - supported: every fact has an EXPLAIN proof that is a valid, finite, acyclic~%  ~
            derivation;~%~
          - why-not: for a sample of absent facts (up to 6 per head relation), each~%  ~
            reason names the first body literal whose prefix has no solution.~%")
    (let* ((start (get-internal-real-time))
           (v (verdict (lambda () (check:check-model p))))
           (secs (seconds-since start)))
      (out "~%  (check-model policy)~%")
      (show-problems v)
      (out "    in ~,3f s~%" secs)
      (check v :accepted "check-model of the backend's model"))
    (try-check "(check-model policy :why-not <12 absent facts named here>)" :accepted
               (check:check-model p :why-not '((allowed carol admin) (allowed dave db)
                                               (allowed erin vpn) (allowed alice admin)
                                               (allowed bob db) (denied alice db)
                                               (denied gw web) (can-reach alice vpn)
                                               (reach db app) (reach logs gw)
                                               (entry dave vpn) (can-reach carol web))))
    (try-check "(check-model (make-program)) -- the empty program" :accepted
               (check:check-model (logic:make-program :budget :unlimited)))))

;;; 2. EXPLAIN proofs and why-nots, validated --------------------------------------

(defun print-proof (proof program &optional (indent 4))
  (let ((rules (logic:program-rules program)))
    (labels ((walk (p depth)
               (let ((pad (make-string (+ indent (* 2 depth)) :initial-element #\Space)))
                 (if (logic:proof-base-p p)
                     (out "~a~s  [base]~%" pad (logic:proof-fact p))
                     (progn
                       (out "~a~s  [rule ~d~@[, not ~{~s~^ ~}~]~@[, ~{~s~^ ~}~]]~%" pad
                            (logic:proof-fact p)
                            (1+ (position (logic:proof-rule p) rules))
                            (logic:proof-negated p) (logic:proof-builtins p))
                       (dolist (q (logic:proof-premises p)) (walk q (1+ depth))))))))
      (walk proof 0))))

(defun print-why-not (w program)
  (let ((rules (logic:program-rules program)))
    (out "    ~s is not in the model:~%" (logic:why-not-fact w))
    (dolist (r (logic:why-not-reasons w))
      (out "      rule ~d fails at literal ~d: ~s~%"
           (1+ (position (logic:reason-rule r) rules)) (logic:reason-index r)
           (logic:reason-literal r)))))

(defun check-args (program)
  (list :model (logic:program-facts program) :base (logic:program-base-facts program)
        :rules (logic:program-rules program)))

(defun demo-explain ()
  (let ((p *p*))
    (out "EXPLAIN returns a PROOF for a model fact. The demo prints each node with its~%~
          rule number, the negations it read and the built-ins it tested.~%")
    (dolist (fact '((allowed alice db) (denied bob db) (reach web web)))
      (let ((proof (logic:explain p fact)))
        (out "~%  (explain policy '~s): height ~d~%" fact (logic:proof-height proof))
        (print-proof proof p)
        (try-check (format nil "(check-proof <proof of ~s> :model .. :base .. :rules ..)" fact)
                   :accepted
                   (apply #'check:check-proof proof (check-args p)))))
    (out "~%For an absent fact EXPLAIN returns a WHY-NOT: one reason per rule whose~%~
          head matches, each naming the first literal that fails.~%")
    (let ((expected '(((allowed carol admin) 3) ((allowed dave db) 3)
                      ((allowed erin vpn) 4) ((allowed alice admin) 0))))
      (loop for (fact index) in expected
            do (let ((w (logic:explain p fact)))
                 (out "~%")
                 (print-why-not w p)
                 (check (mapcar #'logic:reason-index (logic:why-not-reasons w)) (list index)
                        (format nil "why-not index of ~s" fact))
                 (try-check "(check-why-not <that why-not> :model .. :rules ..)" :accepted
                            (check:check-why-not w :model (logic:program-facts p)
                                                   :rules (logic:program-rules p))))))
    (let ((w (logic:explain p '(can-reach dave admin))))
      (out "~%")
      (print-why-not w p)
      (check (length (logic:why-not-reasons w)) 2 "two can-reach rules, two reasons")
      (try-check "(check-why-not <that why-not> ...)" :accepted
                 (check:check-why-not w :model (logic:program-facts p)
                                        :rules (logic:program-rules p))))))

;;; 3. Planted wrong models ------------------------------------------------------

(defun hand-proof (fact rule bindings &rest premises)
  "A proof node built by hand: RULE a RULE object, NIL for a base fact."
  (make-instance 'logic:proof
                 :fact fact :rule rule :bindings bindings :premises premises
                 :negated (and rule
                               (loop for l in (logic:rule-body rule)
                                     when (and (consp l) (string= (symbol-name (car l)) "NOT"))
                                       collect (logic:substitute-bindings (second l) bindings)))
                 :builtins (and rule
                                (loop for l in (logic:rule-body rule)
                                      when (logic:builtin-literal-p l)
                                        collect (logic:substitute-bindings l bindings)))))

(defun hand-why-not (fact &rest reasons)
  "A why-not built by hand from (RULE LITERAL INDEX) lists."
  (make-instance 'logic:why-not
                 :fact fact
                 :reasons (loop for (rule literal index) in reasons
                                collect (make-instance 'logic:why-not-reason
                                                       :rule rule :literal literal :index index))))

(defun demo-planted ()
  (let* ((p *p*)
         (m (logic:program-facts p))
         (base (logic:program-base-facts p))
         (rules (logic:program-rules p)))
    (out "Each check gets a model, proof or why-not that is wrong in one known way.~%~
          The checker signals MODEL-CHECK-FAILURE; MODEL-CHECK-PROBLEMS is a list of~%~
          (KIND . PLIST). It has no restarts: it is a verdict for a test, the caller~%~
          handles it (here HANDLER-CASE).~%")
    (out "~%-- 3a. An extra fact~%")
    (try-check "(check-model policy :model (cons '(allowed carol admin) model))"
               '(:unsupported :negated-atom-holds)
               (check:check-model p :model (cons '(allowed carol admin) m)))
    (out "    (EXPLAIN has no proof of it, and the proof of (denied carol admin) now~%    ~
          reads (not (allowed carol admin)), which no longer holds.)~%")
    (try-check "(check-model policy :model (cons '(link db gw) model) :base (cons '(link db gw) base))"
               '(:not-closed)
               (check:check-model p :model (cons '(link db gw) m) :base (cons '(link db gw) base)
                                    :proofs nil :why-not nil))
    (out "    (an extra base link whose consequences are missing: :proofs nil :why-not nil)~%")
    (out "~%-- 3b. A missing fact~%")
    (try-check "(check-model policy :model (remove '(reach web db) model))"
               '(:not-closed :proof-fact-not-in-model)
               (check:check-model p :model (remove '(reach web db) m :test #'equal)))
    (try-check "(check-model policy :model (remove '(denied dave db) model))"
               '(:not-closed)
               (check:check-model p :model (remove '(denied dave db) m :test #'equal)))
    (try-check "(check-model policy :model (remove '(suspended erin) model))"
               '(:base-fact-missing)
               (check:check-model p :model (remove '(suspended erin) m :test #'equal)
                                    :proofs nil :why-not nil))
    (out "~%-- 3c. A cyclic proof~%")
    (out "  Links web -> app -> web form a cycle. By hand, with rule 1 (reach from a~%  ~
          link) and rule 2 (a link, then reach):~%    ~
          (reach web app) by rule 2 from (link web app) and (reach app app),~%    ~
          (reach app app) by rule 2 from (link app web) and (reach web app).~%  ~
          Every step is a right rule instance (bindings in the rule's variable order,~%  ~
          ?x ?z ?y); only the derivation is not well-founded.~%")
    (let* ((r1 (rule-no p 1)) (r2 (rule-no p 2))
           (l-web-app (hand-proof '(link web app) nil nil))
           (l-app-web (hand-proof '(link app web) nil nil))
           (inner (hand-proof '(reach web app) r1 '((?x . web) (?y . app)) l-web-app))
           (app-app (hand-proof '(reach app app) r2 '((?x . app) (?z . app) (?y . web))
                                l-app-web inner))
           (outer (hand-proof '(reach web app) r2 '((?x . web) (?z . app) (?y . app))
                              l-web-app app-app)))
      (out "~%  1. A finite tree with (reach web app) below itself:~%")
      (print-proof outer p)
      (try-check "(check-proof <the inner (reach web app), by rule 1> ...)" :accepted
                 (apply #'check:check-proof inner (check-args p)))
      (try-check "(check-proof <the app-app subtree> ...)" :accepted
                 (apply #'check:check-proof app-app (check-args p)))
      (try-check "(check-proof <the whole tree> ...)" '(:cyclic-proof)
                 (apply #'check:check-proof outer (check-args p)))
      (out "~%  2. A circular object: the (reach app app) node's second premise is the~%  ~
          outer (reach web app) node itself, so the tree is infinite.~%")
      (let* ((app-app* (hand-proof '(reach app app) r2 '((?x . app) (?z . app) (?y . web))
                                   l-app-web))
             (outer* (hand-proof '(reach web app) r2 '((?x . web) (?z . app) (?y . app))
                                 l-web-app app-app*)))
        (setf (slot-value app-app* 'logic-protocol::premises) (list l-app-web outer*))
        (try-check "(check-proof <the circular node> ...)" '(:cyclic-proof)
                   (apply #'check:check-proof outer* (check-args p)))))
    (out "~%-- 3d. Wrong steps in a proof~%")
    (let* ((r6 (rule-no p 6))
           (b '((?u . carol) (?h . admin) (?c . 2) (?s . 3))))
      (try-check "(check-proof <(allowed carol admin) by rule 6, clearance 2 >= 3>)"
                 '(:proof-fact-not-in-model)
                 (apply #'check:check-proof
                        (hand-proof '(allowed carol admin) r6 b
                                    (logic:explain p '(can-reach carol admin))
                                    (hand-proof '(clearance carol 2) nil nil)
                                    (hand-proof '(sensitivity admin 3) nil nil))
                        (check-args p)))
      (try-check "the same proof against a model that has (allowed carol admin)"
                 '(:builtin-fails)
                 (check:check-proof
                  (hand-proof '(allowed carol admin) r6 b
                              (logic:explain p '(can-reach carol admin))
                              (hand-proof '(clearance carol 2) nil nil)
                              (hand-proof '(sensitivity admin 3) nil nil))
                  :model (cons '(allowed carol admin) m) :base base :rules rules))
      (try-check "(check-proof <(allowed bob db) as a base fact>)"
                 '(:proof-fact-not-in-model)
                 (apply #'check:check-proof (hand-proof '(allowed bob db) nil nil) (check-args p)))
      (try-check "(check-proof <(allowed bob web) by rule 6, bindings out of order>)"
                 '(:bad-bindings)
                 (apply #'check:check-proof
                        (hand-proof '(allowed bob web) r6 '((?h . web) (?u . bob) (?c . 2) (?s . 1))
                                    (logic:explain p '(can-reach bob web))
                                    (hand-proof '(clearance bob 2) nil nil)
                                    (hand-proof '(sensitivity web 1) nil nil))
                        (check-args p))))
    (out "~%-- 3e. Wrong why-not reasons for (allowed carol admin)~%")
    (out "  The true reason: rule 6 fails at literal 3, (>= 2 3).~%")
    (let ((r6 (rule-no p 6)) (fact '(allowed carol admin)))
      (try-check "reason: literal 1 (clearance carol ?c) fails" '(:why-not-literal-holds)
                 (check:check-why-not (hand-why-not fact (list r6 '(clearance carol ?c) 1))
                                      :model m :rules rules))
      (try-check "reason: literal 4 (not (suspended carol)) fails, but literal 3 already does"
                 '(:why-not-earlier-literal-fails)
                 (check:check-why-not (hand-why-not fact (list r6 '(not (suspended carol)) 4))
                                      :model m :rules rules))
      (try-check "reason: literal 3, but quoted as (>= ?s ?c)" '(:why-not-wrong-literal)
                 (check:check-why-not (hand-why-not fact (list r6 '(>= ?s ?c) 3))
                                      :model m :rules rules))
      (try-check "no reason at all" '(:why-not-candidates)
                 (check:check-why-not (hand-why-not fact) :model m :rules rules)))
    (let ((r4 (rule-no p 4)))
      (try-check "(can-reach dave admin): only rule 4's reason, rule 5's left out"
                 '(:why-not-candidates)
                 (check:check-why-not (hand-why-not '(can-reach dave admin)
                                                    (list r4 '(entry dave admin) 0))
                                      :model m :rules rules)))
    (try-check "a why-not of (allowed alice db), a model fact" '(:why-not-of-a-model-fact)
               (check:check-why-not (hand-why-not '(allowed alice db)) :model m :rules rules))
    (out "~%-- 3f. The condition object~%")
    (handler-case (check:check-model p :model (cons '(allowed carol admin) m))
      (check:model-check-failure (c)
        (out "  (type-of c)                => ~s~%" (type-of c))
        (out "  (model-check-program c)    => ~s~%" (check:model-check-program c))
        (check (check:model-check-program c) p "model-check-program")
        (out "  (length (model-check-problems c)) => ~d~%" (length (check:model-check-problems c)))
        (out "  report (princ c):~%~{    ~a~%~}"
             (split-lines (princ-to-string c)))))))

(defun split-lines (s)
  (loop with start = 0
        for nl = (position #\Newline s :start start)
        collect (subseq s start nl)
        while nl
        do (setf start (1+ nl))))

;;; 4. CHECKED around writes -----------------------------------------------------

(defun demo-checked ()
  (let ((p *p*))
    (out "(checked program form) runs a write, then checks that the DELTA it returned~%~
          is new model - old model (added) and old - new (removed), and CHECK-MODEL~%~
          on the new model.~%")
    (flet ((write-step (label form-fn expected-added expected-removed)
             (let* ((before (logic:program-facts p))
                    (delta (funcall form-fn))
                    (after (logic:program-facts p))
                    (added (logic:sort-facts (set-difference after before :test #'equal)))
                    (removed (logic:sort-facts (set-difference before after :test #'equal))))
               (out "~%  ~a~%    => ~s~%" label delta)
               (out "    added   ~{~s~^ ~}~%" (logic:delta-added delta))
               (out "    removed ~{~s~^ ~}~%" (logic:delta-removed delta))
               (out "    new - old = ~d facts, old - new = ~d facts: ~:[DIFFER~;same as the delta~]~%"
                    (length added) (length removed)
                    (and (equal added (logic:delta-added delta))
                         (equal removed (logic:delta-removed delta))))
               (check (logic:delta-added delta) added (format nil "~a added = new - old" label))
               (check (logic:delta-removed delta) removed (format nil "~a removed = old - new" label))
               (check (logic:delta-added delta) expected-added (format nil "~a added by hand" label))
               (check (logic:delta-removed delta) expected-removed
                      (format nil "~a removed by hand" label)))))
      (write-step "(checked p (update p :assert '((member dave ops))))"
            (lambda () (check:checked p (logic:update p :assert '((member dave ops)))))
            ;; (can-reach dave logs) held already, through web
            '((allowed dave vpn) (can-reach dave admin) (can-reach dave vpn)
              (denied dave admin) (entry dave vpn) (member dave ops))
            '())
      (write-step "(checked p (update p :retract '((suspended erin) (link app logs))))"
            (lambda () (check:checked p (logic:update p :retract '((suspended erin) (link app logs)))))
            '((allowed erin admin) (allowed erin logs) (allowed erin vpn))
            ;; alice and bob lose logs: from web it was only reachable through app
            '((allowed alice logs) (allowed bob logs) (can-reach alice logs) (can-reach bob logs)
              (denied erin admin) (denied erin logs) (denied erin vpn) (link app logs)
              (reach app logs) (reach web logs) (suspended erin)))
      (write-step "(checked p (add-rule p '(rule (audited ?u ?h) :- (allowed ?u ?h) (sensitivity ?h 3))))"
            (lambda () (check:checked p (logic:add-rule p '(rule (audited ?u ?h) :- (allowed ?u ?h)
                                                                 (sensitivity ?h 3)))))
            '((audited alice db) (audited erin admin))
            '()))
    (out "~%  A write that ends in USE-VALUE returns its value, not a delta. CHECKED then~%  ~
          checks that the model did not change. UPDATE under a 1-step budget signals~%  ~
          LOGIC-BUDGET-EXCEEDED; a HANDLER-BIND invokes its USE-VALUE restart:~%")
    (let* ((before (logic:program-facts p))
           (r (handler-bind ((logic:logic-budget-exceeded
                               (lambda (c)
                                 (out "    signalled ~s (operation ~s, ~d steps)~%" (type-of c)
                                      (logic:logic-error-operation c) (logic:logic-error-steps c))
                                 (out "    restarts: ~(~{~a~^ ~}~)~%"
                                      (mapcar #'restart-name (compute-restarts c)))
                                 (invoke-restart 'use-value :abandoned))))
                (check:checked p (logic:update p :assert '((member bob ops))
                                                 :budget (logic:make-budget :steps 1))))))
      (out "    (checked p (update p :assert '((member bob ops)) :budget 1 step)) => ~s~%" r)
      (out "    model unchanged: ~:[NO~;yes~] (~d facts)~%"
           (equal before (logic:program-facts p)) (length (logic:program-facts p)))
      (check r :abandoned "use-value result")
      (check (logic:program-facts p) before "model unchanged after use-value"))
    (out "~%  CHECK-DELTA on its own refuses a delta that is not the change:~%")
    (let ((before '((allowed bob web) (denied bob db)))
          (after '((allowed bob web) (allowed bob db))))
      (try-check "(check-delta <+(allowed bob db) -(denied bob db)> before after)" :accepted
                 (check:check-delta (logic:make-delta :added '((allowed bob db))
                                                      :removed '((denied bob db)))
                                    before after))
      (try-check "(check-delta <+(allowed bob db), nothing removed> before after)"
                 '(:delta-removed)
                 (check:check-delta (logic:make-delta :added '((allowed bob db))) before after))
      (try-check "(check-delta <+(allowed bob db) (allowed bob web) -(denied bob db)> ...)"
                 '(:delta-added)
                 (check:check-delta (logic:make-delta :added '((allowed bob db) (allowed bob web))
                                                      :removed '((denied bob db)))
                                    before after)))))

;;; 5. CHECK-WEAK ------------------------------------------------------------------

(defparameter *weak-rules*
  '((rule (weak ?s exposure ?u ?h) :- (allowed ?u ?h) (sensitivity ?h ?s) (>= ?s 2))
    (rule (weak (1 1) attempt ?u ?h) :- (denied ?u ?h) (sensitivity ?h 3)))
  "Exposure: each allowed access to a host of sensitivity >= 2 costs its
sensitivity (level 0). Attempt: each denied path to a level-3 host costs 1 at
level 1.")

(defun demo-weak ()
  (let ((p (make-policy)))
    (out "Weak rules over the policy model of section 1 (a fresh program):~%")
    (dolist (r *weak-rules*) (out "  ~s~%" r))
    (multiple-value-bind (instances groundings) (logic:weak-instances p *weak-rules*)
      (out "~%(weak-instances p rules) => ~d instances:~%" (length instances))
      (loop for i in instances for g in groundings
            do (out "  ~s   from ~{~s~^ | ~}~%" i g))
      (out "(weak-cost instances) => ~s   (level . sum), highest level first~%"
           (logic:weak-cost instances))
      (check (logic:weak-cost instances) '((1 . 4) (0 . 13)) "weak cost")
      (try-check "(check-weak p rules instances :groundings groundings)" :accepted
                 (check:check-weak p *weak-rules* instances :groundings groundings))
      (try-check "(check-weak p rules (cdr instances)) -- one instance dropped" '(:weak-instances)
                 (check:check-weak p *weak-rules* (cdr instances)))
      (try-check "(check-weak p rules <exposure of alice on app costed 9>)"
                 '(:weak-instances :weak-cost)
                 (check:check-weak p *weak-rules*
                                   (mapcar (lambda (i)
                                             (if (equal (cddr i) '(exposure alice app))
                                                 (list* 9 (cdr i))
                                                 i))
                                           instances)))
      (try-check "(check-weak p rules instances :groundings <first two swapped>)" '(:weak-groundings)
                 (check:check-weak p *weak-rules* instances
                                   :groundings (list* (second groundings) (first groundings)
                                                      (cddr groundings)))))))

;;; 6. Cost of the checker on bigger graphs --------------------------------------

(defun ring-program (n)
  "Hosts 0..N-1 on a ring with a chord every 5 hosts; one user per 10 hosts."
  (let ((facts '()))
    (dotimes (i n)
      (push (list 'link i (mod (1+ i) n)) facts)
      (when (zerop (mod i 5)) (push (list 'link i (mod (+ i 7) n)) facts))
      (push (list 'sensitivity i (mod i 4)) facts))
    (dotimes (k (ceiling n 10))
      (let ((u (intern (format nil "U~d" k))))
        (push (list 'member u (intern (format nil "G~d" k))) facts)
        (push (list 'grants (intern (format nil "G~d" k)) (* 10 k)) facts)
        (push (list 'clearance u (mod k 4)) facts)
        (when (= k 1) (push (list 'suspended u) facts))))
    (logic:make-program :rules *rules* :facts facts :budget :unlimited)))

(defun demo-cost ()
  (out "The same rules on a ring of N hosts (a chord every 5), one user per 10 hosts.~%~
          The checker is naive on purpose; the table shows what it costs.~%~%")
  (out "      N   facts   build s   check-model s   result~%")
  (dolist (n '(20 40 80 160))
    (let* ((start (get-internal-real-time))
           (p (ring-program n))
           (build (seconds-since start))
           (start2 (get-internal-real-time))
           (v (verdict (lambda () (check:check-model p))))
           (secs (seconds-since start2)))
      (out "  ~5d  ~6d  ~8,3f  ~14,3f   ~a~%" n (length (logic:program-facts p)) build secs
           (if (eq v :accepted) "accepted" (kinds v)))
      (check v :accepted (format nil "ring ~d" n)))))

;;; Entry point -----------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*package* (find-package '#:harness-demos-logic-check-model))
        (*print-pretty* nil)
        (*print-case* :downcase)
        (*p* nil))
    (let ((logic:*logic-backend* (datalog:make-datalog-backend)))
      (format t "~&logic-protocol ~a (check-model in logic-protocol/conformance) on logic-backend-datalog ~a~%(~a ~a); backend features ~s~%"
              (asdf:component-version (asdf:find-system "logic-protocol"))
              (asdf:component-version (asdf:find-system "logic-backend-datalog"))
              (lisp-implementation-type) (lisp-implementation-version)
              (logic:backend-features logic:*logic-backend*))
      (section "1. An access policy over a network, and CHECK-MODEL on its model" (demo-model))
      (section "2. EXPLAIN: proofs and why-nots, validated by CHECK-PROOF and CHECK-WHY-NOT"
        (demo-explain))
      (section "3. Planted wrong models, proofs and reasons: MODEL-CHECK-FAILURE" (demo-planted))
      (section "4. CHECKED around writes: delta = new - old, then CHECK-MODEL" (demo-checked))
      (section "5. CHECK-WEAK: weak-constraint instances and costs recomputed" (demo-weak))
      (section "6. What the checker costs" (demo-cost))
      (banner "Summary")
      (format t "~d results checked against expected values: ~d mismatched.~%~
                 ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
              *checks* *mismatches* (reverse *failed-sections*))
      (finish-output)
      (and (zerop *mismatches*) (null *failed-sections*)))))
