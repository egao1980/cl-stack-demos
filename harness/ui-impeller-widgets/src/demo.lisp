(in-package #:harness-demos-ui-impeller-widgets)

;;; 3. ui-layout's tree of boxes ---------------------------------------------------

(defun numbers (rectangle)
  "RECTANGLE for printing: whole units as they are, halves with a decimal."
  (mapcar (lambda (unit) (if (integerp unit) unit (float unit 1.0))) rectangle))

(defun colour-in-picture (picture x y)
  (let ((at (* 4 (+ x (* y (image:image-width picture))))))
    (coerce (subseq (image:image-pixels picture) at (+ at 3)) 'list)))

(defun check-plan-in-window ()
  "The rectangle ui-layout gives a bay is where the window shows its colour."
  (with-stage (stage (make-instance 'depot) :images #'plan-image)
    (ui:ui-act *parcels-path* :select :value '(2) :run (stage-run stage))
    (settle stage)
    (let* ((picture (ui:ui-capture '("main" "panes" "side" "plan") :run (stage-run stage)))
           (scale (/ (image:image-width picture) +plan-width+)))
      (flet ((colour-of (path)
               (destructuring-bind (left top width height)
                   (layout:layout-tree-rectangle
                    (hall-tree (place-bays "dock-a") +plan-width+ +plan-height+) path)
                 (colour-in-picture picture (floor (* scale (+ left (/ width 2))))
                                    (floor (* scale (+ top (/ height 2))))))))
        (let ((marked (colour-of '("hall" "upper" "bay 3")))
              (other (colour-of '("hall" "upper" "bay 2"))))
          (out "in the window: bay 3, the picked parcel's, is ~s, bay 2 is ~s" marked other)
          (check (and (equal marked '(234 88 12)) (equal other '(100 116 139)))
                 "the plan in the window has the rectangles of the tree"))))))

(defun demo-layout ()
  (banner "3. The floor plan, a tree of boxes laid out by ui-layout")
  (let* ((tree (hall-tree 4 +plan-width+ +plan-height+))
         (before (layout:layout-tree-rectangles tree)))
    (loop for (path . rectangle) in before
          do (out "~va~s~30t~{~6@a~}" (* 2 (- (length path) 1)) "" (car (last path))
                  (numbers rectangle)))
    (check (loop for (nil . rectangle) in before
                 always (every (lambda (unit) (integerp (* unit +plan-pixels+))) rectangle))
           "every edge is a whole pixel")
    (layout:layout-tree-resize tree 260 +plan-height+)
    (let ((moved (layout:update-layout-tree tree)))
      (out "60 units wider: ~d of ~d boxes moved or grew, bay 1 is ~{~a~^ ~}"
           (length moved) (length before)
           (numbers (layout:layout-tree-rectangle tree '("hall" "upper" "bay 1"))))
      (check (= (length moved) (length before)) "all of them share the width"))
    ;; a window that is too narrow for two bays of 18, a gap and the padding
    (layout:layout-tree-resize tree 50 +plan-height+)
    (let ((path nil))
      (multiple-value-bind (moved status)
          (handler-bind ((layout:layout-tree-infeasible
                           (lambda (condition)
                             (setf path (layout:layout-tree-infeasible-path condition))
                             (invoke-restart (find-restart 'continue condition)))))
            (layout:update-layout-tree tree))
        (out "50 units: LAYOUT-TREE-INFEASIBLE at ~s; after CONTINUE ~s, ~s" path moved status)
        (check (and path (null moved) (eq status :infeasible)) "the refusal names a box")
        (check (= (third (layout:layout-tree-rectangle tree '("hall"))) 260)
               "the tree keeps its last rectangles"))))
  (check-plan-in-window))

;;; 5. The agent --------------------------------------------------------------------

(defun write-png (picture path)
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
    (write-sequence (image:encode-image picture :png) stream))
  (check (equalp (image:image-pixels picture)
                 (image:image-pixels (image:convert-image (image:decode-image path) :rgba)))
         "the file decodes to the picture"))

(defun demo-agent (directory)
  (banner "5. The same window, used by an agent on another thread")
  (out "its policy: everything but a click on main/bar/unload")
  (write-png (agent-scene) (merge-pathnames "frame.png" directory))
  (out "the agent's last picture is frame.png"))

;;; 6. Props and facts of nodes ------------------------------------------------------

(defun demo-node-props ()
  (banner "6. What a node says of itself, and what the backend says of it")
  (with-stage (stage (make-instance 'depot) :images #'plan-image :name "depot")
    (let ((run (stage-run stage)))
      (ui:ui-act *parcels-path* :select :value '(2) :run run)
      (ui:ui-act '("main" "bar" "send") :click :run run)
      (settle stage)
      (out "ui-node-props of the van:~%  ~s" (ui:ui-node-props '("main" "van") :run run))
      (let ((props (ui:ui-node-props '("main" "send" "key") :run run)))
        (out "of the carrier key: :value ~s, :read-only ~s, :a11y ~s" (getf props :value)
             (getf props :read-only) (getf props :a11y))
        (check (eq (getf props :value) :redacted) "a secret is redacted"))
      (out "ui-node-facts: ~s" (ui:ui-node-facts run))
      (check (= (pane-width stage)
                (floor (third (core:rendered-rectangle run '("main" "panes" "work")))))
             "the fact is the width in the picture")
      (let ((choice (first (ui:ui-choices :run run))))
        (out "ui-choices: ~s of ~s at ~a~%  because ~s" (getf choice :chosen)
             (getf choice :alternatives) (ui:ui-path-string (getf choice :path))
             (getf choice :because))
        (check (getf choice :because) "the choice names the fact it stands on")))))

;;; 7. RUN-UI, as a program uses the backend -----------------------------------------

(defun demo-loop ()
  (banner "7. The same program under run-ui")
  (let* ((backend (backend:make-impeller-backend :visible nil :scheme :light
                                                 :width +width+ :height +height+
                                                 :images #'plan-image))
         (answer nil)
         (thread (bt:make-thread
                  (lambda ()
                    (setf answer (handler-case
                                     (ui:run-ui (make-instance 'depot) :backend backend
                                                :name "depot" :agent-access :act)
                                   (error (condition) condition))))
                  :name "ui")))
    (loop repeat 500 until (ui:find-ui-run "depot") do (sleep 0.02))
    (ui:ui-wait-for '(:role :progressbar) :run "depot" :timeout 10)
    (ui:ui-act *parcels-path* :select :value '(0) :run "depot")
    (sleep 0.5)
    (flet ((frames () (getf (backend:impeller-frame-statistics backend) :frames)))
      (let ((before (frames)))
        (sleep 0.5)
        (check (plusp before) "frames were drawn")
        (check (= before (frames)) "an idle window draws nothing")))
    (ui:ui-stop (ui:find-ui-run "depot"))
    (bt:join-thread thread)
    (out "run-ui returned the model: ~s ~s" :picked (and (listp answer) (getf answer :picked)))
    (check (and (listp answer) (equal (getf answer :picked) "P-101")) "with what the agent picked")
    (check (loop for (nil count) on (backend:impeller-backend-resources backend) by #'cddr
                 always (eql count 0))
           "nothing native is left")))

;;; Entry points ----------------------------------------------------------------------

(defclass refusal-log () ()
  (:documentation "A log backend that prints refusals without the time."))

(defmethod log:backend-log ((backend refusal-log) level logger-name message
                            &key fields layout format)
  (declare (ignore logger-name layout format))
  (out "  log ~(~a~): ~a ~s" level message fields))

(defun quiet-log ()
  "Only refusals are logged, on every thread."
  (setf log:*log-backend* (make-instance 'refusal-log)
        log:*log-async* nil
        log:*log-level* :warn))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

(defparameter *systems*
  '("ui-backend-impeller" "ui-protocol" "ui-layout" "canvas-protocol" "canvas-backend-impeller"
    "cl-stack-impeller" "cl-stack-sdl3" "policy-protocol" "image-protocol"))

(defun run-demos (&key (directory (asdf:system-source-directory
                                   "harness-demos-ui-impeller-widgets")))
  "Run every section; frame.png is written to DIRECTORY. -> true when no check failed."
  (setf *checks* 0 *mismatches* 0)
  (quiet-log)
  (let ((*package* (find-package '#:common-lisp-user))
        (*print-pretty* nil))
    (out "Systems from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~]."
         (remove-if-not #'checkout-p *systems*))
    (out "~{~a ~a~^, ~}" (loop for name in *systems*
                               append (list name (asdf:component-version
                                                  (asdf:find-system name)))))
    (out "~a ~a, ~a" (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (demo-gallery)
    (demo-gallery-pointer)
    (demo-layout)
    (demo-person)
    (demo-agent directory)
    (demo-node-props)
    (demo-loop)
    (banner "Summary")
    (out "~d checks, ~d mismatches" *checks* *mismatches*)
    (zerop *mismatches*)))

(defun main ()
  "RUN-DEMOS. Returns normally when every check held, and signals an error otherwise."
  (run-demos)
  (stop-on-mismatch)
  (values))
