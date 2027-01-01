(in-package #:web-worker-repl/tests)

;;; The program on a headless run, without an evaluator: what it asks is kept, and the
;;; reports are sent by hand.

(defvar *run*)
(defvar *asked*)

(defmacro with-program ((&rest initargs) &body body)
  `(let* ((*asked* '())
          (*run* (headless:make-headless-ui
                  (make-instance 'repl-program :ask (lambda (&rest request) (push request *asked*))
                                               :image (lambda (request) (push request *asked*))
                                 ,@initargs))))
     (unwind-protect (progn ,@body)
       (ui:ui-stop *run*))))

(defun reported (&rest events)
  (dolist (event events)
    (ui:ui-send (list* :report event) *run*))
  (headless:ui-step *run*))

(defun fired (path event &rest payload)
  (apply #'headless:ui-fire *run* (cons "main" path) event payload)
  (headless:ui-step *run*))

(defun typed (text)
  (fired '("input" "form") :change text))

(defun entered (text)
  (typed text)
  (fired '("input" "form") :submit text))

(defun clicked (&rest path)
  (fired path :click))

(defun prop (name &rest path)
  (getf (ui:ui-node-props (cons "main" path) :run *run*) name))

(defun field () (prop :value "input" "form"))
(defun status () (prop :string "status"))
(defun outline () (ui:ui-tree-text (ui:ui-tree :run *run*)))

(deftest an-evaluation
  (with-program ()
    (entered "(f)")
    (ok (equal *asked* '((:evaluate 1 "(f)"))))
    (ok (equal (field) ""))
    (ok (equal (status) "Evaluating…"))
    (reported '(:begin 1) '(:output 1 "hello") '(:values 1 ("1" "2")) '(:done 1 "SHOP"))
    (ok (equal (prop :text "transcript" "entry-1" "form") "CL-USER> (f)"))
    (ok (equal (prop :text "transcript" "entry-1" "output-0") "hello"))
    (ok (equal (prop :text "transcript" "entry-1" "values-1") (format nil "=> 1~%=> 2")))
    (ok (equal (prop :label "input" "form") "SHOP>"))
    (ok (equal (status) "Ready."))
    (testing "a blank line is not evaluated"
      (entered "  ")
      (ok (= (length *asked*) 1)))))

(deftest the-debugger
  (with-program ()
    (entered "(f)")
    (reported '(:begin 1)
              '(:stopped 1 1 "SIMPLE-ERROR" "No tea." (("USE-VALUE" "Use it." t) ("ABORT" "Give up." nil))))
    (ok (equal (prop :text "stop" "debugger" "condition") "Debugger, level 1: SIMPLE-ERROR"))
    (ok (equal (prop :label "stop" "debugger" "restarts" "restart-1") "ABORT: Give up."))
    (testing "a restart that needs a value waits for one"
      (ng (prop :enabled "stop" "debugger" "restarts" "restart-0"))
      (fired '("stop" "debugger" "value") :change "42")
      (ok (prop :enabled "stop" "debugger" "restarts" "restart-0"))
      (clicked "stop" "debugger" "restarts" "restart-0")
      (ok (equal (first *asked*) '(:restart 1 0 "42"))))
    (reported '(:resumed 1 0) '(:left 1) '(:values 1 ("42")) '(:done 1 "CL-USER"))
    (ok (equal (prop :string "transcript" "entry-1" "chose-1") "restart USE-VALUE"))
    (ng (prop :visible "stop"))))

(deftest stops-in-stops
  (with-program ()
    (entered "(f)")
    (reported '(:stopped 1 1 "A" "a" (("ABORT" "" nil))))
    (entered "(g)")
    (reported '(:begin 2) '(:stopped 2 2 "B" "b" (("ABORT" "" nil))))
    (ok (search "level 2: B" (prop :text "stop" "debugger" "condition")))
    (reported '(:resumed 2 0) '(:left 2) '(:aborted 2 "CL-USER"))
    (ok (search "level 1: A" (prop :text "stop" "debugger" "condition")))
    (ok (equal (prop :string "transcript" "entry-2" "state") "given up"))))

(deftest a-form-over-several-lines-in-the-field
  (with-program ()
    (entered "(list 1")
    (reported '(:begin 1) '(:unfinished 1 "(list 1"))
    (ok (equal (prop :text "unfinished" "lines") "(list 1"))
    (entered "2)")
    (ok (equal (first *asked*) (list :evaluate 2 (format nil "(list 1~%2)"))))
    (reported '(:begin 2) '(:unfinished 2 "x"))
    (clicked "unfinished" "forget")
    (ng (prop :visible "unfinished"))))

(deftest history
  (with-program ()
    (dolist (text '("one" "two" "two" "three")) (entered text))
    (typed "draft")
    (flet ((after (button) (clicked "input" button) (field)))
      (ok (equal (loop repeat 4 collect (after "older")) '("three" "two" "one" "one")))
      (ok (equal (loop repeat 4 collect (after "newer")) '("two" "three" "draft" "draft")))
      (testing "the lines of one form are one text"
        (entered "(list 1")
        (reported '(:begin 5 "(list 1") '(:unfinished 5 "(list 1"))
        (entered "2)")
        (ok (equal (list (after "older") (after "older")) '("(list 1 2)" "three")))))))

(deftest a-world-after-a-stopped-one
  (with-program ()
    (ui:ui-send '(:earlier-world ("(loop)" "(f)") "(loop)" (:state :none)) *run*)
    (headless:ui-step *run*)
    (ok (search "new world" (prop :string "transcript" "entry-1" "lost")))
    (clicked "input" "older")
    (ok (equal (field) "(loop)"))))

(defparameter *image* '(:state :started :saved-at "on 1 Jan at 12:30" :bytes 10300000))

(defun told (&rest message)
  (ui:ui-send message *run*)
  (headless:ui-step *run*))

(defun shown-buttons ()
  (loop for name in '("save" "restore" "fresh" "forget")
        when (prop :visible "image" "buttons" name) collect name))

(deftest saving-the-image
  (with-program ()
    (ok (equal (shown-buttons) '("save")))
    (clicked "image" "buttons" "save")
    (ok (equal *asked* '(:save)))
    (ok (equal (prop :string "image" "about") "Saving the image…"))
    (ng (prop :enabled "image" "buttons" "save"))
    (told :image (list* :state :saved (cddr *image*)))
    (ok (equal (prop :string "image" "about")
               "A reload starts from the image saved on 1 Jan at 12:30 (10.3 MB)."))
    (ok (equal (shown-buttons) '("save" "fresh" "forget")))
    (testing "a save that fails leaves the old image"
      (clicked "image" "buttons" "save")
      (told :image nil "the disk is full.")
      (ok (equal (prop :string "image" "refusal") "The image was not saved: the disk is full."))
      (ok (search "12:30" (prop :string "image" "about"))))
    (clicked "image" "buttons" "forget")
    (ok (eq (first *asked*) :forget))))

(deftest no-image-of-the-debugger
  (with-program ()
    (entered "(f)")
    (ng (prop :enabled "image" "buttons" "save") "while it is evaluated")
    (reported '(:begin 1) '(:stopped 1 1 "ERROR" "No." (("ABORT" "Give up." nil))))
    (ng (prop :enabled "image" "buttons" "save"))
    (ok (prop :visible "image" "stopped"))
    (reported '(:resumed 1 0) '(:left 1) '(:aborted 1 "CL-USER"))
    (ok (prop :enabled "image" "buttons" "save"))
    (ng (prop :visible "image" "stopped"))))

(deftest a-world-from-an-image
  (let (model)
    (with-program ()
      (entered "(f)")
      (reported '(:begin 1) '(:values 1 ("F")) '(:done 1 "SHOP"))
      (clicked "image" "buttons" "save")
      (setf model (ui:ui-model *run*)))
    (with-program (:model model)
      (told :earlier-world '() "(loop)" *image*)
      (ok (equal (prop :string "image" "about")
                 "This world started from the image saved on 1 Jan at 12:30 (10.3 MB). Save again to keep what you define from now on."))
      (ok (prop :enabled "image" "buttons" "save"))
      (testing "its transcript, prompt and history are those of the image"
        (ok (equal (prop :text "transcript" "entry-1" "values-0") "=> F"))
        (ok (equal (prop :label "input" "form") "SHOP>"))
        (clicked "input" "older")
        (ok (equal (field) "(f)")))
      (ok (search "started from the image saved on 1 Jan" (prop :string "transcript" "entry-2" "lost")))
      (clicked "image" "buttons" "fresh")
      (ok (eq (first *asked*) :fresh)))))

(deftest images-that-cannot-be-used
  (loop for (state text buttons)
          in '((:kept "The image saved on 1 Jan at 12:30 (10.3 MB) is still there" ("save" "restore" "forget"))
               (:other-build "another version of this page" ("save" "forget"))
               (:broken "could not be started (bad)" ("save" "forget"))
               (:in-use "Another tab" ())
               (:unavailable "does not let the page keep files" ()))
        do (with-program ()
             (told :image (list* :state state :problem "bad" (cddr *image*)))
             (ok (search text (prop :string "image" "about")))
             (ok (equal (shown-buttons) buttons)))))

(deftest a-long-transcript
  (with-program ()
    (loop for id from 1 to 45
          do (entered "1") (reported (list :done id "CL-USER")))
    (ok (equal (prop :string "dropped") "5 older evaluations are not shown."))
    (ng (search "entry-5]" (outline)))
    (ok (search "entry-6]" (outline)))))
