;;;; What one resize costs over ui-wire (ui-layout#4): the walk of section 11 behind a
;;;; WebSocket on loopback, both ends in this process, and a view that says a new width
;;;; and waits for its rectangles. A time is added to each round trip.

(defpackage #:harness-demos-ui-layout/measure
  (:use #:cl #:harness-demos-ui-layout)
  (:local-nicknames (#:ui #:ui-protocol)
                    (#:headless #:ui-protocol/headless)
                    (#:wire #:ui-wire)
                    (#:ws #:ui-wire.ws)
                    (#:bt #:bordeaux-threads))
  (:export #:measure-resizes))

(in-package #:harness-demos-ui-layout/measure)

(defun now ()
  "In milliseconds."
  (/ (get-internal-real-time) (/ internal-time-units-per-second 1000)))

(defclass late-channel (wire:wire-channel)
  ((inner :initarg :inner :reader inner-channel)
   (delay :initarg :delay :reader channel-delay)
   (waiting :initform '() :accessor waiting-texts
            :documentation "((DUE . TEXT) ...), the oldest first."))
  (:documentation "INNER, where what was sent is read DELAY milliseconds after it came.
What the view says goes at once: only the sum of the two ways can be seen from the view,
so the whole of a longer round trip may stand on one of them."))

(defmethod wire:channel-receive ((channel late-channel) &key (timeout 0))
  (declare (ignore timeout))            ; the view only polls
  (loop for text = (wire:channel-receive (inner-channel channel))
        while text
        do (setf (waiting-texts channel)
                 (append (waiting-texts channel)
                         (list (cons (+ (now) (channel-delay channel)) text))))
        until (eq :eof text))
  (let ((oldest (first (waiting-texts channel))))
    (when (and oldest (<= (car oldest) (now)))
      (cdr (pop (waiting-texts channel))))))

(defmethod wire:channel-send ((channel late-channel) text)
  (wire:channel-send (inner-channel channel) text))

(defmethod wire:channel-close ((channel late-channel))
  (wire:channel-close (inner-channel channel)))

(defmethod wire:channel-open-p ((channel late-channel))
  (wire:channel-open-p (inner-channel channel)))

(defun wait-for (view predicate)
  "Let VIEW read until PREDICATE is true. -> the milliseconds it took"
  (loop with start = (now)
        do (wire:wire-view-pump (view-wire view))
        until (funcall predicate)
        when (< 10000 (- (now) start))
          do (error "no rectangles after ten seconds")
        do (bt:thread-yield)
        finally (return (- (now) start))))

(defun attach-view (url delay)
  (let ((view (make-instance 'remote-view :name "view" :width 900 :height 600
                                          :wire (wire:make-wire-view :minor 3))))
    (wire:wire-view-connect (view-wire view)
                            (make-instance 'late-channel :inner (ws:wire-dial url) :delay delay))
    (wait-for view (lambda () (wire:wire-view-commit (view-wire view))))
    (report-all view)
    (wait-for view (lambda () (pane-rectangle view "map")))
    view))

(defun wait-for-width (view width)
  "A wide walk has the map at the right of the stops."
  (wait-for view (lambda () (equal (- width 188) (third (pane-rectangle view "map"))))))

(defun time-resizes (view runs)
  "-> the times to the new widths, and those to a new height of the text after them"
  (loop for run below runs
        for width = (+ 600 (mod (* 37 run) 500))
        for height = (+ 40 (mod run 7))
        do (resize-view view width)
        collect (wait-for-width view width) into widths
        do (say-size view '("w" "walk" "about") :natural-height height)
        collect (wait-for view (lambda ()
                                 (eql height (fourth (pane-rectangle view "about")))))
          into heights
        finally (return (values widths heights))))

(defun time-drags (view drags)
  "DRAGS times 90 widths or more, one each 16 ms. One width more each time, so that a drag
ends at another moment between two answers. -> the times from the last width to its
rectangles"
  (loop for drag below drags
        for last-step = (+ 90 drag)
        for base = (if (evenp drag) 600 800)
        do (loop with start = (now)
                 for step to last-step
                 do (loop while (< (now) (+ start (* 16 step)))
                          do (wire:wire-view-pump (view-wire view))
                             (bt:thread-yield))
                    (resize-view view (+ base step)))
        collect (wait-for-width view (+ base last-step))))

(defun report (name times)
  "A line of the median, the 95th percentile and the longest of TIMES."
  (let* ((sorted (sort (copy-list times) #'<))
         (count (length sorted)))
    (format t "  ~36A ~5D runs   median ~7,2F   95% ~7,2F   longest ~7,2F ms~%"
            name count (elt sorted (floor count 2)) (elt sorted (floor (* 95 count) 100))
            (first (last sorted)))))

(defun measure-delay (url delay runs drags)
  (let ((view (attach-view url delay)))
    (unwind-protect
         (progn
           (time-resizes view 20)       ; not counted
           (format t "~&~D ms added to a round trip:~%" delay)
           (multiple-value-bind (widths heights) (time-resizes view runs)
             (report "a new width to its rectangles" widths)
             (report "and the height that follows it" heights))
           (report "the last width of a drag" (time-drags view drags)))
      (wire:wire-view-close (view-wire view)))))

(defun measure-resizes (&key (delays '(0 30 100)) (runs 200) (drags 20))
  "Print what a resize costs with each of DELAYS, milliseconds, added to a round trip."
  (let* ((run (headless:make-headless-ui (make-instance 'walk) :name "walk-measure"))
         (listener (ws:start-wire-listener (ws:make-wire-listener (layout-endpoint run))))
         (url (ws:wire-listener-url listener))
         (failure nil)
         (view-thread (bt:make-thread
                       (lambda ()
                         (handler-case (dolist (delay delays)
                                         (measure-delay url delay runs drags))
                           (error (condition) (setf failure condition))))
                       :name "view"
                       :initial-bindings `((*standard-output* . ,*standard-output*)))))
    (unwind-protect
         ;; this thread is the run's
         (loop while (bt:thread-alive-p view-thread)
               do (ui:ui-run-wait run 1/100)
                  (ui:ui-run-step run))
      (ws:stop-wire-listener listener)
      (ui:ui-stop run))
    (when failure (error failure))
    t))
