;;;; Drag and drop without a pointer (ui-flutter 0.10.0): the tea shelf of shelf.lisp put in
;;;; order with the keyboard alone. The program is the same and knows nothing of it. The keys
;;;; and the words are those of cl-stack's docs/capabilities/ui.md, "Drag and drop without a
;;;; pointer".

(in-package #:harness-demos-ui-flutter)

(defparameter +by-keys+
  '(("Green goes below White."
     ("Tab" "Ctrl+X") "Holding Green. Before Black, in Teas."
     ("ArrowDown") "On Black, in Teas."
     ("End") "After White, in Teas."
     ("Enter") "Green was put down after White, in Teas.")
    ("Black goes into the basket. Tab is the way from one target to the next."
     ("Shift+Tab" "Shift+Tab" "Ctrl+X") "Holding Black. Before White, in Teas."
     ("Tab") "On Basket: empty."
     ("Enter") "Black was put down on Basket: empty.")
    ("The basket goes onto the teas. The rule that refused the mouse refuses the keys."
     ("Ctrl+X") "Holding Basket: Black. On Teas."
     ("Enter") "Basket: Black was not put down: ")
    ("Picked up and let go: nothing is sent."
     ("Ctrl+X") "Holding Basket: Black. On Teas."
     ("Escape") "Let go of Basket: Black.")
    ("White goes into the basket. It has no action of its own, so Enter picks it up too."
     ("Shift+Tab" "Shift+Tab" "Enter") "Holding White. Before Green, in Teas."
     ("Tab" "Enter") "White was put down on Basket: Black."))
  "What is done, as (what . (keys words ...)): after KEYS the page says WORDS.")

(defparameter +keyboard+
  '(("Tab" "Tab" 9) ("Enter" "Enter" 13) ("Escape" "Escape" 27) ("End" "End" 35)
    ("ArrowDown" "ArrowDown" 40) ("X" "KeyX" 88)
    ("Shift" "ShiftLeft" 16 8) ("Ctrl" "ControlLeft" 17 2))
  "(name code number [bit]): the DOM's code of a key, its virtual-key code, and what it is among
the modifiers.")

(defun press (page name)
  "Press and release the key NAME, as in Ctrl+X, on the keyboard of PAGE."
  (let* ((plus (position #\+ name))
         (with (and plus (assoc (subseq name 0 plus) +keyboard+ :test #'string=)))
         (key (assoc (if plus (subseq name (1+ plus)) name) +keyboard+ :test #'string=)))
    (flet ((event (type key modifiers &rest more)
             (destructuring-bind (name code number &rest bit) key
               (declare (ignore bit))
               (browser:cdp-call page "Input.dispatchKeyEvent"
                                 (list* :type type :code code :windows-virtual-key-code number
                                        :key (cond ((string= name "X") "x")
                                                   ((string= name "Ctrl") "Control")
                                                   (t name))
                                        :modifiers modifiers more)))))
      (let ((modifiers (if with (fourth with) 0)))
        (when with (event "rawKeyDown" with modifiers))
        (if (string= (first key) "Enter")
            (event "keyDown" key modifiers :text (string #\Return))
            (event "rawKeyDown" key modifiers))
        (event "keyUp" key modifiers)
        (when with (event "keyUp" with 0))))))

(defun spoken (page)
  "The words of the bar below the page, a live region and the last thing of the page, or NIL when
it has none. They are the label of the element while a node is held, else its text."
  (browser:eval-js page "(() => {
  const e = [...document.querySelectorAll('flt-semantics-host flt-semantics')].pop();
  return e ? e.getAttribute('aria-label') || e.textContent : null; })()"))

(defun by-keys (run page &key (each-task (constantly nil)) (each-key (constantly nil))
                           (each-words (constantly nil)))
  "Do +BY-KEYS+ on PAGE. EACH-TASK is called with what is done next, EACH-KEY with the name of
a key after it, EACH-WORDS with the words the page says then."
  (loop for (what . steps) in +by-keys+
        do (funcall each-task what)
           (loop for (keys words) on steps by #'cddr
                 do (dolist (key keys)
                      (press page key)
                      ;; The next key is for the page as this one left it.
                      (linger run 1/5)
                      (funcall each-key key))
                    (let ((said nil))
                      (handler-bind ((error (lambda (c)
                                              (declare (ignore c))
                                              (out "  the page says: ~S~%  the focus: ~S" said
                                                   (browser:eval-js page "(() => { const e = document.activeElement; return document.hasFocus() + ' ' + e.tagName + ' ' + (e.getAttribute('aria-label') || e.textContent).slice(0, 40); })()")))))
                        (run-until words run '()
                                   (lambda ()
                                     (setf said (spoken page))
                                     (and said (eql 0 (search words said))))))
                      (funcall each-words said)))))

(defun keys-page (page run origin)
  (declare (ignore origin))
  (run-until "the teas" run '() (lambda () (node-point page "Green" 0.5)))
  (out "The tea shelf again, and no mouse. After the keys, what the page says; it is a live~%region, so a screen reader reads it.")
  (by-keys run page
           :each-task (lambda (what) (out "~%~A" what))
           :each-key (lambda (key) (out "  [~A]" key))
           :each-words (lambda (words) (out "    ~A" words)))
  (out "~%The same model as after the drags with the mouse:")
  (check (show "(ui-model run)" (ui:ui-model run))
         '(:teas ("Green") :basket ("Black" "White")) "the model"))

(defun demo-keys ()
  (let ((build (ufl:find-web-build))
        (program (browser:find-browser-executable)))
    (cond ((null build) (out "The page: not run, no web build."))
          ((null program) (out "The page in a browser: not run, no Chrome, Chromium or Edge found."))
          (t (call-with-shelf-page build program #'keys-page)))))

;;; The film --------------------------------------------------------------------

(defun caption (page text)
  "Show TEXT, the key that was pressed, in a corner of PAGE: for the film, not of the shell."
  (browser:eval-js page (format nil "(() => {
  let e = document.getElementById('film-key');
  if (!e) {
    e = document.createElement('div');
    e.id = 'film-key';
    Object.assign(e.style, {position: 'fixed', top: '16px', right: '16px', zIndex: 9,
      padding: '8px 14px', borderRadius: '8px', background: '#222', color: '#fff',
      font: '20px sans-serif', pointerEvents: 'none'});
    document.body.appendChild(e);
  }
  e.textContent = ~S; })()" text)))

(defun film-keys (frames &key (web-build ufl:*web-build*))
  "As FILM-SHELF: the page of the shelf while +BY-KEYS+ is done, with each key in a corner."
  (call-with-shelf-film
   frames web-build
   (lambda (page run film)
     (by-keys run page
              :each-key (lambda (key) (caption page key) (funcall film 0.7))
              :each-words (lambda (words) (declare (ignore words)) (funcall film 1.4))))))
