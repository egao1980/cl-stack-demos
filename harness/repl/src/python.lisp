;;;; Section 3: Python. An error keeps its frames; fix the code and retry.

(in-package #:harness-demos-repl)

(defun lines (&rest lines)
  "LINES joined with newlines: code of several lines."
  (format nil "~{~a~^~%~}" lines))

(defparameter *fixed-parser*
  (lines "WORDS = {'one': 1, 'two': 2, 'three': 3}"
         ""
         "def parse_record(line):"
         "    \"\"\"Parse 'name,quantity,price'; the quantity may be a word.\"\"\""
         "    name, quantity, price = line.split(',')"
         "    count = WORDS.get(quantity) or int(quantity)"
         "    return {'name': name, 'quantity': count, 'total': count * float(price)}"))

(defparameter *account-class*
  (lines "class Account:"
         "    def __init__(self, owner, balance):"
         "        self.owner, self.balance = owner, balance"
         "    def describe(self):"
         "        return self.owner + ': ' + str(self.balance)"))

(defparameter *account-class-2*
  (lines "class Account:"
         "    def __init__(self, owner, balance):"
         "        self.owner, self.balance = owner, balance"
         "    def describe(self):"
         "        return f'{self.owner} has {self.balance:.2f} EUR'"
         "    def deposit(self, amount):"
         "        self.balance += amount"
         "        return self.balance"))

(defsection 3 "Python: fix and retry"
  (let ((python (session :python)))
    (scene "A batch job hits a bad record"
      (listing "orders.py, copied to this run's directory:" (uiop:read-file-string (fixture "orders.py")))
      (show (repl-load-system python (work-file "orders.py")))
      (let ((state (show (repl-eval python "orders.process(orders.BATCH)"))))
        (check (stopped-p state) "the error is a debugger-state")
        (note "The request is still open. Its frames are alive in the Python process."))
      (show (repl-backtrace python))
      (show (repl-frame-locals python 0))
      (show (repl-frame-locals python 1))
      (show (repl-frame-source python 0))
      (check (equal (show (repl-eval-in-frame python 1 "(number, line, total)"))
                    "(3, 'gizmo,two,4.00', 27.49)")
             "eval in the caller's frame reads the bad record")
      (show (repl-inspect-condition python)))
    (scene "Fix the parser while the stop is open, then RETRY"
      (unless (repl-debugger-state python) (skip "the stop of the scene before is gone"))
      (listing "*fixed-parser*:" *fixed-parser*)
      (show (repl-compile-string python *fixed-parser* :context "orders"))
      (show (debugger-state-restarts (repl-debugger-state python)))
      (check (equal (values-of (show (repl-invoke-restart python 1))) '("38.99"))
             "RETRY finishes the batch: 38.99")
      (show (repl-debugger-state python)))
    (scene "Look-up"
      (show (repl-documentation python "orders.process"))
      (show (repl-arglist python "orders.process"))
      (show (repl-completions python "orders.p"))
      (show (repl-completions python "str.is") :max 4)
      (check (let ((found (show (repl-find-definitions python "orders.process"))))
               (and found (eql (source-location-line (xref-entry-location (first found))) 12)))
             "orders.process is at line 12 of orders.py")
      (note "parse_record now comes from the string compiled above:")
      (show (repl-find-definitions python "orders.parse_record"))
      (show (repl-apropos python "parse_rec"))
      (show (repl-describe python "orders.parse_record") :max 6))
    (scene "The inspector on a dict"
      (show (repl-inspect python "{'order': orders.parse_record('gizmo,two,4.00'), 'tags': ['new', 'bulk']}"))
      (show (repl-inspect-part python 0))
      (show (repl-inspector-pop python) :max 3))
    (scene "Trace: calls with arguments and return values"
      (repl-events python :clear t)
      (show (repl-trace python "orders.parse_record"))
      (show (repl-eval python "orders.process(orders.BATCH[:2])"))
      (check (= (length (show (trace-events python))) 4) "two calls, four trace events")
      (show (repl-untrace python :all))
      (note ":all traces every Python-level call of an evaluation.")
      (show (repl-trace python :all))
      (show (repl-eval python "orders.process(['nut,two,0.25'])"))
      (show (trace-events python))
      (show (repl-untrace python :all)))
    (scene "A class patched in place: existing instances get the new methods"
      (listing "*account-class*:" *account-class*)
      (show (repl-compile-string python *account-class*))
      (show (repl-eval python (lines "acct = Account('ada', 120)" "acct.describe()")))
      (listing "*account-class-2*:" *account-class-2*)
      (show (repl-compile-string python *account-class-2*))
      (check (equal (values-of (show (repl-eval python "acct.describe()"))) '("'ada has 120.00 EUR'"))
             "the old instance runs the new describe")
      (check (equal (values-of (show (repl-eval python "(acct.deposit(30), type(acct) is Account)")))
                    '("(150, True)"))
             "the old instance has the new method; the class object is the same"))
    (scene "Stepping from breakpoint()"
      (let ((state (show (repl-eval python (lines "breakpoint()"
                                                  "total = orders.process(['bolt,2,1.50'])"
                                                  "total * 100")))))
        (check (and (stopped-p state)
                    (eq (repl-backend-python:debugger-state-kind state) :break))
               "breakpoint() is a live stop of kind :break"))
      (show (repl-step python 0 :mode :into))
      (show (repl-step python 0 :mode :into))
      (show (repl-backtrace python :end 2))
      (show (repl-step python 0 :mode :next))
      (show (repl-step python 0 :mode :next))
      (show (repl-frame-locals python 0))
      (show (repl-step python 0 :mode :out))
      (note "CONTINUE lets the rest run.")
      (check (equal (values-of (show (repl-invoke-restart python 1))) '("300.0"))
             "CONTINUE returns the evaluation's value"))))
