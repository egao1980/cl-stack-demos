;;;; Sections 1 and 2: sat-backend-cdcl 0.4.0's :TRACE-HOOK and the CDCL model
;;;; (sat-backend-cdcl/spec). The model checks of section 2 reach the event ->
;;;; model mapping through sat-backend-cdcl/model (public since 0.5.0).

(in-package #:harness-demos-quint-models)

;;; Traced solves ------------------------------------------------------------

(defun traced-solve (clauses nvars &rest initargs)
  "Solve CLAUSES on a fresh CDCL-BACKEND with INITARGS and a trace hook.
Returns (values events answer-values statistics), EVENTS as (event . args)."
  (let* ((events '())
         (backend (apply #'make-instance 'cdcl:cdcl-backend
                         :trace-hook (lambda (event &rest args) (push (cons event args) events))
                         initargs))
         (answer (multiple-value-list
                  (sat:backend-solve backend (conf:clauses->cnf clauses nvars)))))
    (values (nreverse events) answer (cdcl:cdcl-backend-statistics backend))))

(defun plain-solve (clauses nvars &rest initargs)
  "The same solve without a hook: (values answer-values statistics)."
  (let ((backend (apply #'make-instance 'cdcl:cdcl-backend initargs)))
    (values (multiple-value-list (sat:backend-solve backend (conf:clauses->cnf clauses nvars)))
            (cdcl:cdcl-backend-statistics backend))))

(defun clause-string (clause)
  (format nil "(~{~d~^ ~})" clause))

(defun event-line (event)
  "One compact line for a trace event."
  (destructuring-bind (kind . args) event
    (ecase kind
      (:decide (format nil "decide    ~3d  @~d" (first args) (second args)))
      (:assume (format nil "assume    ~3d  @~d" (first args) (second args)))
      (:propagate (format nil "propagate ~3d  @~d  reason ~a"
                          (first args) (third args) (clause-string (second args))))
      (:conflict (format nil "conflict  ~a  @~d" (clause-string (first args)) (second args)))
      (:learn (format nil "learn     ~a  lbd ~d" (clause-string (first args)) (second args)))
      (:backjump (format nil "backjump  -> @~d" (first args)))
      (:restart "restart")
      (:forget (format nil "forget    ~a" (clause-string (first args))))
      (:answer (format nil "answer    ~a" (first args))))))

(defun print-events (events &key (indent 4))
  "Events, one per line, indented by decision level."
  (let ((level 0))
    (dolist (e events)
      (case (first e)
        ((:decide :assume) (setf level (third e)))
        (:backjump (setf level (second e)))
        (:restart (setf level 0)))
      (out "~vt~vt~a~%" indent (* 2 (if (member (first e) '(:decide :assume)) (1- level) level))
           (event-line e)))))

(defparameter *event-kinds*
  '(:decide :assume :propagate :conflict :learn :backjump :restart :forget :answer))

(defun event-counts (events)
  (loop for k in *event-kinds* collect (cons k (count k events :key #'first))))

(defun count-of (kind events) (count kind events :key #'first))

(defun model-satisfies-clauses-p (literals clauses)
  (every (lambda (c) (some (lambda (l) (member l literals)) c)) clauses))

(defun compare-counts-with-statistics (label events stats)
  "Print the event counts next to the statistics, and check the ones that
count the same thing."
  (out "    events:     ~a~%" (show-tally (remove 0 (event-counts events) :key #'cdr)))
  (out "    statistics: ~{~(~a~) ~d~^, ~}~%" stats)
  (loop for (kind key) in '((:decide :decisions) (:conflict :conflicts) (:learn :learnt-clauses)
                            (:restart :restarts) (:forget :deleted-clauses))
        do (check (count-of kind events) (getf stats key)
                  (format nil "~a: ~(~a~) events = ~(~a~)" label kind key))))

(defun same-with-and-without-hook (label clauses nvars &rest initargs)
  "Solve with and without the hook; check answer and statistics agree."
  (multiple-value-bind (events answer stats) (apply #'traced-solve clauses nvars initargs)
    (multiple-value-bind (answer0 stats0) (apply #'plain-solve clauses nvars initargs)
      (out "  ~24a ~5d events; with hook ~a, ~d conflicts; without ~a, ~d conflicts: ~:[DIFFERENT~;same~]~%"
           label (length events)
           (if (second answer) "SAT" "UNSAT") (getf stats :conflicts)
           (if (second answer0) "SAT" "UNSAT") (getf stats0 :conflicts)
           (and (equal answer answer0) (equal stats stats0)))
      (check answer answer0 (format nil "~a: answer with = without hook" label))
      (check stats stats0 (format nil "~a: statistics with = without hook" label)))))

(defun section-trace-hook ()
  (section "1. sat-backend-cdcl 0.4.0 :TRACE-HOOK: the search as an event stream"
    (out "A CDCL-BACKEND made with :TRACE-HOOK calls (funcall hook event . args) for each
search event. Events below are indented by decision level.~%")
    ;; 1a. PHP(3,2), UNSAT
    (multiple-value-bind (clauses nvars) (conf:pigeonhole 3 2)
      (out "~%1a. PHP(3,2): 3 pigeons, 2 holes (variable (i-1)*2+j = pigeon i in hole j), ~d clauses~%"
           (length clauses))
      (out "    clauses: ~{~a~^ ~}~%" (mapcar #'clause-string clauses))
      (multiple-value-bind (events answer stats) (traced-solve clauses nvars)
        (print-events events)
        (out "    answer: ~:[UNSAT~;SAT~]~%" (second answer))
        (check (second answer) nil "PHP(3,2) is UNSAT")
        (check (first (last events)) '(:answer :unsat) "PHP(3,2): last event")
        (compare-counts-with-statistics "PHP(3,2)" events stats)))
    ;; 1b. a satisfiable random 3-SAT instance
    (let* ((nvars 6)
           (clauses (conf:random-3sat (conf:make-rng 11) nvars 22)))
      (out "~%1b. Random 3-SAT, 6 variables, 22 clauses (seed 11; the formula of the frozen run
    cdcl-default-sat in section 2d)~%")
      (multiple-value-bind (events answer stats) (traced-solve clauses nvars)
        (print-events events)
        (out "    answer: ~:[UNSAT~;SAT~], model ~{~d~^ ~}~%" (second answer) (first answer))
        (check (second answer) t "seed 11 is SAT")
        (check (model-satisfies-clauses-p (first answer) clauses) t "seed 11: the model satisfies every clause")
        (out "    (the solver answers as soon as every clause has a true literal, so the model
    may leave variables unassigned)~%")
        (compare-counts-with-statistics "seed 11" events stats)))
    ;; 1c. restarts and reductions: counts only
    (multiple-value-bind (clauses nvars) (conf:pigeonhole 5 4)
      (out "~%1c. PHP(5,4) with :luby-unit 1 :reduce-base 1 :reduce-increment 0 (a restart and a
    reduction schedule that fire often), counts only~%")
      (multiple-value-bind (events answer stats)
          (traced-solve clauses nvars :luby-unit 1 :reduce-base 1 :reduce-increment 0)
        (out "    answer: ~:[UNSAT~;SAT~], ~d events~%" (second answer) (length events))
        (check (second answer) nil "PHP(5,4) is UNSAT")
        (check (and (plusp (count-of :restart events)) (plusp (count-of :forget events))) t
               "PHP(5,4): restarts and forgets occur")
        (compare-counts-with-statistics "PHP(5,4)" events stats)))
    ;; 1d. tracing changes nothing
    (out "~%1d. The hook changes nothing: answer, model and every statistic with and without it~%")
    (same-with-and-without-hook "PHP(3,2)" (conf:pigeonhole 3 2) 6)
    (same-with-and-without-hook "PHP(6,5)" (conf:pigeonhole 6 5) 30)
    (same-with-and-without-hook "random 3-SAT n=60 m=256" (conf:random-3sat (conf:make-rng 4260) 60 256) 60)
    (same-with-and-without-hook "random 3-SAT n=60 m=210" (conf:random-3sat (conf:make-rng 4261) 60 210) 60)
    (multiple-value-bind (clauses nvars) (conf:pigeonhole 6 5)
      (same-with-and-without-hook "PHP(6,5) :glucose" clauses nvars :restart-policy :glucose))
    ;; 1e. a bad hook: CHECK-TYPE's STORE-VALUE
    (out "~%1e. :trace-hook must be a function or NIL. CHECK-TYPE signals a TYPE-ERROR with a
    STORE-VALUE restart; a handler supplies a function instead.~%")
    (let* ((events '())
           (backend (handler-bind
                        ((type-error
                           (lambda (c)
                             (out "    signalled ~s: ~a~%" (type-of c) (squeeze (princ-to-string c)))
                             (out "    invoking STORE-VALUE with a collecting lambda~%")
                             (store-value (lambda (event &rest args) (push (cons event args) events)) c))))
                      (make-instance 'cdcl:cdcl-backend :trace-hook 'print))))
      (sat:backend-solve backend (conf:clauses->cnf '((1 2) (-1 2) (1 -2) (-1 -2)) 2))
      (out "    the backend runs with the stored hook: ~d events on ((1 2) (-1 2) (1 -2) (-1 -2)), last ~s~%"
           (length events) (first events))
      (check (first events) '(:answer :unsat) "stored hook sees the answer"))))

;;; The CDCL model --------------------------------------------------------------

(defun replay-events-on-model (clauses nvars events)
  "sat-backend-cdcl/model's REPLAY-ON-MODEL: (values model states)."
  (cdcl-model:replay-on-model clauses nvars events))

(defun model-status (model)
  (spec:spec-state-get model 'cdcl-spec::status))

(defun short-condition (c &optional (limit 160))
  (let ((text (squeeze (princ-to-string c))))
    (if (> (length text) limit) (concatenate 'string (subseq text 0 limit) " ...") text)))

(defun frozen-consts (trace nvars)
  "The CLOS-DRIVER constants of a frozen CDCL run."
  (cdcl-model:trace-consts trace nvars))

(defparameter *configurations*
  '(("default")
    ("glucose" :restart-policy :glucose)
    ("no-restarts" :restart-policy nil)
    ("luby-1" :luby-unit 1)
    ("basic-min" :clause-minimization :basic)
    ("no-min" :clause-minimization nil)
    ("no-phase-saving" :phase-saving nil :default-phase t)
    ("small-reduce" :reduce-base 10 :reduce-increment 2)
    ("stress" :restart-policy :glucose :restart-window 4 :clause-minimization :basic
     :phase-saving nil :default-phase t :reduce-base 8 :reduce-increment 2))
  "The nine named configurations of sat-backend-cdcl's tests.")

(defun copy-trace-with (trace fn)
  "A copy of TRACE; FN is called with (index values-hash) for each state and
may change the copied hash table."
  (make-instance
   'itf:itf-trace
   :meta (itf:trace-meta trace)
   :vars (itf:trace-vars trace)
   :params (itf:trace-params trace)
   :loop (itf:trace-loop trace)
   :states (loop for s in (itf:trace-states trace)
                 for i from 0
                 collect (let ((values (make-hash-table :test #'equal)))
                           (maphash (lambda (k v) (setf (gethash k values) v)) (itf:state-values s))
                           (funcall fn i values)
                           (make-instance 'itf:itf-state :index (itf:state-index s)
                                                         :meta (itf:state-meta s)
                                                         :values values)))))

(defun section-cdcl-model ()
  (section "2. The CDCL model (sat-backend-cdcl/spec): traced runs checked step by step"
    (out "sat-backend-cdcl/spec is a DEFSPEC of the search: a CLOS class plus a Quint module.
A traced run is replayed on the class: each event must be an enabled action and
every invariant must hold after it. Between a conflict and its learnt clause the
model runs its own 1UIP resolution (ANALYSE) and the solver's clause must be that
clause or a subset that still follows. (Mapping: sat-backend-cdcl/model,
REPLAY-ON-MODEL.)~%")
    ;; 2a. the runs of section 1
    (out "~%2a. The runs of section 1 on the model~%")
    (flet ((on-model (label clauses nvars &rest initargs)
             (multiple-value-bind (events answer) (apply #'traced-solve clauses nvars initargs)
               (multiple-value-bind (secs model states)
                   (timed (replay-events-on-model clauses nvars events))
                 (let ((analyses (count "analyse" states :key #'first :test #'equal)))
                   (out "  ~18a ~5d events -> ~5d model steps (~4d ANALYSE), invariants held, ~
model status ~a, solver ~:[UNSAT~;SAT~] (~,2f s)~%"
                        label (length events) (1- (length states)) analyses
                        (model-status model) (second answer) secs)
                   (check (model-status model) (if (second answer) :sat :unsat)
                          (format nil "~a: model status = answer" label)))))))
      (multiple-value-bind (c n) (conf:pigeonhole 3 2) (on-model "PHP(3,2)" c n))
      (on-model "seed 11" (conf:random-3sat (conf:make-rng 11) 6 22) 6)
      (multiple-value-bind (c n) (conf:pigeonhole 4 3)
        (on-model "PHP(4,3) luby-1" c n :luby-unit 1 :reduce-base 1 :reduce-increment 0)))
    ;; 2b. every configuration
    (out "~%2b. 15 random 3-SAT instances (4-7 variables, ratio 4.3) and PHP(4,3) in each of
    the nine named configurations, every run checked on the model~%")
    (out "  ~16a ~8a ~5a ~6a ~a~%" "configuration" "runs ok" "SAT" "UNSAT" "seconds")
    (loop for (label . parameters) in *configurations*
          do (let ((rng (conf:make-rng 615)) (ok 0) (sat 0) (unsat 0) (start (get-internal-real-time)))
               (flet ((run (clauses nvars)
                        (multiple-value-bind (events answer) (apply #'traced-solve clauses nvars parameters)
                          (let ((model (replay-events-on-model clauses nvars events)))
                            (when (eq (model-status model) (if (second answer) :sat :unsat))
                              (incf ok))
                            (if (second answer) (incf sat) (incf unsat))))))
                 (loop repeat 15
                       for nvars = (+ 4 (conf:rng-int rng 4))
                       do (run (conf:random-3sat rng nvars (round (* 4.3 nvars))) nvars))
                 (multiple-value-bind (c n) (conf:pigeonhole 4 3) (run c n)))
               (out "  ~16a ~2d/16    ~5d ~6d ~,2f~%" label ok sat unsat (seconds-since start))
               (check ok 16 (format nil "~a: runs accepted by the model" label))))
    ;; 2c. a corrupted event stream
    (out "~%2c. Corrupted event streams are refused~%")
    (let ((clauses '((1 2) (-1 3) (-2 -3))))
      (let ((events (traced-solve clauses 3)))
        (out "  ((1 2) (-1 3) (-2 -3)): ~d events; then a decision of 1 at level 9 is appended~%"
             (length events))
        (handler-case (progn (replay-events-on-model clauses 3 (append events (list '(:decide 1 9))))
                             (out "    accepted (unexpected)~%")
                             (check :accepted :refused "bogus decision"))
          (spec:spec-action-disabled (c)
            (out "    refused: ~s~%      ~a~%" (type-of c) (short-condition c))
            (check t t "bogus decision refused")))))
    (let ((clauses '((1 2 3) (1 2 -3) (1 -2) (-1 3) (-1 -3))))
      (let* ((events (traced-solve clauses 3))
             (learnt (find :learn events :key #'first))
             (bad (mapcar (lambda (e) (if (eq (first e) :learn) (list :learn '(1 2 3) 3) e)) events)))
        (out "  ((1 2 3) (1 2 -3) (1 -2) (-1 3) (-1 -3)): the solver learns ~a; the stream is
    changed to learn (1 2 3), an input clause but not the 1UIP clause~%"
             (clause-string (second learnt)))
        (handler-case (progn (replay-events-on-model clauses 3 bad)
                             (out "    accepted (unexpected)~%")
                             (check :accepted :refused "wrong learnt clause"))
          (spec:spec-error (c)
            (out "    refused: ~s~%      ~a~%" (type-of c) (short-condition c))
            (check t t "wrong learnt clause refused")))))
    ;; 2d. the frozen runs
    (out "~%2d. The six frozen runs (tests/fixtures/traces/*.itf.json, ITF of model states).
    Each replays on the model's CLOS class with spec-protocol.mbt:make-clos-driver,
    then the solver re-runs the formula with the run's decisions forced through
    :order / :phase and must take the same steps.~%")
    (out "  ~22a ~6a ~9a ~9a  ~a~%" "run" "states" "model" "solver" "actions")
    (loop for (name seed nvars nclauses parameters) in cdcl-model:*frozen-runs*
          for clauses = (conf:random-3sat (conf:make-rng seed) nvars nclauses)
          for file = (cdcl-model:frozen-run-file name)
          for trace = (itf:read-itf file)
          do (let* ((status (nth-value 1 (mbt:replay-trace
                                          (mbt:make-clos-driver 'cdcl-spec:cdcl-spec
                                                                :consts (frozen-consts trace nvars))
                                          trace)))
                    (same (cdcl-model:steps-equal (cdcl-model:trace-steps trace)
                                                     (cdcl-model:rerun-frozen trace clauses nvars parameters))))
               (out "  ~22a ~6d ~9a ~9a  ~a~%" (format nil "cdcl-~a" name)
                    (length (itf:trace-states trace)) status (if same "same" "DIFFERENT")
                    (show-tally (tally (rest (itf:trace-states trace)) :key #'itf:state-action-taken)))
               (check status :ok (format nil "frozen ~a on the model" name))
               (check same t (format nil "frozen ~a re-run on the solver" name))))
    ;; 2e. a damaged frozen run
    (let* ((name "default-unsat")
           (nvars 5)
           (trace (itf:read-itf (cdcl-model:frozen-run-file name)))
           (index (position "decide" (itf:trace-states trace)
                            :key #'itf:state-action-taken :test #'equal))
           (literal (cdr (assoc :l (itf:state-nondet-picks (nth index (itf:trace-states trace))))))
           (bad (copy-trace-with trace (lambda (i values)
                                         (when (= i index)
                                           (setf (gethash "nondetPicks" values)
                                                 (spec:rec :l (cons :some (- literal))))))))
           (divergences 0))
      (out "~%2e. cdcl-default-unsat with its first decision (state ~d, decide ~d) flipped to ~d~%"
           index literal (- literal))
      (let ((status
              (nth-value 1
                (handler-bind ((spec:spec-conformance-divergence
                                 (lambda (c)
                                   (incf divergences)
                                   (out "    divergence at state ~d after ~a: variable ~a~%"
                                        (spec:divergence-step-index c) (spec:divergence-action c)
                                        (spec:divergence-variable c))
                                   (if (< divergences 3)
                                       (progn (out "      CONTINUE (ignore this variable, keep replaying)~%")
                                              (continue c))
                                       (progn (out "      ABORT-TRACE~%")
                                              (spec:abort-trace c))))))
                  (mbt:replay-trace (mbt:make-clos-driver 'cdcl-spec:cdcl-spec
                                                          :consts (frozen-consts trace nvars))
                                    bad)))))
        (out "    replay status ~s after ~d divergences~%" status divergences)
        (check status :aborted "damaged frozen run aborted")
        (check (>= divergences 1) t "damaged frozen run diverges")))))
