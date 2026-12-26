(in-package #:harness-demos-ui-impeller-widgets)

;;; An agent in the same window, on a thread of its own. It has no coordinates and no internals:
;;; it reads the tree, acts by key path, waits for what it caused and takes pictures.

(defun agent-policy ()
  (policy:make-policy :name "depot-agent"
                      :rules '((permit :id "work")
                               (forbid :id "the-van-stays" :action "click"
                                       :resource "main/bar/unload"))))

(defun marks-only-p (run)
  "Whether a picture of the secret field says nothing of the secret: another key, of another
length, gives the same picture."
  (flet ((picture ()
           (image:image-pixels (ui:ui-capture '("main" "send" "key") :run run))))
    (let ((before (picture)))
      (ui:ui-send '(:key "0") run)
      (ui:ui-call (constantly nil) :run run :wait t)
      (prog1 (equalp before (picture))
        (ui:ui-send (list :key *carrier-key*) run)))))

(defun node-count (nodes)
  (loop for node in nodes sum (+ 1 (node-count (getf node :children)))))

(defun agent-at-work (run visit)
  "Send the heaviest late parcel of the first hall. Every line the agent says is a message to
the program, which shows it at the foot of the window."
  (let ((ui:*ui-agent* "packer"))
    (flet ((say (seconds control &rest arguments)
             (let ((line (apply #'format nil control arguments)))
               (out "  agent: ~a" line)
               (ui:ui-send (list :agent line) run)
               (linger visit seconds)))
           (act (key-path action &rest value)
             (apply #'ui:ui-act key-path action :run run
                    (and value (list :value (first value))))))
      (say 1.2 "I read the window: ~d nodes" (node-count (ui:ui-tree :run run)))
      (let* ((table (first (ui:ui-find :run run :role :table)))
             (send (first (ui:ui-find :run run :role :button :name "Send parcel")))
             (rows (getf (ui:ui-tree :run run :root table) :rows))
             (late (remove "late" rows :key (lambda (row) (car (last row))) :test-not #'equal))
             (row (first (sort (copy-list late) #'> :key (lambda (row) (parse-integer (fourth row))))))
             (id (second row)))
        (check (equal send '("main" "bar" "send")) "the button is found by its role and name")
        (say 1.2 "~a is late and the heaviest: I select it" id)
        (act table :select (list (first row)))
        (linger visit 0.8)
        (check (getf (ui:ui-node-props send :run run) :enabled) "the button is enabled now")
        (say 1 "I press Send parcel")
        (act send :click)
        (let ((dialog (first (ui:ui-wait-for '(:role :dialog) :run run :timeout 5))))
          (check (equal dialog '("main" "send")) "the dialog is there")
          (say 1.4 "The carrier key is marks to me, in the tree and in a picture")
          (check (eq (getf (ui:ui-node-props '("main" "send" "key") :run run) :value) :redacted)
                 "the props do not tell the secret")
          (check (not (search *carrier-key* (ui:ui-tree-text (ui:ui-tree :run run))))
                 "nor does the tree")
          (check (marks-only-p run) "nor does a picture, its length included")
          (act (first (ui:ui-find :run run :role :button :name "Send" :within dialog)) :click))
        (ui:ui-wait-for '(:role :progressbar :name "Next van: 2 of 6") :run run :timeout 5)
        (say 1.2 "~a is in the van" id)
        (say 0.8 "Now I try to unload the van")
        (handler-case (act '("main" "bar" "unload") :click)
          (ui:ui-not-actionable (condition)
            (check (eq (ui:ui-error-reason condition) :denied) "the policy forbids it")
            (say 1.8 "Refused, ~(~a~): the policy keeps ~a from me"
                 (ui:ui-error-reason condition)
                 (ui:ui-path-string (ui:ui-error-key-path condition))))
          (:no-error (&rest values)
            (declare (ignore values))
            (check nil "the van was not unloaded")))
        (let ((picture (ui:ui-capture '("main") :run run)))
          (check (> (brightness picture) 200) "the agent has a picture of the window")
          (say 1.2 "Done. I keep a picture of ~d by ~d units" +width+ +height+)
          picture)))))

(defun agent-scene ()
  "-> the picture the agent took last."
  (with-stage (stage (make-instance 'depot) :images #'plan-image :name "depot"
                                            :agent-access (agent-policy))
    (pause stage 0.3)
    (prog1 (call-beside stage (lambda (visit) (agent-at-work (stage-run stage) visit)))
      (check (= (prop stage '("main" "van") :value) 2) "what the agent did is in the model"))))
