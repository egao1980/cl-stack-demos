(in-package #:harness-demos-dns)

;;; dnspython through uv: python/dnspy.py decodes octets, builds queries and
;;; resolves through the demo server.

(defun dnspy-script ()
  (namestring (asdf:system-relative-pathname "harness-demos-dns" "python/dnspy.py")))

(defun dnspy (&rest args)
  "Run dnspy.py with ARGS. → its stdout lines, or NIL (and a note) on failure."
  (multiple-value-bind (code out err)
      (proc:run (list* "uv" "run" "--no-project" "--with" "dnspython" "python" "-I"
                       (dnspy-script) args)
                :output :string :error-output :string :timeout 180)
    (if (eql code 0)
        (lines out)
        (progn (note "!! dnspy.py ~{~a~^ ~} exited ~a: ~a" args code err) nil))))
