;;; Loaded into a bare SBCL (no ASDF, no policy-protocol): the committed file
;;; is all a caller needs.

(load (merge-pathnames "../generated/trust-decision.lisp" *load-truename*))

(format t "~%== 7. A bare SBCL: only the generated file~%")
(format t "  packages ASDF, POLICY-PROTOCOL, LOGIC-PROTOCOL: ~s~%"
        (mapcar #'find-package '("ASDF" "POLICY-PROTOCOL" "LOGIC-PROTOCOL")))
(dolist (context '(((user deny) (anchor) (admin trust))
                   ((anchor) (key-bits rsa 1024))
                   ((user trust) (key-bits rsa 4096))
                   ()))
  (format t "  ~(~38s~) → ~{~s ~s~}~%" context
          (multiple-value-list (funcall (find-symbol "TRUST-DECISION" "TRUST-RULES") context))))
