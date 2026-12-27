(in-package #:harness-demos-ui-energy/views-tests)

;;;; Two views of one home: a page in a headless browser and a hidden window of the size of a tablet.

(defun in-both (stage text)
  "Wait until both views show TEXT."
  (stage:wait-until (format nil "the page shows ~s" text) (lambda () (search text (stage:page-text stage))))
  (stage:wait-until (format nil "the window shows ~s" text) (lambda () (search text (stage:window-text stage)))))

(defun in-neither (stage text)
  (stage:wait-until (format nil "the page no longer shows ~s" text)
                    (lambda () (not (search text (stage:page-text stage)))))
  (stage:wait-until (format nil "the window no longer shows ~s" text)
                    (lambda () (not (search text (stage:window-text stage))))))

(defun state (stage) (energy:home-state (stage:stage-home stage)))

(defun picture-of (stage)
  "The octets of the window's picture as a PNG file."
  (image-protocol:encode-image (stage:window-picture stage) :png))

(deftest what-one-view-changes-the-other-shows
  (stage:with-stage (stage)
    (ok (in-both stage "cheapest hours before 7:00"))
    (testing "the deadline, from the page to the window's tree and picture"
      (let ((before (picture-of stage)))
        (stage:page-choose stage "3:00")
        (ok (in-both stage "cheapest hours before 3:00"))
        (ok (= 15 (energy:state-deadline (state stage))))
        (ng (equalp before (picture-of stage)))))
    (testing "and back"
      (stage:window-choose stage "6:00")
      (ok (in-both stage "cheapest hours before 6:00"))
      (ok (equal "18" (browser-protocol:eval-js (stage:stage-browser stage)
                                                "document.querySelector('select').value"))))
    (testing "a wish that cannot be met is answered in both"
      (stage:page-choose stage "22:00")
      (ok (in-both stage "The car cannot be full by 22:00. It still needs 32.4 kWh and the charger can give it 28.8 kWh"))
      (stage:page-choose stage "7:00")
      (ok (in-both stage "cheapest hours before 7:00")))
    (testing "the hour"
      (stage:window-press stage "Next hour")
      (ok (in-both stage "13:00 to 14:00"))
      (stage:page-press stage "Start again")
      (ok (in-both stage "12:00 to 13:00")))
    (testing "playing goes at one speed, however many look on"
      (stage:page-press stage "Play")
      (ok (in-both stage "Pause"))
      (let ((start (get-internal-real-time)))
        (in-both stage "15:00 to 16:00")
        (ok (<= 2 (/ (- (get-internal-real-time) start) internal-time-units-per-second) 6)))
      (stage:window-press stage "Pause")
      (ok (in-both stage "Play")))))

(deftest a-person-answers-the-assistant
  (stage:with-stage (stage)
    (testing "no, in the window: the plan is as it was"
      (let ((plan (energy:state-plan (state stage))))
        (stage:page-press stage "Ask the assistant")
        (ok (in-both stage "The assistant suggests"))
        (ok (eq plan (energy:state-plan (state stage))) "nothing changes while it waits")
        (stage:window-press stage "No, keep my plan")
        (ok (in-neither stage "The assistant suggests"))
        (ok (eq plan (energy:state-plan (state stage))))
        (ok (in-both stage "€6.62 saved today"))))
    (testing "yes, in the page: it is in use in both"
      (stage:window-press stage "Ask the assistant")
      (ok (in-both stage "The assistant suggests"))
      (stage:page-press stage "Use it")
      (ok (in-neither stage "The assistant suggests"))
      (ok (in-both stage "€6.87 saved today"))
      (ok (energy:state-grid-battery (state stage))))))

(deftest yes-in-both-views-at-the-same-moment-counts-once
  (stage:with-stage (stage)
    (stage:page-press stage "Ask the assistant")
    (in-both stage "The assistant suggests")
    (let ((version (energy:state-version (state stage))))
      (mapc #'bordeaux-threads:join-thread
            (list (bordeaux-threads:make-thread (lambda () (stage:page-press stage "Use it")))
                  (bordeaux-threads:make-thread (lambda () (stage:window-press stage "Use it")))))
      (in-both stage "€6.87 saved today")
      (in-neither stage "The assistant suggests")
      (ok (= (1+ version) (energy:state-version (state stage)))))))

(deftest an-agent-asks-and-does-not-decide
  (stage:with-stage (stage)
    (let ((run (app:shown-run (stage:stage-page stage))) (ui-protocol:*ui-agent* app:*assistant*))
      (flet ((refused-p (name)
               (handler-case
                   (progn (ui-protocol:ui-act (first (ui-protocol:ui-find :run run :role :button :name name))
                                              :click :run run)
                          nil)
                 (ui-protocol:ui-not-actionable (condition)
                   (eq :denied (ui-protocol:ui-error-reason condition))))))
        (app:ask-the-assistant run)
        (ok (in-both stage "The assistant suggests"))
        (ok (refused-p "Use it") "it cannot say yes to itself")
        (ok (refused-p "No, keep my plan"))
        (ok (refused-p "Play"))
        (ok (energy:state-suggestion (state stage)) "the question still waits")
        (ng (energy:state-grid-battery (state stage)))))))

(deftest controls-have-names
  (let* ((home (energy:make-home)) (program (make-instance 'app:app :home home)))
    (ok (null (ui-protocol:a11y-violations (ui-protocol:ui-view program (energy:home-state home)))))
    (energy:tell home (list :suggest app:*assistant* :grid-battery t))
    (let ((view (ui-protocol:ui-view program (energy:home-state home))))
      (ok (energy:state-suggestion (energy:home-state home)))
      (ok (null (ui-protocol:a11y-violations view))))))

(deftest-parametrize the-layout-follows-the-width ((width layout) :rows '((390 :phone) (820 :tablet) (1280 :wide)))
  (stage:with-stage (stage :width width :height 900)
    (let ((run (app:shown-run (stage:stage-window stage))))
      (ok (stage:wait-until "the layout is chosen"
                            (lambda ()
                              (eq layout (getf (first (ui-protocol:ui-choices :run run)) :chosen))))))))
