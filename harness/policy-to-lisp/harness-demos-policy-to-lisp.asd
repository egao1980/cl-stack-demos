(defsystem "harness-demos-policy-to-lisp"
  :version "0.1.0"
  :description "Demo of policy-protocol 0.7.0 policy-to-lisp: a trust-settings policy compiled to one plain defun, committed as a file, checked against evaluate-policy, run in an SBCL with no policy-protocol; refusals with a fallback restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "policy-protocol" "0.7.0")
               (:version "logic-backend-datalog" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
