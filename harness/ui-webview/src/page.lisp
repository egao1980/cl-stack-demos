;;;; ui-backend-webview 0.7.0: a mail program in the page, used as a person uses
;;;; it. A headless Chrome or Edge gets real mouse, keyboard and drag events over
;;;; the DevTools protocol; every step says what is done and prints the message
;;;; the program got. No window opens. RECORD also writes the pictures of a video.

(defpackage #:harness-demos-ui-webview/page
  (:use #:cl)
  (:local-nicknames (#:ui #:ui-protocol) (#:webview #:stack-ui-webview) (#:layout #:ui-layout)
                    (#:browser #:stack-browser) (#:bt #:bordeaux-threads))
  (:export #:run-demo #:run-editing #:run-charts #:run-drawings))

(in-package #:harness-demos-ui-webview/page)

;;; The program ---------------------------------------------------------------

(defparameter *people* #("Ada" "Barbara" "Edsger" "Grace" "John" "Kathleen"))
(defparameter *subjects* #("Minutes of Monday" "A question about the parser" "Lunch" "Your review" "Numbers for May"))
(defconstant +mails+ 400)

(defclass mail () ()
  (:documentation "The model is a plist. Mails are the integers below +MAILS+, the newest first,
ten a day; :MOVED holds the folder of those that are not in the inbox."))

(defun mail-line (i)
  (format nil "~A: ~A" (aref *people* (mod (* 7 i) (length *people*))) (aref *subjects* (mod i (length *subjects*)))))

(defun mails (model)
  "The mails the list has rows for."
  (loop for i below +mails+
        when (and (equal (getf model :folder) (or (cdr (assoc i (getf model :moved))) '("inbox")))
                  (< (floor i 10) (getf model :days))
                  (not (and (getf model :unread) (member i (getf model :read)))))
          collect i))

(defun move (model mails folder)
  "MODEL with MAILS in FOLDER, a key path."
  (list* :moved (append (loop for i in mails collect (cons i folder)) (getf model :moved)) :selected '() model))

(defparameter *rules*
  '((logic-protocol:rule (:refused ?e 45 :arriving) :-
                         (:event ?e ?view ?folder :drop ?commit) (:drop ?e ?mail ?position) (:busy ?mail)))
  "The program's own rule: a mail that is still arriving is not filed.")

(defmethod ui:ui-init ((app mail))
  (list :folder '("inbox") :days 30 :start 0 :position 28 :arriving '(5)
        :caption "A mail program in ui-protocol, shown by ui-backend-webview"))

(defmethod ui:ui-update ((app mail) model message)
  (destructuring-bind (what . more) message
    (if (eq what :caption)
        (list* :caption (first more) model)
        (let ((model (list* :last message model)))
          (ecase what
            ;; one key on its own, or a list of them, comes behind the message
            (:set (list* (first more) (second more) model))
            (:folder (list* :folder (or (first (first more)) (getf model :folder)) :selected '() :start 0 model))
            (:rows (list* :start (first more) :count (second more) model))
            (:menu model)
            (:read (list* :read (union (or (getf model :selected) more) (getf model :read)) model))
            (:ask (if (getf model :selected) (list* :asking t model) model))
            (:keep (list* :asking nil model))
            (:delete (list* :asking nil (move model (getf model :selected) '("bin"))))
            (:file (destructuring-bind (folder mail position key) more
                     (declare (ignore position key))
                     (move model (list (second mail)) folder))))))))

(defun folder (key label &rest more)
  (apply #'ui:tree-item label '() :total 0 :on-drop (list :file (list key)) :key key more))

(defun list-pane (model)
  (let* ((mails (mails model))
         (total (length mails))
         (start (min (getf model :start) (max 0 (- total 1))))
         (rows (subseq mails start (min total (+ start (getf model :count 20))))))
    (ui:listbox (loop for i in rows
                      collect (ui:option (mail-line i)
                                         :description (if (member i (getf model :arriving))
                                                          "still arriving"
                                                          (format nil "~:[new, ~;~]~D day~:P ago" (member i (getf model :read)) (floor i 10)))
                                         :busy (and (member i (getf model :arriving)) t)
                                         :drag (list :mail i) :context-menu "about" :key i))
                :label "Mails" :total total :offset start :on-range '(:rows)
                :selection-mode :multiple :selected (getf model :selected)
                :on-select '(:set :selected) :on-activate '(:read) :key "mails")))

(defmethod ui:ui-view ((app mail) model)
  (ui:window
   (list
    (ui:toolbar (list (ui:button "Mark as read" :on-click '(:read) :key "read")
                      (ui:button "Delete" :on-click '(:ask) :tooltip "Moves the selected mails to the bin" :key "delete")
                      (ui:button "Show ..." :on-click '(:set :showing t) :key "show")
                      (when (getf model :showing)
                        (ui:popover (list (ui:switch "unread" :label "Only what is new" :checked (getf model :unread)
                                            :on-change '(:set :unread) :key "unread")
                                          (ui:slider "days" :label (format nil "Days: ~D" (getf model :days))
                                                            :min 1 :max 40 :value (getf model :days)
                                                            :on-change '(:set :days) :key "days"))
                                    :anchor "show" :on-close '(:set :showing nil) :key "showing")))
                :label "Mails" :key "tools")
    (ui:split (list (ui:tree (list (folder "inbox" "Inbox") (folder "archive" "Archive")
                                   (ui:tree-item "Work" (list (ui:tree-item "Compiler" '() :total 0 :key "compiler")
                                                              (ui:tree-item "Parser" '() :total 0 :key "parser"))
                                                 :expanded (getf model :work) :on-toggle '(:set :work) :key "work")
                                   (folder "bin" "Bin"))
                             :label "Folders" :selected (list (getf model :folder)) :on-select '(:folder) :key "folders")
                    (list-pane model))
              :position (getf model :position) :on-change '(:set :position) :key "split")
    (ui:combobox "to" (loop for name across *people*
                            when (search (or (getf model :typed) "") name :test #'char-equal)
                              collect (ui:option name :key name))
                 :label "Write to" :value (getf model :to) :placeholder "Type a name"
                 :on-search '(:set :typed) :on-change '(:set :to) :key "to")
    (when (getf model :asking)
      (ui:alert (format nil "Move ~D mail~:P to the bin?" (length (getf model :selected)))
                :title "Delete" :kind :question :buttons '(("Delete" . (:delete)) ("Keep" . (:keep)))
                :on-close '(:keep) :key "asking"))
    (ui:menu "About this mail" (list (ui:menu-item "Mark as read" :on-click '(:read) :key "read")
                                     (ui:menu-item "Delete ..." :on-click '(:ask) :key "delete"))
             :on-open '(:menu) :key "about")
    (ui:separator :key "line")
    (ui:heading (getf model :caption) :level 3 :key "caption")
    (ui:status-bar (list (ui:text (format nil "~@[The program got ~S~]" (getf model :last)) :key "last")) :key "status"))
   :title "Mail" :key "main"))

;;; A person at the page --------------------------------------------------------

(defvar *run*)
(defvar *browser*)
(defvar *drag* nil "What the browser says is dragged.")
(defvar *at* '(480 . 560) "Where the pointer is.")
(defvar *frames* nil "The directory for the pictures of a video, or NIL.")
(defvar *shots* '() "(file . seconds) of each picture, the last first.")
(defvar *failed* 0)

(defun wait-until (predicate)
  (loop repeat 250 thereis (funcall predicate) do (sleep 0.02)))

(defun model (key)
  (getf (ui:ui-model *run*) key))

(defun js (control &rest arguments)
  (browser:eval-js *browser* (apply #'format nil control arguments)))

(defun picture (seconds)
  "What the page looks like now, shown for SECONDS in the video."
  (when *frames*
    (let ((file (format nil "~4,'0D.png" (length *shots*))))
      (with-open-file (out (merge-pathnames file *frames*) :direction :output :if-exists :supersede
                                                           :element-type '(unsigned-byte 8))
        (write-sequence (browser:screenshot *browser*) out))
      (push (cons file seconds) *shots*))))

(defun draw-pointer ()
  "A headless browser draws no pointer: a dot stands for it in the pictures."
  (when *frames*
    (js "(function () { var d = document.getElementById('dot'); if (!d) { d = document.createElement('div'); d.id = 'dot'; d.popover = 'manual'; document.body.appendChild(d); d.style.cssText = 'position:fixed;width:14px;height:14px;padding:0;margin:0;border:2px solid #fff;border-radius:50%;background:#d33;pointer-events:none;overflow:hidden;box-shadow:0 0 3px #000'; } else { d.hidePopover(); } d.style.left = '~Dpx'; d.style.top = '~Dpx'; d.showPopover(); return true; })()"
        (- (car *at*) 7) (- (cdr *at*) 7))))

(defun mouse (type &key (button "left") (buttons 0) (count 0))
  (browser:cdp-call *browser* "Input.dispatchMouseEvent"
                    (list :type type :x (car *at*) :y (cdr *at*) :button button :buttons buttons :click-count count)))

(defun spot (selector &optional (across 0.5) (down 0.5))
  "-> (x . y) of a place in the element SELECTOR."
  (let ((text (js "(function () { var r = document.querySelector('~A').getBoundingClientRect(); return Math.round(r.left + r.width * ~F) + ' ' + Math.round(r.top + r.height * ~F); })()"
                  selector across down)))
    (let ((space (position #\Space text)))
      (cons (parse-integer text :end space) (parse-integer text :start space)))))

(defun glide (to function)
  "Move the pointer to TO in a few steps; FUNCTION is called at each."
  (loop with (x0 . y0) = *at*
        with steps = (if *frames* 8 2)
        for i from 1 to steps
        do (setf *at* (cons (round (+ x0 (* (/ i steps) (- (car to) x0)))) (round (+ y0 (* (/ i steps) (- (cdr to) y0))))))
           (funcall function)
           (draw-pointer)
           (picture 0.03)))

(defun point (selector &rest where)
  (glide (apply #'spot selector where) (lambda () (mouse "mouseMoved"))))

(defun click (selector &key (button "left") (count 1) (across 0.5))
  (point selector across)
  (picture 0.3)
  (loop for i from 1 to count
        do (mouse "mousePressed" :button button :buttons (if (string= button "left") 1 2) :count i)
           (mouse "mouseReleased" :button button :count i)))

(defun press (key code &key (modifiers 0) text)
  "Press a key. TEXT is what it types."
  (dolist (type '("keyDown" "keyUp"))
    (browser:cdp-call *browser* "Input.dispatchKeyEvent"
                      (append (list :type type :key key :windows-virtual-key-code code :modifiers modifiers)
                              (when (and text (string= type "keyDown")) (list :text text)))))
  (picture 0.3))

(defun drag (from to)
  "Drag the element FROM onto the element TO, as the browser's own drag and drop."
  (setf *drag* nil)
  (point from 0.3)
  (picture 0.4)
  (mouse "mousePressed" :buttons 1 :count 1)
  (dotimes (i 3)
    (incf (car *at*) 5)
    (mouse "mouseMoved" :buttons 1))
  (wait-until (lambda () (browser:pump-cdp-events *browser* :timeout 0.02) *drag*))
  (flet ((report (type)
           (browser:cdp-call *browser* "Input.dispatchDragEvent"
                             (list :type type :x (car *at*) :y (cdr *at*) :data *drag*))))
    (report "dragEnter")
    (glide (spot to) (lambda () (report "dragOver")))
    (picture 0.9)
    (report "drop")
    (mouse "mouseReleased")))

(defun node (&rest key-path)
  "The selector of a node of the window."
  (let ((path (cons "main" key-path))
        (run *run*))
    (format nil "#ui-~D" (or (ui:ui-call (lambda () (ui:ui-handle run path)) :run run :wait t)
                             (error "no node ~S" path)))))

(defun row (&rest key-path)
  "The row of a tree item, without what is below it."
  (format nil "~A > [data-row]" (apply #'node key-path)))

;;; The steps -------------------------------------------------------------------

(defmacro step-by-step (&body steps)
  "Each of STEPS is (caption expected &body): BODY is done under CAPTION, then the
form EXPECTED has to become true."
  `(progn
     ,@(loop for (caption expected . body) in steps
             collect `(take-step ,caption (lambda () ,expected) (lambda () ,@body)))))

(defun take-step (caption expected function)
  (ui:ui-send (list :caption caption) *run*)
  (wait-until (lambda () (equal caption (js "document.querySelector('h3').textContent"))))
  (picture 0.5)
  (funcall function)
  (let ((ok (wait-until expected)))
    (unless ok (incf *failed*))
    (sleep 0.25)
    (draw-pointer)
    (picture 0.7)
    (format t "~&~:[FAILED  ~;~]~A~%    ~S~%" ok caption (model :last))))

(defun focused-p (text)
  (search text (js "document.activeElement.textContent")))

(defun steps ()
  (step-by-step
    ("Click a mail, then Shift and Down twice: three are selected"
     (equal '(1 2 3) (sort (copy-list (model :selected)) #'<))
     (click (node "split" "mails" 1))
     (dotimes (i 2) (press "ArrowDown" 40 :modifiers 8)))
    ("Delete asks first. The alert is modal: it has the focus, the rest waits"
     (model :asking)
     (click (node "tools" "delete")))
    ("Escape keeps the mails, and the focus is back on the button"
     (and (not (model :asking)) (focused-p "Delete"))
     (press "Escape" 27))
    ("Again, and this time Delete"
     (and (not (model :asking)) (= 3 (length (model :moved))))
     (press "Enter" 13 :text (string #\Return))
     (wait-until (lambda () (js "!!document.querySelector('dialog[open]')")))
     (picture 0.8)
     (click "dialog button"))
    ("A mail that is still arriving is not filed: a rule of the program refuses the drop"
     (not (assoc 5 (model :moved)))
     (drag (node "split" "mails" 5) (row "split" "folders" "archive"))
     (sleep 0.5))
    ("Another one is: drag it onto Archive"
     (equal '(4 "archive") (first (model :moved)))
     (drag (node "split" "mails" 4) (row "split" "folders" "archive")))
    ("The tree by keys: Down to Work, Right opens it, Right goes in"
     (model :work)
     (js "document.querySelector('~A').focus(), true" (node "split" "folders"))
     (dotimes (i 2) (press "ArrowDown" 40))
     (dotimes (i 2)
       (press "ArrowRight" 39)
       (wait-until (lambda () (model :work)))
       (sleep 0.1)))
    ("Archive has the mail that was dropped"
     (equal '("archive") (model :folder))
     (click (row "split" "folders" "archive")))
    ("And back to the inbox"
     (equal '("inbox") (model :folder))
     (click (row "split" "folders" "inbox")))
    ("A right click opens the menu of a mail"
     (eq :read (first (model :last)))
     (click (node "split" "mails" 6))
     (click (node "split" "mails" 6) :button "right")
     (wait-until (lambda () (focused-p "Mark")))
     (picture 0.9)
     (press "Enter" 13 :text (string #\Return)))
    ("A popover at its button: only what is new, of the last days"
     (and (model :unread) (= 28 (model :days)))
     (click (node "tools" "show"))
     (wait-until (lambda () (js "!!document.querySelector('[data-ui-float]:popover-open')")))
     (picture 0.8)
     (click "input[role=switch]")
     (js "document.querySelector('input[type=range]').focus(), true")
     (dotimes (i 2) (press "ArrowLeft" 37)))
    ("A press outside closes it"
     (not (model :showing))
     (click "h3"))
    ("Scroll the list: the rows in view are asked for, the rest is not in the page"
     (plusp (model :start))
     (point (node "split" "mails"))
     (dotimes (i 5)
       (browser:cdp-call *browser* "Input.dispatchMouseEvent"
                         (list :type "mouseWheel" :x (car *at*) :y (cdr *at*) :delta-x 0 :delta-y 700))
       (sleep 0.3)
       (picture 0.25)))
    ("The divider of the split, by the mouse"
     (< 36 (model :position) 48)
     (point (format nil "~A > [role=separator]" (node "split")))
     (mouse "mousePressed" :buttons 1 :count 1)
     (glide (cons (+ (car *at*) 130) (cdr *at*)) (lambda () (mouse "mouseMoved" :buttons 1)))
     (mouse "mouseReleased"))
    ("Type a letter, take a name with Down and Enter"
     (equal "Kathleen" (model :to))
     (click (format nil "~A input" (node "to")))
     (press "k" 75 :text "k")
     (wait-until (lambda () (eql 1 (js "document.querySelectorAll('[role=listbox]:popover-open [role=option]').length"))))
     (picture 0.8)
     (press "ArrowDown" 40)
     (press "Enter" 13 :text (string #\Return)))))

;;; Entry point -----------------------------------------------------------------

(defun write-list ()
  "The pictures and their times, for ffmpeg's concat demuxer."
  (with-open-file (out (merge-pathnames "frames.txt" *frames*) :direction :output :if-exists :supersede)
    (loop for (file . seconds) in (reverse *shots*)
          do (format out "file '~A'~%duration ~,2F~%" file seconds))
    ;; the demuxer passes over the time of the last picture
    (format out "file '~A'~%" (car (first *shots*)))))

(defun size-page (width height)
  (browser:cdp-call *browser* "Emulation.setDeviceMetricsOverride"
                    (list :width width :height height :device-scale-factor 1 :mobile nil)))

(defun use-page (backend width height steps)
  (browser:with-browser (*browser* :timeout 10)
    (size-page width height)
    (browser:cdp-call *browser* "Emulation.setFocusEmulationEnabled" '(:enabled t))
    (browser:cdp-call *browser* "Input.setInterceptDrags" '(:enabled t))
    (browser:on-cdp-event *browser* "Input.dragIntercepted"
                          (lambda (event) (setf *drag* (gethash "data" event))))
    (browser:navigate *browser* (webview:webview-open-url backend))
    (wait-until (lambda () (plusp (webview:webview-backend-views backend))))
    (picture 1)
    (funcall steps)))

(defun use-program (program steps &key frames (width 960) (height 720) (agent-access :read))
  "Run PROGRAM, whose window is \"main\", in a headless browser and call STEPS. FRAMES, a
directory: write the pictures of the video there. -> true when every step did what it
says."
  (let* ((backend (webview:make-webview-backend :mode :browser :open nil))
         (*frames* frames)
         (*shots* '())
         (*failed* 0)
         (thread (bt:make-thread (lambda () (ui:run-ui program :backend backend :name "demo" :agent-access agent-access
                                                               :event-rules (append (ui:ui-event-rules) *rules*)))
                                 :name "demo")))
    (format t "~&ui-backend-webview ~A, ui-protocol ~A: a page in a headless browser, no window.~%~%"
            (asdf:component-version (asdf:find-system "ui-backend-webview"))
            (asdf:component-version (asdf:find-system "ui-protocol")))
    (unwind-protect
         (progn
           (unless (wait-until (lambda () (and (ui:find-ui-run "demo") (webview:webview-backend-url backend))))
             (error "the run did not start"))
           (let ((*run* (ui:find-ui-run "demo")))
             (use-page backend width height steps))
           (when *frames* (write-list)))
      (let ((run (ui:find-ui-run "demo")))
        (when run (ui:ui-stop run)))
      (bt:join-thread thread))
    (format t "~&~D step~:P failed.~%" *failed*)
    (zerop *failed*)))

(defun run-demo (&key frames)
  "Use the mail program. -> true when every step did what it says."
  (use-program (make-instance 'mail)
               (lambda ()
                 (steps)
                 (format t "~&~D of ~D mails are in the page.~%"
                         (js "document.querySelectorAll('~A [role=option]').length" (node "split" "mails"))
                         (length (mails (ui:ui-model *run*)))))
               :frames frames))
