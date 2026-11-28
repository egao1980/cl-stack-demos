;;;; ui-protocol 0.2.0 (U0) on its headless backend.
;;;;
;;;; The headless backend applies the reconciler's ops to a Lisp tree, logs them
;;;; and runs on a virtual clock, so the same program gives the same op log on
;;;; every OS without a display. These are the ops a webview (U1) or IUP (U2)
;;;; backend receives. Every value printed comes from this run; the self-checks
;;;; compare it with what the brief (cl-stack docs/capabilities/ui.md) says, and
;;;; the summary counts the mismatches.

(in-package #:harness-demos-ui-headless)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defmacro with-ui-printing (() &body body)
  "Print symbols as the program writes them: STACK-UI names unqualified, lower case."
  `(let ((*package* (find-package '#:stack-ui))
         (*print-case* :downcase)
         (*print-right-margin* 100))
     ,@body))

(defun print-ops (ops)
  (with-ui-printing ()
    (if ops
        (dolist (op ops) (out "    ~s~%" op))
        (out "    (no ops)~%"))))

(defun op-kinds (ops)
  (remove-duplicates (mapcar #'first ops) :from-end t))

;;; The native state: snapshots (class key props children) ---------------------

(defun snap-at (run key-path)
  "The snapshot mounted at KEY-PATH, or NIL."
  (let ((nodes (headless:ui-snapshot run)) (found nil))
    (dolist (key key-path found)
      (setf found (find key nodes :key #'second :test #'equal))
      (unless found (return nil))
      (setf nodes (fourth found)))))

(defun snap-prop (run key-path prop)
  (cdr (assoc prop (third (snap-at run key-path)))))

(defun child-keys (run key-path)
  (mapcar #'second (fourth (snap-at run key-path))))

(defun print-tree (run)
  "The native tree as an outline: class, key, and the prop that names it."
  (with-ui-printing ()
    (labels ((walk (snap depth)
               (destructuring-bind (class key props children) snap
                 (let ((shown (loop for p in '(:title :string :label :value)
                                    for cell = (assoc p props)
                                    when (and cell (cdr cell)) return cell)))
                   (out "    ~a~s ~s~@[  ~s~]~%"
                        (make-string (* 2 depth) :initial-element #\Space) class key shown))
                 (dolist (c children) (walk c (1+ depth))))))
      (dolist (root (headless:ui-snapshot run)) (walk root 0)))))

;;; The gallery: a script, then the checks -------------------------------------

(defun run-script (run script)
  (dolist (step script)
    (ecase (first step)
      (:fire (destructuring-bind (key-path event &rest payload) (rest step)
               (apply #'headless:ui-fire run key-path event payload)
               (headless:ui-step run)))
      (:advance (headless:ui-advance run (second step))))))

(defun failed-checks (run checks)
  (remove-if (lambda (c)
               (ecase (first c)
                 (:prop (destructuring-bind (path prop value) (rest c)
                          (equal value (snap-prop run path prop))))
                 (:children (destructuring-bind (path keys) (rest c)
                              (equal keys (child-keys run path))))
                 (:absent (null (snap-at run (second c))))
                 (:quit-p (eq (second c) (and (headless:ui-quit-p run) t)))))
             checks))

;;; A UI thread pump: other threads' UI-CALL and UI-SEND wait for a batch ------

(defun pump-until (run predicate &key (timeout 10))
  "Run batches on this (the UI) thread until PREDICATE is true; NIL after TIMEOUT."
  (let ((deadline (+ (get-internal-real-time) (* timeout internal-time-units-per-second))))
    (loop
      (headless:ui-step run)
      (when (funcall predicate) (return t))
      (when (> (get-internal-real-time) deadline) (return nil))
      (sleep 0.005))))

(defun thread-label (thread)
  (if (eq thread (bt:current-thread))
      (format nil "~a (the UI thread)" (bt:thread-name thread))
      (bt:thread-name thread)))

;;; 1. Every gallery program through its script ---------------------------------

(defun demo-gallery ()
  (out "Each gallery program is mounted on a fresh headless backend, its script is~%~
        applied (a :fire step is a native event then one batch, :advance moves the~%~
        virtual clock), and its checks are compared with the native state.~%~%")
  (dolist (name (gallery:gallery-names))
    (let* ((run (headless:make-headless-ui (gallery:gallery-program name)))
           (mount (length (headless:ui-ops run :clear t)))
           (script (gallery:gallery-script name))
           (checks (gallery:gallery-checks name)))
      (run-script run script)
      (let ((failed (failed-checks run checks)))
        (out "  ~(~12a~) first mount ~3d ops, ~2d script steps, ~3d ops after, ~d checks, failed ~s~%"
             name mount (length script) (length (headless:ui-ops run)) (length checks) failed)
        (check failed nil (format nil "~(~a~) checks" name))))))

;;; 2. The op log of a first mount and an update --------------------------------

(defun demo-ops ()
  (let ((run (headless:make-headless-ui (gallery:gallery-program :counter))))
    (out "The counter's first mount. Handle 0 is the app; each node is created with its~%~
          props, its children are inserted, then the window goes under the app:~%~%")
    (let ((ops (headless:ui-ops run :clear t)))
      (print-ops ops)
      (check (op-kinds ops) '(:create :insert) "first mount op kinds")
      (check (count :create ops :key #'first) 4 "four nodes created"))
    (out "~%The native tree:~%")
    (print-tree run)
    (out "~%\"-\" is disabled while the count is 0, so its click is dropped (UI-FIRE -> ~s);~%~
          UI-STEP then processes ~d messages and applies no ops.~%"
         (headless:ui-fire run '("main" "dec") :click)
         (headless:ui-step run))
    (check (headless:ui-ops run :clear t) nil "a dropped event: no ops")
    (let ((message (headless:ui-fire run '("main" "inc") :click)))
      (out "~%Click \"+\": UI-FIRE queues ~s, UI-STEP processes ~d message. The update is~%~
            two :set ops, the text and the \"-\" button's :enabled; nothing is re-created:~%~%"
           message (headless:ui-step run)))
    (let ((ops (headless:ui-ops run :clear t)))
      (print-ops ops)
      (check (op-kinds ops) '(:set) "an update is only :set ops")
      (check (length ops) 2 "two props changed"))
    (dotimes (i 3) (headless:ui-fire run '("main" "inc") :click))
    (out "~%Three more clicks before the next step are one batch: UI-STEP processes ~d~%~
          messages, then one view and one reconcile. The text changes once:~%~%"
         (headless:ui-step run))
    (let ((ops (headless:ui-ops run :clear t)))
      (print-ops ops)
      (check ops '((:set 2 :string "Count: 4")) "one :set for a batch of three"))))

;;; 3. A keyed reorder -----------------------------------------------------------

(defun demo-reorder ()
  (let ((run (headless:make-headless-ui (gallery:gallery-program :todo))))
    (dolist (title '("write the brief" "seal the contract" "ship U0"))
      (headless:ui-fire run '("main" "new") :change title)
      (headless:ui-fire run '("main" "new") :submit)
      (headless:ui-step run))
    (headless:ui-ops run :clear t)
    (let* ((keys (child-keys run '("main" "items")))
           (handles (mapcar (lambda (k) (ui:ui-handle run (list "main" "items" k))) keys)))
      (out "Three items, keyed by their id (the row stack's :KEY):~%")
      (print-tree run)
      (out "~%  item keys ~s, mounted at handles ~s~%" keys handles)
      (headless:ui-fire run '("main" "reverse") :click)
      (headless:ui-step run)
      (out "~%Click \"Reverse\". The keys say these are the same rows, so the reconciler~%~
            moves them (:remove + :insert on the same handles) and creates nothing:~%~%")
      (let ((ops (headless:ui-ops run :clear t))
            (new-keys (child-keys run '("main" "items"))))
        (print-ops ops)
        (out "~%  item keys now ~s, at handles ~s~%" new-keys
             (mapcar (lambda (k) (ui:ui-handle run (list "main" "items" k))) new-keys))
        (check new-keys (reverse keys) "reversed order")
        (check (mapcar (lambda (k) (ui:ui-handle run (list "main" "items" k))) new-keys)
               (reverse handles) "each row keeps its handle")
        (check (set-difference (op-kinds ops) '(:remove :insert)) nil "only moves")
        (check (count :create ops :key #'first) 0 "no :create"))
      (headless:ui-fire run (list "main" "items" (second keys) "remove") :click)
      (headless:ui-step run)
      (out "~%Remove the middle row (key ~s): one :remove and one :destroy of its handle;~%~
            the native subtree under it goes with it:~%~%" (second keys))
      (let ((ops (headless:ui-ops run :clear t)))
        (print-ops ops)
        (check ops `((:remove ,(ui:ui-handle run '("main" "items")) ,(second handles))
                     (:destroy ,(second handles)))
               "remove and destroy one row")
        (check (child-keys run '("main" "items")) (list (third keys) (first keys))
               "two rows left")))))

;;; 4. UI-CALL and UI-SEND from another thread ----------------------------------

(define-condition lookup-failed (error) ()
  (:report "the lookup failed on the UI thread"))

(defun demo-threads ()
  (let* ((run (headless:make-headless-ui (gallery:gallery-program :counter)))
         (lock (bt:make-lock "demo")) (done nil) (lines '()))
    (flet ((note (control &rest args)
             (bt:with-lock-held (lock) (push (apply #'format nil control args) lines))))
      (out "A worker thread asks the UI thread for its model with (UI-CALL f :WAIT T),~%~
            sends three :INC messages with UI-SEND, reads the model again with UI-MODEL,~%~
            and makes a UI-CALL whose function signals. This thread runs batches meanwhile.~%~%")
      (bt:make-thread
       (lambda ()
         (unwind-protect
              (progn
                (destructuring-bind (thread model)
                    (ui:ui-call (lambda () (list (bt:current-thread) (ui:ui-model)))
                                :run run :wait t)
                  (note "UI-CALL :WAIT T ran on ~a, model ~s" (bt:thread-name thread) model))
                (dotimes (i 3) (ui:ui-send :inc run))
                (note "sent :INC three times")
                (note "UI-MODEL -> ~s" (ui:ui-model run))
                (handler-case (ui:ui-call (lambda () (error 'lookup-failed)) :run run :wait t)
                  (lookup-failed (c)
                    (note "UI-CALL re-signalled ~s here: ~a" (type-of c) c))))
           (bt:with-lock-held (lock) (setf done t))))
       :name "demo worker")
      (let ((ok (pump-until run (lambda () (bt:with-lock-held (lock) done)))))
        (check ok t "the worker finished"))
      (dolist (line (reverse lines))
        (out "  [demo worker] ~a~%" line))
      (out "~%  this thread: ~a~%" (thread-label (bt:current-thread)))
      (out "  the counter's text: ~s~%" (snap-prop run '("main" "count") :string))
      (check (snap-prop run '("main" "count") :string) "Count: 3" "three sends arrived")
      (check (length lines) 4 "four worker lines")
      (out "~%A UI-thread operation called from the worker signals UI-WRONG-THREAD:~%")
      (let ((result nil))
        (bt:join-thread
         (bt:make-thread
          (lambda ()
            (setf result (handler-case (progn (headless:ui-step run) :no-error)
                           (ui:ui-wrong-thread (c)
                             (list (type-of c) (ui:ui-error-operation c))))))
          :name "demo worker 2"))
        (with-ui-printing () (out "  UI-STEP from \"demo worker 2\" -> ~s~%" result))
        (check result '(ui:ui-wrong-thread headless:ui-step) "wrong thread")))))

;;; 5. A restart used live: RETRY-MESSAGE after redefining UI-UPDATE ----------

(defclass meter () ()
  (:documentation "Logs 100 / reading for each reading. Its first UI-UPDATE has a bug."))

(defmethod ui:ui-init ((p meter))
  (values '() nil))

(defmethod ui:ui-view ((p meter) model)
  (ui:window (list (ui:text (format nil "~{~a~^ ~}" model) :key "log"))
             :key "main" :title "Meter"))

(defun install-buggy-update ()
  (defmethod ui:ui-update ((p meter) model message)
    (values (append model (list (/ 100 message))) nil)))

(defun install-fixed-update ()
  (defmethod ui:ui-update ((p meter) model message)
    (values (append model (list (if (zerop message) :off-scale (/ 100 message)))) nil)))

(defun ui-restart-names (condition)
  (loop for r in (compute-restarts condition)
        for name = (restart-name r)
        when (and name (member (symbol-package name)
                               (list (find-package '#:stack-ui) (find-package '#:cl))))
          collect name))

(defun demo-restart ()
  (install-buggy-update)
  (let ((run (headless:make-headless-ui (make-instance 'meter)))
        (seen nil))
    (out "The METER program logs 100 / reading. Its UI-UPDATE divides by zero on a~%~
          reading of 0. Three readings are queued: 4, 0, 5.~%~%")
    (dolist (r '(4 0 5)) (ui:ui-send r run))
    (let ((processed
            (handler-bind
                ((ui:ui-update-error
                   (lambda (c)
                     (setf seen t)
                     (with-ui-printing ()
                       (out "  signalled: ~s~%  report:    ~a~%" (type-of c) c)
                       (out "  message ~s, cause ~s, program ~s, model so far ~s~%"
                            (ui:ui-error-ui-message c) (type-of (ui:ui-error-cause c))
                            (type-of (ui:ui-error-program c)) (ui:ui-model run))
                       (out "  restarts:  ~s~%" (ui-restart-names c)))
                     (check (subsetp '(ui:retry-message ui:skip-message ui:abort-run)
                                     (ui-restart-names c))
                            t "the three restarts")
                     (out "~%  The live fix: redefine UI-UPDATE (a 0 reading is :OFF-SCALE),~%  ~
      then invoke RETRY-MESSAGE. The run is not restarted.~%")
                     (install-fixed-update)
                     (invoke-restart 'ui:retry-message))))
              (headless:ui-step run))))
      (check seen t "UI-UPDATE-ERROR was signalled")
      (with-ui-printing ()
        (out "~%  UI-STEP processed ~d messages in that batch; model ~s~%" processed (ui:ui-model run)))
      (out "  the log text: ~s~%" (snap-prop run '("main" "log") :string))
      (check (ui:ui-model run) '(25 :off-scale 20) "the message ran again on the new method")
      (check processed 3 "the batch went on after the retry")
      (ui:ui-send 0 run)
      (headless:ui-step run)
      (out "  a later reading of 0, no handler needed now: ~s~%" (snap-prop run '("main" "log") :string)))))

;;; 6. A11Y-VIOLATIONS of the unlabelled program -------------------------------

(defun demo-a11y ()
  (let* ((program (gallery:gallery-program :unlabelled))
         (tree (ui:ui-view program (ui:ui-init program))))
    (out "The unlabelled gallery program's view. A11Y-VIOLATIONS scans a tree the way~%~
          canvas's CSP-VIOLATIONS scans a page: an interactive node with no accessible~%~
          name, or an image with neither label nor description, is a violation.~%~%")
    (let ((run (headless:make-headless-ui program)))
      (print-tree run))
    (let ((violations (ui:a11y-violations tree)))
      (out "~%  (a11y-violations tree) ->~%")
      (with-ui-printing ()
        (dolist (v violations) (out "    ~s~%" v)))
      (check violations '((:kind :unnamed :key-path ("main" "icon-button"))
                          (:kind :unnamed :key-path ("main" "search"))
                          (:kind :unnamed-image :key-path ("main" "canvas")))
             "the three violations")
      (out "~%  \"labelled-by-a11y\" and \"named-canvas\" pass: their :A11Y :LABEL names them.~%"))
    (let ((clean (loop for name in (gallery:gallery-names)
                       for p = (gallery:gallery-program name)
                       unless (ui:a11y-violations (ui:ui-view p (ui:ui-init p)))
                         collect name)))
      (out "  gallery programs with no violations in their first view: ~{~(~s~)~^ ~}~%" clean)
      (check (length clean) (1- (length (gallery:gallery-names))) "all others are clean"))))

;;; Entry point -------------------------------------------------------------------

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~a (ui-protocol/headless, ui-protocol/gallery), canvas-protocol ~a~%(~a ~a)~%"
       (system-version "ui-protocol") (system-version "canvas-protocol")
       (lisp-implementation-type) (lisp-implementation-version))
  (section "1. Every gallery program through its script on the headless backend"
    (demo-gallery))
  (section "2. The op log of a first mount and an update (counter)"
    (demo-ops))
  (section "3. A keyed reorder (todo)"
    (demo-reorder))
  (section "4. UI-CALL and UI-SEND from another thread (counter)"
    (demo-threads))
  (section "5. A restart used live: RETRY-MESSAGE after redefining UI-UPDATE"
    (demo-restart))
  (section "6. A11Y-VIOLATIONS of the unlabelled program"
    (demo-a11y))
  (banner "Summary")
  (out "~d checks, ~d mismatches, sections stopped: ~s~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (finish-output)
  (and (zerop *mismatches*) (null *failed-sections*)))
