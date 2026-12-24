;;;; ui-backend-iup 0.1.0: ui-protocol 0.3.0 on IUP 4 native widgets.
;;;;
;;;; Every gallery program runs in a real native window, shown without taking
;;;; the focus. This thread is IUP's UI thread and blocks in RUN-UI; a second
;;;; thread drives the program by key path (UI-ACT) and reads the native state
;;;; back (IUP-NATIVE-HANDLE through UI-CALL). A headless twin takes the same
;;;; steps: the two agent trees must stay equal. Then the failure paths: the
;;;; missing native library and its restarts, and UI-CAPTURE refused.
;;;; Brief: cl-stack docs/capabilities/ui.md, "IUP binding and backend rules (U2)".

(in-package #:harness-demos-ui-iup)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defparameter *program-timeout* 60
  "Seconds one program may stay in the IUP main loop before the watchdog ends it.")

(defun out (control &rest args)
  (let ((*print-pretty* nil))
    (apply #'format t control args)))

(defun banner (title)
  (out "~&~%== ~a ==~%" title))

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

(defun show (form-text value)
  "Print a call and its value. Returns VALUE."
  (out "~a~%  => ~s~%" form-text value)
  value)

(defun wait-until (predicate &key (timeout 5))
  "Poll PREDICATE every 10 ms. -> its true value, or NIL after TIMEOUT seconds."
  (loop with deadline = (+ (get-internal-real-time)
                           (* timeout internal-time-units-per-second))
        do (let ((value (funcall predicate)))
             (when value (return value)))
           (when (> (get-internal-real-time) deadline) (return nil))
           (sleep 0.01)))

(defun short-path (path)
  "PATH as text, with the cl-stack-iup directory, the temp directory and the
home directory replaced by <cl-stack-iup>, <tmp> and ~."
  (let ((name (substitute #\/ #\\ (namestring path))))
    (loop for (root . short) in (list (cons (asdf:system-source-directory "cl-stack-iup")
                                            "<cl-stack-iup>/")
                                      (cons (uiop:temporary-directory) "<tmp>/")
                                      (cons (user-homedir-pathname) "~/"))
          for prefix = (namestring root)
          when (and (<= (length prefix) (length name))
                    (string-equal prefix name :end2 (length prefix)))
            do (return (concatenate 'string short (subseq name (length prefix))))
          finally (return name))))

;;; Every agent action is logged through log-protocol (harness/ui-agent prints
;;; the records). Here two runs take each step, so the records are dropped.

(defclass quiet-log (log:log-backend) ())

(defmethod log:backend-log ((b quiet-log) level logger-name message &key fields layout format)
  (declare (ignore level logger-name message fields layout format))
  nil)

(defmacro with-quiet-log (() &body body)
  `(let ((log:*log-backend* (make-instance 'quiet-log))
         (log:*log-async* nil))
     ,@body))

;;; The headless twin ---------------------------------------------------------

(defparameter +not-shown+ '(ui:chart canvas-protocol:chart ui:drawing-view)
  "What the IUP backend does not show: the headless twin refuses the same.")

(defun use-placeholder (condition)
  (let ((restart (find-restart 'ui:use-placeholder condition)))
    (when restart (invoke-restart restart))))

(defun make-twin (name)
  "The gallery program NAME on a headless backend that refuses +NOT-SHOWN+."
  (headless:make-headless-ui
   (gallery:gallery-program name)
   :backend (make-instance 'headless:headless-backend :refuse +not-shown+)
   :name (format nil "~(~a~)-twin" name) :agent-access :act))

(defun tree-text (run)
  (ui:ui-tree-text (ui:ui-tree :run run)))

(defun failed-checks (twin checks)
  "The gallery CHECKS that do not hold on the headless TWIN."
  (let ((roots (headless:ui-snapshot twin)))
    (flet ((node-at (path)
             (let ((nodes roots) (found nil))
               (dolist (key path found)
                 (setf found (find key nodes :key #'second :test #'equal))
                 (unless found (return nil))
                 (setf nodes (fourth found))))))
      (loop for check in checks
            unless (ecase (first check)
                     (:prop (destructuring-bind (path prop value) (rest check)
                              (let ((node (node-at path)))
                                (and node (equal value (cdr (assoc prop (third node))))))))
                     (:children (destructuring-bind (path keys) (rest check)
                                  (let ((node (node-at path)))
                                    (and node (equal keys (mapcar #'second (fourth node)))))))
                     (:absent (null (node-at (second check))))
                     (:quit-p (eq (and (headless:ui-quit-p twin) t) (second check))))
              collect check))))

;;; A run in the IUP main loop, driven from a second thread --------------------

(defun call-in-loop (name program driver &key (timeout *program-timeout*))
  "RUN-UI of PROGRAM under NAME on this thread, which becomes IUP's UI thread,
its windows shown without activation. Once the run is live, DRIVER is called
with it on a second thread; when DRIVER returns the run is stopped, which closes
its windows. A watchdog ends the loop after TIMEOUT seconds.
-> (values status result loop-error): STATUS :ok (RESULT what DRIVER returned),
:error (RESULT the condition), :not-started or :timeout; LOOP-ERROR the error
RUN-UI itself ended with, or NIL."
  (let* ((backend (backend:make-iup-backend :show :inactive :native-dialogs nil))
         (lock (bt:make-lock "ui-iup demo"))
         (stream *standard-output*)
         (returned nil) (result nil) (status nil) (loop-error nil))
    (flet ((returned-p () (bt:with-lock-held (lock) returned))
           (finish (r s)
             (bt:with-lock-held (lock) (unless status (setf result r status s)))))
      (let ((driver-thread
              (bt:make-thread
               (lambda ()
                 (let* ((*standard-output* stream)
                        (run (wait-until (lambda ()
                                           (or (returned-p)
                                               (let ((r (ui:find-ui-run name)))
                                                 (and r (ui:ui-run-live-p r) r))))
                                         :timeout 10)))
                   (with-quiet-log ()
                     (if (typep run 'ui:ui-run)
                         (unwind-protect
                              (handler-case (finish (funcall driver run) :ok)
                                (error (c) (finish c :error)))
                           (when (ui:ui-run-live-p run)
                             (ignore-errors (ui:ui-stop run))))
                         (finish nil :not-started)))))
               :name "ui-iup demo driver"))
            (watchdog
              (bt:make-thread
               (lambda ()
                 (unless (wait-until #'returned-p :timeout timeout)
                   (bt:with-lock-held (lock) (setf status :timeout))
                   (ignore-errors (ui:backend-quit backend))))
               :name "ui-iup demo watchdog")))
        (unwind-protect
             (handler-case
                 (with-quiet-log ()
                   (handler-bind ((ui:ui-unsupported-node #'use-placeholder))
                     (ui:run-ui program :backend backend :name name :agent-access :act)))
               (error (c) (setf loop-error c)))
          (bt:with-lock-held (lock) (setf returned t))
          (unless (wait-until (lambda () (not (bt:thread-alive-p driver-thread))) :timeout 10)
            (ignore-errors (bt:destroy-thread driver-thread)))
          (bt:join-thread watchdog))
        (bt:with-lock-held (lock) (values status result loop-error))))))

(defun condition-line (condition)
  "CONDITION as one line with no object addresses in it."
  (if (typep condition 'ui:ui-backend-error)
      (format nil "ui-backend-error in ~s, cause: ~a"
              (ui:ui-error-operation condition) (ui:ui-error-cause condition))
      (format nil "~a (~s)" condition (type-of condition))))

;;; Native state, read on the UI thread ----------------------------------------

(defun on-ui-thread (run thunk)
  "Call THUNK on RUN's UI thread, float traps masked. -> its value."
  (ui:ui-call (lambda () (iup:with-iup-float-traps (funcall thunk))) :run run :wait t))

(defun native (run key-path attribute &optional (part :control))
  "-> (iup-class value) of ATTRIBUTE of PART of the node at KEY-PATH, or NIL when
there is no such element."
  (on-ui-thread run
                (lambda ()
                  (let ((ih (backend:iup-native-handle run key-path :part part)))
                    (when ih
                      (list (ffi:iup-get-class-name ih)
                            (ffi:iup-get-attribute ih attribute)))))))

(defun show-native (run key-path attribute expected &optional (part :control))
  "Print one native attribute and check it. -> true when it is EXPECTED."
  (destructuring-bind (&optional class value) (native run key-path attribute part)
    (out "  native ~a [~{~a~^ ~}]~@[ ~(~s~)~] ~a = ~s~%"
         (or class "(no element)") key-path (unless (eq part :control) part) attribute value)
    (equal (check value expected (format nil "~a of ~s" attribute key-path)) expected)))

(defun shown-windows (run)
  "Wait until every window of RUN is on screen. -> ((key-path width height) ...):
the client size of each, which the OS reported to the run when it showed the
window (RESIZE_CB)."
  (loop for path in (ui:ui-find :run run :role :window)
        do (wait-until (lambda () (equal (second (native run path "VISIBLE")) "YES")) :timeout 3)
        collect (let* ((size (second (native run path "CLIENTSIZE")))
                       (x (position #\x size)))
                  (list path
                        (parse-integer size :end x)
                        (parse-integer size :start (1+ x))))))

(defun fire-window-event (run key-path event payload)
  "Deliver a platform report to the window at KEY-PATH as IUP does: through the
callback IUP holds for it. No synthetic input, and the focus stays where it is."
  (on-ui-thread
   run
   (lambda ()
     (let ((window (backend:iup-native-handle run key-path)))
       (flet ((callback (name)
                (let ((pointer (ffi:iup-get-callback window name)))
                  (when (cffi:null-pointer-p pointer)
                    (error "no ~a callback on the window ~s" name key-path))
                  pointer)))
         (ecase event
           (:resize (cffi:foreign-funcall-pointer
                     (callback "RESIZE_CB") ()
                     :pointer window :int (first payload) :int (second payload) :int))
           (:focus (cffi:foreign-funcall-pointer
                    (callback "FOCUS_CB") ()
                    :pointer window :int (if (first payload) 1 0) :int))
           (:drop (loop with files = (first payload)
                        for file in files
                        for left downfrom (1- (length files))
                        do (cffi:foreign-funcall-pointer
                            (callback "DROPFILES_CB") ()
                            :pointer window :string file :int left :int 0 :int 0 :int)))))))))

;;; The script steps -----------------------------------------------------------

(defun act (run step)
  "UI-ACT for an (:act key-path action [value]) step. -> what UI-ACT returned,
or (:refused reason) for an action skipped with SKIP-ACTION (the counter's
script clicks a disabled button)."
  (destructuring-bind (path action &optional value) (rest step)
    (let ((refused nil))
      (handler-bind ((ui:ui-not-actionable
                       (lambda (c)
                         (let ((restart (find-restart 'ui:skip-action c)))
                           (when restart
                             (setf refused (ui:ui-error-reason c))
                             (invoke-restart restart))))))
        (let ((result (ui:ui-act path action :value value :run run)))
          (if refused (list :refused refused) result))))))

(defun twin-step (twin step)
  (ecase (first step)
    (:act (act twin step))
    (:fire (destructuring-bind (path event &rest payload) (rest step)
             (apply #'headless:ui-fire twin path event payload)
             (headless:ui-step twin)))
    (:advance (headless:ui-advance twin (second step)))))

(defun iup-step (run step)
  "STEP on the IUP run, from the driver thread. -> what to print for it."
  (ecase (first step)
    (:act (act run step))
    (:fire (destructuring-bind (path event &rest payload) (rest step)
             (if path
                 (fire-window-event run path event payload)
                 ;; app events and shortcuts are not delivered natively in 0.1
                 (on-ui-thread run (lambda () (apply #'ui:ui-dispatch run 0 event payload))))
             (if path :native-callback :ui-dispatch)))
    (:advance :real-time)))

(defun settled-p (run step expected changed-p)
  "Whether the IUP run's tree reads EXPECTED (the twin's tree after STEP).
CHANGED-P: whether STEP changed the twin. Timers run in real time here."
  (if (and (eq (first step) :advance) (not changed-p))
      (progn (sleep 1.3) (equal expected (tree-text run)))
      (and (wait-until (lambda () (equal expected (tree-text run)))
                       :timeout (if (eq (first step) :advance) (+ 5 (second step)) 3))
           t)))

;;; 1. The gallery in native windows -------------------------------------------

(defparameter +probes+
  '((:counter ("main" "count") "TITLE" "Count: 2")
    (:counter ("main" "dec") "ACTIVE" "YES")
    (:form ("main" "profile" "name") "VALUE" "Ada")
    (:form ("main" "profile" "name") "TITLE" "Name" :label)
    (:form ("main" "profile" "news") "VALUE" "ON")
    (:form ("main" "profile" "color") "VALUE" "2")
    (:form ("main" "status") "TITLE" "Saved Ada, 36, on, green")
    (:todo ("main" "items" 3 "title") "TITLE" "c")
    (:todo ("main" "new") "VALUE" "")
    (:browser ("main" "picked") "TITLE" "Picked: Bob")
    (:browser ("main" "more") "STATE" "OPEN")
    (:browser ("main" "tabs") "VALUEPOS" "0")
    (:browser ("main" "tabs" "people") "NUMLIN" "1")
    (:windows ("main" "status") "TITLE" "size=(800 600) focus=T files=2 answer=NO")
    (:windows ("main" "bar" "file" "open") "TITLE" "Open...	Ctrl+o")
    (:windows ("tray") "TITLE" "Gallery")
    (:clock ("main" "ticks") "TITLE" "3")
    (:clock ("main" "toggle") "TITLE" "Start")
    (:unlabelled ("main" "search") "VALUE" "")
    (:unlabelled ("main" "canvas") "ACTIVE" "YES"))
  "(program key-path attribute expected [part]): native state read back after
the script, by the mapping table of the U2 contract.")

(defun drive-program (name run trees)
  "Driver thread: the script of the gallery program NAME on RUN and on a headless
twin. -> (:steps n :equal n :checks n :failed-checks list :native-ok boolean
:live boolean). TREES: print UI-TREE-TEXT before and after."
  (handler-bind ((ui:ui-unsupported-node #'use-placeholder))
    (let ((twin (make-twin name))
          (checks (gallery:gallery-checks name))
          (steps 0) (equal-steps 0) (native-ok t))
      (unwind-protect
           (flet ((compare (step before)
                    (let* ((expected (tree-text twin))
                           (ok (settled-p run step expected (not (equal before expected)))))
                      (incf steps)
                      (if ok
                          (incf equal-steps)
                          (out "  !! the tree differs from the headless twin's:~%~a~&  !! expected:~%~a~&"
                               (tree-text run) expected))
                      (check ok t (format nil "tree after ~s" step)))))
             (loop for (window width height) in (shown-windows run)
                   do (unless (show-native run window "VISIBLE" "YES") (setf native-ok nil))
                      (out "  native dialog [~{~a~^ ~}] CLIENTSIZE = \"~dx~d\"~%" window width height)
                      ;; a shown window reports its size; the twin's window gets the same report
                      (headless:ui-fire twin window :resize width height)
                      (headless:ui-step twin))
             (compare '(:mount) nil)
             (when trees (out "~a" (tree-text run)))
             (dolist (step (gallery:gallery-agent-script name))
               (let ((before (tree-text twin)))
                 (twin-step twin step)
                 (out "  ~s~%    => ~s~%" step (iup-step run step))
                 (compare step before)))
             (when trees (out "~a" (tree-text run)))
             (loop for (program path attribute expected part) in +probes+
                   when (eq program name)
                     do (unless (show-native run path attribute expected (or part :control))
                          (setf native-ok nil)))
             (list :steps steps :equal equal-steps
                   :checks (length checks) :failed-checks (failed-checks twin checks)
                   :native-ok native-ok :live (ui:ui-run-live-p run)))
        (ignore-errors (ui:ui-stop twin))))))

(defun show-program (name &key trees)
  "The gallery program NAME in a native window. -> (values ok equal-steps steps)."
  (out "~%-- ~(~a~) --~%" name)
  (multiple-value-bind (status result loop-error)
      (call-in-loop (string-downcase name) (gallery:gallery-program name)
                    (lambda (run) (drive-program name run trees)))
    (let ((left (ui:find-ui-run (string-downcase name)))
          (iup-was-open (iup:close-iup)))
      (check (and loop-error (condition-line loop-error)) nil
             (format nil "RUN-UI of ~(~a~) ended with an error" name))
      (cond ((eq status :ok)
             (destructuring-bind (&key steps equal checks failed-checks native-ok live) result
               (out "  ~(~a~): ~d of ~d steps equal to the headless twin, gallery-checks ~d of ~d~@[, failed ~s~]~%"
                    name equal steps (- checks (length failed-checks)) checks failed-checks)
               (out "  after the script the run was ~:[stopped~;live~]; now ~:[stopped~;still live~], IUP ~:[closed~;was left open~]~%"
                    live (and left (ui:ui-run-live-p left)) iup-was-open)
               (check live t "run live after its script")
               (check iup-was-open nil "IUP closed with the run")
               (values (and (= equal steps) (null failed-checks) native-ok live
                            (not iup-was-open) (null loop-error))
                       equal steps)))
            (t
             (out "  !! ~(~a~) ended with ~s~@[: ~a~]~%"
                  name status (and (typep result 'condition) (condition-line result)))
             (check status :ok "program status")
             (values nil 0 (1+ (length (gallery:gallery-agent-script name)))))))))

(defun demo-gallery ()
  "-> true when every program passed."
  (out "Each window is shown with :show :inactive: it does not take the focus.~%")
  (out "One line per step: the step, then what UI-ACT returned (or how it was delivered).~%")
  (let ((names (gallery:gallery-names))
        (passed 0) (equal-steps 0) (steps 0))
    (dolist (name names)
      (multiple-value-bind (ok equal total) (show-program name :trees (eq name :form))
        (when ok (incf passed))
        (incf equal-steps equal)
        (incf steps total))
      (finish-output))
    (out "~%gallery on IUP: ~d of ~d programs, ~d of ~d steps~%"
         passed (length names) equal-steps steps)
    (check passed (length names) "programs passed")
    (= passed (length names))))

;;; 2. The missing native library ----------------------------------------------

(defun empty-directory ()
  "A new, empty directory under the temp directory."
  (let ((directory (merge-pathnames "harness-demos-ui-iup-empty/" (uiop:temporary-directory))))
    (ensure-directories-exist directory)
    (when (or (uiop:directory-files directory) (uiop:subdirectories directory))
      (error "~a is not empty" directory))
    directory))

(defun restarts-of (condition outer)
  "The names of the restarts offered for CONDITION that are not in OUTER."
  (mapcar #'restart-name (remove-if (lambda (r) (member r outer)) (compute-restarts condition))))

(defun demo-missing-library ()
  (let ((real (iup:iup-library-path))
        (empty (empty-directory))
        (outer (compute-restarts)))
    (unwind-protect
         (progn
           (out "(iup-platform)~%  => ~s~%" (iup:iup-platform))
           (out "(iup-library-path)~%  => ~a~%" (short-path real))
           (out "~%An empty directory has no library:~%(load-iup-library :directory ~s)~%"
                (short-path empty))
           (handler-case (iup:load-iup-library :directory empty)
             (iup:iup-library-not-found (c)
               (out "  iup-library-not-found (an iup-error? ~s)~%" (typep c 'iup:iup-error))
               (out "  platform ~s, overlay ~s~%  tried: ~{~a~^, ~}~%"
                    (iup:iup-library-not-found-platform c)
                    (iup:iup-library-not-found-overlay c)
                    (mapcar #'short-path (iup:iup-library-not-found-tried c)))
               (out "  report:~%~{    ~a~%~}"
                    (uiop:split-string
                     ;; the report names the files as the OS writes them
                     (let ((text (princ-to-string c))
                           (native (uiop:native-namestring empty)))
                       (loop for at = (search native text)
                             while at
                             do (setf text (concatenate 'string (subseq text 0 at)
                                                        (short-path empty)
                                                        (subseq text (+ at (length native))))))
                       text)
                     :separator '(#\Newline)))
               (check (iup:iup-library-not-found-platform c) (iup:iup-platform) "platform"))
             (:no-error (&rest values)
               (check values :signalled "load from an empty directory")))
           (out "~%A handler answers USE-VALUE with the real library file:~%")
           (let ((offered '()))
             (check (show "(handler-bind ((iup-library-not-found … (use-value real))) (load-iup-library :directory empty))"
                          (short-path
                           (handler-bind ((iup:iup-library-not-found
                                            (lambda (c)
                                              (setf offered (restarts-of c outer))
                                              (use-value real c))))
                             (iup:load-iup-library :directory empty))))
                    (short-path real) "use-value result")
             (out "  restarts offered: ~s~%" offered)
             (check offered '(use-value iup:retry continue) "restarts"))
           (out "~%RETRY searches again (still empty, so the second time the handler picks USE-VALUE):~%")
           (let ((signalled 0))
             (handler-bind ((iup:iup-library-not-found
                              (lambda (c)
                                (incf signalled)
                                (if (= signalled 1)
                                    (invoke-restart (find-restart 'iup:retry c))
                                    (use-value real c)))))
               (iup:load-iup-library :directory empty))
             (check (show "the condition was signalled this many times" signalled) 2 "retry"))
           (out "~%CONTINUE goes on without the library:~%")
           (check (show "(handler-bind ((iup-library-not-found #'continue)) (load-iup-library :directory empty))"
                        (handler-bind ((iup:iup-library-not-found #'continue))
                          (iup:load-iup-library :directory empty)))
                  nil "continue")
           (out "~%The library loaded at ASDF load is still the one in use:~%")
           (check (show "(check-iup-version)" (iup:check-iup-version))
                  (ffi:iup-header-version) "version")
           (check (iup:iup-library-path) real "library path" :test #'equalp))
      (uiop:delete-empty-directory empty))))

;;; 3. UI-CAPTURE is refused ---------------------------------------------------

(defun demo-capture ()
  (multiple-value-bind (status result)
      (call-in-loop
       "counter" (gallery:gallery-program :counter)
       (lambda (run)
         (let ((backend (ui:ui-run-backend run)))
           (out "(backend-capabilities backend)~%  => ~s~%" (ui:backend-capabilities backend))
           (out "(ui-capture '(\"main\") :run run)~%")
           (handler-case (ui:ui-capture '("main") :run run)
             (ui:ui-not-actionable (c)
               (out "  ui-not-actionable: reason ~s, action ~s, key path ~s~%"
                    (ui:ui-error-reason c) (ui:ui-error-action c) (ui:ui-error-key-path c))
               (out "  report: ~a~%" c)
               (ui:ui-error-reason c))
             (:no-error (&rest values) (list :returned values))))))
    (check status :ok "capture run status")
    (check result :unsupported "capture reason")
    (check (iup:close-iup) nil "IUP closed with the run")))

;;; Entry point ----------------------------------------------------------------

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

(defun os-name ()
  "Windows 11 reports itself as 10.0 with a build number from 22000."
  (let* ((version (software-version))
         (build (and version (uiop:os-windows-p)
                     (parse-integer version :start (1+ (or (position #\. version :from-end t) -1))
                                            :junk-allowed t))))
    (format nil "~a~@[ (~a)~]"
            (cond ((null build) (software-type))
                  ((>= build 22000) "Windows 11")
                  (t "Windows"))
            version)))

(defun run-demos ()
  "Run every section. -> true when every program passed, no section stopped and
no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (let ((*package* (find-package '#:common-lisp-user))
        (checkouts (remove-if-not #'checkout-p '("ui-backend-iup" "cl-stack-iup")))
        (gallery-ok nil))
    (out "Captured from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~], on ~a.~%"
         checkouts (os-name))
    (out "ui-backend-iup ~a, cl-stack-iup ~a (IUP ~a, ~a), ui-protocol ~a (ui-protocol/headless, ui-protocol/gallery)~%(~a ~a)~%"
         (system-version "ui-backend-iup") (system-version "cl-stack-iup")
         (ffi:iup-header-version) (iup:iup-platform) (system-version "ui-protocol")
         (lisp-implementation-type) (lisp-implementation-version))
    (section "1. The ui-protocol gallery in native windows"
      (setf gallery-ok (demo-gallery)))
    (section "2. A failure path: the native library is missing (IUP-LIBRARY-NOT-FOUND)"
      (demo-missing-library))
    (section "3. A failure path: UI-CAPTURE is refused, the backend has no :capture"
      (demo-capture))
    (banner "Summary")
    (out "~d checks, ~d mismatches, sections stopped: ~s~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and gallery-ok (zerop *mismatches*) (null *failed-sections*))))

(defun main ()
  "RUN-DEMOS, then exit: 0 when it returned true, 1 otherwise."
  (uiop:quit (if (run-demos) 0 1)))
