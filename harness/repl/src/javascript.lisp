;;;; Sections 4 and 5: JavaScript over the DevTools protocol. Node.js started
;;;; for the demo, then a page of a headless browser.

(in-package #:harness-demos-repl)

(defparameter *cart-js*
  (lines "function lineTotal(item) {"
         "  return item.price * item.quantity;"
         "}"
         ""
         "function cartTotal(cart, discount) {"
         "  let sum = 0;"
         "  for (const item of cart) sum += lineTotal(item);"
         "  debugger;"
         "  return sum + discount;        // the bug: a discount should come off"
         "}"
         ""
         "function checkout(cart) {"
         "  return 'total: ' + cartTotal(cart, 5).toFixed(2);"
         "}"))

(defparameter *cart-js-fixed*
  (lines "function lineTotal(item) {"
         "  return item.price * item.quantity;"
         "}"
         ""
         "function cartTotal(cart, discount) {"
         "  let sum = 0;"
         "  for (const item of cart) sum += lineTotal(item);"
         "  return sum - discount;"
         "}"
         ""
         "function checkout(cart) {"
         "  return 'total: ' + cartTotal(cart, 5).toFixed(2);"
         "}"))

(defsection 4 "Node.js: pause, live edit, restart the frame"
  (let ((node (session :node)))
    (scene "A debugger statement pauses the evaluation"
      (listing "*cart-js*:" *cart-js*)
      (show (repl-compile-string node *cart-js* :filename "/demo/cart.js"))
      (show (repl-eval node "const cart = [{ name: 'tea', price: 4.5, quantity: 2 }, { name: 'cup', price: 6, quantity: 1 }]; cart"))
      (check (stopped-p (show (repl-eval node "checkout(cart)"))) "the debugger statement is a stop")
      (show (repl-backtrace node :end 3))
      (show (repl-frame-locals node 0))
      (show (repl-frame-source node 0))
      (check (equal (show (repl-eval-in-frame node 0 "sum - discount")) "10")
             "eval in the paused frame")
      (check (stopped-p (show (repl-step node 0 :mode :next))) "a step is another stop")
      (show (repl-frame-source node 0)))
    (scene "Live edit of the paused function, then restart its frame"
      (unless (repl-debugger-state node) (skip "the stop of the scene before is gone"))
      (unless (show (repl-capability-p node :patch-live-frame))
        (skip "this Node does not allow live edit (--inspector-live-edit)"))
      (note "Same file name while paused: Debugger.setScriptSource replaces the running code.")
      (listing "*cart-js-fixed* (the changed lines):"
               (lines "  for (const item of cart) sum += lineTotal(item);" "  return sum - discount;"))
      (show (repl-compile-string node *cart-js-fixed* :filename "/demo/cart.js"))
      (check (stopped-p (show (repl-restart-frame node 0))) "the frame starts again and stops")
      (show (repl-backtrace node :end 2))
      (check (equal (values-of (show (repl-invoke-restart node 1))) '("'total: 10.00'"))
             "CONTINUE runs the new code: total 10.00")
      (show (repl-eval node "checkout(cart)")))
    (scene "An uncaught exception pauses the same way"
      (check (stopped-p (show (repl-eval node "checkout(null)"))) "the exception is a stop")
      (show (repl-backtrace node :end 3))
      (show (repl-frame-locals node 0))
      (show (repl-inspect-condition node) :max 6)
      (note "V8 cannot restart a frame at an exception stop; the backend says so.")
      (show-refusal (repl-restart-frame node 0) repl-remote-error)
      (check (let ((r (show (repl-invoke-restart node 0))))
               (and (typep r 'eval-result) (eval-result-aborted-p r)))
             "ABORT gives an aborted result"))
    (scene "Stepping"
      (show (repl-eval node "debugger; checkout(cart)"))
      (show (repl-step node 0 :mode :into))
      (show (repl-step node 0 :mode :into))
      (show (repl-backtrace node :end 3))
      (show (repl-step node 0 :mode :out))
      (show (repl-backtrace node :end 2))
      (check (equal (values-of (show (repl-invoke-restart node 1))) '("'total: 10.00'"))
             "CONTINUE after the steps"))
    (scene "A REPL: top-level await, console output, declaring again"
      (show (repl-eval node "await new Promise(resolve => setTimeout(() => resolve('later'), 200))"))
      (show (repl-eval node "console.log('cart has', cart.length, 'lines'); cart.map(i => i.name)"))
      (repl-output node :clear t)
      (show (repl-eval node "setTimeout(() => console.log('a timer wrote this between evaluations'), 150); 'scheduled'"))
      (check (search "a timer wrote this" (show (later-output node))) "output between evaluations")
      (show (repl-eval node "let n = 1; n"))
      (show (repl-eval node "let n = 2; n")))
    (scene "Look-up, inspector, trace"
      (check (member "process.version" (show (repl-completions node "process.ver")) :test #'equal)
             "process.ver completes to process.version")
      (show (repl-arglist node "cartTotal"))
      (show (repl-describe node "checkout") :max 6)
      (show (repl-find-definitions node "cartTotal"))
      (show (repl-apropos node "Total"))
      (show (repl-inspect node "cart"))
      (show (repl-inspect-part node 0))
      (repl-events node :clear t)
      (show (repl-trace node "lineTotal"))
      (show (repl-eval node "checkout(cart)"))
      (check (= (length (show (trace-events node))) 4) "two calls, four trace events")
      (show (repl-untrace node :all))
      (show-refusal (repl-trace node :all)))
    (scene "Contexts"
      (show (repl-eval node "const vm = require('vm'); const box = vm.createContext({ answer: 42 }, { name: 'sandbox' }); typeof answer"))
      (check (equal (values-of (show (repl-eval node "answer + 1" :context "sandbox"))) '("43"))
             ":context names the vm context")
      (show (repl-list-threads node)))))

(defparameter *page-js*
  (lines "function addItem(text) {"
         "  const list = document.querySelector('ol');"
         "  const item = document.createElement('li');"
         "  item.textContent = text;"
         "  list.appendChild(item);"
         "  return list.children.length;"
         "}"))

(defsection 5 "A browser page"
  (let ((page (session :page)))
    (scene "Attach to headless Chrome"
      (note "Started by the demo: --headless=new --remote-debugging-port=0, a fresh profile, a mock keychain.")
      (show (repl-connection-info page))
      (show (repl-eval page "document.title"))
      (check (equal (values-of (show (repl-eval page "document.title = 'driven from Lisp'; document.title")))
                    '("'driven from Lisp'"))
             "document.title is set")
      (show (repl-eval page "location.href")))
    (scene "Change the DOM"
      (show (repl-eval page "document.body.innerHTML = '<h1>Shopping</h1><ul><li>tea</li><li>cup</li></ul>'; document.querySelectorAll('li').length"))
      (show (repl-eval page "document.querySelector('h1').textContent += ' list'; document.body.innerHTML"))
      (show (repl-eval page "console.log('items:', [...document.querySelectorAll('li')].map(li => li.textContent)); document.body.children.length"))
      (show (repl-completions page "document.querySel"))
      (show (repl-describe page "document") :max 4))
    (scene "An exception in page code stops with frames"
      (listing "*page-js*:" *page-js*)
      (show (repl-compile-string page *page-js* :filename "page.js"))
      (check (stopped-p (show (repl-eval page "addItem('milk')"))) "the TypeError is a stop")
      (show (repl-backtrace page :end 2))
      (show (repl-frame-locals page 0))
      (show (repl-frame-source page 0))
      (show (repl-eval-in-frame page 0 "document.querySelector('ul').children.length"))
      (show (repl-invoke-restart page 0))
      (note "The list is a <ul>. Define the function again and call it.")
      (show (repl-compile-string page (lines "function addItem(text) {"
                                             "  const item = document.createElement('li');"
                                             "  item.textContent = text;"
                                             "  return document.querySelector('ul').appendChild(item).parentNode.children.length;"
                                             "}")
                                 :filename "page.js"))
      (check (equal (values-of (show (repl-eval page "addItem('milk')"))) '("3"))
             "the page has three items")
      (show (repl-eval page "document.querySelector('ul').outerHTML")))))
