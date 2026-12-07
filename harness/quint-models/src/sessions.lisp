;;;; Section 3: sat-protocol 0.6.0's session model (sat-protocol/spec) and its
;;;; frozen ITF traces, replayed through the public SESSION-DRIVER of
;;;; sat-protocol/conformance on several backends.

(in-package #:harness-demos-quint-models)

(defun session-backends ()
  (list (cons "sat-backend-cdcl 0.4.0 (native sessions)" (make-instance 'cdcl:cdcl-backend))
        (cons "sat-backend-dpll 0.2.0 (protocol default)" (make-instance 'dpll:dpll-backend))
        (cons "reference-backend (stateless)" (make-instance 'conf:reference-backend))
        (cons "reference-session-backend (stateful)" (make-instance 'conf:reference-session-backend))))

(defun trace-answers (trace)
  "How many states after a solve answer SAT and UNSAT."
  (let ((sat 0) (unsat 0))
    (dolist (s (itf:trace-states trace))
      (when (equal "solve" (itf:state-action-taken s))
        (case (itf:state-value s "answer")
          (:sat (incf sat))
          (:unsat (incf unsat)))))
    (values sat unsat)))

(defun replay-one-session-trace (backend trace)
  "Replay TRACE on BACKEND; :OK, or the first divergence as a string."
  (handler-case (if (= 1 (conf:replay-session-traces :backend backend :traces (list trace))) :ok :aborted)
    (spec:spec-conformance-divergence (c)
      (format nil "state ~d ~a ~a" (spec:divergence-step-index c) (spec:divergence-action c)
              (spec:divergence-variable c)))))

(defun first-state-index (trace predicate)
  (position-if predicate (itf:trace-states trace)))

(defun section-sessions ()
  (section "3. sat-protocol 0.6.0 session model: frozen traces on every backend"
    (out "sat-protocol/spec models SAT-SESSION: a clause stack with push levels over
variables 1..3, assumptions, the last answer, model and core, and every answer
brute-forced. 12 `quint run --mbt` traces of it ship in sat-protocol's package
(tests/conformance/traces/); sat-protocol/conformance:replay-session-traces replays
them on a real session of any backend (push / pop as selector variables, models and
cores compared by evaluation).~%")
    (let ((files (conf:session-trace-files))
          (traces (conf:read-session-traces)))
      (out "~%3a. The traces, replayed one by one on sat-backend-cdcl~%")
      (out "  ~10a ~6a ~3a ~5a  ~8a ~a~%" "trace" "states" "SAT" "UNSAT" "replay" "actions")
      (let ((backend (make-instance 'cdcl:cdcl-backend)))
        (loop for file in files
              for trace in traces
              do (multiple-value-bind (sat unsat) (trace-answers trace)
                   (let ((r (replay-one-session-trace backend trace)))
                     (out "  ~10a ~6d ~3d ~5d  ~8a ~a~%" (trace-name file) (length (itf:trace-states trace))
                          sat unsat r
                          (show-tally (tally (rest (itf:trace-states trace)) :key #'itf:state-action-taken)))
                     (check r :ok (format nil "~a on cdcl" (trace-name file)))))))
      (out "~%3b. All 12 traces on each backend, and on the DEFSPEC's own CLOS class~%")
      (loop for (label . backend) in (session-backends)
            do (multiple-value-bind (secs n)
                   (timed (handler-case (conf:replay-session-traces :backend backend :traces traces)
                            (spec:spec-conformance-divergence (c) (out "  divergence: ~a~%" (short-condition c)) -1)))
                 (out "  ~42a ~2d/12 replay to the end  (~,3f s)~%" label n secs)
                 (check n 12 (format nil "session traces on ~a" label))))
      (let ((driver (mbt:make-clos-driver 'sat-protocol/spec:sat-session-spec)))
        (multiple-value-bind (secs n)
            (timed (count :ok (mapcar (lambda (tr) (nth-value 1 (mbt:replay-trace driver tr))) traces)))
          (out "  ~42a ~2d/12 replay to the end  (~,3f s)~%" "sat-session-spec CLOS class (the model)" n secs)
          (check n 12 "session traces on the CLOS class")))
      ;; 3c. damaged: an answer flipped
      (let* ((trace (find-if (lambda (tr) (plusp (trace-answers tr))) traces))
             (name (trace-name (nth (position trace traces) files)))
             (index (first-state-index trace (lambda (s) (eq :sat (itf:state-value s "answer")))))
             (bad (copy-trace-with trace (lambda (i values)
                                           (when (= i index) (setf (gethash "answer" values) :unsat))))))
        (out "~%3c. ~a with its first SAT answer (state ~d, after ~a) changed to UNSAT~%"
             name index (itf:state-action-taken (nth index (itf:trace-states trace))))
        (loop for (label . backend) in (subseq (session-backends) 0 2)
              for abort in '(nil t)
              do (let ((divergences '()))
                   (out "  on ~a, the handler invokes ~:[CONTINUE each time~;ABORT-TRACE~]:~%" label abort)
                   (let ((n (handler-bind ((spec:spec-conformance-divergence
                                             (lambda (c)
                                               (push (spec:divergence-step-index c) divergences)
                                               (when (<= (length divergences) 3)
                                                 (out "    state ~2d after ~10a ~8a expected ~s, got ~s~%"
                                                      (spec:divergence-step-index c) (spec:divergence-action c)
                                                      (spec:divergence-variable c)
                                                      (spec:divergence-expected c) (spec:divergence-actual c)))
                                               (if abort (spec:abort-trace c) (continue c)))))
                              (conf:replay-session-traces :backend backend :traces (list bad)))))
                     (out "    ~d divergence~:p, traces replayed to the end: ~d~%" (length divergences) n)
                     (check (first (last divergences)) index (format nil "flipped answer: first divergence on ~a" label))
                     (check n (if abort 0 1) (format nil "flipped answer: replay count on ~a" label))))))
      ;; 3d. damaged: a different clause added
      (let* ((trace (first traces))
             (index (first-state-index trace (lambda (s) (equal "addClause" (itf:state-action-taken s)))))
             (picked (cdr (assoc :clause (itf:state-nondet-picks (nth index (itf:trace-states trace))))))
             (other (spec:make-set -1 -2 -3))
             (bad (copy-trace-with trace (lambda (i values)
                                           (when (= i index)
                                             (setf (gethash "nondetPicks" values) (spec:rec :clause other)))))))
        (out "~%3d. ~a with its first addClause (state ~d) adding (-1 -2 -3) instead of ~a~%"
             (trace-name (first files)) index (clause-string (sort (copy-list (spec:set-elements picked)) #'<)))
        (let ((r (replay-one-session-trace (make-instance 'cdcl:cdcl-backend) bad)))
          (out "    on sat-backend-cdcl: ~a~%" r)
          (check (stringp r) t "changed clause diverges"))))))

(defparameter *session-driver-issue* 18
  "The sat-protocol issue about the session driver's stack read-back.")

(defun empty-clause-at-level-p (state)
  "STATE adds an empty clause while a push level is open."
  (and (equal "addClause" (itf:state-action-taken state))
       (let ((clause (cdr (assoc :clause (itf:state-nondet-picks state)))))
         (and clause (zerop (spec:set-size clause))))
       (plusp (itf:state-value state "depth"))))
