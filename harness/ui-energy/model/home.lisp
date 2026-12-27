(in-package #:harness-demos-ui-energy/model)

;;;; The state of the home, which is never changed but replaced, and the home, which owns it.

(defconstant +seconds-per-hour+ 1 "How long an hour of the day takes when it is played.")

(defstruct state
  "STEP is the hour that is shown. PLAYING is NIL, :STARTING until the first tick, or (TIME . STEP),
the clock and the step from which it is counted. NOTE says what happened last."
  (version 0) (step 0) playing deadline grid-battery plan suggestion note (next-id 1))

(defstruct suggestion
  "Settings that BY asks for. Nothing of them is in use before a person says yes."
  id by deadline grid-battery plan saving)

(defun first-state ()
  (make-state :deadline 19 :plan (make-day-plan #() 19 nil)))

(defun changed (state &rest changes)
  (let ((new (copy-state state)))
    (loop for (slot value) on changes by #'cddr do (setf (slot-value new slot) value))
    (incf (state-version new))
    new))

(defun past (state)
  (subseq (plan-day (state-plan state)) 0 (state-step state)))

(defun set-plan (state deadline grid-battery note)
  "STATE with these settings from the hour that is shown on. A question about other settings goes."
  (if (and (eql deadline (state-deadline state)) (eq grid-battery (state-grid-battery state)))
      state
      (changed state 'deadline deadline 'grid-battery grid-battery 'suggestion nil 'note note
                     'plan (make-day-plan (past state) deadline grid-battery))))

(defun weigh (state by deadline grid-battery id)
  "A suggestion, or NIL when it saves nothing or gives up the wish."
  (let* ((plan (make-day-plan (past state) deadline grid-battery))
         (saving (- (day-cost (plan-day (state-plan state))) (day-cost (plan-day plan)))))
    (when (and (plusp saving) (not (eq :impossible (plan-status plan))))
      (make-suggestion :id id :by by :deadline deadline :grid-battery grid-battery :plan plan :saving saving))))

(defun suggestion-words (suggestion state)
  (format nil "The ~a suggests: ~:[~*~;the car full by ~a. ~]~:[~;Let the battery also buy power when it is cheap. ~]~
               That saves ~a today."
          (suggestion-by suggestion)
          (/= (suggestion-deadline suggestion) (state-deadline state)) (clock (suggestion-deadline suggestion))
          (and (suggestion-grid-battery suggestion) (not (state-grid-battery state)))
          (money (suggestion-saving suggestion))))

(defun move-to (state step)
  "STATE at STEP. What a waiting suggestion saves is worked out again: the hours that are over cannot
be saved any more."
  (let ((step (max 0 (min step (1- +hours+)))) (waiting (state-suggestion state)))
    (if (= step (state-step state))
        state
        (let ((new (changed state 'step step)))
          (when waiting
            (setf (state-suggestion new)
                  (weigh new (suggestion-by waiting) (suggestion-deadline waiting)
                         (suggestion-grid-battery waiting) (suggestion-id waiting)))
            (unless (state-suggestion new)
              (setf (state-note new) "It is too late for the suggestion.")))
          new))))

(defun tick (state now)
  (let ((playing (state-playing state)))
    (cond ((null playing) state)
          ((eq playing :starting) (changed state 'playing (cons now (state-step state))))
          (t (let ((new (move-to state (+ (cdr playing) (floor (- now (car playing)) +seconds-per-hour+)))))
               (if (= (state-step new) (1- +hours+)) (changed new 'playing nil) new))))))

(defun suggest (state by deadline grid-battery)
  (if (state-suggestion state)
      state
      (let ((suggestion (weigh state by deadline grid-battery (state-next-id state))))
        (if suggestion
            (changed state 'suggestion suggestion 'next-id (1+ (state-next-id state)) 'note nil)
            (changed state 'note (format nil "The ~a found nothing cheaper for the rest of the day." by))))))

(defun answer (state id yes)
  "Only the question that waits can be answered, and only once."
  (let ((suggestion (state-suggestion state)))
    (cond ((not (and suggestion (eql id (suggestion-id suggestion)))) state)
          (yes (changed state 'deadline (suggestion-deadline suggestion)
                              'grid-battery (suggestion-grid-battery suggestion)
                              'plan (suggestion-plan suggestion) 'suggestion nil
                              'note (format nil "The suggestion is in use. It saves ~a."
                                            (money (suggestion-saving suggestion)))))
          (t (changed state 'suggestion nil 'note "The suggestion was refused. The plan is as it was.")))))

(defun update (state message)
  "The state after MESSAGE, or STATE itself when there is nothing to change."
  (destructuring-bind (kind &rest arguments) message
    (ecase kind
      (:tick (tick state (first arguments)))
      (:play (if (or (state-playing state) (= (state-step state) (1- +hours+)))
                 state
                 (changed state 'playing :starting)))
      (:pause (if (state-playing state) (changed state 'playing nil) state))
      (:goto (move-to (if (state-playing state) (changed state 'playing nil) state) (first arguments)))
      (:deadline (set-plan state (first arguments) (state-grid-battery state)
                           (format nil "The car is wanted full by ~a." (clock (first arguments)))))
      (:grid-battery (set-plan state (state-deadline state) (and (first arguments) t)
                               (if (first arguments)
                                   "The battery may also buy cheap power."
                                   "The battery stores the sun only.")))
      (:suggest (destructuring-bind (by &key (deadline (state-deadline state))
                                          (grid-battery (state-grid-battery state)))
                    arguments
                  (suggest state by deadline grid-battery)))
      (:answer (answer state (first arguments) (second arguments)))
      (:restart (let ((new (first-state)))
                  (setf (state-version new) (1+ (state-version state))
                        (state-next-id new) (state-next-id state))
                  new)))))

;;; The owner

(defclass home ()
  ((state :initform (first-state) :reader home-state)
   (listeners :initform '())
   (lock :initform (bt:make-lock "home")))
  (:documentation "Holds the one state. Any thread may TELL it something; each change is made alone,
and then every listener is called with the new state, in the thread that made the change."))

(defun make-home () (make-instance 'home))

(defun tell (home message)
  "Change the home by MESSAGE. Listeners may hear two changes of two threads in either order: the
higher version is the newer one. -> the state"
  (with-slots (state listeners lock) home
    (let ((new nil) (heard '()))
      (bt:with-lock-held (lock)
        (setf new (update state message))
        (unless (eq new state)
          (setf state new heard (reverse listeners))))
      (loop for (nil . listener) in heard do (funcall listener new))
      new)))

(defun subscribe (home function)
  "-> a token for UNSUBSCRIBE"
  (with-slots (listeners lock) home
    (let ((token (list nil)))
      (bt:with-lock-held (lock) (push (cons token function) listeners))
      token)))

(defun unsubscribe (home token)
  (with-slots (listeners lock) home
    (bt:with-lock-held (lock) (setf listeners (remove token listeners :key #'car)))
    nil))
