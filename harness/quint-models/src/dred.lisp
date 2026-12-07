;;;; Section 4: logic-backend-datalog, incremental maintenance (DRed).
;;;; 4a uses only logic-protocol's front end. 4b and 4c replay the DRed
;;;; model's frozen traces through logic-backend-datalog/replay (public since
;;;; 0.5.0).

(in-package #:harness-demos-quint-models)

(defun dred-replay-status (trace &key (strategy :auto) regime)
  "DRED-REPLAY:REPLAY-DRED-TRACE: :OK, or the first divergence as
(STEP ACTION VARIABLE)."
  (handler-case (dred-replay:replay-dred-trace trace :strategy strategy :regime regime)
    (spec:spec-conformance-divergence (c)
      (list (spec:divergence-step-index c) (spec:divergence-action c) (spec:divergence-variable c)))))

(defun dred-trace-steps (traces)
  (loop for tr in traces sum (1- (length (itf:trace-states tr)))))

(defparameter *dred-rules*
  '((rule (path ?x ?y) :- (edge ?x ?y))
    (rule (path ?x ?z) :- (edge ?x ?y) (path ?y ?z))
    (rule (node ?x) :- (edge ?x ?y))
    (rule (node ?y) :- (edge ?x ?y))
    (rule (unreachable ?x) :- (node ?x) (not (path a ?x)))
    (rule (served ?x) :- (node ?x) (not (unreachable ?x))))
  "Transitive closure, then two negation strata: nodes A cannot reach, and
nodes that are not unreachable (negation over a negation).")

(defparameter *dred-facts*
  '((edge a b) (edge b c) (edge a c) (edge c d) (edge e f))
  "path(a,c) has two derivations: edge(a,c), and edge(a,b) + path(b,c).")

(defun fact< (a b) (string< (prin1-to-string a) (prin1-to-string b)))

(defun sorted-facts (facts) (sort (copy-list facts) #'fact<))

(defun fact-difference (a b) (sorted-facts (set-difference a b :test #'equal)))

(defun facts-line (facts)
  (if facts (format nil "~{~(~a~)~^ ~}" (mapcar #'fact-text (sorted-facts facts))) "-"))

(defun fact-text (fact)
  (format nil "~a(~{~a~^,~})" (first fact) (rest fact)))

(defun show-relation (program relation)
  (out "    ~(~a~):~vt~a~%" relation 18 (facts-line (logic:program-facts program :relation relation))))

(defun show-dred-model (program)
  (dolist (r '(path unreachable served)) (show-relation program r)))

(defun from-scratch (program)
  "A fresh program with PROGRAM's rules and base facts: its model."
  (logic:program-facts
   (logic:make-program :rules (logic:program-rules program)
                       :facts (logic:program-base-facts program)
                       :budget :unlimited)))

(defparameter *dred-script*
  '(("retract edge(a,c): path(a,c) keeps its other derivation"
     :retract ((edge a c)))
    ("retract edge(b,c): c and d are cut off; negation adds unreachable(c), unreachable(d)"
     :retract ((edge b c)))
    ("assert edge(a,c), edge(d,a): a cycle a -> c -> d -> a"
     :assert ((edge a c) (edge d a)))
    ("retract edge(c,d): the cycle must not keep path(a,d) alive"
     :retract ((edge c d)))
    ("assert and retract edge(f,a) in one call: assert wins"
     :assert ((edge f a)) :retract ((edge f a)))
    ("add-rules: path is symmetric"
     :add-rules ((rule (path ?x ?y) :- (path ?y ?x))))))

(defun run-dred-script (&key (print t))
  "Run *DRED-SCRIPT* on a fresh program. Returns the list of (added removed)."
  (let ((p (logic:make-program :rules *dred-rules* :facts *dred-facts* :budget :unlimited))
        (deltas '()))
    (when print
      (out "  initial model (~d facts)~%" (length (logic:program-facts p)))
      (show-dred-model p))
    (loop for (label . step) in *dred-script*
          for i from 1
          do (let* ((before (logic:program-facts p))
                    (delta (if (getf step :add-rules)
                               (logic:add-rules p (getf step :add-rules) :budget :unlimited)
                               (logic:update p :assert (getf step :assert) :retract (getf step :retract)
                                               :budget :unlimited)))
                    (after (logic:program-facts p))
                    (added (sorted-facts (logic:delta-added delta)))
                    (removed (sorted-facts (logic:delta-removed delta)))
                    (scratch (from-scratch p)))
               (push (list added removed) deltas)
               (when print
                 (out "~%  step ~d. ~a~%" i label)
                 (out "    delta added:   ~a~%" (facts-line added))
                 (out "    delta removed: ~a~%" (facts-line removed))
                 (show-dred-model p)
                 (out "    model = from-scratch recompute: ~:[NO~;yes~] (~d facts)~%"
                      (null (set-exclusive-or after scratch :test #'equal)) (length after)))
               (check (set-exclusive-or after scratch :test #'equal) nil
                      (format nil "DRed step ~d: model = from scratch" i))
               (check added (fact-difference after before) (format nil "DRed step ~d: added = new - old" i))
               (check removed (fact-difference before after) (format nil "DRed step ~d: removed = old - new" i))))
    (nreverse deltas)))

(defun section-dred ()
  (section "4. logic-backend-datalog 0.5.0: DRed incremental maintenance"
    (out "Rules:~%~{    ~(~s~)~%~}Base facts: ~a~%" *dred-rules* (facts-line *dred-facts*))
    (out "~%4a. An update session. After each step the model is compared with a fresh
program built from the same rules and base facts, and the delta with new - old.~%~%")
    (let ((auto (run-dred-script)))
      (check (some (lambda (d) (member '(path a c) (second d) :test #'equal)) (list (first auto))) nil
             "step 1 keeps path(a,c)")
      (let ((reference (let ((datalog::*strategy* :reference)) (run-dred-script :print nil))))
        (out "~%  the same script under the :reference evaluator (0.1.0, the oracle): deltas ~:[DIFFER~;identical~]~%"
             (equal auto reference))
        (check reference auto "DRed script: :reference deltas = :auto deltas")))
    ;; 4b. frozen traces
    (out "~%4b. The DRed model (logic-backend-datalog/spec, constants 1..3, closure with a
    cycle and a chord, mutual recursion, a fact with two derivations, negation over
    lower strata, ADD-RULES and :NEXT rules). Its 12 frozen `quint run --mbt` traces
    replay on programs of this backend; base, groups, model and delta must match at
    every step.~%")
    (let* ((files (dred-replay:dred-trace-files))
           (traces (dred-replay:read-dred-traces)))
      (out "  ~8a ~6a ~10a ~6a ~a~%" "trace" "states" "re-derive" "replay" "actions")
      (loop for file in files
            for trace in traces
            do (let ((r (dred-replay-status trace))
                     (rederived (count-if (lambda (s) (itf:state-value s "rederivedSome"))
                                          (itf:trace-states trace))))
                 (out "  ~8a ~6d ~10d ~6a ~a~%" (trace-name file) (length (itf:trace-states trace))
                      rederived r
                      (show-tally (tally (rest (itf:trace-states trace)) :key #'itf:state-action-taken)))
                 (check r :ok (format nil "~a replays" (trace-name file)))))
      (out "~%  every evaluator and set-at-a-time regime:~%")
      (loop for (label regime) in '((":reference (0.1.0 evaluator)" :reference)
                                    (":auto, shipped thresholds" :default)
                                    (":auto, every phase set-at-a-time" :always)
                                    (":auto, every phase per fact" :never))
            do (multiple-value-bind (secs results)
                   (timed (mapcar (lambda (tr)
                                    (if (eq regime :reference)
                                        (dred-replay-status tr :strategy :reference)
                                        (dred-replay-status tr :regime regime)))
                                  traces))
                 (let ((n (count :ok results)))
                   (out "    ~34a ~2d/12 clean, ~d steps (~,2f s)~%" label n
                        (dred-trace-steps traces) secs)
                   (check n 12 (format nil "DRed traces under ~a" label))))))
    ;; 4c. the broken model
    (out "~%4c. broken-no-rederive.itf.json: a trace of the model with the re-derive phase
    removed. The backend keeps a fact the broken model drops, so the replay must
    diverge there.~%")
    (let ((trace (dred-replay:read-broken-trace))
          (divergences 0))
      (handler-bind ((spec:spec-conformance-divergence
                       (lambda (c)
                         (incf divergences)
                         (let ((expected (spec:divergence-expected c))
                               (actual (spec:divergence-actual c)))
                           (out "    state ~d after ~a, variable ~a~%" (spec:divergence-step-index c)
                                (spec:divergence-action c) (spec:divergence-variable c))
                           (when (and (typep expected 'spec:spec-set) (typep actual 'spec:spec-set))
                             (let ((e (spec:set-elements expected)) (a (spec:set-elements actual)))
                               (out "      broken model only: ~a~%      backend only:      ~a~%"
                                    (tuples-line (set-difference e a :test #'spec:spec-equal))
                                    (tuples-line (set-difference a e :test #'spec:spec-equal)))))
                           (when (= 1 divergences)
                             (let ((picks (itf:state-nondet-picks
                                           (nth (spec:divergence-step-index c) (itf:trace-states trace)))))
                               (out "      (the update asserts ~a, retracts ~a)~%"
                                    (tuples-line (spec:set-elements (cdr (assoc :assert-set picks))))
                                    (tuples-line (spec:set-elements (cdr (assoc :retract-set picks))))))
                             (check (spec:divergence-step-index c) 5 "broken trace: diverges at state 5"))
                           (out "      ~:[CONTINUE~;ABORT-TRACE~]~%" (>= divergences 3))
                           (if (>= divergences 3) (spec:abort-trace c) (continue c))))))
        (let ((status (nth-value 1 (mbt:replay-trace (make-instance 'dred-replay:dred-driver) trace))))
          (out "    replay status ~s, ~d divergence~:p~%" status divergences)
          (check (plusp divergences) t "broken trace diverges"))))))

(defun tuples-line (tuples)
  "Model facts (\"rel\" a1 a2), a2 = 0 for a unary one, as rel(a1,a2) sorted."
  (if tuples
      (format nil "~{~a~^ ~}"
              (sort (mapcar (lambda (tp)
                              (destructuring-bind (rel a1 a2) tp
                                (if (eql a2 0) (format nil "~a(~a)" rel a1) (format nil "~a(~a,~a)" rel a1 a2))))
                            tuples)
                    #'string<))
      "-"))
