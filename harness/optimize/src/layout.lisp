;;;; optimize-protocol 0.2.0 (slice OP1, egao1980/cl-stack#1081): strengths,
;;;; :lex objectives and sessions, on optimize-backend-simplex (by the
;;;; protocol's stages and its re-solving session) and on
;;;; optimize-backend-cassowary (natively, one tableau kept across changes).
;;;; The session is ui-protocol's layout case: a row of panels in a window.
;;;;
;;;; Every number printed comes from the run. Each answer of a Cassowary
;;;; session is compared with a from-scratch solve of SESSION-PROBLEM by the
;;;; simplex backend: status and violation totals.

(in-package #:harness-demos-optimize)

(defun cassowary ()
  (make-instance 'cassowary:cassowary-backend))

(defun num (x)
  "X for a reader: an integer as it is, another rational to one decimal."
  (if (integerp x) (format nil "~d" x) (format nil "~,1f" x)))

(defun totals (problem values)
  (problem-violation-totals problem values))

;;; 7. Strengths and :lex ---------------------------------------------------

(defun shared-day ()
  "Twelve hours of one machine for three people. Only the length of the day
is required; what each of them asks for has a strength."
  (make-problem
   :variables '((ana :lower 0) (ben :lower 0) (cy :lower 0))
   :constraints '((:constraint day (<= (+ ana ben cy) 12))
                  (:constraint ana-needs-6 (>= ana 6) :strength :strong)
                  (:constraint ben-needs-5 (>= ben 5) :strength :medium)
                  (:constraint cy-wants-8 (>= cy 8) :strength (:weak 1000000))
                  (:constraint ana-wants-9 (>= ana 9) :strength :weak))))

(defun lex-plan (&optional soft)
  "Use as much as possible of 10, and of that give X as much as possible.
With SOFT, a weak wish for Y comes before both objectives."
  (make-problem
   :variables '((x :lower 0 :upper 10) (y :lower 0 :upper 10))
   :constraints `((:constraint together (<= (+ x y) 10))
                  ,@(when soft
                      '((:constraint y-at-least-4 (>= y 4) :strength :weak))))
   :objective '(:lex (:maximize (+ x y)) (:maximize x))))

(defun answer-summary (solution)
  "What two backends must agree on: status, violation totals, objectives."
  (let ((optimal (eq (solution-status solution) :optimal)))
    (list (solution-status solution)
          (and optimal (totals (solution-problem solution) (solution-values solution)))
          (solution-objective solution))))

(defun solve-on-both (problem label)
  "Solve PROBLEM on the simplex backend (stages) and the Cassowary backend
(natively), print both answers, check that they agree. Returns the second."
  (let ((by-stages (solve problem :backend (simplex)))
        (native (solve problem :backend (cassowary))))
    (loop for (name solution) in `(("simplex, by stages" ,by-stages)
                                   ("cassowary, natively" ,native))
          do (destructuring-bind (status totals objective) (answer-summary solution)
               (out "  ~19a ~s ~s~%  ~19a totals ~s~@[, objective ~s~]~%"
                    name status (solution-values solution) "" totals objective)))
    (check (answer-summary native) (answer-summary by-stages)
           (format nil "~a: both backends" label))
    (check (solution-values native) (solution-values by-stages)
           (format nil "~a: values" label))
    native))

(defun demo-strengths ()
  (let ((day (shared-day)))
    (out "The problem, as data. A constraint with no :STRENGTH is required.~%~
          ~s~%" (problem-form day))
    (out "PROBLEM-LEVELS ~s (the default), PROBLEM-REQUIREMENTS ~s~%"
         (problem-levels day) (problem-requirements day))
    (out "PROBLEM-ROWS holds the required rows and the bounds; the soft rows are~%~
          PROBLEM-SOFT-ROWS, (id relation terms rhs level weight):~%~{  ~s~%~}"
         (problem-soft-rows day))
    (out "~%Capabilities: simplex ~s~%              cassowary ~s~%"
         (backend-capabilities (simplex)) (backend-capabilities (cassowary)))
    (out "The simplex backend has neither :STRENGTHS nor :LEX: SOLVE runs it by~%~
          stages (required rows, one stage per level, one per objective), each~%~
          holding the earlier ones at their optimum. Cassowary takes the problem~%~
          as it is.~%~%")
    (let ((solution (solve-on-both day "shared day")))
      (check (solution-values solution) '((ana . 6) (ben . 5) (cy . 1)) "shared day optimum")
      (out "  SOLUTION-VIOLATIONS ~s~%" (solution-violations solution))
      (check (solution-violations solution) '((cy-wants-8 . 7) (ana-wants-9 . 3))
             "shared day violations")
      (out "  PROBLEM-VIOLATION-TOTALS ~s, one per level, strongest first.~%"
           (totals day (solution-values solution)))
      (check (totals day (solution-values solution)) '(0 0 7000003) "shared day totals")
      (out "Ana's 6 hours (:strong) and Ben's 5 (:medium) hold. Cy's wish has the~%~
            weight 1000000 and is :weak: it gets the hour that is left, before Ana's~%~
            :weak wish of weight 1, and not one of Ben's hours. A level is never~%~
            traded for a weaker one.~%")
      (out "  certificate ~s, duals ~s: none for an optimum with strengths in 0.2.0.~%"
           (solution-certificate solution) (solution-duals solution)))
    (out "~%Without the :strong and :medium wishes the heavy :weak one wins inside~%~
          its level:~%")
    (let* ((ids '(day cy-wants-8 ana-wants-9 (:lower ana) (:lower ben) (:lower cy)))
           (solution (solve-on-both (restrict-problem day ids) "weak only")))
      (out "  (RESTRICT-PROBLEM day '~s):~%  bounds are rows, and are kept by their ids.~%" ids)
      (check (solution-values solution) '((ana . 4) (ben . 0) (cy . 8)) "weak only optimum"))
    (out "~%Required rows that cannot hold are still :INFEASIBLE, whatever is soft:~%")
    (let* ((impossible (make-problem
                        :variables (problem-variables day)
                        :constraints (append (problem-constraints day)
                                             '((:constraint ben-all-day (>= ben 13))))))
           (solution (solve-on-both impossible "required infeasible")))
      (check (solution-status solution) :infeasible "required infeasible status")
      (out "  INFEASIBLE-CORE ~s (required rows and bounds only)~%"
           (check (infeasible-core impossible :backend (cassowary))
                  (infeasible-core impossible :backend (simplex))
                  "core on both backends")))
    (out "~%A :LEX objective: ~s~%" (problem-objective (lex-plan)))
    (let ((solution (solve-on-both (lex-plan) "lex")))
      (check (solution-objective solution) '(10 10) "lex objectives"))
    (out "With ~s the wish comes before~%both objectives:~%"
         (second (problem-constraints (lex-plan t))))
    (let ((solution (solve-on-both (lex-plan t) "lex after soft")))
      (check (solution-objective solution) '(10 6) "lex objectives after the soft row")
      (check (problem-requirements (lex-plan t)) '(:linear :strengths :lex)
             "requirements with strengths and :lex"))))

;;; 8. A layout session -----------------------------------------------------

(defun part (panel attribute)
  "The variable of PANEL's ATTRIBUTE: (part 'nav 'left) is NAV.LEFT."
  (intern (format nil "~a.~a" panel attribute) '#:harness-demos-optimize))

(defun window-constraint (width &optional (last-panel 'side))
  "The row ends at the right edge of a window WIDTH wide."
  `(:constraint window (= (+ ,(part last-panel 'left) ,(part last-panel 'width)) ,width)))

(defun layout-problem (width)
  "A window WIDTH wide with a row of three panels, 8 apart: navigation, the
main panel, a side panel."
  (make-problem
   :variables '(nav.left nav.width main.left main.width side.left side.width)
   :constraints
   `((:constraint origin (= nav.left 0))
     (:constraint nav-main (= main.left (+ nav.left nav.width 8)))
     (:constraint main-side (= side.left (+ main.left main.width 8)))
     ,(window-constraint width)
     (:constraint min-nav (>= nav.width 120))
     (:constraint min-main (>= main.width 400))
     (:constraint min-side (>= side.width 120))
     (:constraint max-side (<= side.width 400))
     (:constraint equal-sides (= nav.width side.width) :strength :medium)
     (:constraint nav-240 (= nav.width 240) :strength :weak)
     (:constraint side-240 (= side.width 240) :strength :weak))))

(defparameter *constraint-texts*
  '((origin . "the row starts at the window's left edge")
    (nav-main . "main starts 8 after nav ends")
    (main-side . "side starts 8 after main ends")
    (side-tools . "tools starts 8 after side ends")
    (window . "the row ends at the window's right edge")
    (min-nav . "nav is at least 120 wide")
    (min-main . "main is at least 400 wide")
    (min-side . "side is at least 120 wide")
    (min-tools . "tools is at least 100 wide")
    (max-side . "side is at most 400 wide")
    (equal-sides . "nav and side are equally wide")
    (nav-240 . "nav would like to be 240 wide")
    (side-240 . "side would like to be 240 wide")
    (tools-160 . "tools would like to be 160 wide"))
  "What each constraint id of the layout means, for a reader.")

(defun constraint-of (problem id)
  "The constraint form of PROBLEM whose id is ID."
  (find id (problem-constraints problem) :key #'second :test #'equal))

(defun explain (problem ids)
  (dolist (id ids)
    (out "    ~12s ~42a ~s~%" id
         (or (cdr (assoc id *constraint-texts* :test #'equal)) "")
         (third (constraint-of problem id)))))

(defparameter *strip-columns* 72 "Columns of the widest window of the script.")
(defparameter *strip-window* 1200 "The widest window of the script.")

(defun strip (session panels)
  "The row as one line of text, *STRIP-COLUMNS* columns for *STRIP-WINDOW*.
A panel shows its name and width where they fit."
  (flet ((column (x) (round (* x *strip-columns*) *strip-window*)))
    (let* ((cells (loop for panel in panels
                        for left = (session-value session (part panel 'left))
                        for width = (session-value session (part panel 'width))
                        collect (list (list (format nil "~(~a~) ~a" panel (num width))
                                            (format nil "~(~a~)" panel)
                                            (num width))
                                      (column left)
                                      (max (column left) (1- (column (+ left width)))))))
           (line (make-string (1+ (reduce #'max cells :key #'third)) :initial-element #\space)))
      (loop for (labels first last) in cells
            for room = (- last first 1)
            for label = (find-if (lambda (label) (<= (length label) room)) labels)
            do (fill line #\. :start first :end (1+ last))
               (when label (replace line label :start1 (1+ first)))
               (setf (char line first) #\[ (char line last) #\]))
      line)))

(defun against-fresh-solve (session label)
  "Compare SESSION's last answer with a from-scratch solve of its problem by
the simplex backend: status, then violation totals; the values must hold
the required rows."
  (let* ((problem (session-problem session))
         (fresh (solve problem :backend (simplex))))
    (check (session-status session) (solution-status fresh) (format nil "~a: status" label))
    (when (eq (session-status session) :optimal)
      (check (totals problem (session-values session)) (totals problem (solution-values fresh))
             (format nil "~a: violation totals" label))
      (check (problem-satisfied-p problem (session-values session)) t
             (format nil "~a: required rows hold" label)))))

(defun show-update (session panels label)
  "UPDATE, then print the status, the delta and the row. Returns the delta
and the status."
  (multiple-value-bind (delta status) (update session)
    (out "~a~%  => ~s, delta ~s~%     ~a~%" label status delta (strip session panels))
    (against-fresh-solve session label)
    (values delta status)))

(defun set-window (session width &optional (last-panel 'side))
  "Replace the required constraint WINDOW: the window is WIDTH wide now."
  (remove-constraint session 'window)
  (add-constraint session (window-constraint width last-panel)))

(defun demo-layout-session ()
  (let* ((panels '(nav main side))
         (session (make-session (layout-problem 1200) :backend (cassowary))))
    (out "A window with a row of three panels, on a session of the Cassowary backend.~%~
          Required: the edges are chained with a gap of 8, the row fills the window,~%~
          minimum widths, a maximum for side. :MEDIUM: nav and side are equally wide.~%~
          :WEAK: nav and side would like to be 240 wide. SESSION-PROBLEM is the~%~
          problem as it stands, as data:~%~s~%"
         (problem-form (session-problem session)))
    (check (problem-form (session-problem session)) (problem-form (layout-problem 1200))
           "session-problem of a fresh session")
    (out "~%MAKE-SESSION does not solve: status ~s, values ~s.~%"
         (session-status session) (session-values session))
    (out "The delta of an UPDATE is ((name old new) ...): what moved, nothing else.~%~
          The row is drawn ~d columns for a width of ~d.~%~%" *strip-columns* *strip-window*)
    (show-update session panels "The first update: every value is new (old is NIL).")
    (check (session-values session)
           '((nav.left . 0) (nav.width . 240) (main.left . 248) (main.width . 704)
             (side.left . 960) (side.width . 240))
           "layout at 1200")
    (check (update session) '() "an update with nothing changed has an empty delta")

    (out "~%-- The window is resized. Its width is the required constraint WINDOW,~%~
          replaced at each size (REMOVE-CONSTRAINT, ADD-CONSTRAINT with the same id).~%~
          It is not an edit variable: a suggested value is soft, and a window that is~%~
          too narrow must be :INFEASIBLE, not a wish that lost.~%")
    (dolist (width '(1000 800 700 1000))
      (set-window session width)
      (show-update session panels (format nil "window ~d" width)))
    (check (session-values session)
           '((nav.left . 0) (nav.width . 240) (main.left . 248) (main.width . 504)
             (side.left . 760) (side.width . 240))
           "layout back at 1000")
    (out "At 800 and 700 main is at its minimum of 400 and the sides give up their~%~
          240 (:weak) while staying equal (:medium).~%")

    (out "~%-- The divider between nav and main is dragged: MAIN.LEFT is an edit~%~
          variable, :STRONG by default; each pointer move is one SUGGEST-VALUE and~%~
          one UPDATE.~%")
    (add-edit-variable session 'main.left)
    (out "SESSION-EDIT-VARIABLES ~s (no value until the first suggestion)~%"
         (session-edit-variables session))
    (let ((pivots (getf (cassowary:cassowary-session-statistics session) :pivots)))
      (dolist (position '(280 320 360 420 520))
        (suggest-value session 'main.left position)
        (show-update session panels (format nil "pointer at ~d" position)))
      (out "~d pivots for the 5 pointer moves.~%"
           (- (getf (cassowary:cassowary-session-statistics session) :pivots) pivots)))
    (check (session-values session)
           '((nav.left . 0) (nav.width . 464) (main.left . 472) (main.width . 400)
             (side.left . 880) (side.width . 120))
           "layout with the divider at its limit")
    (let ((problem (session-problem session)))
      (out "At 280 side follows nav (:medium). From 320 on main is at its minimum, so~%~
            the equal widths give way to the pointer (:strong). At 520 the required~%~
            minimums stop the divider at 472. The wish is data in the problem:~%  ~s~%~
            PROBLEM-VIOLATIONS ~s~%totals ~s~%"
           (constraint-of problem '(:edit main.left))
           (problem-violations problem (session-values session))
           (totals problem (session-values session)))
      (check (totals problem (session-values session)) '(48 344 344) "totals at the limit"))
    (remove-edit-variable session 'main.left)
    (show-update session panels "The drag ends (REMOVE-EDIT-VARIABLE): the layout goes back.")

    (out "~%-- The window is too narrow for the required minimums.~%")
    (let ((kept (session-values session)))
      (set-window session 600)
      (multiple-value-bind (delta status) (show-update session panels "window 600")
        (check status :infeasible "window 600 status")
        (check delta '() "no delta when infeasible"))
      (check (session-values session) kept "the values are kept")
      (out "The values are kept: the row above is the last layout that worked, for a~%~
            window of 1000. SESSION-INFEASIBLE-CORE names the constraints in the way:~%"))
    (multiple-value-bind (core infeasible-p) (session-infeasible-core session)
      (let ((problem (session-problem session)))
        (out "  ~s, ~s~%" core infeasible-p)
        (explain problem core)
        (check core '(origin nav-main main-side min-nav min-main min-side window) "the core")
        (check (solution-status (solve (restrict-problem problem core) :backend (simplex)))
               :infeasible "the core alone is infeasible")
        (out "~d of the ~d required constraints: MAX-SIDE is not part of the conflict.~%~
              120 + 8 + 400 + 8 + 120 = 656 does not fit in 600.~%"
             (length core) (length (problem-rows problem)))))
    (set-window session 700)
    (show-update session panels "window 700: the session answers again, from the kept values.")
    (check (session-status session) :optimal "recovery")

    (out "~%-- A fourth panel is added to the running session: two variables, its~%~
          chain, minimum and preferred width, and the window ends at it now.~%")
    (set-window session 1200)
    (update session)
    (add-variable session 'tools.left)
    (add-variable session 'tools.width)
    (add-constraint session '(:constraint side-tools (= tools.left (+ side.left side.width 8))))
    (add-constraint session '(:constraint min-tools (>= tools.width 100)))
    (add-constraint session '(:constraint tools-160 (= tools.width 160) :strength :weak))
    (set-window session 1200 'tools)
    (show-update session '(nav main side tools) "window 1200 with tools")
    (out "SESSION-PROBLEM now has ~d variables and ~d constraints; the added ones:~%~{  ~s~%~}"
         (length (problem-variables (session-problem session)))
         (length (problem-constraints (session-problem session)))
         (last (problem-constraints (session-problem session)) 4))
    (out "~%-- And removed again: its constraints first, then its variables.~%")
    (dolist (id '(side-tools min-tools tools-160))
      (remove-constraint session id))
    (set-window session 1200)
    (remove-variable session 'tools.left)
    (remove-variable session 'tools.width)
    (show-update session panels "window 1200 without tools")
    (check (mapcar #'car (session-values session)) (problem-variables (layout-problem 1200))
           "the variables after the removal")
    (out "~%CASSOWARY-SESSION-STATISTICS ~s: one tableau for the whole script.~%"
         (cassowary:cassowary-session-statistics session))))

;;; 9. Session conditions and restarts --------------------------------------

(defclass plain-sessions-backend ()
  ((inner :initform (simplex) :reader inner))
  (:documentation "A backend that declares sessions and no strengths, for the
demo of OPTIMIZE-UNSUPPORTED in MAKE-SESSION."))

(defmethod backend-capabilities ((backend plain-sessions-backend))
  '(:linear :exact :sessions))

(defmethod backend-solve ((backend plain-sessions-backend) problem &key budget)
  (backend-solve (inner backend) problem :budget budget))

(defun show-session-error (session label reason thunk)
  "Call THUNK, which must signal an OPTIMIZE-SESSION-ERROR with REASON and
leave SESSION as it was."
  (let ((before (problem-form (session-problem session))))
    (handler-case (progn (funcall thunk)
                         (check :no-error reason label))
      (optimize-session-error (c)
        (out "  ~a~%    OPTIMIZE-SESSION-ERROR: ~a~%    reason ~s, datum ~s~%"
             label c (optimize-session-error-reason c) (optimize-session-error-datum c))
        (check (optimize-session-error-reason c) reason label)
        (check (optimize-session-error-session c) session (format nil "~a: session" label)
               :test #'eq)
        (check (typep c 'optimize-error) t (format nil "~a: an optimize-error" label))))
    (check (problem-form (session-problem session)) before (format nil "~a: unchanged" label))))

(defun demo-session-conditions ()
  (let ((session (make-session (layout-problem 1000) :backend (cassowary))))
    (update session)
    (out "Misuse of a session is an OPTIMIZE-SESSION-ERROR with a reason and a datum;~%~
          the session stays as it was.~%")
    (show-session-error session "(remove-variable session 'side.width), still in use"
                        :variable-in-use
                        (lambda () (remove-variable session 'side.width)))
    (show-session-error session "(suggest-value session 'nav.width 300), not an edit variable"
                        :not-an-edit-variable
                        (lambda () (suggest-value session 'nav.width 300)))
    (show-session-error session "(remove-constraint session '(:lower nav.width)), no such constraint"
                        :unknown-constraint
                        (lambda () (remove-constraint session '(:lower nav.width))))
    (add-edit-variable session 'main.left)
    (show-session-error session "(add-edit-variable session 'main.left), twice"
                        :already-an-edit-variable
                        (lambda () (add-edit-variable session 'main.left)))
    (remove-edit-variable session 'main.left)
    (out "~%A change is checked like a problem: what MAKE-PROBLEM would refuse is an~%~
          OPTIMIZE-SYNTAX-ERROR, and the session is unchanged.~%")
    (let ((before (problem-form (session-problem session))))
      (dolist (form '((:constraint min-tools (>= tools.width 100))
                      (:constraint min-nav (>= nav.width 150))
                      (:constraint nav-300 (= nav.width 300) :strength :preferred)))
        (handler-case (progn (add-constraint session form)
                             (check :no-error :syntax-error "add-constraint refused"))
          (optimize-syntax-error (c)
            (out "  (add-constraint session '~s)~%    OPTIMIZE-SYNTAX-ERROR: ~a~%"
                 form (optimize-syntax-error-reason c)))))
      (handler-case (progn (add-edit-variable session 'main.left :required)
                           (check :no-error :syntax-error "a required edit variable refused"))
        (optimize-syntax-error (c)
          (out "  (add-edit-variable session 'main.left :required)~%    OPTIMIZE-SYNTAX-ERROR: ~a~%"
               (optimize-syntax-error-reason c))))
      (check (problem-form (session-problem session)) before "unchanged after syntax errors")
      (check (session-edit-variables session) '() "no edit variable left behind")
      (check (update session) '() "and the next update has nothing to do")))
  (out "~%A backend that declares :SESSIONS must itself have what the problem needs.~%~
        This one declares ~s; the layout needs ~s.~%"
       (backend-capabilities (make-instance 'plain-sessions-backend))
       (problem-requirements (layout-problem 1000)))
  (let* ((signalled '())
         (session (handler-bind ((optimize-unsupported
                                   (lambda (c)
                                     (push (optimize-unsupported-missing c) signalled)
                                     (use-backend (cassowary) c))))
                    (make-session (layout-problem 1000)
                                  :backend (make-instance 'plain-sessions-backend)))))
    (out "  MAKE-SESSION signalled OPTIMIZE-UNSUPPORTED, missing ~s; the handler called~%~
          ~2@tUSE-BACKEND with a Cassowary backend: SESSION-BACKEND is a ~s,~%~
          ~2@tand UPDATE => ~s~%"
         (first signalled) (type-of (session-backend session))
         (nth-value 1 (update session)))
    (check signalled '((:strengths)) "make-session: missing capability")
    (check (session-status session) :optimal "make-session after use-backend"))
  (let ((session (let ((*optimize-backend* nil))
                   (handler-bind ((optimize-no-backend
                                    (lambda (c) (use-backend (simplex) c))))
                     (make-session (layout-problem 1000))))))
    (out "~%No backend at all: OPTIMIZE-NO-BACKEND, and USE-BACKEND with a simplex~%~
          backend. It has no :SESSIONS, so the session re-solves at each UPDATE:~%~
          ~2@tUPDATE => ~s, NAV.WIDTH ~a~%"
         (nth-value 1 (update session)) (session-value session 'nav.width))
    (check (session-value session 'nav.width) 240 "re-solving session"))
  (out "~%A budget in UPDATE counts pivots. Unhandled, the status is :BUDGET, the~%~
        delta is NIL and the session stays usable.~%")
  (let ((session (make-session (layout-problem 1000) :backend (cassowary))))
    (multiple-value-bind (delta status) (update session :budget 1)
      (out "  (update session :budget 1) => ~s, ~s; values ~s, ~s~%"
           delta status (session-values session) (cassowary:cassowary-session-statistics session))
      (check status :budget "update budget 1")
      (check (session-values session) '() "no values after a :budget first update"))
    (let ((reports '()))
      (multiple-value-bind (delta status)
          (handler-bind ((optimize-budget-exceeded
                           (lambda (c)
                             (push (optimize-budget-exceeded-budget c) reports)
                             (store-value 100 c))))
            (update session :budget 1))
        (out "  again, with a handler that calls (STORE-VALUE 100): reported ~s, then ~s,~%~
              ~2@t~d values in the delta, ~s~%"
             (reverse reports) status (length delta)
             (cassowary:cassowary-session-statistics session))
        (check status :optimal "update after store-value")
        (check (length reports) 1 "update budget reported once")
        (against-fresh-solve session "update after store-value")))))

;;; 10. Times of the layout case --------------------------------------------

(defun row-id (kind index)
  (intern (format nil "~a-~d" kind index) '#:harness-demos-optimize))

(defun panel (index)
  (intern (format nil "P~d" index) '#:harness-demos-optimize))

(defun row-window (count width)
  (window-constraint width (panel (1- count))))

(defun row-width (count)
  "The window of a row of COUNT panels: 110 a panel and the gaps."
  (+ (* 110 count) (* 8 (1- count))))

(defun row-problem (count)
  "A row of COUNT panels in a window of (row-width COUNT), built like the
three-panel layout. Required: the chain with gaps of 8, a minimum width of
40 each, the row fills the window. :MEDIUM: neighbours are equally wide.
:WEAK: each panel has a preferred width between 80 and 120."
  (flet ((left (i) (part (panel i) 'left))
         (width (i) (part (panel i) 'width)))
    (make-problem
     :variables (loop for i below count collect (left i) collect (width i))
     :constraints
     `((:constraint origin (= ,(left 0) 0))
       ,@(loop for i from 1 below count
               collect `(:constraint ,(row-id 'chain i)
                                     (= ,(left i) (+ ,(left (1- i)) ,(width (1- i)) 8))))
       ,(row-window count (row-width count))
       ,@(loop for i below count
               collect `(:constraint ,(row-id 'min i) (>= ,(width i) 40)))
       ,@(loop for i from 1 below count
               collect `(:constraint ,(row-id 'equal i) (= ,(width (1- i)) ,(width i))
                                     :strength :medium))
       ,@(loop for i below count
               collect `(:constraint ,(row-id 'prefer i) (= ,(width i) ,(+ 80 (* 10 (mod i 5))))
                                     :strength :weak))))))

(defun pointer-path (start moves)
  "MOVES pointer positions around START: 4 a move, 60 to the right, back and
60 to the left, and again."
  (loop for k from 1 to moves
        for phase = (mod (* 4 k) 240)
        collect (+ start (cond ((<= phase 60) phase)
                               ((<= phase 180) (- 120 phase))
                               (t (- phase 240))))))

(defun drag (session name positions)
  "One SUGGEST-VALUE and one UPDATE per position. Returns the number of
updates that were not :OPTIMAL."
  (loop for position in positions
        do (suggest-value session name position)
        count (not (eq (nth-value 1 (update session)) :optimal))))

(defun strength-counts (problem)
  "(required strong medium weak) of PROBLEM, which has no bounds."
  (cons (length (problem-rows problem))
        (loop for level in (problem-levels problem)
              collect (count level (problem-soft-rows problem) :key #'fifth))))

(defun ms-figure (seconds)
  "SECONDS in milliseconds with about three figures."
  (let ((value (* 1000.0 seconds)))
    (cond ((>= value 100) (format nil "~d" (round value)))
          ((>= value 10) (format nil "~,1f" value))
          ((>= value 1) (format nil "~,2f" value))
          (t (format nil "~,3f" value)))))

(defparameter *cassowary-moves* 300)
(defparameter *simplex-moves* 20)
(defparameter *slow-move* 1 "Seconds for one move beyond which a backend is not run on larger rows.")

(defun simplex-moves (count positions)
  "A re-solving session on the simplex backend for a row of COUNT panels: the
first update, then the last moves of POSITIONS (so it ends on the problem the
Cassowary session ends on). Returns the session, the seconds of the first
update, the seconds per move and the number of moves (NIL and 0 when the
first update was already slow)."
  (let* ((session (make-session (row-problem count) :backend (simplex)))
         (divider (part (panel (floor count 2)) 'left))
         (first-seconds (timed (update session))))
    (add-edit-variable session divider)
    (if (> first-seconds *slow-move*)
        (values session first-seconds nil 0)
        (let* ((moves (max 2 (min *simplex-moves* (floor 4 (max first-seconds 1/1000)))))
               (tail (last positions moves)))
          (multiple-value-bind (seconds failed) (timed (drag session divider tail))
            (check failed 0 (format nil "simplex moves, ~d panels" count))
            (values session first-seconds (/ seconds moves) moves))))))

(defun demo-layout-times ()
  (out "Rows of panels built like the layout above: per panel a left and a width;~%~
        required: the chain, a minimum width each, the row fills the window; :MEDIUM:~%~
        neighbours equally wide; :WEAK: a preferred width each. The divider in the~%~
        middle is an edit variable (:STRONG) and follows a pointer: 4 a move, 60 to~%~
        the right, back, 60 to the left. A move is one SUGGEST-VALUE and one UPDATE.~%~
        Constraints are counted on the final SESSION-PROBLEM, the wish included.~%~%")
  (out "                     constraints            | cassowary session (~d moves)   | simplex, re-solving~%"
       *cassowary-moves*)
  (out "  panels  variables  req strong medium weak | first     ms/move  pivots/move | first     ms/move  moves  agree  times slower~%")
  (let ((simplex-too-slow nil)
        (narrow '()))
    (dolist (count '(3 10 30 100))
      (let* ((session (make-session (row-problem count) :backend (cassowary)))
             (divider (part (panel (floor count 2)) 'left))
             (first-seconds (timed (update session)))
             (positions (pointer-path (session-value session divider) *cassowary-moves*))
             (pivots (getf (cassowary:cassowary-session-statistics session) :pivots)))
        (add-edit-variable session divider)
        (multiple-value-bind (seconds failed) (timed (drag session divider positions))
          (check failed 0 (format nil "cassowary moves, ~d panels" count))
          (let* ((problem (session-problem session))
                 (session-totals (totals problem (session-values session)))
                 (pivots-per-move (/ (- (getf (cassowary:cassowary-session-statistics session) :pivots)
                                        pivots)
                                     *cassowary-moves*)))
            (out "  ~6d  ~9d  ~{~3d ~6d ~6d ~4d~} | ~9a ~7a  ~11,2f |"
                 count (length (problem-variables problem)) (strength-counts problem)
                 (ms-figure first-seconds) (ms-figure (/ seconds *cassowary-moves*))
                 pivots-per-move)
            (check (problem-satisfied-p problem (session-values session)) t
                   (format nil "~d panels: required rows hold" count))
            (if simplex-too-slow
                ;; No oracle at this size: a one-shot solve of the same problem
                ;; by a fresh Cassowary tableau must reach the same totals.
                (let ((fresh (solve problem :backend (cassowary))))
                  (out " not run~%")
                  (check (list :optimal session-totals) (subseq (answer-summary fresh) 0 2)
                         (format nil "~d panels: session and one-shot solve" count)))
                (multiple-value-bind (oracle oracle-first per-move moves)
                    (simplex-moves count positions)
                  (cond (per-move
                         (let ((agree (and (equal (problem-form (session-problem oracle))
                                                  (problem-form problem))
                                           (eq (session-status oracle) (session-status session))
                                           (equal (totals problem (session-values oracle))
                                                  session-totals))))
                           (out " ~9a ~7a  ~5d  ~:[NO~;yes~]  ~12d~%"
                                (ms-figure oracle-first) (ms-figure per-move) moves agree
                                (round per-move (/ seconds *cassowary-moves*)))
                           (check agree t (format nil "~d panels: both backends agree" count))
                           (when (> per-move *slow-move*)
                             (setf simplex-too-slow count))))
                        (t
                         (out " ~9a stopped: the first update alone took more than ~d s~%"
                              (ms-figure oracle-first) *slow-move*)
                         (setf simplex-too-slow count)))))
            (push (list count session) narrow)))))
    (out "~%Times are in ms. \"first\" is the first UPDATE of a fresh session, which~%~
          solves the whole row. \"agree\": both sessions end on the same SESSION-PROBLEM~%~
          (equal as data), with the same status and PROBLEM-VIOLATION-TOTALS.~%")
    (if simplex-too-slow
        (out "The simplex backend re-solves the whole problem by stages at each move, in~%~
              exact rationals: at ~d panels a move takes more than ~d s, so it is not run~%~
              on the larger rows. There the Cassowary session is compared with a one-shot~%~
              SOLVE of the same problem on a fresh Cassowary tableau instead.~%"
             simplex-too-slow *slow-move*)
        (out "The simplex backend re-solves the whole problem by stages at each move, in~%~
              exact rationals. It stayed under ~d s a move at every size here, so no size~%~
              was left out. \"times slower\" is its time per move over Cassowary's.~%"
             *slow-move*))
    (out "~%The same rows in a window too narrow for the minimums (40 a panel):~%~
          UPDATE answers :INFEASIBLE, then SESSION-INFEASIBLE-CORE (irreducible).~%~%")
    (out "  panels  required rows  update    core ids  core time~%")
    (loop for (count session) in (reverse narrow)
          do (remove-constraint session 'window)
             (add-constraint session (row-window count (* 40 count)))
             (multiple-value-bind (update-seconds delta status) (timed (update session))
               (declare (ignore delta))
               (check status :infeasible (format nil "~d panels: too narrow" count))
               (multiple-value-bind (core-seconds core) (timed (session-infeasible-core session))
                 (out "  ~6d  ~13d  ~8a  ~8d  ~a~%"
                      count (length (problem-rows (session-problem session)))
                      (ms-figure update-seconds) (length core) (ms-figure core-seconds))
                 ;; Every chain and minimum and the two ends: 2 COUNT + 1 rows.
                 (check (length core) (1+ (* 2 count))
                        (format nil "~d panels: core size" count)))))))
