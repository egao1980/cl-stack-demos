;;;; Section 5: fresh `quint run --mbt` traces (spec-backend-quint) replayed on
;;;; the implementations, when quint is on PATH; and RUN-DEMOS.

(in-package #:harness-demos-quint-models)

(defun simulate-model (spec &rest keys)
  "(values result seconds)."
  (multiple-value-bind (secs result) (timed (apply #'spec:simulate spec :invariants :all keys))
    (values result secs)))

(defun report-simulation (label result secs)
  (out "  ~a: quint run --mbt (~,1f s): status ~s, seed ~a, ~d trace~:p, ~d states~%"
       label secs (spec:result-status result) (spec:result-seed result)
       (length (spec:result-traces result))
       (reduce #'+ (spec:result-traces result) :key (lambda (tr) (length (itf:trace-states tr))))))

(defun section-quint ()
  (section "5. Fresh traces from quint run --mbt"
    (if (not (quint:quint-available-p))
        (out "quint is not on PATH: skipped.~%")
        (progn
          (out "quint ~a. spec-backend-quint emits each DEFSPEC as Quint text, runs
`quint run --mbt --invariants ...` and reads the ITF traces back; the simulator
checks every invariant on the way. Short runs only (no Apalache, no TLC).~%~%"
               (quint:quint-version))
          ;; the session model
          (multiple-value-bind (result secs)
              (simulate-model 'sat-protocol/spec:sat-session-spec :seed 2026 :n-traces 3 :max-samples 3
                                                                 :max-steps 30)
            (report-simulation "sat-session-spec" result secs)
            (check (spec:result-status result) :ok "session model: no invariant violated")
            (let ((traces (spec:result-traces result))
                  (shown nil))
              (out "    empty clauses added at a push level > 0 in these traces: ~d~%"
                   (count-if #'empty-clause-at-level-p (loop for tr in traces append (itf:trace-states tr))))
              (loop for (label . backend) in (session-backends)
                    do (let* ((divergences '())
                              (n (handler-bind ((spec:spec-conformance-divergence
                                                  (lambda (c)
                                                    (push (list (spec:divergence-step-index c) (spec:divergence-action c)
                                                                (spec:divergence-variable c))
                                                          divergences)
                                                    (unless shown
                                                      (setf shown t)
                                                      (out "    first divergence (sat-protocol#~a):~%      state ~d after ~a, variable ~a~%      expected ~s~%      got      ~s~%"
                                                           *session-driver-issue*
                                                           (spec:divergence-step-index c) (spec:divergence-action c)
                                                           (spec:divergence-variable c)
                                                           (spec:divergence-expected c) (spec:divergence-actual c)))
                                                    (continue c))))
                                   (conf:replay-session-traces :backend backend :traces traces)))
                              (variables (remove-duplicates (mapcar #'third divergences) :test #'equal)))
                         (out "    ~42a ~d/~d replay to the end with CONTINUE; ~d divergence~:p, variables ~s~%"
                              label n (length traces) (length divergences) variables)
                         (check n (length traces) (format nil "fresh session traces on ~a" label))
                         (check (remove "stack" variables :test #'equal) nil
                                (format nil "fresh session traces on ~a: only the stack read-back diverges" label))))))
          ;; the CDCL model
          (multiple-value-bind (result secs)
              (simulate-model 'cdcl-spec:cdcl-spec :seed 615 :n-traces 3 :max-samples 3 :max-steps 40)
            (report-simulation "cdcl-spec" result secs)
            (check (spec:result-status result) :ok "CDCL model: no invariant violated")
            (let* ((traces (spec:result-traces result))
                   (driver (mbt:make-clos-driver 'cdcl-spec:cdcl-spec))
                   (n (count :ok (mapcar (lambda (tr) (nth-value 1 (mbt:replay-trace driver tr))) traces))))
              (out "    the model's CLOS class follows ~d/~d (actions: ~a)~%" n (length traces)
                   (show-tally (tally (loop for tr in traces append (rest (itf:trace-states tr)))
                                      :key #'itf:state-action-taken)))
              (check n (length traces) "fresh CDCL traces on the CLOS class")))
          ;; the DRed model
          (multiple-value-bind (result secs)
              (simulate-model 'dred:dred :seed 1214 :n-traces 3 :max-samples 3 :max-steps 12)
            (report-simulation "dred" result secs)
            (check (spec:result-status result) :ok "DRed model: no invariant violated")
            (let* ((traces (spec:result-traces result))
                   (auto (mapcar #'dred-tests::replay traces))
                   (reference (dred-tests::with-strategy (:reference) (mapcar #'dred-tests::replay traces))))
              (out "    logic-backend-datalog :auto ~d/~d clean, :reference ~d/~d clean (re-derive steps: ~d)~%"
                   (count :ok auto) (length traces) (count :ok reference) (length traces)
                   (count-if (lambda (s) (itf:state-value s "rederivedSome"))
                             (loop for tr in traces append (itf:trace-states tr))))
              (check (count :ok auto) (length traces) "fresh DRed traces, :auto")
              (check (count :ok reference) (length traces) "fresh DRed traces, :reference")))))))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demos ()
  (setf *print-pretty* nil
        *package* (find-package '#:harness-demos-quint-models))
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (json-backend-jzon:use-jzon-backend)
  (process-backend-uiop:use-uiop-process-backend)
  (spec-backend-quint:use-quint-backend)
  (out "~{~a ~a~^, ~} (~a ~a)~%"
       (loop for s in '("sat-protocol" "sat-backend-cdcl" "sat-backend-dpll" "logic-backend-datalog"
                        "spec-protocol" "spec-backend-quint")
             append (list s (system-version s)))
       (lisp-implementation-type) (lisp-implementation-version))
  (let ((start (get-internal-real-time)))
    (section-trace-hook)
    (section-cdcl-model)
    (section-sessions)
    (section-dred)
    (section-quint)
    (banner "Summary")
    (out "~d checks, ~d mismatch~:*~[es~;~:;es~]~@[, sections stopped: ~{~a~^; ~}~] (~,1f s)~%"
         *checks* *mismatches* (reverse *failed-sections*) (seconds-since start))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
