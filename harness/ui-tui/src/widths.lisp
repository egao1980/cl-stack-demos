;;;; A layout that changes with the width (ui-backend-tui 0.7.0, the system
;;;; ui-backend-tui/layout): one CONSTRAINED container of ui-layout. The terminal
;;;; reports the container's width as a view fact; the program chooses its
;;;; constraints by it. The demo and the recorder play the same script.

(in-package #:harness-demos-ui-tui)

(defparameter *page* '("main" "page"))

(defclass reader () ()
  (:documentation "The model is the width of the page in logical pixels, or NIL."))

(defmethod ui:ui-init ((program reader)) nil)

(defmethod ui:ui-subscriptions ((program reader) model)
  (declare (ignore model))
  (list (ui:view-fact (layout:layout-fact-name *page* :width) '(:width))))

(defmethod ui:ui-update ((program reader) model message)
  (destructuring-bind (name view width) message
    (declare (ignore name view))
    ;; NIL: the page is gone, its width stays what it was
    (or width model)))

(defun page-form (width)
  (cond ((null width) :narrow)
        ((>= width 448) :wide)
        ((>= width 272) :medium)
        (t :narrow)))

(defun page-constraints (form)
  "Where the parts are: three columns, two with the notes below the text, or one."
  (append
   ;; one cell is 8 by 16
   '((:constraint readable (>= (width "text") 144)))
   (ecase form
     (:wide (append (layout:row '("parts" "text" "notes") :gap 16 :within :self)
                    (layout:align 'layout:top '(:self "parts" "text" "notes"))
                    '((= (width "parts") 96) (= (width "notes") 144))))
     (:medium (append (layout:row '("parts" "text") :gap 16 :within :self)
                      (layout:align 'layout:top '(:self "parts" "text"))
                      '((= (width "parts") 96)
                        (= (left "notes") (left "text")) (= (right "notes") (right "text"))
                        (= (top "notes") (+ (bottom "text") 16)))))
     (:narrow (append (layout:column '("parts" "text" "notes") :gap 16)
                      (layout:align 'layout:left '(:self "parts" "text" "notes"))
                      (layout:align 'layout:right '(:self "parts" "text" "notes"))
                      '((= (top "parts") 0)))))))

(defmethod ui:ui-view ((program reader) width)
  (let ((form (page-form width)))
    (ui:window
     (list (layout:constrained
            (list (ui:stack (list (ui:button "Edges" :key "edges")
                                  (ui:button "Facts" :key "facts"))
                            :key "parts" :gap :none
                            :direction (if (eq form :narrow) :horizontal :vertical))
                  (ui:text "Each edge goes to the nearest cell, a half up. Neighbours that share an edge share it on the screen too: they never overlap and never leave a gap."
                           :key "text")
                  (ui:text "Note: the terminal says how wide the page is; the program picks the layout."
                           :key "notes"))
            :key "page" :constraints (page-constraints form)))
     :key "main" :title (format nil "Reader, ~(~a~)" form))))

(defun start-reader (&key (cols 68) (rows 18))
  (start (make-instance 'reader) :cols cols :rows rows))

(defun widen (run cols)
  "RUN's terminal has COLS columns now; what it reports of it is a message."
  (uit:ui-tui-input run (tui:make-resize-message
                         :cols cols :rows (uit:ui-tui-backend-rows (ui:ui-run-backend run))))
  (uit:ui-tui-screen run)
  (ui:ui-run-step run))

(defun page-rectangles (run)
  (loop for key in '("parts" "text" "notes")
        collect (cons key (uit:ui-tui-rect run (append *page* (list key))))))

;;; What ui-layout reports of a layout that cannot hold is a warning of log-protocol.
(defclass printed-warnings (log:log-backend) ())

(defmethod log:backend-log ((b printed-warnings) level logger-name message
                            &key fields layout format)
  (declare (ignore logger-name fields layout format))
  (when (eq level :warn)
    (out "    WARN ~a~%" message)))

(defun demo-widths ()
  (let ((run (start-reader))
        (log:*log-backend* (make-instance 'printed-warnings)))
    (loop for (cols form) in '((68 :wide) (56 :wide) (55 :medium) (34 :medium) (33 :narrow) (22 :narrow))
          do (widen run cols)
             (out "~%  ~d columns: ~(~a~), ~s~%" cols form (page-rectangles run))
             (show-screen (trim-screen (uit:ui-tui-screen run)))
             (check (page-form (ui:ui-model run)) form (format nil "the layout at ~d columns" cols)))
    (let ((before (page-rectangles run)))
      (out "~%  A failure path: the text wants 18 cells. In 16 columns no layout holds; the last~%")
      (out "  rectangles stay, and the report says which constraints are in each other's way.~%")
      (widen run 16)
      (check (page-rectangles run) before "the last rectangles stay")
      (widen run 40)
      (check (page-form (ui:ui-model run)) :medium "it goes on"))
    (out "~%  The facts an agent or a test can solve the same layout from:~%")
    (dolist (fact (ui:ui-view-facts run :display))
      (out "    ~s ~s~%" (third fact) (fourth fact)))
    (ui:ui-stop run)))
