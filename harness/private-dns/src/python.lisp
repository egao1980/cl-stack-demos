(in-package #:harness-demos-private-dns)

;;; dnspython through uv: python/privdns.py.

(defun py-command (&rest args)
  (list* "uv" "run" "-q" "--no-project" "--with" "dnspython[doh]" "--with" "h2" "python" "-I"
         (namestring (asdf:system-relative-pathname "harness-demos-private-dns" "python/privdns.py"))
         args))

(defun py (&rest args)
  "Run privdns.py ARGS → its stdout lines, or NIL (and a note) on failure."
  (multiple-value-bind (code out err)
      (proc:run (apply #'py-command args) :output :string :error-output :string :timeout 240)
    (if (eql code 0)
        (lines out)
        (progn (note "!! privdns.py ~{~a~^ ~} exited ~a: ~a" args code (scrub err)) nil))))
