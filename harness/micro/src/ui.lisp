(defpackage #:micro-ui-demo
  (:use #:cl)
  (:local-nicknames (#:ui #:stack-ui) (#:tui #:ui-backend-tui))
  (:export #:demo))

(in-package #:micro-ui-demo)

(defun wait-for (run label)
  (loop repeat 300
        when (ui:ui-find :run run :name label) return t
        do (if (typep (ui:ui-run-backend run) 'ui-backend-tui:ui-tui-backend)
               (ui:ui-run-wait run 0.05)
               (ui:backend-wait (ui:ui-run-backend run) run 0.05))
           (ui:ui-run-step run)
        finally (error "No ~a on ~s" label (ui:ui-run-backend run))))

(defun capture (run out label)
  (format out "~&~%--- ~a ---~%" label)
  (dolist (row (tui:ui-tui-screen run))
    (write-line (string-right-trim " " row) out)))

(defun exercise (backend label out)
  (micro:with-session (session :model (micro:make-scripted-model
                                       '("(defparameter *batch* '(12 8 22))" ""))
                               :directory (merge-pathnames (format nil "micro-demo-~a-~36r/" label (random (expt 36 10) (make-random-state t)))
                                                           (uiop:temporary-directory)))
    (let ((run (ui:make-ui-run (micro:make-ui-program session) backend :agent-access :act)))
      (flet ((frame (caption)
               (when (equal label "TUI") (capture run out caption)))
             (submit (text)
               (ui:ui-act '("micro" "workspace" "line") :change :value text :run run)
               (when (equal label "TUI") (capture run out "Editing"))
               (ui:ui-act '("micro" "workspace" "send") :click :run run)
               (wait-for run "Ready")))
        (unwind-protect
             (progn
               (ui:ui-run-start run)
               (ui:ui-run-step run)
               (frame "New session")
               (submit "Keep a batch of 12, 8 and 22 in the image")
               (frame "Scripted reply")
               (submit "!(reduce #'+ *batch*)")
               (frame "Direct evaluation in the same image")
               (assert (search "=> 42" (ui:ui-tree-text (ui:ui-tree :run run))))
               (format out "~&~a  => 42~%" label)
               (ui:ui-act '("micro" "workspace" "quit") :click :run run))
          (when (ui:ui-run-live-p run) (ui:ui-stop run))
          (ui:backend-stop backend))))))

(defun demo (file &key iup)
  "Exercise the same two turns without a model service or visible windows."
  (with-open-file (out file :direction :output :if-exists :supersede :external-format :utf-8)
    (exercise (tui:make-ui-tui-backend :cols 80 :rows 24 :clock :virtual) "TUI" out)
    (exercise (stack-ui-webview:make-webview-backend :mode :browser :open nil) "WebView" out)
    (when iup
      (asdf:load-system "cl-stack-micro/iup")
      (exercise (uiop:symbol-call :ui-backend-iup :make-iup-backend :show nil) "IUP" out))))
