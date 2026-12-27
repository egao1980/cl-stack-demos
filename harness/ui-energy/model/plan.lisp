(in-package #:harness-demos-ui-energy/model)

;;;; The plan: which hours the car takes and, when it is allowed, what the battery buys. Both are
;;;; linear problems. Simplex answers exactly, so that a sum in cents is that sum.

(defstruct plan
  "STATUS is :PLANNED, :IMPOSSIBLE (the car then charges at once) or :FULL (there is nothing to do).
DAY is what happens, AT-ONCE the same home with a car that charges when it comes. REACHABLE is what
the charger can give before DEADLINE, EARLIEST the first deadline that works, CORE the conditions
that cannot hold together."
  status deadline day at-once from reachable earliest core)

(defun zeros () (make-array +hours+ :initial-element 0))

(defun variable-name (kind step)
  (intern (format nil "~a-~d" kind step) '#:harness-demos-ui-energy/model))

(defun solution-vector (kind steps solution)
  (let ((vector (zeros)))
    (dolist (step steps vector)
      (setf (aref vector step) (opt:solution-value solution (variable-name kind step))))))

(defun total (kind steps)
  `(+ 0 ,@(loop for step in steps collect (variable-name kind step))))

(defun hours-between (from end)
  (loop for step from from below end collect step))

(defun at-once (from need)
  "The car charges with full power from FROM, or from when it comes, until it has NEED."
  (let ((car (zeros)))
    (loop for step from (max from +car-arrives+) below +hours+
          while (plusp need)
          do (decf need (setf (aref car step) (min need +car-power+))))
    car))

(defun cheapest-hours (idle hours need)
  "The hours of HOURS in which the car gets NEED for the least money. What the house and the battery
of the day IDLE would sell costs only what the grid would have paid. -> the car's vector, or NIL and
what cannot hold together"
  (let* ((problem
           (opt:make-problem
            :variables (loop for step in hours
                             collect `(,(variable-name 'car step) :lower 0 :upper ,+car-power+)
                             collect `(,(variable-name 'own step) :lower 0
                                                                  :upper ,(hour-sell (aref idle step))))
            :constraints `((:constraint full (= ,(total 'car hours) ,need))
                           ,@(loop for step in hours
                                   collect `(<= ,(variable-name 'own step) ,(variable-name 'car step))))
            :objective `(:minimize
                         (+ 0 ,@(loop for step in hours
                                      collect `(* ,(price step) ,(variable-name 'car step))
                                      collect `(* ,(- +feed-in+ (price step)) ,(variable-name 'own step)))))))
         (solution (opt:solve problem)))
    (ecase (opt:solution-status solution)
      (:optimal (solution-vector 'car hours solution))
      (:infeasible (values nil (opt:infeasible-core problem))))))

(defun with-grid-battery (past day hours need)
  "DAY from the end of PAST on with a battery that may also buy: it and the car, which gets NEED in
HOURS, together for the least money. The battery ends no emptier than in DAY."
  (let* ((from (length past))
         (steps (hours-between from +hours+))
         (level (levels-before day from))
         (left (- (hour-battery (aref day (1- +hours+))) level)))
    (flet ((name (kind step) (variable-name kind step))
           (stored (step)
             `(+ 0 ,@(loop for earlier in (hours-between from (1+ step))
                           collect `(* ,+battery-kept+ ,(variable-name 'in earlier))
                           collect `(* -1 ,(variable-name 'out earlier)))))
           (car-in (step) (if (member step hours) (variable-name 'car step) 0)))
      (let ((solution
              (opt:solve
               (opt:make-problem
                :variables
                (append (loop for step in hours collect `(,(name 'car step) :lower 0 :upper ,+car-power+))
                        (loop for step in steps
                              collect `(,(name 'in step) :lower 0 :upper ,+battery-power+)
                              collect `(,(name 'out step)
                                        :lower 0
                                        :upper ,(max 0 (min +battery-power+ (- (house-use step) (sun step)))))
                              collect `(,(name 'buy step) :lower 0)))
                :constraints
                `((= ,(total 'car hours) ,need)
                  (>= ,(stored (1- +hours+)) ,left)
                  ,@(loop for step in steps
                          collect `(<= ,(stored step) ,(- +battery-capacity+ level))
                          collect `(>= ,(stored step) ,(- level))
                          collect `(>= ,(name 'buy step)
                                       (+ ,(car-in step) ,(name 'in step) (* -1 ,(name 'out step))
                                          ,(- (house-use step) (sun step))))))
                :objective
                `(:minimize
                  (+ 0 ,@(loop for step in steps
                               collect `(* ,(- (price step) +feed-in+) ,(name 'buy step))
                               collect `(* ,+feed-in+ (+ ,(car-in step) ,(name 'in step)
                                                         (* -1 ,(name 'out step)))))))))))
        (simulate past (solution-vector 'car hours solution)
                  (solution-vector 'in steps solution) (solution-vector 'out steps solution))))))

(defun make-day-plan (past deadline grid-battery)
  "The plan of a day whose hours PAST are over, for a car that is full when the step DEADLINE begins."
  (let* ((from (length past))
         (idle (simulate past (zeros)))
         (need (- +car-capacity+ (nth-value 1 (levels-before idle from))))
         (hours (hours-between (max from +car-arrives+) deadline))
         (soonest (at-once from need))
         (first-day (simulate #() (at-once 0 (- +car-capacity+ +car-start+)))))
    (flet ((plan (status car hours &rest more)
             (let ((day (simulate past car)))
               (apply #'make-plan :status status :deadline deadline :from from :at-once first-day
                                  :day (if grid-battery (with-grid-battery past day hours need) day)
                                  more))))
      (if (zerop need)
          (plan :full (zeros) '())
          (multiple-value-bind (car core) (cheapest-hours idle hours need)
            (if car
                (plan :planned car hours)
                (plan :impossible soonest (loop for step from 0 below +hours+
                                                when (plusp (aref soonest step)) collect step)
                      :core core
                      :reachable (* +car-power+ (length hours))
                      :earliest (1+ (position-if #'plusp soonest :from-end t)))))))))
