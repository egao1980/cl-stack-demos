;;;; Output bounds and look-ups in cl-stack-micro (#16, #18), with a scripted
;;;; model: what the user's screen shows, then what the model got back.

(defpackage #:harness-demos-micro
  (:use #:cl)
  (:local-nicknames (#:micro #:cl-stack-micro))
  (:export #:run-bounds #:run-restarts #:run-lookups #:run-wat))

(in-package #:harness-demos-micro)

(defparameter +rows+
  "(with-output-to-string (s) (dotimes (i 300) (format s \"row ~3,'0d \" i)))"
  "A 2400-character string: over the 2000 of *value-cap*.")

(defparameter *replies*
  (list
   (format nil ";; 1. a big value: cut at *value-cap*~%~a" +rows+)
   ";; 2. raise the cap for one look (from the next reply)
(setf *value-cap* 5000)"
   (format nil "~a~%(setf *value-cap* 2000)" +rows+)
   ";; 3. long lists stop at *print-length*, set at bootstrap
(loop for i below 1000 collect i)"
   ";; 4. a long printed output: the screen and the model each get head and tail
(setf *output-cap* 300)"
   "(dotimes (i 400) (format t \"line ~d~%\" i))"
   ";; 5. a look-up that prints goes to the user's screen ...
(describe 'mapcar)"
   ";; ... taken as a value it stays with the model
(with-output-to-string (*standard-output*) (describe 'mapcar))"
   ";; 6. a cap with a bad shape is put back, with a note
(setf *output-cap* :lots)"
   "*output-cap*"
   ";; 7. eval-in-frame prints with the image's *print-circle*
(defun walk (ring n)
  (declare (optimize (debug 3)))
  (if (zerop n) (error \"walked too far, at ~s\" (car ring)) (walk (cdr ring) (1- n))))
(let ((r (list :a :b :c))) (setf (cdr (last r)) r) (walk r 4))"
   "(eval-in-frame 0 \"ring\")"
   "0")
  "The scripted model's replies, one per step; the empty reply after them ends the turn.")

(defun gutter-writer (stream)
  "Printed output as the terminal shows it: a gutter at each line start."
  (let ((at-start t))
    (lambda (text)
      (loop for ch across text
            do (when at-start (write-string "| " stream) (setf at-start nil))
               (write-char ch stream)
               (when (char= ch #\Newline) (setf at-start t)))
      (finish-output stream))))

(defun screen-writer (stream)
  (lambda (kind text)
    (fresh-line stream)
    (case kind
      (:step (format stream "~%~a~%" text))
      (t (write-line (string-right-trim '(#\Newline) text) stream)))
    (finish-output stream)))

(defun banner (text)
  (format t "~%==== ~a ====~%" text))

(defun model-view (session)
  "The output records the model gets back, by step."
  (let ((step 0))
    (dolist (r (micro:image-history session))
      (when (eq (micro:record-kind r) :output)
        (format t "~%-- step ~d, sent to the model:~%~a~%" (incf step) (micro:record-value r))))))

(defun run-bounds (&key (directory (merge-pathnames (format nil "micro-bounds-~36r/" (random (expt 36 6) (make-random-state t)))
                                                    (uiop:temporary-directory))))
  "Run the scripted turn: the screen first, then the model's side."
  (format t "cl-stack-micro ~a on ~a ~a~%"
          (asdf:component-version (asdf:find-system "cl-stack-micro"))
          (lisp-implementation-type) (lisp-implementation-version))
  (banner "The user's screen (display cap 400 characters per form)")
  (unwind-protect
       (micro:with-session (s :model (micro:make-scripted-model *replies*)
                              :directory directory
                              :display-cap 400
                              :output-hook (gutter-writer *standard-output*)
                              :display-hook (screen-writer *standard-output*))
         (let ((result (micro:run-prompt s "show the output bounds")))
           (format t "~%run-prompt => ~s~%" result)
           (banner "What the model got back")
           (model-view s)
           result))
    (uiop:delete-directory-tree (uiop:ensure-directory-pathname directory)
                                :validate t :if-does-not-exist :ignore)))
