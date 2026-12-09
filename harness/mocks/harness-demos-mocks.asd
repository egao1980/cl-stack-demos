(defsystem "harness-demos-mocks"
  :version "0.1.0"
  :description "Demo of rove 0.13.2's rove/mock (egao1980/rove#12, #13, #14; cl-stack#590): a rate-quoting function on cl-stack-http and the datetime-protocol clock, tested with WITH-MOCKED-FUNCTIONS (replacement, :returns, :wraps against a loopback origin, :create, :as), the call records and checks, restore on error / throw / return-from, nesting, calls from real threads, WITH-MOCKED-METHODS (:around, eql specializer, a replaced method put back, a new generic function removed), MOCK-INLINE-WARNING, MOCK-UNDEFINED-FUNCTION with CREATE-FUNCTION, MOCK-ERROR, a Rove suite with its report, and the call records checked against Python unittest.mock"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "rove" "0.13.2")
               "rove/mock"
               (:version "cl-stack-http" "0.2.1")
               (:version "http-backend-dexador" "0.2.4")
               (:version "datetime-protocol" "0.5.1")
               (:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.4")
               "bordeaux-threads" "usocket" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "app")
               (:file "origin")
               (:file "suite")
               (:file "demo")))
