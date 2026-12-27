;;;; ui-layout 0.4.0: layout constraints for ui-protocol, solved through
;;;; optimize-protocol.
;;;;
;;;; Every value printed comes from the run. CHECK compares it with what was
;;;; worked out by hand from the constraints and prints only a mismatch; the
;;;; summary line counts them. Numbers of the exact backends are rationals. Of
;;;; OSQP's doubles only what does not depend on the last digits is printed.

(in-package #:harness-demos-ui-layout)

;;; Output and checks ------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (terpri))

(defparameter *names*
  (let ((table (copy-pprint-dispatch nil)))
    (set-pprint-dispatch '(and symbol (not keyword))
                         (lambda (stream symbol)
                           (write-string (string-downcase (symbol-name symbol)) stream))
                         0 table)
    table)
  "Prints a symbol as its name in lower case, without package or bars: the
variables of a problem are symbols such as nav.left in a package of their own.")

(defun text (object)
  "OBJECT as data on one line, symbols by name."
  (let ((*print-pretty* t)
        (*print-case* :downcase)
        (*print-right-margin* 100000)
        (*print-miser-width* nil)
        (*print-pprint-dispatch* *names*))
    (prin1-to-string object)))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~A:~%    got      ~A~%    expected ~A"
         label (text actual) (text expected)))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends the section and is counted."
  `(progn
     (out "~%== ~A ==" ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "  SECTION STOPPED: ~A: ~A" (type-of c) c)))))

(defun show (form-text value)
  "Print a call and its value. Returns VALUE."
  (out "~A~%  => ~A" form-text (text value))
  value)

(defun show-lines (items)
  "Print each of ITEMS on a line of its own."
  (dolist (item items)
    (out "    ~A" (text item))))

(defun show-text (text)
  "Print TEXT (several lines), indented."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil)
          while line do (out "    ~A" line))))

(defun show-rectangles (rectangles)
  "Print ((KEY LEFT TOP WIDTH HEIGHT) ...), a line each. Returns RECTANGLES."
  (loop with column = (reduce #'max rectangles :key (lambda (row) (length (text (first row))))
                                               :initial-value 0)
        for (key left top width height) in rectangles
        do (out "    ~VA  left ~6A top ~5A width ~6A height ~A"
                column (text key) left top width height))
  rectangles)

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

;;; The agent's log: every UI-ACT is a log-protocol record. Printed as data here,
;;; without the time, so that the output is the same on every run.

(defclass demo-log (log:log-backend) ())

(defmethod log:backend-log ((backend demo-log) level logger-name message
                            &key fields layout format)
  (declare (ignore logger-name layout format))
  (out "  log ~A ~A ~A" (text level) (text message) (text fields)))

(defmacro with-demo-log (() &body body)
  `(let ((log:*log-backend* (make-instance 'demo-log))
         (log:*log-async* nil)
         (log:*log-level* :info)
         (log:*log-filters* nil))
     ,@body))

;;; The workbench ----------------------------------------------------------

(defparameter *panels* '("nav" "editor" "side"))

(defun full-height (keys)
  "Constraints: every key spans the container from top to bottom."
  (append (align 'top (cons :self keys))
          (align 'bottom (cons :self keys))))

(defun workbench-constraints ()
  "Positions 0 to 3 are the row, 4 to 9 the heights; the rest have names."
  (append (row *panels* :gap 8 :within :self)
          (full-height *panels*)
          '((:constraint editor-min (>= (width "editor") 400))
            (:constraint nav-min (>= (width "nav") 160))
            (:constraint equal-sides (= (width "nav") (width "side")) :strength :medium)
            (:constraint nav-wide (= (width "nav") 240) :strength :weak))))

(defun workbench (width)
  (make-layout :children *panels* :constraints (workbench-constraints)
               :width width :height 600))

;;; 1. A layout is data, and so is its problem -----------------------------

(defun demo-data ()
  (let* ((layout (workbench 1000))
         (problem (layout-problem layout)))
    (out "Three panels in a window of 1000 x 600. (row '(\"nav\" \"editor\" \"side\") :gap 8~%:within :self) and align write the first ten constraints; four have names.")
    (out "(layout-constraints layout)")
    (show-lines (layout-constraints layout))
    (check (length (layout-constraints layout)) 14 "constraints")
    (out "No strength means required. :medium gives way before required, :weak before~%:medium.")
    (out "(layout-problem layout): the plist optimize-protocol:make-problem takes. Each~%term is a variable now, right and bottom are sums, a bare relation's id is its~%position, and the window's size is four more rows.")
    (out "  :variables")
    (loop for (left top width height) on (getf problem :variables) by #'cddddr
          do (out "    ~A ~A ~A ~A" (text left) (text top) (text width) (text height)))
    (out "  :constraints")
    (show-lines (getf problem :constraints))
    (check (length (getf problem :variables)) 16 "variables")
    (check (length (getf problem :constraints)) 18 "rows")
    (check (equal problem (layout-problem (workbench 1000))) t "the problem is a function of the layout")
    (let ((solution (opt:solve (apply #'opt:make-problem problem) :backend *layout-backend*)))
      (show "(solution-value (solve (apply #'make-problem problem) ...) (layout-variable 'width \"editor\"))"
            (check (opt:solution-value solution (layout-variable 'width "editor")) 504
                   "optimize-protocol takes the problem as it is")))))

;;; 2. Solved exactly ------------------------------------------------------

(defun wishes-text (nav side)
  "Which of the two wishes of the workbench hold, given the two widths."
  (format nil "nav-wide ~:[gives way~;holds~], equal-sides ~:[gives way~;holds~]"
          (= nav 240) (= nav side)))

(defun demo-exact ()
  (let ((result (solve-layout (workbench 1000))))
    (out "The default backend is ~A: exact rationals."
         (text (type-of *layout-backend*)))
    (out "(solve-layout layout) at 1000 x 600:")
    (show-rectangles (layout-result-rectangles result))
    (show "(list (layout-result-status result)
      (solution-exact-p (layout-result-solution result))
      (layout-result-accepted-p result))"
          (check (list (layout-result-status result)
                       (opt:solution-exact-p (layout-result-solution result))
                       (layout-result-accepted-p result))
                 '(:optimal t t) "exact and accepted")))
  (out "The window narrows. First the weak wish gives way (nav is no longer 240), then~%the medium one (the sides are no longer equal, for nav stops at 160). The~%required minimum of the editor holds all the way.")
  (loop for (width . expected)
          in '((1000 ("nav" 0 0 240 600) ("editor" 248 0 504 600) ("side" 760 0 240 600))
               (896 ("nav" 0 0 240 600) ("editor" 248 0 400 600) ("side" 656 0 240 600))
               (801 ("nav" 0 0 385/2 600) ("editor" 401/2 0 400 600) ("side" 1217/2 0 385/2 600))
               (736 ("nav" 0 0 160 600) ("editor" 168 0 400 600) ("side" 576 0 160 600))
               (700 ("nav" 0 0 160 600) ("editor" 168 0 400 600) ("side" 576 0 124 600))
               (576 ("nav" 0 0 160 600) ("editor" 168 0 400 600) ("side" 576 0 0 600)))
        for result = (solve-layout (workbench width))
        do (out "  ~D wide: ~A" width
                (wishes-text (third (layout-result-rectangle result "nav"))
                             (third (layout-result-rectangle result "side"))))
           (show-rectangles (check (layout-result-rectangles result) expected
                                   (format nil "the workbench at ~D" width))))
  (out "At 801 the widths are fractions: exact, and pixel-rectangles puts the edges on~%the grid, so that neighbours keep their gap:")
  (show-rectangles
   (check (pixel-rectangles (layout-result-rectangles (solve-layout (workbench 801))))
          '(("nav" 0 0 192 600) ("editor" 200 0 400 600) ("side" 608 0 193 600))
          "801 on the pixel grid")))

;;; 3. Content sizes -------------------------------------------------------

(defun dialog (width cancel)
  "A label and a field on one line, two buttons at the bottom right. CANCEL is
the content of the cancel button."
  (make-layout
   :children '("label" "field" "ok" "cancel")
   :width width :height 160
   :content `(("label" :natural-width 40 :min-width 40 :natural-height 16)
              ("field" :min-width 120 :natural-height 24)
              ("ok" :natural-width 60 :natural-height 28)
              ("cancel" ,@cancel))
   :constraints '((= (left "label") 12)
                  (= (top "label") 12)
                  (= (left "field") (+ (right "label") 8))
                  (= (right "field") (- (width :self) 12))
                  (= (center-y "field") (center-y "label"))
                  (= (right "ok") (- (width :self) 12))
                  (= (bottom "ok") (- (height :self) 12))
                  (= (right "cancel") (- (left "ok") 8))
                  (= (top "cancel") (top "ok"))
                  (:constraint same-buttons (= (width "cancel") (width "ok"))
                   :strength :medium))))

(defun content-rows (layout key)
  "The rows of LAYOUT's problem that come from the content sizes of KEY."
  (let ((ids (loop for kind in '(:min-width :max-width :resist-width :hug-width
                                 :min-height :max-height :resist-height :hug-height)
                   collect (layout-content-id kind key))))
    (remove-if-not (lambda (row) (member (second row) ids))
                   (getf (layout-problem layout) :constraints))))

(defun demo-content ()
  (let ((dialog (dialog 320 '(:natural-width 80 :natural-height 28))))
    (out "A dialog. The constraints place its four nodes; how big they are is content.")
    (out "(layout-constraints dialog)")
    (show-lines (layout-constraints dialog))
    (out "(layout-content dialog)")
    (show-lines (layout-content dialog))
    (out "A natural size is two rows of the problem: it resists being squeezed, :strong,~%and hugs, :weak. For the cancel button:")
    (show-lines (check (content-rows dialog "cancel")
                       `((:constraint ,(layout-content-id :resist-width "cancel")
                          (>= ,(layout-variable 'width "cancel") 80) :strength :strong)
                         (:constraint ,(layout-content-id :hug-width "cancel")
                          (<= ,(layout-variable 'width "cancel") 80) :strength :weak)
                         (:constraint ,(layout-content-id :resist-height "cancel")
                          (>= ,(layout-variable 'height "cancel") 28) :strength :strong)
                         (:constraint ,(layout-content-id :hug-height "cancel")
                          (<= ,(layout-variable 'height "cancel") 28) :strength :weak))
                       "the content rows of cancel"))
    (out "At 320 x 160 the field takes what the label leaves. same-buttons, :medium,~%stretches ok from its natural 60 to 80; it cannot squeeze cancel below 80:")
    (show-rectangles
     (check (layout-result-rectangles (solve-layout dialog))
            '(("label" 12 12 40 16) ("field" 60 8 248 24)
              ("ok" 228 120 80 28) ("cancel" 140 120 80 28))
            "the dialog at 320"))
    (out "With :max-width 70 on cancel, required, its natural 80 gives way and ok follows.~%At 192 wide the field is at its minimum of 120:")
    (show-rectangles
     (check (layout-result-rectangles
             (solve-layout (dialog 192 '(:natural-width 80 :max-width 70 :natural-height 28))))
            '(("label" 12 12 40 16) ("field" 60 8 120 24)
              ("ok" 110 120 70 28) ("cancel" 32 120 70 28))
            "the dialog at 192"))))

;;; 4. The failure path ----------------------------------------------------

(defun offered-restarts (condition)
  "The restarts of SOLVE-LAYOUT that are there for CONDITION."
  (remove-duplicates
   (loop for restart in (compute-restarts condition)
         when (member (restart-name restart) '(remove-constraints use-value continue))
           collect (restart-name restart))
   :from-end t))

(defun demo-infeasible ()
  (out "At 560 wide the minimums and the gaps need 576.")
  (let ((layout (workbench 560)))
    (out "(solve-layout layout) signals:")
    (handler-bind
        ((layout-infeasible
           (lambda (c)
             (out "  ~A, whose report is" (text (type-of c)))
             (show-text (princ-to-string c))
             (check (princ-to-string c) (layout-report-text (layout-infeasible-report c))
                    "the condition prints the report's text")
             (let ((restarts (offered-restarts c)))
               (check (length restarts) 3 "three restarts")
               (out "  restarts: ~{~A~^, ~}"
                    (sort (mapcar #'text restarts) #'string<)))
             (out "The same as data: (layout-report-core report), the first and the last three")
             (let ((core (layout-report-core (layout-infeasible-report c))))
               (show-lines (cons (first core) (last core 3))))
             (continue c))))
      (let ((result (solve-layout layout)))
        (out "continue returns a result all the same: no rectangles, but the report.")
        (show "(layout-result-status result), (layout-result-rectangles result)"
              (check (list (layout-result-status result) (layout-result-rectangles result))
                     '(:infeasible nil) "continue"))
        (show "(layout-report-ids (layout-result-report result))"
              (check (layout-report-ids (layout-result-report result))
                     `(:container-width 0 1 2 3 editor-min nav-min
                       (:lower ,(layout-variable 'width "side")))
                     "the core"))))
    (out "remove-constraints solves without the ones named. equal-sides is not in the~%core, so removing it does not help and the condition is signalled again; then~%nav-min goes:")
    (let* ((attempts '((equal-sides) (nav-min)))
           (result (handler-bind
                       ((layout-infeasible
                          (lambda (c)
                            (let ((names (pop attempts)))
                              (out "  ~D constraints cannot hold; (remove-constraints '~A)"
                                   (length (layout-report-ids (layout-infeasible-report c)))
                                   (text names))
                              (remove-constraints names c)))))
                     (solve-layout layout))))
      (check attempts '() "signalled twice")
      (show-rectangles
       (check (layout-result-rectangles result)
              '(("nav" 0 0 144 600) ("editor" 152 0 400 600) ("side" 560 0 0 600))
              "without equal-sides and nav-min")))
    (out "With equal-sides gone too, nav is as near to 240 as it gets. Removing nav-min~%alone keeps the sides equal:")
    (show-rectangles
     (check (layout-result-rectangles
             (handler-bind ((layout-infeasible
                              (lambda (c) (remove-constraints '(nav-min) c))))
               (solve-layout layout)))
            '(("nav" 0 0 72 600) ("editor" 80 0 400 600) ("side" 488 0 72 600))
            "without nav-min"))
    (out "use-value solves another layout, here (layout-with layout :width 736):")
    (show-rectangles
     (check (layout-result-rectangles
             (handler-bind ((layout-infeasible
                              (lambda (c) (use-value (layout-with layout :width 736) c))))
               (solve-layout layout)))
            '(("nav" 0 0 160 600) ("editor" 168 0 400 600) ("side" 576 0 160 600))
            "use-value")))
  (out "check-layout is the lint: NIL or the report, and no condition.")
  (dolist (width '(1000 576 575))
    (let ((report (check-layout (workbench width))))
      (out "  ~D wide: ~:[can hold~;~:*~A~]" width
           (and report (text (layout-report-ids report))))
      (check (null report) (>= width 576) "check-layout")))
  (out "A constraint about a child the layout does not have is refused when the layout~%is made:")
  (handler-case (make-layout :children '("nav") :width 100 :height 100
                             :constraints '((= (left "nva") 0)))
    (layout-syntax-error (c)
      (check (list (layout-syntax-error-reason c) (layout-syntax-error-form c))
             '(:subject (left "nva")) "an unknown subject")
      (out "  ~A: reason ~A, form ~A" (text (type-of c))
           (text (layout-syntax-error-reason c)) (text (layout-syntax-error-form c))))))

;;; 5. A session -----------------------------------------------------------

(defun show-update (session form-text expected)
  "UPDATE-LAYOUT on SESSION, its delta printed a rectangle a line and checked."
  (multiple-value-bind (delta status) (update-layout session)
    (out "~A~%(update-layout session)  => ~A, ~:[~D moved~;nothing moved~]"
         form-text (text status) (null delta) (length delta))
    (loop for (key old new) in delta
          do (out "    ~8A ~20A -> ~A" (text key) (text old) (text new)))
    (check delta expected form-text)))

(defun demo-session ()
  (let ((session (make-layout-session (workbench 1000))))
    (out "A session keeps the layout solved while it changes. Changes do not solve,~%update-layout does, and answers (key old new) for the rectangles that moved.")
    (show-update session "(make-layout-session layout)   ; 1000 wide"
                 '(("nav" nil (0 0 240 600))
                   ("editor" nil (248 0 504 600))
                   ("side" nil (760 0 240 600))))
    (layout-resize session 1100 600)
    (show-update session "(layout-resize session 1100 600)   ; nav stays where it is"
                 '(("editor" (248 0 504 600) (248 0 604 600))
                   ("side" (760 0 240 600) (860 0 240 600))))
    (layout-resize session 700 600)
    (show-update session "(layout-resize session 700 600)"
                 '(("nav" (0 0 240 600) (0 0 160 600))
                   ("editor" (248 0 604 600) (168 0 400 600))
                   ("side" (860 0 240 600) (576 0 124 600))))
    (out "The divider is dragged: a wish for a variable, :strong.")
    (layout-suggest session 'width "nav" 200)
    (show-update session "(layout-suggest session 'width \"nav\" 200)"
                 '(("nav" (0 0 160 600) (0 0 200 600))
                   ("editor" (168 0 400 600) (208 0 400 600))
                   ("side" (576 0 124 600) (616 0 84 600))))
    (layout-suggest session 'width "nav" 100)
    (show-update session "(layout-suggest session 'width \"nav\" 100)   ; nav-min stops it at 160"
                 '(("nav" (0 0 200 600) (0 0 160 600))
                   ("editor" (208 0 400 600) (168 0 400 600))
                   ("side" (616 0 84 600) (576 0 124 600))))
    (show "(layout-session-suggestions session)"
          (check (layout-session-suggestions session) '((width "nav" 100 :strong))
                 "one wish"))
    (check (layout-end-suggestion session 'width "nav") t "the drag ends")
    (out "The drag ends: (layout-end-suggestion session 'width \"nav\").")
    (out "The window becomes too narrow: (layout-resize session 500 600).")
    (layout-resize session 500 600)
    (let ((status (handler-bind ((layout-infeasible #'continue))
                    (nth-value 1 (update-layout session)))))
      (out "update-layout signals layout-infeasible. After continue the status is~%~A, and the rectangles are those of the last layout that worked:"
           (text status))
      (check status :infeasible "the status of the update")
      (show-rectangles
       (check (layout-session-rectangles session)
              '(("nav" 0 0 160 600) ("editor" 168 0 400 600) ("side" 576 0 124 600))
              "the rectangles kept"))
      (show "(layout-report-ids (layout-session-report session))"
            (layout-report-ids (layout-session-report session))))
    (layout-resize session 800 600)
    (show-update session "(layout-resize session 800 600)   ; the session works again"
                 '(("nav" (0 0 160 600) (0 0 192 600))
                   ("editor" (168 0 400 600) (200 0 400 600))
                   ("side" (576 0 124 600) (608 0 192 600))))
    (check (layout-session-report session) nil "no report once it holds")
    (out "Constraints come and go by name.")
    (show "(layout-add-constraint session '(:constraint side-narrow (<= (width \"side\") 120)))"
          (check (layout-add-constraint
                  session '(:constraint side-narrow (<= (width "side") 120)))
                 'side-narrow "the name added"))
    (show-update session "; side stops at 120, nav comes as near to it as nav-min lets it"
                 '(("nav" (0 0 192 600) (0 0 160 600))
                   ("editor" (200 0 400 600) (168 0 504 600))
                   ("side" (608 0 192 600) (680 0 120 600))))
    (handler-case (layout-add-constraint
                   session '(:constraint side-narrow (<= (width "side") 90)))
      (layout-syntax-error (c)
        (out "  the same name again: ~A, reason ~A" (text (type-of c))
             (text (check (layout-syntax-error-reason c) :name "a name in use")))))
    (layout-remove-constraint session 'side-narrow)
    (show-update session "(layout-remove-constraint session 'side-narrow)"
                 '(("nav" (0 0 160 600) (0 0 192 600))
                   ("editor" (168 0 504 600) (200 0 400 600))
                   ("side" (680 0 120 600) (608 0 192 600))))))

;;; 6. Squared wishes ------------------------------------------------------

(defun shares ()
  "Three columns that fill 480 and wish to be 100, 200 and 300 wide; the wishes
are violated by the square of what they miss."
  (let ((keys '("a" "b" "c")))
    (make-layout
     :children keys :width 480 :height 100 :violation :squared
     :constraints (append (row keys :within :self)
                          (full-height keys)
                          '((:constraint wish-a (= (width "a") 100) :strength :weak)
                            (:constraint wish-b (= (width "b") 200) :strength :weak)
                            (:constraint wish-c (= (width "c") 300) :strength :weak))))))

(defparameter *shares-exact*
  '(("a" 0 0 60 100) ("b" 60 0 160 100) ("c" 220 0 260 100))
  "The wishes add up to 600 in 480: least squares takes 40 from each.")

(defun show-judgement (judgement)
  "The text of EXPLAIN-JUDGEMENT, indented."
  (show-text (with-output-to-string (text)
               (acceptance:explain-judgement judgement text))))

(defun demo-squared ()
  (let ((layout (shares))
        (qp (make-instance 'optimize-backend-qp:qp-backend))
        (osqp (make-instance 'optimize-backend-osqp:osqp-backend)))
    (out "Three columns in 480 wish for 100, 200 and 300, 120 too many. :violation~%:squared shares the loss evenly. The last three constraints:")
    (show-lines (last (layout-constraints layout) 3))
    (out "Cassowary is linear and refuses with optimize-protocol's condition:")
    (handler-case (solve-layout layout)
      (opt:optimize-unsupported (c)
        (out "  ~A" (text (check (type-of c) 'opt:optimize-unsupported "the refusal")))))
    (out "(solve-layout layout :backend qp), exact:")
    (show-rectangles (check (layout-result-rectangles (solve-layout layout :backend qp))
                            *shares-exact* "the exact shares"))
    (out "(solve-layout layout :backend osqp), in doubles, on the native OSQP. Good enough~%for a layout means: no edge can be half a grid step off, (layout-criteria layout).")
    (let ((result (solve-layout layout :backend osqp)))
      (show "(list (solution-exact-p (layout-result-solution result))
      (layout-result-accepted-p result))"
            (check (list (opt:solution-exact-p (layout-result-solution result))
                         (layout-result-accepted-p result))
                   '(nil t) "inexact and accepted"))
      (show "(find :accuracy-limit (judgement-facts (layout-result-judgement result)) :key #'first)"
            (check (find :accuracy-limit
                         (acceptance:judgement-facts (layout-result-judgement result))
                         :key #'first)
                   '(:accuracy-limit 1/960) "half a pixel over 480"))
      (out "(explain-judgement (layout-result-judgement result))")
      (show-judgement (layout-result-judgement result))
      (out "(pixel-rectangles (layout-result-rectangles result)), equal to the exact ones:")
      (show-rectangles
       (check (pixel-rectangles (layout-result-rectangles result)) *shares-exact*
              "OSQP on the pixel grid")))
    (out "The same answer for a grid of 1/100000 of a pixel: the accuracy OSQP states is~%too coarse for it. (layout-criteria layout :grid 1/100000) refuses, and the~%handler takes the restart use-backend with the exact backend.")
    (let ((result (handler-bind
                      ((acceptance:optimize-not-accepted
                         (lambda (c)
                           (let ((judgement (acceptance:optimize-not-accepted-judgement c)))
                             (out "  ~A" (text (type-of c)))
                             (show-judgement judgement)
                             (check (acceptance:judgement-accepted-p judgement) nil
                                    "refused")
                             (opt:use-backend qp c)))))
                    (solve-layout layout :backend osqp
                                         :criteria (layout-criteria layout :grid 1/100000)))))
      (show "(list (solution-exact-p (layout-result-solution result))
      (layout-result-accepted-p result))"
            (check (list (opt:solution-exact-p (layout-result-solution result))
                         (layout-result-accepted-p result))
                   '(t t) "the exact backend's answer"))
      (show-rectangles (check (layout-result-rectangles result) *shares-exact*
                              "after use-backend")))))

;;; 7. In a ui-protocol run ------------------------------------------------

(defun report-size (run key-path &rest plist)
  "The display reports the sizes of PLIST (what value ...) of a node."
  (loop for (what value) on plist by #'cddr
        for name = (layout-fact-name key-path what)
        do (ui:ui-set-view-fact run :display name value)
           (out "  fact ~S = ~D" name value)))

(defun show-run (run expected label)
  (out "(headless-rectangles run)")
  (show-rectangles (check (layout-headless:headless-rectangles run) expected label)))

(defun show-tree (run)
  (out "(ui-tree-text (ui-tree :run run))")
  (show-text (ui:ui-tree-text (ui:ui-tree :run run))))

(defun demo-run ()
  (let ((run (headless:make-headless-ui (gallery:layout-gallery-program :workbench)
                                        :agent-access :act :name "ui-layout-demo"))
        (work '("main" "work")))
    (unwind-protect
         (progn
           (out "The gallery's :workbench. Its view has a constrained node, \"work\"; to an agent~%it is a group whose children have key paths:")
           (show-tree run)
           (out "The display reports the size of the container as view facts:")
           (report-size run work :width 1000 :height 600)
           (show-run run '((("main" "work" "nav") 0 0 240 600)
                           (("main" "work" "editor") 248 0 504 600)
                           (("main" "work" "side") 760 0 240 600))
                     "the run at 1000")
           (out "The window narrows. A fact, no message to the program:")
           (report-size run work :width 700)
           (show-run run '((("main" "work" "nav") 0 0 142 600)
                           (("main" "work" "editor") 150 0 400 600)
                           (("main" "work" "side") 558 0 142 600))
                     "the run at 700")
           (out "An agent moves the slider and hides the side panel. The program's view gives~%other constraints, and the layout follows:")
           (out "(ui-act '(\"main\" \"tools\" \"nav-size\") :change :value 300 :run run)")
           (ui:ui-act '("main" "tools" "nav-size") :change :value 300 :run run)
           (out "(ui-act '(\"main\" \"tools\" \"toggle-side\") :click :run run)")
           (ui:ui-act '("main" "tools" "toggle-side") :click :run run)
           (show-tree run)
           (show-run run '((("main" "work" "nav") 0 0 292 600)
                           (("main" "work" "editor") 300 0 400 600))
                     "the run without the side panel")
           (out "A content size is a fact on the child's path:")
           (report-size run '("main" "work" "nav") :max-width 200)
           (show-run run '((("main" "work" "nav") 0 0 200 600)
                           (("main" "work" "editor") 208 0 492 600))
                     "nav at most 200")
           (out "Too narrow, and the run says why:")
           (report-size run work :width 300)
           (handler-case (layout-headless:headless-rectangles run)
             (layout-infeasible (c)
               (show-text (princ-to-string c))
               (check (first (layout-report-ids (layout-infeasible-report c)))
                      :container-width "the run's core"))
             (:no-error (rectangles)
               (check rectangles :infeasible "an infeasible run"))))
      (ui:ui-stop run))))

;;; Entry point ------------------------------------------------------------

;;; 8. The gallery by its shared names ----------------------------------------

(defun play-step (run step)
  "One step of GALLERY-AGENT-SCRIPT: what an agent does, or what a display reports."
  (ecase (first step)
    (:act (destructuring-bind (key-path action &optional (value nil value-p)) (rest step)
            (if value-p
                (ui:ui-act key-path action :value value :run run)
                (ui:ui-act key-path action :run run))))
    (:view-fact (ui:ui-set-view-fact run :display (second step) (third step)))))

(defun snapshot-at (snapshots key-path)
  "The snapshot (CLASS KEY PROPS CHILDREN) at KEY-PATH below SNAPSHOTS."
  (let ((snapshot (find (first key-path) snapshots :key #'second :test #'equal)))
    (if (rest key-path)
        (snapshot-at (fourth snapshot) (rest key-path))
        snapshot)))

(defun check-actual (run check)
  "What RUN has where CHECK of the gallery states its last element."
  (destructuring-bind (kind . arguments) check
    (flet ((snapshot ()
             (snapshot-at (headless:ui-snapshot run) (first arguments))))
      (ecase kind
        (:prop (cdr (assoc (second arguments) (third (snapshot)))))
        (:children (mapcar #'second (fourth (snapshot))))
        (:quit-p (and (headless:ui-quit-p run) t))
        (:rectangles (layout-headless:headless-rectangles run))
        (:infeasible (let ((report (check-layout (layout-headless:headless-layout
                                                  run (first arguments)))))
                       (and report (layout-report-ids report))))))))

(defun demo-gallery ()
  (out "A host that plays ui-protocol/gallery by GALLERY-NAMES, GALLERY-PROGRAM,~%GALLERY-SCRIPT, GALLERY-CHECKS and GALLERY-AGENT-SCRIPT plays these too:")
  (check (show "(gallery-names)" (gallery:gallery-names)) '(:workbench :dialog) "names")
  (dolist (name (gallery:gallery-names))
    (let ((run (headless:make-headless-ui (gallery:gallery-program name)
                                          :agent-access :act :name "ui-layout-gallery"))
          (script (gallery:gallery-agent-script name)))
      (unwind-protect
           (progn
             (out "~(~S~): ~D facts of the display, and an agent that does~{~%    ~A~}"
                  name (count :view-fact script :key #'first)
                  (loop for step in script
                        when (eq :act (first step)) collect (text (rest step))))
             (dolist (step script)
               (play-step run step)
               (headless:ui-step run))
             (dolist (check (gallery:gallery-checks name))
               (let ((stated (first (last check)))
                     (actual (check-actual run check)))
                 (check actual stated (text check))
                 (out "    ~:[DIFFERS~;holds~]: ~A" (equal actual stated) (text check)))))
        (ui:ui-stop run)))))

;;; 9. The window's edge under the pointer ------------------------------------

(defclass counting-backend (optimize-backend-cassowary:cassowary-backend)
  ((solves :initform 0 :accessor solves))
  (:documentation "The default backend, counting what it is asked."))

(defmethod opt:backend-solve-range :before ((backend counting-backend) problem id
                                            &key budget)
  (declare (ignore problem id budget))
  (incf (solves backend)))

(defun measure (words width)
  "A character is 10 wide, a line 20 high."
  (let* ((count (length words))
         (columns (if width (max 1 (floor width 10)) (max 1 count))))
    (values (* 10 (min count columns)) (* 20 (max 1 (ceiling count columns))))))

(defun log-box (count)
  "COUNT lines below each other: an icon, a text that takes what is left, a time."
  (box "log"
       :constraints (stack-constraints (loop for line below count collect line)
                                       :gap 4 :padding 8)
       :children (loop for line below count
                       collect (box line
                                    :constraints (stack-constraints '(0 1 2) :gap 8 :fill 1
                                                                             :direction :horizontal)
                                    :children
                                    (list (box 0 :content '(:natural-width 16 :natural-height 16))
                                          (box 1 :measured (format nil "line ~D of the log" line))
                                          (box 2 :content '(:natural-width 60
                                                            :natural-height 16)))))))

(defun demo-width ()
  (let* ((log (log-box 24))
         (backend (make-instance 'counting-backend))
         (tree (make-layout-tree log :width 800 :height 1200 :measure #'measure
                                     :backend backend)))
    (out "A log of 24 lines: an icon, a text that takes what is left, a time. The backend~%counts what it is asked. The window's edge is dragged:")
    (out "  width   rectangles that moved   solves   as in a tree made afresh")
    (flet ((at (width)
             (layout-tree-resize tree width 1200)
             (setf (solves backend) 0)
             (let* ((moved (length (update-layout-tree tree)))
                    (fresh (make-layout-tree log :width width :height 1200 :measure #'measure)))
               (update-layout-tree fresh)
               (let ((same (equal (layout-tree-rectangles tree) (layout-tree-rectangles fresh))))
                 (check same t (format nil "the rectangles at ~D" width))
                 (out "  ~5D   ~21D   ~6D   ~:[NO~;yes~]" width moved (solves backend) same)
                 (solves backend)))))
      (check (plusp (at 800)) t "the first layout is solved")
      (dolist (width '(790 777 1000 420))
        (check (at width) 0 (format nil "nothing to solve at ~D" width)))
      (out "Narrower than the longest text: the text wraps, and that is solved.")
      (check (plusp (at 240)) t "a width at which texts wrap is solved"))))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "~{~A ~A~^, ~}"
       (loop for name in '("ui-layout" "ui-protocol" "optimize-protocol"
                           "optimize-backend-cassowary" "optimize-backend-qp"
                           "optimize-backend-osqp")
             collect name collect (system-version name)))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. A layout is data, and so is its problem" (demo-data))
  (section "2. Solved exactly: strengths give way in order" (demo-exact))
  (section "3. Content sizes" (demo-content))
  (section "4. An impossible layout, its report and its restarts" (demo-infeasible))
  (section "5. A session: resize, drag, constraints by name" (demo-session))
  (section "6. Squared wishes: exact, and good enough" (demo-squared))
  (section "7. In a headless ui-protocol run" (with-demo-log () (demo-run)))
  (section "8. The gallery by its shared names" (with-demo-log () (demo-gallery)))
  (section "9. The window's edge under the pointer" (demo-width))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
