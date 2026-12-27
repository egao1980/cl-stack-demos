(defpackage #:harness-demos-ui-energy/model
  (:use #:cl)
  (:local-nicknames (#:opt #:optimize-protocol) (#:bt #:bordeaux-threads))
  (:documentation "A made-up home for one day. Energy is in kilowatt-hours and money in cents, both
exact rationals. An hour has a STEP from 0; step 0 begins at noon.")
  (:export
   ;; what is given
   #:+hours+ #:+feed-in+ #:+battery-capacity+ #:+battery-power+ #:+battery-kept+ #:+battery-start+
   #:+car-capacity+ #:+car-power+ #:+car-start+ #:+car-arrives+ #:+seconds-per-hour+
   #:sun #:house-use #:price #:clock
   ;; an hour and a day
   #:hour-step #:hour-sun #:hour-use #:hour-car #:hour-charge #:hour-discharge #:hour-buy #:hour-sell
   #:hour-battery #:hour-car-level #:hour-price #:hour-cost #:day-cost #:levels-before
   ;; a plan
   #:plan-status #:plan-deadline #:plan-day #:plan-at-once #:plan-reachable #:plan-earliest #:plan-core
   #:plan-words #:full #:money #:kilowatt-hours
   ;; the state and its messages
   #:first-state #:update #:state-version #:state-step #:state-playing #:state-deadline
   #:state-grid-battery #:state-plan #:state-suggestion #:state-note
   #:suggestion-id #:suggestion-by #:suggestion-deadline #:suggestion-grid-battery #:suggestion-plan
   #:suggestion-saving #:suggestion-words
   ;; the home, which owns the state
   #:make-home #:home-state #:tell #:subscribe #:unsubscribe))
