;;;; The wider vocabulary of ui-backend-tui 0.5.0 in one program: a file desk with a
;;;; tree of folders, a list with several chosen rows, a combobox, a popover, a context
;;;; menu, a slider, a switch and a progress bar, worked from the keyboard.
;;;; The demo and the recorder play the same script.

(in-package #:harness-demos-ui-tui)

(defparameter *folders*
  '(("inbox" . "Inbox") ("work" . "Work") ("letters" . "Letters") ("archive" . "Archive")))

(defclass file-desk () ()
  (:documentation "The model is a plist: the files, the folder shown, the chosen files."))

(defun folder-name (key)
  (cdr (assoc key *folders* :test #'equal)))

(defun files-in (model folder)
  (remove folder (getf model :files) :key #'third :test-not #'equal))

(defmethod ui:ui-init ((program file-desk))
  (list :files (list (list "plan" "plan.org" "inbox" 12) (list "notes" "notes.txt" "inbox" 3)
                     (list "photo" "photo.png" "inbox" 840) (list "letter" "letter.md" "letters" 2)
                     (list "budget" "budget.csv" "work" 57))
        :folder "inbox" :chosen '() :text "" :about nil :sizes nil :quota 60))

(defun move-files (model keys folder)
  "MODEL with the files KEYS in FOLDER."
  (setf (getf model :files)
        (loop for (key name place size) in (getf model :files)
              collect (list key name (if (member key keys :test #'equal) folder place) size))
        (getf model :chosen) '())
  model)

(defmethod ui:ui-update ((program file-desk) model message)
  (let ((model (copy-list model)))
    (destructuring-bind (name &optional value &rest more) (if (consp message) message (list message))
      (ecase name
        ((:sizes :quota :text :about :chosen) (setf (getf model name) value))
        (:folder (setf (getf model :folder) (car (last (first value)))
                       (getf model :chosen) '()))
        (:move (setf model (move-files model (getf model :chosen) value)
                     (getf model :text) ""))
        (:drop (setf model (move-files model (list (second (first more))) value)))
        (:help)
        (:archive (setf model (move-files model (getf model :chosen) "archive")))))
    model))

(defun folder-item (key &rest children)
  (ui:tree-item (folder-name key) children :key key :initial-expanded nil
                                           :on-drop (list :drop key)))

(defun file-rows (model)
  (loop for (key name nil size) in (files-in model (getf model :folder))
        collect (ui:option name :key key :drag (list :file key) :context-menu "row"
                                :description (when (getf model :sizes) (format nil "~d kB" size)))))

(defmethod ui:ui-view ((program file-desk) model)
  (let ((used (reduce #'+ (getf model :files) :key #'fourth))
        (chosen (getf model :chosen)))
    (ui:window
     (list (ui:menu "File" (list (ui:menu-item "Archive" :key "archive" :on-click :archive
                                                         :enabled (and chosen t))
                                 (ui:menu-item "Show sizes" :key "sizes" :kind :check
                                                            :checked (getf model :sizes)
                                                            :on-click (list :sizes (not (getf model :sizes)))))
                    :key "row")
           (ui:toolbar (list (ui:button "About" :key "about" :on-click '(:about t)
                                                :tooltip "How full the desk is")
                             (ui:link "Help" :key "help" :href "https://egao1980.github.io/cl-stack/"
                                             :on-click :help))
                       :key "tools")
           (when (getf model :about)
             (ui:popover (list (ui:progress :key "used" :label "Used" :value used
                                            :max (* 20 (getf model :quota)))
                               (ui:slider "quota" :key "quota" :label "Quota" :min 50 :max 100 :step 10
                                                  :value (getf model :quota) :on-change :quota))
                         :key "pop" :anchor "tools" :on-close '(:about nil)))
           (ui:split
            (list (ui:tree (list (folder-item "inbox")
                                 (folder-item "work" (folder-item "letters"))
                                 (folder-item "archive"))
                           :key "folders" :label "Folders"
                           :selected (list (if (equal (getf model :folder) "letters")
                                               '("work" "letters")
                                               (list (getf model :folder))))
                           :on-select :folder)
                  (if (files-in model (getf model :folder))
                      (ui:listbox (file-rows model)
                                  :key "files" :label (folder-name (getf model :folder))
                                  :selection-mode :multiple :selected chosen :on-select :chosen)
                      (ui:text "An empty folder" :key "empty")))
            :key "panes" :initial-position 40)
           (ui:combobox "move" (loop for (key . name) in *folders*
                                     when (search (getf model :text) name :test #'char-equal)
                                       collect (ui:option name :key key))
                        :key "move" :label "Move to" :text (getf model :text)
                        :enabled (and chosen t) :on-search :text :on-change :move)
           (ui:switch "sizes" :key "sizes" :label "Show sizes" :checked (getf model :sizes)
                              :on-change :sizes)
           (ui:status-bar (list (ui:text (format nil "~d file~:p" (length (files-in model (getf model :folder))))
                                         :key "count")
                                (ui:text (format nil "~d chosen" (length chosen)) :key "chosen"))
                          :key "status"))
     :key "main" :title "File desk")))

(defun play-file-desk (run after)
  "Play the script on RUN; AFTER is called with a label and the events of each step."
  (flet ((tab-to (key)
           (loop repeat 20
                 until (equal (car (last (uit:ui-tui-focus run))) key)
                 do (press run :tab))))
    (macrolet ((stage (label &body body)
                 `(funcall after ,label (append ,@body))))
      (stage "The desk: a toolbar, a tree and a list in a split, a combobox, a switch")
      (stage "Enter on About: a popover opens at the toolbar and takes the focus"
             (press run :enter))
      (stage "ArrowRight twice: the slider moves the quota, the bar follows"
             (press run :arrow-right) (press run :arrow-right))
      (stage "Escape closes the popover, the focus goes back"
             (press run :escape))
      (tab-to "files")
      (stage "The list: Space chooses the first file"
             (press run :space :text " "))
      (stage "Shift+ArrowDown takes the next one too"
             (press run :arrow-down :modifiers '(:shift)))
      (stage "Shift+F10: the context menu of the row"
             (press run :f10 :modifiers '(:shift)))
      (stage "ArrowDown, Enter: show the sizes"
             (press run :arrow-down) (press run :enter))
      (tab-to "move")
      (stage "The combobox: typing \"arc\" searches the folders"
             (type-text run "arc"))
      (stage "Enter moves the two files"
             (press run :enter))
      (tab-to "folders")
      (stage "The tree: ArrowDown, ArrowRight opens Work"
             (press run :arrow-down) (press run :arrow-right))
      (stage "End, Space: the archive with the two files"
             (press run :end) (press run :space :text " ")))))

(defun start-file-desk ()
  (start (make-instance 'file-desk) :cols 60 :rows 14 :agent-access :act))

(defun demo-vocabulary ()
  (with-quiet-log ()
    (let ((run (start-file-desk))
          (seen '()))
      (play-file-desk run (lambda (label events)
                            (out "~%  ~a~%" label)
                            (when events (out "    events => ~s~%" events))
                            (show-screen (trim-screen (uit:ui-tui-screen run)))
                            (setf seen (append seen events))))
      (check (remove :search (mapcar #'second seen))
             '(:click :change :change :close :select :select :click :change :select)
             "the events of the script")
      (check (getf (ui:ui-model run) :folder) "archive" "the folder shown")
      (check (length (files-in (ui:ui-model run) "archive")) 2 "the files moved")
      (out "~%  A terminal has no gesture for drag and drop, and says so:~%")
      (check (show "(getf (backend-capabilities backend) :drag-and-drop)"
                   (getf (ui:backend-capabilities (ui:ui-run-backend run)) :drag-and-drop))
             nil "no drag and drop")
      (out "  An agent can still drop a file on a folder:~%")
      (show "(ui-act '(\"main\" \"panes\" \"folders\" \"inbox\") :drop :value '((\"main\" \"panes\" \"files\" \"plan\") :on))"
            (ui:ui-act '("main" "panes" "folders" "inbox") :drop
                       :value '(("main" "panes" "files" "plan") :on) :run run))
      (check (length (files-in (ui:ui-model run) "inbox")) 2 "the agent's drop")
      (show-screen (trim-screen (uit:ui-tui-screen run)))
      (out "  A failure path: with no file chosen the combobox is disabled, for an agent too.~%")
      (let ((result (handler-bind
                        ((ui:ui-not-actionable
                           (lambda (c)
                             (check (show "(ui-act '(\"main\" \"move\") :change :value \"work\") signals"
                                          (list (type-of c) (ui:ui-error-reason c)))
                                    '(ui:ui-not-actionable :disabled) "the refusal")
                             (invoke-restart (find-restart 'ui:skip-action c)))))
                      (ui:ui-act '("main" "move") :change :value "work" :run run))))
        (check (show "with the restart SKIP-ACTION the call returns, and the run goes on"
                     (list result (ui:ui-run-state run)))
               '(nil :running) "the run goes on"))
      (ui:ui-stop run))))
