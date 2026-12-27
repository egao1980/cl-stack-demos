;;;; ui-backend-iup 0.7.0 (#5): the wider vocabulary of ui-protocol in native IUP controls. A
;;;; small mail program with a tree, a list of many, a table, a slider, a switch, radio buttons,
;;;; a combo box, progress, notes and a popover, driven by an agent through UI-ACT; every line
;;;; printed is read back from the IUP control.

(defpackage #:harness-demos-ui-iup.vocabulary
  (:use #:cl #:harness-demos-ui-iup.stage)
  (:local-nicknames (#:ui #:stack-ui))
  (:export #:demo #:main))

(in-package #:harness-demos-ui-iup.vocabulary)

;;; The program -----------------------------------------------------------

(defclass mail () ()
  (:documentation "The model is a plist; a message is a key of it and its new value."))

(defparameter +fruit+ '("apple" "apricot" "banana" "pear"))

(defmethod ui:ui-init ((program mail))
  (list :open nil :folder '(("inbox")) :picked nil :volume 4 :dark nil :size "s" :done nil
        :query "" :fruit nil :more nil :archived 0 :mails '("Ada" "Bob" "Eve" "Mia")))

(defmethod ui:ui-update ((program mail) model message)
  (destructuring-bind (key &optional value &rest rest) (if (listp message) message (list message))
    (declare (ignore rest))
    (let ((model (copy-list model)))
      (case key
        (:filed                         ; the payload of the drop: (:mail name)
         (push (second value) (getf model :gone))
         (setf (getf model :mails) (remove (second value) (getf model :mails) :test #'equal)
               (getf model :picked) nil)
         (incf (getf model :archived)))
        (:fruit (setf (getf model :fruit) value
                      (getf model :query) (string-capitalize value)))
        (:more (setf (getf model :more) t))
        (:closed (setf (getf model :more) nil))
        (t (setf (getf model key) value)))
      model)))

(defun left-pane (model)
  (ui:tree (list (ui:tree-item "Inbox" (list (ui:tree-item "Work" nil :key "work")
                                             (ui:tree-item "Home" nil :key "home"))
                               :expanded (getf model :open) :on-toggle :open :key "inbox")
                 (ui:tree-item (format nil "Archive (~D)" (getf model :archived)) nil
                               :on-drop :filed :key "archive"))
           :label "Folders" :selection-mode :single :selected (getf model :folder)
           :on-select :folder :key "folders"))

(defun right-pane (model)
  (ui:listbox (loop for name in (getf model :mails)
                    collect (ui:option (format nil "A letter from ~A" name)
                                       :key name :drag (list :mail name)))
              :label (format nil "Letters, ~D chosen" (length (getf model :picked)))
              :selection-mode :multiple :selected (getf model :picked)
              :on-select :picked :key "mails"))

(defmethod ui:ui-view ((program mail) model)
  (list (ui:window
         (list (ui:heading "Letters" :level 2 :key "title")
               (ui:toolbar (list (ui:button "More" :on-click :more :key "more")
                                 (ui:link "Help" :href "https://example.org/" :key "help")
                                 ;; an anchor is a sibling
                                 (and (getf model :more)
                                      (ui:popover
                                       (list (ui:text-input "note" :label "A note" :key "note"
                                                                   :description "Shown under its button"))
                                       :anchor "more" :on-close :closed :key "pop")))
                           :key "tools")
               (ui:split (list (left-pane model) (right-pane model))
                         :position (getf model :at 40) :on-change :at :key "panes")
               (ui:slider "volume" :label (format nil "Volume ~D" (getf model :volume))
                                   :value (getf model :volume) :min 0 :max 10 :step 2
                                   :on-change :volume :key "volume")
               (ui:switch "dark" :label "Quiet at night" :checked (getf model :dark)
                                 :on-change :dark :key "dark")
               (ui:radio-group "size" '(("s" . "Small") ("l" . "Large"))
                               :legend "Size" :value (getf model :size) :on-change :size :key "size")
               (ui:combobox "fruit"
                            (loop for name in +fruit+
                                  when (eql 0 (search (string-downcase (getf model :query)) name))
                                    collect (ui:option (string-capitalize name) :key name))
                            :label "Fruit" :value (getf model :fruit) :text (getf model :query)
                            :on-search :query :on-change :fruit :key "fruit")
               (ui:progress :value (getf model :done 0) :max 8 :label "Fetching" :key "bar")
               (ui:status-bar (list (ui:text (if (getf model :gone)
                                                 (format nil "Filed the letter from ~A"
                                                         (first (getf model :gone)))
                                                 "Ready")
                                             :key "text"))
                              :key "foot"))
         :key "w" :title "ui-backend-iup: vocabulary" :width 480)))

;;; The script ------------------------------------------------------------

(defun act (path action &optional value)
  (ui:ui-act (cons "w" path) action :value value :run *run*)
  (settle))

(defun attribute (path name) (text-of (native (cons "w" path)) name))

(defun class-of-node (path)
  (cl-stack-iup.ffi:iup-get-class-name (native (cons "w" path))))

(defparameter +folders+ '("panes" "folders"))
(defparameter +mails+ '("panes" "mails"))

(defun controls ()
  (format t "~%Native controls~%")
  (loop for (path expected) in `((,+folders+ "tree") (,+mails+ "list") (("panes") "split")
                                 (("volume") "val") (("dark") "toggle") (("size") "radio")
                                 (("fruit") "list") (("bar") "progressbar")
                                 (("tools" "help") "link"))
        do (check (format nil "~{~A~^/~}" path) (class-of-node path) expected)))

(defun tree-and-list ()
  (format t "~%A tree and a list~%")
  (check "Inbox" (attribute +folders+ "STATE0") "COLLAPSED")
  (act (append +folders+ '("inbox")) :toggle t)
  (show 1.5)
  (check "Inbox, opened" (attribute +folders+ "STATE0") "EXPANDED")
  (act +folders+ :select '(("inbox" "home")))
  (show 1.5)
  (check "the folder chosen"
         (loop for id below (number-of (native `("w" ,@+folders+)) "COUNT")
               when (equal "YES" (attribute +folders+ (format nil "MARKED~D" id)))
                 collect (attribute +folders+ (format nil "TITLE~D" id)))
         '("Home"))
  (act +mails+ :select '("Bob"))
  (show 1)
  (act +mails+ :select '("Bob" "Eve"))
  (show 1.5)
  (check "lines chosen" (attribute +mails+ "VALUE") "-++-")
  (act (append +folders+ '("archive")) :drop (list `("w" ,@+mails+ "Eve") :on nil))
  (show 2)
  (check "after Eve's letter was dropped on it" (attribute +folders+ "TITLE3") "Archive (1)")
  (check "letters left" (attribute +mails+ "COUNT") "3"))

(defun inputs ()
  (format t "~%Inputs~%")
  (loop for volume in '(6 8 10)
        do (act '("volume") :change volume)
           (show 0.5))
  (check "the slider" (cl-stack-iup.ffi:iup-get-float (native '("w" "volume")) "VALUE") 10.0)
  (act '("dark") :change t)
  (show 1)
  (check "the switch, drawn as one"
         (list (attribute '("dark") "SWITCH") (attribute '("dark") "VALUE")) '("YES" "ON"))
  (act '("size") :change "l")
  (show 1.5)
  (check "the radio button that is on"
         (text-of (cl-stack-iup:iup-attribute-pointer (native '("w" "size")) "VALUE_HANDLE") "TITLE")
         "Large")
  (act '("fruit") :search "ap")
  (show 1.5)
  (check "fruit that begins with ap"
         (list (attribute '("fruit") "1") (attribute '("fruit") "2") (attribute '("fruit") "3"))
         '("Apple" "Apricot" nil))
  (act '("fruit") :change "apricot")
  (show 1.5)
  (check "the fruit chosen" (attribute '("fruit") "VALUE") "Apricot")
  (loop for done from 1 to 8
        do (send :done done)
           (show 0.3))
  (check "progress" (cl-stack-iup.ffi:iup-get-float (native '("w" "bar")) "VALUE") 8.0))

(defun panes-and-popover ()
  (format t "~%Panes and a popover~%")
  (flet ((tree-width () (first (pair (native `("w" ,@+folders+)) "RASTERSIZE"))))
    (let ((before (tree-width)))
      (loop for at from 42 to 60 by 3
            do (send :at at)
               (show 0.2))
      (show 1)
      (check "the tree is wider at 60 of 100" (> (tree-width) before) t)))
  (act '("tools" "more") :click)
  (show 2.5)
  (check "the popover is under its button"
         (let ((button (native '("w" "tools" "more")))
               (popover (native '("w" "tools" "pop"))))
           (destructuring-bind (x y) (mapcar #'parse-integer
                                             (uiop:split-string (text-of button "SCREENPOSITION")
                                                                :separator ","))
             (list (- (number-of popover "X") x)
                   (- (number-of popover "Y") y (second (pair button "RASTERSIZE"))))))
         '(0 0))
  (act '("tools" "pop") :close)
  (show 1.5)
  (check "and gone" (native '("w" "tools" "pop")) nil))

(defun script ()
  (let ((*dialogs* '(("w") ("w" "tools" "pop"))))
    (show 2)
    (controls)
    (tree-and-list)
    (inputs)
    (panes-and-popover)))

(defun demo () (play (make-instance 'mail) #'script))

(defun main (&key film)
  (play-main "harness-demos-ui-iup/vocabulary" "harness-demos-ui-iup.vocabulary:demo"
             (and film "vocabulary.mp4")))
