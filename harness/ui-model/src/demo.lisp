;;;; ui-spec 0.2.0 (slice UM): the checked model of the ui-protocol run, its
;;;; views and their outbox. One DEFSPEC is emitted as Quint and checked, used
;;;; as a CLOS protocol, and its frozen traces are replayed on a headless
;;;; ui-protocol run. Brief: cl-stack docs/capabilities/ui.md, "UM contract".
;;;;
;;;; Every value printed comes from the model, from quint or from the run.
;;;; The quint sections say so when quint is not installed (QUINT_BIN or PATH).

(in-package #:harness-demos-ui-model)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (terpri))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~A:~%    got      ~S~%    expected ~S" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends the section and is counted."
  `(progn
     (out "~%== ~A ==" ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "  SECTION STOPPED: ~A: ~A" (type-of c) c)))))

(defun show (form-text value)
  "Print a call and its value. Returns VALUE."
  (out "~A~%  => ~S" form-text value)
  value)

;;; Helpers ---------------------------------------------------------------------

(defun fixture (name)
  "A frozen trace of ui-spec, read from the installed system."
  (itf:read-itf (asdf:system-relative-pathname "ui-spec" (format nil "tests/fixtures/~a.itf.json" name))))

(defun fixture-text (name)
  (with-open-file (in (asdf:system-relative-pathname "ui-spec" (format nil "tests/fixtures/~a" name))
                      :external-format :utf-8)
    (let* ((text (make-string (file-length in)))
           (n (read-sequence text in)))
      (remove #\Return (subseq text 0 n)))))

(defun trace-actions (trace)
  (mapcar #'itf:state-action-taken (rest (itf:trace-states trace))))

(defun fresh-model ()
  "An initialised UI-RUN-MODEL with the instance's constants."
  (let ((s (apply #'make-instance 'um:ui-run-model
                  (loop for (sym . value) in (mbt:instance-consts 'um:ui-run-model)
                        collect (intern (symbol-name sym) :keyword) collect value))))
    (um:init s)
    s))

(defun applied (s v) (spec:seq-elements (spec:map-get (um:um-applied s) v)))
(defun answers (s) (spec:seq-elements (um:um-last-results s)))

(defun show-steps (trace)
  "Print the actions of TRACE with what the model says each one was answered."
  (loop for state in (rest (itf:trace-states trace))
        for picks = (itf:state-nondet-picks state)
        for action = (itf:state-action-taken state)
        do (out "  ~2D ~A~@[ ~A~]~30T~@[results ~S~]~@[  frame ~S~]"
                (itf:state-index state) action
                (cond ((search "resend" action) (format nil "~A ~A" (cdr (assoc :v picks)) (cdr (assoc :id picks))))
                      ((or (search "View" action) (search "fire" action)) (cdr (assoc :v picks))))
                (spec:seq-elements (itf:state-value state "lastResults"))
                (let ((frame (itf:state-value state "lastFrame")))
                  (and (not (eq frame :no-frame)) frame)))))

(defmacro with-driver ((var &rest keys) &body body)
  "A headless driver whose run is stopped at the end."
  `(let ((,var (umh:make-headless-driver ,@keys)))
     (unwind-protect (progn ,@body)
       (umh:driver-stop ,var))))

(defun observed (driver sut name)
  (cdr (assoc name (mbt:mbt-observe driver sut) :test #'string=)))

;;; 1. One defspec, two projections ---------------------------------------------

(defun demo-emit ()
  (let ((text (spec:emit 'um:ui-run-model))
        (module (spec:find-spec 'um:ui-run-model)))
    (out "(spec-protocol:emit 'ui-spec:ui-run-model), first lines of ~D:" (count #\Newline text))
    (with-input-from-string (in text)
      (loop repeat 12 for line = (read-line in nil) while line do (out "  ~A" line)))
    (check (string= text (fixture-text "ui-run.qnt")) t "the emit is the golden ui-run.qnt")
    (out "the same text as the golden tests/fixtures/ui-run.qnt: ~A" (string= text (fixture-text "ui-run.qnt")))
    (show "module, main module" (list (spec:module-name module) (spec:module-main-name module)))
    (show "actions" (mapcar #'spec:decl-name (spec:module-actions module)))
    (check (show "ui-spec:*invariants*" um:*invariants*)
           (mapcar #'spec:decl-lisp-name (spec:module-invariants module))
           "every invariant is listed")))

;;; 2. Quint checks the model -----------------------------------------------------

(defun demo-quint ()
  (cond
    ((not (quint:quint-available-p))
     (out "quint is not installed (QUINT_BIN or PATH): this section is skipped."))
    (t
     (out "quint ~A" (quint:quint-version))
     (let ((r (spec:typecheck 'um:ui-run-model)))
       (check (show "(typecheck 'ui-run-model)" (spec:result-status r)) :ok "typecheck"))
     (let ((r (spec:run-tests 'um:ui-run-model)))
       (check (show "(run-tests 'ui-run-model), the UD examples as Quint runs"
                    (list (spec:result-status r) :passed (length (spec:result-passed r))
                          :failed (spec:result-failed r)))
              '(:ok :passed 9 :failed nil) "runs"))
     (loop for (name . step) in um:*steps*
           unless (eq name :as-built)
             do (let ((r (spec:simulate 'um:ui-run-model :step step :invariants um:*invariants*
                                                         :seed 5 :max-steps 30 :max-samples 1000)))
                  (check (show (format nil "simulate, 1000 runs of 30 steps, all 7 invariants, ~(~A~) step" name)
                               (spec:result-status r))
                         :ok "simulation")))
     (out "~%The deliberately broken variant: ui-protocol 0.4.0 as built, a given-up id attaches again.")
     (let* ((r (spec:simulate 'um:ui-run-model :step (cdr (assoc :as-built um:*steps*))
                                               :invariants '(um:at-most-once)
                                               :seed 7 :max-steps 30 :max-samples 3000))
            (trace (first (spec:result-traces r))))
       (check (show "simulate asBuiltStep against AT-MOST-ONCE" (spec:result-status r)) :violation "as built")
       (when trace
         (out "the counterexample quint found (~D steps), its last steps:" (length (trace-actions trace)))
         (out "  ~{~A~^ -> ~}" (last (trace-actions trace) 5))
         (let ((s (let ((spec:*check-invariants* nil))
                    (mbt:replay-trace (mbt:make-clos-driver 'um:ui-run-model) trace))))
           (show "ids that went through dispatch, per view, at its end"
                 (list (applied s 1) (applied s 2))))))
     (if (quint:verify-available-p)
         (let ((r (spec:verify 'um:ui-run-model :invariants um:*invariants* :max-steps 3)))
           (check (show "(verify 'ui-run-model :max-steps 3), Apalache" (spec:result-status r)) :ok "verify"))
         (out "quint cannot run Apalache here (no JDK, or Windows): the bounded check with Apalache is skipped here (README: what was checked).")))))

;;; 3. The same model as a CLOS protocol; an invariant signals -------------------

(defun demo-clos ()
  (let ((s (fresh-model)))
    (um:attach-view s 1)
    (um:drop-view s 1)
    (um:fire-event s 1)
    (show "(attach-view s 1) (drop-view s 1) (fire-event s 1): the answer" (answers s))
    (um:commit-handler s)
    (um:return-view s 1)
    (check (show "(commit-handler s) (return-view s 1): the frame and the answer"
                 (list (um:um-last-frame s) (answers s)))
           '(:ops-frame (:refused-stale)) "stale on return")
    (um:fire-event s 1)
    (um:resend-event s 1 2)
    (check (show "(fire-event s 1) (resend-event s 1 2): applied once" (list (answers s) (applied s 1)))
           '((:applied) (2)) "at most once")
    (check (show "an action whose guard is false: (attach-view s 1) again"
                 (handler-case (um:attach-view s 1)
                   (spec:spec-action-disabled (c) (list (type-of c) (spec:spec-action-disabled-action c)))))
           '(spec:spec-action-disabled um:attach-view) "guard")
    (um:close-view s 1)
    (out "~%The failure path: after (close-view s 1), the as-built REATTACH-FRESH and a resend.")
    (let ((violated '()))
      (handler-bind ((spec:spec-invariant-violation
                       (lambda (c)
                         (let ((name (spec:spec-invariant-violation-invariant c)))
                           (unless (member name violated)
                             (out "  ~A: ~A" (type-of c) name)
                             (out "    restarts: ~{~(~A~)~^, ~}; invoking continue"
                                  (remove-duplicates
                                   (loop for r in (compute-restarts c)
                                         when (member (restart-name r) '(continue abort))
                                           collect (restart-name r))
                                   :from-end t)))
                           (pushnew name violated))
                         (continue c))))
        (um:reattach-fresh s 1)
        (um:resend-event s 1 2))
      (check (show "the invariants violated" (reverse violated))
             '(um:detached-is-final um:at-most-once um:no-apply-after-detach) "violations")
      (check (show "event 2 went through dispatch twice" (applied s 1)) '(2 2) "applied twice"))))

;;; 4. A frozen trace replayed on ui-protocol -------------------------------------

(defun demo-replay ()
  (dolist (name '("scenario-stale-0" "scenario-tree-frame-0" "scenario-cancel-0"))
    (let ((trace (fixture name)))
      (out "~A: what the model says~:[ (last 8 steps)~;~]" name (<= (length (trace-actions trace)) 12))
      (show-steps (if (<= (length (trace-actions trace)) 12)
                      trace
                      (make-instance 'itf:itf-trace
                                     :states (cons (first (itf:trace-states trace))
                                                   (last (itf:trace-states trace) 8)))))
      (with-driver (driver)
        (multiple-value-bind (sut status) (mbt:replay-trace driver trace)
          (check status :ok name)
          (out "  replayed on a headless run, ~D states compared: ~S; the run is at commit ~D"
               (length (itf:trace-states trace)) status (observed driver sut "commit"))))))
  (let ((names '("link-step-0" "link-step-1" "link-step-2" "link-step-3" "link-step-4" "link-step-5"
                 "scenario-gone-0" "scenario-lagging-0" "scenario-detached-refusal-0"
                 "scenario-queued-applied-0")))
    (check (show (format nil "the other ~D contract fixtures (30 random steps each, and scenarios)" (length names))
                 (remove-duplicates
                  (loop for name in names
                        collect (with-driver (driver) (nth-value 1 (mbt:replay-trace driver (fixture name)))))))
           '(:ok) "all conform")))

;;; 5. A trace ui-protocol does not follow ---------------------------------------

(defun demo-divergence ()
  (let ((trace (fixture "link-reattach-0")))
    (out "link-reattach-0: a view is given up, then its id attaches again (reattachView).")
    (out "The contract (UD decision 2): the id is never used again, so the link stays :detached.")
    (with-driver (driver)
      (let ((seen nil))
        (multiple-value-bind (sut status)
            (handler-bind ((spec:spec-conformance-divergence
                             (lambda (c)
                               (setf seen (list (spec:divergence-action c) (spec:divergence-variable c)))
                               (out "  ~A at step ~D of ~D" (type-of c) (spec:divergence-step-index c)
                                    (length (trace-actions trace)))
                               (out "    action ~A, variable ~A" (spec:divergence-action c) (spec:divergence-variable c))
                               (out "    the model says ~A" (spec:divergence-expected c))
                               (out "    ui-protocol   ~A" (spec:divergence-actual c))
                               (out "    restarts: ~{~(~A~)~^, ~}; invoking abort-trace"
                                    (loop for r in (compute-restarts c)
                                          when (member (restart-name r) '(continue spec:abort-trace))
                                            collect (restart-name r)))
                               (invoke-restart 'spec:abort-trace))))
              (mbt:replay-trace driver trace))
          (declare (ignore sut))
          (show "replay-trace returned" status)
          (cond (seen
                 (check seen '("reattachView" "link") "where it diverges")
                 (check status :aborted "abort-trace"))
                (t (out "  this ui-protocol refuses the id: the trace conforms."))))
        (out "~%The as-built trace asbuilt-at-most-once-0 (quint's counterexample), on the same run:")
        (out "  ~{~A~^ -> ~}" (last (trace-actions (fixture "asbuilt-at-most-once-0")) 5))
        (handler-case
            (multiple-value-bind (sut status) (mbt:replay-trace driver (fixture "asbuilt-at-most-once-0"))
              (show "replay-trace returned" status)
              (show "the program's log: event ids it handled, per view"
                    (mapcar #'spec:seq-elements
                            (list (spec:map-get (observed driver sut "applied") 1)
                                  (spec:map-get (observed driver sut "applied") 2))))
              (check (and seen t) (eq status :ok)
                     "exactly one of the contract and the as-built variant describes ui-protocol")
              (out "  ui-protocol ~A follows the broken variant: an event is handled twice (ui-protocol#18)."
                   (asdf:component-version (asdf:find-system "ui-protocol"))))
          (spec:spec-conformance-divergence (c)
            (check (and seen t) nil "exactly one of the contract and the as-built variant describes ui-protocol")
            (out "  diverges at ~A: this ui-protocol does not follow the broken variant."
                 (spec:divergence-action c))))))))

;;; 6. The driver notices a run that is not the model's ----------------------------

(defun demo-wrong-run ()
  (let ((trace (fixture "scenario-queued-applied-0")))
    (out "scenario-queued-applied-0 on a run made with :commit-history 0 (the model's instance keeps 1):")
    (with-driver (driver :commit-history 0)
      (check (handler-case (nth-value 1 (mbt:replay-trace driver trace))
               (spec:spec-conformance-divergence (c)
                 (out "  ~A at step ~D, action ~A, variable ~A" (type-of c) (spec:divergence-step-index c)
                      (spec:divergence-action c) (spec:divergence-variable c))
                 (out "    the model says ~A" (spec:divergence-expected c))
                 (out "    this run       ~A" (spec:divergence-actual c))
                 :diverged))
             :diverged "a run that keeps no commits"))))

;;; Entry point -----------------------------------------------------------------

(defun replay-answer (driver trace)
  "Replay TRACE on DRIVER. -> :OK, or the divergence."
  (unwind-protect (handler-case (nth-value 1 (mbt:replay-trace driver trace))
                    (spec:spec-conformance-divergence (c) c))
    (umh:driver-stop driver)))

(defun show-divergence (c)
  "Print where the divergence C is and what each side says. Returns (action variable)."
  (cond ((typep c 'spec:spec-conformance-divergence)
         (out "  step ~D, after ~A, the variable ~A" (spec:divergence-step-index c)
              (spec:divergence-action c) (spec:divergence-variable c))
         (out "    the model: ~S" (spec:divergence-expected c))
         (out "    the code:  ~S" (spec:divergence-actual c))
         (list (spec:divergence-action c) (spec:divergence-variable c)))
        (t (out "  no divergence") c)))

(defun demo-views ()
  (let ((trace (fixture "views-scenario-mirror-echo-0")))
    (out "UI-VIEWS-MODEL: ~{~(~A~)~^, ~}" views:*invariants*)
    (out "a value reported in a mirror, ~D steps: ~{~A~^ -> ~}"
         (length (trace-actions trace)) (trace-actions trace))
    (check (show "(replay-trace (make-views-driver) trace)"
                 (replay-answer (umh:make-views-driver) trace))
           :ok "the views trace conforms")
    (out "~%Seeded fault: the run gets the default audience rules, which take that value for a commit.")
    (check (show-divergence
            (replay-answer (umh:make-views-driver :audience-rules (stack-ui:ui-audience-rules)) trace))
           "commit" "the wrong rules are caught"
           :test (lambda (got want) (and (consp got) (equal (second got) want))))))

(defun demo-wire ()
  (out "UI-WIRE-MODEL: ~{~(~A~)~^, ~}" wire-model:*invariants*)
  (let ((again (fixture "wire-scenario-repeated-0")))
    (out "an event that waited for the link goes out when the view is back, and again before the run
read the first; both are answered, and the handler runs once:~%  ~{~A~^ -> ~}"
         (trace-actions again))
    (check (show "(replay-trace (make-message-driver) trace)"
                 (replay-answer (ui-spec.wire:make-message-driver) again))
           :ok "at most once over the wire"))
  (out "~%Seeded fault: the program does not mark its secret field as one.")
  (check (show-divergence (replay-answer (ui-spec.wire:make-message-driver :secret nil)
                                         (fixture "wire-step-0")))
         "leaked" "the leak is caught"
         :test (lambda (got want) (and (consp got) (equal (second got) want))))
  (out "~%A frame lost before the view read it, and the view is back with no commit (ui-wire#29).
The contract's trace, where it gets the tree:")
  (check (show-divergence (replay-answer (umw:make-message-driver) (fixture "wire-unheard-0")))
         :ok "ui-wire gives the tree")
  (out "The rule of ui-wire before 0.11.0, ops from the lost frame, is a fault of the model now:")
  (check (show-divergence (replay-answer (umw:make-message-driver)
                                         (fixture "wire-fault-counts-from-handed-0")))
         "toView" "ui-wire does not follow the old rule"
         :test (lambda (got want) (and (consp got) (equal (second got) want)))))

(defun last-answers (trace)
  "What the last action of TRACE was answered, as the model says."
  (spec:seq-elements
   (itf:state-value (first (last (itf:trace-states trace))) "lastResults")))

(defun demo-drops ()
  (out "Two cards and a bin. View 1 is shown everything and may drop on the desk only; view 2 is
shown the desk. A drop names its source, and is judged when it lands. ~D scenarios, each with
what its last action was answered, replayed on ui-protocol and through ui-wire:"
       (length drops:*scenarios*))
  (loop for (name) in drops:*scenarios*
        for trace = (fixture (format nil "drops-scenario-~(~a~)-0" name))
        for wire = (handler-case (replay-answer (umw:make-wire-drops-driver) trace)
                     (umw:not-on-the-wire () :not-on-the-wire))
        do (out "  ~(~18a ~{~a~^ ~}~62t~a~)" name (last-answers trace) wire)
           (check (replay-answer (umh:make-drops-driver) trace) :ok name)
           (check wire (if (eq name :foreign) :not-on-the-wire :ok) name))
  (out "foreign: the view names a card it was never sent. A view behind a wire cannot say it.")
  (out "~%A card is dragged while the view is away, and another node takes its place:~%  ~{~A~^ -> ~}"
       (trace-actions (fixture "drops-scenario-source-remounted-0")))
  (out "~%Seeded fault in the run: the program has lost its rule about drops.")
  (check (show-divergence (replay-answer (umh:make-drops-driver :drop-rules '())
                                         (fixture "drops-scenario-locked-while-away-0")))
         '("comeBack" "lastResults") "a locked card is dropped")
  (out "~%The failure path: a model where a drop follows its source to the node in its place.")
  (let ((driver (umh:make-drops-driver)))
    (unwind-protect
         (check (show "replay-trace returned"
                      (nth-value 1
                                 (handler-bind ((spec:spec-conformance-divergence
                                                  (lambda (c)
                                                    (show-divergence c)
                                                    (out "  ~(~A~): invoking the restart abort-trace" (type-of c))
                                                    (invoke-restart 'spec:abort-trace))))
                                   (mbt:replay-trace driver (fixture "drops-fault-follows-a-remount-0")))))
                :aborted "ui-protocol does not follow it")
      (umh:driver-stop driver))))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (process-backend-uiop:use-uiop-process-backend)
  (json-backend-jzon:use-jzon-backend)
  (quint:use-quint-backend)
  (out "ui-spec ~A, ui-protocol ~A, ui-wire ~A, spec-protocol ~A, spec-backend-quint ~A"
       (system-version "ui-spec") (system-version "ui-protocol") (system-version "ui-wire")
       (system-version "spec-protocol") (system-version "spec-backend-quint"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. One defspec, two projections: the Quint module" (demo-emit))
  (section "2. Quint checks the model" (demo-quint))
  (section "3. The same model as a CLOS protocol; an invariant signals" (demo-clos))
  (section "4. Frozen traces replayed on a headless ui-protocol run" (demo-replay))
  (section "5. A trace ui-protocol does not follow: SPEC-CONFORMANCE-DIVERGENCE and ABORT-TRACE"
    (demo-divergence))
  (section "6. The driver notices a run that is not the model's" (demo-wrong-run))
  (section "7. Several views on one run" (demo-views))
  (section "8. The wire between a run and a view, message by message" (demo-wire))
  (section "9. Drops: who may drop what where" (demo-drops))
  (out "~%~D self-checks, ~D mismatch~:*~[es~;~:;es~], ~D section~:P stopped~@[: ~{~A~^; ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
