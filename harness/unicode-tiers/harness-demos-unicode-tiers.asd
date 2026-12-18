(defsystem "harness-demos-unicode-tiers"
  :version "0.1.0"
  :description "Demo of cl-stack-unicode 0.1.0 and unicode-protocol 0.2.0: which Unicode backend this Lisp gets and why (ICU, then the implementation's tables, then pure Lisp), the three tiers answering the same questions, a preference override, and the conditions and restarts on the way"
  :author "Nikolai Matiushev"
  :license "MIT"
  ;; cl-stack-unicode alone brings the best backend for this Lisp; the two lower
  ;; tiers are loaded as well only so the demo can compare them.
  :depends-on ((:version "cl-stack-unicode" "0.1.0")
               (:feature :sbcl (:version "unicode-backend-sbcl" "0.3.0"))
               (:version "unicode-backend-cl-unicode" "0.5.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
