;;; Stands for the Flutter shell in section 8, so that it needs no display. Run by the demo
;;; in a fresh image (SBCL), not loaded into it:
;;;   LISP... --load shell.lisp --end-toplevel-options RECORD [stay] ARGUMENT...
;;; It writes RECORD: a line per ARGUMENT, a line per line of standard input, "end of input".
;;; Then it exits with 0, or with "stay" sleeps until it is killed (a minute at most).

(destructuring-bind (record &rest arguments) (rest sb-ext:*posix-argv*)
  (let ((stay (equal "stay" (first arguments))))
    (with-open-file (out record :direction :output :if-exists :supersede
                                :external-format :utf-8)
      (dolist (argument (if stay (rest arguments) arguments))
        (format out "argument ~A~%" argument))
      (loop for line = (read-line *standard-input* nil)
            while line
            do (format out "input ~A~%" (string-right-trim '(#\Return) line)))
      (format out "end of input~%"))
    (when stay (sleep 60))
    (sb-ext:exit :code 0 :abort t)))
