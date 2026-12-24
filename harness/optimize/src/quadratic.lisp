;;;; optimize-protocol 0.3.0 and optimize-backend-qp 0.1.0 (slice OP2,
;;;; egao1980/cl-stack#1111): quadratic objectives, squared levels, the
;;;; convexity check and KKT certificates, on the exact QP backend. Squared
;;;; levels, :lex and sessions reach that backend through the protocol's
;;;; stages and its re-solving session.
;;;;
;;;; Every number printed comes from the run. Small answers are compared with
;;;; values worked out by hand and with the reference backend; the larger
;;;; ones are proved by CHECK-CERTIFICATE.

(in-package #:harness-demos-optimize)

(defun qp ()
  (make-instance 'qp:qp-backend))

(defun pairs (alist)
  "ALIST for a reader: intercept 9/10, slope 9/10."
  (format nil "~{~a~^, ~}"
          (loop for (name . value) in alist
                collect (format nil "~(~s~) ~a" name value))))

(defun polynomial (quadratic terms constant)
  "The normal form as a reader writes it: 4 a^2 + 12 a b - 18 a + 25."
  (let ((parts (append (loop for ((a . b) . q) in quadratic
                             collect (cons q (if (eq a b)
                                                 (format nil "~(~a~)^2" a)
                                                 (format nil "~(~a ~a~)" a b))))
                       (loop for (name . c) in terms
                             collect (cons c (format nil "~(~a~)" name)))
                       (unless (zerop constant) (list (cons constant nil))))))
    (with-output-to-string (stream)
      (loop for (c . text) in parts
            for first = t then nil
            do (format stream "~:[~:[ + ~; - ~]~;~:[~;-~]~]~a~@[ ~a~]"
                       first (minusp c) (abs c) text)))))

(defun gradient (problem values)
  "The gradient of PROBLEM's first objective at VALUES, ((name . g) ...):
c + H x, with H_xx = 2 q_xx and H_xy = q_xy."
  (multiple-value-bind (sense terms constant quadratic) (problem-objective-terms problem)
    (declare (ignore sense constant))
    (flet ((value (name) (cdr (assoc name values))))
      (loop for (name) in values
            collect (cons name
                          (+ (or (cdr (assoc name terms)) 0)
                             (loop for ((a . b) . q) in quadratic
                                   sum (cond ((and (eq a name) (eq b name)) (* 2 q (value a)))
                                             ((eq a name) (* q (value b)))
                                             ((eq b name) (* q (value a)))
                                             (t 0)))))))))

(defun rows-combined (problem duals names)
  "The rows of PROBLEM times DUALS, added up: ((name . coefficient) ...)."
  (loop for name in names
        collect (cons name
                      (loop for (id . dual) in duals
                            for terms = (third (assoc id (problem-rows problem) :test #'equal))
                            sum (* dual (or (cdr (assoc name terms)) 0))))))

(defun curvature (quadratic direction)
  "The quadratic part along DIRECTION: the sum of q_xy d_x d_y, and the sum
as text."
  (flet ((d (name) (or (cdr (assoc name direction)) 0)))
    (values (loop for ((a . b) . q) in quadratic sum (* q (d a) (d b)))
            (format nil "~{~a~^ + ~}"
                    (loop for ((a . b) . q) in quadratic
                          collect (format nil "~a x (~a) x (~a)" q (d a) (d b)))))))

(defun reference-agrees (problem solution label)
  "Check SOLUTION against the reference backend's answer to PROBLEM: status,
objective and values (the optimum of the problems given here is one point).
Returns the reference's solution."
  (let ((oracle (solve problem :backend (reference))))
    (check (list (solution-status solution) (solution-objective solution) (solution-values solution))
           (list (solution-status oracle) (solution-objective oracle) (solution-values oracle))
           (format nil "~a: reference backend" label))
    oracle))

(defun show-data (form)
  (let ((*print-case* :downcase) (*print-right-margin* 78))
    (pprint form)
    (terpri)))

;;; 11. A quadratic objective ------------------------------------------------

(defparameter *points* '((0 1) (1 2) (2 2) (3 4))
  "The points (x y) a line is fitted through.")

(defun residuals ()
  "The sum of the squared residuals of the line at *POINTS*, an expression."
  `(+ ,@(loop for (x y) in *points*
              collect `(square (- (+ intercept (* ,x slope)) ,y)))))

(defun line-fit (&optional constraints)
  "The least-squares line through *POINTS*, under CONSTRAINTS."
  (make-problem :variables '(intercept slope)
                :constraints constraints
                :objective `(:minimize ,(residuals))))

(defun nearest-in-triangle ()
  "The point of the triangle x >= 0, y >= 0, x + 2y <= 4 nearest to (3, 3)."
  (make-problem :variables '(x y)
                :constraints '((:constraint west (>= x 0))
                               (:constraint south (>= y 0))
                               (:constraint roof (<= (+ x (* 2 y)) 4)))
                :objective '(:minimize (+ (square (- x 3)) (square (- y 3))))))

(defun valley (&optional (constraints '((:constraint cap (<= (+ x y) 6)))))
  "(x - y)^2 - x - y for x, y >= 0: no curvature along x = y, where it falls
for ever unless CONSTRAINTS stop it."
  (make-problem :variables '((x :lower 0) (y :lower 0))
                :constraints constraints
                :objective '(:minimize (- (square (- x y)) x y))))

(defun show-stationarity (problem solution)
  "Print and check that the duals combine the rows into the gradient."
  (let* ((values (solution-values solution))
         (g (gradient problem values))
         (combined (rows-combined problem (solution-duals solution) (mapcar #'car values))))
    (out "  gradient at the point: ~a; the rows times the duals: ~a~%" (pairs g) (pairs combined))
    (check combined g "stationarity by hand")
    (check (verdict problem (solution-certificate solution)) '(t) "certificate accepted")))

(defun demo-quadratic ()
  (let ((problem (line-fit))
        (backend (qp)))
    (out "A line through the points~{ ~s~} by least squares: the intercept and the~%~
          slope that minimise the sum of (intercept + slope x - y)^2. The objective~%~
          is data; (SQUARE q) and products up to degree 2 are in its grammar:~%"
         *points*)
    (show-data (getf (rest (problem-form problem)) :objective))
    (multiple-value-bind (quadratic terms constant) (quadratic-form (residuals))
      (out "~%QUADRATIC-FORM of that expression: the quadratic part, the linear terms and~%~
            the constant. A coefficient is the whole coefficient of its product: there~%~
            is no implied 1/2.~%")
      (out "  quadratic ~(~s~)~%  terms     ~(~s~)~%  constant  ~s~%  that is   ~a~%"
           quadratic terms constant (polynomial quadratic terms constant))
      (check quadratic '(((intercept . intercept) . 4) ((intercept . slope) . 12) ((slope . slope) . 14))
             "quadratic-form: the quadratic part")
      (check (list terms constant) '(((intercept . -18) (slope . -36)) 25)
             "quadratic-form: terms and constant")
      (check (multiple-value-list (problem-objective-terms problem))
             (list :minimize terms constant quadratic)
             "problem-objective-terms: the quadratic part is the fourth value"))
    (out "PROBLEM-REQUIREMENTS ~s; PROBLEM-OBJECTIVE-TERMS returns the quadratic part~%~
          as a fourth value.~%"
         (problem-requirements problem))
    (check (problem-requirements problem) '(:linear :quadratic) "requirements of the fit")
    (out "~%SOLVE on a qp-backend, capabilities ~s:~%" (backend-capabilities backend))
    (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
      (show-solution solution)
      (out "  statistics ~s, ~a~%" (qp:qp-backend-statistics backend) (ms seconds))
      (check (solution-values solution) '((intercept . 9/10) (slope . 9/10)) "the fit")
      (check (solution-objective solution) 7/10 "the fit: objective" :test #'eql)
      (check (verdict problem (solution-certificate solution)) '(t) "the fit: certificate")
      (reference-agrees problem solution "the fit"))
    (out "Exact rationals: y = 9/10 + 9/10 x, residuals squared 7/10. No constraint is~%~
          tight, so there are no duals. The reference backend (every set of rows~%~
          taken as equalities, the KKT system solved exactly) gives the same point.~%")
    (out "~%With one required row, (:constraint steep (>= slope 1)):~%")
    (let* ((steep (line-fit '((:constraint steep (>= slope 1)))))
           (solution (solve steep :backend backend)))
      (show-solution solution)
      (check (solution-values solution) '((intercept . 3/4) (slope . 1)) "the steep fit")
      (check (solution-duals solution) '((steep . 1)) "the steep fit: duals")
      (show-stationarity steep solution)
      (reference-agrees steep solution "the steep fit")
      (out "A dual is still the rate of change of the optimum per unit of a row's~%~
            right-hand side: the fit gets worse by 1 per unit of slope forced on it.~%"))
    (out "~%A projection: the point of the triangle x >= 0, y >= 0, x + 2y <= 4 nearest~%~
          to (3, 3), (:minimize (+ (square (- x 3)) (square (- y 3)))):~%")
    (let* ((triangle (nearest-in-triangle))
           (solution (solve triangle :backend backend)))
      (show-solution solution)
      (check (solution-values solution) '((x . 2) (y . 1)) "the projection")
      (check (solution-duals solution) '((roof . -2)) "the projection: duals")
      (show-stationarity triangle solution)
      (reference-agrees triangle solution "the projection")))
  (let* ((problem (valley))
         (solution (solve problem :backend (qp)))
         (certificate (solution-certificate solution)))
    (out "~%The certificate of a quadratic optimum has the 0.1.0 shape: the values and~%~
          a dual solution. Minimise (x - y)^2 - x - y on x + y <= 6, x >= 0, y >= 0:~%")
    (show-data certificate)
    (out "~%CHECK-CERTIFICATE checks the KKT conditions, with the gradient g = c + H x~%~
          taken at the values: every row holds, the dual signs are right, the duals~%~
          combine the rows into g (stationarity), and g . x is the duals times the~%~
          right-hand sides (no gap). For a convex problem that proves the optimum.~%~%")
    (check certificate '(:optimal :values ((x . 3) (y . 3)) :duals ((cap . -1))) "the valley: certificate")
    (reference-agrees problem solution "the valley")
    (flet ((verdict-line (label copy expected)
             (let ((result (verdict problem copy)))
               (out "  ~42a => ~{~s~^, ~}~%" label result)
               (check result expected label)))
           (at (x y)
             (change-entry (change-entry certificate :values 'x x) :values 'y y)))
      (verdict-line "the backend's certificate" certificate '(t))
      (verdict-line "x = 4, over the cap" (change-entry certificate :values 'x 4)
                    '(nil :infeasible-point))
      (verdict-line "(2, 2): feasible, worse, the same gradient" (at 2 2) '(nil :duality-gap))
      (verdict-line "(4, 2): on the cap, another gradient" (at 4 2) '(nil :stationarity))
      (verdict-line "the dual with the wrong sign" (change-entry certificate :duals 'cap 1)
                    '(nil :dual-sign))
      (verdict-line "the dual doubled" (change-entry certificate :duals 'cap -2)
                    '(nil :stationarity))
      (verdict-line "no duals" (list :optimal :values (getf (rest certificate) :values) :duals '())
                    '(nil :stationarity)))
    (out "In a quadratic problem the gradient moves with the point: (4, 2) is on the~%~
          same row and is refused for its gradient, not for a gap.~%"))
  (let* ((problem (valley '()))
         (solution (solve problem :backend (qp)))
         (certificate (solution-certificate solution))
         (quadratic (nth-value 3 (problem-objective-terms problem))))
    (out "~%Without the cap the same objective falls for ever along x = y, where it has~%~
          no curvature. Unbounded is an answer, with a point and a ray:~%")
    (out "  status     ~s~%" (solution-status solution))
    (show-data certificate)
    (check (solution-status solution) :unbounded "the valley without its cap")
    (check (solution-status (solve problem :backend (reference))) :unbounded
           "the valley without its cap: reference backend")
    (flet ((ray-line (label copy expected)
             (multiple-value-bind (sum text) (curvature quadratic (getf (rest copy) :ray))
               (let ((result (verdict problem copy)))
                 (out "  ~28a curvature ~a = ~a => ~{~s~^, ~}~%" label text sum result)
                 (check result expected label)))))
      (out "~%The ray must keep every row, improve the objective and have no curvature,~%~
            the sum of q_xy d_x d_y over the quadratic part ~(~s~):~%"
           quadratic)
      (ray-line "the backend's ray" certificate '(t))
      (ray-line "the ray (2, 1), downhill too" (change-entry certificate :ray 'x 2)
                '(nil :not-improving)))
    (out "  the same certificate against the problem with the cap => ~{~s~^, ~}~%"
         (check (verdict (valley) certificate) '(nil :not-a-ray) "ray against the capped problem"))))

;;; 12. Squared against absolute levels --------------------------------------

(defun share-problem (violation &optional (weights '(1 1 1)))
  "Three panels in a width of 340; each would like to be 150 wide (:weak,
with WEIGHTS): 110 too many."
  (make-problem
   :variables '((a :lower 0) (b :lower 0) (c :lower 0))
   :constraints `((:constraint width (= (+ a b c) 340))
                  ,@(loop for name in '(a b c)
                          for id in '(a-150 b-150 c-150)
                          for weight in weights
                          collect `(:constraint ,id (= ,name 150)
                                                :strength ,(if (= weight 1) :weak `(:weak ,weight)))))
   :violation violation))

(defun form-problem (violation)
  "A form of three rows, a label and a field each, 340 wide. Required: row
1's label is at most 90 wide, row 3's at least 120. :MEDIUM: the labels are
aligned. :WEAK: a label would like 100 and a field 250."
  (make-problem
   :variables '(label-1 field-1 label-2 field-2 label-3 field-3)
   :constraints
   `(,@(loop for i from 1 to 3
             collect `(:constraint ,(row-id 'row i) (= (+ ,(row-id 'label i) ,(row-id 'field i)) 340)))
     (:constraint short-1 (<= label-1 90))
     (:constraint long-3 (>= label-3 120))
     (:constraint align-12 (= label-1 label-2) :strength :medium)
     (:constraint align-23 (= label-2 label-3) :strength :medium)
     ,@(loop for i from 1 to 3
             collect `(:constraint ,(row-id 'label-100 i) (= ,(row-id 'label i) 100) :strength :weak)
             collect `(:constraint ,(row-id 'field-250 i) (= ,(row-id 'field i) 250) :strength :weak)))
   :violation violation))

(defun show-soft (label solution)
  "Print the values, violations and totals of SOLUTION. Returns the totals."
  (let ((totals (totals (solution-problem solution) (solution-values solution))))
    (out "  ~30a ~a~%  ~30a violations ~(~s~)~%  ~30a totals ~s~@[, objective ~s~]~%"
         label (pairs (solution-values solution))
         "" (solution-violations solution)
         "" totals (solution-objective solution))
    totals))

(defun demo-squared-levels ()
  (out "Share the space: three panels in a width of 340, and each would like to be~%~
        150 wide (:weak). That is 110 too many. MAKE-PROBLEM takes :VIOLATION, and~%~
        PROBLEM-FORM ends with it:~%")
  (show-data (problem-form (share-problem :squared)))
  (out "~%With :VIOLATION :ABSOLUTE (or none: what 0.2.0 does) the total of a level is~%~
        the sum of its errors. Every split of the 110 costs the same, and a simplex~%~
        method answers at a corner: the whole error on one row. Which row is the~%~
        backend's business.~%")
  (let ((problem (share-problem :absolute)))
    (loop for (label backend) in `(("simplex, by stages" ,(simplex))
                                   ("cassowary, natively" ,(cassowary))
                                   ("qp, by stages" ,(qp)))
          do (let ((solution (solve problem :backend backend)))
               (check (show-soft label solution) '(0 0 110) (format nil "absolute share, ~a" label))
               (check (length (solution-violations solution)) 1
                      (format nil "absolute share, ~a: one row has the error" label))))
    (out "  PROBLEM-VIOLATION ~s~%  PROBLEM-REQUIREMENTS ~s: any :linear backend, by stages or natively.~%"
         (problem-violation problem) (problem-requirements problem))
    (check (problem-requirements problem) '(:linear :strengths) "requirements, absolute share"))
  (out "~%With :SQUARED the total is the sum of the squared errors. The error is spread~%~
        evenly, and the violations are the same at every optimal point:~%")
  (let* ((problem (share-problem :squared))
         (solution (solve problem :backend (qp))))
    (check (show-soft "qp, by stages" solution) '(0 0 12100/3) "squared share: totals")
    (check (solution-violations solution) '((a-150 . 110/3) (b-150 . 110/3) (c-150 . 110/3))
           "squared share: violations")
    (check (solution-violations (reference-agrees problem solution "squared share"))
           (solution-violations solution) "squared share: reference violations")
    (out "  SOLUTION-VIOLATIONS are the plain amounts, 110/3 a row; PROBLEM-VIOLATION-TOTALS~%")
    (out "  follows the kind of the level: 3 x (110/3)^2 = 12100/3.~%")
    (out "  PROBLEM-VIOLATION ~s~%  PROBLEM-REQUIREMENTS ~s~%"
         (problem-violation problem) (problem-requirements problem))
    (check (problem-violation problem) '((:strong . :squared) (:medium . :squared) (:weak . :squared))
           "problem-violation, squared")
    (check (problem-requirements problem) '(:linear :strengths :quadratic) "requirements, squared share")
    (out "The qp backend declares ~s:~%~
          neither :STRENGTHS nor :LEX. SOLVE runs it by the protocol's stages, and the~%~
          stage of a squared level is a quadratic problem. The reference backend,~%~
          through the same stages, gives the same violations row by row. An answer~%~
          with strengths has no duals and no certificate, as in 0.2.0.~%"
         (backend-capabilities (qp)))
    (check (list (solution-duals solution) (solution-certificate solution)) '(nil nil)
           "squared share: no duals, no certificate"))
  (out "~%With the weights 1, 2 and 3 the errors are in proportion 1/w:~%")
  (let* ((problem (share-problem :squared '(1 2 3)))
         (solution (solve problem :backend (qp)))
         (violations (solution-violations solution)))
    (show-soft "qp, by stages" solution)
    (check violations '((a-150 . 60) (b-150 . 30) (c-150 . 20)) "weighted share: violations")
    (reference-agrees problem solution "weighted share")
    (out "  weight x error is the same on every row: ~{~a~^, ~}.~%"
         (loop for (nil . amount) in violations for weight in '(1 2 3) collect (* weight amount))))
  (out "~%A kind per level. A form of three rows, a label and a field each in a width~%~
        of 340. Required: row 1's label is at most 90 wide, row 3's at least 120.~%~
        :MEDIUM: the labels are aligned. :WEAK: every label would like 100 and every~%~
        field 250. With :VIOLATION ((:WEAK :SQUARED)):~%")
  (show-data (problem-form (form-problem '((:weak :squared)))))
  (out "~%")
  (flet ((labels-of (solution)
           (loop for name in '(label-1 label-2 label-3)
                 collect (cdr (assoc name (solution-values solution)))))
         (alignment (solution)
           (loop for id in '(align-12 align-23)
                 collect (or (cdr (assoc id (solution-violations solution))) 0))))
    (loop for (violation label backend widths misaligned totals requirements)
            in `((nil "NIL, simplex by stages" ,(simplex) (90 90 120) (0 30) (0 30 70) (:linear :strengths))
                 (nil "NIL, cassowary natively" ,(cassowary) (90 90 120) (0 30) (0 30 70) (:linear :strengths))
                 (((:weak :squared)) "((:WEAK :SQUARED)), qp by stages" ,(qp)
                  (90 95 120) (5 25) (0 30 1450) (:linear :strengths :quadratic))
                 (:squared ":SQUARED, qp by stages" ,(qp)
                  (90 105 120) (15 15) (0 450 1650) (:linear :strengths :quadratic)))
          do (let* ((problem (form-problem violation))
                    (solution (solve problem :backend backend)))
               (out "  ~33a labels ~{~a~^, ~}; misaligned by ~{~a~^ and ~}; totals ~s~%  ~33a ~s~%"
                    label (labels-of solution) (alignment solution)
                    (totals problem (solution-values solution))
                    "" (problem-requirements problem))
               (check (list (labels-of solution) (alignment solution)
                            (totals problem (solution-values solution)))
                      (list widths misaligned totals)
                      (format nil "the form, ~a" label))
               (check (problem-requirements problem) requirements
                      (format nil "requirements of the form, ~a" label)))))
  (out "The labels of rows 1 and 3 are 30 apart whatever is done. Absolute alignment~%~
        does not mind where row 2's label is between them, so the weak level decides.~%~
        All absolute: one clean break, rows 1 and 2 aligned. Weak squared: 95, half~%~
        way between the label's wish (100) and the field's (a label of 90); the~%~
        alignment total is still 30. Squared at every level: the misalignment itself~%~
        is spread, 15 and 15, and nothing is left for the weak level to decide.~%~
        PROBLEM-VIOLATION of the mixed one: ~s.~%~
        (The expected values here are worked out by hand: the reference backend~%~
        needs seconds for six variables with error variables.)~%"
       (problem-violation (form-problem '((:weak :squared)))))
  (let* ((objective '(:lex (:minimize (square (- (+ x y) 10)))
                      (:minimize (+ (square x) (* 2 (square y))))))
         (problem (make-problem :variables '(x y) :objective objective))
         (solution (solve problem :backend (qp))))
    (out "~%A :LEX objective with quadratic members:~%  ~(~s~)~%" objective)
    (show-soft "qp, by stages" solution)
    (out "  PROBLEM-REQUIREMENTS ~s~%" (problem-requirements problem))
    (check (solution-values solution) '((x . 20/3) (y . 10/3)) "quadratic :lex: values")
    (check (solution-objective solution) '(0 200/3) "quadratic :lex: objectives")
    (check (problem-requirements problem) '(:linear :lex :quadratic) "requirements, quadratic :lex")
    (reference-agrees problem solution "quadratic :lex")
    (out "The first objective is 0 on the whole line x + y = 10 (its quadratic part is~%~
          singular); the second picks the point on it. A quadratic stage is held at~%~
          its optimum by linear rows, so the stage after it is no harder.~%")))

;;; 13. The layout with squared wishes ---------------------------------------

(defun squared-layout-problem (width &optional (violation '((:weak :squared))))
  "LAYOUT-PROBLEM of section 8 with one more weak wish, main would like to be
600 wide, and VIOLATION."
  (let ((form (problem-form (layout-problem width))))
    (make-problem
     :variables (getf (rest form) :variables)
     :constraints (append (getf (rest form) :constraints)
                          '((:constraint main-600 (= main.width 600) :strength :weak)))
     :violation violation)))

(defun widths-of (session panels)
  (loop for panel in panels collect (session-value session (part panel 'width))))

(defun show-two-layouts (squared absolute panels label expected)
  "UPDATE both sessions; print the delta and the row of SQUARED, then the row
of ABSOLUTE. EXPECTED is the widths of SQUARED, worked out by hand, or a
status."
  (multiple-value-bind (delta status) (update squared)
    (let ((absolute-status (nth-value 1 (update absolute))))
      (out "~a~%  => ~s, delta ~s~%     ~a~%     ~a  absolute: ~s~%"
           label status delta (strip squared panels) (strip absolute panels) absolute-status)
      (check absolute-status status (format nil "~a: both sessions, status" label))
      (against-fresh-solve absolute (format nil "~a, absolute" label))
      (cond ((eq status :optimal)
             (let* ((problem (session-problem squared))
                    (violations (problem-violations problem (session-values squared))))
               (out "     violations ~s~%                absolute: ~s~%"
                    violations
                    (problem-violations (session-problem absolute) (session-values absolute)))
               (check (widths-of squared panels) expected (format nil "~a: widths" label))
               (check (problem-satisfied-p problem (session-values squared)) t
                      (format nil "~a: required rows hold" label))
               ;; The violations of a squared level are the same at every optimum.
               (check (solution-violations (solve problem :backend (qp))) violations
                      (format nil "~a: a one-shot solve" label))))
            (t (check status expected (format nil "~a: status" label))))
      (values delta status))))

(defun demo-squared-layout ()
  (let* ((panels '(nav main side))
         (squared (make-session (squared-layout-problem 1200) :backend (qp)))
         (absolute (make-session (squared-layout-problem 1200 nil) :backend (cassowary)))
         (before '()))
    (out "The layout of section 8 with one more wish, main would like to be 600 wide~%~
          (:WEAK), so that three weak wishes compete for the window, and with~%~
          :VIOLATION ((:WEAK :SQUARED)): the alignment level (:MEDIUM, nav and side~%~
          equally wide) stays absolute, the sharing is squared.~%~
          The qp backend has no :SESSIONS: MAKE-SESSION gives the protocol's re-solving~%~
          session, and each UPDATE is a SOLVE of SESSION-PROBLEM by stages.~%")
    (out "  SESSION-BACKEND is a ~s; requirements ~s~%  SESSION-PROBLEM ends with ~{~s~^ ~}~%"
         (type-of (session-backend squared))
         (problem-requirements (session-problem squared))
         (last (problem-form (session-problem squared)) 2))
    (check (last (problem-form (session-problem squared)) 2) '(:violation ((:weak :squared)))
           "session-problem keeps the violation")
    (out "Under each row, the same layout with absolute wishes on a Cassowary session:~%~
          a different problem, drawn for the contrast. The row is ~d columns for a~%~
          width of ~d.~%~%"
         *strip-columns* *strip-window*)
    (show-two-layouts squared absolute panels "window 1200: the first update" '(824/3 1904/3 824/3))
    (loop for (width expected) in '((1000 (208 568 208)) (790 (138 498 138)) (700 (120 444 120)))
          do (set-window squared width)
             (set-window absolute width)
             (show-two-layouts squared absolute panels (format nil "window ~d" width) expected))
    (out "Squared: the three wishes are off by the same amount (104/3 at 1200, 32 at~%~
          1000, 102 at 790) until a required minimum is met: at 700 nav and side stop~%~
          at 120 and main gives the rest. Absolute: the errors add up to the same~%~
          total wherever they sit, and the backend puts them on as few wishes as it~%~
          can.~%")
    (out "~%-- A window of 600 is too narrow for the required minimums.~%")
    (set-window squared 600)
    (set-window absolute 600)
    (show-two-layouts squared absolute panels "window 600" :infeasible)
    (let ((core (session-infeasible-core squared)))
      (out "The values are kept. SESSION-INFEASIBLE-CORE on the re-solving session:~%  ~s~%" core)
      (check (sort (mapcar #'symbol-name core) #'string<)
             (sort (mapcar #'symbol-name (session-infeasible-core absolute)) #'string<)
             "window 600: the same core on both sessions"))
    (set-window squared 1000)
    (set-window absolute 1000)
    (show-two-layouts squared absolute panels "window 1000: the session answers again" '(208 568 208))
    (setf before (widths-of absolute panels))
    (out "~%-- The divider is dragged: MAIN.LEFT is an edit variable at :STRONG, an~%~
          absolute level. The wish is a row of that level.~%")
    (add-edit-variable squared 'main.left)
    (add-edit-variable absolute 'main.left)
    (loop for (position expected) in '((280 (272 440 272)) (400 (392 400 192)))
          do (suggest-value squared 'main.left position)
             (suggest-value absolute 'main.left position)
             (show-two-layouts squared absolute panels (format nil "pointer at ~d" position) expected))
    (out "At 280 the pointer (:strong) and the equal sides (:medium) fix every width,~%~
          and at 400 main is at its minimum: nothing is left to the weak level, and~%~
          the two layouts are the same.~%")
    (remove-edit-variable squared 'main.left)
    (remove-edit-variable absolute 'main.left)
    (show-two-layouts squared absolute panels "The drag ends (REMOVE-EDIT-VARIABLE)" '(208 568 208))
    (let ((after (widths-of absolute panels)))
      (out "The squared layout at 1000 is ~{~a~^, ~} before and after the drag: the violations~%~
            of a squared level are determined by the problem. The absolute one was~%~
            ~{~a~^, ~} before and is ~{~a~^, ~} after~:[: the same.~;: another optimum with the~%~
            same totals, ~s.~]~%"
           (widths-of squared panels) before after (not (equal before after))
           (totals (session-problem absolute) (session-values absolute))))))

;;; 14. Conditions and restarts ----------------------------------------------

(defun offered (condition)
  "The names of the protocol's restarts offered for CONDITION."
  (loop for name in '(use-backend use-value)
        when (find-restart name condition) collect name))

(defun demo-quadratic-conditions ()
  (let* ((box '((:constraint low-x (>= x 1)) (:constraint low-y (>= y 1))
                (:constraint high-x (<= x 4)) (:constraint high-y (<= y 4))))
         (saddle (make-problem :variables '(x y) :constraints box
                               :objective '(:minimize (* x y))))
         (bowl (make-problem :variables '(x y) :constraints box
                             :objective '(:minimize (+ (* x y) (square x) (square y)))))
         (quadratic (nth-value 3 (problem-objective-terms saddle))))
    (out "An objective that is not convex is still a problem: it is made, printed and~%~
          read. (:minimize (* x y)) on 1 <= x, y <= 4:~%")
    (out "  PROBLEM-REQUIREMENTS ~s~%" (problem-requirements saddle))
    (check (problem-requirements saddle) '(:linear :quadratic :nonconvex) "requirements, not convex")
    (check (problem-form (read-problem (problem-form saddle))) (problem-form saddle)
           "a non-convex problem reads back")
    (multiple-value-bind (convex index direction) (problem-convex-p saddle)
      (multiple-value-bind (sum text) (curvature quadratic direction)
        (out "  PROBLEM-CONVEX-P => ~s, ~s, ~s~%" convex index direction)
        (out "  The direction is a witness anyone can check by one sum over the quadratic~%")
        (out "  part ~(~s~): ~a = ~a, negative under :minimize.~%" quadratic text sum)
        (check (list convex index) '(nil 0) "problem-convex-p")
        (check (minusp sum) t "the witness direction has the wrong sign")))
    (check (multiple-value-list (problem-convex-p bowl)) '(t) "the replacement is convex")
    (out "~%SOLVE refuses it before the backend runs, with OPTIMIZE-NON-CONVEX, an~%~
          OPTIMIZE-UNSUPPORTED:~%")
    (let* ((seen '())
           (solution (handler-bind ((optimize-non-convex
                                      (lambda (c)
                                        (push (list (typep c 'optimize-unsupported)
                                                    (optimize-unsupported-missing c)
                                                    (optimize-non-convex-objective c)
                                                    (optimize-non-convex-direction c)
                                                    (offered c)
                                                    (princ-to-string c))
                                              seen)
                                        (use-value bowl c))))
                       (solve saddle :backend (qp)))))
      (destructuring-bind (unsupported missing index direction restarts report) (first seen)
        (out "  ~a~%" report)
        (out "  missing ~s, objective ~s, direction ~s~%  restarts offered: ~{~s~^, ~}~%"
             missing index direction restarts)
        (check (list unsupported missing index restarts) '(t (:nonconvex) 0 (use-backend use-value))
               "optimize-non-convex")
        (check direction (nth-value 2 (problem-convex-p saddle)) "the condition's direction"))
      (out "The handler called USE-VALUE with a convex problem, x y + x^2 + y^2 on the~%~
            same box; SOLVE went on with it, and the answer is a solution of that one:~%")
      (show-solution solution)
      (check (length seen) 1 "non-convex signalled once")
      (check (solution-values solution) '((x . 1) (y . 1)) "use-value: the replacement's optimum")
      (check (eq (solution-problem solution) bowl) t "use-value: a solution of the replacement")
      (check (verdict bowl (solution-certificate solution)) '(t) "use-value: certificate"))
    (out "  CHECK-CERTIFICATE of an :optimal claim against the non-convex problem => ~{~s~^, ~}~%"
         (check (verdict saddle '(:optimal :values ((x . 1) (y . 1)) :duals ((low-x . 1) (low-y . 1))))
                '(nil :unsupported) "a claim about a non-convex problem")))
  (out "~%A problem that requires :QUADRATIC, on a backend without it, is refused and~%~
        never approximated. USE-BACKEND supplies a backend that has it:~%")
  (loop for (label backend problem expected)
          in `(("the fit, simplex" ,(simplex) ,(line-fit) ((intercept . 9/10) (slope . 9/10)))
               ("the squared share, simplex" ,(simplex) ,(share-problem :squared)
                ((a . 340/3) (b . 340/3) (c . 340/3)))
               ("the squared share, cassowary" ,(cassowary) ,(share-problem :squared)
                ((a . 340/3) (b . 340/3) (c . 340/3))))
        do (let* ((signalled '())
                  (solution (handler-bind ((optimize-unsupported
                                             (lambda (c)
                                               (push (optimize-unsupported-missing c) signalled)
                                               (use-backend (qp) c))))
                              (solve problem :backend backend))))
             (out "  ~29a OPTIMIZE-UNSUPPORTED, missing ~s; USE-BACKEND with a qp-backend~%  ~29a => ~s, ~a~%"
                  label (first signalled) "" (solution-status solution) (pairs (solution-values solution)))
             (check signalled '((:quadratic)) (format nil "~a: missing" label))
             (check (solution-values solution) expected (format nil "~a: after use-backend" label))))
  (out "~%MAKE-SESSION is refused the same way. The Cassowary backend has sessions of~%~
        its own and a linear tableau:~%")
  (let* ((signalled '())
         (session (handler-bind ((optimize-unsupported
                                   (lambda (c)
                                     (push (list (optimize-unsupported-missing c) (offered c)) signalled)
                                     (use-backend (qp) c))))
                    (make-session (share-problem :squared) :backend (cassowary)))))
    (out "  MAKE-SESSION signalled OPTIMIZE-UNSUPPORTED, missing ~s, restarts offered ~s;~%"
         (first (first signalled)) (second (first signalled)))
    (out "  after USE-BACKEND, SESSION-BACKEND is a ~s and UPDATE => ~s~%"
         (type-of (session-backend session)) (nth-value 1 (update session)))
    (check signalled '(((:quadratic) (use-backend))) "make-session: missing :quadratic")
    (check (session-values session) '((a . 340/3) (b . 340/3) (c . 340/3))
           "make-session after use-backend"))
  (let* ((session (make-session (make-problem :variables '(x)
                                              :constraints '((:constraint cap (<= x 10)))
                                              :violation '((:weak :squared)))
                                :backend (cassowary)))
         (before (problem-form (session-problem session))))
    (out "A squared level with no soft row requires nothing: ~s, and~%~
          the Cassowary session is made. The change that would make :QUADRATIC required~%~
          is refused, and the session stays as it was:~%"
         (problem-requirements (session-problem session)))
    (handler-case (progn (add-edit-variable session 'x :weak)
                         (check :no-error :unsupported "an edit variable at a squared level"))
      (optimize-unsupported (c)
        (out "  (add-edit-variable session 'x :weak)~%    OPTIMIZE-UNSUPPORTED, missing ~s~%"
             (optimize-unsupported-missing c))
        (check (optimize-unsupported-missing c) '(:quadratic) "add-edit-variable: missing")))
    (check (list (problem-form (session-problem session)) (session-edit-variables session))
           (list before '()) "the session is unchanged")
    (add-edit-variable session 'x :strong)
    (suggest-value session 'x 4)
    (out "  (add-edit-variable session 'x :strong), an absolute level: UPDATE => ~s~%"
         (check (multiple-value-list (update session)) '(((x nil 4)) :optimal)
                "an edit variable at an absolute level")))
  (out "~%The degree of an objective is at most 2, read off the form:~%")
  (dolist (objective '((:minimize (square (square x)))
                       (:minimize (* x y (- x x)))
                       (:minimize (expt x 2))))
    (handler-case (progn (make-problem :variables '(x y) :objective objective)
                         (check :no-error :syntax-error (format nil "~s refused" objective)))
      (optimize-syntax-error (c)
        (out "  ~s~%    OPTIMIZE-SYNTAX-ERROR: form ~s, ~a~%"
             objective (optimize-syntax-error-form c) (optimize-syntax-error-reason c))
        (check (typep c 'optimize-error) t (format nil "~s refused" objective)))))
  (out "A quadratic term in a constraint is refused too, unless it cancels:~%")
  (handler-case (progn (make-problem :variables '(x y) :constraints '((<= (* x y) (* y x))))
                       (check :no-error :syntax-error "a quadratic row refused"))
    (optimize-syntax-error (c)
      (out "  (<= (* x y) (* y x))~%    OPTIMIZE-SYNTAX-ERROR: form ~s, ~a~%"
           (optimize-syntax-error-form c) (optimize-syntax-error-reason c))))
  (let ((rows (problem-rows (make-problem :variables '(x y)
                                          :constraints '((:constraint r (<= (- (square x) (* x x) y) 1)))))))
    (out "  (<= (- (square x) (* x x) y) 1) is the row ~s~%" (first rows))
    (check (first rows) '(r <= ((y . -1)) 1) "quadratic terms that cancel leave a row"))
  (out "~%A budget counts passes of the backend's main loop. Unhandled, the answer is a~%~
        :BUDGET solution; a handler may allow more with STORE-VALUE.~%")
  (let ((problem (nearest-in-triangle))
        (backend (qp)))
    (let ((short (solve problem :backend backend :budget 1)))
      (out "  :budget 1 => ~s, values ~s, ~s~%"
           (solution-status short) (solution-values short) (qp:qp-backend-statistics backend))
      (check (solution-status short) :budget "qp budget 1"))
    (let* ((reports '())
           (solution (handler-bind ((optimize-budget-exceeded
                                      (lambda (c)
                                        (push (optimize-budget-exceeded-budget c) reports)
                                        (store-value 100 c))))
                       (solve problem :backend backend :budget 1))))
      (out "  :budget 1 with a handler that calls (STORE-VALUE 100): reported ~s,~%" (reverse reports))
      (out "  then ~s, ~a, ~s~%"
           (solution-status solution) (pairs (solution-values solution))
           (qp:qp-backend-statistics backend))
      (check (solution-values solution) '((x . 2) (y . 1)) "qp store-value result")
      (check (length reports) 1 "qp budget reported once"))))

;;; 15. Times ------------------------------------------------------------------

(defparameter *share-sizes* '(3 10 30 100 200 300)
  "Panels in the rows of the timing tables.")
(defparameter *slow-solve* 3
  "Seconds for one solve beyond which larger rows are not run.")
(defparameter *qp-moves* 10)
(defparameter *share-cassowary-moves* 100)
(defparameter *share-minimum* 75
  "The required minimum width of a panel in the timing rows.")

(defun share-width (index)
  (intern (format nil "W~d" index) '#:harness-demos-optimize))

(defun share-weight (index)
  (1+ (mod index 3)))

(defun share-wish (index)
  (+ 80 (* 20 (mod index 5))))

(defun fill-constraint (count width)
  "The COUNT panels fill WIDTH."
  `(:constraint fill (= (+ ,@(loop for i below count collect (share-width i))) ,width)))

(defun share-required (count width)
  (cons (fill-constraint count width)
        (loop for i below count
              collect `(:constraint ,(row-id 'min i) (>= ,(share-width i) ,*share-minimum*)))))

(defun share-row (count violation &optional (width (* 100 count)))
  "COUNT panels share WIDTH (100 a panel). Required: they fill it, and a
minimum of 75 each. :WEAK: a preferred width each, 80 to 160, with the
weights 1, 2, 3. The wishes add up to more than the width."
  (make-problem
   :variables (loop for i below count collect (share-width i))
   :constraints (append (share-required count width)
                        (loop for i below count
                              collect `(:constraint ,(row-id 'prefer i)
                                                    (= ,(share-width i) ,(share-wish i))
                                                    :strength (:weak ,(share-weight i)))))
   :violation violation))

(defun share-row-as-objective (count &optional (width (* 100 count)))
  "(share-row COUNT :squared) written as one quadratic objective: the same
required rows, and the total of the weak level to minimise."
  (make-problem
   :variables (loop for i below count collect (share-width i))
   :constraints (share-required count width)
   :objective `(:minimize (+ ,@(loop for i below count
                                     collect `(* ,(share-weight i)
                                                 (square (- ,(share-width i) ,(share-wish i)))))))))

(defun share-row-certificate (values)
  "A KKT certificate made by hand for VALUES in SHARE-ROW-AS-OBJECTIVE. The
gradient is 2 w (x - wish) per panel; FILL has the least of them as its dual
and a minimum has what its panel's gradient is above that."
  (let* ((g (loop for (nil . x) in values
                  for i from 0
                  collect (* 2 (share-weight i) (- x (share-wish i)))))
         (fill (reduce #'min g)))
    `(:optimal :values ,values
               :duals (,@(unless (zerop fill) `((fill . ,fill)))
                       ,@(loop for gi in g
                               for i from 0
                               unless (= gi fill) collect (cons (row-id 'min i) (- gi fill)))))))

(defun share-proved-p (count values &optional (width (* 100 count)))
  "True when CHECK-CERTIFICATE accepts the certificate made by hand for
VALUES: a proof, without a backend, that they are optimal."
  (values (check-certificate (share-row-as-objective count width)
                             (share-row-certificate values))))

(defun resize (session count widths)
  "One new required width and one UPDATE per element of WIDTHS. Returns the
number of updates that were not :OPTIMAL."
  (loop for width in widths
        do (remove-constraint session 'fill)
           (add-constraint session (fill-constraint count width))
        count (not (eq (nth-value 1 (update session)) :optimal))))

(defun share-moves (count backend violation moves)
  "A session on BACKEND for (share-row COUNT VIOLATION): the first update,
then MOVES new widths. Returns the session, the seconds of the first update,
the seconds per move and the last width."
  (let* ((session (make-session (share-row count violation) :backend backend))
         (first-seconds (timed (update session)))
         (widths (pointer-path (* 100 count) moves)))
    (multiple-value-bind (seconds failed) (timed (resize session count widths))
      (check failed 0 (format nil "~d panels: moves on a ~(~a~)" count (type-of backend)))
      (values session first-seconds (/ seconds moves) (first (last widths))))))

(defun nearest-problem (variables constraints)
  "The region of (generated-problem VARIABLES VARIABLES CONSTRAINTS) of
section 6, and the point of it nearest to a point outside the box."
  (let* ((form (problem-form (generated-problem variables variables constraints)))
         (specs (getf (rest form) :variables)))
    (make-problem
     :variables specs
     :constraints (getf (rest form) :constraints)
     :objective `(:minimize (+ ,@(loop for (name) in specs
                                       for j from 0
                                       collect `(square (- ,name ,(- (* 4 (mod (* 7 j) 5)) 3)))))))))

(defun demo-quadratic-times ()
  (out "Share a width among N panels, the least-squares layout case: the panels fill~%~
        100 a panel (required), each is at least ~d wide (required), and each has a~%~
        preferred width of 80 to 160 with a weight of 1, 2 or 3 (:WEAK). The wishes~%~
        add up to more than the width.~%~%~
        Left: :VIOLATION :SQUARED, one SOLVE on the qp backend, by the protocol's~%~
        stages. Right: the same rows with absolute wishes on the simplex backend~%~
        (stages) and the Cassowary backend (natively). Squared and absolute are~%~
        different problems with different answers: what is compared is the cost of~%~
        an exact answer, not the answers.~%~%"
       *share-minimum*)
  (out "                       | squared, qp by stages                                      | absolute~%")
  (out "  panels   req   weak  | solve     iterations  phase-1  phase-2  at min  proved     | simplex   cassowary~%")
  (let ((stopped nil)
        (measured '()))
    (dolist (count *share-sizes*)
      (if stopped
          (out "  ~6d  not run: the solve at ~d panels took more than ~d s~%" count stopped *slow-solve*)
          (let* ((backend (qp))
                 (problem (share-row count :squared))
                 (linear (share-row count :absolute)))
            (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
              (let* ((statistics (qp:qp-backend-statistics backend))
                     (values (solution-values solution))
                     (proved (and values (share-proved-p count values))))
                (multiple-value-bind (simplex-seconds by-stages) (timed (solve linear :backend (simplex)))
                  (multiple-value-bind (cassowary-seconds native) (timed (solve linear :backend (cassowary)))
                    (out "  ~6d  ~4d  ~5d  | ~9a ~10d  ~7d  ~7d  ~6d  ~:[NO ~;yes~]        | ~9a ~a~%"
                         count (length (problem-rows problem)) (length (problem-soft-rows problem))
                         (ms-figure seconds) (getf statistics :iterations)
                         (getf statistics :phase-1) (getf statistics :phase-2)
                         (count *share-minimum* values :key #'cdr) proved
                         (ms-figure simplex-seconds) (ms-figure cassowary-seconds))
                    (check (solution-status solution) :optimal (format nil "~d panels: squared share" count))
                    (check proved t (format nil "~d panels: squared share proved optimal" count))
                    (check (subseq (answer-summary native) 0 2) (subseq (answer-summary by-stages) 0 2)
                           (format nil "~d panels: absolute share, both backends" count))))
                (push (list count seconds) measured)
                (when (> seconds *slow-solve*)
                  (setf stopped count)))))))
    (out "~%Times are in ms, one run each. \"iterations\", \"phase-1\" and \"phase-2\" are~%~
          QP-BACKEND-STATISTICS after the solve: those of the last stage, the squared~%~
          level. \"at min\": panels at their required minimum in the answer. \"proved\":~%~
          an answer by stages has no certificate, so the demo writes the same problem~%~
          as one quadratic objective, makes the KKT certificate from the values by hand~%~
          (the gradient 2 w (x - wish) per panel) and CHECK-CERTIFICATE accepts it.~%")
    (if stopped
        (out "The qp backend is exact and dense, with no factor updates: at ~d panels one~%~
              solve took more than ~d s, so the larger rows were not run.~%"
             stopped *slow-solve*)
        (out "No solve took more than ~d s, so no size was left out.~%" *slow-solve*))
    (out "~%A resized window: the required width changes, one REMOVE-CONSTRAINT, one~%~
          ADD-CONSTRAINT and one UPDATE per move, 4 a move as in section 10. Left: a~%~
          re-solving session on the qp backend, squared wishes. Right: a Cassowary~%~
          session, absolute wishes, ~d moves; its pointer move in section 10 is the~%~
          same kind of step.~%~%"
         *share-cassowary-moves*)
    (out "          | qp, re-solving, squared            | cassowary session, absolute |~%")
    (out "  panels  | first     ms/move  moves  proved   | first     ms/move  agree    | times slower~%")
    (loop for (count seconds) in (reverse measured)
          do (if (> seconds *slow-move*)
                 (out "  ~6d  | not run: one solve took more than ~d s~%" count *slow-move*)
                 (let ((moves (max 2 (min *qp-moves* (floor 4 (max seconds 1/1000))))))
                   (multiple-value-bind (session first-seconds per-move width)
                       (share-moves count (qp) :squared moves)
                     (multiple-value-bind (other other-first other-per-move)
                         (share-moves count (cassowary) :absolute *share-cassowary-moves*)
                       (let* ((proved (share-proved-p count (session-values session) width))
                              (problem (session-problem other))
                              (fresh (solve problem :backend (simplex)))
                              (agree (and (eq (session-status other) (solution-status fresh))
                                          (equal (totals problem (session-values other))
                                                 (totals problem (solution-values fresh))))))
                         (out "  ~6d  | ~9a ~7a  ~5d  ~:[NO ~;yes~]      | ~9a ~7a  ~:[NO ~;yes~]      | ~12d~%"
                              count (ms-figure first-seconds) (ms-figure per-move) moves proved
                              (ms-figure other-first) (ms-figure other-per-move) agree
                              (round per-move other-per-move))
                         (check proved t (format nil "~d panels: the last move proved optimal" count))
                         (check agree t (format nil "~d panels: cassowary session and simplex" count))))))))
    (out "~%\"first\" is the first UPDATE. \"proved\": the certificate made by hand for the~%~
          values after the last move. \"agree\": the Cassowary session ends with the~%~
          status and PROBLEM-VIOLATION-TOTALS of a from-scratch solve by the simplex~%~
          backend. The qp session solves the whole problem again at each move; the~%~
          Cassowary session repairs one tableau. A session that keeps a quadratic~%~
          problem between changes is not in this slice.~%"))
  (out "~%A plain convex problem, no levels: the regions of section 6 (every variable in~%~
        [0, 10], rows that hold at a known point) and the point of each nearest to a~%~
        point outside the box, a sum of squares. One SOLVE on the qp backend, then~%~
        CHECK-CERTIFICATE on its KKT certificate.~%~%")
  (out "  variables  constraints  rows  status    iterations  phase-1  phase-2  duals  solve       check~%")
  (loop for (variables constraints) in '((5 5) (10 10) (20 20) (30 40) (40 60) (60 80))
        for problem = (nearest-problem variables constraints)
        for backend = (qp)
        do (multiple-value-bind (seconds solution) (timed (solve problem :backend backend))
             (multiple-value-bind (check-seconds accepted)
                 (timed (check-certificate problem (solution-certificate solution)))
               (let ((statistics (qp:qp-backend-statistics backend)))
                 (out "  ~9d  ~11d  ~4d  ~8s  ~10d  ~7d  ~7d  ~5d  ~10a  ~a~%"
                      variables constraints (length (problem-rows problem))
                      (solution-status solution) (getf statistics :iterations)
                      (getf statistics :phase-1) (getf statistics :phase-2)
                      (length (solution-duals solution))
                      (ms seconds) (ms check-seconds)))
               (check (solution-status solution) :optimal
                      (format nil "nearest point ~dx~d" variables constraints))
               (check accepted t (format nil "nearest point ~dx~d: certificate" variables constraints)))))
  (out "~%The regions are those of the table in section 6; the objectives are not (a~%~
        linear one there, a distance here), so the two tables are not a race.~%")
  (out "The reference backend on the small ones (it enumerates sets of rows):~%")
  (loop for (variables constraints) in '((2 3) (3 3))
        for problem = (nearest-problem variables constraints)
        do (multiple-value-bind (seconds oracle) (timed (solve problem :backend (reference)))
             (let ((solution (solve problem :backend (qp))))
               (out "  ~dx~d: reference ~a, objective ~a; qp objective ~a~%"
                    variables constraints (ms seconds)
                    (solution-objective oracle) (solution-objective solution))
               (check (solution-objective solution) (solution-objective oracle)
                      (format nil "oracle, nearest point ~dx~d" variables constraints) :test #'eql)))))
