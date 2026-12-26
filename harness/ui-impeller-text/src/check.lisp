(in-package #:harness-demos-ui-impeller-text)

;;; The person's check: an ordinary window for somebody who types with their own input method.
;;; It never writes what was typed anywhere: the log and the console have counts only.

(defclass typing-check () ()
  (:documentation "The model is a plist: the fields :LINE :AREA :SECRET, the :LOG, newest first,
and :HEARD, how many events there were."))

(defmethod ui:ui-init ((program typing-check))
  (list :line "" :area "" :secret "" :log '() :heard 0))

(defun count-entry (number field value)
  "What the log says of an event: how long the value is, and of the secret not even that."
  (format nil "~d  ~(~a~) :change~@[, ~d character~:p~]" number field
          (unless (eq field :secret) (length value))))

(defmethod ui:ui-update ((program typing-check) model message)
  (destructuring-bind (name &optional value) (if (consp message) message (list message))
    (values
     (if (eq name :clear)
         (with model :log '() :heard 0)
         (let ((number (1+ (getf model :heard))))
           (with model name value :heard number
                 :log (cons (count-entry number name value) (getf model :log)))))
     nil)))

(defmethod ui:ui-view ((program typing-check) model)
  (let ((log (getf model :log)))
    (ui:window
     (list (ui:text "Type with your own keyboard and input method. What you type stays in this window."
                    :key "what")
           (ui:grid
            (list (ui:stack (list (ui:text-input "line" :label "One line" :key "line"
                                                        :value (getf model :line) :on-change :line)
                                  (ui:textarea "area" :label "Several lines" :key "area" :rows 5
                                                      :value (getf model :area) :on-change :area)
                                  (ui:text-input "secret" :label "Password (use an invented one)"
                                                          :key "secret" :value (getf model :secret)
                                                          :on-change :secret :a11y '(:secret t))
                                  (ui:button "Clear the log" :on-click :clear :key "clear"))
                            :key "fields")
                  (ui:card (loop for line in (reverse (subseq log 0 (min +log-lines+ (length log))))
                                 for row from 0
                                 collect (ui:text line :key (format nil "line-~d" row)))
                           :title "Event log: what the program hears" :key "log"))
            :columns 2 :key "page"))
     :key "main" :title "Text input: a person's check")))

(defclass silent-log () () (:documentation "A log backend that writes nothing."))

(defmethod log:backend-log ((backend silent-log) level logger-name message
                            &key fields layout format)
  (declare (ignore level logger-name message fields layout format))
  nil)

(defun nothing-native-p (backend)
  (loop for (nil count) on (backend:impeller-backend-resources backend) by #'cddr
        always (eql count 0)))

(defun person-check (&key (visible t) seconds)
  "Show the check's window until it is closed, or for SECONDS. With VISIBLE NIL the window stays
hidden, to try the program's start and end where a person is at work. An error is reported by its
type alone, since its text could quote what was typed."
  (setf log:*log-backend* (make-instance 'silent-log) log:*log-async* nil)
  (let* ((backend (backend:make-impeller-backend :visible visible :width +width+ :height +height+))
         (run-name "typing-check")
         (timer (when seconds
                  (bt:make-thread
                   (lambda ()
                     (sleep seconds)
                     (let ((run (ui:find-ui-run run-name)))
                       (when run (ui:ui-stop run))))
                   :name "the end of the check")))
         (model (handler-case (ui:run-ui (make-instance 'typing-check) :backend backend
                                         :name run-name :agent-access :none)
                  (error (condition)
                    (out "The check ended with an error of the type ~s." (type-of condition))
                    (uiop:quit 1)))))
    (when timer (bt:join-thread timer))
    (out "The window ~:[was hidden and ~;~]is closed~:[, but something native is left~;~]. ~
          Frames drawn: ~d. Events since the log was cleared: ~d."
         visible (nothing-native-p backend)
         (getf (backend:impeller-frame-statistics backend) :frames) (getf model :heard))
    (values)))
