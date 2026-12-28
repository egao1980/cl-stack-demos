;;;; An approval queue in the page (ui-flutter 0.12.1): an agent asks to delete files, a person
;;;; answers with the keyboard, and each question starts at its first button. Only a film:
;;;; ui-flutter's own tests/approval-page-test.lisp checks the same.

(in-package #:harness-demos-ui-flutter)

(command:define-command-group files () (:label "Files"))

(command:define-command remove-file ((name string))
  (:groups files) (:effect :destructive))

(defstruct folder
  (commands nil) (files '("old.log" "thesis.txt" "photos.zip" "letters.txt")))

(defmethod command:context-facts ((model folder)) '())
(defmethod command:context-groups ((model folder)) '(files))
(defmethod ui-commands:model-command-state ((model folder)) (folder-commands model))
(defmethod ui-commands:model-with-command-state ((model folder) state)
  (let ((new (copy-folder model)))
    (setf (folder-commands new) state)
    new))

(defclass keeper (ui-commands:command-program)
  ()
  (:documentation "Keeps a folder. A file goes once a person has said yes."))

(defmethod ui:ui-init ((program keeper)) (make-folder))

(defmethod ui:ui-update ((program keeper) model message)
  (let ((new (copy-folder model)))
    (setf (folder-files new)
          (remove (getf (rest message) :name) (folder-files model) :test #'string=))
    new))

(defmethod ui:ui-view ((program keeper) model)
  (list (ui:window (append (loop for file in (folder-files model)
                                 collect (ui:text file :key file))
                           (ui-commands:command-surfaces model))
                   :key "main" :title "Folder")))

(defun call-with-folder-page (build program function)
  "Call FUNCTION with the page of a folder in PROGRAM, a browser with no window, and its run."
  (let* ((run (headless:make-headless-ui (make-instance 'keeper) :name "folder" :agent-access :act))
         (endpoint (wire:make-wire-endpoint run :run-id "folder-1")))
    (unwind-protect
         (ufl:with-served-shell (served endpoint :build build)
           (browser:with-browser (page :executable program :args '("--window-size=720,480"))
             (browser:navigate page (ufl:served-shell-url served))
             (run-until "the page attaches" run '() (lambda () (attached-p run endpoint))
                        :timeout 60)
             (enable-semantics run page)
             (funcall function page run)))
      (ui:ui-stop run))))

(defun film-approvals (frames &key (web-build ufl:*web-build*))
  "Write pictures of the page of a folder, ten a second, to frame-0001.png and on in the
directory FRAMES, while the agent Bo asks and a person answers. No window is opened. It is an
error when another file is removed than the one the person said yes to."
  (let ((ufl:*web-build* web-build)
        (frames (uiop:ensure-directory-pathname frames))
        (count 0))
    (ensure-directories-exist frames)
    (call-with-folder-page
     (ufl:find-web-build) (browser:find-browser-executable)
     (lambda (page run)
       (labels ((film (seconds)
                  (loop repeat (round (* 10 seconds))
                        do (linger run 1/20)
                           (with-open-file (file (merge-pathnames
                                                  (format nil "frame-~4,'0D.png" (incf count))
                                                  frames)
                                                 :direction :output :if-exists :supersede
                                                 :element-type '(unsigned-byte 8))
                             (write-sequence (browser:screenshot page) file))))
                (asked (name)
                  (run-until name run '()
                             (lambda ()
                               (search (format nil ":name ~S" name) (page-text page)))))
                (files (expected)
                  (assert (equal expected (folder-files (ui:ui-model run))))))
         (film 1)
         (let ((ui:*ui-agent* "Bo"))
           (dolist (name '("old.log" "thesis.txt" "photos.zip"))
             (ui-commands:ui-run-command (list 'remove-file :name name) :run run)))
         (asked "old.log")
         (caption page "Bo asks to remove three files")
         (film 3)
         (press page "Tab")
         (caption page "Tab: Run")
         (film 2)
         (press page "Enter")
         (caption page "Enter")
         (asked "thesis.txt")
         (files '("thesis.txt" "photos.zip" "letters.txt"))
         (film 1)
         (caption page "The next question starts at Do not run")
         (film 3)
         ;; Twice at once: the second is from before the next question was drawn.
         (press page "Enter")
         (press page "Enter")
         (caption page "Enter twice at once: one answer")
         (asked "photos.zip")
         (film 3)
         (files '("thesis.txt" "photos.zip" "letters.txt"))
         (asked "photos.zip")
         (press page "Enter")
         (caption page "Enter: not run")
         (film 2)
         (files '("thesis.txt" "photos.zip" "letters.txt"))
         (assert (null (ui-commands:command-approval-key (ui:ui-model run))))
         (out "FILM: ~D frames" count))))))
