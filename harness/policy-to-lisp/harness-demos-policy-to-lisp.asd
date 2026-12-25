(defsystem "harness-demos-policy-to-lisp"
  :version "0.2.0"
  :description "Demo of policy-protocol 0.8.0 policy-to-lisp: a trust-settings policy compiled to one plain defun, committed as a file, checked against evaluate-policy, run in an SBCL with no policy-protocol; refusals with a fallback restart; the relations a policy reads (policy-relations) and bad facts refused by both"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "policy-protocol" "0.8.1")
               (:version "logic-backend-datalog" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
