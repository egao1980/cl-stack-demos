;;;; Section 6: writes to a map, PUT and SET-KEY (spec-protocol 0.3.0), in the CLOS
;;;; class and in Quint.

(in-package #:harness-demos-quint-models/maps)

;; one key more per step
(defspec visits (:module "Visits")
  (var seen (map int int))
  (action init (setf seen (map-lit (0 1))))
  (action step (setf seen (put seen (size (keys seen)) 1))))

;; the same with SET-KEY, which needs the key
(defspec visits-by-key (:module "VisitsByKey")
  (var seen (map int int))
  (action init (setf seen (map-lit (0 1))))
  (action step (setf seen (set-key seen (size (keys seen)) 1))))

(defun growth (class seen steps)
  "The keys of the map after INIT and STEPS steps on CLASS, or the SPEC-ERROR."
  (let ((model (make-instance class)))
    (init model)
    (handler-case (progn (loop repeat steps do (step model))
                         (sort (mapcar #'car (map-pairs (funcall seen model))) #'<))
      (spec-error (condition) condition))))

(in-package #:harness-demos-quint-models)

(defun section-maps ()
  (section "6. Writes to a map: PUT adds a key, SET-KEY needs it"
    (flet ((emitted-step (spec)
             (let ((text (quint:emit-to-string (spec:find-spec spec))))
               (string-trim " " (subseq text (search "action step" text)
                                        (position #\Newline text
                                                  :start (search "action step" text)))))))
      (out "Two models that write one more key per step. The Quint text of each step:~%~%")
      (out "  put      ~a~%" (check (emitted-step 'maps:visits)
                                    "action step = seen' = seen.put(seen.keys().size(), 1)"
                                    "PUT is Quint's put"))
      (out "  set-key  ~a~%~%" (check (emitted-step 'maps:visits-by-key)
                                      "action step = seen' = seen.set(seen.keys().size(), 1)"
                                      "SET-KEY is Quint's set")))
    (out "On the CLOS class, three steps:~%")
    (out "  put      keys ~s~%"
         (check (maps:growth 'maps:visits #'maps:visits-seen 3) '(0 1 2 3) "PUT adds the keys"))
    (let ((condition (maps:growth 'maps:visits-by-key #'maps:visits-by-key-seen 3)))
      (check (typep condition 'spec:spec-error) t "SET-KEY without the key is a SPEC-ERROR")
      (out "  set-key  ~a: ~a~%" (type-of condition) condition))
    (when (quint:quint-available-p)
      (out "In Quint, four steps:~%")
      (let* ((result (simulate-model 'maps:visits :seed 1 :n-traces 1 :max-samples 1 :max-steps 4))
             (trace (first (spec:result-traces result))))
        (check (spec:result-status result) :ok "the PUT model runs in Quint")
        (out "  put      status ~s, the trace of ~d states replays on the class: ~s~%"
             (spec:result-status result) (length (itf:trace-states trace))
             (check (nth-value 1 (mbt:replay-trace (mbt:make-clos-driver 'maps:visits) trace)) :ok
                    "the PUT trace replays")))
      (let ((status (handler-case (spec:result-status
                                   (simulate-model 'maps:visits-by-key :seed 1 :n-traces 1
                                                                       :max-samples 1 :max-steps 4))
                      (spec:spec-error () :error))))
        (check (eq status :ok) nil "the SET-KEY model fails in Quint")
        (out "  set-key  status ~s: the key is not in the map~%" status)))))
