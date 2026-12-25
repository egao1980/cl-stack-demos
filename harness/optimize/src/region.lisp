;;;; optimize-protocol 0.6.0 and optimize-backend-simplex 0.3.0 (slice OP7,
;;;; egao1980/cl-stack#1143): the region of a problem. The range an expression
;;;; takes (IMPLIED-BOUNDS), whether a constraint follows from the required
;;;; ones, with evidence that a checker reads (ENTAILS-P, CHECK-ENTAILMENT),
;;;; what the constraints say about some of the variables alone (PROJECT),
;;;; conditions and restarts, and times.
;;;;
;;;; Sections 22 to 27 of the tour; the helpers are those of demo.lisp,
;;;; layout.lisp, quadratic.lisp and integer.lisp.

(in-package #:harness-demos-optimize)

(defun show-bounds (label problem expression expected)
  "Print the implied bounds of EXPRESSION and check them, against EXPECTED and
the reference backend's."
  (let ((answer (multiple-value-list (implied-bounds problem expression :backend (simplex)))))
    (out "  ~26a  ~(~{~s~^, ~}~)~%" label answer)
    (check answer expected (format nil "bounds, ~a" label))
    (check (multiple-value-list (implied-bounds problem expression :backend (reference))) expected
           (format nil "reference bounds, ~a" label))))

(defun show-combination (problem multipliers)
  "Print the rows of PROBLEM that MULTIPLIERS names, and what they add up to."
  (let ((rows (problem-rows problem))
        (left (nonzero (rows-combined problem multipliers (problem-variables problem)))))
    (loop for (id . multiplier) in multipliers
          do (out "    ~4@a x ~(~10a ~s~)~%" multiplier id (third (constraint-of problem id))))
    (out "    add up to: ~a, right-hand side ~a~%"
         (if (string= left "") 0 left)
         (loop for (id . multiplier) in multipliers
               sum (* multiplier (fourth (assoc id rows)))))))

(defun show-verdict (label problem constraint evidence expected)
  "Print what CHECK-ENTAILMENT says of EVIDENCE; check it against EXPECTED, T
or the reason of a refusal."
  (multiple-value-bind (accepted reason) (check-entailment problem constraint evidence)
    (out "  ~44a  ~:[nil, ~(~s~)~;t~]~%" label accepted reason)
    (check (if accepted t reason) expected label)))

(defun row-relation (row)
  "A row of PROBLEM-ROWS as a relation: (id <= ((x . 1)) 4) is (<= (+ (* 1 x)) 4)."
  (destructuring-bind (id relation terms right) row
    (declare (ignore id))
    `(,relation (+ ,@(loop for (name . c) in terms collect `(* ,c ,name))) ,right)))

;;; 22. Implied bounds --------------------------------------------------------

(defun demo-implied-bounds ()
  (let ((layout (layout-problem 800))
        (open (restrict-problem (layout-problem 800)
                                '(origin nav-main main-side min-nav min-main min-side max-side)))
        (narrow (layout-problem 600)))
    (out "The layout of section 8 in a window of 800. The question is not where the~%~
          panels go but where they can go: the region is every point the required~%~
          constraints allow, and the wishes have no part in it. PROBLEM-REGION keeps ~d~%~
          of the ~d constraints. (implied-bounds layout x) => lower, upper, status:~%~%"
         (length (problem-constraints (problem-region layout)))
         (length (problem-constraints layout)))
    (show-bounds "nav.width" layout 'nav.width '(120 264 :bounds))
    (show-bounds "main.width" layout 'main.width '(400 544 :bounds))
    (show-bounds "nav.width + side.width" layout '(+ nav.width side.width) '(240 384 :bounds))
    (show-bounds "main.width - nav.width" layout '(- main.width nav.width) '(136 424 :bounds))
    (show-bounds "nav.width / 800" layout '(* 1/800 nav.width) '(3/20 33/100 :bounds))
    (out "~%The largest nav, 264, is what 800 leaves beside the gaps, a main of 400 and a~%~
          side of 120. The wish for 240 did not narrow anything.~%~%~
          Without the constraint WINDOW: how wide must a window be? No upper side:~%~%")
    (show-bounds "side.left + side.width" open '(+ side.left side.width) '(656 nil :bounds))
    (out "~%656 is the narrowest window. In one of 600 the region is empty, and an empty~%~
          region has no bounds:~%~%")
    (show-bounds "nav.width, window 600" narrow 'nav.width '(nil nil :infeasible))))

;;; 23. Entailment and its evidence -------------------------------------------

(defun demo-entailment ()
  (let* ((layout (layout-problem 800))
         (claim '(<= nav.width 264))
         (backend (simplex)))
    (out "Is nav never wider than 264 in a window of 800?~%~%")
    (multiple-value-bind (entailed evidence decided) (entails-p layout claim :backend backend)
      (out "  (entails-p layout '~(~s~)) => ~(~s~), evidence, ~(~s~)~%  evidence:~%"
           claim entailed decided)
      (show-data evidence)
      (check (list entailed decided) '(t t) "entailed")
      (out "~%The multipliers are over the ids of the layout's rows. Read back:~%~%")
      (show-combination layout (getf (rest evidence) :at-most))
      (out "~%CHECK-ENTAILMENT does that sum. It has no backend and searches nothing:~%~%")
      (show-verdict "this evidence for nav.width <= 264" layout claim evidence t)
      (show-verdict "for the weaker nav.width <= 300" layout '(<= nav.width 300) evidence t)
      (show-verdict "for the stronger nav.width <= 200" layout '(<= nav.width 200) evidence :too-weak)
      (show-verdict "for side.width <= 264" layout '(<= side.width 264) evidence :not-a-combination)
      (show-verdict "for the layout in a window of 900" (layout-problem 900) claim evidence :too-weak)
      (out "~%Tampered with:~%~%")
      (let ((multipliers (getf (rest evidence) :at-most)))
        (flet ((with (new) (list :entailed :at-most new)))
          (show-verdict "the sign of min-side turned" layout claim
                        (with (substitute '(min-side . 1) 'min-side multipliers :key #'car))
                        :dual-sign)
          (show-verdict "min-side left out" layout claim
                        (with (remove 'min-side multipliers :key #'car)) :not-a-combination)
          (show-verdict "a wish named as a reason" layout claim
                        (with (acons 'nav-240 1 multipliers)) :malformed))))
    (out "~%A constraint that does not follow comes with a point where it fails:~%~%")
    (let ((claim '(<= nav.width 200)))
      (multiple-value-bind (entailed evidence decided) (entails-p layout claim :backend backend)
        (let ((values (getf (rest evidence) :values)))
          (out "  (entails-p layout '~(~s~)) => ~(~s~), evidence, ~(~s~)~%  evidence ~(~s~), at~%    ~a~%~%"
               claim entailed decided (first evidence) (pairs values))
          (check (list entailed decided) '(nil t) "not entailed")
          (show-verdict "the counterexample" layout claim evidence t)
          (show-verdict "for nav.width <= 300, which holds there" layout '(<= nav.width 300) evidence
                        :not-violated)
          (show-verdict "with nav.width moved to 300" layout claim
                        `(:not-entailed :values ,(substitute '(nav.width . 300) 'nav.width values
                                                             :key #'car))
                        :infeasible-point))))
    (out "~%An equality has two halves, and nobody wrote this one down:~%~%")
    (let ((claim '(= (+ nav.width main.width side.width) 784)))
      (multiple-value-bind (entailed evidence) (entails-p layout claim :backend backend)
        (out "  (entails-p layout '~(~s~)) => ~(~s~)~%  evidence:~%" claim entailed)
        (show-data evidence)
        (out "~%")
        (check entailed t "equality entailed")
        (show-verdict "both halves" layout claim evidence t)
        (show-verdict "one half alone" layout claim
                      (list :entailed :at-most (getf (rest evidence) :at-most)) :malformed)))
    (out "~%An empty region entails everything; the evidence is the contradiction, the~%~
          certificate SOLVE gives for an infeasible problem:~%~%")
    (let ((narrow (layout-problem 600)))
      (multiple-value-bind (entailed evidence) (entails-p narrow '(= nav.width 1) :backend backend)
        (out "  (entails-p narrow '(= nav.width 1)) => ~(~s~), ~(~s~)~%" entailed (first evidence))
        (show-combination narrow (getf (rest evidence) :multipliers))
        (out "~%")
        (check entailed t "an empty region entails")
        (show-verdict "the contradiction" narrow '(= nav.width 1) evidence t)
        (out "  ~44a  ~(~s~)~%" "CHECK-CERTIFICATE on it"
             (check (check-certificate narrow evidence) t "contradiction as a certificate"))))))

;;; 24. Projection ------------------------------------------------------------

(defun widths-only (width)
  "The layout of LAYOUT-PROBLEM written by somebody else: no edges, the row as
one inequality, other units, and a rule that says nothing new."
  (make-problem
   :variables '(nav.width side.width middle)
   :constraints `((>= ,(* 2 width) (+ (* 2 nav.width) (* 2 middle) (* 2 side.width) 32))
                  (<= 1 (* 1/400 middle))
                  (>= (- nav.width 120) 0)
                  (<= 60 (* 1/2 side.width))
                  (<= (+ nav.width (* 2 side.width)) 2000))))

(defun label-columns ()
  "Three rows of a form. Each label ends no later than the next row's, and the
last no later than the first; the fields start 8 after the labels."
  (make-problem
   :variables '((label.1 :lower 90) label.2 label.3 field.left)
   :constraints '((:constraint order-12 (<= label.1 label.2))
                  (:constraint order-23 (<= label.2 label.3))
                  (:constraint order-31 (<= label.3 label.1))
                  (:constraint gap (= field.left (+ label.3 8)))
                  (:constraint room (<= field.left 200)))))

(defun grid-width ()
  "A panel of whole grid columns, 96 each, between 200 and 500 wide."
  (make-problem
   :variables '((columns :kind :integer) (width :lower 200 :upper 500))
   :constraints '((:constraint grid (= width (* 96 columns))))))

(defun show-projection (name problem variables expected-status)
  "Project PROBLEM on VARIABLES, print the call and the result as data. Returns
the result."
  (multiple-value-bind (result status) (project problem variables :backend (simplex))
    (out "  (project ~a '~(~s~)) => problem, ~(~s~)~%" name variables status)
    (show-data (problem-form result))
    (check status expected-status (format nil "projection of ~a" name))
    result))

(defun whole-columns (direction)
  "The narrowest or widest GRID-WIDTH with a whole number of columns."
  (let ((form (problem-form (grid-width))))
    (solution-objective
     (solve (make-problem :variables (getf (rest form) :variables)
                          :constraints (getf (rest form) :constraints)
                          :objective (list direction 'width))
            :backend (simplex)))))

(defun demo-projection ()
  (let ((layout (layout-problem 800)))
    (out "What does the layout say about nav and side alone? The edges and main are~%~
          eliminated; ~d rows over ~d variables become:~%~%"
         (length (problem-rows layout)) (length (problem-variables layout)))
    (let ((result (show-projection "layout" layout '(nav.width side.width) :projected)))
      (flet ((same-as (width)
               (equal (problem-form result)
                      (problem-form (project (widths-only width) '(nav.width side.width)
                                             :backend (simplex))))))
        (check (problem-form result)
               '(:problem :variables ((nav.width :lower 120) (side.width :lower 120))
                 :constraints ((<= (+ (* 1 nav.width) (* 1 side.width)) 384)) :objective nil)
               "layout projected")
        (out "~%The maximum of 400 for side is not in it: 384 - 120 is less. The form is~%~
              canonical, so equal projections are EQUAL data. The same window described by~%~
              somebody else:~%")
        (show-data (problem-form (widths-only 800)))
        (out "~%  its projection has an EQUAL PROBLEM-FORM:  ~(~s~)~%"
             (check (same-as 800) t "equal projections"))
        (out "  the same, written for a window of 801:     ~(~s~)~%"
             (check (same-as 801) nil "another window, another projection"))))
    (out "~%An equality nobody wrote. Three labels of a form, each ending no later than the~%~
          next, and the last no later than the first:~%~%")
    (check (problem-form (show-projection "form" (label-columns) '(label.1 field.left) :projected))
           '(:problem :variables (label.1 (field.left :lower 98 :upper 200))
             :constraints ((= (+ (* 1 label.1) (* -1 field.left)) -8)) :objective nil)
           "implicit equality")
    (out "~%The labels end together, 8 before the fields. label.1 is given by field.left,~%~
          so its own bound of 90 is said as field.left >= 98.~%~%~
          At the narrowest window nothing can move, and below it nothing is left:~%~%")
    (check (problem-form (show-projection "layout-656" (layout-problem 656) '(nav.width main.width)
                                          :projected))
           '(:problem :variables ((nav.width :lower 120 :upper 120) (main.width :lower 400 :upper 400))
             :constraints nil :objective nil)
           "a point")
    (out "~%")
    (check (problem-form (show-projection "layout-600" (layout-problem 600) '(nav.width main.width)
                                          :infeasible))
           '(:problem :variables (nav.width main.width) :constraints ((<= 0 -1)) :objective nil)
           "empty projection"))
  (let ((grid (grid-width)))
    (out "~%Integer variables are read as real. A panel of whole columns of 96, from 200 to~%~
          500 wide; (problem-integer-variables grid) is ~(~s~), so take care:~%~%"
         (check (problem-integer-variables grid) '(columns) "integer variables"))
    (check (problem-form (show-projection "grid" grid '(width) :projected))
           '(:problem :variables ((width :lower 200 :upper 500)) :constraints nil :objective nil)
           "relaxed width")
    (let ((least (whole-columns :minimize)) (greatest (whole-columns :maximize)))
      (out "~%  narrowest and widest with whole columns (SOLVE):  ~a and ~a~%" least greatest)
      (check (list least greatest) '(288 480) "whole columns"))
    (multiple-value-bind (entailed evidence) (entails-p grid '(<= width 480) :backend (simplex))
      (out "  (entails-p grid '(<= width 480)):                 ~(~s~), at ~a~%"
           entailed (pairs (getf (rest evidence) :values)))
      (check entailed nil "not entailed by the relaxation"))
    (out "~%A true entailment holds for whole columns too. This false one holds for them all~%~
          the same: its counterexample has a fraction of a column.~%")))

;;; 25. Why a row of a projection holds ---------------------------------------

(defun demo-why ()
  (let* ((layout (layout-problem 800))
         (result (project layout '(main.left side.left) :backend (simplex))))
    (out "A projection does not say where its rows come from. ENTAILS-P on the original~%~
          does, a row at a time. The two dividers of the layout:~%")
    (show-data (problem-form result))
    (check (length (problem-rows result)) 3 "three rows on the dividers")
    (loop for row in (problem-rows result)
          for relation = (row-relation row)
          do (multiple-value-bind (entailed evidence) (entails-p layout relation :backend (simplex))
               (out "~%  ~(~s~)~%" relation)
               (show-combination layout (or (getf (rest evidence) :at-most)
                                            (getf (rest evidence) :at-least)))
               (check entailed t (format nil "~(~s~) entailed" relation))
               (check (check-entailment layout relation evidence) t
                      (format nil "~(~s~) checked" relation))))
    (out "~%The evidence names what to change. The last divider's limit rests on WINDOW and~%~
          MIN-SIDE; without MIN-SIDE it is gone, without MAX-SIDE it stands:~%~%")
    (flet ((without (id)
             (values (entails-p (restrict-problem
                                 layout (remove id '(origin nav-main main-side window min-nav
                                                     min-main min-side max-side)))
                                '(<= side.left 680) :backend (simplex)))))
      (out "  side.left <= 680 without min-side:  ~(~s~)~%"
           (check (without 'min-side) nil "without min-side"))
      (out "  side.left <= 680 without max-side:  ~(~s~)~%"
           (check (without 'max-side) t "without max-side")))))

;;; 26. Conditions and restarts -----------------------------------------------

(defclass float-backend ()
  ()
  (:documentation "A stand-in for a solver in doubles: it declares :LINEAR and
not :EXACT. The region operations refuse it before they ask it anything."))

(defmethod backend-capabilities ((backend float-backend))
  '(:linear))

(defmethod backend-solve ((backend float-backend) problem &key budget)
  (declare (ignore problem budget))
  (error "The float stand-in was asked to solve."))

(defun guide-problem (left right)
  "A guide line: LEFT panels end before it, RIGHT panels start after it. Values:
the problem, every variable but the guide."
  (flet ((names (prefix count)
           (loop for i from 1 to count
                 collect (intern (format nil "~a~d" prefix i) '#:harness-demos-optimize))))
    (let ((ends (names "END" left)) (starts (names "START" right)))
      (values (make-problem :variables `(guide ,@ends ,@starts)
                            :constraints `(,@(loop for end in ends collect `(<= ,end guide))
                                           ,@(loop for start in starts collect `(<= guide ,start))))
              (append ends starts)))))

(defun show-refusal (label thunk expected)
  "Call THUNK with the float stand-in; the handler goes on with the simplex
backend."
  (let* ((signalled 0)
         (answer (multiple-value-list
                  (handler-bind ((optimize-unsupported
                                   (lambda (c)
                                     (incf signalled)
                                     (out "  ~a: OPTIMIZE-UNSUPPORTED, missing ~(~s~), restarts ~(~s~)~%"
                                          label (optimize-unsupported-missing c) (offered c))
                                     (check (optimize-unsupported-missing c) '(:exact)
                                            (format nil "~a, missing" label))
                                     (use-backend (simplex) c))))
                    (funcall thunk (make-instance 'float-backend))))))
    (out "    (USE-BACKEND simplex) => ~(~{~s~^, ~}~)~%" answer)
    (check signalled 1 (format nil "~a, signalled once" label))
    (check answer expected (format nil "~a after use-backend" label))))

(defun demo-region-conditions ()
  (let ((layout (layout-problem 800)))
    (out "There is no nearly entailed. A backend without :EXACT is refused (here a~%~
          stand-in that declares ~(~s~)), and USE-BACKEND goes on with another:~%~%"
         (backend-capabilities (make-instance 'float-backend)))
    (show-refusal "implied-bounds"
                  (lambda (backend) (implied-bounds layout 'nav.width :backend backend))
                  '(120 264 :bounds))
    (show-refusal "entails-p"
                  (lambda (backend)
                    (values (entails-p layout '(<= nav.width 264) :backend backend)))
                  '(t))
    (show-refusal "project"
                  (lambda (backend)
                    (multiple-value-bind (result status) (project layout '(nav.width) :backend backend)
                      (values (getf (rest (problem-form result)) :variables) status)))
                  '(((nav.width :lower 120 :upper 264)) :projected))
    (out "~%A backend that is exact and has no duals answers without evidence (the~%~
          stand-in of section 9):~%~%")
    (let ((answer (multiple-value-list
                   (entails-p layout '(<= nav.width 264)
                              :backend (make-instance 'plain-sessions-backend)))))
      (out "  (entails-p layout '(<= nav.width 264)) => ~(~{~s~^, ~}~)~%" answer)
      (check answer '(t nil t) "no evidence"))
    (out "~%A soft constraint is not something a region entails, and names are checked~%~
          before a backend is looked for:~%~%")
    (loop for (label form thunk)
            in (list (list "entails-p" '(:constraint c (<= nav.width 264) :strength :weak)
                           (lambda ()
                             (entails-p layout '(:constraint c (<= nav.width 264) :strength :weak))))
                     (list "project" 'footer (lambda () (project layout '(nav.width footer)))))
          do (handler-case (funcall thunk)
               (optimize-syntax-error (c)
                 (out "  ~a: OPTIMIZE-SYNTAX-ERROR, form ~(~s~)~%" label (optimize-syntax-error-form c))
                 (check (optimize-syntax-error-form c) form (format nil "~a, offending form" label)))
               (:no-error (&rest values)
                 (declare (ignore values))
                 (check :returned :signalled label)))))
  (multiple-value-bind (problem kept) (guide-problem 4 4)
    (out "~%A budget. Eliminating a variable pairs each row below it with each row above it.~%~
          Four panels end before a guide line and four start after it; without the guide~%~
          that is 4 x 4 rows.~%~%")
    (let ((whole (project problem kept :backend (simplex))))
      (out "  no budget:   ~d constraints~%" (length (problem-constraints whole)))
      (check (length (problem-constraints whole)) 16 "guide rows")
      (let* ((signalled '())
             (answer (multiple-value-list
                      (handler-bind ((optimize-budget-exceeded
                                       (lambda (c) (push (optimize-budget-exceeded-budget c) signalled))))
                        (project problem kept :backend (simplex) :budget 12)))))
        (out "  :budget 12:  OPTIMIZE-BUDGET-EXCEEDED signalled ~d time~:p, not handled => ~(~{~s~^, ~}~)~%"
             (length signalled) answer)
        (check answer '(nil :budget) "projection out of budget")
        (check signalled '(12) "the caller's budget, once"))
      (let ((signalled 0))
        (multiple-value-bind (resumed status)
            (handler-bind ((optimize-budget-exceeded
                             (lambda (c) (incf signalled) (store-value 100 c))))
              (project problem kept :backend (simplex) :budget 12))
          (out "  :budget 12:  signalled ~d time~:p, (STORE-VALUE 100) => ~(~s~), ~
                EQUAL to the answer without a budget: ~(~s~)~%"
               signalled status
               (check (equal (problem-form resumed) (problem-form whole)) t "resumed projection")))))
    (let ((answer (multiple-value-list
                   (entails-p problem '(<= end1 start1) :backend (simplex) :budget 0))))
      (out "~%NIL is not \"no\" when nothing was decided. The third value of ENTAILS-P tells:~%~%")
      (out "  (entails-p guide '(<= end1 start1) :budget 0) => ~(~{~s~^, ~}~)~%" answer)
      (check answer '(nil nil nil) "undecided"))))

;;; 27. Times -----------------------------------------------------------------

(defun optimum (problem direction expression backend)
  "DIRECTION EXPRESSION over the region of PROBLEM by one SOLVE."
  (let ((form (problem-form (problem-region problem))))
    (solution-objective (solve (make-problem :variables (getf (rest form) :variables)
                                             :constraints (getf (rest form) :constraints)
                                             :objective (list direction expression))
                               :backend backend))))

(defun iterations (backend)
  (getf (simplex:simplex-backend-statistics backend) :iterations))

(defun panel-region-times (count)
  "One line of the first table: a row of COUNT panels."
  (let* ((problem (row-problem count))
         (width (part (panel 0) 'width))
         (backend (simplex))
         (bounds (multiple-value-list (timed (implied-bounds problem width :backend backend))))
         (bounds-iterations (iterations backend))
         (least (multiple-value-list (timed (optimum problem :minimize width backend))))
         (least-iterations (iterations backend))
         (greatest (multiple-value-list (timed (optimum problem :maximize width backend))))
         (greatest-iterations (iterations backend))
         (entailed (multiple-value-list
                    (timed (entails-p problem `(<= ,width ,(third bounds)) :backend backend))))
         (projected (multiple-value-list
                     (timed (project problem (list width (part (panel 1) 'width)) :backend backend)))))
    (out "  ~6d  ~4d  | ~10d  ~6a | ~10d  ~6a | ~9a  ~a~%"
         count (length (problem-rows problem))
         bounds-iterations (ms-figure (first bounds))
         (+ least-iterations greatest-iterations) (ms-figure (+ (first least) (first greatest)))
         (ms-figure (first entailed)) (ms-figure (first projected)))
    (check (rest bounds) (list (second least) (second greatest) :bounds)
           (format nil "bounds of ~d panels" count))
    (check (second entailed) t (format nil "entailment, ~d panels" count))
    (check (third projected) :projected (format nil "projection, ~d panels" count))
    (check (length (problem-rows (second projected))) 3
           (format nil "rows of the projection, ~d panels" count))))

(defun demo-region-times ()
  (out "Rows of panels (section 10), each at least 40 wide. The bounds of the first width~%~
        by IMPLIED-BOUNDS, and by two SOLVEs; ENTAILS-P that it stays under its upper~%~
        bound; PROJECT on the first two widths. Times in ms, one run each.~%~%")
  (out "                | implied-bounds     | two solves         | entails-p  project~%")
  (out "  panels  rows  | iterations  time   | iterations  time   | time       time~%")
  (mapc #'panel-region-times '(3 10 30 100))
  (out "~%Dense problems (section 6): N variables in [0, 10], N rows with nearly every~%~
        variable in each, all but two variables eliminated. The bounds of the two on the~%~
        result are compared with those on the original.~%~%")
  (out "  variables  constraints  kept  rows of the result  project~%")
  (loop for size from 4 to 10
        for problem = (generated-problem size size size)
        do (destructuring-bind (seconds result status)
               (multiple-value-list (timed (project problem '(x0 x1) :backend (simplex))))
             (out "  ~9d  ~11d  ~4d  ~18d  ~a~%"
                  size size 2 (length (problem-rows result)) (ms seconds))
             (check status :projected (format nil "dense ~d" size))
             (dolist (name '(x0 x1))
               (check (multiple-value-list (implied-bounds result name :backend (simplex)))
                      (multiple-value-list (implied-bounds problem name :backend (simplex)))
                      (format nil "dense ~d, bounds of ~a" size name))))))
