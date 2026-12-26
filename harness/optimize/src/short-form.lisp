;;;; optimize-protocol 0.9.0: WITH-SOLUTION, a problem, its solve and the
;;;; bindings of its answer in one form. Section 28 of the tour.

(in-package #:harness-demos-optimize)

(defun short-plan (order backend)
  "The workshop's best week with an ORDER for that many pieces, printed.
Returns the desks, the shelves and the profit."
  (with-solution (((desk :lower 0) (shelf :lower 0)) profit)
      (:constraints `((:constraint wood  (<= (+ (* 2 desk) shelf) 45))
                      (:constraint hours (<= (+ desk (* 2 shelf)) 50))
                      (:constraint order (>= (+ desk shelf) ,order)))
       :objective '(:maximize (+ (* 50 desk) (* 40 shelf)))
       :backend backend)
    (declare (type rational desk shelf profit))
    (out "  order ~2d: ~a desks, ~a shelves, profit ~a~%" order desk shelf profit)
    (list desk shelf profit)))

(defun without-order (condition)
  "Handler of OPTIMIZE-NO-VALUES: say what is wrong, then drop the order."
  (let* ((solution (optimize-no-values-solution condition))
         (problem (solution-problem solution))
         (core (infeasible-core problem :backend (simplex)))
         (ids (mapcar #'first (problem-rows problem))))
    (out "  ~a: these cannot hold together: ~{~(~a~)~^, ~}~%"
         (solution-status solution) core)
    (check core '(wood hours order) "core of the order for 35")
    (out "  USE-VALUE with the problem without the order:~%")
    (use-value (restrict-problem problem (remove 'order ids)) condition)))

(defun demo-short-form ()
  (out "One form states the problem, solves it and binds the answer:~2%")
  (out "  (with-solution (((x :lower 0) (y :lower 0) (z :lower 0)) total)
      (:constraints '((<= (+ (* 2 x) y) 8)
                      (<= (+ y z) 7))
       :objective '(:maximize (+ x (* 4 y) (* 3 z))))
    (list x y z total))~%")
  (let ((*optimize-backend* (simplex)))
    (out "  => ~s~%"
         (check (with-solution (((x :lower 0) (y :lower 0) (z :lower 0)) total)
                    (:constraints '((<= (+ (* 2 x) y) 8)
                                    (<= (+ y z) 7))
                     :objective '(:maximize (+ x (* 4 y) (* 3 z))))
                  (list x y z total))
                '(1/2 7 0 57/2) "short form"))
    (out "~%A variable without :LOWER is free. The least x with x >= -5:~%")
    (out "  => ~s~%"
         (check (with-solution ((x)) (:constraints '((>= x -5)) :objective '(:minimize x)) x)
                -5 "a free variable"))
    (out "~%Integer variables, and the solution object for the status and the certificate:~%")
    (with-solution (((desk :kind :integer :lower 0) (shelf :kind :integer :lower 0)) profit s)
        (:constraints '((<= (+ (* 2 desk) shelf) 45) (<= (+ desk (* 2 shelf)) 50))
         :objective '(:maximize (+ (* 50 desk) (* 40 shelf))))
      (check (list desk shelf profit) '(14 17 1380) "whole pieces")
      (out "  ~a desks, ~a shelves, profit ~a, ~s, certificate ~s~%" desk shelf profit
           (solution-status s)
           (check (check-certificate (solution-problem s) (solution-certificate s))
                  t "certificate of the short form"))))
  (out "~%Run-time values in the constraints: an order for at least N pieces.~%")
  (check (short-plan 20 (simplex)) '(40/3 55/3 1400) "order for 20")
  (out "~%An order for 35 is too much. The body does not run; OPTIMIZE-NO-VALUES is~%~
        signalled, and a handler goes on with another problem:~%")
  (check (handler-bind ((optimize-no-values #'without-order))
           (short-plan 35 (simplex)))
         '(40/3 55/3 1400) "after USE-VALUE")
  (out "~%Unhandled it is an error that names the status:~%")
  (handler-case (with-solution ((x)) (:objective '(:maximize x) :backend (simplex)) x)
    (optimize-no-values (condition)
      (out "  ~a~%" (check (solution-status (optimize-no-values-solution condition))
                           :unbounded "unbounded short form")))))
