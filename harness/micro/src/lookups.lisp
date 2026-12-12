;;;; Look-ups as plain forms in cl-stack-micro (#21), with a scripted model:
;;;; arglist and xref before a change, find-definitions, an unknown name.

(in-package #:harness-demos-micro)

(defparameter +shop+
  "(defun apply-discount (price) (* price 9/10))
(defun invoice-total (items) (reduce #'+ (mapcar #'apply-discount items)))
(defun quote-price (price) (format nil \"~,2f\" (apply-discount price)))
"
  "The user's code: APPLY-DISCOUNT and its two callers, in shop.lisp.")

(defparameter *lookup-replies*
  (list
   ";; before changing apply-discount: its lambda list and who calls it
(arglist 'apply-discount)
(xref :calls 'apply-discount)"
   ";; where it is defined
(find-definitions 'apply-discount)"
   ";; an optional rate keeps both callers working
(defun apply-discount (price &optional (rate 1/10)) (* price (- 1 rate)))
(list (invoice-total '(100 200)) (quote-price 50) (apply-discount 100 1/4))"
   ";; failure paths: a misspelt name, an xref type the protocol does not have
(arglist 'apply-discont)
(xref :who-calls 'apply-discount)")
  "The scripted model's replies, one per step; the empty reply after them ends the turn.")

(defun run-lookups (&key (directory (merge-pathnames (format nil "micro-lookups-~36r/" (random (expt 36 6) (make-random-state t)))
                                                     (uiop:temporary-directory))))
  "Load shop.lisp as the user, then run the scripted turn: the screen first,
then the model's side."
  (format t "cl-stack-micro ~a, repl-protocol ~a on ~a ~a~%"
          (asdf:component-version (asdf:find-system "cl-stack-micro"))
          (asdf:component-version (asdf:find-system "repl-protocol"))
          (lisp-implementation-type) (lisp-implementation-version))
  (banner "The user's screen")
  (unwind-protect
       (micro:with-session (s :model (micro:make-scripted-model *lookup-replies*)
                              :directory directory
                              :output-hook (gutter-writer *standard-output*)
                              :display-hook (screen-writer *standard-output*))
         (let ((file (namestring (merge-pathnames "shop.lisp" (uiop:ensure-directory-pathname directory)))))
           (with-open-file (out file :direction :output :if-exists :supersede)
             (write-string +shop+ out))
           (progn
             (format t "~&!(load (compile-file ~s))~%" "shop.lisp")
             (micro:run-user-code s (format nil "(load (compile-file ~s))" file))))
         (let ((result (micro:run-prompt s "give apply-discount a rate argument")))
           (format t "~%run-prompt => ~s~%" result)
           (banner "What the model got back")
           (model-view s)
           result))
    (uiop:delete-directory-tree (uiop:ensure-directory-pathname directory)
                                :validate t :if-does-not-exist :ignore)))
