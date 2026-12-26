(in-package #:harness-demos-ui-impeller-widgets)

;;; The gallery of ui-protocol. Its programs and their scripts are the ones every backend runs;
;;; nothing is said about this backend in them.

(defparameter *gallery-programs*
  '(:counter :form :todo :browser :catalog :windows :vocabulary :selection))

(defparameter *tray-checks*
  '((:windows :prop ("main" "status") :string "size=(800 600) focus=T files=2 answer=NO")
    (:windows :prop ("tray") :tooltip "Gallery"))
  "The checks of the gallery that need a tray icon, which this backend does not have yet.")

(defmacro with-placeholders (&body body)
  "BODY; a node the backend refuses is left out by ui-protocol's own restart."
  `(handler-bind ((ui:ui-unsupported-node
                    (lambda (condition)
                      (invoke-restart (find-restart 'ui:use-placeholder condition)))))
     ,@body))

(defun gallery-step (stage step)
  "One step of a gallery's script: an agent's action, or an event no action stands for."
  (let ((run (stage-run stage)))
    (destructuring-bind (kind key-path what &rest values) step
      (ecase kind
        (:act (handler-bind ((ui:ui-not-actionable ; a disabled button, the tray's menu
                               (lambda (condition)
                                 (invoke-restart (find-restart 'ui:skip-action condition)))))
                (if values
                    (ui:ui-act key-path what :value (first values) :run run)
                    (ui:ui-act key-path what :run run))))
        (:fire (apply #'ui:ui-dispatch run (ui:ui-handle run key-path) what values))))
    (settle stage)))

(defun gallery-check-holds-p (stage check)
  (destructuring-bind (kind key-path &rest wanted) check
    (ecase kind
      (:prop (equal (prop stage key-path (first wanted)) (second wanted)))
      (:children (equal (loop for child in (getf (ui:ui-tree :run (stage-run stage) :root key-path)
                                                 :children)
                              collect (car (last (getf child :path))))
                        (first wanted)))
      (:absent (not (mounted-p stage key-path)))
      (:quit-p (eq (not (ui:ui-run-live-p (stage-run stage))) key-path)))))

(defun brightness (picture)
  "The mean of the red, green and blue of PICTURE, 0 to 255."
  (let ((octets (image:image-pixels picture)))
    (/ (loop for at from 0 below (length octets) by 4
             sum (+ (aref octets at) (aref octets (+ at 1)) (aref octets (+ at 2))))
       (* 3/4 (length octets)))))

(defun run-gallery-program (name scheme)
  "-> how many of the gallery's checks of NAME held after its script, of how many."
  (with-placeholders
    (with-stage (stage (gallery:gallery-program name) :scheme scheme)
      (let ((picture (ui:ui-capture (core:rendered-window (stage-run stage))
                                    :run (stage-run stage)))
            (checks (remove-if (lambda (check)
                                 (member (cons name check) *tray-checks* :test #'equal))
                               (gallery:gallery-checks name))))
        (check (if (eq scheme :dark) (< (brightness picture) 100) (> (brightness picture) 200))
               (format nil "~(~a~) is drawn ~(~a~)" name scheme))
        (dolist (step (gallery:gallery-agent-script name))
          (gallery-step stage step))
        (values (loop for check in checks
                      count (check (gallery-check-holds-p stage check)
                                   (format nil "~(~a~), ~(~a~): ~s" name scheme check)))
                (length checks))))))

(defun demo-gallery ()
  (banner "1. The gallery of ui-protocol, unchanged, light and dark")
  (dolist (name *gallery-programs*)
    (out "~(~12a~)~{ ~(~a~) ~d of ~d checks~^,~}" name
         (loop for scheme in '(:light :dark)
               append (multiple-value-bind (held all) (run-gallery-program name scheme)
                        (list scheme held all)))))
  (out "left out: ~d checks of :windows, which need a tray icon" (length *tray-checks*)))

;;; Three of the programs with a pointer ------------------------------------------

(defun vocabulary-scene ()
  (with-stage (stage (gallery:gallery-program :vocabulary))
    (flet ((at (&rest keys) (append '("main" "panes") keys)))
      (pause stage 0.4)
      (hover-until-tooltip stage '("main" "tools" "info") "More about this page")
      (key stage "Escape")
      (check (not (mounted-p stage '("main" "tip"))) "Escape closes the popover")
      (wheel stage (at) 8)
      (check (plusp (second (core:rendered-scroll (stage-run stage) '("main"))))
             "the wheel scrolls the window")
      (let ((thumb (middle stage (at "controls" "volume") :thumb)))
        (drag stage thumb (list (+ (first thumb) 100) (second thumb)) 0.7))
      (check (> (prop stage (at "controls" "volume") :value) 3) "the slider was dragged")
      (check (= (prop stage '("main" "level") :value) (prop stage (at "controls" "volume") :value))
             "the progress bar follows the slider")
      (click stage (at "controls" "dark") :part :box :seconds 0.4)
      (check (prop stage (at "controls" "dark") :checked) "the switch is on")
      (pause stage 0.4))))

(defun selection-scene ()
  (with-stage (stage (gallery:gallery-program :selection) :scheme :dark)
    (pause stage 0.5)
    (click stage '("main" "files") :part :row :index 0)
    (click stage '("main" "files") :part :row :index 2 :modifiers '(:control) :seconds 0.4)
    (check (equal (prop stage '("main" "files") :selected) '("a" "c")) "two files are selected")
    (click stage '("main" "folders") :part :toggle :index 0)
    (check (mounted-p stage '("main" "folders" "inbox" "mail-1"))
           "the rows of a lazy item came when it was opened")
    (drag stage (middle stage '("main" "files") :row 0)
          ;; Inbox, its two mails, Archive
          (middle stage '("main" "folders") :row 3) 0.8)
    (check (equal (prop stage '("main" "status") :string) "filed a in archive")
           "a file was dropped on the archive")
    (pause stage 0.6)))

(defun dialog-scene (scheme)
  (with-placeholders
    (with-stage (stage (gallery:gallery-program :windows) :scheme scheme)
      (click stage '("main" "bar" "file") :seconds 0.4)
      (pause stage 0.2)
      (click stage '("main" "bar" "file" "about") :seconds 0.3)
      (check (equal (core:rendered-surface (stage-run stage)) '("main" "about-dialog"))
             "the menu opened the dialog")
      (pause stage 0.4)
      (click stage '("main" "about-dialog" "close") :seconds 0.5)
      (check (not (mounted-p stage '("main" "about-dialog"))) "the dialog is closed")
      (pause stage 0.2))))

(defun demo-gallery-pointer ()
  (banner "2. Three of them with a pointer")
  (vocabulary-scene)
  (out "vocabulary: a tooltip, Escape on the popover, the wheel, the slider dragged, the switch")
  (selection-scene)
  (out "selection: two rows with Ctrl, a lazy tree item opened, a file dragged to a folder")
  (dialog-scene :light)
  (dialog-scene :dark)
  (out "windows: a menu, a modal dialog and its button, light and dark"))
