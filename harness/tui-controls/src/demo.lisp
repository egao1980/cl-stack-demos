;;;; tui-protocol 0.4.0: control characters in drawn text never reach the
;;;; terminal (tui-protocol#4). A hostile string is drawn, rendered and fed to
;;;; the pure-Lisp terminal emulator; the same text written raw (what 0.3.0
;;;; sent) shows what went wrong before. RUN-DEMOS returns NIL when a check
;;;; differs or a section stops on an error.

(in-package #:harness-demos-tui-controls)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun str (&rest parts)
  "PARTS (strings, characters and char codes) as one string."
  (with-output-to-string (s)
    (dolist (p parts)
      (etypecase p
        (string (write-string p s))
        (character (write-char p s))
        (integer (write-char (code-char p) s))))))

(defun visible (string)
  "STRING with each control spelled out: \\t \\e \\r \\b \\a, else \\xNN."
  (with-output-to-string (s)
    (loop for ch across string
          for code = (char-code ch)
          do (case code
               (9 (write-string "\\t" s))
               (27 (write-string "\\e" s))
               (13 (write-string "\\r" s))
               (8 (write-string "\\b" s))
               (7 (write-string "\\a" s))
               (t (if (or (< code 32) (<= #x7f code #x9f))
                      (format s "\\x~2,'0x" code)
                      (write-char ch s)))))))

(defun show (lines &optional (prefix "  | "))
  (dolist (l lines) (out "~a~a~%" prefix (visible l))))

(defun hostile ()
  "A tab, an SGR (red), CR, BS, NEL (U+0085), DEL, CSI (U+009B) 2J and BEL."
  (str "a" #\Tab "b" #\Esc "[31mc" #\Return "d" #\Backspace "e" #x85 "f" #x7f "g"
       #x9b "2Jh" #x07 "i"))

(defun control-bytes (bytes)
  "Positions of control bytes in BYTES that do not open the renderer's own
CSI / OSC / ST, plus UTF-8 encoded C1 controls."
  (loop for i below (length bytes)
        for b = (aref bytes i)
        for next = (and (< (1+ i) (length bytes)) (aref bytes (1+ i)))
        when (or (and (= b 27) (not (member next '(91 93 92))))
                 (and (< b 32) (/= b 27))
                 (= b #x7f)
                 (and (= b #xc2) next (<= #x80 next #x9f)))
          collect i))

(defun screen (bytes cols rows)
  "Feed BYTES to a fresh COLS x ROWS emulator: its snapshot plist."
  (tp:with-terminal (term :backend (make-instance 'tl:lisp-backend) :cols cols :rows rows)
    (tp:terminal-feed term bytes)
    (tp:terminal-snapshot term)))

(defun red-cells (snapshot)
  (loop for row across (getf snapshot :cells)
        sum (count-if (lambda (c) (not (eq :default (tp:style-foreground (tp:cell-style c)))))
                      row)))

(defun canvas-matches-p (snapshot canvas)
  (let ((cells (getf snapshot :cells)))
    (loop for y below (tui:canvas-rows canvas)
          always (loop for x below (tui:canvas-cols canvas)
                       always (equalp (aref (aref cells y) x) (tui:canvas-cell canvas x y))))))

(defun octets (string)
  (coerce (stack-encoding:encode string) '(vector (unsigned-byte 8))))

;;; 1. Before: the text written as it is --------------------------------------

(defun demo-before ()
  (let* ((text (hostile))
         ;; What 0.3.0's renderer sent for a row holding this text: a clear,
         ;; a cursor move, the cell texts as they are.
         (bytes (octets (str (format nil "~C[0m~C[2J~C[2;1Hnext row~C[1;1H" #\Esc #\Esc #\Esc #\Esc)
                             text)))
         (snap (screen bytes 40 2)))
    (out "The text (~d characters):~%  ~a~%" (length text) (visible text))
    (out "~%Written raw to a 40x2 emulator, the screen is:~%")
    (show (getf snap :lines))
    (out "~%Cells with a non-default foreground: ~d (the ESC [31m took effect)~%"
         (red-cells snap))
    (out "Row 1 shows the text: ~a (CR and BS moved the cursor back over it)~%"
         (if (equal (first (getf snap :lines)) text) "yes" "no"))
    (check (plusp (red-cells snap)) t "raw text turns cells red")))

;;; 2. After: drawn on a canvas and rendered ----------------------------------

(defun demo-after ()
  (let ((c (tui:make-canvas 40 2)))
    (out "draw-text returns column ~d~%" (tui:draw-text c 0 0 (hostile)))
    (tui:draw-text c 0 1 "next row")
    (out "~%canvas-lines (\\t expanded to column 8, each control is U+FFFD):~%")
    (show (tui:canvas-lines c))
    (let* ((bytes (tui:render-full c))
           (snap (screen bytes 40 2)))
      (out "~%render-full: ~d bytes, control bytes from the text: ~d~%"
           (length bytes) (length (control-bytes bytes)))
      (out "Fed to the emulator, the screen is:~%")
      (show (getf snap :lines))
      (out "~%Screen equals canvas, cell for cell: ~a~%" (canvas-matches-p snap c))
      (out "Cells with a non-default foreground: ~d~%" (red-cells snap))
      (check (control-bytes bytes) nil "no control bytes")
      (check (getf snap :lines) (tui:canvas-lines c) "screen lines = canvas lines")
      (check (canvas-matches-p snap c) t "screen cells = canvas cells")
      (check (red-cells snap) 0 "no red cells"))))

;;; 3. One control at a time --------------------------------------------------

(defun demo-each ()
  (out "~&  ~12a ~10a ~12a ~a~%" "char" "class" "action" "screen = canvas")
  (dolist (code '(9 8 13 27 #x7f #x85 #x9b))
    (let* ((ch (code-char code))
           (c (tui:make-canvas 12 1)))
      (tui:draw-text c 0 0 (str "ab" ch "cd"))
      (let* ((bytes (tui:render-full c))
             (ok (and (null (control-bytes bytes))
                      (canvas-matches-p (screen bytes 12 1) c))))
        (out "  ~12a ~10a ~12s ~a   ~a~%" (visible (string ch)) (tui:control-char-class ch)
             (tui:control-char-action ch) ok (visible (first (tui:canvas-lines c))))
        (check ok t (format nil "U+~4,'0x renders as drawn" code))))))

;;; 4. Tab stops and the tui-protocol#4 repro ----------------------------------

(defun demo-tabs ()
  (let ((c (tui:make-canvas 24 3 :tab-width 4)))
    (tui:draw-text c 0 0 (str "ab" #\Tab "cd" #\Tab "e"))
    (tui:draw-text c 0 1 (str "abcd" #\Tab "e"))
    (tui:draw-text (tui:sub-canvas c 2 2 20 1) 0 0 (str "x" #\Tab "y"))
    (out "tab-width 4 (stops count from each canvas's left edge; row 3 is a sub-canvas at x=2):~%")
    (show (tui:canvas-lines c) "  |")
    (check (tui:canvas-lines c) '("ab  cd  e" "abcd    e" "  x   y") "tab stops"))
  (out "~%The #4 repro: \"    15\\t(error \\\"boom\\\")\" on a 100-column canvas, then a blank frame by render-diff:~%")
  (let ((a (tui:make-canvas 100 1))
        (b (tui:make-canvas 100 1)))
    (tui:draw-text a 0 0 (str "    15" #\Tab "(error \"boom\")"))
    (tp:with-terminal (term :backend (make-instance 'tl:lisp-backend) :cols 100 :rows 1)
      (tp:terminal-feed term (tui:render-full a))
      (out "  first frame:  ~s~%" (first (getf (tp:terminal-snapshot term) :lines)))
      (tp:terminal-feed term (tui:render-diff a b))
      (let ((line (first (getf (tp:terminal-snapshot term) :lines))))
        (out "  blank frame:  ~s (stale cells: ~a)~%" line (if (equal line "") "none" line))
        (check line "" "no stale cells after the blank frame")))))

;;; 5. Hyperlink targets ------------------------------------------------------

(defun demo-hyperlink ()
  (let* ((evil (str "https://x.test/" #\Esc "\\" #\Esc "[2J" #x07))
         (c (tui:make-canvas 4 1)))
    (tui:draw-text c 0 0 "ok" :style (tp:make-style :hyperlink evil))
    (let ((bytes (tui:render-diff (tui:make-canvas 4 1) c)))
      (out "link target: ~a~%" (visible evil))
      (out "OSC 8 sent:  ~a~%" (visible (stack-encoding:decode bytes)))
      (check (control-bytes bytes) nil "no control bytes in the OSC 8")
      (check (search (octets (str #\Esc "[2J")) bytes) nil "no ESC [2J"))))

;;; 6. The policy that decides, and a failure path ----------------------------

(defun demo-policy ()
  (out "*control-char-policy* (policy-protocol), one decision per class:~%")
  (dolist (class '("graphic" "tab" "c0" "del" "c1"))
    (let ((d (tui:control-class-decision class)))
      (out "  ~8a ~8s rule ~a~%" class (pp:decision-effect d)
           (pp:policy-rule-id (pp:decision-rule d)))))
  (out "~%Why is ESC replaced? (policy-explain):~%")
  (show (with-input-from-string (s (pp:policy-explain (tui:control-class-decision "c0")))
          (loop for l = (read-line s nil) while l collect l))
        "  > ")
  (out "~%make-canvas with :tab-width 0 signals ~a; the STORE-VALUE restart supplies 4:~%"
       (handler-case (progn (tui:make-canvas 8 1 :tab-width 0) "nothing")
         (type-error (e) (type-of e))))
  (let ((c (handler-bind ((type-error (lambda (e)
                                        (let ((*print-pretty* nil)) (out "  caught: ~a~%" e))
                                        (store-value 4 e))))
             (tui:make-canvas 8 1 :tab-width 0))))
    (out "  canvas-tab-width = ~d~%" (tui:canvas-tab-width c))
    (check (tui:canvas-tab-width c) 4 "store-value restart")))

;;; Driver --------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (section "1. Before: the hostile text written raw (what tui-protocol 0.3.0 sent)"
    (demo-before))
  (section "2. After: tui-protocol 0.4.0 draws and renders it"
    (demo-after))
  (section "3. One control at a time: class, action, screen = canvas"
    (demo-each))
  (section "4. Tab stops and the tui-protocol#4 repro"
    (demo-tabs))
  (section "5. Hyperlink targets"
    (demo-hyperlink))
  (section "6. The policy that decides; a failure path with its restart"
    (demo-policy))
  (banner "Summary")
  (out "~d checks, ~d mismatches, ~d sections failed~:*~[~:;: ~{~a~^, ~}~]~%"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
