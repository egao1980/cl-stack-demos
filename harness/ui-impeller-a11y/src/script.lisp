(in-package #:harness-demos-ui-impeller-a11y)

;;; What the client reads and does, step by step. An element is what the client read of it, a
;;; plist: :KIND :NAME :VALUE :STATES :TEXT :PLACE.

(defun words (element)
  "An element in one line: kind, name, value and states."
  (destructuring-bind (&key kind name value states &allow-other-keys) element
    (format nil "~a ~s~@[, value ~a~]~{, ~a~}" kind name
            (and value (if (stringp value) (format nil "~s" (one-line value)) value)) states)))

(defun one-line (text)
  "TEXT of the client with a sign for each line break."
  (substitute (code-char #x21B5) (code-char #x2028) text))

(defun find-element (stage kind name)
  "Go to the element -> what the client reads of it."
  (check (eq (ask stage "find" kind name) t) "the client finds ~a ~s" kind name)
  (ask stage "read"))

(defun act (stage &rest fields)
  "The client asks for something, and what came of it is done -> its answer."
  (prog1 (apply #'ask stage fields) (settle stage)))

(defun reads (stage key value label)
  "What the client reads of the element it is at, once KEY of it is VALUE; a client is told a
moment after the turn. A check that it becomes that."
  (let ((element nil))
    (check (loop repeat 100
                 thereis (equalp (getf (setf element (ask stage "read")) key) value)
                 do (sleep 1/50))
           "~a: the client reads ~s, not ~s" label (getf element key) value)
    element))

(defun hears (stage expected)
  "Print what the program heard and check it."
  (let ((heard (take-heard stage)))
    (out "  the program hears  ~:[nothing~;~:*~{~s~^ ~}~]" heard)
    (check (equalp heard expected) "the program hears ~s, not ~s" heard expected)))

(defun title (control &rest arguments)
  (out "~%~?" control arguments))

;;; ---- reading ----

(defparameter *window*
  '(("Window" "Library: front desk") ("Table" "Readers") ("DataItem" "Ada, 36") ("DataItem" "Bob, 40")
    ("DataItem" "Eve, 29") ("Edit" "Card number") ("Edit" "Note") ("Edit" "Staff password")
    ("Edit" "Book") ("Slider" "Weeks") ("CheckBox" "Remind by e-mail") ("ComboBox" "Bring back to")
    ("Button" "Lend") ("Button" "Take back") ("Text" "Nothing lent yet."))
  "The elements the client has to find, in this order, among those of the window.")

(defun walk (stage)
  (title "1. The client walks the window: kind, name, value, states; x, y, width, height in pixels")
  (let* ((all (ask stage "walk"))
         (origin (window-origin stage))
         (found (loop for element in all
                      for pair = (list (getf element :kind) (getf element :name))
                      when (member pair *window* :test #'equal) collect pair)))
    (dolist (element all)
      (destructuring-bind (x y width height) (getf element :place)
        (out "  ~va~va ~{~d~^ ~}" (* 2 (getf element :depth)) ""
             (- 74 (* 2 (getf element :depth))) (words element)
             (mapcar #'round (list (- x (first origin)) (- y (second origin)) width height)))))
    (check (equal found *window*) "the window for the client is ~s" found)
    (let ((lend (find-element stage "Button" "Lend")))
      (check (every (lambda (told drawn) (<= (abs (- told drawn)) 1))
                    (getf lend :place)
                    (destructuring-bind (x y width height)
                        (on-ui (stage) (core:rendered-rectangle (stage-run stage)
                                                                '("main" "page" "loan" "buttons" "lend")))
                      (let ((scale (core:rendered-backend-scale (stage-backend stage))))
                        (list (+ (first origin) (* scale x)) (+ (second origin) (* scale y))
                              (* scale width) (* scale height)))))
             "the button is where it is drawn"))
    (hears stage '())
    (beat stage 3 "The client walks the window" :then-title "It finds"
                                                :then (loop for (kind name) in (subseq *window* 1 12) collect (format nil "~a: ~a" kind name)))))

(defun read-and-choose-row (stage)
  (title "2. A row is read as its cells; for UI Automation a row that can be chosen is a toggle")
  (let ((ada (find-element stage "DataItem" "Ada, 36")))
    (out "  reads   ~a" (words ada))
    (check (equal (getf ada :states) '("on")) "Ada's row is the chosen one")
    (beat stage 2 "A row is read as its cells" :at ada))
  (let ((bob (find-element stage "DataItem" "Bob, 40")))
    (out "  reads   ~a" (words bob))
    (check (equal (getf bob :states) '("off")) "Bob's row is not chosen")
    (act stage "toggle")
    (let ((after (reads stage :states '("on") "Bob's row")))
      (out "  Toggle  ~a" (words after))
      (hears stage '((:set :reader (1))))
      (let ((card (find-element stage "Edit" "Card number")))
        (out "  reads   ~a" (words card))
        (check (equal (getf card :value) "LX-2041") "the card is Bob's"))
      (beat stage 2 "It chooses another row" :at after :does "Toggle"
                                             :then '("The program hears:" ":select (1), counted from 0")))))

;;; ---- acting ----

(defun change-fields (stage)
  (title "3. A text, a number, a check box, a list")
  (flet ((change (kind name command argument key value heard film)
           (let ((before (find-element stage kind name)))
             (out "  reads   ~a" (words before))
             (check (eq t (if argument (act stage command argument) (act stage command)))
                    "~a does ~a" name command)
             (let ((after (reads stage key value name)))
               (destructuring-bind (method seconds title) film
                 (out "  ~a  ~a" method (words after))
                 (hears stage (list heard))
                 (beat stage seconds title :at after :does method
                       :then (list (format nil "Before: ~a"
                                           (if (eq key :states)
                                               (first (getf before key))
                                               (getf before key)))
                                   "The program hears:" (format nil ":change ~s" (third heard)))))))))
    (change "Edit" "Book" "set-value" "The Sea Atlas" :value "The Sea Atlas"
            '(:set :book "The Sea Atlas") '("SetValue \"The Sea Atlas\"" 5/2 "It sets a text"))
    (change "Slider" "Weeks" "set-number" "5" :value 5 '(:set :weeks 5)
            '("SetValue 5" 2 "It sets a number"))
    (change "CheckBox" "Remind by e-mail" "toggle" nil :states '("on") '(:set :remind t)
            '("Toggle" 2 "It ticks a check box")))
  (let ((place (find-element stage "ComboBox" "Bring back to")))
    (out "  reads   ~a" (words place))
    (act stage "expand")
    (let ((open (reads stage :states '("expanded") "the list")))
      (out "  Expand  ~a" (words open))
      (let ((bus (find-element stage "ListItem" "Book bus")))
        (out "  reads   ~a" (words bus))
        (beat stage 2 "It opens a list and finds an option" :at bus :does "Expand on Bring back to"))
      (act stage "select")
      (find-element stage "ComboBox" "Bring back to")
      (let ((after (reads stage :value "Book bus" "the choice")))
        (out "  Select  ~a" (words after))
        (check (equal (getf after :states) '("collapsed")) "the list is closed again")
        (hears stage '((:set :place "bus")))
        (beat stage 2 "It chooses the option" :at after :does "Select"
              :then '("The program hears:" ":change \"bus\""))))))

(defun be-refused (stage)
  (title "4. What the person may not do, the client may not do either")
  (loop for (kind name command argument method film)
          in '(("Edit" "Card number" "set-value" "LX-9999" "SetValue \"LX-9999\"" "A read-only field refuses")
               ("Button" "Take back" "invoke" nil "Invoke" "A disabled button refuses"))
        do (let* ((before (find-element stage kind name))
                  (answer (if argument (act stage command argument) (act stage command)))
                  (after (ask stage "read")))
             (out "  reads   ~a" (words before))
             (out "  ~a  refused: ~a" method (if (consp answer) (second answer) "no"))
             (check (and (consp answer) (eq (first answer) :error)) "~a refuses" name)
             (check (equalp before after) "~a is as it was" name)
             (beat stage 2 film :at after :does method
                   :then (list (format nil "Refused: ~a" (if (consp answer) (second answer) "no"))
                               "The program hears nothing"))))
  (hears stage '()))

;;; ---- the secret ----

(defparameter *password* "Zq7-heron-lantern-orbit-quill-"
  "An invented one of 30 characters. No prefix of three or more is part of any other text here.")

(defun mentions-p (texts text)
  (some (lambda (one) (search text one :test #'char-equal)) texts))

(defun keep-the-secret (stage)
  (title "5. The password: 0, 3 and 30 characters, and the client reads the same each time")
  (let ((field (find-element stage "Edit" "Staff password"))
        (first-reading (ask stage "everything" "element")))
    (out "  reads   ~a" (words field))
    (check (equal (getf field :states) '("password")) "it is known as a password")
    (check (not (getf field :text)) "it gives no text to read by character")
    (flet ((same (who count)
             (let ((now (ask stage "read")) (all (ask stage "everything" "element")))
               (check (equalp now field) "~d characters ~a: the client reads the same" count who)
               (check (equal all first-reading) "~d characters ~a: no property differs" count who)
               (check (or (zerop count)
                          (not (mentions-p (ask stage "everything" "window") (subseq *password* 0 3))))
                      "~d characters ~a: they are nowhere in the window" count who)
               (out "  ~2d characters ~a: ~a; ~d properties and texts, none differs" count who
                    (words now) (length all)))))
      (dolist (count '(0 3 30))
        (put stage :pin (subseq *password* 0 count))
        (same "from the program" count)
        (beat stage (if (= count 30) 2 3/2) "A password is no text and no length"
              :at (ask stage "read") :then-title "In the field now"
              :then (list (format nil "~d characters" count)
                          "The picture always has eight marks")))
      (hears stage '())
      (dolist (count '(3 30))
        (put stage :pin "")
        (check (eq t (act stage "set-value" (subseq *password* 0 count))) "the client sets the password")
        (hears stage '((:set :pin "(not shown)")))
        (same "from the client" count)))
    (beat stage 2 "It can set the password, not read it" :at (ask stage "read")
          :does "SetValue (30 characters)" :then '("The program hears:" ":change"))))

;;; ---- text ----

(defun read-text (stage)
  (title "6. A text by character, word and line, at the caret")
  (let ((note (find-element stage "Edit" "Note")))
    (out "  reads   ~a; it has a text to walk through" (words note))
    (check (getf note :text) "the note can be read by character")
    (check (equal (ask stage "text") (substitute (code-char #x2028) #\Newline *note*)) "the whole text")
    (loop for (caret character word line film-p)
            in `((8 "l" "lot " ,(format nil "Reads a lot ~a these days." *grin*) t)
                 (12 ,*grin* nil ,(format nil "Reads a lot ~a these days." *grin*) t)
                 (28 "k" "Likes " "Likes maps and old atlases." nil))
          do (act stage "caret" caret)
             (let ((units (mapcar (lambda (unit) (string-right-trim '(#\Return #.(code-char #x2028)) unit))
                                  (ask stage "units")))
                   (drawn (on-ui (stage)
                            (core:rendered-text-selection
                             (stage-run stage) '("main" "page" "reader" "note")))))
               (out "  caret before character ~2d: ~{character ~s, word ~s, line ~s~}" caret units)
               (check (equal (first units) character) "at ~d the character is ~s" caret character)
               (check (or (null word) (equal (second units) word)) "at ~d the word is ~s" caret word)
               (check (equal (third units) line) "at ~d the line is ~s" caret line)
               (check (eql (cdr drawn) caret) "the field's caret is at ~d: ~s" caret drawn)
               (when film-p
                 (beat stage 5/2 "It reads at the caret" :at note
                                                         :does (format nil "Caret before character ~d" caret)
                                                         :then (loop for name in '("Character" "Word" "Line") for unit in units
                                                                     collect (format nil "~a: ~a" name unit)))))))
  (hears stage '()))

;;; ---- the button and the dialog ----

(defun lend (stage)
  (title "7. A button opens a dialog, and the client sees only that")
  (let ((button (find-element stage "Button" "Lend")))
    (out "  reads   ~a" (words button))
    (check (eq t (act stage "invoke")) "the button is pressed")
    (hears stage '(:ask))
    (let ((all (ask stage "walk")))
      (dolist (element all) (out "  ~va~a" (* 2 (getf element :depth)) "" (words element)))
      (check (notany (lambda (element) (equal (getf element :name) "Book")) all)
             "what is behind the dialog is not there")
      (check (find "Bob takes The Sea Atlas for 5 weeks." all
                   :key (lambda (element) (getf element :name)) :test #'equal)
             "the dialog has what the client set")
      (let ((yes (find-element stage "Button" "Lend it")))
        (beat stage 2 "It presses Lend, and a dialog opens" :at yes :does "Invoke on Lend"
                                                            :then '("The program hears:" ":click")))))
  (act stage "invoke")
  (hears stage '(:lend))
  (let ((status (find-element stage "Text" "Lent to Bob: The Sea Atlas, 5 weeks.")))
    (out "  Invoke  ~a" (words status))
    (beat stage 2 "It presses Lend it and reads the result" :at status :does "Invoke on Lend it"
                                                            :then '("The program hears:" ":click"))))
