(in-package #:harness-demos-llm-telemetry)

;;; A backend with canned answers stands in for the provider: no network, no
;;; API key.

(defparameter *question* "Why is the build red? api_key: sk-demo-123")

(defclass canned-backend (llm:llm-backend)
  ((failures :initarg :failures :initform 0 :accessor failures
             :documentation "Calls to refuse before the first answer.")))

(defun canned (&rest arguments)
  (apply #'make-instance 'canned-backend arguments))

(defmethod llm:backend-model ((backend canned-backend)) "canned")

(defmethod llm:backend-provider-name ((backend canned-backend)) "example")

(defmethod llm:list-models ((backend canned-backend) &key)
  (list (llm:make-llm-model-info :id "canned" :input-price 3 :output-price 15
                                 :cache-read-price 0.3)))

(defun answer ()
  (llm:make-llm-response
   :id "resp-1" :model "canned-2026" :finish-reason :stop
   :parts (list (llm:make-llm-text-part :text "A test timed out."))
   :usage (llm:make-llm-usage :input-tokens 200 :cache-read-tokens 1800
                              :output-tokens 40 :reasoning-tokens 25)))

(defmethod llm:generate ((backend canned-backend) turns &key &allow-other-keys)
  (declare (ignore turns))
  (when (plusp (failures backend))
    (decf (failures backend))
    ;; Providers do echo the request in an error.
    (error (llm:make-llm-http-error 429 :message (format nil "slow down: ~a" *question*))))
  (answer))

(defmethod llm:stream-generate ((backend canned-backend) turns
                                &key on-part &allow-other-keys)
  (declare (ignore turns))
  (sleep 0.02)
  (dolist (text '("A test " "timed out."))
    (when on-part
      (funcall on-part (llm:make-llm-text-part :text text))))
  (answer))

(defun check (ok format &rest arguments)
  (unless ok
    (error "Demo check failed: ~?" format arguments)))

(defun shown (key value)
  "VALUE for the captured output: times differ from run to run."
  (cond ((search "time_to_first_chunk" key) "<seconds>")
        ((floatp value) (format nil "~,6f" value))
        (t value)))

(defun print-attributes (attributes indent)
  (loop for (key value) on attributes by #'cddr
        do (format t "~&~vt~a = ~a~%" indent key (shown key value))))

(defun spans ()
  "Oldest first."
  (reverse (tel:recorded-spans tel:*telemetry-backend*)))

(defun print-spans ()
  (dolist (span (spans))
    (format t "~&span ~a (~(~a~))~%" (tel:telemetry-span-name span)
            (tel:telemetry-span-status span))
    (print-attributes (tel:telemetry-span-attributes span) 4)
    (dolist (event (tel:telemetry-span-events span))
      (format t "    event ~a~%" (tel:telemetry-event-name event))
      (print-attributes (tel:telemetry-event-attributes event) 8))))

(defun print-metrics ()
  (dolist (metric (reverse (tel:recorded-metrics tel:*telemetry-backend*)))
    (let ((name (tel:telemetry-metric-name metric)))
      (format t "~&metric ~a = ~a ~a~@[ error.type=~a~]~%" name
              (if (equal "s" (tel:telemetry-metric-unit metric))
                  "<time>"
                  (shown name (tel:telemetry-metric-value metric)))
              (tel:telemetry-metric-unit metric)
              (loop for (key value) on (tel:telemetry-metric-attributes metric) by #'cddr
                    when (equal key "error.type") return value)))))

(defun recorded-text ()
  (with-output-to-string (*standard-output*)
    (print-spans)
    (print-metrics)))

(defmacro with-demo ((title) &body body)
  `(let ((tel:*telemetry-backend* (tel:make-recording-telemetry-backend)))
     (format t "~&~%== ~a~%" ,title)
     ,@body))

(defun demo-default ()
  (with-demo ("A streamed call; content capture off (the default)")
    (llm:stream-generate (canned) *question* :on-part #'identity)
    (print-spans)
    (print-metrics)
    (check (= 1 (length (spans))) "~d spans" (length (spans)))
    (check (not (search "build" (recorded-text))) "the prompt was recorded")
    (check (not (search "timed out" (recorded-text))) "the answer was recorded")))

(defun demo-content ()
  (with-demo ("Content capture on: redacted, then cut to 48 octets")
    (let ((llm:*capture-llm-content* :event)
          (llm:*llm-content-size-limit* 48))
      (llm:generate (canned) (list (llm:user-turn "An older question that no longer fits.")
                                   (llm:user-turn *question*))))
    (print-spans)
    (check (search "build" (recorded-text)) "the prompt is missing")
    (check (not (search "sk-demo-123" (recorded-text))) "the key was recorded")))

(defun demo-retry ()
  (with-demo ("Rate limited once: the RETRY restart, one span per attempt")
    (handler-bind ((llm:llm-rate-limited
                     (lambda (condition)
                       (format t "~&caught ~(~a~), invoking the RETRY restart~%"
                               (type-of condition))
                       (llm:invoke-retry condition))))
      (llm:generate (canned :failures 1) *question*))
    (print-spans)
    (print-metrics)
    (check (= 2 (length (spans))) "~d spans" (length (spans)))
    (check (not (search "build" (recorded-text)))
           "the provider's error text was recorded")))

(defun demo-abandoned ()
  (with-demo ("A stream the caller leaves after the first part")
    (block reading
      (llm:stream-generate (canned) *question*
                           :on-part (lambda (part)
                                      (declare (ignore part))
                                      (return-from reading))))
    (print-spans)
    (print-metrics)
    (check (every #'tel:telemetry-span-ended-p (spans)) "a span is still open")))

(defun run-demos ()
  (demo-default)
  (demo-content)
  (demo-retry)
  (demo-abandoned)
  (format t "~&~%All checks passed.~%")
  (values))
