;;;; optimize-protocol/logic (optimize-protocol 0.10.0; it was
;;;; logic-protocol/optimize in logic-protocol 0.9.0): an optimization problem
;;;; stated as facts of a Datalog program. Rules derive the vocabulary
;;;; (:variable, :row, :term) from application facts; a fact session keeps an
;;;; optimize-protocol session in step with the program; fact deltas are
;;;; re-solved; an infeasible core is explained back to rules and facts; the
;;;; region of the problem (optimize-protocol 0.6.0) is asked in pairs.
;;;;
;;;; Every number printed comes from the run. Only section 8 (times) differs
;;;; from one run to the next.

(in-package #:harness-demos-optimize-facts)

;;; Output and checks ----------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (out "~&~%=== ~a ===~%~%" title))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "~&!! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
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

(defmacro timed (&body body)
  "(values seconds . BODY's values)."
  (let ((start (gensym "START")) (values (gensym "VALUES")))
    `(let* ((,start (get-internal-real-time))
            (,values (multiple-value-list (progn ,@body))))
       (apply #'values
              (/ (- (get-internal-real-time) ,start) internal-time-units-per-second)
              ,values))))

(defun ms (seconds)
  (format nil "~,1f ms" (* 1000 seconds)))

(defun indented (text)
  "Print TEXT, each line four spaces in."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line do (out "    ~a~%" line))))

(defun data (object)
  "Print OBJECT as the data it is, in lower case, four spaces in."
  (indented (let ((*print-case* :downcase) (*print-right-margin* 96))
              (write-to-string object :pretty t))))

(defun facts (list)
  "Print the facts or rules of LIST, one per line, four spaces in."
  (if list
      (dolist (fact list) (out "    ~(~s~)~%" fact))
      (out "    (none)~%")))

(defun show-delta (value-delta)
  "Print a value delta ((n k old new) ...), one moved value per line."
  (if value-delta
      (loop for (n k old new) in value-delta
            do (out "    ~(~a ~a~): ~:[none~;~:*~a~] -> ~a~%" n k old new))
      (out "    (no value moved)~%")))

;;; Backends and programs ------------------------------------------------------

(defun cassowary ()
  (make-instance 'cassowary:cassowary-backend))

(defun simplex ()
  (make-instance 'simplex:simplex-backend))

(defun program-of (facts rules)
  "A program on a fresh Datalog backend with RULES and the base FACTS."
  (logic:make-program :backend (datalog:make-datalog-backend) :rules rules :facts facts))

(defparameter *layout-rules*
  '((rule (shown ?p) :- (panel ?p) (visible ?p))
    (rule (:variable width ?p) :- (shown ?p))
    (rule (:row min-width ?p :>= ?m) :- (shown ?p) (min-width ?p ?m))
    (rule (:term min-width ?p width ?p 1) :- (shown ?p) (min-width ?p ?m))
    (rule (:row fill window := ?w) :- (window-width ?w))
    (rule (:term fill window width ?p 1) :- (shown ?p) (window-width ?w))
    (rule (:row prefer ?p := ?w :weak ?g) :- (shown ?p) (mode ?m) (prefers ?m ?p ?w ?g))
    (rule (:term prefer ?p width ?p 1) :- (shown ?p) (mode ?m) (prefers ?m ?p ?w ?g)))
  "Panels side by side in a window. A shown panel has a width, at least its
minimum; the widths fill the window; in each mode a panel prefers a width,
weakly, with a weight.")

(defparameter *layout-facts*
  '((panel sidebar) (panel editor) (panel preview)
    (visible sidebar) (visible editor) (visible preview)
    (min-width sidebar 200) (min-width editor 300) (min-width preview 150)
    (window-width 900)
    (mode wide)
    (prefers wide sidebar 220 4) (prefers wide editor 400 1) (prefers wide preview 180 2)
    (prefers compact sidebar 200 4) (prefers compact editor 400 1)
    (prefers compact preview 150 2))
  "The application's facts. The weights differ, so every optimum is unique:
what the window has beyond the preferences goes to the editor.")

(defun layout-program (&optional (window 900))
  (program-of (substitute (list 'window-width window) '(window-width 900) *layout-facts*
                          :test #'equal)
              *layout-rules*))

(defvar *layout* nil "The fact session of sections 2 to 4.")

(defun layout ()
  (or *layout* (error "Section 2 did not make the fact session.")))

;;; 1. A layout stated as rules ------------------------------------------------

(defun demo-rules ()
  (let ((program (layout-program)))
    (out "The application states what it knows, ~d facts: panels, which are visible,~%"
         (length *layout-facts*))
    (out "their minimum widths, the window, a mode, and a preferred width with a~%")
    (out "weight per mode and panel.~%~%")
    (facts *layout-facts*)
    (out "~%~d rules derive the optimization problem. A variable and a row are named by~%"
         (length *layout-rules*))
    (out "a pair of constants (width sidebar, min-width sidebar), so one rule states a~%")
    (out "constraint for every panel. A row is a relation and a right-hand side; its~%")
    (out "terms are facts of their own. The preference is a soft row: level :weak with~%")
    (out "the weight ?g.~%~%")
    (facts *layout-rules*)
    (out "~%bridge:+vocabulary+ is ~(~s~). (problem-facts program), the facts of~%"
         bridge:+vocabulary+)
    (out "those three relations in the program's model, sorted by logic:fact<:~%~%")
    (let ((vocabulary (bridge:problem-facts program)))
      (facts vocabulary)
      (check bridge:+vocabulary+ '(:variable :row :term) "rules: vocabulary")
      (check (length vocabulary) 19 "rules: derived facts")
      (check (count :row vocabulary :key #'first) 7 "rules: rows")
      (check vocabulary (logic:sort-facts (copy-list vocabulary)) "rules: sorted")
      (out "~%~d facts: ~d variables, ~d rows (~d of them soft) and ~d terms. No Lisp code~%"
           (length vocabulary) (count :variable vocabulary :key #'first)
           (count :row vocabulary :key #'first)
           (count-if (lambda (fact) (and (eq (first fact) :row) (member :weak fact)))
                     vocabulary)
           (count :term vocabulary :key #'first))
      (out "built a constraint: the problem is whatever the rules derive now.~%"))))

;;; 2. A fact session ----------------------------------------------------------

(defun demo-session ()
  (let* ((program (layout-program))
         (fs (bridge:make-fact-session program :backend (cassowary))))
    (setf *layout* fs)
    (out "(make-fact-session program :backend cassowary-backend) reads the vocabulary,~%")
    (out "checks it and makes an optimize-protocol session. It does not solve:~%~%")
    (out "  (fact-values fs) before the first answer: ~(~s~)~%~%"
         (check (bridge:fact-values fs) nil "session: no values yet"))
    (out "(update-facts fs) with no facts solves the problem as it stands. Three values:~%")
    (out "the values that moved, the status, the changes made to the session.~%~%")
    (multiple-value-bind (value-delta status changes) (bridge:update-facts fs)
      (show-delta value-delta)
      (out "  status ~s, changes ~(~s~)~%~%" status changes)
      (check status :optimal "session: status")
      (check changes nil "session: no changes"))
    (out "(fact-values fs), the values by pair, and one of them with (fact-value fs 'width 'editor):~%~%")
    (facts (bridge:fact-values fs))
    (out "    ~a~%~%" (bridge:fact-value fs 'width 'editor))
    (check (bridge:fact-values fs)
           '((width editor 500) (width preview 180) (width sidebar 220))
           "session: values")
    (out "The sidebar and the preview have their preferred widths; the editor, whose~%")
    (out "preference weighs least, takes the rest of the 900.~%~%")
    (out "(fact-session-problem fs) is an ordinary optimize-protocol problem. Its form:~%~%")
    (data (optimize:problem-form (bridge:fact-session-problem fs)))
    (out "~%The symbols are uninterned and made by the bridge, which keeps the map both~%")
    (out "ways:~%~%")
    (let ((symbol (bridge:variable-symbol fs 'width 'sidebar))
          (row (bridge:row-symbol fs 'min-width 'sidebar)))
      (out "  (variable-symbol fs 'width 'sidebar)  ~(~s~)~%" symbol)
      (out "  (variable-key fs that)                ~(~s~)~%" (bridge:variable-key fs symbol))
      (out "  (row-symbol fs 'min-width 'sidebar)   ~(~s~)~%" row)
      (out "  (row-key fs that)                     ~(~s~)~%~%" (bridge:row-key fs row))
      (check (bridge:variable-key fs symbol) '(width sidebar) "session: variable key")
      (check (bridge:row-key fs row) '(min-width sidebar) "session: row key")
      (check (symbol-package symbol) nil "session: uninterned"))
    (out "(name-facts fs), the same map as facts, for criteria and other programs:~%~%")
    (facts (bridge:name-facts fs))
    (check (length (bridge:name-facts fs)) 10 "session: name facts")))

;;; 3. Fact deltas -------------------------------------------------------------

(defun fact-step (fs &key assert retract)
  "One UPDATE-FACTS on FS, printed. Values: the value delta, the status, the
changes."
  (out "  (update-facts fs~@[ :retract '~(~s~)~]~@[ :assert '~(~s~)~])~%" retract assert)
  (multiple-value-bind (value-delta status changes)
      (bridge:update-facts fs :assert assert :retract retract)
    (out "  changes:~%")
    (facts changes)
    (out "  values that moved:~%")
    (show-delta value-delta)
    (out "  status ~s~%~%" status)
    (values value-delta status changes)))

(defun demo-deltas ()
  (let* ((fs (layout))
         (program (bridge:fact-session-program fs))
         (preview-row (bridge:row-symbol fs 'prefer 'preview))
         (sidebar-row (bridge:row-symbol fs 'prefer 'sidebar)))
    (out "update-facts is one step: the facts go into the program, the delta of its~%")
    (out "model goes into the session, the session solves again. Each step returns the~%")
    (out "changes it made to the session, as data.~%~%")
    (out "Hide the preview: one application fact retracted.~%~%")
    (multiple-value-bind (value-delta status changes)
        (fact-step fs :retract '((visible preview)))
      (check value-delta '((width editor 500 680)) "deltas: hide, values")
      (check status :optimal "deltas: hide, status")
      (check changes '((:remove-row fill window) (:remove-row min-width preview)
                       (:remove-row prefer preview) (:remove-variable width preview)
                       (:add-row fill window))
             "deltas: hide, changes"))
    (out "The preview's variable and its two rows went. The row `fill window' lost a~%")
    (out "term, so it was removed and added. The rows of the sidebar and the editor are~%")
    (out "not in the list: untouched rows are not rebuilt. A variable that went is not~%")
    (out "among the moved values; (fact-value fs 'width 'preview) is now ~(~s~).~%~%"
         (check (bridge:fact-value fs 'width 'preview) nil "deltas: hidden value"))
    (out "Resize the window to 700: one fact retracted, one asserted.~%~%")
    (multiple-value-bind (value-delta status changes)
        (fact-step fs :retract '((window-width 900)) :assert '((window-width 700)))
      (check value-delta '((width editor 680 480)) "deltas: resize, values")
      (check status :optimal "deltas: resize, status")
      (check changes '((:remove-row fill window) (:add-row fill window))
             "deltas: resize, changes"))
    (out "Show the preview again.~%~%")
    (multiple-value-bind (value-delta status changes)
        (fact-step fs :assert '((visible preview)))
      (check value-delta '((width editor 480 300) (width preview nil 180))
             "deltas: show, values")
      (check status :optimal "deltas: show, status")
      (check (length changes) 5 "deltas: show, changes"))
    (out "The editor is down to its minimum of 300. The pair `prefer preview' has the~%")
    (out "symbol it had before it was hidden: ~:[NO~;yes~] (eq).~%~%"
         (check (eq preview-row (bridge:row-symbol fs 'prefer 'preview)) t
                "deltas: symbol kept"))
    (out "Change the mode: only soft rows depend on it.~%~%")
    (multiple-value-bind (value-delta status changes)
        (fact-step fs :retract '((mode wide)) :assert '((mode compact)))
      (check value-delta
             '((width editor 300 350) (width sidebar 220 200) (width preview 180 150))
             "deltas: mode, values")
      (check status :optimal "deltas: mode, status")
      (check changes '((:remove-row prefer preview) (:remove-row prefer sidebar)
                       (:add-row prefer preview) (:add-row prefer sidebar))
             "deltas: mode, changes"))
    (out "The editor prefers 400 in both modes: its row did not change and is not in~%")
    (out "the list. The sidebar's row changed, so it is a new constraint under the same~%")
    (out "symbol: ~:[NO~;yes~] (eq).~%~%"
         (check (eq sidebar-row (bridge:row-symbol fs 'prefer 'sidebar)) t
                "deltas: changed row keeps its symbol"))
    (out "After four deltas the session reflects the program's model exactly:~%")
    (out "  (equal (fact-session-facts fs) (problem-facts program))  ~:[NO~;T~]~%"
         (check (equal (bridge:fact-session-facts fs) (bridge:problem-facts program)) t
                "deltas: in step"))))

;;; 4. An impossible layout ----------------------------------------------------

(defun demo-core ()
  (let* ((fs (layout))
         (before (bridge:fact-values fs)))
    (out "(explain-core fs) while the layout can hold: ~(~s~)~%~%"
         (check (bridge:explain-core fs) nil "core: none while feasible"))
    (out "The window shrinks to 600. The minimum widths add up to 650.~%~%")
    (multiple-value-bind (value-delta status changes)
        (fact-step fs :retract '((window-width 700)) :assert '((window-width 600)))
      (check value-delta nil "core: no values moved")
      (check status :infeasible "core: status")
      (check changes '((:remove-row fill window) (:add-row fill window)) "core: changes"))
    (out "No condition: an infeasible problem is a status. The last values stay, for an~%")
    (out "application that keeps drawing the layout it had:~%~%")
    (facts (bridge:fact-values fs))
    (check (bridge:fact-values fs) before "core: values kept")
    (out "~%(explain-core fs) asks the session for an irreducible infeasible core and~%")
    (out "explains each of its rows, and their terms, with the program's own proofs.~%~%")
    (let ((explanation (bridge:explain-core fs)))
      (out "(core-explanation-ids ce), the core as optimize-protocol gave it:~%~%")
      (data (bridge:core-explanation-ids explanation))
      (out "~%(core-explanation-text ce): each row of the core, and under it the~%")
      (out "application facts it was derived from:~%~%")
      (indented (bridge:core-explanation-text explanation))
      (out "~%(core-explanation-base-facts ce), the application facts behind the conflict,~%")
      (out "each once:~%~%")
      (facts (bridge:core-explanation-base-facts explanation))
      (out "~%(core-explanation-rules ce), the rules the proofs apply:~%~%")
      (facts (mapcar #'logic:rule-form (bridge:core-explanation-rules explanation)))
      (check (length (bridge:core-explanation-ids explanation)) 4 "core: four rows")
      (check (mapcar (lambda (id) (bridge:row-key fs id))
                     (bridge:core-explanation-ids explanation))
             (mapcar (lambda (fact) (list (second fact) (third fact)))
                     (bridge:core-explanation-core explanation))
             "core: ids and facts agree")
      (check (bridge:core-explanation-base-facts explanation)
             '((min-width editor 300) (min-width preview 150) (min-width sidebar 200)
               (panel editor) (panel preview) (panel sidebar)
               (visible editor) (visible preview) (visible sidebar) (window-width 600))
             "core: base facts")
      (check (length (bridge:core-explanation-rules explanation)) 5 "core: rules")
      (check (length (bridge:core-explanation-proofs explanation))
             (length (bridge:core-explanation-facts explanation))
             "core: one proof per fact")
      (out "~%~d of the ~d application facts and ~d of the ~d rules are named: no mode, no~%"
           (length (bridge:core-explanation-base-facts explanation)) (length *layout-facts*)
           (length (bridge:core-explanation-rules explanation)) (length *layout-rules*))
      (out "preference. An application, or an agent, changes one of the named facts.~%~%"))
    (out "Here: (visible preview) is one of them. Hide the preview.~%~%")
    (multiple-value-bind (value-delta status) (fact-step fs :retract '((visible preview)))
      (check value-delta '((width editor 350 400)) "core: recovered values")
      (check status :optimal "core: recovered status"))
    (out "The session recovered without being rebuilt; (explain-core fs) is ~(~s~) again.~%"
         (check (bridge:explain-core fs) nil "core: none after the fix"))
    (progn (out "~%") (facts (bridge:fact-values fs)))
    (check (bridge:fact-values fs) '((width editor 400) (width sidebar 200))
           "core: values after the fix")))

;;; 5. Integer and Boolean variables -------------------------------------------

(defparameter *strip-rules*
  '((rule (:variable show ?p :boolean) :- (optional ?p ?w ?v))
    (rule (:variable copies ?t :integer) :- (repeated ?t ?w ?v ?most))
    (rule (:row budget strip :<= ?b) :- (width-budget ?b))
    (rule (:term budget strip show ?p ?w) :- (optional ?p ?w ?v) (width-budget ?b))
    (rule (:term budget strip copies ?t ?w) :- (repeated ?t ?w ?v ?most) (width-budget ?b))
    (rule (:row at-least ?t :>= 0) :- (repeated ?t ?w ?v ?most))
    (rule (:term at-least ?t copies ?t 1) :- (repeated ?t ?w ?v ?most))
    (rule (:row at-most ?t :<= ?most) :- (repeated ?t ?w ?v ?most))
    (rule (:term at-most ?t copies ?t 1) :- (repeated ?t ?w ?v ?most)))
  "A side strip with a width budget: optional panels, shown or not, and a
thing that may be repeated a whole number of times.")

(defparameter *strip-facts*
  '((optional minimap 120 4) (optional outline 180 6) (optional terminal 250 9)
    (repeated button 48 1 5)
    (width-budget 400))
  "(optional PANEL WIDTH WORTH), (repeated THING WIDTH WORTH AT-MOST).")

(defun strip-objective (program)
  "Maximise the worth of what is shown: the objective is an argument, built
in Lisp from the program's facts, with each variable written as its pair."
  (flet ((terms (pattern what)
           (loop for bindings in (logic:query program pattern)
                 collect `(* ,(cdr (assoc '?v bindings))
                             (,what ,(cdr (assoc '?p bindings)))))))
    `(:maximize (+ ,@(terms '(optional ?p ?w ?v) 'show)
                   ,@(terms '(repeated ?p ?w ?v ?most) 'copies)))))

(defun strip-optimum (budget)
  "The best choices under BUDGET by trying all 48, best first:
((worth minimap outline terminal buttons) ...)."
  (let ((found '()))
    (dolist (minimap '(0 1))
      (dolist (outline '(0 1))
        (dolist (terminal '(0 1))
          (dotimes (buttons 6)
            (when (<= (+ (* 120 minimap) (* 180 outline) (* 250 terminal) (* 48 buttons))
                      budget)
              (push (list (+ (* 4 minimap) (* 6 outline) (* 9 terminal) buttons)
                          minimap outline terminal buttons)
                    found))))))
    (sort found #'> :key #'first)))

(defun demo-choice ()
  (let* ((program (program-of *strip-facts* *strip-rules*))
         (objective (strip-objective program)))
    (out "A choice problem from facts: which optional panels fit a side strip of 400,~%")
    (out "and how many buttons. (optional PANEL WIDTH WORTH), (repeated THING WIDTH~%")
    (out "WORTH AT-MOST):~%~%")
    (facts *strip-facts*)
    (out "~%The rules give the variables a kind, :boolean and :integer. A Boolean has its~%")
    (out "range from optimize-protocol; the integer's bounds are rows, like any bound:~%~%")
    (facts *strip-rules*)
    (out "~%The objective is not a fact in 0.9.0. It is an argument, here built from a~%")
    (out "query of the same program, each variable written as its pair:~%~%")
    (data objective)
    (let ((fs (bridge:make-fact-session program :backend (simplex) :objective objective)))
      (out "~%(make-fact-session program :backend simplex-backend :objective objective),~%")
      (out "then (fact-session-problem fs):~%~%")
      (data (optimize:problem-form (bridge:fact-session-problem fs)))
      (out "~%")
      (multiple-value-bind (value-delta status) (fact-step fs)
        (declare (ignore value-delta))
        (check status :optimal "choice: status"))
      (check (bridge:fact-values fs)
             '((copies button 0) (show minimap 1) (show outline 0) (show terminal 1))
             "choice: values at 400")
      (let ((best (strip-optimum 400)))
        (out "The minimap and the terminal, worth 13, in 370 of the 400. All ~d choices that~%"
             (length best))
        (out "fit, tried one by one: the best is worth ~d and the next ~d, so it is the only~%"
             (first (first best)) (first (second best)))
        (out "optimum.~%~%")
        (check (first best) '(13 1 0 1 0) "choice: brute force at 400")
        (check (< (first (second best)) 13) t "choice: unique at 400"))
      (out "A fact delta works here as in section 3. The budget grows to 500:~%~%")
      (multiple-value-bind (value-delta status changes)
          (fact-step fs :retract '((width-budget 400)) :assert '((width-budget 500)))
        (check value-delta '((copies button 0 1) (show minimap 1 0) (show outline 0 1))
               "choice: values at 500")
        (check status :optimal "choice: status at 500")
        (check changes '((:remove-row budget strip) (:add-row budget strip))
               "choice: changes at 500"))
      (let ((best (strip-optimum 500)))
        (out "The outline replaces the minimap and one button fits: worth ~d (the next~%"
             (first (first best)))
        (out "choice is worth ~d).~%~%" (first (second best)))
        (check (first best) '(16 0 1 1 1) "choice: brute force at 500")
        (check (< (first (second best)) 16) t "choice: unique at 500")))
    (out "The Cassowary backend has no integers. The same facts on it:~%~%")
    (out "  (make-fact-session program :backend cassowary-backend)~%")
    (let ((missing (handler-case
                       (progn (bridge:make-fact-session program :backend (cassowary))
                              :no-condition)
                     (optimize:optimize-unsupported (condition)
                       (out "  ~a signalled; what the backend lacks: ~s~%"
                            (type-of condition)
                            (optimize:optimize-unsupported-missing condition))
                       (optimize:optimize-unsupported-missing condition)))))
      (check missing '(:integer) "choice: cassowary refuses"))
    (out "~%It is optimize-protocol's own condition, passed through: the bridge loads no~%")
    (out "backend and knows none.~%")))

;;; 6. Acceptance --------------------------------------------------------------

(defun cramped-rule (limit)
  "A criteria rule in terms of a pair: the editor is narrower than LIMIT."
  `(rule (:cramped) :- (:variable-name ?x width editor)
         (:measured :value ?x ?lo ?hi) (< ?hi ,limit)))

(defun editor-at-least (limit)
  "Criteria: there is an answer and the editor is not narrower than LIMIT."
  (acceptance:extend-criteria
   acceptance:*default-criteria*
   :rules (list (cramped-rule limit))
   :goal '(and (:answered) (not (:cramped)))))

(defun demo-acceptance ()
  (let* ((program (layout-program 700))
         (fs (bridge:make-fact-session program :backend (cassowary))))
    (bridge:update-facts fs)
    (out "The layout of section 1 in a window of 700, solved by the fact session:~%~%")
    (facts (bridge:fact-values fs))
    (out "~%Whether an answer will do for a purpose is judged by~%")
    (out "optimize-protocol/acceptance, with criteria in Datalog. Its facts name~%")
    (out "variables by optimize-protocol's symbols; (name-facts fs) ties those to the~%")
    (out "pairs, so that a criteria rule can say `the width of the editor':~%~%")
    (facts (list (cramped-rule 300)))
    (out "~%judge takes a solution, and a session gives values, not a solution. So the~%")
    (out "session's problem is solved once more, here on the exact simplex backend:~%~%")
    (out "  (judge (solve (fact-session-problem fs) :backend simplex-backend)~%")
    (out "         :criteria (editor-at-least 300) :facts (name-facts fs))~%~%")
    (let* ((solution (optimize:solve (bridge:fact-session-problem fs) :backend (simplex)))
           (names (bridge:name-facts fs))
           (enough (acceptance:judge solution :criteria (editor-at-least 300) :facts names))
           (strict (acceptance:judge solution :criteria (editor-at-least 400) :facts names)))
      (check (loop for (symbol . value) in (optimize:solution-values solution)
                   collect (append (bridge:variable-key fs symbol) (list value)))
             (bridge:fact-values fs)
             "acceptance: the solve agrees with the session")
      (indented (acceptance:judgement-explanation enough))
      (check (acceptance:judgement-accepted-p enough) t "acceptance: 300 accepted")
      (out "~%A stricter purpose, an editor of at least 400, the width it prefers:~%~%")
      (indented (acceptance:judgement-explanation strict))
      (check (acceptance:judgement-accepted-p strict) nil "acceptance: 400 refused")
      (check (acceptance:judgement-results strict)
             '(((:answered) . t) ((not (:cramped)) . nil))
             "acceptance: results")
      (check (subsetp names (acceptance:judgement-facts strict) :test #'equal) t
             "acceptance: name facts among the judgement's facts")
      (out "~%The refusal names the measured width and the name fact that tied it to the~%")
      (out "pair. The bridge added no acceptance code: only the ~d name facts.~%"
           (length names)))))

;;; 7. A wrong fact, and the answer as facts -----------------------------------

(defun demo-failure ()
  (let* ((program (layout-program 700))
         (fs (bridge:make-fact-session program :backend (cassowary))))
    (bridge:update-facts fs)
    (out "The vocabulary is checked as a whole before the session is touched. A wrong~%")
    (out "fact is a LOGIC-OPTIMIZE-ERROR, a logic-protocol:logic-error, with a reason~%")
    (out "and the offending facts.~%~%")
    (out "Not handled. Somebody asserts a second :variable fact for the editor:~%~%")
    (out "  (update-facts fs :assert '((:variable width editor :integer)))~%")
    (let ((reflected (bridge:fact-session-facts fs))
          (values (bridge:fact-values fs))
          (reason (handler-case
                      (progn (bridge:update-facts
                              fs :assert '((:variable width editor :integer)))
                             :no-condition)
                    (bridge:logic-optimize-error (condition)
                      (out "  ~a signalled, a logic-error: ~:[NO~;yes~]; its program is ours: ~:[NO~;yes~]~%"
                           (type-of condition) (typep condition 'logic:logic-error)
                           (eq (logic:logic-error-program condition) program))
                      (out "  reason ~s, facts:~%"
                           (bridge:logic-optimize-error-reason condition))
                      (facts (bridge:logic-optimize-error-facts condition))
                      (bridge:logic-optimize-error-reason condition)))))
      (check reason :conflicting-variable "failure: reason")
      (out "~%The handler unwound. The session is as it was (same facts reflected, same~%")
      (out "values): ~:[NO~;yes~]. The program has the write, so the two differ until the~%"
           (check (and (equal reflected (bridge:fact-session-facts fs))
                       (equal values (bridge:fact-values fs)))
                  t "failure: atomic"))
      (out "fact is put right; then (synchronize fs) catches up from the model:~%~%")
      (logic:update program :retract '((:variable width editor :integer)))
      (out "  (logic-protocol:update program :retract '((:variable width editor :integer)))~%")
      (out "  (synchronize fs)  ~(~s~): nothing to change~%~%"
           (check (bridge:synchronize fs) nil "failure: synchronize")))
    (out "Handled with the restart KEEP-REFLECTED: keep the variable the session has and~%")
    (out "leave the new fact out. CONTINUE would drop both, and the width with them:~%~%")
    (out "  (handler-bind ((logic-optimize-error #'keep-reflected))~%")
    (out "    (update-facts fs :assert '((:variable width editor :integer))))~%")
    (let ((values (bridge:fact-values fs)))
      (multiple-value-bind (value-delta status changes)
          (handler-bind ((bridge:logic-optimize-error #'bridge:keep-reflected))
            (bridge:update-facts fs :assert '((:variable width editor :integer))))
        (out "  values that moved: ~(~s~), status ~s, changes ~(~s~)~%"
             value-delta status changes)
        (check changes nil "failure: no changes after keep-reflected"))
      (check (bridge:fact-values fs) values "failure: keep-reflected keeps the values"))
    (out "  (fact-session-left-out fs)  ~(~s~)~%~%"
         (check (bridge:fact-session-left-out fs) '((:variable width editor :integer))
                "failure: the new fact is left out"))
    (out "Retracted, it is no longer left out either:~%~%")
    (out "  (update-facts fs :retract '((:variable width editor :integer)))~%")
    (bridge:update-facts fs :retract '((:variable width editor :integer)))
    (out "  (fact-session-left-out fs)  ~(~s~)~%~%"
         (check (bridge:fact-session-left-out fs) '() "failure: nothing left out"))
    (out "Handled with the restart CONTINUE: go on without the offending facts. A row~%")
    (out "with a right-hand side that is not a number, and its term:~%~%")
    (out "  (update-facts fs :assert '((:row max-width sidebar :<= wide)~%")
    (out "                             (:term max-width sidebar width sidebar 1)))~%")
    (let ((log '()))
      (multiple-value-bind (value-delta status changes)
          (handler-bind
              ((bridge:logic-optimize-error
                 (lambda (condition)
                   (let ((restart (find-restart 'continue condition)))
                     (out "  ~a: reason ~s, facts:~%" (type-of condition)
                          (bridge:logic-optimize-error-reason condition))
                     (facts (bridge:logic-optimize-error-facts condition))
                     (push (bridge:logic-optimize-error-reason condition) log)
                     (when restart
                       (out "  the handler invokes CONTINUE~%")
                       (invoke-restart restart))))))
            (bridge:update-facts fs :assert '((:row max-width sidebar :<= wide)
                                              (:term max-width sidebar width sidebar 1))))
        (out "  values that moved: ~(~s~), status ~s, changes ~(~s~)~%~%"
             value-delta status changes)
        (check (reverse log) '(:malformed-fact :unknown-row) "failure: reasons continued")
        (check status :optimal "failure: status after continue")
        (check changes nil "failure: no changes after continue")))
    (out "Two conditions: without the malformed row its term had no row. The remaining~%")
    (out "set is checked again from the first reason each time. The session went on~%")
    (out "with the good facts and does not reflect the two it left out: the program~%")
    (out "holds ~d vocabulary facts, the session ~d.~%~%"
         (length (bridge:problem-facts program)) (length (bridge:fact-session-facts fs)))
    (check (- (length (bridge:problem-facts program)) (length (bridge:fact-session-facts fs)))
           2 "failure: two facts left out")
    (out "  (fact-session-left-out fs)~%")
    (facts (bridge:fact-session-left-out fs))
    (out "~%The next delta puts the row right. It does not mention the term, which is~%")
    (out "tried again with every delta:~%~%")
    (multiple-value-bind (value-delta status) (fact-step fs :retract '((:row max-width sidebar :<= wide))
                                                            :assert '((:row max-width sidebar :<= 210)))
      (check value-delta '((width editor 300 310) (width sidebar 220 210))
             "failure: values with the maximum")
      (check status :optimal "failure: status with the maximum")
      (check (bridge:fact-session-left-out fs) '() "failure: nothing left out after the repair"))
    (out "The answer as facts. (value-facts fs) are ground atoms; the bridge never~%")
    (out "asserts them, the caller does, into this program or another:~%~%")
    (facts (bridge:value-facts fs))
    (let* ((rules '((rule (roomy ?p) :- (:value width ?p ?w) (>= ?w 250))
                    (rule (tight ?p) :- (:value width ?p ?w) (< ?w 200))))
           (second-program (program-of (bridge:value-facts fs) rules)))
      (out "~%A second program with those facts and two rules of its own:~%~%")
      (facts rules)
      (out "~%  (query second-program '(roomy ?p))  ~(~s~)~%"
           (logic:query second-program '(roomy ?p)))
      (out "  (query second-program '(tight ?p))  ~(~s~)~%"
           (logic:query second-program '(tight ?p)))
      (check (logic:query second-program '(roomy ?p)) '(((?p . editor)))
             "failure: roomy")
      (check (logic:query second-program '(tight ?p)) '(((?p . preview)))
             "failure: tight"))))

;;; 8. Measured ----------------------------------------------------------------

(defun panel-name (index)
  (intern (format nil "P~3,'0d" index) '#:harness-demos-optimize-facts))

(defun many-panel-facts (panels)
  "The application facts of a layout of PANELS panels P000, P001, ... in a
window of 150 each: a minimum of 100, a preferred width between 120 and 179,
weights 1, 2, ..."
  (list* '(mode wide) (list 'window-width (* 150 panels))
         (loop for index below panels
               for panel = (panel-name index)
               append `((panel ,panel) (visible ,panel) (min-width ,panel 100)
                        (prefers wide ,panel ,(+ 120 (mod (* 7 index) 60)) ,(1+ index))))))

(defparameter *sizes* '(10 100 500) "Panels of the measured layouts.")

(defun demo-measured ()
  (out "The rules of section 1 over N panels in a window of 150 N, on the Cassowary~%")
  (out "backend. One run each, wall-clock, on a machine busy with other work: read the~%")
  (out "numbers as orders of magnitude.~%~%")
  (out "  make     make-fact-session: the model, the checks, the session (no solve)~%")
  (out "  first    (update-facts fs): the first solve~%")
  (out "  delta    (update-facts fs :retract '((visible p000))): one fact; it removes a~%")
  (out "           variable and two rows and rebuilds the row `fill window' (N - 1 terms)~%")
  (out "  narrow   the window down to 50 N: two facts, the answer is :infeasible~%")
  (out "  any core (explain-core fs :minimal nil): a core as the backend has it, and its proofs~%")
  (out "  core     (explain-core fs): the irreducible core and its proofs~%~%")
  (out "  panels  facts  vocabulary  make         first        delta        narrow       any core     core          core rows  base facts~%")
  (dolist (panels *sizes*)
    (let* ((application (many-panel-facts panels))
           (program (program-of application *layout-rules*))
           (made (multiple-value-list
                  (timed (bridge:make-fact-session program :backend (cassowary)))))
           (fs (second made))
           (vocabulary (length (bridge:fact-session-facts fs)))
           (solved (multiple-value-list (timed (bridge:update-facts fs))))
           (hidden (multiple-value-list
                    (timed (bridge:update-facts fs :retract `((visible ,(panel-name 0)))))))
           (narrowed (multiple-value-list
                      (timed (bridge:update-facts
                              fs :retract `((window-width ,(* 150 panels)))
                              :assert `((window-width ,(* 50 panels)))))))
           (any (multiple-value-list (timed (bridge:explain-core fs :minimal nil))))
           (core (multiple-value-list (timed (bridge:explain-core fs))))
           (explanation (second core)))
      (out "  ~6d  ~5d  ~10d  ~12a ~12a ~12a ~12a ~12a ~13a ~9d  ~10d~%"
           panels (length application) vocabulary
           (ms (first made)) (ms (first solved)) (ms (first hidden)) (ms (first narrowed))
           (ms (first any)) (ms (first core))
           (length (bridge:core-explanation-ids explanation))
           (length (bridge:core-explanation-base-facts explanation)))
      (check vocabulary (1+ (* 6 panels)) (format nil "measured: vocabulary, ~d" panels))
      (check (third solved) :optimal (format nil "measured: first status, ~d" panels))
      (check (third hidden) :optimal (format nil "measured: delta status, ~d" panels))
      (check (length (fourth hidden)) 5 (format nil "measured: delta changes, ~d" panels))
      (check (third narrowed) :infeasible (format nil "measured: narrow status, ~d" panels))
      (check (length (bridge:core-explanation-ids (second any))) panels
             (format nil "measured: rows of any core, ~d" panels))
      (check (length (bridge:core-explanation-ids explanation)) panels
             (format nil "measured: core rows, ~d" panels))))
  (out "~%`vocabulary' is the derived :variable, :row and :term facts at the start. The~%")
  (out "core is the row `fill window' and the minimum of every panel still shown, N rows;~%")
  (out "its base facts are three per panel and the window. Here the backend's own core~%")
  (out "is already irreducible, and proving that is what the last column pays for: the~%")
  (out "time is optimize-protocol's (session-infeasible-core session :minimal t), not~%")
  (out "the proofs.~%"))

;;; 9. What the facts allow, and which of them say so -------------------------

(defun in-pairs (fs form)
  "FORM, data over the symbols of (fact-session-problem FS), with each symbol
of the bridge replaced by its pair."
  (cond ((consp form) (cons (in-pairs fs (car form)) (in-pairs fs (cdr form))))
        ((and form (symbolp form))
         (or (bridge:variable-key fs form) (bridge:row-key fs form) form))
        (t form)))

(defun row-base-facts (program key)
  "The application facts from which PROGRAM derives the row KEY and its terms."
  (sort (remove-duplicates
         (loop for fact in (bridge:problem-facts program)
               when (and (member (first fact) '(:row :term))
                         (equal (list (second fact) (third fact)) key))
                 append (logic:proof-base-facts (logic:explain program fact)))
         :test #'equal)
        #'logic:fact<))

(defun width-range (fs panel expected)
  "Print and check the range the width of PANEL can take under FS's problem."
  (let ((answer (multiple-value-list
                 (optimize:implied-bounds (bridge:fact-session-problem fs)
                                          (bridge:variable-symbol fs 'width panel)
                                          :backend (simplex)))))
    (out "    width ~(~8a  ~{~s~^, ~}~)~%" panel answer)
    (check answer expected (format nil "region: width ~(~a~)" panel))))

(defun demo-region ()
  (let* ((program (layout-program 900))
         (fs (bridge:make-fact-session program :backend (cassowary)))
         (editor (progn (bridge:update-facts fs) (bridge:variable-symbol fs 'width 'editor)))
         (sidebar (bridge:variable-symbol fs 'width 'sidebar))
         (claim `(<= ,editor 550))
         (problem (bridge:fact-session-problem fs)))
    (out "optimize-protocol 0.6.0 asks about the region of a problem: what its required~%")
    (out "rows allow, wishes aside. (fact-session-problem fs) is an ordinary problem, so~%")
    (out "it can be asked; variable-symbol and row-key translate. The layout of section 1,~%")
    (out "window 900, solved on the Cassowary session:~%~%")
    (facts (bridge:fact-values fs))
    (out "~%That is one answer. (implied-bounds problem (variable-symbol fs 'width p)), on~%")
    (out "the exact simplex backend, is the range of all of them:~%~%")
    (width-range fs 'sidebar '(200 450 :bounds))
    (width-range fs 'editor '(300 550 :bounds))
    (width-range fs 'preview '(150 400 :bounds))
    (out "~%Can the editor ever be wider than 550? (entails-p problem claim), every symbol~%")
    (out "printed as its pair:~%~%")
    (multiple-value-bind (entailed evidence)
        (optimize:entails-p problem claim :backend (simplex))
      (let ((multipliers (getf (rest evidence) :at-most)))
        (out "  claim ~(~s~) => ~(~s~)~%" (in-pairs fs claim) entailed)
        (check entailed t "region: entailed")
        (out "  (check-entailment problem claim evidence) => ~(~s~)~%~%"
             (check (optimize:check-entailment problem claim evidence) t "region: evidence"))
        (out "The evidence is a multiplier for each row it needs. Under each row, the~%")
        (out "application facts from which the program derives it and its terms~%")
        (out "(logic-protocol:explain, proof-base-facts):~%~%")
        (loop for (id . multiplier) in multipliers
              for key = (bridge:row-key fs id)
              do (out "    ~2d x ~(~s~)~%" multiplier key)
                 (dolist (fact (row-base-facts program key)) (out "           ~(~s~)~%" fact)))
        (check (sort (mapcar (lambda (entry) (bridge:row-key fs (car entry))) multipliers)
                     #'string< :key (lambda (key) (format nil "~s" key)))
               '((fill window) (min-width preview) (min-width sidebar))
               "region: rows of the evidence"))
      (out "~%900 less the minimums of the sidebar and the preview. No preference and no mode~%")
      (out "is behind it, and neither is the editor's own minimum.~%~%")
      (out "The sidebar and the editor alone, (project problem (list sidebar editor)):~%~%")
      (multiple-value-bind (projected status)
          (optimize:project problem (list sidebar editor) :backend (simplex))
        (data (in-pairs fs (optimize:problem-form projected)))
        (check status :projected "region: projected")
        (check (in-pairs fs (optimize:problem-form projected))
               '(:problem :variables (((width editor) :lower 300) ((width sidebar) :lower 200))
                 :constraints ((<= (+ (* 1 (width editor)) (* 1 (width sidebar))) 750))
                 :objective nil)
               "region: projection"))
      (out "~%The preview is gone from it and has left its 150 behind: 750, not 900.~%~%")
      (out "A fact goes, and with it a reason. Hide the preview:~%~%")
      (fact-step fs :retract '((visible preview)))
      (width-range fs 'editor '(300 700 :bounds))
      (let ((problem (bridge:fact-session-problem fs)))
        (multiple-value-bind (accepted reason) (optimize:check-entailment problem claim evidence)
          (out "~%  the old evidence on the new problem:  ~(~s, ~s~)~%" accepted reason)
          (check (list accepted reason) '(nil :malformed) "region: stale evidence"))
        (multiple-value-bind (entailed evidence)
            (optimize:entails-p problem claim :backend (simplex))
          (out "  the claim, asked again:               ~(~s~), at ~(~{~s~^, ~}~)~%" entailed
               (loop for (name . value) in (getf (rest evidence) :values)
                     collect (append (bridge:variable-key fs name) (list value))))
          (check entailed nil "region: no longer entailed")
          (check (optimize:check-entailment problem claim evidence) t "region: counterexample"))
        (out "~%The evidence names the row `min-width preview', which the problem no longer has.~%~%")))
    (out "An impossible window: the region is empty, and the evidence for any claim is the~%")
    (out "contradiction.~%~%")
    (fact-step fs :retract '((window-width 900)) :assert '((window-width 450)))
    (width-range fs 'editor '(nil nil :infeasible))
    (let* ((problem (bridge:fact-session-problem fs))
           (evidence (nth-value 1 (optimize:entails-p problem claim :backend (simplex))))
           (ids (mapcar #'car (getf (rest evidence) :multipliers))))
      (out "~%  evidence ~(~s~)~%" (in-pairs fs evidence))
      (check (first evidence) :infeasible "region: contradiction")
      (check (optimize:check-entailment problem claim evidence) t "region: contradiction checked")
      (out "  the same rows as the core of (explain-core fs), section 4:  ~(~s~)~%"
           (check (null (set-exclusive-or
                         ids (bridge:core-explanation-ids (bridge:explain-core fs))))
                  t "region: the core's rows")))))

;;; run-demos ------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*layout* nil)
        (*print-right-margin* 120)
        ;; Symbols of the facts print without a package prefix.
        (*package* (find-package '#:harness-demos-optimize-facts))
        ;; No default optimize backend: every call names its own. The judge
        ;; of section 6 runs on the default logic backend.
        (optimize:*optimize-backend* nil)
        (logic:*logic-backend* (datalog:make-datalog-backend)))
    (flet ((version (system) (asdf:component-version (asdf:find-system system))))
      (out "~&logic-protocol ~a, logic-backend-datalog ~a,~%"
           (version "logic-protocol") (version "logic-backend-datalog"))
      (out "optimize-protocol ~a (optimize-protocol/logic), optimize-backend-cassowary ~a, optimize-backend-simplex ~a (~a ~a)~%"
           (version "optimize-protocol") (version "optimize-backend-cassowary")
           (version "optimize-backend-simplex")
           (lisp-implementation-type) (lisp-implementation-version)))
    (section "1. A layout stated as rules: application facts in, the problem's vocabulary out"
      (demo-rules))
    (section "2. A fact session on the Cassowary backend: values by pair, the problem as data"
      (demo-session))
    (section "3. Fact deltas: hide a panel, resize, show it again, change the mode"
      (demo-deltas))
    (section "4. An impossible layout: the core explained down to facts and rules"
      (demo-core))
    (section "5. Integer and Boolean variables with an objective, on the simplex backend"
      (demo-choice))
    (section "6. Good enough: acceptance criteria that speak of a pair"
      (demo-acceptance))
    (section "7. A wrong fact: LOGIC-OPTIMIZE-ERROR and CONTINUE; the answer as facts"
      (demo-failure))
    (section "8. Measured: 10, 100 and 500 panels" (demo-measured))
    (section "9. The region of a problem from facts: ranges, entailment, projection, by pair"
      (demo-region))
    (banner "Summary")
    (out "~d results checked against their expected values: ~d mismatched.~%"
         *checks* *mismatches*)
    (out "~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
         (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
