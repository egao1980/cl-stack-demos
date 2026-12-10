(defsystem "harness-demos-python-interop"
  :version "0.1.0"
  :description "Demo of python-backend-cffi 0.2.0 (embedded CPython through CFFI) and asdf-python 0.4.2: calls both ways, a wrapped module, a Lisp error crossing Python and coming back as the same condition, numpy arrays shared with no copy in both directions, asyncio with stack promises, a Python class written in Lisp, a CLOS class as a Python type, a Lisp vector lent to numpy (with-python-view), and Lisp threads calling Python on the GIL and free-threaded builds"
  :author "Nikolai Matiushev"
  :license "MIT"
  :defsystem-depends-on ((:version "asdf-python" "0.4.2")
                        (:version "python-backend-cffi" "0.2.0"))
  :depends-on ((:version "python-backend-cffi" "0.2.0")
               "python-backend-cffi/async"
               (:version "buffer-protocol" "0.2.0")
               (:version "event-protocol" "0.7.0")
               "event-protocol/promises"
               "event-backend-libuv"
               "cffi"
               "bordeaux-threads")
  :pathname "src"
  :components ((:python-requirements "python" :packages ("numpy") :python-version "3.14"
                                     :venv "harness-demos-python-interop")
               (:cffi-python "python-cffi")
               (:file "package")
               (:file "demo" :depends-on ("package" "python-cffi"))))
