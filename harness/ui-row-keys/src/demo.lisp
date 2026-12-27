(in-package #:harness-demos-ui-row-keys)

;;;; A staff list, shown twice in one window. The upper table names a row by its index,
;;;; the lower one by the record's :ID (:ROW-KEY). The same person is selected in both;
;;;; then the list is sorted, someone joins and someone leaves.

(defclass staff () ()
  (:documentation "The model is (:people ROWS :index INDICES :keys KEYS :opened TEXT)."))

(defun person (id name)
  (list :id id :name name))

(defun id-of (person)
  (getf person :id))

(defmethod ui:ui-init ((program staff))
  (list :people (list (person "p1" "Cy") (person "p2" "Ann") (person "p3" "Bo"))
        :index '() :keys '() :opened "-"))

(defmethod ui:ui-update ((program staff) model message)
  (destructuring-bind (kind &optional value) message
    (let ((model (copy-list model)))
      (ecase kind
        (:by-index (setf (getf model :index) value))
        (:by-key (setf (getf model :keys) value))
        (:open (setf (getf model :opened)
                     (getf (find value (getf model :people) :key #'id-of :test #'equal) :name)))
        (:sort (setf (getf model :people)
                     (sort (copy-list (getf model :people)) #'string< :key #'second-name)))
        (:join (setf (getf model :people) (cons value (getf model :people))))
        (:leave (setf (getf model :people)
                      (remove value (getf model :people) :key #'id-of :test #'equal))))
      model)))

(defun second-name (person)
  (getf person :name))

(defmethod ui:ui-view ((program staff) model)
  (let ((people (getf model :people))
        (columns (list (canvas:column "Id" :id) (canvas:column "Name" :name))))
    (ui:window
     (list (ui:text (format nil "rows by index, selected: ~a"
                            (or (loop for i in (getf model :index)
                                      for person = (nth i people)
                                      when person return (getf person :name))
                                "nobody"))
                    :key "index-says")
           (ui:table people columns :key "by-index" :selection-mode :single
                                    :selected (getf model :index) :on-select :by-index)
           (ui:text (format nil "rows by key, selected: ~a"
                            (or (loop for person in people
                                      when (member (id-of person) (getf model :keys)
                                                   :test #'equal)
                                        return (getf person :name))
                                "nobody"))
                    :key "keys-say")
           (ui:table people columns :key "by-key" :row-key #'id-of :selection-mode :single
                                    :selected (getf model :keys) :on-select :by-key
                                    :on-activate :open)
           (ui:text (format nil "opened: ~a" (getf model :opened)) :key "opened"))
     :key "staff" :title "Staff")))

;;; The script --------------------------------------------------------------------

(defun send (run message)
  (ui:ui-send message run)
  (ui:ui-run-step run))

(defun play (run after-step)
  "The script on RUN, which the calling thread drives. AFTER-STEP is called with a label."
  (flet ((after (label) (funcall after-step label)))
    (let ((table (ui:ui-handle run '("staff" "by-key"))))
      (after "The list, shown twice")
      ;; what a click on the third row does in a backend: an index in both tables
      (ui:ui-dispatch run (ui:ui-handle run '("staff" "by-index")) :select '(2))
      (ui:ui-dispatch run table :select '(2))
      (ui:ui-run-step run)
      (after "Bo is selected in both")
      (let ((before (ui:ui-run-commit run)))
        (send run '(:sort))
        (after "The list is sorted: only the key is still Bo")
        ;; a double click on the first row, made before the sort was on the screen
        (let ((ui:*ui-display-commit* before))
          (ui:ui-dispatch run table :activate 0))
        (ui:ui-run-step run)
        (after "A late double click on Cy's old row opens Cy"))
      (send run (list :join (person "p4" "Abe")))
      (after "Abe joins at the top")
      (send run '(:leave "p3"))
      (after "Bo leaves: no other row is selected in his place"))))

;;; Checks --------------------------------------------------------------------------

(defvar *checks* 0)
(defvar *failed* 0)

(defun check (label actual expected)
  (incf *checks*)
  (let ((ok (equal actual expected)))
    (unless ok (incf *failed*))
    (format t "  ~:[FAIL~;ok  ~] ~a: ~s~@[ (expected ~s)~]~%" ok label actual
            (and (not ok) expected))))

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun says (run key)
  "The words after the last colon of the text KEY."
  (let ((text (getf (ui:ui-node-props (list "staff" key) :run run) :string)))
    (subseq text (+ 2 (position #\: text :from-end t)))))

(defmacro reason-of (&body body)
  "The reason BODY is refused with, or :PERFORMED."
  `(handler-case (progn ,@body :performed)
     (ui:ui-not-actionable (refusal) (ui:ui-error-reason refusal))))

(defun rows-by-index-and-by-key ()
  (section "One selection, by index and by key")
  (let ((run (headless:make-headless-ui (make-instance 'staff) :name "staff"))
        (seen '()))
    (unwind-protect
         (progn
           (play run (lambda (label)
                       (push (list (says run "index-says") (says run "keys-say")) seen)
                       (format t "  ~52a index: ~8a key: ~a~%" label
                               (first (first seen)) (second (first seen)))))
           (check "by index" (mapcar #'first (reverse seen))
                  '("nobody" "Bo" "Cy" "Cy" "Bo" "Cy"))
           (check "by key" (mapcar #'second (reverse seen))
                  '("nobody" "Bo" "Bo" "Bo" "Bo" "nobody"))
           (check "opened by the late click" (says run "opened") "Cy"))
      (ui:ui-stop run))))

(defun an-agent-names-records ()
  (section "An agent names records")
  (let ((run (headless:make-headless-ui (make-instance 'staff) :name "staff"
                                                               :agent-access :act))
        (table '("staff" "by-key")))
    (unwind-protect
         (progn
           (check "the keys it reads" (getf (ui:ui-node-props table :run run) :row-keys)
                  '("p1" "p2" "p3"))
           (ui:ui-act table :select :value '("p2") :run run)
           (check "selected after (ui-act … :select :value (\"p2\"))" (says run "keys-say") "Ann")
           (send run '(:leave "p1"))
           (check "opening p1, who has left"
                  (reason-of (ui:ui-act table :activate :value "p1" :run run))
                  :missing-row))
      (ui:ui-stop run))))

(defun two-records-with-one-key ()
  (section "Two records with one key are refused")
  (handler-case (ui:table (list (person "p1" "Cy") (person "p1" "Ann"))
                          (list (canvas:column "Name" :name)) :row-key #'id-of)
    (ui:ui-tree-error (refusal)
      (format t "  ~a~%" refusal)
      (check "reason and rows, not the key"
             (list (ui:ui-error-reason refusal) (ui:ui-error-node refusal))
             '(:row-key (0 1))))))

(defun a-run-that-outlives-its-thread ()
  (section "Failure path: the thread of a run has ended")
  (let ((run nil))
    (bt:join-thread
     (bt:make-thread (lambda ()
                       (setf run (headless:make-headless-ui (make-instance 'staff)
                                                            :name "staff" :agent-access :act)))
                     :name "one evaluation"))
    (check "state" (ui:ui-run-state run) :thread-ended)
    (check "ui-act, which waited for ever before 0.21.0"
           (handler-bind
               ((ui:ui-dead-thread
                  (lambda (dead)
                    (format t "  ~a~%  restart: ~a~%" dead (find-restart 'ui:adopt-run dead))
                    (invoke-restart 'ui:adopt-run))))
             (ui:ui-act '("staff" "by-key") :select :value '("p1") :run run)
             (says run "keys-say"))
           "Cy")
    (ui:ui-stop run)
    (check "state after ui-stop" (ui:ui-run-state run) :done)))

(defun a-run-with-a-thread-of-its-own ()
  (section "start-headless-ui: a run with a thread of its own")
  (let ((run (headless:start-headless-ui (make-instance 'staff) :name "staff"
                                                                :agent-access :act)))
    (ui:ui-act '("staff" "by-key") :select :value '("p3") :run run)
    (check "selected from this thread" (says run "keys-say") "Bo")
    (ui:ui-stop run)))

(defun run-demos ()
  "The tour. True when every check holds."
  (setf *checks* 0 *failed* 0)
  (rows-by-index-and-by-key)
  (an-agent-names-records)
  (two-records-with-one-key)
  (a-run-that-outlives-its-thread)
  (a-run-with-a-thread-of-its-own)
  (format t "~&~%~d checks, ~d failed~%" *checks* *failed*)
  (zerop *failed*))
