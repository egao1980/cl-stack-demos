;;;; ui-backend-iup 0.6.0 (#6): the constrained container of ui-layout in native widgets. A
;;;; window whose children stand where equations say, resized by its person; a program that
;;;; changes the equations; and a layout that cannot hold.

(defpackage #:harness-demos-ui-iup.layout
  (:use #:cl #:harness-demos-ui-iup.stage)
  (:local-nicknames (#:ui #:stack-ui)
                    (#:layout #:ui-layout)
                    (#:ffi #:cl-stack-iup.ffi))
  (:export #:demo #:main))

(in-package #:harness-demos-ui-iup.layout)

(defclass reader () ()
  (:documentation "The model is a plist: :NAV the width of the list, :LEAST the least width of the text."))

(defmethod ui:ui-init ((program reader)) (list :nav 170 :least 220))

(defmethod ui:ui-update ((program reader) model message)
  (let ((model (copy-list model)))
    (setf (getf model (first message)) (second message))
    model))

(defmethod ui:ui-view ((program reader) model)
  (list (ui:window
         (list (layout:constrained
                (list (ui:text "Chapters" :key "title")
                      (ui:listbox (loop for name in '("One" "Two" "Three" "Four")
                                        collect (ui:option name :key name))
                                  :selection-mode :single :selected '("Two") :key "nav")
                      (ui:textarea "text" :rows 3 :key "text"
                                          :value "The text takes the width the list leaves.")
                      (ui:button "Back" :key "back")
                      (ui:button "Next" :key "next"))
                :key "page"
                :constraints
                `((= (left "title") 0) (= (top "title") 0)
                  (<= (height "title") 24)
                  (= (left "nav") 0) (= (top "nav") (+ (bottom "title") 6))
                  (= (width "nav") ,(getf model :nav)) (= (bottom "nav") (height :self))
                  (= (left "text") (+ (right "nav") 8)) (= (right "text") (width :self))
                  (>= (width "text") ,(getf model :least))
                  (= (top "text") (top "nav"))
                  (= (bottom "text") (- (top "back") 8))
                  ;; two buttons of one width share the row under the text
                  (= (width "back") (width "next")) (= (left "back") (left "text"))
                  (= (left "next") (+ (right "back") 8)) (= (right "next") (right "text"))
                  (= (bottom "back") (height :self)) (= (bottom "next") (height :self)))))
         :key "w" :title "ui-backend-iup: constraints" :width 560 :height 330)))

(defun box (key)
  "left, top, width and height of the child KEY in its container, in pixels."
  (let ((element (native (list "w" "page" key))))
    ;; not SCREENPOSITION: that is inside the border of a field
    (append (mapcar #'parse-integer
                    (uiop:split-string (text-of element "POSITION") :separator ","))
            (pair element "RASTERSIZE"))))

(defun report (what)
  "Check the rectangles -> the widths of the list and of the text."
  (format t "~%~A~%" what)
  (destructuring-bind ((nav-x nav-y nav-width nav-height) (x y width height)
                       (back-x back-y back-width back-height) (next-x next-y next-width next-height))
      (mapcar #'box '("nav" "text" "back" "next"))
    (declare (ignore nav-height height back-height next-height))
    (check "the text begins 8 pixels after the list, at its top"
           (list (- x nav-x nav-width) (- y nav-y)) '(8 0))
    (check "the buttons are of one width, in one row"
           (list (<= (abs (- back-width next-width)) 1) (- next-y back-y)) '(t 0))
    (check "and end where the text does"
           (list (- back-x x) (<= (abs (- (+ next-x next-width) x width)) 1)) '(0 t))
    (format t "  list ~D wide, text ~D wide, a button ~D~%" nav-width width back-width)
    (list nav-width width)))

(defun resize (width height)
  "The person makes the window WIDTH x HEIGHT."
  (let ((window (native '("w"))))
    (ffi:iup-set-str-attribute window "RASTERSIZE" (format nil "~Dx~D" width height))
    (ffi:iup-refresh window))
  (settle 0.05))

(defun script ()
  (show 2.5)
  (let ((first (report "560 x 330, as the program asks")))
    (loop for width from 580 to 860 by 20
          do (resize width (+ 330 (floor (- width 560) 2)))
             (show 0.1))
    (show 1.5)
    (let ((wide (report "860 x 480")))
      (check "the list kept its width, the text took the rest"
             (list (= (first first) (first wide)) (- (second wide) (second first))) '(t 300)))
    (loop for width from 840 downto 560 by 20
          do (resize width (+ 330 (floor (- width 560) 2)))
             (show 0.1)))
  (loop for nav from 180 to 280 by 10
        do (send :nav nav)
           (show 0.1))
  (show 1.5)
  (check "the program asked for a list of 280" (first (report "A wider list")) 280)
  (send :least 560)
  (show 2)
  (report "A text of at least 560 pixels")
  (check "the window grew for it" (>= (first (pair (native '("w")) "RASTERSIZE")) 848) t)
  (send :nav -5)
  (show 2)
  (format t "~%A layout that cannot hold~%")
  (check "a list of -5 pixels cannot be: the last layout stays" (third (box "nav")) 280)
  (send :nav 170)
  (send :least 220)
  (show 1.5)
  (check "the next one that can be is shown" (third (box "nav")) 170))

(defun demo () (play (make-instance 'reader) #'script))

(defun main (&key film)
  (play-main "harness-demos-ui-iup/layout" "harness-demos-ui-iup.layout:demo"
             (and film "layout.mp4")))
