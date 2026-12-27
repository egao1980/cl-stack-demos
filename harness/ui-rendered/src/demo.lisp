(in-package #:harness-demos-ui-rendered)

(defconstant +width+ 640)
(defconstant +height+ 560)

(defvar *mismatches* 0 "Results that were not what they should be.")

(defun out (control &rest arguments)
  (format t "~&~?~%" control arguments))

(defun check (true label)
  "Print LABEL with yes or NO and count a NO."
  (unless true (incf *mismatches*))
  (out "  ~:[NO ~;yes~] ~A" true label))

(defun settle (run)
  "Batches of RUN, and its frames where it has a window, until there is nothing left to do."
  (loop repeat 200
        while (or (plusp (ui:ui-run-step run))
                  (ui:backend-wait (ui:ui-run-backend run) run 0))))

(defun start (name backend)
  "A run of the gallery program NAME on BACKEND, which this thread turns itself."
  (let ((run (ui:make-ui-run (gallery:gallery-program name) backend :agent-access :act)))
    (ui:ui-run-start run)
    (settle run)
    run))

(defun gallery-step (run step)
  "One step of a gallery's script: an agent's action, or an event no action stands for."
  (destructuring-bind (kind key-path what &rest values) step
    (ecase kind
      (:act (if values
                (ui:ui-act key-path what :value (first values) :run run)
                (ui:ui-act key-path what :run run)))
      (:fire (apply #'ui:ui-dispatch run (ui:ui-handle run key-path) what values))))
  (settle run))

(defun write-file (path text)
  (with-open-file (stream path :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string text stream)))

(defun write-png (path picture)
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
    (write-sequence (image:encode-image picture :png) stream)))

(defun page (svg)
  "Both pictures side by side. The Impeller one is as many CSS pixels wide as its window has units."
  (format nil "<!DOCTYPE html>~%<meta charset=\"utf-8\"><title>One program, two hosts</title>~@
<style>body{margin:16px;font:14px system-ui;background:#e4e4e7;display:flex;gap:16px}~@
figure{margin:0}figcaption{margin-bottom:8px}</style>~@
<figure><figcaption>svg-host: ui-backend-rendered and canvas-backend-svg</figcaption>~A</figure>~@
<figure><figcaption>ui-backend-impeller: the same core in a window</figcaption>~@
<img src=\"impeller.png\" width=\"~D\" height=\"~D\" alt=\"\"></figure>~%"
          svg +width+ +height+))

(defun main (&key (name :vocabulary)
                  (directory (asdf:system-source-directory "harness-demos-ui-rendered")))
  "One gallery program on two hosts. Returns when every check held, and signals an error otherwise."
  (setf *mismatches* 0)
  (dolist (system '("ui-backend-rendered" "ui-backend-impeller" "ui-protocol" "canvas-protocol"
                    "canvas-backend-svg"))
    (out "~A ~A" system (asdf:component-version (asdf:find-system system))))
  (let* ((host (make-instance 'svg-host))
         (window (impeller:make-impeller-backend :visible nil :width +width+ :height +height+
                                                 :scheme :light))
         (one (start name (core:make-rendered-backend :host host :scheme :light
                                                      :width +width+ :height +height+)))
         (other (start name window)))
    (unwind-protect
         (progn
           (out "~%== ~(~A~) on two hosts ==" name)
           (out "svg-host says it does ~S" (core:host-capabilities host))
           (out "it draws ~D operations" (length (core:rendered-draw-list one)))
           (check (equal (core:rendered-snapshot one) (core:rendered-snapshot other))
                  "both hosts show the same nodes")
           (out "~%== The gallery's script on both ==")
           (loop for step in (gallery:gallery-agent-script name)
                 for before = (core:rendered-draw-list one)
                 do (setf (svg-host-redraws host) 0)
                    (gallery-step one step)
                    (gallery-step other step)
                    (out "~S" step)
                    (out "  svg-host: ~:[the same picture~;a new picture~], ~D request~:P to draw again"
                         (not (equal before (core:rendered-draw-list one)))
                         (svg-host-redraws host))
                    (check (equal (core:rendered-snapshot one) (core:rendered-snapshot other))
                           "both hosts show the same nodes"))
           (out "~%== The pictures ==")
           (let ((svg (window-svg one +width+ +height+))
                 (picture (ui:ui-capture (core:rendered-window other) :run other)))
             (check (null (canvas:csp-violations svg)) "a page may show the SVG")
             (check (equal svg (window-svg one +width+ +height+)) "asked again it is the same text")
             (write-png (merge-pathnames "impeller.png" directory) picture)
             (write-file (merge-pathnames "page.html" directory) (page svg))
             (out "written: impeller.png, page.html")))
      (ui:ui-stop one)
      (ui:ui-run-step one)
      (ui:ui-stop other)
      (ui:ui-run-step other)
      (ui:backend-stop window)))
  (out "~%checks that failed: ~D" *mismatches*)
  (unless (zerop *mismatches*) (error "~D checks failed" *mismatches*))
  (values))
