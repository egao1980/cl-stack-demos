(in-package #:harness-demos-ui-energy/tests)

;;;; The model: units, sums and signs. All numbers are exact, so all of these are =.

(defun day-of (&rest messages)
  "The day the home has after MESSAGES."
  (energy:plan-day (energy:state-plan (reduce #'energy:update messages :initial-value (energy:first-state)))))

(defun plan-of (&rest messages)
  (energy:state-plan (reduce #'energy:update messages :initial-value (energy:first-state))))

(defparameter *cases*
  (list '() '((:deadline 13)) '((:deadline 10)) '((:deadline 23)) '((:grid-battery t))
        '((:deadline 10) (:grid-battery t)) '((:deadline 22) (:grid-battery t))
        '((:goto 9) (:deadline 16)) '((:goto 15) (:deadline 22) (:grid-battery t))
        '((:goto 20) (:deadline 21)) '((:goto 14) (:deadline 15)))
  "What is asked of the home before its day is looked at.")

(deftest-parametrize every-hour-balances ((messages) :rows (mapcar #'list *cases*))
  (ok (loop for hour across (apply #'day-of messages)
            always (= (+ (energy:hour-sun hour) (energy:hour-buy hour) (energy:hour-discharge hour))
                      (+ (energy:hour-use hour) (energy:hour-car hour) (energy:hour-charge hour)
                         (energy:hour-sell hour))))
      "what comes in goes out")
  (ok (loop for hour across (apply #'day-of messages)
            always (every (lambda (value) (not (minusp value)))
                          (list (energy:hour-sun hour) (energy:hour-buy hour) (energy:hour-discharge hour)
                                (energy:hour-use hour) (energy:hour-car hour) (energy:hour-charge hour)
                                (energy:hour-sell hour))))
      "no flow is negative")
  (ok (loop for hour across (apply #'day-of messages)
            never (or (and (plusp (energy:hour-buy hour)) (plusp (energy:hour-sell hour)))
                      (and (plusp (energy:hour-charge hour)) (plusp (energy:hour-discharge hour)))))
      "nothing goes both ways in one hour"))

(deftest-parametrize limits-hold ((messages) :rows (mapcar #'list *cases*))
  (let ((battery energy:+battery-start+) (car energy:+car-start+))
    (loop for hour across (apply #'day-of messages)
          do (incf battery (- (* energy:+battery-kept+ (energy:hour-charge hour)) (energy:hour-discharge hour)))
             (incf car (energy:hour-car hour))
          unless (and (= battery (energy:hour-battery hour)) (<= 0 battery energy:+battery-capacity+)
                      (= car (energy:hour-car-level hour)) (<= 0 car energy:+car-capacity+)
                      (<= (energy:hour-charge hour) energy:+battery-power+)
                      (<= (energy:hour-discharge hour) energy:+battery-power+)
                      (<= (energy:hour-car hour) energy:+car-power+)
                      (or (zerop (energy:hour-car hour)) (>= (energy:hour-step hour) energy:+car-arrives+)))
            collect (energy:hour-step hour) into wrong
          finally (ok (null wrong) (format nil "battery and car within their limits~@[, not at ~a~]" wrong)))))

(deftest-parametrize cost-is-the-sum-of-its-hours ((messages) :rows (mapcar #'list *cases*))
  (let ((day (apply #'day-of messages)))
    (ok (= (energy:day-cost day)
           (loop for hour across day
                 sum (- (* (energy:hour-price hour) (energy:hour-buy hour))
                        (* energy:+feed-in+ (energy:hour-sell hour))))))))

(deftest the-first-plan
  (let* ((plan (plan-of)) (day (energy:plan-day plan)))
    (ok (eq :planned (energy:plan-status plan)))
    (ok (= 19 (energy:plan-deadline plan)) "full by 7:00")
    (ok (= energy:+car-capacity+ (energy:hour-car-level (aref day 18))) "and it is full by then")
    (ok (< (energy:day-cost day) (energy:day-cost (energy:plan-at-once plan))) "for less than charging at once")
    (ok (equal '(12 13 14 15 16) (loop for hour across day when (plusp (energy:hour-car hour))
                                       collect (energy:hour-step hour)))
        "in the five cheapest hours of the night, 0:00 to 5:00")
    (ok (loop with worst = (loop for hour across day when (plusp (energy:hour-car hour))
                                 maximize (energy:hour-price hour))
              for step from energy:+car-arrives+ below 19
              always (or (plusp (energy:hour-car (aref day step)))
                         (>= (energy:hour-price (aref day step)) worst)))
        "no hour left out is cheaper than one that is used")))

(deftest an-impossible-wish-is-an-answer
  (let ((plan (plan-of '(:deadline 10))))
    (ok (eq :impossible (energy:plan-status plan)))
    (ok (= 144/5 (energy:plan-reachable plan)) "28.8 kWh from 18:00 to 22:00")
    (ok (= 11 (energy:plan-earliest plan)) "23:00 is the earliest")
    (ok (member 'energy:full (energy:plan-core plan)) "the solver names the wish among what cannot hold together")
    (ok (search "23:00" (energy:plan-words plan)))
    (ok (= (energy:day-cost (energy:plan-day plan)) (energy:day-cost (energy:plan-at-once plan)))
        "the car then charges at once"))
  (ok (eq :planned (energy:plan-status (plan-of '(:deadline 11)))) "and the earliest does work")
  (ok (eq :impossible (energy:plan-status (plan-of '(:goto 14) '(:deadline 14)))) "a time that is over"))

(deftest the-past-stays
  (let* ((before (reduce #'energy:update '((:goto 14)) :initial-value (energy:first-state)))
         (after (energy:update before '(:deadline 22))))
    (ok (equalp (subseq (energy:plan-day (energy:state-plan before)) 0 14)
                (subseq (energy:plan-day (energy:state-plan after)) 0 14)))
    (ok (= 22 (energy:state-deadline after)))))

(deftest battery-from-the-grid-is-cheaper-and-fair
  (let ((without (day-of)) (with (day-of '(:grid-battery t))))
    (ok (< (energy:day-cost with) (energy:day-cost without)))
    (ok (>= (energy:hour-battery (aref with 23)) (energy:hour-battery (aref without 23)))
        "not by leaving the battery emptier at the end")
    (ok (= energy:+car-capacity+ (energy:hour-car-level (aref with 18))))))

(deftest the-clock-is-passed-in
  (let* ((state (energy:update (energy:first-state) '(:play)))
         (seconds energy:+seconds-per-hour+)
         (started (energy:update state '(:tick 100))))
    (ok (= 0 (energy:state-step started)))
    (ok (= 3 (energy:state-step (energy:update started (list :tick (+ 100 (* 3 seconds)))))))
    (testing "two views that tick at the same time do not make it run twice as fast"
      (let ((once (energy:update started (list :tick (+ 100 seconds)))))
        (ok (eq once (energy:update once (list :tick (+ 100 seconds)))))
        (ok (eq once (energy:update once (list :tick (+ 100 (* 3/2 seconds))))))))
    (testing "pause and the end"
      (let ((paused (energy:update started '(:pause))))
        (ok (eq paused (energy:update paused '(:tick 1000)))))
      (let ((end (energy:update started '(:tick 100000))))
        (ok (= 23 (energy:state-step end)))
        (ng (energy:state-playing end))))))

(deftest a-suggestion-waits-for-a-yes
  (let* ((state (energy:first-state))
         (asked (energy:update state '(:suggest "assistant" :grid-battery t)))
         (suggestion (energy:state-suggestion asked))
         (id (energy:suggestion-id suggestion)))
    (ok (eq (energy:state-plan state) (energy:state-plan asked)) "nothing changes before the answer")
    (ok (= (energy:suggestion-saving suggestion)
           (- (energy:day-cost (energy:plan-day (energy:state-plan state)))
              (energy:day-cost (energy:plan-day (energy:suggestion-plan suggestion))))))
    (testing "no"
      (let ((refused (energy:update asked (list :answer id nil))))
        (ok (eq (energy:state-plan state) (energy:state-plan refused)))
        (ng (energy:state-suggestion refused))
        (ok (eq refused (energy:update refused (list :answer id t))) "a late yes does nothing")))
    (testing "yes"
      (let ((taken (energy:update asked (list :answer id t))))
        (ok (energy:state-grid-battery taken))
        (ng (energy:state-suggestion taken))
        (ok (eq taken (energy:update taken (list :answer id t))) "a second yes does nothing")))
    (testing "another one while it waits, and one that is not cheaper"
      (ok (eq suggestion (energy:state-suggestion (energy:update asked '(:suggest "assistant" :deadline 22)))))
      (ng (energy:state-suggestion (energy:update state '(:suggest "assistant" :deadline 11)))))
    (testing "a person who changes the plan withdraws it"
      (ng (energy:state-suggestion (energy:update asked '(:deadline 22)))))))

(deftest the-home-tells-everybody-once
  (let* ((home (energy:make-home)) (heard '())
         (token (energy:subscribe home (lambda (state) (push (energy:state-version state) heard)))))
    (energy:tell home '(:deadline 21))
    (energy:tell home '(:deadline 21))
    (ok (equal '(1) heard) "a change is told, no change is not")
    (energy:unsubscribe home token)
    (energy:tell home '(:deadline 22))
    (ok (equal '(1) heard))
    (ok (= 22 (energy:state-deadline (energy:home-state home))))))

(deftest two-yeses-at-once-apply-once
  (let* ((home (energy:make-home)) (heard 0) (lock (bordeaux-threads:make-lock)))
    (energy:tell home '(:suggest "assistant" :grid-battery t))
    (let ((id (energy:suggestion-id (energy:state-suggestion (energy:home-state home))))
          (version (energy:state-version (energy:home-state home))))
      (energy:subscribe home (lambda (state)
                               (declare (ignore state))
                               (bordeaux-threads:with-lock-held (lock) (incf heard))))
      (mapc #'bordeaux-threads:join-thread
            (loop repeat 8
                  collect (bordeaux-threads:make-thread (lambda () (energy:tell home (list :answer id t))))))
      (ok (= 1 heard))
      (ok (= (1+ version) (energy:state-version (energy:home-state home))))
      (ok (energy:state-grid-battery (energy:home-state home))))))
